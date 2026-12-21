import Foundation

/// Which of the spoken words the cleanup left out, so the app can show them dropping away.
public enum DroppedWords {
    public struct Mark: Sendable, Equatable {
        public let word: String
        public let kept: Bool
    }

    /// Every word of `raw`, in order, marked kept when it survives in `cleaned`. Capitals and
    /// punctuation don't count as changes. Where a repeated word was cut ("I'm I'm"), the
    /// earlier one is the one marked dropped.
    public static func mark(raw: String, cleaned: String) -> [Mark] {
        let words = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        let a = words.map(normalise)
        let b = cleaned.split(whereSeparator: \.isWhitespace).map { normalise(String($0)) }
        guard !a.isEmpty else { return [] }
        // Longest common subsequence, filled from the end so matches prefer later raw words.
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) where !b.isEmpty {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var kept = Array(repeating: false, count: a.count)
        var i = 0
        var j = 0
        while i < a.count, j < b.count {
            // Skipping a raw word is preferred when it loses nothing, which leaves the later
            // of two repeated words as the kept one.
            if table[i + 1][j] == table[i][j] {
                i += 1
            } else if a[i] == b[j] {
                kept[i] = true
                i += 1
                j += 1
            } else {
                j += 1
            }
        }
        return zip(words, kept).map { Mark(word: $0, kept: $1) }
    }

    /// One word on the page as the cleanup rewrites it.
    public struct Edit: Sendable, Equatable {
        public enum Kind: Sendable { case kept, dropped, added }
        public let text: String
        public let kind: Kind
    }

    /// The spoken words and the tidied ones in reading order: each spoken word kept (in its tidied
    /// spelling) or dropped, with the words the cleanup wrote in ("5?" for "five") where they go.
    /// Kept and dropped agree with `mark`; a dropped word comes before a word added in its place.
    public static func edits(raw: String, cleaned: String) -> [Edit] {
        let rawWords = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        let cleanWords = cleaned.split(whereSeparator: \.isWhitespace).map(String.init)
        let a = rawWords.map(normalise)
        let b = cleanWords.map(normalise)
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var out: [Edit] = []
        var i = 0
        var j = 0
        while i < a.count, j < b.count {
            if table[i + 1][j] == table[i][j] {
                out.append(Edit(text: rawWords[i], kind: .dropped))
                i += 1
            } else if a[i] == b[j] {
                out.append(Edit(text: cleanWords[j], kind: .kept))
                i += 1
                j += 1
            } else {
                out.append(Edit(text: cleanWords[j], kind: .added))
                j += 1
            }
        }
        out += rawWords[i...].map { Edit(text: $0, kind: .dropped) }
        out += cleanWords[j...].map { Edit(text: $0, kind: .added) }
        return out
    }

    /// The words the cleanup left out, for listing: each without the punctuation around it, so
    /// "people." and "Sorry," read "people" and "Sorry". Punctuation inside a word stays ("7:30").
    public static func removed(raw: String, cleaned: String) -> [String] {
        mark(raw: raw, cleaned: cleaned)
            .filter { !$0.kept }
            .map { $0.word.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
    }

    private static func normalise(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" }
    }
}
