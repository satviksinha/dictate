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
    }
}
