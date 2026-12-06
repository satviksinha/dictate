import AVFoundation
import DictationCore
import SwiftUI

/// One dictation: what Dictate typed and what you said, copy, share, redo, the recording, and
/// (tucked away) the tools that turn it into a test case.
struct DictationDetailView: View {
    let model: AppModel
    let id: UUID
    @State private var version = Version.typed
    @State private var expected = ""
    @State private var retrying = false
    @State private var copied = false
    @State private var player = RecordingPlayer()

    enum Version: Hashable { case typed, said }

    private var dictation: Dictation? { model.dictations.first { $0.id == id } }

    var body: some View {
        if let dictation {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(dictation.createdAt.formatted(date: .complete, time: .shortened))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    if dictation.cleanedText != nil {
                        Picker("Version", selection: $version) {
                            Text("What Dictate typed").tag(Version.typed)
                            Text("What you said").tag(Version.said)
                        }
                        .pickerStyle(.segmented)
                    }
                    textCard(dictation)
                    actions(dictation)
                    if dictation.hasAudio {
                        playerRow(dictation)
                    }
                    Text(facts(dictation))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .lineSpacing(3)
                    #if DEBUG
                        // Developer tools: the model's rejected answer and test cases.
                        if let attempt = dictation.rejectedCleanup {
                            rejected(attempt, reason: dictation.rejectionReason)
                        }
                        testing(dictation)
                    #endif
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .scrollEdgeEffectHidden(true, for: .bottom)
            .background(Theme.background)
            .navigationTitle(HistoryDigest.summary(dictation))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { expected = dictation.expectedText ?? dictation.bestText }
            .onDisappear { player.stop() }
        } else {
            ContentUnavailableView("This dictation was deleted", systemImage: "trash")
        }
    }

    private func shown(_ dictation: Dictation) -> String {
        version == .said || dictation.cleanedText == nil ? dictation.rawText : dictation.bestText
    }

    private func textCard(_ dictation: Dictation) -> some View {
        let text = shown(dictation)
        return Text(text.isEmpty ? "No text was saved." : text)
            .font(.system(size: 19))
            .lineSpacing(4)
            .foregroundStyle(text.isEmpty ? Theme.secondary : Theme.text)
            .textSelection(.enabled)
            // While a redo runs, the old text gives way to grey bars of the same shape.
            .redacted(reason: retrying ? .placeholder : [])
            .modifier(Pulse(on: retrying))
            .accessibilityLabel(retrying ? "Working on it" : text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.hairline))
            .animation(.easeInOut(duration: 0.2), value: version)
    }

    private func actions(_ dictation: Dictation) -> some View {
        HStack(spacing: 8) {
            Button {
                model.copy(shown(dictation))
                copied = true
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(Theme.onAccent)
            }
            .disabled(shown(dictation).isEmpty)
            ShareLink(item: shown(dictation)) {
                Label("Share", systemImage: "square.and.arrow.up").secondaryAction()
            }
            .disabled(shown(dictation).isEmpty)
            Button {
                retrying = true
                Task {
                    _ = await model.retry(dictation)
                    retrying = false
                }
            } label: {
                // The Redo label stays in place, unseen, so the button keeps its size.
                Label("Redo", systemImage: "arrow.clockwise")
                    .opacity(retrying ? 0 : 1)
                    .overlay {
                        if retrying {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Working")
                            }
                            .fixedSize()
                        }
                    }
                    .secondaryAction()
                    .accessibilityLabel(retrying ? "Working" : "Redo")
            }
            .disabled(retrying || (dictation.rawText.isEmpty && !dictation.hasAudio))
        }
        .font(.subheadline.weight(.semibold))
        .labelStyle(.titleAndIcon)
        .onChange(of: version) { _, _ in copied = false }
    }

    private func playerRow(_ dictation: Dictation) -> some View {
        let url = model.store.audioURL(for: dictation.id)
        return HStack(spacing: 12) {
            Button {
                player.toggle(url)
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.footnote)
                    .frame(width: 32, height: 32)
                    .background(Theme.text, in: Circle())
                    .foregroundStyle(Theme.background)
            }
            .accessibilityLabel(player.isPlaying ? "Pause recording" : "Play recording")
            ProgressView(value: player.progress)
                .tint(Theme.accent)
            Text(Duration.seconds(dictation.durationSeconds).formatted(.time(pattern: .minuteSecond)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.secondary)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.hairline))
    }

    private func facts(_ dictation: Dictation) -> String {
        var lines: [String] = []
        if dictation.cleanerName == RuleCleanup.name {
            lines.append("Tidied without a model: repeats and slips removed")
        } else if let name = dictation.cleanerName {
            let who = name.hasPrefix("mlx:") ? "Qwen3.5 2B" : (name == "apple" ? "Apple's model" : name)
            var line = "Tidied by \(who) on this iPhone"
            if let seconds = dictation.cleanupSeconds {
                line += " in \(seconds.formatted(.number.precision(.fractionLength(1)))) s"
            }
            lines.append(line)
        }
        if let cleaned = dictation.cleanedText {
            let removed = DroppedWords.removed(raw: dictation.rawText, cleaned: cleaned)
            if !removed.isEmpty { lines.append("Removed: " + removed.joined(separator: ", ")) }
        }
        if dictation.hasAudio {
            let until = dictation.createdAt.addingTimeInterval(FileDictationStore.audioRetention)
            lines.append(dictation.isTestCase ? "Recording kept as a test case" : "Recording kept until \(until.formatted(date: .abbreviated, time: .omitted))")
        }
        return lines.joined(separator: "\n")
    }

    private func rejected(_ attempt: String, reason: GuardVerdict.Reason?) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Text(attempt.isEmpty ? "(nothing)" : attempt)
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                Text(Self.explain(reason)).font(.footnote).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        } label: {
            Text("The model's attempt, not used").font(.subheadline).foregroundStyle(Theme.text)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func testing(_ dictation: Dictation) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text("Edit to what you meant to send. Test cases are used to compare models, and keep their recording past 7 days.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                TextEditor(text: $expected)
                    .frame(minHeight: 110)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("expectedEditor")
                Button("Save what I wanted") {
                    var updated = dictation
                    updated.expectedText = expected
                    model.save(updated)
                }
                .disabled(expected == (dictation.expectedText ?? ""))
                Toggle(
                    "Use as test case",
                    isOn: Binding(
                        get: { dictation.isTestCase },
                        set: { isOn in
                            var updated = dictation
                            updated.isTestCase = isOn
                            if isOn, (updated.expectedText ?? "").isEmpty {
                                updated.expectedText = expected.isEmpty ? dictation.bestText : expected
                                expected = updated.expectedText ?? ""
                            }
                            model.save(updated)
                        })
                )
                .tint(Theme.accentText)
            }
            .padding(.top, 8)
        } label: {
            Text("For testing").font(.subheadline).foregroundStyle(Theme.text)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private static func explain(_ reason: GuardVerdict.Reason?) -> String {
        switch reason {
        case .empty: "The model returned nothing, so your words were kept."
        case .tooLong: "It was longer than what you said, so your words were kept."
        case .addedContent: "It contained words you didn't say, so your words were kept."
        case .lostContent: "It dropped words you said, so your words were kept."
        case .changedLayout: "It turned a sentence into a menu path, so your words were kept."
        case nil: "Your words were kept."
        }
    }
}

private extension View {
    func secondaryAction() -> some View {
        frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hairline))
            .foregroundStyle(Theme.text)
    }
}

/// Plays a dictation's recording, with its progress.
@MainActor @Observable
final class RecordingPlayer {
    private(set) var isPlaying = false
    private(set) var progress = 0.0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Timer?

    func toggle(_ url: URL) {
        if isPlaying {
            player?.pause()
            isPlaying = false
            return
        }
        if player == nil {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try? AVAudioSession.sharedInstance().setActive(true)
            player = try? AVAudioPlayer(contentsOf: url)
        }
        guard let player, player.play() else { return }
        isPlaying = true
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let player = self.player else { return }
                self.progress = player.duration > 0 ? player.currentTime / player.duration : 0
                if !player.isPlaying {
                    self.isPlaying = false
                    if self.progress > 0.98 { self.progress = 0 }
                    self.ticker?.invalidate()
                }
            }
        }
    }

    func stop() {
        player?.stop()
        player = nil
        ticker?.invalidate()
        isPlaying = false
        progress = 0
    }
}

/// Fades a view in and out while something is under way. Still when Reduce Motion is on.
private struct Pulse: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.4 : 1)
            .onChange(of: on, initial: true) { _, on in
                if on, !reduceMotion {
                    withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { dim = true }
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dim = false }
                }
            }
    }
}
