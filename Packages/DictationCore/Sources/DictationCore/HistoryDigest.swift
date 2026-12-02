import Foundation

/// What the home screen says about past dictations: this week's numbers, the dictations by day,
/// and a few words on what each cleanup did.
public enum HistoryDigest {
    public struct Week: Equatable, Sendable {
        /// Words in what was typed, cleaned where it was cleaned.
        public var words: Int
        /// Spoken words the cleanup left out: fillers, stutters, words taken back.
        public var dropped: Int
        /// Mean time from stop to clean text, over the dictations that were cleaned.
        public var averageCleanupSeconds: Double?
    }

    public struct Day: Equatable, Sendable {
        public var title: String
        public var dictations: [Dictation]
    }

    /// The last seven days, counted back from `now`.
    public static func week(_ dictations: [Dictation], now: Date) -> Week {
        let recent = dictations.filter { now.timeIntervalSince($0.createdAt) < 7 * 86_400 && $0.createdAt <= now }
        let words = recent.reduce(0) { $0 + TextStats.words($1.bestText).count }
        let dropped = recent.reduce(0) { $0 + droppedWords($1).count }
        let times = recent.filter { $0.cleanedText != nil }.compactMap(\.cleanupSeconds)
        let average = times.isEmpty ? nil : times.reduce(0, +) / Double(times.count)
        return Week(words: words, dropped: dropped, averageCleanupSeconds: average)
    }

    /// Newest first, grouped by day: Today, Yesterday, the weekday within a week, then the date.
    public static func days(
        _ dictations: [Dictation], now: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> [Day] {
        let sorted = dictations.sorted { $0.createdAt > $1.createdAt }
        var days: [Day] = []
        var lastStart: Date?
        for dictation in sorted {
            let start = calendar.startOfDay(for: dictation.createdAt)
            if start != lastStart {
                days.append(Day(title: title(for: start, now: now, calendar: calendar, locale: locale), dictations: []))
                lastStart = start
            }
            days[days.count - 1].dictations.append(dictation)
        }
        return days
    }

    private static func title(for day: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let today = calendar.startOfDay(for: now)
        let daysAgo = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        switch daysAgo {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2..<7:
            formatter.dateFormat = "EEEE"
        default:
            formatter.setLocalizedDateFormatFromTemplate(calendar.isDate(day, equalTo: now, toGranularity: .year) ? "dMMMM" : "dMMMMyyyy")
        }
        return formatter.string(from: day)
    }

    /// A few words on what the cleanup did, for a dictation's card.
    public static func summary(_ dictation: Dictation) -> String {
        guard let cleaned = dictation.cleanedText, dictation.cleanupStatus != .uncleaned,
            dictation.cleanupStatus != .pending
        else { return "Not cleaned" }
        let dropped = droppedWords(dictation)
        if dropped.isEmpty {
            return cleaned == dictation.rawText ? "No changes" : "Punctuation fixed"
        }
        let marks = DroppedWords.mark(raw: dictation.rawText, cleaned: cleaned)
        let allFillers = marks.indices.filter { !marks[$0].kept }.allSatisfy { index in
            isFiller(marks[index].word, broad: true) || repeatsNext(marks, at: index) || inFillerPhrase(marks, at: index)
        }
        let noun = allFillers ? "filler" : "word"
        return "\(dropped.count) \(noun)\(dropped.count == 1 ? "" : "s") removed"
    }

    /// Words with no meaning of their own. `broad` adds words that are fillers only sometimes
    /// ("like", "actually"), which count when the cleanup removed them.
    public static func isFiller(_ word: String, broad: Bool = false) -> Bool {
        let bare = word.lowercased().filter(\.isLetter)
        if ["um", "umm", "uh", "uhh", "uhm", "er", "erm", "ah", "hmm", "mm"].contains(bare) { return true }
        return broad && ["like", "basically", "actually", "literally", "kinda", "so", "well"].contains(bare)
    }

    private static func droppedWords(_ dictation: Dictation) -> [String] {
        guard let cleaned = dictation.cleanedText else { return [] }
        return DroppedWords.mark(raw: dictation.rawText, cleaned: cleaned).filter { !$0.kept }.map(\.word)
    }

    /// Two-word fillers ("you know", "I mean"), both words removed.
    static let fillerPhrases: [[String]] = [["you", "know"], ["i", "mean"], ["sort", "of"], ["kind", "of"]]

    private static func inFillerPhrase(_ marks: [DroppedWords.Mark], at index: Int) -> Bool {
        func bare(_ i: Int) -> String? {
            guard marks.indices.contains(i), !marks[i].kept else { return nil }
            return marks[i].word.lowercased().filter(\.isLetter)
        }
        return fillerPhrases.contains { phrase in
            (bare(index) == phrase[0] && bare(index + 1) == phrase[1]) || (bare(index - 1) == phrase[0] && bare(index) == phrase[1])
        }
    }

    /// A stutter: the word said again straight after.
    private static func repeatsNext(_ marks: [DroppedWords.Mark], at index: Int) -> Bool {
        guard index + 1 < marks.count else { return false }
        func bare(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0 == "'" } }
        return bare(marks[index].word) == bare(marks[index + 1].word)
    }
}
