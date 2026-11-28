import Foundation
import Observation

/// Tracks whether the open model's weights are on the phone, and fetches them when asked.
/// This download and iOS's own speech model download are the app's only network use.
@MainActor @Observable
final class ModelDownloader {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case ready
        case failed(String)
    }

    private(set) var state: State
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored let cleaner: MLXCleaner

    init(settings: Settings) {
        self.settings = settings
        cleaner = MLXCleaner(modelID: settings.openModelID, revision: settings.openModelRevision)
        #if targetEnvironment(simulator)
            state = .notDownloaded
        #else
            state = settings.downloadedModelID == settings.openModelID ? .ready : .notDownloaded
        #endif
    }

    var isReady: Bool { state == .ready }

    /// Safe to call again after a failure; finished files are not fetched twice.
    func download() async {
        if case .downloading = state { return }
        state = .downloading(0)
        do {
            try await cleaner.load { fraction in
                Task { @MainActor [weak self] in
                    guard let self, case .downloading = self.state else { return }
                    self.state = .downloading(fraction)
                }
            }
            settings.downloadedModelID = settings.openModelID
            state = .ready
        } catch {
            state = .failed("Couldn't get the model. Check Wi-Fi and free space, then try again.")
        }
    }

    /// Loads the model into memory ahead of use. Does nothing unless the weights are downloaded.
    /// If loading fails (iOS can purge the weights when storage runs low), the model is marked as
    /// not downloaded, so the other cleaner is used and Settings offers the download again.
    func prewarm() async {
        guard isReady else { return }
        do {
            try await cleaner.load()
        } catch {
            settings.downloadedModelID = nil
            state = .notDownloaded
        }
    }

    func unload() async {
        await cleaner.unload()
    }
}
