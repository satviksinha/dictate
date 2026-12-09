import Foundation
import Testing
@testable import DictationCore

@MainActor @Suite struct DictationSessionTests {
    let transcriber = FakeTranscriber()
    let log = Collector<String>()
    let store: SpyStore
    let finished = Collector<Dictation>()

    init() { store = SpyStore(log: log) }

    private func makeSession(cleaner: (any Cleaner)?, prewarm: @escaping @Sendable () async -> Void = {}) -> DictationSession {
        let session = DictationSession(
            transcriber: transcriber, store: store, cleaner: { cleaner }, prewarm: prewarm)
        let finished = finished
        session.onFinished = { finished.add($0) }
        return session
    }

    private func loggingCleaner(_ output: String) -> FakeCleaner {
        let log = log
        return FakeCleaner { _, _ in
            log.add("clean")
            return output
        }
    }

    @Test func happyPath() async throws {
        let session = makeSession(cleaner: loggingCleaner("Hello there."))
        await session.start()
        guard case .recording = session.state else {
            Issue.record("expected recording, got \(session.state)")
            return
        }
        transcriber.emitPartial("um hello")
        transcriber.finalTextOnStop = "um hello there"
        await session.stop()

        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.rawText == "um hello there")
        #expect(dictation.cleanedText == "Hello there.")
        #expect(dictation.cleanupStatus == .cleaned)
        #expect(dictation.cleanerName == "fake")
        #expect(dictation.cleanupSeconds != nil)
        #expect(dictation.hasAudio)
        #expect(finished.values == [dictation])
        #expect(try store.all() == [dictation])
    }

    @Test func rawIsSavedBeforeCleanupStarts() async {
        let session = makeSession(cleaner: loggingCleaner("Hello there."))
        await session.start()
        transcriber.finalTextOnStop = "um hello there"
        await session.stop()
        #expect(log.values == ["save:pending", "clean", "save:cleaned"])
    }

    @Test func partialsAreWrittenToStore() async {
        let session = makeSession(cleaner: loggingCleaner("One two."))
        await session.start()
        transcriber.emitPartial("one")
        transcriber.emitPartial("one two")
        await session.stop()
        #expect(log.values.prefix(2) == ["partial:one", "partial:one two"])
    }

    @Test func startCallsPrewarm() async {
        let warmed = Collector<Bool>()
        let session = makeSession(cleaner: nil, prewarm: { warmed.add(true) })
        await session.start()
        transcriber.finalTextOnStop = "hello"
        await session.stop()
        #expect(warmed.values == [true])
    }

    @Test func silenceSavesNothing() async throws {
        let session = makeSession(cleaner: loggingCleaner("should not run"))
        await session.start()
        transcriber.finalTextOnStop = "  "
        await session.stop()
        #expect(session.state == .empty)
        #expect(try store.all().isEmpty)
        #expect(finished.values.isEmpty)
        #expect(log.values == ["delete"])
    }

    @Test func streamEndingEarlyIsTreatedAsStop() async {
        let session = makeSession(cleaner: loggingCleaner("Half a thought."))
        await session.start()
        transcriber.emitPartial("half a thought")
        transcriber.endOnItsOwn(final: "half a thought")
        await session.waitUntilSettled()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanedText == "Half a thought.")
    }

    @Test func transcriberErrorKeepsPartial() async throws {
        let session = makeSession(cleaner: loggingCleaner("should not run"))
        await session.start()
        transcriber.emitPartial("keep me")
        transcriber.fail()
        await session.waitUntilSettled()
        let saved = try store.all()
        #expect(saved.count == 1)
        #expect(saved.first?.rawText == "keep me")
        #expect(saved.first?.cleanupStatus == .uncleaned)
        #expect(saved.first?.cleanedText == nil)
        #expect(session.state == .done(saved[0]))
    }

    @Test func transcriberErrorWithNothingHeardFails() async throws {
        let session = makeSession(cleaner: nil)
        await session.start()
        transcriber.fail()
        await session.waitUntilSettled()
        #expect(session.state == .failed("Couldn't hear that. Try again."))
        #expect(try store.all().isEmpty)
    }

    @Test func startFailureIsReported() async {
        transcriber.startError = FakeFailure()
        let session = makeSession(cleaner: nil)
        await session.start()
        #expect(session.state == .failed("Couldn't start recording. Try again."))
    }

    @Test func startFailureMessagesNameTheCause() async {
        for (error, message) in [
            (TranscriberError.microphoneDenied, "Dictate needs the microphone. Turn it on in Settings."),
            (.speechModelUnavailable, "The speech model isn't on this iPhone yet. Connect to the internet once and try again."),
            (.microphoneUnavailable, "The microphone is busy. Try again in a moment."),
            (.speechUnsupported, "This iPhone can't run Apple's on-device speech model, so Dictate can't transcribe on it."),
        ] {
            transcriber.startError = error
            let session = makeSession(cleaner: nil)
            await session.start()
            #expect(session.state == .failed(message))
        }
    }

    @Test func secondStartWhileStartingIsIgnored() async {
        transcriber.holdStart = true
        let session = makeSession(cleaner: nil)
        let first = Task { await session.start() }
        while transcriber.startCalls == 0 { await Task.yield() }
        #expect(session.state == .starting)
        #expect(session.isBusy)
        await session.start()  // must return without starting a second recording
        #expect(transcriber.startCalls == 1)
        transcriber.releaseStart()
        await first.value
        transcriber.finalTextOnStop = "hello"
        await session.stop()
    }

    @Test func rawTextIsOfferedBeforeCleanup() async {
        let log = log
        let session = makeSession(cleaner: loggingCleaner("Hello there."))
        session.onTranscribed = { log.add("raw:\($0)") }
        await session.start()
        transcriber.finalTextOnStop = "um hello there"
        await session.stop()
        #expect(log.values == ["save:pending", "raw:um hello there", "clean", "save:cleaned"])
    }

    @Test func fallbackCleanerNameIsRecorded() async {
        let session = DictationSession(
            transcriber: transcriber, store: store,
            cleaner: { FakeCleaner { _, _ in throw CleanerError.unavailable } },
            fallbackCleaner: { NamedCleaner(name: "second", output: "Hello there.") })
        await session.start()
        transcriber.finalTextOnStop = "um hello there"
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanedText == "Hello there.")
        #expect(dictation.cleanerName == "second")
    }

    @Test func retryOfTheCurrentDictationUpdatesTheScreen() async {
        let outputs = Collector<String>()
        let cleaner = FakeCleaner { _, index in index == 0 ? "" : "Hello there." }
        let session = makeSession(cleaner: cleaner)
        session.onFinished = { outputs.add($0.bestText) }
        await session.start()
        transcriber.finalTextOnStop = "well hello there"
        await session.stop()
        guard case .done(let first) = session.state else {
            Issue.record("expected done")
            return
        }
        #expect(first.cleanupStatus == .uncleaned)
        let retried = await session.retry(first)
        #expect(session.state == .done(retried))
        #expect(retried.cleanedText == "Hello there.")
        #expect(outputs.values == ["well hello there", "Hello there."])
    }

    @Test func retryWhileRecordingDoesNothing() async {
        let session = makeSession(cleaner: loggingCleaner("Hello there."))
        await session.start()
        let stale = makeDictation(raw: "um hello there", cleaned: nil, status: .uncleaned)
        let retried = await session.retry(stale)
        #expect(retried == stale)
        #expect(!log.values.contains("clean"))
        transcriber.finalTextOnStop = "x"
        await session.stop()
    }

    @Test func noCleanerSavesUncleaned() async {
        let session = makeSession(cleaner: nil)
        await session.start()
        transcriber.finalTextOnStop = "well hello there"
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanupStatus == .uncleaned)
        #expect(dictation.cleanedText == nil)
        #expect(dictation.bestText == "well hello there")
        #expect(finished.values.count == 1)
    }

    @Test func withNoModelTheRulesTidyAndAreNamed() async {
        let session = makeSession(cleaner: nil)
        await session.start()
        transcriber.finalTextOnStop = "Um, I I think the the plan works."
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanedText == "I think the plan works.")
        #expect(dictation.cleanupStatus == .cleaned)
        #expect(dictation.cleanerName == "rules")
    }

    @Test func withNoModelAndNothingToFixTheTranscriptStandsUncleaned() async {
        let session = makeSession(cleaner: nil)
        await session.start()
        transcriber.finalTextOnStop = "Hello there."
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanedText == nil)
        #expect(dictation.cleanupStatus == .uncleaned)
        #expect(dictation.cleanerName == nil)
    }

    @Test func rejectedCleanupTidiedByTheRulesIsNamedForThem() async {
        let session = makeSession(cleaner: loggingCleaner(""))
        await session.start()
        transcriber.finalTextOnStop = "the the plan works"
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanedText == "the plan works")
        #expect(dictation.cleanerName == "rules")
        #expect(dictation.rejectionReason == .empty)
    }

    @Test func rejectedCleanupSavesUncleaned() async {
        let session = makeSession(cleaner: loggingCleaner(""))
        await session.start()
        transcriber.finalTextOnStop = "well hello there"
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanupStatus == .uncleaned)
        #expect(dictation.cleanedText == nil)
    }

    @Test func rejectedAttemptIsSavedWithItsReason() async {
        let session = makeSession(cleaner: loggingCleaner("Paris."))
        await session.start()
        transcriber.finalTextOnStop = "what is the capital of France"
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanedText == nil)
        #expect(dictation.rejectedCleanup == "Paris.")
        #expect(dictation.rejectionReason == .addedContent)
    }

    @Test func dictionaryIsAppliedToTheTranscriptBeforeItIsSavedOrCleaned() async {
        let cleaner = FakeCleaner { raw, _ in raw }
        let session = DictationSession(
            transcriber: transcriber, store: store, cleaner: { cleaner },
            correct: { $0.replacingOccurrences(of: "fig ma", with: "Figma") })
        await session.start()
        transcriber.emitPartial("open fig ma")
        guard case .recording(let partial, _) = await settled(session) else {
            Issue.record("expected recording")
            return
        }
        #expect(partial == "open Figma")
        transcriber.finalTextOnStop = "open fig ma now"
        await session.stop()
        guard case .done(let dictation) = session.state else {
            Issue.record("expected done")
            return
        }
        #expect(dictation.rawText == "open Figma now")
        #expect(cleaner.inputs == ["open Figma now"])
    }

    /// Lets the session consume events already emitted.
    private func settled(_ session: DictationSession) async -> SessionState {
        for _ in 0..<50 { await Task.yield() }
        return session.state
    }

    @Test func retryRecleansExistingRaw() async throws {
        let session = makeSession(cleaner: loggingCleaner("Hello there."))
        let stale = makeDictation(raw: "um hello there", cleaned: nil, status: .uncleaned)
        let retried = await session.retry(stale)
        #expect(retried.cleanedText == "Hello there.")
        #expect(retried.cleanupStatus == .cleaned)
        #expect(try store.all() == [retried])
        #expect(transcriber.transcribedFiles.isEmpty)
    }

    @Test func retryLoadsTheChosenModelBeforeCleaning() async {
        // Cleaning again can happen long after the model left memory: a fresh launch, a memory
        // warning, or a different model picked in Settings.
        let log = log
        let session = makeSession(cleaner: loggingCleaner("Hello there."), prewarm: { log.add("prewarm") })
        let stale = makeDictation(raw: "um hello there", cleaned: nil, status: .uncleaned)
        _ = await session.retry(stale)
        #expect(log.values.filter { $0 == "prewarm" || $0 == "clean" } == ["prewarm", "clean"])
    }

    @Test func retryDoesNotWaitForeverForTheModel() async {
        let session = DictationSession(
            transcriber: transcriber, store: store, cleaner: { [log] in
                FakeCleaner { _, _ in
                    log.add("clean")
                    return "Hello there."
                }
            },
            prewarm: { try? await Task.sleep(for: .seconds(60)) }, loadTimeout: .milliseconds(50))
        let stale = makeDictation(raw: "um hello there", cleaned: nil, status: .uncleaned)
        let retried = await session.retry(stale)
        #expect(retried.cleanedText == "Hello there.")
    }

    @Test func retryTranscribesFromAudioWhenRawEmpty() async {
        transcriber.fileTranscript = "um recovered words"
        let session = makeSession(cleaner: loggingCleaner("Recovered words."))
        let orphan = makeDictation(raw: "", cleaned: nil, status: .uncleaned, hasAudio: true)
        let retried = await session.retry(orphan)
        #expect(transcriber.transcribedFiles == [store.audioURL(for: orphan.id)])
        #expect(retried.rawText == "um recovered words")
        #expect(retried.cleanedText == "Recovered words.")
    }

    @Test func deferredCleanupSavesPendingAndSkipsTheCleanerAndPrewarm() async {
        let prewarmed = Collector<Bool>()
        let session = makeSession(cleaner: loggingCleaner("Hello there."), prewarm: { prewarmed.add(true) })
        await session.start(deferCleanup: true)
        transcriber.emitPartial("um hello there")
        await session.stop()
        await Task.yield()

        guard case .done(let dictation) = session.state else {
            Issue.record("expected done, got \(session.state)")
            return
        }
        #expect(dictation.cleanupStatus == .pending)
        #expect(dictation.cleanedText == nil)
        #expect(dictation.rawText == "um hello there")
        #expect(!log.values.contains("clean"))
        #expect(prewarmed.values.isEmpty)
        #expect(finished.values.map(\.id) == [dictation.id])
    }

    @Test func cancelThrowsTheRecordingAway() async {
        let transcribed = Collector<String>()
        let session = makeSession(cleaner: loggingCleaner("Hello."))
        session.onTranscribed = { transcribed.add($0) }
        await session.start(deferCleanup: true)
        transcriber.emitPartial("um never mind")
        await session.cancel()

        #expect(session.state == .idle)
        #expect(log.values.contains("delete"))
        #expect(!log.values.contains { $0.hasPrefix("save:") })
        #expect(finished.values.isEmpty)
        #expect(transcribed.values.isEmpty)
        #expect((try? store.all())?.isEmpty == true)
    }

    @Test func cancelWhenNotRecordingDoesNothing() async {
        let session = makeSession(cleaner: loggingCleaner("Hello."))
        await session.cancel()
        #expect(session.state == .idle)
        #expect(log.values.isEmpty)
    }
}
