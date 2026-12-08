import Foundation
import Observation
import UIKit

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
    /// True after a removal that could not delete the files, until the next attempt.
    private(set) var removeFailed = false
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored let cleaner: MLXCleaner

    init(settings: Settings) {
        self.settings = settings
        cleaner = MLXCleaner(modelID: settings.openModelID, revision: settings.openModelRevision)
        #if targetEnvironment(simulator)
            // The simulator cannot run the model. This argument shows the downloaded state there.
            state = ProcessInfo.processInfo.arguments.contains("-fakeModelReady") ? .ready : .notDownloaded
        #else
            state = settings.downloadedModelID == settings.openModelID ? .ready : .notDownloaded
        #endif
    }

    var isReady: Bool { state == .ready }

    /// True when the app went to the background during a download. iOS stops the download
    /// there, so it is picked up again when the app comes back.
    @ObservationIgnored private var interrupted = false

    /// Safe to call again after a failure; finished files are not fetched twice.
    func download() async {
        if case .downloading = state { return }
        state = .downloading(0)
        // A locked phone stops the download just as leaving the app does.
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        while true {
            do {
                try await cleaner.load { fraction in
                    Task { @MainActor [weak self] in
                        guard let self, case .downloading = self.state else { return }
                        self.state = .downloading(fraction)
                    }
                }
                interrupted = false
                settings.downloadedModelID = settings.openModelID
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
                state = .failed("Couldn't get the model. Check Wi-Fi and free space, then try again.")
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
        settings.downloadedModelID = nil
        state = .notDownloaded
    }
}
