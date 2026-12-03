import Testing
@testable import DictationCore

@Suite struct SpokenLayoutTests {
    // MARK: Menu paths

    @Test func aSpokenMenuPathGetsArrows() {
        #expect(
            SpokenLayout.apply("Go to settings, then general, then keyboard, and turn on dictate.")
                == "Go to Settings > General > Keyboard and turn on dictate.")
    }

    @Test func aPathWithoutCommasGetsArrows() {
        #expect(
            SpokenLayout.apply("go to settings then privacy then microphone and turn it on for the app")
                == "go to Settings > Privacy > Microphone and turn it on for the app")
    }

    @Test func aPathThatEndsTheSentenceKeepsItsFullStop() {
        #expect(SpokenLayout.apply("Open the file menu, then export, then PDF.") == "Open the File menu > Export > PDF.")
    }

    @Test func aPathOfTwoNamesGetsAnArrow() {
        #expect(SpokenLayout.apply("It's under settings and then notifications.") == "It's under Settings > Notifications.")
    }

    @Test func namesOfSeveralWordsAreCapitalised() {
        #expect(
            SpokenLayout.apply("Go to account, then notifications, then email alerts and switch it off.")
                == "Go to Account > Notifications > Email Alerts and switch it off.")
    }

    @Test func aPathTheModelAlreadyLaidOutIsLeftAlone() {
        let done = "Go to Settings > General > Keyboard and turn on Dictate."
        #expect(SpokenLayout.apply(done) == done)
    }

    @Test func thingsDoneOneAfterAnotherAreNotAPath() {
        for kept in [
            "Go to work, then the gym, then home.", "We had dinner, then dessert, then coffee.",
            "Go to the shop, then the bank, then come back.", "Open the door, then wait.",
            "Go to settings, then tell me what you see on the screen.",
            "I'll check the file, then reply.",
        ] {
            #expect(SpokenLayout.apply(kept) == kept)
        }
    }

    @Test func anOrdinarySentenceWithAMenuWordIsNotAPath() {
        for kept in [
            // "then" as an aside, and "general" as an ordinary word.
            "In general, then, prices rise.", "In general then prices rise.",
            // One thing done after another to something that happens to be called a file.
            "Open the file, then edit.", "From the file then copy everything.",
            // What follows "then" is something to do, not a name on a menu.
            "Go to settings, then try again.", "Go to settings, then we'll see.",
            "Open settings, then restart.",
        ] {
            #expect(SpokenLayout.apply(kept) == kept)
        }
    }

    @Test func aLongerPathCanStartAtAnEverydayMenuWord() {
        #expect(SpokenLayout.apply("Click view, then zoom, then actual size.") == "Click View > Zoom > Actual Size.")
    }

    // MARK: Web addresses

    @Test func aSpokenSlashJoinsTheAddress() {
        #expect(SpokenLayout.apply("The form is at example.com slash sign up.") == "The form is at example.com/signup.")
    }

    @Test func aSpaceLeftInsideAnAddressIsClosed() {
        #expect(SpokenLayout.apply("The form is at example.com/sign up.") == "The form is at example.com/signup.")
        #expect(SpokenLayout.apply("Use example.com/log in to get back in.") == "Use example.com/login to get back in.")
    }

    @Test func onlyTheWordAfterTheSlashJoins() {
        #expect(
            SpokenLayout.apply("Go to example.com slash pricing and pick a plan.")
                == "Go to example.com/pricing and pick a plan.")
    }

    @Test func severalSlashesMakeALongerAddress() {
        #expect(
            SpokenLayout.apply("It's on github.com slash example slash Dictate.") == "It's on github.com/example/dictate.")
    }

    @Test func wordsAfterAFinishedAddressStay() {
        for kept in [
            "Check example.com/pricing now.", "I sent it to example.com yesterday.", "The time is 7.30 slash 8.",
            "Use and slash or.", "Read example.com/blog up to the end.",
        ] {
            #expect(SpokenLayout.apply(kept) == kept)
        }
    }

    // MARK: The whole thing

    @Test func plainTextAndLinesComeBackUnchanged() {
        let plain = "I need three things:\n1. Milk\n2. Eggs\n\nThen call me."
        #expect(SpokenLayout.apply(plain) == plain)
    }
}
