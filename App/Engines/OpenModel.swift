import DictationCore
import Foundation

/// A cleanup model the app can download from Hugging Face and run on the phone's GPU.
enum OpenModel: String, CaseIterable, Identifiable, Sendable {
    /// Chosen 2026-11-25 with tools/prompt_lab.py; see docs/superpowers/model-shortlist.md.
    case qwen
    /// A 0.6B model Superwhisper trained for one job: tidying dictation. Its licence (Apache 2.0
    /// with one added term) says it must be called "S1-mini" by "Superwhisper" wherever it is used.
    case s1Mini

    var id: String { rawValue }

    var repoID: String {
        switch self {
        case .qwen: "mlx-community/Qwen3.5-2B-4bit"
        case .s1Mini: "mlx-community/S1-mini-MLX-4bit"
        }
    }

    /// The exact commit. Pinning it means the weights that were tested are the ones that run,
    /// and a downloaded model loads without contacting the network.
    var revision: String {
        switch self {
        case .qwen: "674aaa7240b91e8012fcad5d791b7dfe5ba90207"
        case .s1Mini: "5cbd7aec3401144f88a331d385c40b65fd2548eb"
        }
    }

    var name: String {
        switch self {
        case .qwen: "Qwen3.5 2B"
        case .s1Mini: "S1-mini"
        }
    }

    /// The name with its maker, where the licence asks for one.
    var credit: String {
        switch self {
        case .qwen: name
        case .s1Mini: "S1-mini by Superwhisper"
        }
    }

    var downloadSize: String {
        switch self {
        case .qwen: "1.7 GB"
        case .s1Mini: "350 MB"
        }
    }

    var preference: CleanerPreference {
        switch self {
        case .qwen: .openModel
        case .s1Mini: .s1Mini
        }
    }

    var prompt: MLXCleaner.Prompt {
        switch self {
        case .qwen: .formatter
        case .s1Mini: .s1Mini
        }
    }

    /// The model behind a dictation's stored cleaner name ("mlx:<repo id>").
    /// A name from a model the app no longer lists counts as the first one, which it was.
    static func named(_ cleanerName: String) -> OpenModel? {
        guard cleanerName.hasPrefix("mlx:") else { return nil }
        return allCases.first { "mlx:\($0.repoID)" == cleanerName } ?? .qwen
    }
}
