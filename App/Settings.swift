import DictationCore
import Foundation
import Observation

/// User settings, kept in UserDefaults.
@MainActor @Observable
final class Settings {
    @ObservationIgnored private let defaults: UserDefaults

    var cleanerPreference: CleanerPreference {
        didSet { defaults.set(cleanerPreference.rawValue, forKey: "cleanerPreference") }
    }
    /// Minutes the app keeps the microphone open for the keyboard's fallback route after the
    /// last dictation. No longer shown in Settings: the keyboard records by itself, and the home
    /// screen's Listening pill turns the fallback off.
    var sessionMinutes: Int { didSet { defaults.set(sessionMinutes, forKey: "sessionMinutes2") } }
    /// The repo ids of the models whose weights have been downloaded.
    var downloadedModelIDs: Set<String> {
        didSet { defaults.set(downloadedModelIDs.sorted(), forKey: "downloadedModelIDs") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cleanerPreference =
            defaults.string(forKey: "cleanerPreference").flatMap(CleanerPreference.init(rawValue:)) ?? .openModel
        sessionMinutes = defaults.object(forKey: "sessionMinutes2") as? Int ?? 60
        // Before there was a second model, the one downloaded id was kept under "downloadedModelID".
        downloadedModelIDs =
            defaults.stringArray(forKey: "downloadedModelIDs").map(Set.init)
            ?? Set([defaults.string(forKey: "downloadedModelID")].compactMap { $0 })
    }
}
