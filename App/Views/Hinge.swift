import DictationCore
import Observation
import SwiftUI
import UIKit

/// The fold of an iPhone that opens like a book. Nothing is read on a phone without one.
@MainActor @Observable
final class Hinge {
    /// How far open, in radians. Nil until iOS reports it.
    private(set) var angle: Double?
    /// True while the phone is being opened or closed, and for a moment after.
    private(set) var moving = false
    @ObservationIgnored private var settling: Task<Void, Never>?

    fileprivate func report(_ angle: Double?) {
        guard self.angle != angle else { return }
        self.angle = angle
        if angle != nil { move() }
    }

    /// The inner screen has just taken over. iOS reports the angle a moment later.
    func screenUnfolded() { move() }

    private func move() {
        moving = true
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.moving = false
        }
    }
}

/// An unseen view that keeps a `Hinge` up to date while it is on screen.
struct HingeReader: UIViewRepresentable {
    let hinge: Hinge

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        if #available(iOS 27.1, *) {
            view.addInteraction(
                UIHingeInteraction { [hinge] _, update in
                    let angle = update.hinge.map { Double($0.angle) }
                    MainActor.assumeIsolated { hinge.report(angle) }
                })
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

extension EnvironmentValues {
    /// The two pages of an unfolded iPhone. Nil on a screen that shows one.
    @Entry var pages: PageSplit?
    /// How far the right-hand page has come out from the fold, 0 to 1.
    @Entry var pageReveal: Double = 1
}

extension View {
    /// The right-hand page, coming out from under the fold as the phone unfolds.
    func comesOutFromTheFold(_ reveal: Double) -> some View {
        opacity(reveal)
            .offset(x: (reveal - 1) * 56)
            .animation(.smooth(duration: 0.25), value: reveal)
    }
}
