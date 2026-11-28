import DictationCore
import Foundation

/// Picks the cleaner to use for the next dictation.
@MainActor
final class CleanerSelector {
    private let settings: Settings
    private let downloader: ModelDownloader
    private let apple = AppleCleaner()

    init(settings: Settings, downloader: ModelDownloader) {
        self.settings = settings
        self.downloader = downloader
    }

    private var pick: CleanerPick {
        pickCleaner(
            preference: settings.cleanerPreference, openModelReady: downloader.isReady,
            appleAvailable: AppleCleaner.isAvailable)
    }

    var usesOpenModel: Bool { pick == .openModel }

    func current() -> (any Cleaner)? {
        switch pick {
        case .openModel: downloader.cleaner
        case .apple: apple
        case .none: nil
        }
    }

    /// The other cleaner, tried when the chosen one fails or times out.
    func fallback() -> (any Cleaner)? {
        switch pick {
        case .openModel: AppleCleaner.isAvailable ? apple : nil
        case .apple: downloader.isReady ? downloader.cleaner : nil
        case .none: nil
        }
    }

    /// Loads the open model only when it is the one that will be used.
    func prewarm() async {
        if pick == .openModel { await downloader.prewarm() }
    }

    /// Every cleaner that can run right now, for side-by-side scoring.
    func available() -> [any Cleaner] {
        var cleaners: [any Cleaner] = []
        if downloader.isReady { cleaners.append(downloader.cleaner) }
        if AppleCleaner.isAvailable { cleaners.append(apple) }
        return cleaners
    }
}
