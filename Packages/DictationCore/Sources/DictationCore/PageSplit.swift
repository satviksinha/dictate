import Foundation

/// The two pages of an unfolded phone: the history on the left of the fold, whatever is open on
/// the right. Nil on a screen too narrow for two, which shows one page as before.
public struct PageSplit: Sendable, Equatable {
    /// Widths of the two pages, inside the safe area: the room for words.
    public let left: Double
    public let right: Double
    /// Widths from the fold out to each edge of the glass, for what fills a page edge to edge.
    public let leftFrame: Double
    public let rightFrame: Double

    /// The narrowest glass that is split, and the narrowest page worth having.
    static let minimumGlass = 700.0
    static let minimumPage = 300.0

    /// `width` is the width inside the safe area. The fold runs down the middle of the glass, so
    /// an inset on one side (the status strip of an open iPhone Duo) makes that page narrower.
    public init?(width: Double, leadingInset: Double, trailingInset: Double) {
        let glass = width + leadingInset + trailingInset
        let left = glass / 2 - leadingInset
        let right = width - left
        guard glass >= Self.minimumGlass, left >= Self.minimumPage, right >= Self.minimumPage else { return nil }
        self.left = left
        self.right = right
        leftFrame = glass / 2
        rightFrame = glass / 2
    }

    /// How far the right page has come out from the fold, 0 to 1, for a hinge angle in radians.
    /// It follows the hinge only while the hinge moves: the inner screen takes over at about 60
    /// degrees and the page is fully out by 105. At rest the page is out whatever the angle, so a
    /// phone stood half open reads normally. `moving` with no reading yet is the moment the screen
    /// unfolds, before the hinge has spoken.
    public static func reveal(hingeAngle: Double?, moving: Bool) -> Double {
        guard moving else { return 1 }
        guard let hingeAngle else { return 0 }
        let degrees = hingeAngle * 180 / .pi
        return min(1, max(0, (degrees - 60) / 45))
    }
}
