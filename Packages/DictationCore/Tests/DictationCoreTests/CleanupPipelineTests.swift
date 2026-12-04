import Foundation
import Testing
@testable import DictationCore

@Suite struct ChunkerTests {
    @Test func shortTextIsOneChunk() {
        #expect(Chunker.chunks("Hello there. How are you?") == ["Hello there. How are you?"])
    }

    @Test func emptyTextHasNoChunks() {
        #expect(Chunker.chunks("  ").isEmpty)
    }

    @Test func splitsAtSentenceEnds() {
        let text = sentences(count: 15, wordsEach: 20)
        let chunks = Chunker.chunks(text)
        #expect(chunks.count == 3)
        #expect(chunks.allSatisfy { TextStats.words($0).count <= Chunker.maxWords })
        #expect(chunks.allSatisfy { $0.hasSuffix(".") })
        #expect(chunks.flatMap(TextStats.words) == TextStats.words(text))
    }

    @Test func splitsOverlongSentence() {
        let text = (0..<250).map { "w\($0)" }.joined(separator: " ")
        let chunks = Chunker.chunks(text)
        #expect(chunks.map { TextStats.words($0).count } == [120, 120, 10])
        #expect(chunks.flatMap(TextStats.words) == TextStats.words(text))
    }
}

@Suite struct CleanupPipelineTests {
    @Test func promptWrapsTranscriptInTags() {
        #expect(CleanupPrompt.user("hi") == "<transcript>\nhi\n</transcript>")
    }

    @Test func promptHasExamplesAndNoneIsAProbe() {
        #expect(CleanupPrompt.examples.count >= 5)
        let probes = Set(InstructionProbes.all.map(\.raw))
        #expect(CleanupPrompt.examples.allSatisfy { !probes.contains($0.transcript) })
        // Every example must itself pass the guard, or the prompt teaches what the guard rejects.
        #expect(CleanupPrompt.examples.allSatisfy { CleanupGuard.check(raw: $0.transcript, cleaned: $0.tidied) == .accept })
    }

    @Test func sanitizeStripsWrappersModelsAdd() {
        #expect(CleanupPrompt.sanitize("<think>\n\n</think>\n\nHello there.") == "Hello there.")
        #expect(CleanupPrompt.sanitize("<transcript>\nHello there.\n</transcript>") == "Hello there.")
        #expect(CleanupPrompt.sanitize("\"Hello there.\"") == "Hello there.")
        #expect(CleanupPrompt.sanitize("She said \"hello\" to me.") == "She said \"hello\" to me.")
    }

    @Test func outputIsSanitizedBeforeTheGuard() async {
        let cleaner = FakeCleaner { _, _ in "<think>\n</think>\n\"Hello there.\"" }
        let result = await CleanupPipeline(cleaner: cleaner).run("um hello there") { _ in }
        #expect(result.text == "Hello there.")
        #expect(result.status == .cleaned)
    }

    @Test func rejectedOutputIsKeptForInspection() async {
        let cleaner = FakeCleaner { _, _ in "Here is a poem about the sea and the sky and the stars above us all tonight." }
        let result = await CleanupPipeline(cleaner: cleaner).run("well hello there") { _ in }
        #expect(result.status == .uncleaned)
        #expect(result.rejectedOutputs == ["Here is a poem about the sea and the sky and the stars above us all tonight."])
    }

    @Test func rejectedOutputFallsBackToTheRules() async {
        let cleaner = FakeCleaner { _, _ in "Here is a poem about the sea and the sky and the stars above us all tonight." }
        let result = await CleanupPipeline(cleaner: cleaner).run("Um, I I think the the plan works.") { _ in }
        #expect(result.text == "I think the plan works.")
        #expect(result.status == .cleaned)
        #expect(result.cleanedByRules)
        #expect(result.rejections.count == 1)
    }

    @Test func failedModelFallsBackToTheRules() async {
        let cleaner = FakeCleaner { _, _ in throw CleanerError.unavailable }
        let result = await CleanupPipeline(cleaner: cleaner).run("can you can you send it") { _ in }
        #expect(result.text == "can you send it")
        #expect(result.cleanedByRules)
    }

    @Test func rulesWithNothingToFixLeaveTheTranscriptUncleaned() async {
        let cleaner = FakeCleaner { _, _ in throw CleanerError.unavailable }
        let result = await CleanupPipeline(cleaner: cleaner).run("Hello there.") { _ in }
        #expect(result == CleanupResult(text: "Hello there.", status: .uncleaned, rejections: []))
        #expect(!result.cleanedByRules)
    }

    @Test func noModelAtAllRunsTheRules() async {
        let result = await CleanupPipeline(cleaner: nil).run("the the plan works") { _ in }
        #expect(result.text == "the plan works")
        #expect(result.status == .cleaned)
        #expect(result.cleanedByRules)
    }

    @Test func acceptedModelOutputIsNotMarkedAsRules() async {
        let cleaner = FakeCleaner { _, _ in "Hello there." }
        let result = await CleanupPipeline(cleaner: cleaner).run("um hello there") { _ in }
        #expect(!result.cleanedByRules)
    }

    @Test func aMenuPathTheModelLeftAsASentenceIsLaidOut() async {
        // What the phone's model returned for this sentence: the words untouched.
        let cleaner = FakeCleaner { raw, _ in raw }
        let result = await CleanupPipeline(cleaner: cleaner, guardLevel: .strict)
            .run("Go to settings, then general, then keyboard, and turn on dictate.") { _ in }
        #expect(result.text == "Go to Settings > General > Keyboard and turn on dictate.")
        #expect(result.status == .cleaned)
        #expect(!result.cleanedByRules)
    }

    @Test func aSpaceTheModelLeftInAnAddressIsClosed() async {
        let cleaner = FakeCleaner { _, _ in "The form is at example.com/sign up." }
        let result = await CleanupPipeline(cleaner: cleaner).run("the form is at example.com slash sign up") { _ in }
        #expect(result.text == "The form is at example.com/signup.")
    }

    @Test func layoutIsDoneWithoutAModelToo() async {
        let result = await CleanupPipeline(cleaner: nil).run("It's under settings and then notifications.") { _ in }
        #expect(result.text == "It's under Settings > Notifications.")
        #expect(result.status == .cleaned)
        #expect(result.cleanedByRules)
    }

    @Test func layoutIsLeftOutWithTheRules() async {
        let cleaner = FakeCleaner { raw, _ in raw }
        let result = await CleanupPipeline(cleaner: cleaner, rules: false)
            .run("It's under settings and then notifications.") { _ in }
        #expect(result.text == "It's under settings and then notifications.")
    }

    @Test func whatTheModelLeftInIsStillTakenOutByTheRules() async {
        // What the phone's model returned for this sentence: the words untouched.
        let cleaner = FakeCleaner { raw, _ in raw }
        let result = await CleanupPipeline(cleaner: cleaner, guardLevel: .strict)
            .run("Book the table for 4 people. Sorry, 5 people at the Italian place.") { _ in }
        #expect(result.text == "Book the table for 5 people at the Italian place.")
        #expect(result.status == .cleaned)
        #expect(!result.cleanedByRules)
    }

    @Test func theRulesKeepTheLayoutTheModelWrote() async {
        let written = "Three things for the trip:\n1. Book the flights\n2. Book the hotel\n\nThen call me."
        let cleaner = FakeCleaner { _, _ in written }
        let result = await CleanupPipeline(cleaner: cleaner)
            .run("three things for the trip book the flights book the hotel then call me") { _ in }
        #expect(result.text == written)
    }

    @Test func arrowsTheModelMadeUpAreNotTyped() async {
        // What the phone's model returned for this sentence.
        let cleaner = FakeCleaner { _, _ in "Go to Keyboard > Home." }
        let result = await CleanupPipeline(cleaner: cleaner, guardLevel: .strict)
            .run("Go to the keyboard shop, then home.") { _ in }
        #expect(result.text == "Go to the keyboard shop, then home.")
        #expect(result.rejections == [.changedLayout])
    }

    @Test func aPathTheModelOverranIsLaidOutByTheRule() async {
        let cleaner = FakeCleaner { _, _ in "Go to Settings > Bluetooth > Turn it on." }
        let result = await CleanupPipeline(cleaner: cleaner, guardLevel: .strict)
            .run("Go to settings, then Bluetooth, then turn it on.") { _ in }
        #expect(result.text == "Go to Settings > Bluetooth, then turn it on.")
    }

    @Test func rulesCanBeLeftOutToMeasureAModelAlone() async {
        let cleaner = FakeCleaner { _, _ in throw CleanerError.unavailable }
        let result = await CleanupPipeline(cleaner: cleaner, rules: false).run("the the plan works") { _ in }
        #expect(result == CleanupResult(text: "the the plan works", status: .uncleaned, rejections: []))
    }

    @Test func cleansShortText() async {
        let cleaner = FakeCleaner { _, _ in "Hello there." }
        let result = await CleanupPipeline(cleaner: cleaner).run("um hello there") { _ in }
        #expect(result == CleanupResult(text: "Hello there.", status: .cleaned, rejections: []))
        #expect(cleaner.inputs == ["um hello there"])
    }

    @Test func trimsWhitespaceFromCleanerOutput() async {
        let cleaner = FakeCleaner { _, _ in "\n Hello there. \n" }
        let result = await CleanupPipeline(cleaner: cleaner).run("um hello there") { _ in }
        #expect(result.text == "Hello there.")
    }

    @Test func guardRejectionFallsBackToRaw() async {
        let cleaner = FakeCleaner { _, _ in "" }
        let result = await CleanupPipeline(cleaner: cleaner).run("well hello there") { _ in }
        #expect(result == CleanupResult(text: "well hello there", status: .uncleaned, rejections: [.empty], rejectedOutputs: [""]))
    }

    @Test func throwingCleanerFallsBackToRaw() async {
        let cleaner = FakeCleaner { _, _ in throw FakeFailure() }
        let result = await CleanupPipeline(cleaner: cleaner).run("well hello there") { _ in }
        #expect(result.text == "well hello there")
        #expect(result.status == .uncleaned)
    }

    @Test func timeoutFallsBackToRaw() async {
        let cleaner = FakeCleaner { _, _ in
            try await Task.sleep(for: .seconds(5))
            return "Too late."
        }
        let clock = ContinuousClock()
        let started = clock.now
        let result = await CleanupPipeline(cleaner: cleaner, chunkTimeout: .milliseconds(50))
            .run("well hello there") { _ in }
        #expect(result.text == "well hello there")
        #expect(result.status == .uncleaned)
        #expect(clock.now - started < .seconds(2))
    }

    @Test func timeoutDoesNotWaitForACleanerThatIgnoresCancellation() async {
        let cleaner = FakeCleaner { _, _ in
            // Deliberately not cancellable, like a model load stuck on the network.
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { continuation.resume() }
            }
            return "Too late."
        }
        let clock = ContinuousClock()
        let started = clock.now
        let result = await CleanupPipeline(cleaner: cleaner, chunkTimeout: .milliseconds(50))
            .run("well hello there") { _ in }
        #expect(result.text == "well hello there")
        #expect(clock.now - started < .seconds(1))
    }

    @Test func fallsBackToSecondCleanerWhenFirstThrows() async {
        let first = FakeCleaner { _, _ in throw CleanerError.unavailable }
        let second = FakeCleaner { _, _ in "Hello there." }
        let result = await CleanupPipeline(cleaner: first, fallback: second).run("um hello there") { _ in }
        #expect(result.text == "Hello there.")
        #expect(result.status == .cleaned)
        #expect(result.usedFallback)
    }

    @Test func guardRejectionDoesNotTryTheFallback() async {
        let first = FakeCleaner { _, _ in "" }
        let second = FakeCleaner { _, _ in "Hello there." }
        let result = await CleanupPipeline(cleaner: first, fallback: second).run("well hello there") { _ in }
        #expect(result.status == .uncleaned)
        #expect(second.inputs.isEmpty)
        #expect(!result.usedFallback)
    }

    @Test func longTextOneChunkFailsIsPartlyCleaned() async {
        let text = sentences(count: 15, wordsEach: 20)
        let chunks = Chunker.chunks(text)
        let cleaner = FakeCleaner { raw, index in
            if index == 1 { throw FakeFailure() }
            return "CLEAN " + raw
        }
        let result = await CleanupPipeline(cleaner: cleaner).run(text) { _ in }
        #expect(result.status == .partlyCleaned)
        #expect(result.text == ["CLEAN " + chunks[0], chunks[1], "CLEAN " + chunks[2]].joined(separator: "\n\n"))
        #expect(cleaner.inputs == chunks)
    }

    @Test func textAtOrUnder150WordsIsNotChunked() async {
        let text = sentences(count: 7, wordsEach: 20)  // 140 words, over Chunker.maxWords
        let cleaner = FakeCleaner { raw, _ in raw }
        _ = await CleanupPipeline(cleaner: cleaner).run(text) { _ in }
        #expect(cleaner.inputs.count == 1)
    }

    @Test func partialsCarryFinishedChunksPlusCurrent() async {
        let text = sentences(count: 15, wordsEach: 20)
        let chunks = Chunker.chunks(text)
        let cleaner = FakeCleaner { raw, _ in raw }
        let partials = Collector<String>()
        let result = await CleanupPipeline(cleaner: cleaner).run(text) { partials.add($0) }
        #expect(partials.values.first == chunks[0])
        #expect(partials.values.last == result.text)
    }
}
