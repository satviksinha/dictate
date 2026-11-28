import Foundation
import Testing
@testable import DictationCore

func makeDictation(
    id: UUID = UUID(),
    createdAt: Date = Date(timeIntervalSince1970: 1_800_000_000),
    raw: String = "um hello",
    cleaned: String? = "Hello.",
    status: Dictation.CleanupStatus = .cleaned,
    isTestCase: Bool = false,
    hasAudio: Bool = true
) -> Dictation {
    Dictation(
        id: id, createdAt: createdAt, durationSeconds: 3, rawText: raw, cleanedText: cleaned,
        cleanupStatus: status, cleanerName: "apple", cleanupSeconds: 1.2, expectedText: nil,
        isTestCase: isTestCase, hasAudio: hasAudio)
}

@Test func bestTextPrefersCleaned() {
    #expect(makeDictation(raw: "a", cleaned: "A").bestText == "A")
    #expect(makeDictation(raw: "a", cleaned: nil, status: .uncleaned).bestText == "a")
}

@Test func roundTripsThroughJSON() throws {
    let original = makeDictation()
    let data = try JSONEncoder().encode(original)
    #expect(try JSONDecoder().decode(Dictation.self, from: data) == original)
}

@Test func decodesRecordsSavedBeforeRejectedCleanupExisted() throws {
    let json = """
        {"id":"7F1E0E4B-6B0B-4E0E-9E57-0C1B4C0E7A11","createdAt":800000000,"durationSeconds":3,"rawText":"hi",
         "cleanupStatus":"uncleaned","isTestCase":false,"hasAudio":true}
        """
    let dictation = try JSONDecoder().decode(Dictation.self, from: Data(json.utf8))
    #expect(dictation.rejectedCleanup == nil)
    #expect(dictation.rejectionReason == nil)
}
