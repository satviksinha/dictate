import DictationCore
import Foundation
import Observation

/// The app's side of keyboard dictation. A keyboard cannot use the microphone, so while
/// "listening" is on the app holds the microphone open in the background, records when the
/// keyboard asks, and hands the transcript back through the shared folder.
@MainActor @Observable
final class KeyboardBridge {
    /// When listening will switch itself off. nil while off.
    private(set) var listeningUntil: Date?
    /// Why listening could not be turned on, to show the user.
    private(set) var problem: String?

    @ObservationIgnored private let session: DictationSession
    @ObservationIgnored private let transcriber: AppleTranscriber?
    @ObservationIgnored private let link: KeyboardLink?
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let store: any DictationStore
    @ObservationIgnored var onStoreChanged: (@MainActor () -> Void)?

    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var commandObserver: DarwinObserver?
    /// True while the dictation on screen was started by the keyboard.
    @ObservationIgnored private(set) var fromKeyboard = false
    /// The start command being served; echoed to the keyboard so it can tell its own answers.
    @ObservationIgnored private var turn: UUID?
    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private var lastWritten: LinkState?

    /// A keyboard recording nobody stops is ended after this long.
    private static let longestRecording: TimeInterval = 5 * 60

    init(
        session: DictationSession, transcriber: AppleTranscriber?, link: KeyboardLink?, settings: Settings,
        store: any DictationStore
    ) {
        self.session = session
        self.transcriber = transcriber
        self.link = link
        self.settings = settings
        self.store = store
        transcriber?.onMicrophoneLost = { [weak self] in
            Task { @MainActor in await self?.stopListening() }
        }
    }

    var isListening: Bool { listeningUntil != nil }

    /// True while the keyboard has a recording starting or running.
    var isRecordingForKeyboard: Bool {
        guard fromKeyboard else { return false }
        switch session.state {
        case .starting, .recording: return true
        default: return false
        }
    }

    func startListening() async {
        guard link != nil else {
            problem = "The keyboard can't reach the app on this install."
            return
        }
        do {
            try await transcriber?.openMicrophone()
        } catch {
            problem = (error as? TranscriberError)?.message ?? "Couldn't open the microphone."
            return
        }
        problem = nil
        extend()
        if ticker == nil {
            commandObserver = DarwinObserver(DictateLink.commandSent) { [weak self] in
                Task { @MainActor in self?.handleCommands() }
            }
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.tick()
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
        publish()
    }

    func stopListening() async {
        guard isListening else { return }
        ticker?.cancel()
        ticker = nil
        commandObserver = nil
        listeningUntil = nil
        if fromKeyboard {
            // A start still under way must finish before it can be stopped.
            await starting?.value
            if case .recording = session.state { await session.stop() }
        }
        await transcriber?.closeMicrophone()
        publish()
    }

    /// A dictation started with the app's own button belongs to the app, not the keyboard.
    func dictationStartedInApp() {
        fromKeyboard = false
    }

    /// Passes the speaker's loudness to the keyboard's waveform while it records.
    func share(level: Float) {
        guard fromKeyboard, isRecordingForKeyboard || level == 0 else { return }
        try? link?.writeLevel(level)
    }

    /// Copies what the keyboard did into the saved dictations: whole dictations it recorded by
    /// itself, and its cleanup of ones the app recorded for it.
    func applyResults() {
        guard let link else { return }
        // Dictations the keyboard recorded by itself arrive whole.
        let recorded = link.takeDictations()
        recorded.forEach { try? store.save($0) }
        let results = link.takeResults()
        if !results.isEmpty, let saved = try? store.all() {
            for result in results {
                guard var dictation = saved.first(where: { $0.id == result.dictationID }) else { continue }
                dictation.apply(result)
                try? store.save(dictation)
            }
        }
        if !recorded.isEmpty || !results.isEmpty { onStoreChanged?() }
    }

    private func extend() {
        listeningUntil = settings.sessionMinutes == 0
            ? .distantFuture : Date.now.addingTimeInterval(TimeInterval(settings.sessionMinutes) * 60)
    }

    private func tick() async {
        handleCommands()
        applyResults()
        if fromKeyboard, case .recording(_, let startedAt) = session.state {
            // Listening must not run out under a recording.
            extend()
            let age = Date.now.timeIntervalSince(startedAt)
            // The keyboard went away without saying stop (its process was ended, or it lost
            // track): nobody is there to finish this recording, so end it. It stays saved.
            let abandoned = age > KeyboardLink.presenceWindow && link?.keyboardPresent(now: .now) == false
            if age > Self.longestRecording || abandoned {
                await session.stop()
                onStoreChanged?()
            }
        }
        if let until = listeningUntil, Date.now > until, !session.isBusy {
            await stopListening()
            return
        }
        publish()
    }

    private func handleCommands() {
        guard isListening, let link else { return }
        for command in link.takeCommands(now: .now) {
            switch command.kind {
            case .start:
                guard !session.isBusy else { continue }
                fromKeyboard = true
                turn = command.id
                extend()
                starting = Task {
                    await session.start(deferCleanup: true)
                    publish()
                }
            case .stop:
                guard fromKeyboard else { continue }
                let starting = starting
                Task {
                    // A stop that arrives while the microphone is still starting waits for it;
                    // otherwise it would be ignored and the recording would run on.
                    await starting?.value
                    await session.stop()
                    extend()
                    onStoreChanged?()
                    publish()
                }
            case .cancel:
                guard fromKeyboard else { continue }
                let starting = starting
                Task {
                    await starting?.value
                    await session.cancel()
                    extend()
                    onStoreChanged?()
                    publish()
                }
            }
        }
    }

    /// Writes what the keyboard should show. The file is rewritten when something changed, and
    /// about once a second regardless so the keyboard can tell the app is still alive.
    private func publish() {
        guard let link else { return }
        var state = LinkState(
            heartbeat: .now, listeningUntil: listeningUntil ?? .distantPast, phase: .idle, text: "")
        if fromKeyboard {
            state.turn = turn
            state.microphone = transcriber.map { _ in AppleTranscriber.microphoneName } ?? "iPhone Microphone"
            switch session.state {
            case .starting:
                state.phase = .recording
            case .recording(let partial, _):
                state.phase = .recording
                state.text = partial
            case .cleaning(let raw, _):
                state.phase = .recording
                state.text = raw
            case .done(let dictation):
                state.phase = .finished
                state.dictationID = dictation.id
                state.text = dictation.rawText
            case .empty:
                state.phase = .finished
            case .failed(let message):
                state.phase = .failed
                state.message = message
            case .idle:
                break
            }
        }
        var comparable = state
        comparable.heartbeat = lastWritten?.heartbeat ?? .distantPast
        let changed = comparable != lastWritten
        guard changed || Date.now.timeIntervalSince(lastWritten?.heartbeat ?? .distantPast) >= 1 else { return }
        try? link.writeState(state)
        lastWritten = state
        if changed { DictateLink.post(DictateLink.stateChanged) }
    }
}
