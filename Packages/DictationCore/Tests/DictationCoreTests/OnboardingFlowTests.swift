import Testing
@testable import DictationCore

@Suite struct OnboardingFlowTests {
    typealias Facts = OnboardingFlow.Facts
    let fresh = Facts(microphoneGranted: false, keyboardEnabled: false, modelReady: false)

    private func walk(_ facts: Facts, from step: OnboardingFlow.Step = .welcome) -> [OnboardingFlow.Step] {
        var flow = OnboardingFlow(step: step)
        var seen = [flow.step]
        while flow.step != .done {
            flow.advance(facts)
            seen.append(flow.step)
        }
        return seen
    }

    @Test func aNewUserSeesEveryStepInOrder() {
        #expect(walk(fresh) == [
            .welcome, .whatItDoes, .microphone, .firstDictation, .keyboardSetup, .keyboardPractice, .model, .done,
        ])
    }

    @Test func stepsAlreadyDoneAreLeftOut() {
        let existing = Facts(microphoneGranted: true, keyboardEnabled: true, modelReady: true)
        #expect(walk(existing) == [.welcome, .whatItDoes, .firstDictation, .keyboardPractice, .done])
    }

    @Test func skippingKeyboardSetupSkipsThePracticeToo() {
        var flow = OnboardingFlow(step: .keyboardSetup)
        flow.skip(fresh)
        #expect(flow.step == .model)
    }

    @Test func skippingOtherStepsMovesOneOn() {
        var flow = OnboardingFlow(step: .firstDictation)
        flow.skip(fresh)
        #expect(flow.step == .keyboardSetup)
        flow = OnboardingFlow(step: .model)
        flow.skip(fresh)
        #expect(flow.step == .done)
    }

    @Test func backReturnsToThePreviousStepThatApplies() {
        let granted = Facts(microphoneGranted: true, keyboardEnabled: false, modelReady: false)
        var flow = OnboardingFlow(step: .firstDictation)
        flow.back(granted)
        #expect(flow.step == .whatItDoes)
        flow.back(granted)
        flow.back(granted)
        #expect(flow.step == .welcome)
    }

    @Test func onlySetupStepsCanBeSkipped() {
        let skippable = OnboardingFlow.Step.allCases.filter { OnboardingFlow(step: $0).canSkip }
        #expect(skippable == [.firstDictation, .keyboardSetup, .keyboardPractice, .model])
    }

    @Test func progressRunsFromTheFirstQuestionToTheLast() {
        #expect(OnboardingFlow(step: .welcome).progress == nil)
        #expect(OnboardingFlow(step: .done).progress == nil)
        let first = OnboardingFlow(step: .whatItDoes).progress ?? 0
        let last = OnboardingFlow(step: .model).progress ?? 0
        #expect(first > 0 && first < last && last == 1)
    }
}

/// iOS closes the app when Full Access is switched on, so the flow has to pick up where it was.
@Suite struct OnboardingFlowResumeTests {
    typealias Facts = OnboardingFlow.Facts
    let fresh = Facts(microphoneGranted: false, keyboardEnabled: false, modelReady: false)

    @Test func resumesAtTheSavedStep() {
        #expect(OnboardingFlow(resuming: "firstDictation", fresh)?.step == .firstDictation)
    }

    @Test func aSavedStepThatIsNowDoneMovesToTheNextOne() {
        let keyboardOn = Facts(microphoneGranted: true, keyboardEnabled: true, modelReady: false)
        #expect(OnboardingFlow(resuming: "keyboardSetup", keyboardOn)?.step == .keyboardPractice)
    }

    @Test func aSavedStepStillToDoStays() {
        let micOnly = Facts(microphoneGranted: true, keyboardEnabled: false, modelReady: false)
        #expect(OnboardingFlow(resuming: "keyboardSetup", micOnly)?.step == .keyboardSetup)
    }

    @Test func nothingSavedOrUnreadableMeansNoResume() {
        #expect(OnboardingFlow(resuming: nil, fresh) == nil)
        #expect(OnboardingFlow(resuming: "notAStep", fresh) == nil)
    }
}
