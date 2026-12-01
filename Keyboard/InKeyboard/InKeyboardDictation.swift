import AVFAudio
import DictationCore
import Foundation
import Speech
import UIKit

/// One dictation recorded and transcribed inside the keyboard, with no help from the app.
@MainActor
final class InKeyboardDictation {
    enum Event {
        case started(microphone: String)
        case level(Float)
        case text(String)
        /// Recording could not start or broke off. The keyboard falls back to the app.
        case failed(String)
    }

    var onEvent: ((Event) -> Void)?
    private(set) var startedAt: Date?

    private let capture: WebCapture
    private var speech: LiveSpeech?
    private var startTimeout: Task<Void, Never>?
    /// Fixes names in the transcript, from the app's personal dictionary.
    private var correct: (String) -> String = { $0 }

    /// The keyboard can only record once the user has allowed the microphone in the app, and
    /// only with the speech model on the phone.
    static var isAllowed: Bool {
        AVAudioApplication.shared.recordPermission == .granted && SpeechTranscriber.isAvailable
    }

    /// Longest wait for the microphone before the keyboard gives up on recording here.
    static let startLimit: Duration = .seconds(5)

    init(host: UIView) {
        capture = WebCapture(host: host)
        capture.onEvent = { [weak self] event in self?.handle(event) }
    }

    /// The text heard so far, with the dictionary applied.
    var text: String { correct(speech?.text ?? "") }

    func start(dictionary: PersonalDictionary?) {
        correct = { dictionary?.apply(to: $0) ?? $0 }
        startedAt = nil
        speech = nil
        capture.start()
        startTimeout = Task { [weak self] in
            try? await Task.sleep(for: Self.startLimit)
            guard !Task.isCancelled, let self, self.startedAt == nil else { return }
            await self.capture.stop()
            self.onEvent?(.failed("the microphone didn't start"))
        }
    }

    /// Stops recording and returns the whole transcript.
    func stop() async -> String {
        startTimeout?.cancel()
        await capture.stop()
        let heard = await speech?.finish() ?? ""
        speech = nil
        return correct(heard)
    }

    /// Stops recording at once. Returns what was heard so far.
    @discardableResult
    func cancel() -> String {
        startTimeout?.cancel()
        let heard = text
        speech?.cancel()
        speech = nil
        Task { await capture.stop() }
        return heard
    }

    private func handle(_ event: WebCapture.Event) {
        switch event {
        case .started(let sampleRate, let microphone):
            startTimeout?.cancel()
            startedAt = .now
            speech = LiveSpeech(sampleRate: sampleRate) { [weak self] heard in
                guard let self else { return }
                self.onEvent?(.text(self.correct(heard)))
            }
            onEvent?(.started(microphone: microphone))
        case .chunk(let data):
            onEvent?(.level(Loudness.level(pcm16: data)))
            speech?.append(data)
        case .failed(let reason):
            // The keyboard decides what to do with what was heard, then calls cancel().
            startTimeout?.cancel()
            onEvent?(.failed(reason))
        }
    }
}
