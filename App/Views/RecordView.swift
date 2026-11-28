import DictationCore
import SwiftUI

/// The top half of the home screen: record, watch the text arrive, get it copied.
struct RecordView: View {
    let model: AppModel
    @State private var showingOriginal = false

    private var session: DictationSession { model.session }

    var body: some View {
        VStack(spacing: 16) {
            listeningBanner
            ScrollView {
                Text(displayText)
                    .font(.title3)
                    .foregroundStyle(isPlaceholder ? Theme.secondary : Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.default, value: displayText)
            }
            .frame(maxHeight: .infinity)

            statusRow
            controls
        }
        .padding(20)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .onChange(of: session.state) { _, _ in showingOriginal = false }
    }

    /// Shown while the microphone is held open for the keyboard.
    @ViewBuilder private var listeningBanner: some View {
        if let until = model.bridge.listeningUntil {
            HStack(spacing: 8) {
                Image(systemName: "keyboard").foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(until == .distantFuture ? "Listening for the keyboard" : "Listening for the keyboard until \(until.formatted(date: .omitted, time: .shortened))")
                    Text("Go back to your chat and tap the mic.").foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button("Turn off") { Task { await model.bridge.stopListening() } }
                    .foregroundStyle(Theme.accent)
            }
            .font(.footnote)
            .accessibilityIdentifier("listeningBanner")
        } else if let problem = model.bridge.problem {
            Text(problem).font(.footnote).foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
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
        case .cleaning(_, let partial): partial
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
                    .foregroundStyle(Theme.accent)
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
            .foregroundStyle(Theme.accent)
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
                .foregroundStyle(.black)
        }
        .accessibilityIdentifier("primaryButton")
    }
}
