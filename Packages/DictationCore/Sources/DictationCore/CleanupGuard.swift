import Foundation

public enum GuardVerdict: Equatable, Sendable {
    case accept
    case reject(Reason)

    public enum Reason: String, Sendable, Codable {
        /// The model returned nothing.
        case empty
        /// The output has more words than were spoken: the model wrote, answered or obeyed.
        case tooLong
        /// The output contains words that were never spoken: an answer, a translation, a rewrite.
        case addedContent
        /// Spoken words are gone: the model summarised, stopped early or dropped a negation.
        case lostContent
        /// The model wrote a menu path (" > ") where the fixed rules see none, or a longer one.
        case changedLayout
    }
}

/// Decides whether a cleaned text is still the message that was spoken.
/// A cleanup may remove words and add punctuation. It may not add or replace content.
/// When in doubt it rejects: the raw transcript is always a safe result.
public enum CleanupGuard {
    /// Share of content words a long message must keep.
    public static let minRetention = 0.6
    /// Share a short message (3 to 7 content words) must keep.
    public static let minShortRetention = 0.5
    public static let longMessageContentWords = 8
    /// Share a long message must keep at the strict level: a dropped sentence fails this.
    public static let strictRetention = 0.85
    /// The strict share when the result is a list. Laying points out as a list often swallows
    /// the words that announced them ("so here are three things"), which is not a lost message.
    public static let strictListRetention = 0.75

    public enum Level: Sendable {
        case standard
        /// For the keyboard, where the cleaner is Apple's model. It edits more freely than the
        /// open model, so less is forgiven: no lost sentences, and no lists nobody dictated.
        case strict
    }

    private static func arrows(in text: String) -> Int {
        text.components(separatedBy: " > ").count - 1
    }

    public static func check(raw: String, cleaned original: String, level: Level = .standard) -> GuardVerdict {
        // List layout is formatting, not content: "1." and "-" at the start of a line are not
        // words, and the spoken "number one" or "first" they replace is not a lost word.
        let isList = listLines(original) >= 2
        // The counting words are dropped from both sides, so a list that keeps "First," is fine too.
        let cleaned = isList ? TextStats.withoutEnumerators(withoutListMarkers(original)) : original
        let raw = isList ? TextStats.withoutEnumerators(raw) : raw
        let cleanedWords = TextStats.words(cleaned)
        if cleanedWords.isEmpty { return .reject(.empty) }

        // Menu paths are `SpokenLayout`'s job, which writes them the same way every time. A
        // model that adds arrows of its own has turned a sentence into a path ("Go to General
        // Assembly > Lunch") or run a path on into the instruction ("> Turn it on").
        if arrows(in: original) > arrows(in: SpokenLayout.apply(raw)) { return .reject(.changedLayout) }

        let rawWordCount = TextStats.words(raw).count
        let slack = max(2, rawWordCount / 20)
        if cleanedWords.count > rawWordCount + slack { return .reject(.tooLong) }

        // New content words: none allowed in a short message, one per ten in a long one.
        let rawContent = TextStats.contentWords(raw)
        if addedContentWords(raw: raw, cleaned: cleaned) > rawContent.count / 10 {
            return .reject(.addedContent)
        }

        if !rawContent.isEmpty {
            let kept = retention(raw: raw, cleaned: cleaned)
            let corrected = TextStats.hasCorrectionMarker(raw)
            let isLong = rawContent.count >= longMessageContentWords
            // A self-correction legitimately drops words, so it gets a looser floor.
            let floor: Double
            switch (isLong, corrected) {
            case (true, false):
                floor = level == .strict ? (isList ? strictListRetention : strictRetention) : minRetention
            case (true, true): floor = minRetention / 2
            case (false, false): floor = rawContent.count >= 3 ? minShortRetention : .leastNonzeroMagnitude
            case (false, true): floor = .leastNonzeroMagnitude
            }
            if kept < floor { return .reject(.lostContent) }

            if !corrected, TextStats.negationCount(cleaned) < TextStats.negationCount(raw) {
                return .reject(.lostContent)
            }
        }
        return .accept
    }

    /// Share of the raw content words (counted with repeats) that survive in the cleaned text.
    public static func retention(raw: String, cleaned: String) -> Double {
        let rawWords = TextStats.contentWords(raw)
        guard !rawWords.isEmpty else { return 1 }
        var available = counts(TextStats.contentWords(cleaned))
        var kept = 0
        for word in rawWords where (available[word] ?? 0) > 0 {
            available[word]! -= 1
            kept += 1
        }
        return Double(kept) / Double(rawWords.count)
    }

    /// Content words in the cleaned text (counted with repeats) that were not spoken.
    public static func addedContentWords(raw: String, cleaned: String) -> Int {
        var available = counts(TextStats.contentWords(raw))
        var added = 0
        for word in TextStats.contentWords(cleaned) {
            if (available[word] ?? 0) > 0 {
                available[word]! -= 1
            } else {
                added += 1
            }
        }
        return added
    }

    /// Lines that start like a list item: "1.", "2)", "-" or "•".
    static func listLines(_ text: String) -> Int {
        text.split(separator: "\n").filter {
            $0.trimmingCharacters(in: .whitespaces).range(of: #"^(\d+[.)]|[-•*])\s"#, options: .regularExpression) != nil
        }.count
    }

    static func withoutListMarkers(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?m)^\s*(\d+[.)]|[-•*])\s"#, with: "", options: .regularExpression)
    }

    private static func counts(_ words: [String]) -> [String: Int] {
        var result: [String: Int] = [:]
        for word in words { result[word, default: 0] += 1 }
        return result
    }
}
