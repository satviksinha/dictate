import DictationCore
import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

/// The app's single composition root: owns the store, the models and the session.
@MainActor @Observable
final class AppModel {
    let settings: Settings
    /// One per open model.
    let downloaders: [OpenModel: ModelDownloader]
    let selector: CleanerSelector
    let session: DictationSession
    let dictionary: DictionaryModel
    let bridge: KeyboardBridge
    let onboarding: OnboardingModel
    /// How loud the speaker is right now, 0 to 1. Zero when not recording.
    private(set) var micLevel: Float = 0
    @ObservationIgnored let store: any DictationStore

    private(set) var dictations: [Dictation] = []
    /// Set by the Start dictation intent; the root view starts recording once it is on screen.
    var pendingStart = false
    @ObservationIgnored private var usingFakes = false
    /// Set when the open model was cut off because the app stopped being active mid-cleanup.
    @ObservationIgnored private var cleanupInterrupted = false

    static let shared = AppModel()

    init() {
        let settings = Settings()
        let downloaders = Dictionary(
            uniqueKeysWithValues: OpenModel.allCases.map { ($0, ModelDownloader(settings: settings, model: $0)) })
        let selector = CleanerSelector(settings: settings, downloaders: downloaders)
        self.settings = settings
        self.downloaders = downloaders
        self.selector = selector
        // Setup offers the larger model, as it did before there was a second one.
        onboarding = OnboardingModel(downloader: downloaders[.qwen]!)

        let transcriber: any Transcriber
        var apple: AppleTranscriber?
        let cleaner: @Sendable () async -> (any Cleaner)?
        var fallback: @Sendable () async -> (any Cleaner)? = { nil }
        var root = URL.applicationSupportDirectory.appendingPathComponent("Dictations", isDirectory: true)
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-uiTestFakes") {
                root = FileManager.default.temporaryDirectory.appendingPathComponent("FakeDictations")
                try? FileManager.default.removeItem(at: root)
                transcriber = ScriptedTranscriber()
                cleaner = { ScriptedCleaner() }
                usingFakes = true
            } else {
                let real = AppleTranscriber()
                apple = real
                transcriber = real
                cleaner = { await selector.current() }
                fallback = { await selector.fallback() }
            }
        #else
            let real = AppleTranscriber()
            apple = real
            transcriber = real
            cleaner = { await selector.current() }
            fallback = { await selector.fallback() }
        #endif

        let store = FileDictationStore(root: root)
        self.store = store
        let dictionary = DictionaryModel(url: root.deletingLastPathComponent().appendingPathComponent(
            root.lastPathComponent == "FakeDictations" ? "fake-dictionary.json" : "dictionary.json"))
        self.dictionary = dictionary
        session = DictationSession(
            transcriber: transcriber, store: store, cleaner: cleaner, fallbackCleaner: fallback,
            prewarm: { await selector.prewarm() },
            correct: { dictionary.correct($0) })

        bridge = KeyboardBridge(
            session: session, transcriber: apple, link: DictateLink.link, settings: settings, store: store)

        // Launch housekeeping. Runs before any dictation starts.
        bridge.applyResults()
        _ = try? store.recoverOrphans(now: .now)
        _ = try? store.pruneAudio(now: .now)
        reload()

        NotificationCenter.default.addObserver(forName: StartSignal.notification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated {
                StartSignal.pending = false
                self?.pendingStart = true
            }
        }
        if StartSignal.pending {
            StartSignal.pending = false
            pendingStart = true
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            Task { for downloader in downloaders.values { await downloader.unload() } }
        }

        // The raw transcript is copied the moment recording stops, and replaced by the cleaned
        // text when that is ready. Leaving the app early still leaves something to paste.
        session.onTranscribed = { [weak self] raw in self?.copy(raw) }

        bridge.onStoreChanged = { [weak self] in self?.reload() }

        apple?.onLevel = { [weak self] level in
            Task { @MainActor in self?.showLevel(level) }
        }
        #if DEBUG
            if usingFakes {
                // The scripted transcriber has no microphone: make a level that looks like speech.
                Task { [weak self] in
                    while true {
                        try? await Task.sleep(for: .milliseconds(60))
                        guard let self else { return }
                        if case .recording = self.session.state {
                            self.showLevel(Float.random(in: 0.25...0.85))
                        } else if self.micLevel != 0 {
                            self.showLevel(0)
                        }
                    }
                }
            }
        #endif

        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.appWillResignActive() }
        }
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.appDidBecomeActive() }
        }

        session.onFinished = { [weak self] dictation in
            self?.copy(dictation.bestText)
            self?.reload()
        }
    }

    func downloader(_ model: OpenModel) -> ModelDownloader { downloaders[model]! }

    /// Fetches a model from Settings and makes it the one that cleans: someone who asks for a
    /// model wants it used.
    func download(_ model: OpenModel) {
        settings.cleanerPreference = model.preference
        Task { await downloader(model).download() }
    }

    /// Loads an open model before it is scored. Only one is in memory at a time, so each is
    /// loaded as its turn comes.
    func prepareForEval(_ cleaner: any Cleaner) async {
        for downloader in downloaders.values where downloader.cleaner === (cleaner as AnyObject) {
            await downloader.prewarm()
        }
    }

    /// The cleaners to compare on the test set.
    func evalCleaners() -> [any Cleaner] {
        #if DEBUG
            if usingFakes { return [ScriptedCleaner()] }
        #endif
        return selector.available()
    }

    func reload() {
        dictations = (try? store.all()) ?? []
    }

    /// Copies to this phone only; the text is kept off Universal Clipboard.
    func copy(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true])
    }

    /// True while the recording sheet is up. A dictation started in the app opens it.
    var showsRecorder = false

    func startDictation() {
        guard !session.isBusy else { return }
        bridge.dictationStartedInApp()
        showsRecorder = true
        Task { await session.start() }
    }

    /// Stops recording and throws the dictation away.
    func cancelDictation() {
        Task { await session.cancel() }
    }

    var microphoneName: String { usingFakes ? "iPhone Microphone" : AppleTranscriber.microphoneName }

    private func showLevel(_ level: Float) {
        micLevel = level
        bridge.share(level: level)
    }

    /// The keyboard opens the app with this to turn listening on.
    func open(_ url: URL) {
        guard url.scheme == DictateLink.listenURL.scheme, url.host == DictateLink.listenURL.host else { return }
        Task { await bridge.startListening() }
    }

    /// The open model must be off the GPU before iOS puts the app in the background, so it is
    /// stopped as soon as the app stops being active. Whatever it was cleaning is redone on return.
    private func appWillResignActive() {
        GPUGate.shared.close()
        // Leaving while recording counts too: the recording is stopped on the way out and its
        // cleanup then starts with the open model already blocked.
        if session.isBusy, !bridge.fromKeyboard { cleanupInterrupted = true }
    }

    private func appDidBecomeActive() {
        GPUGate.shared.reopen()
        bridge.applyResults()
        guard cleanupInterrupted else { return }
        cleanupInterrupted = false
        Task {
            await session.waitUntilSettled()
            guard selector.usesOpenModel, !bridge.fromKeyboard, case .done(let dictation) = session.state,
                !(dictation.cleanerName ?? "").hasPrefix("mlx:")
            else { return }
            _ = await retry(dictation)
        }
    }

    /// Called whenever the app becomes active. Starts recording when the Start dictation
    /// intent (Action Button, Control Center, Shortcuts) asked for it. Opening the app on its
    /// own just shows the home screen: the mic is one tap away.
    func autoStartIfNeeded() {
        // The first-run flow decides when the first recording happens.
        if onboarding.isShowing {
            pendingStart = false
            return
        }
        if pendingStart {
            pendingStart = false
            startDictation()
        }
    }

    /// Stops recording and finishes cleanup. Asks iOS for time to finish if the app is left meanwhile.
    func stopDictation() {
        let background = UIApplication.shared.beginBackgroundTask(withName: "Finish dictation")
        Task {
            await session.stop()
            await session.waitUntilSettled()
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    /// A recording started in the app does not continue in the background: leaving ends it and keeps it.
    func appDidEnterBackground() {
        // A recording the keyboard asked for is meant to run in the background.
        guard !bridge.isRecordingForKeyboard else { return }
        if case .recording = session.state { stopDictation() }
    }

    func retry(_ dictation: Dictation) async -> Dictation {
        let result = await session.retry(dictation)
        reload()
        return result
    }

    func save(_ dictation: Dictation) {
        try? store.save(dictation)
        reload()
    }

    func delete(_ dictation: Dictation) {
        try? store.delete(dictation.id)
        reload()
    }

    func clearHistory() {
        guard !session.isBusy else { return }
        try? store.deleteAll()
        session.reset()
        reload()
    }
}
