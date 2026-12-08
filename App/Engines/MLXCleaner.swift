import DictationCore
import Foundation

#if !targetEnvironment(simulator)
    import HuggingFace
    import MLX
    import MLXHuggingFace
    import MLXLLM
    import MLXLMCommon
    import Tokenizers
#endif

/// Cleanup with a small open model running on the phone's GPU through MLX.
/// MLX has no simulator support, so in the simulator this cleaner is always unavailable.
final class MLXCleaner: Cleaner, @unchecked Sendable {
    let modelID: String
    let revision: String
    var name: String { "mlx:\(modelID)" }

    init(modelID: String, revision: String) {
        self.modelID = modelID
        self.revision = revision
    }

    #if targetEnvironment(simulator)
        var isLoaded: Bool { false }
        func load(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
            throw CleanerError.unavailable
        }
        func unload() async {}
        func deleteFiles() async throws {}
        func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
            throw CleanerError.unavailable
        }
    #else
        private let holder = ContainerHolder()

        var isLoaded: Bool { get async { await holder.container != nil } }

        /// Downloads the weights if they are not on the phone yet, then loads them into memory.
        func load(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
            // Loading touches the GPU too.
            MLXFailures.install()
            let holder = holder
            let (modelID, revision) = (modelID, revision)
            do {
                try await GPUGate.shared.whileOpen {
                    try await holder.load(modelID: modelID, revision: revision, progress: progress)
                }
                if GPUGate.shared.takeFailure() != nil { throw CleanerError.unavailable }
            } catch {
                if GPUGate.shared.takeFailure() != nil { await holder.unload() }
                throw error
            }
        }

        func unload() async {
            await holder.unload()
        }

        /// Frees the model's memory and deletes its downloaded files, finished or partial.
        /// Files iOS already purged count as deleted.
        func deleteFiles() async throws {
            await holder.unload()
            guard let repo = Repo.ID(rawValue: modelID) else { return }
            let folder = HubCache.default.repoDirectory(repo: repo, kind: .model)
            guard FileManager.default.fileExists(atPath: folder.path) else { return }
            try FileManager.default.removeItem(at: folder)
        }

        func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
            // Cleaning never starts a load or a download; it only waits for one already under way.
            // The app loads the model when recording starts. If that failed, another cleaner is used.
            guard GPUGate.shared.isOpen, let container = try await holder.loadedOrLoading() else {
                throw CleanerError.unavailable
            }
            MLXFailures.install()
            do {
                let text = try await GPUGate.shared.whileOpen {
                    try await withError {
                        try await Self.generate(raw, with: container, onPartial: onPartial)
                    }
                }
                if GPUGate.shared.takeFailure() != nil { throw CleanerError.unavailable }
                return text
            } catch {
                // A refused GPU call can leave the loaded model unusable; load it afresh next time.
                if GPUGate.shared.takeFailure() != nil { await holder.unload() }
                throw error
            }
        }

        private static func generate(
            _ raw: String, with container: ModelContainer, onPartial: @escaping @Sendable (String) -> Void
        ) async throws -> String {
            // On a 4 GB iPhone the prompt is read in smaller steps, which lowers peak memory.
            let step = ModelMemory.prefillStep(physicalMemory: ProcessInfo.processInfo.physicalMemory)
            let parameters = GenerateParameters(
                maxTokens: TokenBudget.maxOutputTokens(for: raw), temperature: 0, prefill: .init(stepSize: step))
            // Thinking models (Qwen3 and later) must answer directly: a tidy-up has nothing to reason about.
            let session = ChatSession(
                container, instructions: CleanupPrompt.formattingInstructions, generateParameters: parameters,
                additionalContext: ["enable_thinking": false])
            // The worked examples go in as earlier turns; small models copy the pattern.
            var messages: [Chat.Message] = []
            for example in CleanupPrompt.messageExamples {
                messages.append(.user(CleanupPrompt.user(example.transcript)))
                messages.append(.assistant(example.tidied))
            }
            messages.append(.user(CleanupPrompt.user(raw)))
            var text = ""
            for try await chunk in session.streamResponse(to: messages) {
                try Task.checkCancellation()
                guard GPUGate.shared.isOpen else { throw CancellationError() }
                text += chunk
                onPartial(text)
            }
            return text
        }
    #endif
}

#if !targetEnvironment(simulator)
    private actor ContainerHolder {
        private(set) var container: ModelContainer?
        private var loading: Task<ModelContainer, Error>?

        func loadedOrLoading() async throws -> ModelContainer? {
            if let container { return container }
            guard let loading else { return nil }
            return try await loading.value
        }

        func load(modelID: String, revision: String, progress: @escaping @Sendable (Double) -> Void) async throws {
            if container != nil { return }
            if let loading {
                container = try await loading.value
                return
            }
            let task = Task {
                // Keep MLX's buffer cache small; the phone has no extra-memory entitlement.
                MLX.GPU.set(cacheLimit: 32 * 1024 * 1024)
                return try await #huggingFaceLoadModelContainer(
                    configuration: ModelConfiguration(id: modelID, revision: revision),
                    progressHandler: { progress($0.fractionCompleted) })
            }
            loading = task
            defer { loading = nil }
            container = try await task.value
        }

        func unload() {
            container = nil
            MLX.GPU.clearCache()
        }
    }
#endif

#if !targetEnvironment(simulator)
    /// Without a handler, an MLX error raised outside a task ends the process. This records it.
    enum MLXFailures {
        private static let installed: Void = {
            setErrorHandler({ message, _ in
                GPUGate.shared.record(failure: message.map { String(cString: $0) } ?? "unknown MLX error")
            })
        }()

        static func install() { installed }
    }
#endif
