import DictationCore
import SwiftUI

/// The top half of the home screen: record, watch the text arrive, get it copied.
struct RecordView: View {
    let model: AppModel
    @State private var showingOriginal = false
    /// The words of the dictation that just finished, while the removed ones fall away.
    @State private var settling: [DroppedWords.Mark]?
    @State private var dropped = false

    private var session: DictationSession { model.session }

    var body: some View {
        VStack(spacing: 16) {
            listeningBanner
            ScrollView {
                if let settling {
                    FillerDrop(marks: settling, dropped: dropped)
                        .transition(.opacity)
                } else {
                    Text(displayText)
                        .font(.title3)
                        .foregroundStyle(isPlaceholder || isCleaning ? Theme.secondary : Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(.default, value: displayText)
                        .transition(.opacity)
                }
            }
            // iOS 26 treats a scroll view's top edge like a bar's and recolours text under it;
            // this one sits inside a card, so it has no edge effect.
            .scrollEdgeEffectHidden(true, for: .all)
            .frame(maxHeight: .infinity)

            statusRow
            controls
        }
        .padding(20)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .onChange(of: session.state) { old, new in
            showingOriginal = false
            settle(from: old, to: new)
        }
    }

    /// Shown while the microphone is held open for the keyboard.
    @ViewBuilder private var listeningBanner: some View {
        if let until = model.bridge.listeningUntil {
            HStack(spacing: 8) {
                Image(systemName: "keyboard").foregroundStyle(Theme.accentText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(until == .distantFuture ? "Listening for the keyboard" : "Listening for the keyboard until \(until.formatted(date: .omitted, time: .shortened))")
                    Text("Go back to your chat and tap the mic.").foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button("Turn off") { Task { await model.bridge.stopListening() } }
                    .foregroundStyle(Theme.accentText)
            }
            .font(.footnote)
            .accessibilityIdentifier("listeningBanner")
        } else if let problem = model.bridge.problem {
            Text(problem).font(.footnote).foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var isCleaning: Bool {
        if case .cleaning = session.state { return true }
        return false
    }

    /// When cleanup finishes, the spoken words are shown once more and the ones the cleanup
    /// removed drop out, before the tidied text takes their place.
    private func settle(from old: SessionState, to new: SessionState) {
        guard case .cleaning = old, case .done(let dictation) = new, let cleaned = dictation.cleanedText else {
            settling = nil
            return
        }
        let marks = DroppedWords.mark(raw: dictation.rawText, cleaned: cleaned)
        guard marks.contains(where: { !$0.kept }) else { return }
        settling = marks
        dropped = false
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            dropped = true
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation(.easeInOut(duration: 0.3)) { settling = nil }
        }
    }

    private var isPlaceholder: Bool {
        switch session.state {
        case .idle, .starting, .empty, .failed: true
        case .recording(let partial, _): partial.isEmpty
        default: false
        }
    }

    private var displayText: String {
        switch session.state {
        case .idle: "Tap the button and start talking."
        case .starting: "Starting…"
        case .recording(let partial, _): partial.isEmpty ? "Listening…" : partial
        // The spoken words wait, dimmed, until the tidied text is whole.
        case .cleaning(let raw, _): raw
        case .done(let dictation): showingOriginal ? dictation.rawText : dictation.bestText
        case .empty: "Didn't catch anything."
        case .failed(let message): message
        }
    }

    @ViewBuilder private var statusRow: some View {
        switch session.state {
        case .recording(_, let startedAt):
            VStack(spacing: 4) {
                LevelDots(level: model.micLevel)
                HStack(spacing: 6) {
                    Text("Listening").foregroundStyle(Theme.text)
                    Text("·").foregroundStyle(Theme.secondary)
                    Text(model.microphoneName).foregroundStyle(Theme.secondary)
                    Text("·").foregroundStyle(Theme.secondary)
                    Text(startedAt, style: .timer).monospacedDigit().foregroundStyle(Theme.secondary)
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity)
        case .cleaning:
            HStack(spacing: 8) {
                ProgressView().tint(Theme.secondary)
                Text("Tidying up").foregroundStyle(Theme.secondary)
                Spacer()
            }
        case .done(let dictation):
            HStack {
                Label(showingOriginal ? "Original copied" : "Copied", systemImage: "checkmark")
                    .foregroundStyle(Theme.accentText)
                if let flag = dictation.cleanupStatus.flag {
                    Text(flag).font(.footnote).foregroundStyle(Theme.secondary)
                }
                Spacer()
                if dictation.cleanedText != nil {
                    Button(showingOriginal ? "Show cleaned" : "Show original") {
                        showingOriginal.toggle()
                        model.copy(showingOriginal ? dictation.rawText : dictation.bestText)
                    }
                    .foregroundStyle(Theme.secondary)
                } else {
                    Button("Retry") { Task { _ = await model.retry(dictation) } }
                        .accessibilityIdentifier("retryButton")
                        .foregroundStyle(Theme.secondary)
                }
            }
            .font(.subheadline)
        case .failed where AppleTranscriber.microphoneDenied:
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .foregroundStyle(Theme.accentText)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var controls: some View {
        switch session.state {
        case .recording:
            bigButton("Stop", systemImage: "stop.fill") { model.stopDictation() }
        case .starting, .cleaning:
            bigButton("Stop", systemImage: "stop.fill") {}.disabled(true).opacity(0.4)
        case .done:
            bigButton("New dictation", systemImage: "mic.fill") { model.startDictation() }
        default:
            bigButton("Start", systemImage: "mic.fill") { model.startDictation() }
        }
    }

    private func bigButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Theme.accent, in: Capsule())
                .foregroundStyle(Theme.onAccent)
        }
        .accessibilityIdentifier("primaryButton")
    }
}
