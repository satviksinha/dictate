import AVFoundation
import DictationCore
import Speech

/// Live and file transcription with Apple's on-device SpeechAnalyzer. English is pinned;
/// there is no language detection.
final class AppleTranscriber: Transcriber, @unchecked Sendable {
    private let locale: Locale
    private let lock = NSLock()
    private var current: Run?
    private var microphone: Microphone?
    /// Held while the microphone is being opened, so two callers cannot each open one.
    private let opening = NSLock()
    /// True while the microphone is held open between dictations, for the keyboard.
    private var keepsMicrophoneOpen = false
    /// Called when a held-open microphone is taken away (a call, AirPods, an audio reset).
    var onMicrophoneLost: (@Sendable () -> Void)?
    /// Called about 20 times a second with how loud the speaker is (0 to 1), while recording.
    nonisolated(unsafe) var onLevel: (@Sendable (Float) -> Void)?

    /// The microphone being listened to, as iOS names it: "iPhone Microphone", "AirPods Pro".
    static var microphoneName: String {
        AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName ?? "Microphone"
    }
    /// Why the last start failed, for diagnosis. The thrown error stays the short user-facing one.
    nonisolated(unsafe) static var lastStartFailure = ""
    /// Diagnostics: buffers the microphone delivered, and how many reached a recording.
    nonisolated(unsafe) static var buffersHeard = 0
    nonisolated(unsafe) static var buffersFed = 0

    init(locale: Locale = Locale(identifier: "en-US")) {
        self.locale = locale
    }

    /// Asks for microphone access. Returns false when it was refused.
    static func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    static var microphoneGranted: Bool {
        AVAudioApplication.shared.recordPermission == .granted
    }

    static var microphoneDenied: Bool {
        AVAudioApplication.shared.recordPermission == .denied
    }

    private static func installAssets(for modules: [any SpeechModule]) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
    }

    // MARK: Microphone

    /// Opens the microphone and keeps it open across dictations. iOS does not let a background
    /// app start recording, so the keyboard needs the microphone already running. Audio is
    /// thrown away unless a dictation is in progress.
    func openMicrophone() async throws {
        guard await Self.requestMicrophone() else { throw TranscriberError.microphoneDenied }
        lock.withLock { keepsMicrophoneOpen = true }
        do {
            _ = try ensureMicrophone()
        } catch {
            lock.withLock { keepsMicrophoneOpen = false }
            throw error
        }
    }

    func closeMicrophone() async {
        lock.withLock { keepsMicrophoneOpen = false }
        if lock.withLock({ current }) != nil {
            await stop()
        } else {
            releaseMicrophone()
        }
    }

    var isMicrophoneOpen: Bool { lock.withLock { microphone != nil && keepsMicrophoneOpen } }

    private func ensureMicrophone() throws -> Microphone {
        try opening.withLock { try openIfNeeded() }
    }

    private func openIfNeeded() throws -> Microphone {
        if let open = lock.withLock({ microphone }) { return open }
        let session = AVAudioSession.sharedInstance()
        do {
            // Held open for the keyboard, other audio keeps playing at its own volume: ducking
            // someone's music for minutes on end would be rude. A recording made in the app
            // itself is short, so there other audio is turned down.
            let others: AVAudioSession.CategoryOptions =
                lock.withLock({ keepsMicrophoneOpen }) ? .mixWithOthers : .duckOthers
            try session.setCategory(.playAndRecord, mode: .default, options: [others, .allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            Self.lastStartFailure = "audio session: \(error)"
            throw TranscriberError.microphoneUnavailable
        }
        do {
            let opened = try Microphone()
            opened.onLevel = { [weak self] level in self?.onLevel?(level) }
            // Anything that takes the microphone away ends the recording cleanly, so what was
            // captured is transcribed and saved instead of the screen pretending to record.
            let center = NotificationCenter.default
            let lost: @Sendable (Notification) -> Void = { [weak self] _ in Task { await self?.microphoneWasLost() } }
            opened.observers = [
                center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: nil) {
                    note in
                    let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
                    lost(note)
                },
                // AirPods connecting or disconnecting: the engine stops itself on a route change.
                center.addObserver(
                    forName: .AVAudioEngineConfigurationChange, object: opened.engine, queue: nil, using: lost),
                center.addObserver(
                    forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: nil,
                    using: lost),
            ]
            try opened.start()
            lock.withLock { microphone = opened }
            return opened
        } catch {
            if !(error is TranscriberError) {
                let route = session.currentRoute
                Self.lastStartFailure =
                    "engine start: \(error) inputs=\(route.inputs.map(\.portType.rawValue)) "
                    + "otherAudio=\(session.isOtherAudioPlaying) inputAvailable=\(session.isInputAvailable)"
            }
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw TranscriberError.microphoneUnavailable
        }
    }

    private func releaseMicrophone() {
        guard let open = lock.withLock({ () -> Microphone? in
            defer { microphone = nil }
            return microphone
        }) else { return }
        open.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func microphoneWasLost() async {
        let wasHeldOpen = lock.withLock { () -> Bool in
            defer { keepsMicrophoneOpen = false }
            return keepsMicrophoneOpen
        }
        if lock.withLock({ current }) != nil {
            await stop()
        } else {
            releaseMicrophone()
        }
        if wasHeldOpen { onMicrophoneLost?() }
    }

    // MARK: Live

    func start(writingAudioTo url: URL) async throws -> AsyncThrowingStream<TranscriptEvent, Error> {
        guard await Self.requestMicrophone() else { throw TranscriberError.microphoneDenied }
        guard SpeechTranscriber.isAvailable else { throw TranscriberError.speechModelUnavailable }

        let transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        // iOS fetches its speech model the first time. Offline, that fails here.
        do {
            try await Self.installAssets(for: [transcriber])
        } catch {
            throw TranscriberError.speechModelUnavailable
        }
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        else { throw TranscriberError.speechModelUnavailable }

        let microphone = try ensureMicrophone()
        // From here on the microphone is live: any failure must hand it back.
        do {
            let run = try Run(audioURL: url, inputFormat: microphone.inputFormat, analyzerFormat: analyzerFormat)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            run.analyzer = analyzer
            let (inputs, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
            run.inputContinuation = inputContinuation
            try await analyzer.start(inputSequence: inputs)

            let (events, eventContinuation) = AsyncThrowingStream<TranscriptEvent, Error>.makeStream()
            run.resultsTask = Task {
                var confirmed = ""
                var volatile = ""
                do {
                    for try await result in transcriber.results {
                        if Task.isCancelled { break }
                        let text = String(result.text.characters)
                        if result.isFinal {
                            confirmed += text
                            volatile = ""
                        } else {
                            volatile = text
                        }
                        eventContinuation.yield(.partial(confirmed + volatile))
                    }
                    eventContinuation.yield(.final(confirmed + volatile))
                    eventContinuation.finish()
                } catch {
                    if Task.isCancelled {
                        // Cut short by stop(): what was transcribed so far is the result.
                        eventContinuation.yield(.final(confirmed + volatile))
                        eventContinuation.finish()
                    } else {
                        eventContinuation.finish(throwing: error)
                    }
                }
            }
            // The microphone may have been closed or lost while the analyzer was starting.
            let stillOpen = lock.withLock { () -> Bool in
                guard self.microphone === microphone else { return false }
                current = run
                return true
            }
            guard stillOpen else {
                inputContinuation.finish()
                await analyzer.cancelAndFinishNow()
                run.resultsTask?.cancel()
                throw TranscriberError.microphoneUnavailable
            }
            microphone.setSink(run)
            return events
        } catch {
            if !lock.withLock({ keepsMicrophoneOpen }) { releaseMicrophone() }
            throw error
        }
    }

    func stop() async {
        guard let run = lock.withLock({ () -> Run? in
            defer { current = nil }
            return current
        }) else { return }

        lock.withLock { microphone }?.setSink(nil)
        onLevel?(0)
        if !lock.withLock({ keepsMicrophoneOpen }) { releaseMicrophone() }
        run.inputContinuation?.finish()
        let analyzer = run.analyzer
        if run.hasAudio {
            // Finishing normally takes well under a second. If it stalls, cut it short so the
            // dictation still ends with whatever was transcribed.
            let watchdog = Task {
                try await Task.sleep(for: .seconds(6))
                await analyzer?.cancelAndFinishNow()
            }
            do {
                try await analyzer?.finalizeAndFinishThroughEndOfInput()
            } catch {
                await analyzer?.cancelAndFinishNow()
            }
            watchdog.cancel()
        } else {
            // Stopped before any audio arrived: the analyzer has nothing to finish and can wait
            // for ever, so it is told to give up and nobody waits on it.
            Task { await analyzer?.cancelAndFinishNow() }
        }
        // The results normally end as soon as the analyzer finishes. If they do not, end them here.
        let results = run.resultsTask
        let cutoff = Task {
            try await Task.sleep(for: .seconds(run.hasAudio ? 8 : 1))
            results?.cancel()
        }
        await results?.value
        cutoff.cancel()
    }

    // MARK: File

    func transcribe(fileAt url: URL) async throws -> String {
        guard SpeechTranscriber.isAvailable else { throw TranscriberError.speechModelUnavailable }
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        try await Self.installAssets(for: [transcriber])
        let file = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        let collecting = Task {
            var text = ""
            for try await result in transcriber.results where result.isFinal {
                text += String(result.text.characters)
            }
            return text
        }
        if let lastSample = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: lastSample)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collecting.value
    }
}

/// The audio engine and its tap. Buffers go to the current recording, or nowhere.
private final class Microphone: @unchecked Sendable {
    let engine = AVAudioEngine()
    let inputFormat: AVAudioFormat
    var observers: [NSObjectProtocol] = []
    var onLevel: (@Sendable (Float) -> Void)?
    private let lock = NSLock()
    private var sink: Run?
    private var lastLevelAt: TimeInterval = 0

    init() throws {
        inputFormat = engine.inputNode.outputFormat(forBus: 0)
        // During a phone call the input can report no channels; tapping it would crash.
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            AppleTranscriber.lastStartFailure = "input has no channels: \(inputFormat)"
            throw TranscriberError.microphoneUnavailable
        }
    }

    func setSink(_ run: Run?) {
        lock.withLock { sink = run }
    }

    func start() throws {
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            AppleTranscriber.buffersHeard += 1
            guard let self, let run = self.lock.withLock({ self.sink }) else { return }
            AppleTranscriber.buffersFed += 1
            run.accept(buffer)
            self.measure(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    /// Reports the loudness of a buffer, at most 20 times a second: decibels mapped so that
    /// -50 dB (near silence) is 0 and -10 dB (loud talking) is 1.
    private func measure(_ buffer: AVAudioPCMBuffer) {
        let now = CACurrentMediaTime()
        guard now - lastLevelAt >= 0.05, let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        lastLevelAt = now
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let decibels = 20 * log10(max((sum / Float(count)).squareRoot(), 0.000_01))
        onLevel?(min(max((decibels + 50) / 40, 0), 1))
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}

/// One live recording: the file being written and the analyzer being fed.
private final class Run: @unchecked Sendable {
    private let file: AVAudioFile
    private let converter: AVAudioConverter?
    private let analyzerFormat: AVAudioFormat
    private let inputFormat: AVAudioFormat

    var analyzer: SpeechAnalyzer?
    var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    var resultsTask: Task<Void, Never>?
    /// Set on the audio thread once the first buffer arrives; read after the tap is detached.
    private(set) nonisolated(unsafe) var hasAudio = false

    init(audioURL: URL, inputFormat: AVAudioFormat, analyzerFormat: AVAudioFormat) throws {
        self.analyzerFormat = analyzerFormat
        self.inputFormat = inputFormat
        file = try AVAudioFile(forWriting: audioURL, settings: inputFormat.settings)
        if inputFormat == analyzerFormat {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: inputFormat, to: analyzerFormat) else {
                AppleTranscriber.lastStartFailure = "no converter \(inputFormat) to \(analyzerFormat)"
                throw TranscriberError.microphoneUnavailable
            }
            converter.primeMethod = .none
            self.converter = converter
        }
    }

    /// Called on the audio thread for every buffer while this recording is the microphone's sink.
    func accept(_ buffer: AVAudioPCMBuffer) {
        hasAudio = true
        // Audio goes to disk first, so a failed transcription can be retried from the file.
        try? file.write(from: buffer)
        if let converted = convert(buffer) {
            inputContinuation?.yield(AnalyzerInput(buffer: converted))
        }
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else { return buffer }
        let ratio = analyzerFormat.sampleRate / inputFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: analyzerFormat, frameCapacity: capacity) else { return nil }

        let fed = Flag()
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if fed.isSet {
                status.pointee = .noDataNow
                return nil
            }
            fed.isSet = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }
}

private final class Flag: @unchecked Sendable {
    var isSet = false
}
