import DictationCore
import Foundation

/// Picks the cleaner to use for the next dictation.
@MainActor
final class CleanerSelector {
    private let settings: Settings
    private let downloaders: [OpenModel: ModelDownloader]
    private let apple = AppleCleaner()

    init(settings: Settings, downloaders: [OpenModel: ModelDownloader]) {
        self.settings = settings
        self.downloaders = downloaders
    }

    private func isReady(_ model: OpenModel) -> Bool { downloaders[model]?.isReady ?? false }

    private var pick: CleanerPick {
        pickCleaner(
            preference: settings.cleanerPreference, openModelReady: isReady(.qwen), s1MiniReady: isReady(.s1Mini),
            appleAvailable: AppleCleaner.isAvailable)
    }

    /// The open model that will clean, if the pick is one.
    private var pickedDownloader: ModelDownloader? {
        switch pick {
        case .openModel: downloaders[.qwen]
        case .s1Mini: downloaders[.s1Mini]
        case .apple, .none: nil
        }
    }

    var usesOpenModel: Bool { pickedDownloader != nil }

    func current() -> (any Cleaner)? {
        if let pickedDownloader { return pickedDownloader.cleaner }
        return pick == .apple ? apple : nil
    }

    /// The other cleaner, tried when the chosen one fails or times out. After an open model
    /// that is Apple's: a second open model would have to be loaded first. After Apple's it is
    /// the first downloaded open model in the order of preference.
    func fallback() -> (any Cleaner)? {
        switch pick {
        case .openModel, .s1Mini:
            return AppleCleaner.isAvailable ? apple : nil
        case .apple:
            for next in cleanerOrder(preference: settings.cleanerPreference) {
                if next == .openModel, isReady(.qwen) { return downloaders[.qwen]?.cleaner }
                if next == .s1Mini, isReady(.s1Mini) { return downloaders[.s1Mini]?.cleaner }
            }
            return nil
        case .none:
            return nil
        }
    }

    /// Loads an open model only when it is the one that will be used.
    func prewarm() async {
        await pickedDownloader?.prewarm()
    }

    /// Every cleaner that can run right now, for side-by-side scoring.
    func available() -> [any Cleaner] {
        var cleaners: [any Cleaner] = OpenModel.allCases.compactMap { isReady($0) ? downloaders[$0]?.cleaner : nil }
        if AppleCleaner.isAvailable { cleaners.append(apple) }
        return cleaners
    }
}
