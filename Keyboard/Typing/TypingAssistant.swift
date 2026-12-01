import DictationCore
import TypingModel
import UIKit

/// Apple's spell checker, in the shape the shared autocorrect rules expect. Used on the main
/// thread only, as UITextChecker requires.
@MainActor
struct SystemSpellChecker: @preconcurrency SpellChecking {
    private let checker = UITextChecker()
    private let language = "en_US"
    /// Names and words the user's lexicon knows, which UITextChecker doesn't.
    let known: Set<String>

    func isWord(_ word: String) -> Bool {
        if known.contains(word.lowercased()) { return true }
        let range = NSRange(location: 0, length: (word as NSString).length)
        return checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: language)
            .location == NSNotFound
    }

    func guesses(for word: String) -> [String] {
        let range = NSRange(location: 0, length: (word as NSString).length)
        return checker.guesses(forWordRange: range, in: word, language: language) ?? []
    }

    func completions(for prefix: String) -> [String] {
        let range = NSRange(location: 0, length: (prefix as NSString).length)
        return checker.completions(forPartialWordRange: range, in: prefix, language: language) ?? []
    }
}

/// What the strip above the keys offers for the word being typed.
struct Suggestions: Equatable {
    /// An emoji for the word just finished ("pizza " offers 🍕).
    var emoji: String?
    /// What was typed, shown in quotes when a correction is waiting, so it can be kept.
    var typed: String?
    /// The word that space will type: the waiting correction, shown bold.
    var correction: String?
    var others: [String] = []

    var isEmpty: Bool { typed == nil && correction == nil && others.isEmpty && emoji == nil }
}

/// The keyboard's typing smarts: text replacements, contact names, autocorrect on space and
/// the suggestions strip. English (US) only.
@MainActor
final class TypingAssistant {
    /// An autocorrection just made, so one delete can put back what was typed.
    struct Correction: Equatable {
        let original: String
        let replacement: String
        let terminator: String
    }

    private(set) var lastCorrection: Correction?
    private var replacements = TextReplacements([:])
    private var names: Set<String> = []
    private var dictionaryTerms: Set<String> = []
    /// Words the user kept after a correction, remembered on this phone.
    private var kept: Set<String>
    private let memory: UserDefaults?
    private var checker = SystemSpellChecker(known: [])
    /// The English word model, memory-mapped (about 3.6 MB of file, little of it resident).
    private let english = EnglishTyping()
    /// The emoji catalog, memory-mapped; read for the panel and for the strip's emoji.
    let emojiIndex = EmojiIndex()
    /// Where each letter of the word being typed was tapped. Empty when the word wasn't typed
    /// here letter by letter (pasted, dictated, typed before the keyboard opened).
    private var taps: [CGPoint] = []
    private var tappedWord = ""

    init(memory: UserDefaults?) {
        self.memory = memory
        kept = Set(memory?.stringArray(forKey: "keyboard.keptWords") ?? [])
    }

    /// Reads the user's text replacements and contact names. Needs no Full Access.
    func load(from controller: UIInputViewController, dictionary: PersonalDictionary?) {
        dictionaryTerms = Set((dictionary?.entries ?? []).map { $0.term.lowercased() })
        // The lexicon arrives on a background queue, so the handler is built outside the main
        // actor: a closure written here would assert it runs on the main thread, and crash.
        controller.requestSupplementaryLexicon(completion: Self.lexiconHandler { [weak self] pairs, names in
            guard let self else { return }
            self.replacements = TextReplacements(pairs)
            self.names = names
            self.checker = SystemSpellChecker(known: names.union(self.dictionaryTerms).union(self.kept))
        })
    }

    /// Splits the lexicon into text replacements and names, then hands both to `apply` on the main thread.
    nonisolated private static func lexiconHandler(
        _ apply: @escaping @MainActor ([String: String], Set<String>) -> Void
    ) -> (UILexicon) -> Void {
        { lexicon in
            var pairs: [String: String] = [:]
            var names: Set<String> = []
            for entry in lexicon.entries {
                if entry.userInput.caseInsensitiveCompare(entry.documentText) == .orderedSame {
                    names.insert(entry.documentText.lowercased())
                } else {
                    pairs[entry.userInput] = entry.documentText
                }
            }
            Task { @MainActor in apply(pairs, names) }
        }
    }

    private var protected: Set<String> { names.union(dictionaryTerms).union(kept).union(replacements.shortcuts) }

    /// The word a swipe just typed and the other readings of it, while it is still the word
    /// before the cursor: the strip offers the others, and delete takes the whole word.
    private(set) var lastSwipe: (word: String, others: [String])?

    /// Reads a swipe as a word. nil when nothing fits.
    func readSwipe(_ points: [CGPoint], times: [TimeInterval], previous: String?, keys: EnglishTyping.Keys?, capital: Bool,
                   smartQuotes: Bool) -> String? {
        guard let english, let keys else { return nil }
        let words = english.swipe(path: points, times: times, previous: previous, keys: keys, limit: 4).map { word in
            let curled = smartQuotes ? word.replacingOccurrences(of: "'", with: "’") : word
            return capital ? curled.prefix(1).uppercased() + curled.dropFirst() : curled
        }
        guard let best = words.first else { return nil }
        lastSwipe = (best, Array(words.dropFirst().prefix(3)))
        taps = []
        return best
    }

    func forgetSwipe() { lastSwipe = nil }

    /// Notes where a letter was aimed, before the letter is typed.
    func noteTap(_ point: CGPoint) { pendingTap = point }
    private var pendingTap: CGPoint?

    /// Keeps the tap list in step with the word before the cursor, after every change.
    func wordChanged(to word: String) {
        if let tap = pendingTap, word.count == tappedWord.count + 1, word.hasPrefix(tappedWord) {
            taps.append(tap)
        } else if word.count < tappedWord.count, tappedWord.hasPrefix(word) {
            taps.removeLast(min(taps.count, tappedWord.count - word.count))
        } else if word != tappedWord {
            taps = []
        }
        pendingTap = nil
        tappedWord = word
        if taps.count != word.count { taps = [] }
    }

    /// What space would turn `word` into, or nil to leave it.
    func correction(for word: String, previous: String?, keys: EnglishTyping.Keys?, smartQuotes: Bool) -> String? {
        decide(word, previous: previous, keys: keys, smartQuotes: smartQuotes).replacement
    }

    private func decide(
        _ word: String, previous: String?, keys: EnglishTyping.Keys?, smartQuotes: Bool
    ) -> (replacement: String?, readings: [String]) {
        guard !word.isEmpty else { return (nil, []) }
        if let phrase = replacements.expansion(for: word) { return (phrase, []) }
        func curled(_ text: String) -> String { smartQuotes ? text.replacingOccurrences(of: "'", with: "’") : text }
        if let contraction = Contractions.fix(word) { return (curled(contraction), []) }
        let lower = word.lowercased()
        let tail = word.dropFirst()
        guard !protected.contains(lower), tail == tail.lowercased(), word.count >= 2,
            word.allSatisfy({ $0.isLetter })
        else { return (nil, []) }
        func shaped(_ candidate: String) -> String {
            let text = curled(candidate)
            return word.first?.isUppercase == true ? text.prefix(1).uppercased() + text.dropFirst() : text
        }
        // The model reads the taps when it has one per letter; otherwise the spell checker.
        if let english, let keys, taps.count == word.count,
            let decision = english.decide(
                typed: lower, taps: taps, previous: previous, literalIsValid: checker.isWord(word), keys: keys)
        {
            return (decision.replacement.map(shaped), decision.readings.map(shaped))
        }
        let fallback = Autocorrect(checker: checker, protected: protected).correction(for: word)
        return (fallback.map(curled), [])
    }

    func didCorrect(_ correction: Correction) {
        lastCorrection = correction
    }

    func forgetCorrection() {
        lastCorrection = nil
    }

    /// The user turned a correction down: never correct this word again.
    func keep(_ word: String) {
        let lower = word.lowercased()
        guard !lower.isEmpty, kept.insert(lower).inserted else { return }
        memory?.set(Array(kept).sorted(), forKey: "keyboard.keptWords")
        checker = SystemSpellChecker(known: names.union(dictionaryTerms).union(kept))
        lastCorrection = nil
    }

    func suggestions(
        for word: String, previous: String?, keys: EnglishTyping.Keys?, autocorrects: Bool, smartQuotes: Bool
    ) -> Suggestions {
        if let swipe = lastSwipe, swipe.word == word {
            return Suggestions(others: swipe.others)
        }
        guard !word.isEmpty else {
            // After a space: the likeliest next words.
            guard let previous, !previous.isEmpty, let english else { return Suggestions() }
            let emoji = emojiIndex?.emoji(for: previous).first
            return Suggestions(emoji: emoji, others: english.nextWords(after: previous, limit: emoji == nil ? 3 : 2).map {
                smartQuotes ? $0.replacingOccurrences(of: "'", with: "’") : $0
            })
        }
        let capital = word.first?.isUppercase == true
        func shaped(_ candidate: String) -> String {
            capital ? candidate.prefix(1).uppercased() + candidate.dropFirst() : candidate
        }
        var seen = Set([word.lowercased()])
        var others: [String] = []
        func add(_ candidate: String) {
            guard others.count < 3, seen.insert(candidate.lowercased()).inserted else { return }
            others.append(candidate)
        }
        if autocorrects {
            let decision = decide(word, previous: previous, keys: keys, smartQuotes: smartQuotes)
            if let fix = decision.replacement {
                seen.insert(fix.lowercased())
                decision.readings.forEach(add)
                if others.isEmpty, !checker.isWord(word) { checker.guesses(for: word).prefix(3).map(shaped).forEach(add) }
                return Suggestions(typed: word, correction: fix, others: Array(others.prefix(1)))
            }
            decision.readings.prefix(1).forEach(add)
        }
        // Names first: the strip is where people pick a friend's name half typed.
        let lower = word.lowercased()
        names.filter { $0.hasPrefix(lower) && $0 != lower }.sorted().prefix(2)
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }.forEach(add)
        english?.completions(of: word, after: previous, limit: 3).map(shaped).forEach(add)
        if !checker.isWord(word) { checker.guesses(for: word).map(shaped).forEach(add) }
        checker.completions(for: word).map(shaped).forEach(add)
        return Suggestions(others: others)
    }
}

/// The return key's label for a field, as Apple's keyboard shows it. nil is the plain return arrow.
enum ReturnKeyLabel {
    static func title(for type: UIReturnKeyType?) -> String? {
        switch type {
        case .go: "go"
        case .google, .yahoo, .search: "search"
        case .join: "join"
        case .next: "next"
        case .route: "route"
        case .send: "send"
        case .done: "done"
        case .emergencyCall: "SOS"
        case .continue: "continue"
        default: nil
        }
    }
}
