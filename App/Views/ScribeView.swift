import DictationCore
import SwiftUI

/// The recorder on an iPhone Duo stood half open like a small laptop. The lower half is a floor
/// where a scribe sits and listens; the upper half is a wall with a sheet of paper, where a pencil
/// writes what it hears. When the cleanup is done, the scribe crosses out the words it left out
/// and writes in the ones it changed, so the edits stay on the page.
struct ScribeView: View {
    let model: AppModel
    /// The hinge, in radians, which tilts the floor.
    let hingeAngle: Double?
    /// Puts the recorder away.
    let close: () -> Void
    /// How many of the finished dictation's edits are on the page so far.
    @State private var shownEdits = 0
    @State private var editing: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: DictationSession { model.session }

    var body: some View {
        GeometryReader { proxy in
            let half = proxy.size.height / 2
            VStack(spacing: 0) {
                wall
                    .frame(height: half)
                floor(width: proxy.size.width)
                    .frame(height: half)
            }
            .overlay(alignment: .top) { foldShade.offset(y: half - 7) }
        }
        .ignoresSafeArea()
        .background(Theme.background)
        .onChange(of: session.state, initial: true) { _, state in writeEdits(for: state) }
        .onDisappear { editing?.cancel() }
    }

    // MARK: The wall

    private var wall: some View {
        ZStack(alignment: .top) {
            Theme.background
            ScrollView {
                page
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 40)
                    .padding(.vertical, 36)
            }
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .scrollIndicators(.hidden)
            .background(Theme.surface)
            .shadow(color: .black.opacity(0.08), radius: 14, y: 8)
            .rotationEffect(.degrees(-1))
            .padding(.horizontal, 96)
            .padding(.top, 96)
            .padding(.bottom, 48)
            // A strip of tape holding the sheet up.
            Rectangle()
                .fill(Theme.accent.opacity(0.4))
                .frame(width: 90, height: 24)
                .rotationEffect(.degrees(2))
                .padding(.top, 84)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var page: some View {
        let words = pageWords
        if words.isEmpty {
            Text(placeholder)
                .font(Self.hand)
                .foregroundStyle(Theme.secondary)
        } else {
            WordFlow(spacing: 9, lineSpacing: 4) {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    HandWord(word: word, reduceMotion: reduceMotion)
                        // The pencil rests at the end of the last word, never on a line of its own.
                        .overlay(alignment: .topTrailing) {
                            if pencilShown, index == words.count - 1 {
                                Pencil(level: model.micLevel, reduceMotion: reduceMotion)
                                    .offset(x: 40, y: -12)
                            }
                        }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(words.filter { !$0.struck }.map(\.text).joined(separator: " "))
        }
    }

    static let hand = Font.custom("Noteworthy-Light", size: 30)

    /// The words on the page: what is being heard, then the dictation with its edits.
    private var pageWords: [PageWord] {
        switch session.state {
        case .recording(let partial, _):
            return words(partial)
        case .cleaning(let raw, _):
            return words(raw)
        case .done(let dictation):
            guard let cleaned = dictation.cleanedText else { return words(dictation.rawText) }
            return DroppedWords.edits(raw: dictation.rawText, cleaned: cleaned).enumerated().compactMap { index, edit in
                let applied = index < shownEdits
                switch edit.kind {
                case .kept: return PageWord(text: edit.text, struck: false)
                case .dropped: return PageWord(text: edit.text, struck: applied)
                case .added: return applied ? PageWord(text: edit.text, struck: false) : nil
                }
            }
        default:
            return []
        }
    }

    private func words(_ text: String) -> [PageWord] {
        text.split(whereSeparator: \.isWhitespace).map { PageWord(text: String($0), struck: false) }
    }

    private var placeholder: String {
        switch session.state {
        case .empty: "Didn't catch anything."
        case .failed(let message): message
        default: "Listening…"
        }
    }

    private var pencilShown: Bool {
        switch session.state {
        case .recording: true
        case .done(let dictation): dictation.cleanedText != nil && shownEdits < editCount(dictation)
        default: false
        }
    }

    private func editCount(_ dictation: Dictation) -> Int {
        guard let cleaned = dictation.cleanedText else { return 0 }
        return DroppedWords.edits(raw: dictation.rawText, cleaned: cleaned).count
    }

    /// Once the cleanup is done, the edits go onto the page one at a time; kept words take no time.
    private func writeEdits(for state: SessionState) {
        editing?.cancel()
        guard case .done(let dictation) = state, let cleaned = dictation.cleanedText else {
            shownEdits = 0
            return
        }
        let edits = DroppedWords.edits(raw: dictation.rawText, cleaned: cleaned)
        guard !reduceMotion else {
            shownEdits = edits.count
            return
        }
        shownEdits = 0
        editing = Task {
            try? await Task.sleep(for: .milliseconds(350))
            for (index, edit) in edits.enumerated() {
                guard !Task.isCancelled else { return }
                if edit.kind != .kept { try? await Task.sleep(for: .milliseconds(260)) }
                withAnimation(.easeOut(duration: 0.22)) { shownEdits = index + 1 }
            }
        }
    }

    // MARK: The floor

    private func floor(width: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Floorboards(hingeAngle: hingeAngle)
            VStack(spacing: 14) {
                ScribeFigure(level: model.micLevel, mood: mood, reduceMotion: reduceMotion)
                    .frame(width: 230, height: 210)
                    .padding(.top, 28)
                heard
                Spacer(minLength: 12)
                controls
                    .padding(.bottom, 36)
            }
            .frame(maxWidth: 600)
        }
    }

    private var foldShade: some View {
        Rectangle()
            .fill(Theme.text.opacity(0.06))
            .frame(height: 14)
            .shadow(color: .black.opacity(0.14), radius: 12)
            .accessibilityHidden(true)
    }

    private var mood: ScribeFigure.Mood {
        switch session.state {
        case .recording: .listening
        case .cleaning: .thinking
        case .done(let dictation): pencilShown || shownEdits < editCount(dictation) ? .fixing : .pleased
        case .empty, .failed: .puzzled
        default: .listening
        }
    }

    /// A line under the scribe saying what it is doing.
    private var heard: some View {
        let (text, loud) = heardLine
        return Text(text)
            .font(.callout.weight(.medium))
            .foregroundStyle(loud ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 18)
            .frame(height: 40)
            .background(loud ? Theme.accent : Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.hairline))
            .contentTransition(.opacity)
            .animation(.easeInOut(duration: 0.15), value: text)
    }

    private var heardLine: (String, Bool) {
        switch session.state {
        case .idle, .starting:
            return ("Getting ready", false)
        case .recording(let partial, _):
            guard let last = partial.split(whereSeparator: \.isWhitespace).last.map(String.init) else {
                return ("Listening", false)
            }
            let word = last.trimmingCharacters(in: .punctuationCharacters)
            if HistoryDigest.isFiller(word) { return ("“\(word)”, leaving that out", false) }
            return ("Heard “\(word)”", false)
        case .cleaning:
            return ("Reading it over", false)
        case .done(let dictation):
            if case .fixing = mood { return ("Fixing a few things", true) }
            return (dictation.cleanedText == nil ? "Copied, as you said it" : "Copied", false)
        case .empty:
            return ("Didn't hear anything", false)
        case .failed:
            return ("Something went wrong", false)
        }
    }

    @ViewBuilder private var controls: some View {
        switch session.state {
        case .idle, .starting, .recording:
            HStack(spacing: 34) {
                round("xmark", label: "Cancel") {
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
                Color.clear.frame(width: 52, height: 52)
            }
        case .cleaning:
            ProgressView().tint(Theme.secondary).frame(height: 76)
        case .done:
            VStack(spacing: 12) {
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
                .frame(maxWidth: 420)
                Text("Close the phone to fold it up")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
        case .empty, .failed:
            HStack(spacing: 10) {
                PrimaryButton(title: "Try again") { model.startDictation() }
                Button("Close") { close() }
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 12)
            }
            .frame(maxWidth: 420)
        }
    }

    private var isRecording: Bool {
        if case .recording = session.state { return true }
        return false
    }

    private func round(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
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
}

/// A word on the scribe's page.
struct PageWord: Equatable {
    let text: String
    let struck: Bool
}

/// One handwritten word, crossed out in orange when the cleanup left it out.
private struct HandWord: View {
    let word: PageWord
    let reduceMotion: Bool

    var body: some View {
        Text(word.text)
            .font(ScribeView.hand)
            .foregroundStyle(word.struck ? Theme.secondary : Theme.text)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(Theme.accent)
                    .frame(height: 4)
                    .rotationEffect(.degrees(-2))
                    .scaleEffect(x: word.struck ? 1 : 0, anchor: .leading)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: word.struck)
                    .accessibilityHidden(true)
            }
            .transition(.opacity.combined(with: .offset(y: 4)))
    }
}

/// The pencil, at the end of the last word, twitching with the voice.
private struct Pencil: View {
    let level: Float
    let reduceMotion: Bool

    var body: some View {
        let tilt = reduceMotion ? 0 : Double(level) * 8
        Image(systemName: "pencil")
            .font(.system(size: 40, weight: .regular))
            .foregroundStyle(Theme.accent)
            .rotationEffect(.degrees(-tilt))
            .animation(.easeOut(duration: 0.12), value: level)
            .accessibilityHidden(true)
    }
}

/// Floorboards running away towards the fold. The more the phone is folded, the more they
/// meet, so the floor seems to lie flat in front of the wall.
private struct Floorboards: View {
    let hingeAngle: Double?

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.floor))
            let degrees = (hingeAngle ?? .pi * 0.6) * 180 / .pi
            // 1 is boards running straight; smaller pulls their far ends in towards the middle.
            let narrowing = 0.45 + 0.55 * min(1, max(0, (degrees - 60) / 120))
            let board: CGFloat = 120
            let middle = size.width / 2
            var x = middle.truncatingRemainder(dividingBy: board) - board * 4
            while x < size.width + board * 4 {
                var line = Path()
                line.move(to: CGPoint(x: middle + (x - middle) * narrowing, y: 0))
                line.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(line, with: .color(Theme.text.opacity(0.09)), lineWidth: 2)
                x += board
            }
        }
        .accessibilityHidden(true)
    }
}
