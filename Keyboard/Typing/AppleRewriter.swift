import DictationCore
import FoundationModels

/// Rewrites text with Apple's on-device model, which runs inside the keyboard.
/// On-device only: this never uses Private Cloud Compute.
enum AppleRewriter {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    /// The rewrite, or nil when the model's answer isn't fit to replace the text.
    static func rewrite(_ text: String, style: Rewrite.Style) async throws -> String? {
        // A fresh session each time, so nothing from an earlier rewrite carries over.
        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: Rewrite.instructions(for: style))
        let options = GenerationOptions(
            samplingMode: .greedy, maximumResponseTokens: TextStats.words(text).count * 3 + 40)
        let answer = try await session.respond(to: Rewrite.user(text), options: options).content
        return Rewrite.accept(original: text, rewritten: answer, style: style)
    }
}
