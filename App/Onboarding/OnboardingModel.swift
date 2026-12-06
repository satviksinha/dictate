import DictationCore
import Foundation
import Observation
import UIKit

/// The first-run flow: which screen is showing and what is already true on this phone.
@MainActor @Observable
final class OnboardingModel {
    private(set) var flow = OnboardingFlow() {
        // iOS closes the app when Full Access is switched on. The step is saved so the flow
        // picks up there, not at the welcome screen.
        didSet { if isShowing { defaults.set(flow.step.rawValue, forKey: Self.stepKey) } }
    }
    var isShowing: Bool
    private(set) var microphoneGranted = false
    private(set) var keyboardEnabled = false
    /// True while the Dictate keyboard is on screen with Full Access.
    private(set) var keyboardOnScreen = false

    private static let stepKey = "onboardingStep"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let downloader: ModelDownloader
    @ObservationIgnored private let usesFakes: Bool
    @ObservationIgnored let guide = SetupGuide()

    init(downloader: ModelDownloader, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.downloader = downloader
        let arguments = ProcessInfo.processInfo.arguments
        usesFakes = arguments.contains("-uiTestFakes")
        // Scripted runs go straight to the app unless they ask for the first-run flow.
        isShowing = usesFakes ? arguments.contains("-onboarding") : !defaults.bool(forKey: "onboardingDone")
        refresh()
        if !usesFakes, let resumed = OnboardingFlow(resuming: defaults.string(forKey: Self.stepKey), facts) {
            flow = resumed
            isShowing = true
        }
        #if DEBUG
            // Scripted runs can open the flow at one step: -onboardingStep keyboardSetup
            if let index = arguments.firstIndex(of: "-onboardingStep"), arguments.count > index + 1,
                let step = OnboardingFlow.Step(rawValue: arguments[index + 1])
            {
                flow = OnboardingFlow(step: step)
                isShowing = true
            }
        #endif
    }

    var step: OnboardingFlow.Step { flow.step }

    /// True when the user asked to see the whole flow again: no step is left out for being done.
    @ObservationIgnored private var showsEveryStep = false

    private var facts: OnboardingFlow.Facts {
        if showsEveryStep { return .init(microphoneGranted: false, keyboardEnabled: false, modelReady: false) }
        return .init(
            microphoneGranted: microphoneGranted, keyboardEnabled: keyboardEnabled, modelReady: downloader.isReady)
    }

    /// Re-reads what the user has set up. Cheap; called on every return to the app and while
    /// the keyboard steps are showing.
    func refresh() {
        // Back in the app: the floating guide has done its job everywhere but its own screen.
        if !(isShowing && flow.step == .keyboardSetup), guide.isFloating { guide.stop() }
        microphoneGranted = usesFakes ? microphoneGranted : AppleTranscriber.microphoneGranted
        let link = DictateLink.link
        keyboardOnScreen = link?.keyboardPresent(now: .now) == true
        keyboardEnabled = KeyboardStatus.isListed || keyboardOnScreen || defaults.bool(forKey: "keyboardConfirmed")
        if keyboardEnabled { defaults.set(true, forKey: "keyboardConfirmed") }
    }

    func advance() { flow.advance(facts) }
    func back() { flow.back(facts) }
    func skip() { flow.skip(facts) }

    func requestMicrophone() async {
        microphoneGranted = usesFakes ? true : await AppleTranscriber.requestMicrophone()
        if microphoneGranted { advance() }
    }

    /// For when iOS doesn't show the keyboard in its list but the user says it's on.
    func confirmKeyboard() {
        defaults.set(true, forKey: "keyboardConfirmed")
        refresh()
        advance()
    }

    func finish() {
        guide.stop()
        defaults.set(true, forKey: "onboardingDone")
        defaults.removeObject(forKey: Self.stepKey)
        isShowing = false
        showsEveryStep = false
        flow = OnboardingFlow()
    }

    /// Opens the flow again: every step from the start (Settings, "Set up again"), or one step
    /// onwards (the home screen's setup card).
    func open(at step: OnboardingFlow.Step = .welcome) {
        showsEveryStep = step == .welcome
        refresh()
        isShowing = true
        flow = OnboardingFlow(step: step)
    }
}

enum KeyboardStatus {
    /// Whether the Dictate keyboard is in iOS's list of enabled keyboards. iOS keeps the list
    /// under "AppleKeyboards"; there is no documented call for it, so the flow never depends
    /// on this alone.
    static var isListed: Bool {
        guard let app = Bundle.main.bundleIdentifier else { return false }
        let keyboards = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String] ?? []
        return keyboards.contains { $0.hasPrefix(app + ".keyboard") }
    }
}
