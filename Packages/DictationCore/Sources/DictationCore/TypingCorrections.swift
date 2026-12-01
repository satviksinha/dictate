import Foundation

/// Apostrophes people leave out when typing fast: "dont" is "don't". Only words that are not
/// words on their own are listed, so "well", "were", "its" and "id" stay as typed.
public enum Contractions {
    static let table: [String: String] = [
        "i": "I", "im": "I'm", "ive": "I've", "ill": "I'll", "id": "I'd",
        "dont": "don't", "doesnt": "doesn't", "didnt": "didn't", "cant": "can't", "couldnt": "couldn't",
        "wont": "won't", "wouldnt": "wouldn't", "shouldnt": "shouldn't", "isnt": "isn't", "arent": "aren't",
        "wasnt": "wasn't", "werent": "weren't", "hasnt": "hasn't", "havent": "haven't", "hadnt": "hadn't",
        "mustnt": "mustn't", "neednt": "needn't", "aint": "ain't",
        "youre": "you're", "youve": "you've", "youll": "you'll", "youd": "you'd",
        "theyre": "they're", "theyve": "they've", "theyll": "they'll", "theyd": "they'd",
        "weve": "we've", "wouldve": "would've", "couldve": "could've", "shouldve": "should've",
        "thats": "that's", "whats": "what's", "wheres": "where's", "whos": "who's", "hows": "how's",
        "theres": "there's", "heres": "here's", "lets": "let's", "itll": "it'll", "itd": "it'd",
        "shes": "she's", "hes": "he's", "shell": "she'll", "hed": "he'd", "yall": "y'all",
    ]
    /// Spellings that are words in their own right ("ill", "id", "shell", "lets", "hes" is not,
    /// but "lets" is): left alone, as Apple's keyboard mostly does.
    static let realWords: Set<String> = ["ill", "id", "shell", "lets", "wed", "well", "were", "its", "hell", "shed"]

    /// The word with its apostrophe, keeping the capitals that were typed. nil when nothing changes.
    public static func fix(_ word: String) -> String? {
        let lower = word.lowercased()
        guard !realWords.contains(lower), let fixed = table[lower] else { return nil }
        if word == word.uppercased(), word.count > 1 { return fixed.uppercased() }
        if word.first?.isUppercase == true { return fixed.prefix(1).uppercased() + fixed.dropFirst() }
        return fixed == word ? nil : fixed
    }
}

/// Straight quotes typed on the keys, curled the way Apple's keyboard curls them.
public enum SmartQuotes {
    /// The character to type for `character`, given the text before the cursor.
    public static func curl(_ character: String, before text: String) -> String {
        guard character == "\"" || character == "'" else { return character }
        let previous = text.last
        let opens = previous == nil || previous!.isWhitespace || "([{“‘—–-/".contains(previous!)
        if character == "\"" { return opens ? "“" : "”" }
        return opens ? "‘" : "’"
    }
}

/// What the keyboard needs from a spell checker. UITextChecker in the keyboard; a fake in tests.
public protocol SpellChecking {
    func isWord(_ word: String) -> Bool
    /// Likely corrections, best first.
    func guesses(for word: String) -> [String]
}

/// Decides whether a word just typed gets corrected when the user ends it with a space or
/// punctuation. Cautious on purpose: a wrong correction costs more than a missed one.
public struct Autocorrect {
    let checker: any SpellChecking
    /// Words never corrected: the user's names, dictionary terms and text-replacement shortcuts.
    let protected: Set<String>

    public init(checker: any SpellChecking, protected: Set<String>) {
        self.checker = checker
        self.protected = Set(protected.map { $0.lowercased() })
    }

    public func correction(for word: String) -> String? {
        if let contraction = Contractions.fix(word) { return contraction }
        guard word.count >= 2, word.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" }) else { return nil }
        let lower = word.lowercased()
        guard !protected.contains(lower), !checker.isWord(word) else { return nil }
        // Capitals inside a word ("iPhoen", "THSI") mean the user meant something particular.
        let tail = word.dropFirst()
        guard tail == tail.lowercased() else { return nil }
        let typos = lower.count <= 4 ? 1 : 2
        guard let best = checker.guesses(for: lower).first(where: {
            Self.distance(lower, $0.lowercased()) <= typos && !$0.contains(" ")
        }) else { return nil }
        if word.first?.isUppercase == true { return best.prefix(1).uppercased() + best.dropFirst() }
        return best
    }

    /// Edits between two words, where swapping two neighbouring letters counts as one.
    public static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { table[i][0] = i }
        for j in 0...b.count { table[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                table[i][j] = min(table[i - 1][j] + 1, table[i][j - 1] + 1, table[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    table[i][j] = min(table[i][j], table[i - 2][j - 2] + 1)
                }
            }
        }
        return table[a.count][b.count]
    }
}

/// The user's iOS text replacements ("omw" for "On my way!"), from the keyboard's lexicon.
public struct TextReplacements: Sendable {
    private let table: [String: String]

    public init(_ pairs: [String: String]) {
        var table: [String: String] = [:]
        for (shortcut, phrase) in pairs where !shortcut.isEmpty && shortcut != phrase {
            table[shortcut.lowercased()] = phrase
        }
        self.table = table
    }

    public func expansion(for word: String) -> String? { table[word.lowercased()] }
    public var shortcuts: Set<String> { Set(table.keys) }
}
