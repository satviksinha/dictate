import SwiftUI

/// The scribe: a small white figure with big orange-lined ears that lean in as you speak.
struct ScribeFigure: View {
    enum Mood { case listening, thinking, fixing, pleased, puzzled }

    let level: Float
    let mood: Mood
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || mood != .listening)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let wobble = reduceMotion ? 0 : sin(time * 7) * 2.5 * Double(level)
            let lean = mood == .listening ? 6 + Double(level) * 22 + wobble : mood == .fixing ? 18 : 4
            Canvas { gc, size in
                let s = min(size.width / 300, size.height / 270)
                gc.translateBy(x: (size.width - 300 * s) / 2, y: (size.height - 270 * s) / 2)
                gc.scaleBy(x: s, y: s)
                let ink = GraphicsContext.Shading.color(Theme.text)
                let line = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)

                gc.fill(Path(ellipseIn: CGRect(x: 58, y: 244, width: 184, height: 24)), with: .color(.black.opacity(0.12)))
                for side in [-1.0, 1.0] {
                    var ear = gc
                    let pivot = CGPoint(x: 150 + side * 58, y: 120)
                    ear.translateBy(x: pivot.x, y: pivot.y)
                    ear.rotate(by: .degrees(side * lean))
                    ear.translateBy(x: -pivot.x, y: -pivot.y)
                    let outer = CGRect(x: 150 + side * 88 - 40, y: 24, width: 80, height: 124)
                    ear.fill(Path(ellipseIn: outer), with: .color(Theme.surface))
                    ear.stroke(Path(ellipseIn: outer), with: ink, style: line)
                    ear.fill(Path(ellipseIn: outer.insetBy(dx: 18, dy: 22).offsetBy(dx: 0, dy: 4)), with: .color(Theme.accent))
                }
                var body = Path()
                body.move(to: CGPoint(x: 70, y: 250))
                body.addCurve(to: CGPoint(x: 150, y: 108), control1: CGPoint(x: 64, y: 160), control2: CGPoint(x: 96, y: 108))
                body.addCurve(to: CGPoint(x: 230, y: 250), control1: CGPoint(x: 204, y: 108), control2: CGPoint(x: 236, y: 160))
                body.closeSubpath()
                gc.fill(body, with: .color(Theme.surface))
                gc.stroke(body, with: ink, style: line)

                let look: CGFloat = switch mood {
                case .thinking, .fixing: -8
                case .puzzled: 3
                default: -2
                }
                for x in [126.0, 174.0] {
                    gc.fill(Path(ellipseIn: CGRect(x: x - 9, y: 159 + look, width: 18, height: 18)), with: ink)
                }
                var brows = Path()
                let raised: CGFloat = mood == .fixing || mood == .puzzled ? 10 : 0
                brows.move(to: CGPoint(x: 112, y: 146 - raised))
                brows.addLine(to: CGPoint(x: 134, y: 142 - raised * 1.4))
                brows.move(to: CGPoint(x: 166, y: 142 - raised * 1.4))
                brows.addLine(to: CGPoint(x: 188, y: 146 - raised))
                gc.stroke(brows, with: ink, style: line)

                var mouth = Path()
                switch mood {
                case .thinking, .puzzled:
                    mouth.move(to: CGPoint(x: 136, y: 206))
                    mouth.addLine(to: CGPoint(x: 164, y: 206))
                case .fixing:
                    mouth.addEllipse(in: CGRect(x: 142, y: 198, width: 16, height: 14))
                case .listening, .pleased:
                    mouth.move(to: CGPoint(x: 130, y: 200))
                    mouth.addQuadCurve(to: CGPoint(x: 170, y: 200), control: CGPoint(x: 150, y: mood == .pleased ? 224 : 214))
                }
                gc.stroke(mouth, with: ink, style: line)
            }
        }
        .animation(.easeOut(duration: 0.14), value: level)
        .accessibilityElement()
        .accessibilityLabel("The scribe")
    }
}

/// What the outer screen shows when the phone is closed on a finished dictation: the page folded
/// into a note, already copied.
struct FoldedNote: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 28) {
                ZStack(alignment: .bottomLeading) {
                    Rectangle()
                        .fill(Theme.surface)
                        .shadow(color: .black.opacity(0.14), radius: 16, y: 10)
                    Canvas { gc, size in
                        var folds = Path()
                        folds.move(to: .zero)
                        folds.addLine(to: CGPoint(x: size.width / 2, y: size.height * 0.53))
                        folds.addLine(to: CGPoint(x: size.width, y: 0))
                        gc.stroke(folds, with: .color(Theme.text.opacity(0.12)), lineWidth: 2)
                    }
                    Text(text)
                        .font(.custom("Noteworthy-Light", size: 18))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .padding(20)
                    Rectangle()
                        .fill(Theme.accent)
                        .frame(width: 70, height: 24)
                        .rotationEffect(.degrees(3))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: 290, height: 200)
                .rotationEffect(.degrees(-4))
                .accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text("Copied").font(.title2.weight(.semibold))
                    Text("Paste it anywhere.")
                        .font(.callout)
                        .foregroundStyle(Theme.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(24)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .task {
            try? await Task.sleep(for: .seconds(8))
            dismiss()
        }
    }
}
