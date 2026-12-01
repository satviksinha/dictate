import Foundation
import Testing
@testable import DictationCore

@Suite struct InKeyboardLinkTests {
    let link: KeyboardLink
    let now = Date(timeIntervalSince1970: 1_000_000)

    init() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(UUID().uuidString)")
        link = KeyboardLink(directory: directory)
    }

    private func dictation(_ text: String, at date: Date) -> Dictation {
        Dictation(
            createdAt: date, durationSeconds: 4, rawText: text, cleanedText: text + ".", cleanupStatus: .cleaned,
            cleanerName: "apple", hasAudio: false)
    }

    @Test func keyboardDictationsAreTakenOnceOldestFirst() throws {
        let later = dictation("second", at: now.addingTimeInterval(10))
        let earlier = dictation("first", at: now)
        try link.writeDictation(later)
        try link.writeDictation(earlier)
        #expect(link.takeDictations() == [earlier, later])
        #expect(link.takeDictations().isEmpty)
    }

    @Test func noDictationsFolderMeansNone() {
        #expect(link.takeDictations().isEmpty)
    }

    @Test func sharedDictionaryRoundTrips() throws {
        #expect(link.readDictionary() == nil)
        let dictionary = PersonalDictionary(entries: [DictionaryEntry(term: "Daniel", heardAs: ["Danielle"])])
        try link.writeDictionary(dictionary)
        #expect(link.readDictionary() == dictionary)
    }
}

@Suite struct LoudnessTests {
    private func pcm(_ amplitude: Double, count: Int = 4096) -> Data {
        var samples = (0..<count).map { i in Int16(amplitude * 32767 * sin(Double(i) * 0.2)) }
        return Data(bytes: &samples, count: count * MemoryLayout<Int16>.size)
    }

    @Test func silenceIsZero() {
        #expect(Loudness.level(pcm16: pcm(0)) == 0)
        #expect(Loudness.level(pcm16: Data()) == 0)
    }

    @Test func loudSpeechIsOne() {
        #expect(Loudness.level(pcm16: pcm(0.5)) == 1)
    }

    @Test func quietSpeechIsPartWay() {
        // An amplitude of 0.01 is about -43 dB RMS: roughly halfway between -60 and -25.
        let level = Loudness.level(pcm16: pcm(0.01))
        #expect(level > 0.3 && level < 0.7)
    }
}

@Suite struct LiveTranscriptTests {
    @Test func volatileTextIsReplacedUntilFinal() {
        var live = LiveTranscript()
        #expect(live.apply("hey so", isFinal: false) == "hey so")
        #expect(live.apply("Hey, so I was", isFinal: false) == "Hey, so I was")
        #expect(live.apply("Hey, so I was thinking.", isFinal: true) == "Hey, so I was thinking.")
        #expect(live.apply(" how about", isFinal: false) == "Hey, so I was thinking. how about")
        #expect(live.apply(" How about lunch?", isFinal: true) == "Hey, so I was thinking. How about lunch?")
        #expect(live.text == "Hey, so I was thinking. How about lunch?")
    }

    @Test func textIsTrimmed() {
        var live = LiveTranscript()
        _ = live.apply("  hello  ", isFinal: true)
        #expect(live.text == "hello")
    }
}
