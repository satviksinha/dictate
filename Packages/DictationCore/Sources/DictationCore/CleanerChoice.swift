import Foundation

/// Which cleaner the user would like.
public enum CleanerPreference: String, Codable, Sendable, CaseIterable {
    /// Qwen3.5 2B. The name is from when it was the only open model, and phones have it stored.
    case openModel
    /// S1-mini by Superwhisper.
    case s1Mini
    case apple
}

/// Which cleaner can actually run right now.
public enum CleanerPick: Equatable, Sendable {
    case openModel
    case s1Mini
    case apple
    case none
}

/// The order cleaners are tried in: the preferred one, then the others.
/// After an open model comes Apple's, which needs no download and no loading.
public func cleanerOrder(preference: CleanerPreference) -> [CleanerPick] {
    switch preference {
    case .openModel: [.openModel, .apple, .s1Mini]
    case .s1Mini: [.s1Mini, .apple, .openModel]
    case .apple: [.apple, .openModel, .s1Mini]
    }
}

/// The preferred cleaner when it is usable, else the next usable one, else none.
/// Dictation never waits on a model: with `.none` the plain rules tidy the transcript.
public func pickCleaner(
    preference: CleanerPreference, openModelReady: Bool, s1MiniReady: Bool = false, appleAvailable: Bool
) -> CleanerPick {
    cleanerOrder(preference: preference).first { pick in
        switch pick {
        case .openModel: openModelReady
        case .s1Mini: s1MiniReady
        case .apple: appleAvailable
        case .none: false
        }
    } ?? .none
}
