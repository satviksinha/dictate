import SwiftUI

/// The app's version of the keyboard's waveform: eleven dots that stretch into bars as the
/// speaker gets louder, tallest in the middle, each moving at its own pace.
struct LevelDots: View {
    let level: Float
    var color: Color = Theme.text
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 7) {
                ForEach(0..<11, id: \.self) { index in
                    let centre = 1 - abs(Double(index) - 5) / 5.5
                    let wobble = reduceMotion ? 1 : 0.6 + 0.4 * sin(time * 9 + Double(index) * 1.7)
                    let height = max(5, 40 * Double(level) * (0.3 + 0.7 * centre) * wobble)
                    Capsule().fill(color).frame(width: 5, height: height)
                }
            }
            .frame(height: 44)
        }
        .animation(.easeOut(duration: 0.12), value: level)
        .accessibilityHidden(true)
    }
}
