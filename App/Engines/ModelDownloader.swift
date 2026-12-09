import DictationCore
import Foundation
import Observation
import UIKit

/// Tracks whether one open model's weights are on the phone, and fetches them when asked.
/// These downloads and iOS's own speech model download are the app's only network use.
@MainActor @Observable
final class ModelDownloader {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case ready
        case failed(String)
    }

    private(set) var state: State
    /// True after a removal that could not delete the files, until the next attempt.
    private(set) var removeFailed = false
    let model: OpenModel
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored let cleaner: MLXCleaner

    init(settings: Settings, model: OpenModel) {
        self.settings = settings
        self.model = model
        cleaner = MLXCleaner(model)
        #if targetEnvironment(simulator)
            // The simulator cannot run a model. These arguments show the downloaded state there.
            let argument = model == .qwen ? "-fakeModelReady" : "-fakeS1MiniReady"
            state = ProcessInfo.processInfo.arguments.contains(argument) ? .ready : .notDownloaded
        #else
            state = settings.downloadedModelIDs.contains(model.repoID) ? .ready : .notDownloaded
        #endif
    }

    var isReady: Bool { state == .ready }

    /// True when the app went to the background during a download. iOS stops the download
    /// there, so it is picked up again when the app comes back.
    @ObservationIgnored private var interrupted = false

    /// Downloads under way, over every model. A locked phone stops a download just as leaving
    /// the app does, so the screen stays awake while there is one.
    private static var downloads = 0 {
        didSet { UIApplication.shared.isIdleTimerDisabled = downloads > 0 }
    }

    /// Safe to call again after a failure; finished files are not fetched twice.
    func download() async {
        if case .downloading = state { return }
        state = .downloading(0)
        Self.downloads += 1
        defer { Self.downloads -= 1 }
        while true {
            do {
                try await cleaner.load { fraction in
                    Task { @MainActor [weak self] in
                        guard let self, case .downloading = self.state else { return }
                        self.state = .downloading(fraction)
                    }
                }
                interrupted = false
                settings.downloadedModelIDs.insert(model.repoID)
                state = .ready
                return
            } catch {
                let away = UIApplication.shared.applicationState != .active
                // Stopped by a trip out of the app, and the app is back: carry on once.
                if interrupted, !away {
                    interrupted = false
                    continue
                }
                // Still away: `appBecameActive` picks it up.
                if away { interrupted = true }
                state = .failed("Couldn't get \(model.name). Check Wi-Fi and free space, then try again.")
                return
            }
        }
    }

    func appDidEnterBackground() {
        if case .downloading = state { interrupted = true }
    }

    /// Picks up a download that stopped while the app was in the background.
    func appBecameActive() {
        guard interrupted, case .failed = state else { return }
        interrupted = false
        Task { await download() }
    }

    /// Loads the model into memory ahead of use. Does nothing unless the weights are downloaded.
    /// If the files turn out to be gone (iOS can purge them when storage runs low), the model is
    /// marked as not downloaded, so another cleaner is used and Settings offers the download again.
    func prewarm() async {
        guard isReady else { return }
        do {
            try await cleaner.load()
        } catch is CleanerError {
            // The GPU refused, usually because the app left the screen mid-load. The files are
            // still there, so the model stays downloaded and loads with the next dictation.
        } catch is CancellationError {
        } catch {
            settings.downloadedModelIDs.remove(model.repoID)
            state = .notDownloaded
        }
    }

    func unload() async {
        await cleaner.unload()
    }

    /// Deletes the downloaded model to free its storage. It can be downloaded again later.
    /// If the files can't be deleted the model stays as it was.
    func remove() async {
        guard isReady else { return }
        removeFailed = false
        do {
            try await cleaner.deleteFiles()
        } catch {
            removeFailed = true
            return
        }
        settings.downloadedModelIDs.remove(model.repoID)
        state = .notDownloaded
    }
}
