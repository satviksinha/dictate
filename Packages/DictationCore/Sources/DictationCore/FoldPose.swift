import Foundation

/// How a folding iPhone is being held, from the size of the glass and the hinge.
public enum FoldPose {
    /// Turned so the fold runs across it, an iPhone Duo's inner screen is 669 points wide and its
    /// outer screen 466, so an old hinge reading on the outer screen never counts.
    public static let innerGlassWidth = 600.0

    /// True when the phone stands half open like a small laptop: the inner screen, turned so the
    /// fold runs across it, and the hinge between 60 and 150 degrees (`hingeAngle` in radians).
    /// `width` and `height` are the whole glass.
    public static func isLaptop(width: Double, height: Double, hingeAngle: Double?) -> Bool {
        guard let hingeAngle, width >= innerGlassWidth, height > width else { return false }
        let degrees = hingeAngle * 180 / .pi
        return degrees >= 60 && degrees <= 150
    }
}
