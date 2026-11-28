#if DEBUG
    import DictationCore
    import Foundation

    /// Stands in for the microphone in the simulator: "hears" a fixed sentence word by word.
    final class ScriptedTranscriber: Transcriber, @unchecked Sendable {
        static let script =
            "um so I was like thinking we could uh move the demo to Thursday because the client is travelling "
            + "and you know we should also bring the updated pricing sheet for get hub"
        private var continuation: AsyncThrowingStream<TranscriptEvent, Error>.Continuation?
        private var feeding: Task<Void, Never>?
        private let lock = NSLock()
        private var heard = ""

        func start(writingAudioTo url: URL) async throws -> AsyncThrowingStream<TranscriptEvent, Error> {
            try? Data().write(to: url)
            let (stream, continuation) = AsyncThrowingStream<TranscriptEvent, Error>.makeStream()
            self.continuation = continuation
            lock.withLock { heard = "" }
            feeding = Task { [weak self] in
                for word in Self.script.split(separator: " ") {
                    try? await Task.sleep(for: .milliseconds(120))
                    guard let self, !Task.isCancelled else { return }
                    let text = self.lock.withLock { () -> String in
                        self.heard += (self.heard.isEmpty ? "" : " ") + word
                        return self.heard
                    }
                    continuation.yield(.partial(text))
                }
            }
            return stream
        }

        func stop() async {
            feeding?.cancel()
            continuation?.yield(.final(lock.withLock { heard }))
            continuation?.finish()
        }

        func transcribe(fileAt url: URL) async throws -> String { Self.script }
    }

    /// Stands in for a model: streams a tidied version of whatever it is given.
    struct ScriptedCleaner: Cleaner {
        let name = "scripted"

        func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
            let kept = TextStats.words(raw).filter { !["um", "uh", "like", "so", "you", "know"].contains($0) }
            guard let first = kept.first else { return "" }
            let words = [first.capitalized] + kept.dropFirst()
            var text = ""
            for word in words {
                try await Task.sleep(for: .milliseconds(40))
                text += (text.isEmpty ? "" : " ") + word
                onPartial(text)
            }
            return text + "."
        }
    }
#endif
