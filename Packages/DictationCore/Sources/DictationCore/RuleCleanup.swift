import Foundation

/// Cleanup with no model: it removes filler sounds, stutters and a number, time or day the
/// speaker took back. It only ever deletes words (and moves a capital letter, a full stop or a
/// question mark onto a neighbour), so it cannot add anything that was not said. Every phone can
/// run it, so every dictation gets it: after the model when one tidied the text, and alone when
/// none did.
///
/// It leaves alone what needs judgement: "like", "you know", "so", lists and "scratch that".
public enum RuleCleanup {
    /// Stored with a dictation as the name of its cleaner.
    public static let name = "rules"

    public static func clean(_ raw: String) -> String {
        let lines = raw.split(separator: "\n", omittingEmptySubsequences: false).map { clean(line: String($0)) }
        let cleaned = lines.joined(separator: "\n")
        // A transcript that was nothing but filler is kept as heard rather than typed as nothing.
        return TextStats.words(cleaned).isEmpty ? raw : cleaned
    }

    private static func clean(line: String) -> String {
        var tokens = line.split(separator: " ").map { Token(String($0)) }
        removeFillers(&tokens)
        removeStutters(&tokens)
        removeTakenBack(&tokens)
        return tokens.map(\.text).joined(separator: " ")
    }

    // MARK: Filler sounds

    private static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "uhm", "er", "erm"]

    private static func removeFillers(_ tokens: inout [Token]) {
        var index = 0
        while index < tokens.count {
            guard fillers.contains(tokens[index].core) else {
                index += 1
                continue
            }
            // "That's all, um." keeps its full stop: it moves onto the word before.
            if tokens[index].endsSentence, index > 0, !tokens[index - 1].endsSentence {
                tokens[index - 1].replaceTrailing(with: tokens[index].trailing)
            }
            remove(index..<index + 1, from: &tokens)
        }
    }

    // MARK: Stutters

    /// Small words that open a stuttered phrase ("can you can you", "I was, I was"). Words that
    /// are repeated on purpose (very, no, bye) or correctly (that that, had had) are not here,
    /// and neither are numbers.
    private static let stutterWords: Set<String> = [
        "i", "you", "we", "they", "he", "she", "it", "the", "a", "an", "and", "but", "or", "to", "of", "at", "for",
        "with", "was", "were", "are", "can", "could", "would", "should", "will", "if", "when", "what", "where", "why",
        "how", "who", "because", "this", "these", "those", "from", "by", "our", "your", "their", "i'm", "it's",
        "we're", "i've",
    ]
    /// Words that can end one clause and start the next ("depending on you, you can", "send it,
    /// it should arrive"), so one of them said twice is not a stutter by itself.
    private static let clauseEnders: Set<String> = ["you", "it", "this", "these", "those"]
    /// Said twice with a comma between, only these are surely a stutter ("the, the", "I, I").
    /// A verb or question word can sit either side of a comma: "if you can, can you call me?"
    private static let stutterAcrossComma: Set<String> = [
        "i", "we", "they", "he", "she", "the", "a", "an", "and", "but", "or", "to", "of", "at", "for", "with",
        "because", "from", "by", "our", "your", "their", "i'm", "it's", "we're", "i've",
    ]
    /// After one of these, a phrase repeated across a comma is two clauses: "if we can, we can".
    private static let subordinators: Set<String> = [
        "if", "when", "whenever", "where", "wherever", "as", "since", "because", "while", "once", "until", "unless",
        "whatever", "what", "how", "though", "although",
    ]

    private static func removeStutters(_ tokens: inout [Token]) {
        var index = 0
        while index < tokens.count {
            // Longest first, so "can you can you" goes as a phrase.
            if let length = [3, 2, 1].first(where: { isStutter(at: index, length: $0, in: tokens) }) {
                // The first copy goes; the second keeps its own punctuation and takes the capital.
                remove(index..<index + length, from: &tokens)
            } else {
                index += 1
            }
        }
    }

    private static func isStutter(at index: Int, length: Int, in tokens: [Token]) -> Bool {
        guard index + 2 * length <= tokens.count else { return false }
        let first = tokens[index..<index + length]
        let opener = tokens[index].core
        guard stutterWords.contains(opener),
            first.map(\.core) == tokens[index + length..<index + 2 * length].map(\.core),
            !first.contains(where: { $0.endsSentence || $0.kind == .number })
        else { return false }
        let acrossComma = !(first.last?.trailing.isEmpty ?? true)
        if length == 1 {
            return acrossComma ? stutterAcrossComma.contains(opener) : !clauseEnders.contains(opener)
        }
        // "speech to speech", "side by side": a compound, when the word before starts it.
        if length == 2, ["to", "by"].contains(opener) { return false }
        if acrossComma {
            let sentenceStart = tokens[..<index].lastIndex(where: \.endsSentence).map { $0 + 1 } ?? 0
            let before = tokens[max(sentenceStart, index - 6)..<index]
            if before.contains(where: { subordinators.contains($0.core) }) || subordinators.contains(opener) {
                return false
            }
        }
        return true
    }

    // MARK: A number, time or day taken back

    /// Words that take back what was just said. A bare "no" or "actually" is not here: "Is it 5?
    /// No, 6." is an answer, and "Friday, actually Saturday works too" adds a day.
    private static let markers: [[String]] = [
        ["actually", "no"], ["no", "actually"], ["no", "wait"], ["wait", "no"], ["no", "sorry"], ["sorry", "no"],
        ["i", "mean"], ["or", "rather"], ["sorry"],
    ]
    private static let leadIns: [[String]] = [["make", "it"], ["make", "that"], ["let's", "say"]]

    /// "at 7 actually no make it 7:30" keeps "at 7:30"; "four people, sorry, five people" keeps
    /// "five people". Both sides must be the same kind of thing: two numbers, two weekdays or two
    /// months. Anything else is left alone.
    private static func removeTakenBack(_ tokens: inout [Token]) {
        var index = 0
        while index < tokens.count {
            if let kind = tokens[index].kind, let end = takenBackEnd(at: index, kind: kind, in: tokens) {
                let wasQuestion = tokens[index..<end].contains { $0.trailing.contains("?") }
                remove(index..<end, from: &tokens)
                // "at three? No, actually four." is still a question: "at four?"
                if wasQuestion, let close = (index..<min(index + 2, tokens.count)).first(where: { tokens[$0].endsSentence }),
                    tokens[close].trailing == "."
                {
                    tokens[close].replaceTrailing(with: "?")
                }
            } else {
                index += 1
            }
        }
    }

    /// Where the replacement starts, when the value at `index` is taken back.
    private static func takenBackEnd(at index: Int, kind: Token.Kind, in tokens: [Token]) -> Int? {
        func cores(from start: Int, matching phrase: [String]) -> Bool {
            start + phrase.count <= tokens.count && tokens[start..<start + phrase.count].map(\.core) == phrase
        }
        // With no unit ("7 actually no 8") and with one ("four people sorry five people").
        for unit in [nil, tokens.indices.contains(index + 1) ? tokens[index + 1].core : nil] as [String?] {
            if unit != nil, tokens[index + 1].kind != nil { continue }
            var cursor = index + (unit == nil ? 1 : 2)
            guard let marker = markers.first(where: { cores(from: cursor, matching: $0) }) else { continue }
            cursor += marker.count
            if let leadIn = leadIns.first(where: { cores(from: cursor, matching: $0) }) { cursor += leadIn.count }
            // "by Friday, actually no, by Thursday": the preposition said again.
            if index > 0, cursor < tokens.count, tokens[cursor].core == tokens[index - 1].core,
                tokens[cursor].kind == nil
            {
                cursor += 1
            }
            guard cursor < tokens.count, tokens[cursor].kind == kind else { continue }
            let unitRepeated = unit != nil && cursor + 1 < tokens.count && tokens[cursor + 1].core == unit
            if unit != nil, !unitRepeated { continue }
            // "sorry" alone is weak: it needs the repeated unit, or the new value ending the sentence.
            if marker == ["sorry"], !unitRepeated, !(tokens[cursor].endsSentence || cursor == tokens.count - 1) {
                continue
            }
            return cursor
        }
        return nil
    }

    // MARK: Removing

    /// Takes the words out. When they opened a sentence with a capital, the word that now opens
    /// it gets the capital.
    private static func remove(_ range: Range<Int>, from tokens: inout [Token]) {
        let opensSentence = range.lowerBound == 0 || tokens[range.lowerBound - 1].endsSentence
        let wasCapital = tokens[range.lowerBound].text.first?.isUppercase == true
        tokens.removeSubrange(range)
        if opensSentence, wasCapital, range.lowerBound < tokens.count {
            tokens[range.lowerBound].capitalise()
        }
    }
}

/// The rules as a cleaner, for when no model is available at all.
public struct RuleCleaner: Cleaner {
    public let name = RuleCleanup.name

    public init() {}

    public func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        RuleCleanup.clean(raw)
    }
}

/// One word of the transcript with the punctuation around it.
private struct Token {
    enum Kind { case number, weekday, month }

    private(set) var text: String
    /// Lowercased, with the punctuation at either end taken off.
    let core: String
    /// The punctuation after the word: ",", ".", "?".
    private(set) var trailing: String
    let kind: Kind?

    init(_ text: String) {
        self.text = text
        let edges = CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "%$"))
        let trimmed = text.trimmingCharacters(in: edges)
        core = trimmed.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        trailing = String(text.reversed().prefix { $0.unicodeScalars.allSatisfy(edges.contains) }.reversed())
        kind = Self.kind(of: core)
    }

    var endsSentence: Bool { trailing.contains { ".?!".contains($0) } }

    mutating func replaceTrailing(with punctuation: String) {
        text = String(text.dropLast(trailing.count)) + punctuation
        trailing = punctuation
    }

    mutating func capitalise() {
        guard let index = text.firstIndex(where: \.isLetter) else { return }
        text.replaceSubrange(index...index, with: text[index].uppercased())
    }

    private static let numberWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty",
        "fifty", "sixty", "seventy", "eighty", "ninety", "hundred",
    ]
    private static let weekdays: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    private static let months: Set<String> = [
        "january", "february", "march", "april", "june", "july", "august", "september", "october", "november",
        "december",
    ]

    private static func kind(of core: String) -> Kind? {
        if weekdays.contains(core) { return .weekday }
        if months.contains(core) { return .month }
        if numberWords.contains(core) { return .number }
        let isNumber = core.range(of: #"^\$?\d+([:.,]\d+)*(st|nd|rd|th|am|pm|%)?$"#, options: .regularExpression) != nil
        return isNumber ? .number : nil
    }
}
