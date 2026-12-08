import Testing
@testable import DictationCore

@Suite struct S1MiniPromptTests {
    @Test func theSystemPromptIsTheModelCardsWordForWord() {
        #expect(
            S1MiniPrompt.system
                == "You are a text normalizer for speech-to-text transcripts. The input begins with a control line specifying the styling, structure, and context settings; clean the transcript to match those settings and output only the cleaned text."
        )
    }

    @Test func theTranscriptFollowsTheControlLineOnItsOwnLine() {
        #expect(
            S1MiniPrompt.user("so um send the report by uh friday")
                == "[Styling: semi-formal] [Structure: prose] [Context: general]\nso um send the report by uh friday")
    }

    @Test func theTranscriptIsNotWrappedInTags() {
        #expect(!S1MiniPrompt.user("hello").contains("<transcript>"))
    }
}
