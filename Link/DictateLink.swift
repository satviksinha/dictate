import DictationCore
import Foundation

/// Where the app and the keyboard meet: a shared folder for the files, and system-wide
/// notifications to say "look again". Compiled into both.
enum DictateLink {
    /// The app group shared by the app and the keyboard, from the `DictateAppGroup` Info.plist
    /// key, which the build fills in from the bundle prefix in Config/Signing.xcconfig.
    static let group = Bundle.main.object(forInfoDictionaryKey: "DictateAppGroup") as? String ?? "group.dictate"
    static let stateChanged = "\(group).link.state"
    static let commandSent = "\(group).link.command"
    /// Opens the app and turns listening on.
    static let listenURL = URL(string: "dictate://listen")!

    /// nil when the shared folder is unavailable: in the keyboard, that means Full Access is off.
    static var link: KeyboardLink? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group).map {
            KeyboardLink(directory: $0.appendingPathComponent("link", isDirectory: true))
        }
    }

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }
}

/// Listens for one cross-process notification for as long as it is kept alive.
final class DarwinObserver: @unchecked Sendable {
    private let handler: @Sendable () -> Void
    private let name: String

    init(_ name: String, handler: @escaping @Sendable () -> Void) {
        self.name = name
        self.handler = handler
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<DarwinObserver>.fromOpaque(observer).takeUnretainedValue().handler()
            }, name as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
            CFNotificationName(name as CFString), nil)
    }
}
