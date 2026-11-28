import DictationCore
import Foundation

/// iOS refuses GPU work from an app that is not on screen, and MLX treats the refusal as fatal.
/// The open model therefore only runs while this gate is open. The app closes it the moment it
/// stops being active and opens it again when it returns.
final class GPUGate: @unchecked Sendable {
    static let shared = GPUGate()

    private let lock = NSLock()
    private var open = true
    private var running: [UUID: @Sendable () -> Void] = [:]
    private var failure: String?

    var isOpen: Bool { lock.withLock { open } }

    func close() {
        let cancels = lock.withLock { () -> [@Sendable () -> Void] in
            open = false
            return Array(running.values)
        }
        cancels.forEach { $0() }
    }

    func reopen() {
        lock.withLock { open = true }
    }

    /// An MLX error reported outside any task, for example from a Metal callback.
    func record(failure message: String) {
        lock.withLock { failure = message }
    }

    func takeFailure() -> String? {
        lock.withLock {
            defer { failure = nil }
            return failure
        }
    }

    /// Runs GPU work, cancelling it if the gate closes meanwhile. Throws without starting when
    /// the gate is already closed.
    func whileOpen<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let id = UUID()
        // The task is only created once admitted, under the lock, so nothing can start after close().
        let admitted = lock.withLock { () -> Task<Value, Error>? in
            guard open else { return nil }
            let task = Task { try await work() }
            running[id] = { task.cancel() }
            return task
        }
        guard let task = admitted else { throw CleanerError.unavailable }
        defer { lock.withLock { running[id] = nil } }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
