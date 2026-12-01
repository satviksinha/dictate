import DictationCore
import SwiftUI

/// The app icon's five bars. They rise one by one when `shown` turns true, and can sway
/// gently afterwards, like a voice that keeps talking.
struct BarsMark: View {
    var height: CGFloat = 120
    var color: Color = Theme.accent
    var shown = true
    var swaying = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Bar heights from the icon, as shares of the tallest.
    private static let shares: [CGFloat] = [200, 440, 620, 340, 160].map { $0 / 620 }

    var body: some View {
        TimelineView(.animation(paused: !swaying || reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: height * 0.105) {
                ForEach(0..<5, id: \.self) { index in
                    let sway = swaying && !reduceMotion ? 0.86 + 0.14 * sin(time * 2.4 + Double(index) * 1.3) : 1
                    Capsule()
                        .fill(color)
                        .frame(width: height * 0.16, height: height * Self.shares[index] * sway)
                        .scaleEffect(y: shown ? 1 : 0.08)
                        .opacity(shown ? 1 : 0)
                        .animation(
                            reduceMotion
                                ? .easeOut(duration: 0.2)
                                : .spring(response: 0.45, dampingFraction: 0.55).delay(Double(index) * 0.08),
                            value: shown)
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}

/// Lays words out in lines, like text, so single words can animate in and out.
struct WordFlow: Layout {
    var spacing: CGFloat = 5.5
    var lineSpacing: CGFloat = 1

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = place(subviews, in: width)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = place(subviews, in: bounds.width)
        for (subview, point) in zip(subviews, rows.points) {
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func place(_ subviews: Subviews, in width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + lineHeight)
    }
}

/// What was said, with the words the cleanup removed falling away when `dropped` turns true.
/// The other words stay where they are, so nothing slides across anything else; the caller
/// then fades in the tidied text in place of this view.
struct FillerDrop: View {
    let marks: [DroppedWords.Mark]
    let dropped: Bool
    var font: Font = .title3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        WordFlow {
            ForEach(Array(marks.enumerated()), id: \.offset) { index, mark in
                let gone = dropped && !mark.kept
                Text(mark.word)
                    .font(font)
                    .foregroundStyle(mark.kept ? Theme.text : Theme.secondary)
                    .opacity(gone ? 0 : 1)
                    .offset(y: gone && !reduceMotion ? 18 : 0)
                    .scaleEffect(gone && !reduceMotion ? 0.8 : 1)
                    .animation(
                        reduceMotion
                            ? .easeInOut(duration: 0.2)
                            : .easeIn(duration: 0.32).delay(Double(index % 6) * 0.035),
                        value: dropped)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(marks.filter { $0.kept || !dropped }.map(\.word).joined(separator: " "))
    }
}

/// The bars rising over the app as it opens, then getting out of the way.
struct LaunchIntro: View {
    @State private var shown = false
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !finished {
            ZStack {
                Theme.background.ignoresSafeArea()
                BarsMark(height: 96, shown: shown)
            }
            .transition(.opacity)
            .task {
                guard !reduceMotion else {
                    finished = true
                    return
                }
                shown = true
                try? await Task.sleep(for: .milliseconds(850))
                withAnimation(.easeOut(duration: 0.25)) { finished = true }
            }
        }
    }
}
