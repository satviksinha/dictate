import Foundation
@testable import DictationCore

/// A cleaner driven by a closure. Records every input it was given.
final class FakeCleaner: Cleaner, @unchecked Sendable {
    let name = "fake"
    private let lock = NSLock()
    private var _inputs: [String] = []
    private let handler: @Sendable (_ raw: String, _ callIndex: Int) async throws -> String

    init(_ handler: @escaping @Sendable (_ raw: String, _ callIndex: Int) async throws -> String) {
        self.handler = handler
    }

    var inputs: [String] { lock.withLock { _inputs } }

    func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        let index = lock.withLock { () -> Int in
            _inputs.append(raw)
            return _inputs.count - 1
        }
        let output = try await handler(raw, index)
        onPartial(output)
        return output
    }
}

struct FakeFailure: Error {}

/// Collects values from @Sendable callbacks.
final class Collector<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [Value] = []
    func add(_ value: Value) { lock.withLock { _values.append(value) } }
    var values: [Value] { lock.withLock { _values } }
}

func sentences(count: Int, wordsEach: Int) -> String {
    (0..<count).map { s in
        (0..<wordsEach).map { w in "w\(s)x\(w)" }.joined(separator: " ") + "."
    }.joined(separator: " ")
}

/// A transcriber whose events the test drives by hand.
final class FakeTranscriber: Transcriber, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<TranscriptEvent, Error>.Continuation?
    private var lastText = ""
    var startError: Error?
    /// When set, `start` waits here until `releaseStart()` is called.
    var holdStart = false
    private var startGate: CheckedContinuation<Void, Never>?
    private(set) var startCalls = 0

    func releaseStart() {
        startGate?.resume()
        startGate = nil
    }
    var fileTranscript = "from the audio file"
    private(set) var transcribedFiles: [URL] = []

    func start(writingAudioTo url: URL) async throws -> AsyncThrowingStream<TranscriptEvent, Error> {
        lock.withLock { startCalls += 1 }
        if holdStart { await withCheckedContinuation { startGate = $0 } }
        if let startError { throw startError }
        let (stream, continuation) = AsyncThrowingStream<TranscriptEvent, Error>.makeStream()
        lock.withLock { self.continuation = continuation }
        return stream
    }

    func emitPartial(_ text: String) {
        lock.withLock { lastText = text }
        continuation?.yield(.partial(text))
    }

    /// Ends the stream the way an interruption would: a final event, then finish.
    func endOnItsOwn(final text: String) {
        continuation?.yield(.final(text))
        continuation?.finish()
    }

    func fail() { continuation?.finish(throwing: FakeFailure()) }

    var finalTextOnStop: String?

    func stop() async {
        let text = lock.withLock { finalTextOnStop ?? lastText }
        continuation?.yield(.final(text))
        continuation?.finish()
    }

    func transcribe(fileAt url: URL) async throws -> String {
        lock.withLock { transcribedFiles.append(url) }
        return fileTranscript
    }
}

/// An in-memory store that logs what was asked of it, in order.
final class SpyStore: DictationStore, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [UUID: Dictation] = [:]
    let log: Collector<String>

    init(log: Collector<String> = Collector()) { self.log = log }

    func audioURL(for id: UUID) -> URL { URL(fileURLWithPath: "/tmp/spy/\(id.uuidString)/audio.caf") }
    func writePartial(_ text: String, for id: UUID) throws { log.add("partial:\(text)") }
    func save(_ dictation: Dictation) throws {
        lock.withLock { records[dictation.id] = dictation }
        log.add("save:\(dictation.cleanupStatus.rawValue)")
    }
    func all() throws -> [Dictation] { lock.withLock { records.values.sorted { $0.createdAt > $1.createdAt } } }
    func delete(_ id: UUID) throws {
        lock.withLock { records[id] = nil }
        log.add("delete")
    }
    func deleteAll() throws { lock.withLock { records.removeAll() } }
    func pruneAudio(now: Date) throws -> Int { 0 }
    func recoverOrphans(now: Date) throws -> [Dictation] { [] }
}

struct NamedCleaner: Cleaner {
    let name: String
    let output: String
    func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String { output }
}
