import Foundation

/// Which cleaner the user would like.
public enum CleanerPreference: String, Codable, Sendable, CaseIterable {
    case openModel
    case apple
}

/// Which cleaner can actually run right now.
public enum CleanerPick: Equatable, Sendable {
    case openModel
    case apple
    case none
}

/// The preferred cleaner when it is usable, else the other one, else none.
/// Dictation never waits on a model: with `.none` the raw transcript is used.
public func pickCleaner(preference: CleanerPreference, openModelReady: Bool, appleAvailable: Bool) -> CleanerPick {
    switch preference {
    case .openModel:
        if openModelReady { return .openModel }
        return appleAvailable ? .apple : .none
    case .apple:
        if appleAvailable { return .apple }
        return openModelReady ? .openModel : .none
    }
}
