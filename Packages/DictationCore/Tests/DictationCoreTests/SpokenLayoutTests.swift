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

    @Test func aMenuWordInsideAnotherNameDoesNotStartAPath() {
        for kept in [
            "Go to general assembly, then lunch.", "Go to the keyboard shop, then home.",
            "Go to the file, then edit, then save.",
            // A menu in a restaurant.
            "Go to the set menu, then dessert.", "Open the menu, then dessert, then coffee.",
            // Settings that are not the Settings app.
            "In clinical settings then outcomes improve.", "Under these settings then performance drops.",
            "Open settings, then search for wifi.",
        ] {
            #expect(SpokenLayout.apply(kept) == kept)
        }
    }

    @Test func aPathStopsWhereTheInstructionStarts() {
        #expect(
            SpokenLayout.apply("Go to settings, then general, then keyboard, then turn on dictate.")
                == "Go to Settings > General > Keyboard, then turn on dictate.")
        #expect(SpokenLayout.apply("Go to settings then bluetooth then turn it on.") == "Go to Settings > Bluetooth then turn it on.")
        #expect(
            SpokenLayout.apply("Open settings, then storage, then free up space.")
                == "Open Settings > Storage, then free up space.")
    }

    @Test func settingsCanCarryTheNameOfWhatTheyBelongTo() {
        #expect(SpokenLayout.apply("Go to the settings app, then privacy.") == "Go to the Settings App > Privacy.")
        #expect(SpokenLayout.apply("Open account settings, then billing.") == "Open Account Settings > Billing.")
        #expect(SpokenLayout.apply("In settings, then accessibility, then display, there is a toggle.")
            == "In Settings > Accessibility > Display, there is a toggle.")
    }

    @Test func aNameCanHaveAndInIt() {
        #expect(
            SpokenLayout.apply("Under settings, then privacy and security, then location services, turn it off.")
                == "Under Settings > Privacy and Security > Location Services, turn it off.")
        #expect(SpokenLayout.apply("Go to settings, then privacy and security.") == "Go to Settings > Privacy and Security.")
    }

    @Test func aCommaHeardInsideANameDoesNotSplitIt() {
        // How the phone's transcriber wrote "privacy and security" said at normal pace.
        #expect(
            SpokenLayout.apply("Open settings, then privacy, and security, then location services, and turn it off.")
                == "Open Settings > Privacy and Security > Location Services and turn it off.")
    }

    @Test func goingToDoSomethingIsNotGoingSomewhere() {
        let kept = "I was going to edit, then publish, then share it."
        #expect(SpokenLayout.apply(kept) == kept)
    }

    @Test func twoPlacesAfterAnEverydayWordAreNotAPath() {
        for kept in [
            // Departments in a shop.
            "We need to go to display, then lighting, then furniture in that store.",
            "Head to tools, then garden, then paint at the hardware store.",
            "Go to privacy, then security, then compliance with the questions.",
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
