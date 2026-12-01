import Testing
@testable import DictationCore

@Suite struct DroppedWordsTests {
    private func dropped(_ raw: String, _ cleaned: String) -> [String] {
        DroppedWords.mark(raw: raw, cleaned: cleaned).filter { !$0.kept }.map(\.word)
    }

    @Test func fillersAndStuttersAreMarked() {
        #expect(
            dropped("um so I'm I'm running like ten minutes late", "So I'm running ten minutes late.")
                == ["um", "I'm", "like"])
    }

    @Test func punctuationAndCapitalsAloneDropNothing() {
        #expect(dropped("hey are you free on thursday", "Hey, are you free on Thursday?").isEmpty)
    }

    @Test func everyRawWordIsReturnedInOrder() {
        let marks = DroppedWords.mark(raw: "uh hello  there", cleaned: "Hello there.")
        #expect(marks.map(\.word) == ["uh", "hello", "there"])
        #expect(marks.map(\.kept) == [false, true, true])
    }

    @Test func nothingCleanedKeepsEverything() {
        #expect(dropped("hello there", "hello there").isEmpty)
    }
}
