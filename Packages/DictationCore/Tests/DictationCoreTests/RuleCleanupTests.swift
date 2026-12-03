import Testing
@testable import DictationCore

@Suite struct RuleCleanupTests {
    // MARK: Filler sounds

    @Test func fillerAtTheStartGoesAndTheNextWordTakesItsCapital() {
        #expect(RuleCleanup.clean("Um, let's try saying something.") == "Let's try saying something.")
    }

    @Test func fillerBetweenCommasLeavesOneComma() {
        #expect(RuleCleanup.clean("Yes, uh, I can do that.") == "Yes, I can do that.")
    }

    @Test func fillerThatEndsASentenceHandsItsFullStopBack() {
        #expect(RuleCleanup.clean("That's all I had, um.") == "That's all I had.")
    }

    @Test func fillerLettersInsideWordsStay() {
        #expect(RuleCleanup.clean("The umbrella is under her summer hat.") == "The umbrella is under her summer hat.")
    }

    @Test func aTranscriptThatIsOnlyFillerIsLeftAlone() {
        #expect(RuleCleanup.clean("Um.") == "Um.")
    }

    // MARK: Stutters

    @Test func repeatedSmallWordIsSaidOnce() {
        #expect(RuleCleanup.clean("I I think we should send the the report.") == "I think we should send the report.")
    }

    @Test func repeatedShortPhraseIsSaidOnce() {
        #expect(RuleCleanup.clean("can you can you send me the slides") == "can you send me the slides")
    }

    @Test func repeatAcrossACommaIsSaidOnce() {
        #expect(RuleCleanup.clean("I was, I was thinking about lunch.") == "I was thinking about lunch.")
    }

    @Test func threeInARowBecomeOne() {
        #expect(RuleCleanup.clean("Because the, the, the dashboard is slow.") == "Because the dashboard is slow.")
    }

    @Test func repeatsThatCarryMeaningStay() {
        for kept in [
            "That is very very good.", "No no no, not that one.", "Bye bye.", "I know that that is true.",
            "He had had enough.", "Thank you, thank you.", "Call 5 5 5 1 2 3 4.", "Dial five five five.",
        ] {
            #expect(RuleCleanup.clean(kept) == kept)
        }
    }

    @Test func aWordThatEndsOneClauseAndStartsTheNextStays() {
        for kept in [
            "Depending on you, you can pick either one.", "I'll send it, it should arrive tomorrow.",
            "Thank you you too.", "If you can, can you call me?",
        ] {
            #expect(RuleCleanup.clean(kept) == kept)
        }
    }

    @Test func aPhraseSaidTwiceOnPurposeStays() {
        for kept in [
            "We are switching to speech to speech models now.", "If we can, we can remove the section.",
            "When it is, it is obvious.",
        ] {
            #expect(RuleCleanup.clean(kept) == kept)
        }
    }

    @Test func aPhraseStutteredAcrossACommaIsSaidOnce() {
        #expect(RuleCleanup.clean("Then we can, we can remove the section.") == "Then we can remove the section.")
    }

    @Test func repeatAcrossASentenceEndStays() {
        #expect(RuleCleanup.clean("Is it what I asked for? I think so.") == "Is it what I asked for? I think so.")
        #expect(RuleCleanup.clean("Tell me who. Who was it?") == "Tell me who. Who was it?")
    }

    // MARK: Taking a number, time or day back

    @Test func aTimeTakenBackKeepsOnlyTheSecond() {
        #expect(RuleCleanup.clean("I'll be there at 7 actually no make it 7:30") == "I'll be there at 7:30")
        #expect(RuleCleanup.clean("let's do lunch at 1 no wait 2 at the cafe") == "let's do lunch at 2 at the cafe")
    }

    @Test func aCorrectionWithTheTranscribersPunctuation() {
        #expect(RuleCleanup.clean("I'll be there at 7. Actually, no, make it 7:30.") == "I'll be there at 7:30.")
    }

    @Test func aDayTakenBackKeepsOnlyTheSecond() {
        #expect(
            RuleCleanup.clean("Can you send me the report by Friday, actually no, by Thursday?")
                == "Can you send me the report by Thursday?")
    }

    @Test func aCountWithItsNounTakenBack() {
        #expect(
            RuleCleanup.clean("Book the table for four people, sorry, five people at the Italian place.")
                == "Book the table for five people at the Italian place.")
    }

    @Test func aCorrectionBetweenDifferentKindsOfThingStays() {
        let kept = "I asked for Friday, sorry, 5 of them were late."
        #expect(RuleCleanup.clean(kept) == kept)
    }

    @Test func aQuestionKeepsItsQuestionMarkWhenTheValueIsTakenBack() {
        #expect(
            RuleCleanup.clean("Are you available on Friday at three? No, actually four. Best, Sarah.")
                == "Are you available on Friday at four? Best, Sarah.")
        #expect(RuleCleanup.clean("Can we book 4 people? Sorry, 5 people.") == "Can we book 5 people?")
    }

    @Test func aMarkerWithNothingTakenBackStays() {
        for kept in ["Sorry, I mean it.", "Actually, no, I can't come.", "It costs 5, I mean, that's cheap."] {
            #expect(RuleCleanup.clean(kept) == kept)
        }
    }

    @Test func aPlainNoBetweenNumbersIsAnAnswerNotACorrection() {
        let kept = "Is it 5? No, 6."
        #expect(RuleCleanup.clean(kept) == kept)
    }

    // MARK: The whole thing

    @Test func neverAddsAWord() {
        let raws = [
            "Um, so I I was thinking we could, uh, push the the review to Friday, actually no, Thursday.",
            "Hello, hello. Um, let's try saying something.",
            "can you can you bring some extra boxes on Friday night",
        ]
        for raw in raws {
            let cleaned = RuleCleanup.clean(raw)
            #expect(CleanupGuard.addedContentWords(raw: raw, cleaned: cleaned) == 0)
            #expect(TextStats.words(cleaned).count <= TextStats.words(raw).count)
        }
    }

    @Test func severalFixesInOneMessage() {
        #expect(
            RuleCleanup.clean("Um, so I I was thinking we could, uh, push the the review to Friday, actually no, Thursday.")
                == "So I was thinking we could, push the review to Thursday.")
    }

    @Test func linesAreCleanedSeparatelyAndKept() {
        #expect(RuleCleanup.clean("Um, first line.\n\nthe the second line.") == "First line.\n\nthe second line.")
    }

    @Test func cleanTextComesBackUnchanged() {
        let clean = "The meeting is on Tuesday the 14th of January at 3:15 pm in room 402."
        #expect(RuleCleanup.clean(clean) == clean)
    }

    @Test func theCleanerWrapsTheRules() async throws {
        let cleaner = RuleCleaner()
        #expect(cleaner.name == "rules")
        #expect(try await cleaner.clean("the the plan") { _ in } == "the plan")
    }
}
