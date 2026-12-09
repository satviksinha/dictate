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
    /// The words a model is given along with the transcript.
    enum Prompt: Sendable {
        /// Dictate's own rules and worked examples, for a general model that follows instructions.
        case formatter
        /// S1-mini's fixed system prompt and control line. See `S1MiniPrompt`.
        case s1Mini
    }

    let modelID: String
    let revision: String
    let prompt: Prompt
    var name: String { "mlx:\(modelID)" }

    init(modelID: String, revision: String, prompt: Prompt) {
        self.modelID = modelID
        self.revision = revision
        self.prompt = prompt
    }

    convenience init(_ model: OpenModel) {
        self.init(modelID: model.repoID, revision: model.revision, prompt: model.prompt)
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
            let prompt = prompt
            do {
                let text = try await GPUGate.shared.whileOpen {
                    try await withError {
                        try await Self.generate(raw, with: container, prompt: prompt, onPartial: onPartial)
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
            _ raw: String, with container: ModelContainer, prompt: Prompt,
            onPartial: @escaping @Sendable (String) -> Void
        ) async throws -> String {
            // On a 4 GB iPhone the prompt is read in smaller steps, which lowers peak memory.
            let step = ModelMemory.prefillStep(physicalMemory: ProcessInfo.processInfo.physicalMemory)
            let parameters = GenerateParameters(
                maxTokens: TokenBudget.maxOutputTokens(for: raw), temperature: 0, prefill: .init(stepSize: step))
            let instructions: String
            var messages: [Chat.Message] = []
            switch prompt {
            case .formatter:
                instructions = CleanupPrompt.formattingInstructions
                // The worked examples go in as earlier turns; small models copy the pattern.
                for example in CleanupPrompt.messageExamples {
                    messages.append(.user(CleanupPrompt.user(example.transcript)))
                    messages.append(.assistant(example.tidied))
                }
                messages.append(.user(CleanupPrompt.user(raw)))
            case .s1Mini:
                instructions = S1MiniPrompt.system
                messages.append(.user(S1MiniPrompt.user(raw)))
            }
            // Thinking models (Qwen3 and later) must answer directly: a tidy-up has nothing to reason
            // about, and S1-mini returns nothing at all with thinking left on.
            let session = ChatSession(
                container, instructions: instructions, generateParameters: parameters,
                additionalContext: ["enable_thinking": false])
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
                await MemorySlot.shared.claim(for: self)
                // Keep MLX's buffer cache small; the phone has no extra-memory entitlement.
                MLX.GPU.set(cacheLimit: 32 * 1024 * 1024)
                return try await #huggingFaceLoadModelContainer(
                    configuration: ModelConfiguration(id: modelID, revision: revision),
                    progressHandler: { progress($0.fractionCompleted) })
            }
            loading = task
            defer { loading = nil }
            container = try await task.value
            // A download can take minutes, and the other model may have been loaded meanwhile.
            await MemorySlot.shared.claim(for: self)
        }

        func unload() {
            container = nil
            MLX.GPU.clearCache()
        }
    }

    /// One open model in memory at a time: two together are more than a phone has room for.
    /// The model that loads last stays, and the other is dropped.
    private actor MemorySlot {
        static let shared = MemorySlot()
        private weak var holder: ContainerHolder?

        func claim(for next: ContainerHolder) async {
            if let holder, holder !== next { await holder.unload() }
            holder = next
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
