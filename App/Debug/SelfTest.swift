#if DEBUG
    import DictationCore
    import Foundation
    import UIKit

    /// Checks run from the Mac over the cable (launch arguments), because the things they
    /// test only happen on a real phone in the background. Output goes to the console.
    @MainActor
    enum SelfTest {
        static let sample =
            "um so I wanted to tell you that the client called this morning and they want to move the demo "
            + "from Tuesday to Thursday because their finance team is travelling and uh we should also bring "
            + "the updated pricing sheet and the security questionnaire you know the long one"

        static func runIfAsked(_ model: AppModel) {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-gpuSelfTest") { Task { await gpu(model) } }
            if arguments.contains("-bridgeSelfTest") { Task { await bridge(model) } }
        }

        private static func log(_ message: String) {
            let state: String
            switch UIApplication.shared.applicationState {
            case .active: state = "foreground"
            case .background: state = "background"
            default: state = "inactive"
            }
            print("\(Date.now.formatted(date: .omitted, time: .standard)) [\(state)] \(message)")
        }

        /// Cleans the sample with an open model over and over. Leaving the app meanwhile must
        /// not crash it, and cleaning must work again on return. Add -s1Mini to test that model.
        private static func gpu(_ app: AppModel) async {
            let s1Mini = ProcessInfo.processInfo.arguments.contains("-s1Mini")
            let downloader = app.downloader(s1Mini ? .s1Mini : .qwen)
            await downloader.prewarm()
            log("\(downloader.model.name) ready=\(downloader.isReady)")
            for round in 1...40 {
                let started = Date.now
                do {
                    let text = try await downloader.cleaner.clean(sample) { _ in }
                    log("round \(round) ok \(String(format: "%.1f", Date.now.timeIntervalSince(started)))s words=\(TextStats.words(text).count)")
                } catch {
                    log("round \(round) refused: \(error)")
                    await downloader.prewarm()
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }

        /// Plays the keyboard's part: turns listening on, then sends start and stop through the
        /// shared folder at fixed times and prints what the keyboard would read back.
        private static func bridge(_ model: AppModel) async {
            guard let link = DictateLink.link else {
                log("no shared folder")
                return
            }
            await model.bridge.startListening()
            log("listening=\(model.bridge.isListening) problem=\(model.bridge.problem ?? "none")")
            for second in 1...60 {
                try? await Task.sleep(for: .seconds(1))
                // The keyboard says "still here" while it records; without this the app ends the recording.
                if second < 46 { try? link.keyboardSeen(at: .now) }
                if second == 12 {
                    // Stop straight after start, before the microphone is up: must not record on.
                    try? link.send(LinkCommand(kind: .start, sentAt: .now))
                    try? link.send(LinkCommand(kind: .stop, sentAt: .now.addingTimeInterval(0.01)))
                    DictateLink.post(DictateLink.commandSent)
                    log("sent start then stop at once")
                }
                if second == 20 || second == 40 {
                    try? link.send(LinkCommand(kind: .start, sentAt: .now))
                    DictateLink.post(DictateLink.commandSent)
                    log("sent start" + (second == 40 ? ", then the keyboard goes silent at 46" : ""))
                }
                if second == 32 {
                    try? link.send(LinkCommand(kind: .stop, sentAt: .now))
                    DictateLink.post(DictateLink.commandSent)
                    log("sent stop")
                }
                if let state = link.readState() {
                    log("state \(state.phase.rawValue) turn=\(state.turn?.uuidString.prefix(4) ?? "-") listening=\(state.isListening(now: .now)) id=\(state.dictationID?.uuidString.prefix(8) ?? "-") heard=\(AppleTranscriber.buffersHeard) fed=\(AppleTranscriber.buffersFed) text=\(state.text.suffix(50))")
                }
            }
            log("saved=\((try? model.store.all())?.prefix(2).map { "\($0.cleanupStatus.rawValue):\($0.rawText.prefix(40))" } ?? [])")
        }
    }
#endif
