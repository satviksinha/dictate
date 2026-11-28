import Testing
@testable import DictationCore

@Suite struct TypingRulesTests {
    @Test func capitalisesAtTheStartOfTheBoxAndAfterASentence() {
        #expect(TypingRules.startsSentence(before: nil))
        #expect(TypingRules.startsSentence(before: ""))
        #expect(TypingRules.startsSentence(before: "Hello. "))
        #expect(TypingRules.startsSentence(before: "Really? "))
        #expect(TypingRules.startsSentence(before: "Line one\n"))
        #expect(!TypingRules.startsSentence(before: "Hello "))
        #expect(!TypingRules.startsSentence(before: "Hello."))
        #expect(!TypingRules.startsSentence(before: "e.g"))
    }

    @Test func twoSpacesAfterAWordBecomeAFullStop() {
        #expect(TypingRules.doubleSpaceMakesFullStop(before: "see you "))
        #expect(TypingRules.doubleSpaceMakesFullStop(before: "at 5 "))
        #expect(!TypingRules.doubleSpaceMakesFullStop(before: "see you. "))
        #expect(!TypingRules.doubleSpaceMakesFullStop(before: "see you  "))
        #expect(!TypingRules.doubleSpaceMakesFullStop(before: " "))
        #expect(!TypingRules.doubleSpaceMakesFullStop(before: nil))
    }

    @Test func theWordBeingTypedIsTheLettersBeforeTheCursor() {
        #expect(TypingRules.currentWord(before: "I'm goign") == "goign")
        #expect(TypingRules.currentWord(before: "it's") == "it's")
        #expect(TypingRules.currentWord(before: "done ") == "")
        #expect(TypingRules.currentWord(before: "(hello") == "hello")
        #expect(TypingRules.currentWord(before: nil) == "")
    }
}
