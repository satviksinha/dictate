import Foundation
import Testing
@testable import DictationCore

@Suite struct KeyboardLinkTests {
    let link: KeyboardLink
    let now = Date(timeIntervalSince1970: 1_000_000)

    init() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(UUID().uuidString)")
        link = KeyboardLink(directory: directory)
    }

    private func state(heartbeat: Date, until: Date) -> LinkState {
        LinkState(heartbeat: heartbeat, listeningUntil: until, phase: .idle, text: "")
    }

    @Test func noStateFileMeansNotListening() {
        #expect(link.readState() == nil)
    }

    @Test func stateRoundTrips() throws {
        var written = state(heartbeat: now, until: now.addingTimeInterval(60))
        written.phase = .recording
        written.dictationID = UUID()
        written.text = "hello there"
        written.turn = UUID()
        try link.writeState(written)
        #expect(link.readState() == written)
    }

    @Test func listeningNeedsAFreshHeartbeatAndTimeLeft() {
        #expect(state(heartbeat: now.addingTimeInterval(-1), until: now.addingTimeInterval(60)).isListening(now: now))
        // The app died: nobody is refreshing the heartbeat.
        #expect(!state(heartbeat: now.addingTimeInterval(-10), until: now.addingTimeInterval(60)).isListening(now: now))
        #expect(!state(heartbeat: now, until: now.addingTimeInterval(-1)).isListening(now: now))
    }

    @Test func commandsArriveInTheOrderSentAndOnlyOnce() throws {
        try link.send(LinkCommand(kind: .start, sentAt: now))
        try link.send(LinkCommand(kind: .stop, sentAt: now.addingTimeInterval(2)))
        #expect(link.takeCommands(now: now.addingTimeInterval(3)).map(\.kind) == [.start, .stop])
        #expect(link.takeCommands(now: now.addingTimeInterval(3)).isEmpty)
    }

    @Test func staleCommandsAreDropped() throws {
        // A start sent before the app was running must not fire minutes later.
        try link.send(LinkCommand(kind: .start, sentAt: now))
        #expect(link.takeCommands(now: now.addingTimeInterval(120)).isEmpty)
        #expect(link.takeCommands(now: now.addingTimeInterval(1)).isEmpty)
    }

    @Test func resultsAreTakenOnce() throws {
        let id = UUID()
        try link.writeResult(LinkResult(dictationID: id, cleanedText: "Hello.", status: .cleaned, cleanerName: "apple", cleanupSeconds: 2))
        #expect(link.takeResults().map(\.dictationID) == [id])
        #expect(link.takeResults().isEmpty)
    }

    @Test func startRequestIsFreshForHalfAMinute() throws {
        #expect(!link.startRequested(now: now))
        try link.requestStart(at: now)
        #expect(link.startRequested(now: now.addingTimeInterval(20)))
        #expect(!link.startRequested(now: now.addingTimeInterval(40)))
        link.clearStartRequest()
        #expect(!link.startRequested(now: now.addingTimeInterval(1)))
    }

    @Test func keyboardPresenceIsFreshForAFewSeconds() throws {
        // The app ends a keyboard recording when the keyboard stops saying it is there.
        #expect(!link.keyboardPresent(now: now))
        try link.keyboardSeen(at: now)
        #expect(link.keyboardPresent(now: now.addingTimeInterval(2)))
        #expect(!link.keyboardPresent(now: now.addingTimeInterval(10)))
    }

    @Test func voiceLevelRoundTripsAndIsClamped() throws {
        #expect(link.readLevel() == 0)
        try link.writeLevel(0.42)
        #expect(abs(link.readLevel() - 0.42) < 0.0001)
        try link.writeLevel(3)
        #expect(link.readLevel() == 1)
    }

    @Test func stateCarriesTheMicrophoneName() throws {
        var written = state(heartbeat: now, until: now.addingTimeInterval(60))
        written.microphone = "AirPods Pro"
        try link.writeState(written)
        #expect(link.readState()?.microphone == "AirPods Pro")
    }

    @Test func resultUpdatesTheDictation() {
        var dictation = Dictation(createdAt: now, durationSeconds: 3, rawText: "um hello", cleanupStatus: .pending, hasAudio: true)
        dictation.apply(LinkResult(dictationID: dictation.id, cleanedText: "Hello.", status: .cleaned, cleanerName: "apple", cleanupSeconds: 2))
        #expect(dictation.cleanedText == "Hello.")
        #expect(dictation.cleanupStatus == .cleaned)
        #expect(dictation.cleanerName == "apple")
        #expect(dictation.bestText == "Hello.")
    }

    @Test func resultFromACleanupRunKeepsRawWhenRejected() {
        let id = UUID()
        let run = CleanupResult(text: "um hello", status: .uncleaned, rejections: [.addedContent], rejectedOutputs: ["Hi friend"])
        let result = LinkResult(dictationID: id, run: run, cleanerName: "apple", seconds: 1.5)
        #expect(result.cleanedText == nil)
        #expect(result.status == .uncleaned)
        #expect(result.rejectedCleanup == "Hi friend")
        #expect(result.rejectionReason == .addedContent)
    }
}
