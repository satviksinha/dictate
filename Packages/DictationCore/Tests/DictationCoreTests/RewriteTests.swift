import Testing
@testable import DictationCore

@Suite struct RewriteTests {
    @Test func everyStyleHasItsOwnInstructions() {
        let all = Rewrite.Style.allCases.map { Rewrite.instructions(for: $0) }
        #expect(Set(all).count == Rewrite.Style.allCases.count)
        #expect(Rewrite.instructions(for: .fix).contains("spelling"))
    }

    @Test func theTextIsWrapped() {
        #expect(Rewrite.user("hi there") == "<text>\nhi there\n</text>")
    }

    @Test func goodRewritesAreAccepted() {
        #expect(Rewrite.accept(original: "i cant come tmrw sorry", rewritten: "I can't come tomorrow, sorry.", style: .fix)
            == "I can't come tomorrow, sorry.")
        #expect(Rewrite.accept(original: "hey can u send it", rewritten: "<text>\nHi, could you send it?\n</text>", style: .formal)
            == "Hi, could you send it?")
    }

    @Test func chattyOrRunawayAnswersAreRefused() {
        #expect(Rewrite.accept(original: "see you soon", rewritten: "", style: .fix) == nil)
        #expect(Rewrite.accept(original: "see you soon", rewritten: "Sure! Here's the rewritten text: See you soon.", style: .fix) == nil)
        #expect(Rewrite.accept(original: "ok", rewritten: String(repeating: "word ", count: 60), style: .formal) == nil)
    }

    @Test func shorterMustBeShorter() {
        #expect(Rewrite.accept(original: "I just wanted to say thanks so much", rewritten: "I just wanted to say thanks so much!", style: .shorter) == nil)
        #expect(Rewrite.accept(original: "I just wanted to say thanks so much", rewritten: "Thanks so much!", style: .shorter) == "Thanks so much!")
    }

    @Test func unchangedTextIsRefused() {
        #expect(Rewrite.accept(original: "Fine.", rewritten: "Fine.", style: .fix) == nil)
    }

    @Test func paragraphBeforeTheCursor() {
        #expect(Rewrite.paragraph(before: "First line\nhey how r u") == "hey how r u")
        #expect(Rewrite.paragraph(before: "no newline here") == "no newline here")
        #expect(Rewrite.paragraph(before: "ends with newline\n") == "")
    }
}
