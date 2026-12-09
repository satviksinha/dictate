import Testing
@testable import DictationCore

@Suite struct CleanerChoiceTests {
    @Test func prefersOpenModelWhenReady() {
        #expect(pickCleaner(preference: .openModel, openModelReady: true, appleAvailable: true) == .openModel)
    }

    @Test func fallsBackToAppleWhileModelIsNotReady() {
        #expect(pickCleaner(preference: .openModel, openModelReady: false, appleAvailable: true) == .apple)
    }

    @Test func usesAppleWhenPreferred() {
        #expect(pickCleaner(preference: .apple, openModelReady: true, appleAvailable: true) == .apple)
    }

    @Test func fallsBackToOpenModelWhenAppleUnavailable() {
        #expect(pickCleaner(preference: .apple, openModelReady: true, appleAvailable: false) == .openModel)
    }

    @Test func modelNotReadyAndAppleUnavailableGivesNone() {
        #expect(pickCleaner(preference: .openModel, openModelReady: false, appleAvailable: false) == .none)
        #expect(pickCleaner(preference: .apple, openModelReady: false, appleAvailable: false) == .none)
        #expect(pickCleaner(preference: .s1Mini, openModelReady: false, appleAvailable: false) == .none)
    }

    @Test func prefersS1MiniWhenReady() {
        #expect(
            pickCleaner(preference: .s1Mini, openModelReady: true, s1MiniReady: true, appleAvailable: true) == .s1Mini)
    }

    @Test func s1MiniNotReadyFallsBackToAppleThenTheOtherOpenModel() {
        #expect(
            pickCleaner(preference: .s1Mini, openModelReady: true, s1MiniReady: false, appleAvailable: true) == .apple)
        #expect(
            pickCleaner(preference: .s1Mini, openModelReady: true, s1MiniReady: false, appleAvailable: false)
                == .openModel)
    }

    @Test func aDownloadedS1MiniIsUsedBeforeNoModelAtAll() {
        #expect(
            pickCleaner(preference: .openModel, openModelReady: false, s1MiniReady: true, appleAvailable: false)
                == .s1Mini)
        #expect(
            pickCleaner(preference: .apple, openModelReady: false, s1MiniReady: true, appleAvailable: false) == .s1Mini)
    }

    @Test func applePreferenceTriesTheLargerOpenModelFirst() {
        #expect(
            pickCleaner(preference: .apple, openModelReady: true, s1MiniReady: true, appleAvailable: false)
                == .openModel)
    }

    @Test func theStoredNameOfTheFirstOpenModelIsUnchanged() {
        // Phones already hold this value from before there was a second open model.
        #expect(CleanerPreference(rawValue: "openModel") == .openModel)
    }
}
