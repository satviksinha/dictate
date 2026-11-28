import Foundation

public struct CleanupResult: Sendable, Equatable {
    public var text: String
    /// `.cleaned`, `.partlyCleaned` or `.uncleaned`.
    public var status: Dictation.CleanupStatus
    public var rejections: [GuardVerdict.Reason]
    /// True when any chunk was cleaned by the fallback cleaner.
    public var usedFallback: Bool
    /// What the model returned for each chunk the guard rejected.
    public var rejectedOutputs: [String]

    public init(
        text: String, status: Dictation.CleanupStatus, rejections: [GuardVerdict.Reason], usedFallback: Bool = false,
        rejectedOutputs: [String] = []
    ) {
        self.rejectedOutputs = rejectedOutputs
        self.text = text
        self.status = status
        self.rejections = rejections
        self.usedFallback = usedFallback
    }
}

/// Runs a cleaner over a transcript chunk by chunk. Any chunk that fails, times out or is
/// rejected by the guard keeps its raw text, so the result is never worse than the transcript.
public struct CleanupPipeline: Sendable {
    /// Transcripts up to this many words are cleaned in one go.
    public static let singleChunkWordLimit = 150

    private let cleaner: any Cleaner
    private let fallback: (any Cleaner)?
    private let chunkTimeout: Duration
    private let guardLevel: CleanupGuard.Level

    /// `fallback` is tried for a chunk when `cleaner` fails or times out. It is not tried when
    /// the guard rejects the output: a model that changed the message does not get a second vote.
    public init(
        cleaner: any Cleaner, fallback: (any Cleaner)? = nil, chunkTimeout: Duration = .seconds(20),
        guardLevel: CleanupGuard.Level = .standard
    ) {
        self.guardLevel = guardLevel
        self.cleaner = cleaner
        self.fallback = fallback
        self.chunkTimeout = chunkTimeout
    }

    public func run(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async -> CleanupResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let chunks =
            TextStats.words(trimmed).count <= Self.singleChunkWordLimit ? [trimmed] : Chunker.chunks(trimmed)

        var finished: [String] = []
        var accepted = 0
        var rejections: [GuardVerdict.Reason] = []
        var usedFallback = false
        var rejectedOutputs: [String] = []

        for chunk in chunks {
            let prefix = finished
            let report: @Sendable (String) -> Void = { partial in
                onPartial((prefix + [partial]).joined(separator: "\n\n"))
            }
            var output = try? await cleanWithTimeout(cleaner, chunk, onPartial: report)
            if output == nil, let fallback {
                output = try? await cleanWithTimeout(fallback, chunk, onPartial: report)
                if output != nil { usedFallback = true }
            }
            let cleaned = output.map(CleanupPrompt.sanitize)

            if let cleaned {
                switch CleanupGuard.check(raw: chunk, cleaned: cleaned, level: guardLevel) {
                case .accept:
                    finished.append(cleaned)
                    accepted += 1
                case .reject(let reason):
                    finished.append(chunk)
                    rejections.append(reason)
                    rejectedOutputs.append(cleaned)
                }
            } else {
                finished.append(chunk)
            }
            onPartial(finished.joined(separator: "\n\n"))
        }

        let status: Dictation.CleanupStatus =
            accepted == chunks.count ? .cleaned : (accepted == 0 ? .uncleaned : .partlyCleaned)
        return CleanupResult(
            text: finished.joined(separator: "\n\n"), status: status, rejections: rejections,
            usedFallback: usedFallback, rejectedOutputs: rejectedOutputs)
    }

    /// Returns when the cleaner finishes or the timeout passes, whichever is first. A cleaner that
    /// ignores cancellation is abandoned, not waited for, and its late partials are dropped.
    private func cleanWithTimeout(
        _ cleaner: any Cleaner, _ chunk: String, onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let race = Race()
        let work = Task {
            try await cleaner.clean(chunk) { partial in
                if race.isOpen { onPartial(partial) }
            }
        }
        let timeout = chunkTimeout
        return try await withCheckedThrowingContinuation { continuation in
            Task {
                let result = await work.result
                if race.close() { continuation.resume(with: result) }
            }
            Task {
                try? await Task.sleep(for: timeout)
                if race.close() {
                    work.cancel()
                    continuation.resume(throwing: CleanerError.timedOut)
                }
            }
        }
    }
}

/// Lets exactly one of two racers resume a continuation.
private final class Race: @unchecked Sendable {
    private let lock = NSLock()
    private var open = true

    var isOpen: Bool { lock.withLock { open } }

    /// Returns true for the first caller only.
    func close() -> Bool {
        lock.withLock {
            defer { open = false }
            return open
        }
    }
}
