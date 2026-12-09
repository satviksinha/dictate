import Foundation
import Observation

public enum SessionState: Sendable, Equatable {
    case idle
    /// Start was requested; the microphone is not live yet.
    case starting
    case recording(partial: String, startedAt: Date)
    case cleaning(raw: String, partial: String)
    case done(Dictation)
    /// Nothing was said.
    case empty
    /// A message to show the user.
    case failed(String)
}

/// One dictation from tap to text: record, save the raw transcript, clean, save again.
@MainActor @Observable
public final class DictationSession {
    public private(set) var state: SessionState = .idle
    /// Called once per finished dictation that has text. The app copies to the clipboard here.
    @ObservationIgnored public var onFinished: (@MainActor (Dictation) -> Void)?
    /// Called with the raw transcript as soon as it is saved, before cleanup. The app copies it,
    /// so there is always something to paste if the user leaves before cleanup ends.
    @ObservationIgnored public var onTranscribed: (@MainActor (String) -> Void)?

    @ObservationIgnored private let transcriber: any Transcriber
    @ObservationIgnored private let store: any DictationStore
    @ObservationIgnored private let cleaner: @Sendable () async -> (any Cleaner)?
    @ObservationIgnored private let fallbackCleaner: @Sendable () async -> (any Cleaner)?
    @ObservationIgnored private let prewarm: @Sendable () async -> Void
    @ObservationIgnored private let loadTimeout: Duration
    @ObservationIgnored private let correct: @Sendable (String) -> String
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var processing: Task<Void, Never>?
    /// Set by `cancel()`: the recording in progress is thrown away instead of saved.
    @ObservationIgnored private var discarding = false

    public init(
        transcriber: any Transcriber, store: any DictationStore,
        cleaner: @escaping @Sendable () async -> (any Cleaner)?,
        fallbackCleaner: @escaping @Sendable () async -> (any Cleaner)? = { nil },
        prewarm: @escaping @Sendable () async -> Void = {},
        /// The longest a second cleanup waits for the model to load.
        loadTimeout: Duration = .seconds(20),
        /// Fixes the transcript before it is shown, saved or cleaned. The app applies the
        /// personal dictionary here.
        correct: @escaping @Sendable (String) -> String = { $0 },
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.transcriber = transcriber
        self.store = store
        self.cleaner = cleaner
        self.fallbackCleaner = fallbackCleaner
        self.prewarm = prewarm
        self.loadTimeout = loadTimeout
        self.correct = correct
        self.now = now
    }

    public var isBusy: Bool {
        switch state {
        case .starting, .recording, .cleaning: true
        default: false
        }
    }

    /// `deferCleanup` is for dictations started from the keyboard while the app is in the
    /// background, where the open model cannot run: the transcript is saved as pending and the
    /// keyboard does the cleanup.
    public func start(deferCleanup: Bool = false) async {
        guard !isBusy else { return }
        // Set before the first suspension, so a second call cannot slip in while the mic starts.
        state = .starting
        let id = UUID()
        let startedAt = now()
        let events: AsyncThrowingStream<TranscriptEvent, Error>
        do {
            events = try await transcriber.start(writingAudioTo: store.audioURL(for: id))
        } catch {
            try? store.delete(id)
            state = .failed((error as? TranscriberError)?.message ?? "Couldn't start recording. Try again.")
            return
        }
        state = .recording(partial: "", startedAt: startedAt)
        if !deferCleanup {
            let prewarm = prewarm
            Task { await prewarm() }
        }
        processing = Task { [weak self] in
            await self?.consume(events, id: id, startedAt: startedAt, deferCleanup: deferCleanup)
        }
    }

    /// Ends recording and waits until the dictation is cleaned and saved.
    public func stop() async {
        guard case .recording = state else { return }
        await transcriber.stop()
        await waitUntilSettled()
    }

    /// Ends recording and throws the dictation away: nothing is saved, copied or cleaned.
    /// Only a recording can be cancelled; a start still under way must be waited for first.
    public func cancel() async {
        guard case .recording = state else { return }
        discarding = true
        await transcriber.stop()
        await waitUntilSettled()
    }

    /// Waits for the current dictation, if any, to finish processing.
    public func waitUntilSettled() async {
        await processing?.value
    }

    public func reset() {
        guard !isBusy else { return }
        state = .idle
    }

    private func consume(
        _ events: AsyncThrowingStream<TranscriptEvent, Error>, id: UUID, startedAt: Date, deferCleanup: Bool
    ) async {
        var latest = ""
        var failed = false
        do {
            for try await event in events {
                switch event {
                case .partial(let heard):
                    let text = correct(heard)
                    latest = text
                    try? store.writePartial(text, for: id)
                    state = .recording(partial: text, startedAt: startedAt)
                case .final(let heard):
                    latest = correct(heard)
                }
            }
        } catch {
            failed = true
        }

        if discarding {
            discarding = false
            try? store.delete(id)
            state = .idle
            return
        }

        let stoppedAt = now()
        let raw = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            try? store.delete(id)
            state = failed ? .failed("Couldn't hear that. Try again.") : .empty
            return
        }

        var dictation = Dictation(
            id: id, createdAt: startedAt, durationSeconds: stoppedAt.timeIntervalSince(startedAt),
            rawText: raw, cleanupStatus: failed ? .uncleaned : .pending, hasAudio: true)
        try? store.save(dictation)
        onTranscribed?(raw)

        if !failed, !deferCleanup {
            state = .cleaning(raw: raw, partial: raw)
            dictation = await clean(dictation, since: stoppedAt)
            try? store.save(dictation)
        }
        state = .done(dictation)
        onFinished?(dictation)
    }

    private func clean(_ original: Dictation, since start: Date) async -> Dictation {
        var dictation = original
        // With no model the rules still take out stutters and the like.
        let cleaner = await cleaner()
        let raw = dictation.rawText
        let fallback = cleaner == nil ? nil : await fallbackCleaner()
        let result = await CleanupPipeline(cleaner: cleaner, fallback: fallback).run(raw) { [weak self] partial in
            Task { @MainActor in
                guard let self, case .cleaning = self.state else { return }
                self.state = .cleaning(raw: raw, partial: partial)
            }
        }
        dictation.cleanupStatus = result.status
        dictation.cleanedText = result.status == .uncleaned ? nil : result.text
        dictation.rejectedCleanup =
            result.rejectedOutputs.isEmpty ? nil : result.rejectedOutputs.joined(separator: "\n\n")
        dictation.rejectionReason = result.rejections.first
        if result.cleanedByRules {
            dictation.cleanerName = RuleCleanup.name
        } else if result.status == .uncleaned, cleaner == nil {
            dictation.cleanerName = nil
        } else {
            dictation.cleanerName = result.usedFallback ? (fallback?.name ?? cleaner?.name) : cleaner?.name
        }
        dictation.cleanupSeconds = now().timeIntervalSince(start)
        return dictation
    }

    /// Loads the chosen model and waits for it, for at most `loadTimeout`. A load that takes
    /// longer carries on by itself, and whichever cleaner is ready does this dictation.
    private func loadModel() async {
        let prewarm = prewarm
        let timeout = loadTimeout
        let race = Race()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Task {
                await prewarm()
                if race.close() { continuation.resume() }
            }
            Task {
                try? await Task.sleep(for: timeout)
                if race.close() { continuation.resume() }
            }
        }
    }

    /// Cleans a saved dictation again. Transcribes from the audio first when there is no text.
    public func retry(_ original: Dictation) async -> Dictation {
        guard !isBusy else { return original }
        var dictation = original
        var isCurrent = false
        if case .done(let shown) = state, shown.id == original.id { isCurrent = true }
        if isCurrent { state = .cleaning(raw: original.rawText, partial: original.bestText) }
        defer {
            if isCurrent {
                state = .done(dictation)
                if !dictation.bestText.isEmpty { onFinished?(dictation) }
            }
        }
        if dictation.rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, dictation.hasAudio {
            let text = (try? await transcriber.transcribe(fileAt: store.audioURL(for: dictation.id))) ?? ""
            dictation.rawText = correct(text).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !dictation.rawText.isEmpty else { return dictation }
        // A recording loads the chosen model while the person speaks. Here nobody is speaking,
        // and the model may have left memory since, so it is loaded first.
        await loadModel()
        dictation = await clean(dictation, since: now())
        try? store.save(dictation)
        return dictation
    }
}
