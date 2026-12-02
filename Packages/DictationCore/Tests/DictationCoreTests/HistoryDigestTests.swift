import Foundation
import Testing
@testable import DictationCore

@Suite struct HistoryDigestTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    let locale = Locale(identifier: "en_GB")
    /// Wednesday 2 December 2026, 12:00 UTC.
    let now = Date(timeIntervalSince1970: 1_796_212_800)

    private func dictation(
        _ raw: String, cleaned: String? = nil, daysAgo: Double = 0, status: Dictation.CleanupStatus = .cleaned,
        seconds: Double? = nil
    ) -> Dictation {
        Dictation(
            createdAt: now.addingTimeInterval(-daysAgo * 86_400), durationSeconds: 5, rawText: raw,
            cleanedText: cleaned, cleanupStatus: status, cleanupSeconds: seconds, hasAudio: false)
    }

    @Test func weekStatsCountTheLastSevenDays() {
        let list = [
            dictation("um so hello there friend", cleaned: "So hello there, friend.", seconds: 2),
            dictation("uh see you soon", cleaned: "See you soon.", daysAgo: 3, seconds: 1),
            dictation("old words here", cleaned: "Old words here.", daysAgo: 9, seconds: 9),
        ]
        let stats = HistoryDigest.week(list, now: now)
        #expect(stats.words == 7)
        #expect(stats.dropped == 2)
        #expect(stats.averageCleanupSeconds == 1.5)
    }

    @Test func weekStatsWithNothingCleaned() {
        let stats = HistoryDigest.week([dictation("hi there", status: .uncleaned)], now: now)
        #expect(stats.words == 2)
        #expect(stats.dropped == 0)
        #expect(stats.averageCleanupSeconds == nil)
    }

    @Test func groupsAreTodayYesterdayWeekdaysThenDates() {
        let list = [
            dictation("a", daysAgo: 0), dictation("b", daysAgo: 0.6), dictation("c", daysAgo: 1),
            dictation("d", daysAgo: 3), dictation("e", daysAgo: 12),
        ]
        let groups = HistoryDigest.days(list, now: now, calendar: calendar, locale: locale)
        #expect(groups.map(\.title) == ["Today", "Yesterday", "Sunday", "20 November"])
        #expect(groups[0].dictations.map(\.rawText) == ["a"])
        #expect(groups[1].dictations.map(\.rawText) == ["b", "c"])
    }

    @Test func summariesSayWhatTheCleanupDid() {
        #expect(HistoryDigest.summary(dictation("um so I'm I'm late", cleaned: "So I'm late.")) == "2 fillers removed")
        #expect(HistoryDigest.summary(dictation("uh hi", cleaned: "Hi.")) == "1 filler removed")
        #expect(HistoryDigest.summary(dictation("so you know we could go", cleaned: "We could go.")) == "3 fillers removed")
        #expect(HistoryDigest.summary(dictation("I mean it was fine", cleaned: "It was fine.")) == "2 fillers removed")
        #expect(HistoryDigest.summary(dictation("friday actually no thursday", cleaned: "Thursday.")) == "3 words removed")
        #expect(HistoryDigest.summary(dictation("hello there", cleaned: "Hello there.")) == "Punctuation fixed")
        #expect(HistoryDigest.summary(dictation("Hello there.", cleaned: "Hello there.")) == "No changes")
        #expect(HistoryDigest.summary(dictation("hello", status: .uncleaned)) == "Not cleaned")
        #expect(HistoryDigest.summary(dictation("hello", status: .pending)) == "Not cleaned")
    }

    @Test func liveFillersAreTheUnmistakableOnes() {
        #expect(HistoryDigest.isFiller("um"))
        #expect(HistoryDigest.isFiller("Uh,"))
        #expect(!HistoryDigest.isFiller("like"))
        #expect(!HistoryDigest.isFiller("so"))
    }
}
