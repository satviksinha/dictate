import AppIntents
import Foundation

/// Opens Dictate already recording. Used by the Action Button, Control Center and Shortcuts.
struct StartDictationIntent: AppIntent {
    static let title: LocalizedStringResource = "Start dictation"
    static let description = IntentDescription("Opens Dictate and starts recording.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        StartSignal.raise()
        return .result()
    }
}

/// How the intent tells the running app to start recording.
@MainActor
enum StartSignal {
    static let notification = Notification.Name("dictate.start")
    /// True when a start was requested before anything was listening.
    static var pending = false

    static func raise() {
        pending = true
        NotificationCenter.default.post(name: notification, object: nil)
    }
}
