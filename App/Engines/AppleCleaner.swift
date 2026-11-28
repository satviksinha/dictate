import DictationCore
import FoundationModels

/// Cleanup with the model built into iOS. On-device only: this never uses Private Cloud Compute.
final class AppleCleaner: Cleaner {
    let name = "apple"

    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    func clean(_ raw: String, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        guard Self.isAvailable else { throw CleanerError.unavailable }
        // A fresh session per call, so nothing from an earlier dictation carries over.
        let session = LanguageModelSession(
            // The message wording was tuned for this model: see docs/superpowers/model-shortlist.md.
            model: SystemLanguageModel.default, instructions: CleanupPrompt.instructionsWithExamples(for: .message))
        let options = GenerationOptions(
            samplingMode: .greedy, maximumResponseTokens: TokenBudget.maxOutputTokens(for: raw))
        var latest = ""
        for try await snapshot in session.streamResponse(to: CleanupPrompt.user(raw), options: options) {
            latest = snapshot.content
            onPartial(latest)
        }
        return latest
    }
}

enum TokenBudget {
    /// Enough room to repeat the transcript with punctuation, and not much more.
    static func maxOutputTokens(for raw: String) -> Int {
        TextStats.words(raw).count * 2 + 32
    }
}
