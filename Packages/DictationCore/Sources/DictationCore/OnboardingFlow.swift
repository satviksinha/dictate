import Foundation

/// The order of the first-run screens, and which of them a given user still needs.
public struct OnboardingFlow: Sendable, Equatable {
    public enum Step: String, Sendable, CaseIterable {
        case welcome, whatItDoes, microphone, firstDictation, keyboardSetup, keyboardPractice, model, done
    }

    /// What is already true on this phone. Steps for things already done are left out.
    public struct Facts: Sendable, Equatable {
        public var microphoneGranted: Bool
        public var keyboardEnabled: Bool
        public var modelReady: Bool

        public init(microphoneGranted: Bool, keyboardEnabled: Bool, modelReady: Bool) {
            self.microphoneGranted = microphoneGranted
            self.keyboardEnabled = keyboardEnabled
            self.modelReady = modelReady
        }
    }

    public private(set) var step: Step

    public init(step: Step = .welcome) {
        self.step = step
    }

    /// Picks up at a step saved before the app was closed. iOS closes the app when Full Access
    /// is switched on, so this is the usual way back from Settings. A saved step that is done
    /// by now gives way to the next one. Nil when nothing readable was saved.
    public init?(resuming saved: String?, _ facts: Facts) {
        guard let saved, let step = Step(rawValue: saved) else { return nil }
        self.step = step
        if !Self.applies(step, facts) { advance(facts) }
    }

    private static func applies(_ step: Step, _ facts: Facts) -> Bool {
        switch step {
        case .microphone: !facts.microphoneGranted
        case .keyboardSetup: !facts.keyboardEnabled
        case .model: !facts.modelReady
        default: true
        }
    }

    public mutating func advance(_ facts: Facts) {
        let order = Step.allCases
        guard let index = order.firstIndex(of: step) else { return }
        step = order[(index + 1)...].first { Self.applies($0, facts) } ?? .done
    }

    public mutating func back(_ facts: Facts) {
        let order = Step.allCases
        guard let index = order.firstIndex(of: step), index > 0 else { return }
        step = order[..<index].last { Self.applies($0, facts) } ?? .welcome
    }

    /// Leaves the current step undone. Without the keyboard there is nothing to practise.
    public mutating func skip(_ facts: Facts) {
        guard canSkip else { return }
        if step == .keyboardSetup { step = .keyboardPractice }
        advance(facts)
    }

    public var canSkip: Bool {
        switch step {
        case .firstDictation, .keyboardSetup, .keyboardPractice, .model: true
        default: false
        }
    }

    public var canGoBack: Bool { step != .welcome && step != .done }

    /// How far along the bar is: nil on the welcome and done screens, which have no bar.
    public var progress: Double? {
        let middle = Step.allCases.filter { $0 != .welcome && $0 != .done }
        guard let index = middle.firstIndex(of: step) else { return nil }
        return Double(index + 1) / Double(middle.count)
    }
}
