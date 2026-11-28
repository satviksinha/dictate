import DictationCore
import SwiftUI

/// Slate dark theme. Orange is the only warm colour.
enum Theme {
    static let background = Color(red: 0.075, green: 0.086, blue: 0.098)
    static let surface = Color(red: 0.118, green: 0.129, blue: 0.145)
    static let hairline = Color.white.opacity(0.08)
    static let text = Color(red: 0.91, green: 0.92, blue: 0.93)
    static let secondary = Color(red: 0.60, green: 0.63, blue: 0.66)
    static let accent = Color(red: 1.0, green: 0.54, blue: 0.24)
}

extension Dictation.CleanupStatus {
    /// A short label for results that were not fully cleaned. nil when there is nothing to flag.
    var flag: String? {
        switch self {
        case .cleaned: nil
        case .partlyCleaned: "Partly cleaned"
        case .uncleaned, .pending: "Not cleaned"
        }
    }
}

