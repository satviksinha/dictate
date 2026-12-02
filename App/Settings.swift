import DictationCore
import Foundation
import Observation

/// User settings, kept in UserDefaults.
@MainActor @Observable
final class Settings {
    /// Chosen 2026-11-25 with tools/prompt_lab.py; see docs/superpowers/model-shortlist.md.
    static let defaultOpenModelID = "mlx-community/Qwen3.5-2B-4bit"
    static let defaultOpenModelDownload = "1.7 GB"
    /// The exact commit of the default model. Pinning it means the weights that were tested are
    /// the ones that run, and a downloaded model loads without contacting the network.
    static let defaultOpenModelRevision = "674aaa7240b91e8012fcad5d791b7dfe5ba90207"

    @ObservationIgnored private let defaults: UserDefaults

    var cleanerPreference: CleanerPreference {
        didSet { defaults.set(cleanerPreference.rawValue, forKey: "cleanerPreference") }
    }
    /// Minutes the app keeps the microphone open for the keyboard's fallback route after the
    /// last dictation. No longer shown in Settings: the keyboard records by itself, and the home
    /// screen's Listening pill turns the fallback off.
    var sessionMinutes: Int { didSet { defaults.set(sessionMinutes, forKey: "sessionMinutes2") } }
    var openModelID: String { didSet { defaults.set(openModelID, forKey: "openModelID") } }
    var openModelRevision: String { didSet { defaults.set(openModelRevision, forKey: "openModelRevision") } }
    /// The model id whose weights have been downloaded, if any.
    var downloadedModelID: String? { didSet { defaults.set(downloadedModelID, forKey: "downloadedModelID") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cleanerPreference =
            defaults.string(forKey: "cleanerPreference").flatMap(CleanerPreference.init(rawValue:)) ?? .openModel
        sessionMinutes = defaults.object(forKey: "sessionMinutes2") as? Int ?? 60
        openModelID = defaults.string(forKey: "openModelID") ?? Self.defaultOpenModelID
        openModelRevision = defaults.string(forKey: "openModelRevision") ?? Self.defaultOpenModelRevision
        downloadedModelID = defaults.string(forKey: "downloadedModelID")
    }
}
