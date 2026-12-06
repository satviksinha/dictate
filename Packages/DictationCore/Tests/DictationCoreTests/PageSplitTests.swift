import Testing

@testable import DictationCore

@Suite struct PageSplitTests {
    @Test func aPhoneScreenIsOnePage() {
        #expect(PageSplit(width: 440, leadingInset: 0, trailingInset: 0) == nil)
    }

    @Test func theClosedDuoIsOnePage() {
        // 466 points across, the camera strip taking 84 on the right.
        #expect(PageSplit(width: 382, leadingInset: 0, trailingInset: 84) == nil)
    }

    @Test func theOpenScreenSplitsAtItsMiddle() {
        let split = PageSplit(width: 951, leadingInset: 0, trailingInset: 0)
        #expect(split?.left == 475.5)
        #expect(split?.right == 475.5)
    }

    @Test func theFoldStaysInTheMiddleOfTheGlassWhenOneSideIsInset() {
        // The open Duo: 951 points of glass, the status strip taking 84 on the right.
        let split = PageSplit(width: 867, leadingInset: 0, trailingInset: 84)
        #expect(split?.left == 475.5)
        #expect(split?.right == 391.5)
    }

    @Test func eachPagesFrameRunsFromTheFoldToTheEdgeOfTheGlass() {
        let split = PageSplit(width: 867, leadingInset: 0, trailingInset: 84)
        #expect(split?.leftFrame == 475.5)
        #expect(split?.rightFrame == 475.5)
    }

    @Test func aLeadingInsetComesOffTheLeftPage() {
        let split = PageSplit(width: 891, leadingInset: 60, trailingInset: 0)
        #expect(split?.left == 415.5)
        #expect(split?.right == 475.5)
    }

    @Test func aPageTooNarrowToReadMeansOnePage() {
        #expect(PageSplit(width: 500, leadingInset: 0, trailingInset: 300) == nil)
    }
}

@Suite struct PageRevealTests {
    private func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    @Test func theRightPageIsTuckedAwayWhenTheInnerScreenTakesOver() {
        #expect(PageSplit.reveal(hingeAngle: radians(60), moving: true) == 0)
        #expect(PageSplit.reveal(hingeAngle: radians(20), moving: true) == 0)
    }

    @Test func itIsOutByTheTimeThePhoneStandsLikeABook() {
        #expect(PageSplit.reveal(hingeAngle: radians(105), moving: true) == 1)
        #expect(PageSplit.reveal(hingeAngle: radians(180), moving: true) == 1)
    }

    @Test func itComesOutWithTheHingeInBetween() {
        #expect(abs(PageSplit.reveal(hingeAngle: radians(82.5), moving: true) - 0.5) < 0.0001)
    }

    @Test func aHingeAtRestShowsThePageWhateverItsAngle() {
        #expect(PageSplit.reveal(hingeAngle: radians(70), moving: false) == 1)
    }

    @Test func unfoldingBeforeTheFirstReadingStartsTuckedAway() {
        #expect(PageSplit.reveal(hingeAngle: nil, moving: true) == 0)
    }

    @Test func aPhoneWithNoHingeShowsThePage() {
        #expect(PageSplit.reveal(hingeAngle: nil, moving: false) == 1)
    }
}
