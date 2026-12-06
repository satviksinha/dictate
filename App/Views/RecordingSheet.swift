import DictationCore
import SwiftUI

/// The recorder, a sheet on one page and the right-hand page on two: the words arriving in the
/// serif with fillers greyed as you say them, the voice meter, Stop and Cancel; then the tidied
/// text, copied, with the removed words falling away.
struct RecordingSheet: View {
    let model: AppModel
    /// Puts the recorder away.
    let close: () -> Void
    @State private var showingOriginal = false
    /// The finished dictation's words while the removed ones fall away.
    @State private var settling: [DroppedWords.Mark]?
    @State private var dropped = false

    private var session: DictationSession { model.session }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 28)
            }
            .scrollEdgeEffectHidden(true, for: .all)
            .scrollIndicators(.hidden)
            // Short text sits at the top; as it grows, the newest words stay in view.
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            footer.padding(.top, 20)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .background(Theme.background)
        .interactiveDismissDisabled(session.isBusy)
        .onChange(of: session.state) { old, new in
            showingOriginal = false
            settle(from: old, to: new)
        }
    }

    // MARK: Words

    @ViewBuilder private var content: some View {
        switch session.state {
        case .idle, .starting:
            Text("Listening…").font(Theme.display(26)).foregroundStyle(Theme.secondary)
        case .recording(let partial, _):
            if partial.isEmpty {
                Text("Listening…").font(Theme.display(26)).foregroundStyle(Theme.secondary)
            } else {
                live(partial)
            }
        case .cleaning(let raw, _):
            Text(raw).font(Theme.display(26)).foregroundStyle(Theme.secondary)
        case .done(let dictation):
            if let settling {
                FillerDrop(marks: settling, dropped: dropped, font: Theme.display(26))
            } else {
                Text(showingOriginal ? dictation.rawText : dictation.bestText)
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .transition(.opacity)
            }
        case .empty:
            Text("Didn't catch anything.").font(Theme.display(26)).foregroundStyle(Theme.secondary)
        case .failed(let message):
            Text(message).font(Theme.display(22)).foregroundStyle(Theme.secondary)
        }
    }

    /// The words so far, with the unmistakable fillers greyed as they're heard.
    private func live(_ text: String) -> Text {
        text.split(separator: " ", omittingEmptySubsequences: false).enumerated().reduce(Text("")) { result, item in
            let word = String(item.element)
            let piece = Text((item.offset == 0 ? "" : " ") + word)
                .foregroundStyle(HistoryDigest.isFiller(word) ? Theme.secondary : Theme.text)
            return result + piece
        }
        .font(Theme.display(26))
    }

    // MARK: Controls

    @ViewBuilder private var footer: some View {
        switch session.state {
        case .idle, .starting, .recording:
            VStack(spacing: 14) {
                LevelDots(level: model.micLevel, color: Theme.accent)
                    .frame(height: 44)
                status
                HStack(spacing: 34) {
                    roundButton("xmark", label: "Cancel") {
                        model.cancelDictation()
                        close()
                    }
                    Button {
                        model.stopDictation()
                    } label: {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Theme.onAccent)
                            .frame(width: 22, height: 22)
                            .frame(width: 76, height: 76)
                            .background(Theme.accent, in: Circle())
                    }
                    .accessibilityLabel("Stop")
                    .accessibilityIdentifier("primaryButton")
                    .disabled(!isRecording)
                    .opacity(isRecording ? 1 : 0.5)
                    // Keeps Stop centred.
                    Color.clear.frame(width: 52, height: 52)
                }
            }
        case .cleaning:
            HStack(spacing: 10) {
                ProgressView().tint(Theme.secondary)
                Text("Tidying up").foregroundStyle(Theme.secondary)
            }
            .font(.subheadline)
            .frame(height: 140)
        case .done(let dictation):
            VStack(spacing: 16) {
                HStack {
                    Label(showingOriginal ? "Your words copied" : "Copied", systemImage: "checkmark")
                        .foregroundStyle(Theme.accentText)
                    Spacer()
                    if dictation.cleanedText != nil {
                        Button(showingOriginal ? "Show tidied" : "Show what I said") {
                            withAnimation(.easeInOut(duration: 0.2)) { showingOriginal.toggle() }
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
                HStack(spacing: 10) {
                    PrimaryButton(title: "Done") { close() }
                    Button {
                        model.startDictation()
                    } label: {
                        Image(systemName: "mic.fill")
                            .font(.headline)
                            .frame(width: 54, height: 54)
                            .background(Theme.surface, in: Circle())
                            .overlay(Circle().stroke(Theme.hairline))
                    }
                    .foregroundStyle(Theme.text)
                    .accessibilityLabel("New dictation")
                }
            }
        case .empty, .failed:
            VStack(spacing: 12) {
                if case .failed = session.state, AppleTranscriber.microphoneDenied {
                    PrimaryButton(title: "Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } else {
                    PrimaryButton(title: "Try again") { model.startDictation() }
                }
                Button("Close") { close() }.foregroundStyle(Theme.secondary)
            }
        }
    }

    private var isRecording: Bool {
        if case .recording = session.state { return true }
        return false
    }

    @ViewBuilder private var status: some View {
        if case .recording(_, let startedAt) = session.state {
            HStack(spacing: 6) {
                Text("Listening").foregroundStyle(Theme.text)
                Text("·")
                Text(model.microphoneName)
                Text("·")
                Text(startedAt, style: .timer).monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        } else {
            Text("Starting").font(.footnote).foregroundStyle(Theme.secondary)
        }
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(width: 52, height: 52)
                .background(Theme.surface, in: Circle())
                .overlay(Circle().stroke(Theme.hairline))
        }
        .foregroundStyle(Theme.text)
        .accessibilityLabel(label)
    }

    /// When cleanup finishes, the spoken words show once more and the removed ones drop out,
    /// before the tidied text takes their place.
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
}
