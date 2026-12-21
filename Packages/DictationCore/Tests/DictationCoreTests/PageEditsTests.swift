import Testing
@testable import DictationCore

@Suite struct PageEditsTests {
    private func show(_ raw: String, _ cleaned: String) -> [String] {
        DroppedWords.edits(raw: raw, cleaned: cleaned).map { edit in
            switch edit.kind {
            case .kept: edit.text
            case .dropped: "-" + edit.text
            case .added: "+" + edit.text
            }
        }
    }

    @Test func correctionsAreStruckAndNewWordsWrittenInPlace() {
        #expect(
            show("can we um meet tuesday no thursday at five", "Can we meet Thursday at 5?")
                == ["Can", "we", "-um", "meet", "-tuesday", "-no", "Thursday", "at", "-five", "+5?"])
    }

    @Test func keptWordsTakeTheTidiedSpelling() {
        #expect(show("hey are you free on thursday", "Hey, are you free on Thursday?")
            == ["Hey,", "are", "you", "free", "on", "Thursday?"])
    }

    @Test func nothingCleanedStrikesEverything() {
        #expect(show("um uh", "") == ["-um", "-uh"])
    }

    @Test func wordsAddedAtTheEndComeLast() {
        #expect(show("see you then", "See you then. Thanks!") == ["See", "you", "then.", "+Thanks!"])
    }

    @Test func theEarlierOfTwoRepeatedWordsIsStruck() {
        #expect(show("I'm I'm late", "I'm late.") == ["-I'm", "I'm", "late."])
    }

    @Test func keptAndDroppedAgreeWithMark() {
        let raw = "so um I think we we should go like now"
        let cleaned = "I think we should go now."
        let fromEdits = DroppedWords.edits(raw: raw, cleaned: cleaned).filter { $0.kind != .added }.map { $0.kind == .kept }
        #expect(fromEdits == DroppedWords.mark(raw: raw, cleaned: cleaned).map(\.kept))
    }
}

@Suite struct FoldPoseTests {
    @Test func halfOpenWithTheFoldAcrossIsALaptop() {
        #expect(FoldPose.isLaptop(width: 669, height: 951, hingeAngle: 100 * .pi / 180))
    }

    @Test func flatOpenIsNot() {
        #expect(!FoldPose.isLaptop(width: 669, height: 951, hingeAngle: .pi))
    }

    @Test func halfOpenLikeABookIsNot() {
        #expect(!FoldPose.isLaptop(width: 951, height: 669, hingeAngle: 100 * .pi / 180))
    }

    @Test func theOuterScreenIsNotEvenWithAnOldReading() {
        #expect(!FoldPose.isLaptop(width: 466, height: 678, hingeAngle: 100 * .pi / 180))
    }

    @Test func noReadingIsNot() {
        #expect(!FoldPose.isLaptop(width: 669, height: 951, hingeAngle: nil))
    }

    @Test func barelyOpenIsNot() {
        #expect(!FoldPose.isLaptop(width: 669, height: 951, hingeAngle: 40 * .pi / 180))
    }
}
