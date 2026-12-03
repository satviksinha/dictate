import Foundation

/// Turns a raw transcript into a tidied message.
public protocol Cleaner: Sendable {
    /// "mlx:<model id>", "apple" or "rules". Stored with each dictation.
    var name: String { get }

    /// Returns the cleaned text. Calls `onPartial` with the cumulative text so far while generating.
    /// Must stop promptly when its task is cancelled; the pipeline's timeout relies on that.
    func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String
}

public enum CleanerError: Error, Sendable, Equatable {
    case unavailable
    case timedOut
}
