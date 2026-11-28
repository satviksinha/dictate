import UIKit

/// A row of dots that stretch into bars as the speaker's voice gets louder, like Wispr Flow's.
/// Quiet: eleven still dots. Speaking: the middle bars rise highest, each moving at its own pace.
final class Waveform: UIView {
    /// 0 (silence) to 1 (loud). Set as often as levels arrive; the view smooths them.
    var level: Float = 0
    /// Dims the dots and lets them breathe slowly, for "tidying up".
    var isWaiting = false { didSet { setNeedsDisplay() } }

    private var shown: CGFloat = 0
    private var link: CADisplayLink?
    private let count = 11

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = true
        accessibilityLabel = "Voice level"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Rises fast, falls gently, so the bars follow speech without flicker.
    @objc private func step() {
        let target = CGFloat(isWaiting ? 0 : level)
        shown = target > shown ? shown + (target - shown) * 0.6 : shown * 0.82 + target * 0.18
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let dot: CGFloat = 5
        let gap: CGFloat = 7
        let total = CGFloat(count) * dot + CGFloat(count - 1) * gap
        var x = bounds.midX - total / 2
        let time = CACurrentMediaTime()
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let ink = UIColor.label.withAlphaComponent(isWaiting ? 0.35 + 0.15 * CGFloat(sin(time * 3)) : 0.95)
        ink.setFill()
        for index in 0..<count {
            let centre = 1 - abs(CGFloat(index) - CGFloat(count - 1) / 2) / (CGFloat(count) / 2)
            let wobble = reduceMotion ? 1 : 0.6 + 0.4 * CGFloat(sin(time * 9 + Double(index) * 1.7))
            let height = max(dot, bounds.height * shown * (0.3 + 0.7 * centre) * wobble)
            let bar = CGRect(x: x, y: bounds.midY - height / 2, width: dot, height: height)
            UIBezierPath(roundedRect: bar, cornerRadius: dot / 2).fill()
            x += dot + gap
        }
    }
}
