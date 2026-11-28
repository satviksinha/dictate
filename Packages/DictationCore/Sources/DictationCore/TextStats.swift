import Foundation

/// Word-level helpers used to compare a transcript with its cleaned version.
public enum TextStats {
    /// Single words that carry no meaning in dictated speech.
    public static let fillers: Set<String> = [
        "um", "uh", "uhm", "er", "erm", "ah", "hmm", "like", "basically", "actually", "literally",
        "so", "well", "okay", "ok", "right", "yeah", "sorry", "wait",
    ]

    /// Multi-word fillers and self-correction markers.
    public static let fillerPhrases: [[String]] = [
        ["you", "know"], ["i", "mean"], ["sort", "of"], ["kind", "of"], ["no", "wait"], ["scratch", "that"],
    ]

    static let stopwords: Set<String> = [
        "a", "an", "the", "i", "me", "my", "we", "us", "our", "you", "your", "he", "him", "his", "she",
        "her", "it", "its", "they", "them", "their", "this", "that", "these", "those", "is", "am", "are",
        "was", "were", "be", "been", "being", "do", "does", "did", "have", "has", "had", "will", "would",
        "can", "could", "shall", "should", "may", "might", "must", "to", "of", "in", "on", "at", "by",
        "for", "with", "from", "as", "into", "about", "and", "or", "but", "if", "then", "than", "because",
        "there", "here", "what", "which", "who", "when", "where", "how", "just", "also",
    ]

    /// Words that flip a sentence's meaning. Losing one is never a tidy-up.
    /// Contractions are expanded by `words`, so "don't" counts through its "not".
    static let negations: Set<String> = ["not", "no", "never", "nothing", "nobody", "none"]

    static let numberWords: [String: String] = [
        "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6",
        "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12",
        "thirteen": "13", "fourteen": "14", "fifteen": "15", "sixteen": "16", "seventeen": "17",
        "eighteen": "18", "nineteen": "19", "twenty": "20",
    ]

    /// Splits one token into its normal form, so that a cleanup which writes "can't" for
    /// "can not", or "three" for "3", compares as the same words.
    static func normalise(_ token: String) -> [String] {
        switch token {
        case "cannot", "can't": return ["can", "not"]
        case "won't": return ["will", "not"]
        case "shan't": return ["shall", "not"]
        default: break
        }
        if token.hasSuffix("n't"), token.count > 3 { return [String(token.dropLast(3)), "not"] }
        for (suffix, word) in [("'m", "am"), ("'re", "are"), ("'ll", "will"), ("'ve", "have")]
        where token.hasSuffix(suffix) && token.count > suffix.count {
            return [String(token.dropLast(suffix.count)), word]
        }
        for suffix in ["'s", "'d"] where token.hasSuffix(suffix) && token.count > suffix.count {
            return [String(token.dropLast(suffix.count))]
        }
        return [numberWords[token] ?? token]
    }

    /// Words that signal the speaker took something back, so dropped words are expected.
    static let correctionMarkers: [[String]] = [
        ["actually"], ["sorry"], ["rather"], ["wait"], ["i", "mean"], ["scratch", "that"],
    ]

    public static func hasCorrectionMarker(_ text: String) -> Bool {
        let all = words(text)
        return correctionMarkers.contains { marker in
            all.indices.contains { all[$0...].starts(with: marker) }
        }
    }

    public static func negationCount(_ text: String) -> Int {
        words(text).filter(negations.contains).count
    }

    /// Lowercased words with punctuation stripped, contractions expanded and number words as digits.
    public static func words(_ text: String) -> [String] {
        let normalised = text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        return normalised
            .split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'") })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .flatMap(normalise)
            .filter { !$0.isEmpty }
    }

    /// Words that carry the message: filler phrases, fillers and stopwords removed.
    /// The text without the words a speaker uses to count off points: "number one", "first", "secondly".
    public static func withoutEnumerators(_ text: String) -> String {
        let numbers = "one|two|three|four|five|six|seven|eight|nine|ten|\\d+"
        return text.replacingOccurrences(
            of: "(?i)\\b(number (\(numbers))|first(ly)?|second(ly)?|third(ly)?|fourth|fifth|lastly)\\b", with: " ",
            options: .regularExpression)
    }

    public static func contentWords(_ text: String) -> [String] {
        var remaining = words(text)
        for phrase in fillerPhrases {
            var result: [String] = []
            var index = 0
            while index < remaining.count {
                if remaining[index...].starts(with: phrase) {
                    index += phrase.count
                } else {
                    result.append(remaining[index])
                    index += 1
                }
            }
            remaining = result
        }
        return remaining.filter { !fillers.contains($0) && !stopwords.contains($0) }
    }
}
