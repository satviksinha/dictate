import DictationCore
import SwiftUI
import UIKit

/// Paper in light mode, Ink in dark mode, following the phone. Orange (the icon's #FF8A3D) is
/// the only warm colour: it fills buttons and bars in both, and orange text uses `accentText`,
/// a darker orange on Paper so it stays readable.
enum Theme {
    /// Paper #F3F1EC, Ink #0B0C0E.
    static let background = adaptive(light: 0xF3F1EC, dark: 0x0B0C0E)
    /// Cards: white on Paper, #16181B on Ink.
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x16181B)
    /// The scribe's floor on a half-open iPhone Duo: a shade darker than Paper, or than Ink.
    static let floor = adaptive(light: 0xE9E4DA, dark: 0x16181B)
    static let hairline = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.07) : UIColor(white: 0.07, alpha: 0.08)
    })
    /// Slate #131619 on Paper; the launch video's warm white #F3F1EC on Ink.
    static let text = adaptive(light: 0x131619, dark: 0xF3F1EC)
    static let secondary = adaptive(light: 0x6B7076, dark: 0x8E949B)
    /// Fills: buttons, bars, progress. The same orange in both modes.
    static let accent = Color(hex: 0xFF8A3D)
    /// Orange for text, icons and switches: #C2560F on Paper, #FF9A55 on Ink.
    static let accentText = adaptive(light: 0xC2560F, dark: 0xFF9A55)
    /// Ink on an orange fill, in both modes.
    static let onAccent = Color(hex: 0x131619)

    /// Headings: Apple's New York serif. Everything else stays in SF.
    static func display(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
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

