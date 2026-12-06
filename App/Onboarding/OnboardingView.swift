import DictationCore
import SwiftUI

/// The first-run flow, one screen per step.
struct OnboardingView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.pages) private var pages

    private var onboarding: OnboardingModel { model.onboarding }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // On two pages the bar keeps to the left one, above the heading.
            topBar
                .padding(.horizontal, 24)
                .frame(width: pages.map { CGFloat($0.left) })
                .padding(.leading, pages.map { CGFloat($0.leftFrame - $0.left) } ?? 0)
            Group {
                switch onboarding.step {
                case .welcome: WelcomeStep(onboarding: onboarding)
                case .whatItDoes: WhatItDoesStep(onboarding: onboarding)
                case .microphone: MicrophoneStep(onboarding: onboarding)
                case .firstDictation: FirstDictationStep(model: model)
                case .keyboardSetup: KeyboardSetupStep(onboarding: onboarding)
                case .keyboardPractice: KeyboardPracticeStep(onboarding: onboarding)
                case .model: ModelStep(model: model)
                case .done: DoneStep(onboarding: onboarding)
                }
            }
            .id(onboarding.step)
            .transition(
                reduceMotion
                    ? .opacity
                    : .asymmetric(
                        insertion: .opacity.combined(with: .offset(x: 28)),
                        removal: .opacity.combined(with: .offset(x: -28))))
        }
        .padding(.bottom, 12)
        .background(Theme.background.ignoresSafeArea())
        .animation(.snappy(duration: 0.32), value: onboarding.step)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { onboarding.refresh() }
        }
    }

    /// Back, how far along, and Skip. Empty on the welcome and done screens.
    private var topBar: some View {
        HStack(spacing: 14) {
            if onboarding.flow.canGoBack {
                Button {
                    onboarding.back()
                } label: {
                    Image(systemName: "chevron.left").font(.body.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .background(Theme.surface, in: Circle())
                }
                .accessibilityLabel("Back")
            }
            if let progress = onboarding.flow.progress {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.hairline)
                        Capsule().fill(Theme.accent).frame(width: proxy.size.width * progress)
                    }
                }
                .frame(height: 4)
                .accessibilityLabel("Setup progress")
                .accessibilityValue("\(Int(progress * 100)) percent")
            } else {
                Spacer()
            }
            if onboarding.flow.canSkip {
                Button("Skip") { onboarding.skip() }
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .accessibilityIdentifier("onboardingSkip")
            }
        }
        .foregroundStyle(Theme.text)
        .frame(height: 44)
        .padding(.bottom, 8)
    }
}

// MARK: Shared pieces

/// A step's parts. On one page they stack: the heading, the thing itself, a note, the buttons.
/// On an unfolded iPhone the heading keeps the left page and the rest takes the right, which
/// comes out from the fold as the phone opens. The first and last screens put their mark on the
/// left page instead.
private struct StepPages<Lead: View, Stage: View, Note: View, Actions: View>: View {
    var stageOnLeft = false
    /// The stage sits right under the heading instead of in the middle of the room left over.
    var stageAtTop = false
    var gap: CGFloat?
    @ViewBuilder var lead: Lead
    @ViewBuilder var stage: Stage
    @ViewBuilder var note: Note
    @ViewBuilder var actions: Actions
    @Environment(\.pages) private var pages
    @Environment(\.pageReveal) private var pageReveal

    var body: some View {
        // One layout that changes shape, so folding the phone keeps what each step has on screen.
        let layout =
            pages == nil
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            VStack(spacing: 0) {
                lead
                if stageOnLeft {
                    Spacer(minLength: gap)
                    stage
                    Spacer(minLength: gap)
                }
            }
            .padding(.horizontal, 24)
            .frame(width: pages.map { CGFloat($0.left) })
            .frame(width: pages.map { CGFloat($0.leftFrame) }, alignment: .trailing)
            .frame(maxHeight: pages == nil ? nil : .infinity, alignment: .top)
            .background(Theme.background)
            // Above the right page, which comes out from under the fold.
            .zIndex(1)
            VStack(spacing: 0) {
                if !stageOnLeft {
                    if !stageAtTop { Spacer(minLength: gap) }
                    stage
                    Spacer(minLength: gap)
                }
                note
                actions
            }
            .padding(.horizontal, 24)
            .frame(width: pages.map { CGFloat($0.right) })
            .frame(width: pages.map { CGFloat($0.rightFrame) }, alignment: .leading)
            .frame(maxHeight: pages == nil ? nil : .infinity, alignment: .bottom)
            .comesOutFromTheFold(pages == nil ? 1 : pageReveal)
        }
    }
}

/// A step's heading in the serif, as on the home screen: plain words, then an orange italic
/// phrase.
private struct StepTitle: View {
    let title: String
    var accent: String?
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            (Text(title).foregroundStyle(Theme.text)
                + Text(accent.map { " " + $0 } ?? "").italic().foregroundStyle(Theme.accentText))
                .font(Theme.display(34))
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

/// Short reassurances with an icon each, in one card.
private struct FactList: View {
    let facts: [(symbol: String, text: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: fact.symbol)
                        .foregroundStyle(Theme.accentText)
                        .frame(width: 22)
                    Text(fact.text)
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                if index < facts.count - 1 {
                    Divider().overlay(Theme.hairline).padding(.leading, 48)
                }
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.hairline))
    }
}

struct PrimaryButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.accent, in: Capsule())
            .foregroundStyle(Theme.onAccent)
        }
        .accessibilityIdentifier("onboardingPrimary")
    }
}

private struct QuietButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        // Same size as the main button's label, so the pair reads as one group.
        Button(title, action: action)
            .font(.headline.weight(.medium))
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.top, 14)
    }
}

private struct Card<Content: View>: View {
    var label: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label {
                Text(label.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.secondary)
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: Steps

private struct WelcomeStep: View {
    let onboarding: OnboardingModel
    @State private var bars = false
    @State private var name = false
    @State private var rest = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StepPages(stageOnLeft: true) {
        } stage: {
            // The mark never moves: everything else arrives around it.
            BarsMark(height: 132, shown: bars)
            wordmark.padding(.top, 18)
        } note: {
            VStack(spacing: 10) {
                (Text("Your voice,\n").foregroundStyle(Theme.text)
                    + Text("typed.").italic().foregroundStyle(Theme.accentText))
                    .font(Theme.display(32))
                    .multilineTextAlignment(.center)
                Text("Typed into any app. All on this iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .opacity(rest ? 1 : 0)
            .offset(y: rest || reduceMotion ? 0 : 10)
            .padding(.bottom, 28)
        } actions: {
            PrimaryButton(title: "Get started") { onboarding.advance() }
                .opacity(rest ? 1 : 0)
        }
        .task {
            bars = true
            try? await Task.sleep(for: .milliseconds(750))
            name = true
            try? await Task.sleep(for: .milliseconds(1100))
            withAnimation(.easeOut(duration: 0.5)) { rest = true }
        }
    }

    /// "Dictate", arriving one letter at a time: each fades up out of a blur.
    private var wordmark: some View {
        HStack(spacing: -0.5) {
            ForEach(Array("Dictate".enumerated()), id: \.offset) { index, letter in
                Text(String(letter))
                    .opacity(name ? 1 : 0)
                    .blur(radius: name || reduceMotion ? 0 : 7)
                    .offset(y: name || reduceMotion ? 0 : 10)
                    .animation(.easeOut(duration: 0.55).delay(Double(index) * 0.08), value: name)
            }
        }
        .font(.system(size: 44, weight: .bold))
        .foregroundStyle(Theme.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dictate")
    }
}

private struct WhatItDoesStep: View {
    let onboarding: OnboardingModel
    @State private var dropped = false

    @State private var tidied = false

    private static let cleaned = "So I'm running ten minutes late, start without me."
    private static let marks = DroppedWords.mark(
        raw: "um, so I'm I'm running like ten minutes late, uh start without me", cleaned: cleaned)

    var body: some View {
        StepPages {
            StepTitle(
                title: "Say it the way",
                accent: "you'd say it.",
                detail: "Dictate keeps your words and drops the ums and the stumbles.")
        } stage: {
            Card(label: dropped ? "What Dictate types" : "What you said") {
                ZStack(alignment: .topLeading) {
                    // The words fall away first, then the tidied sentence takes their place.
                    FillerDrop(marks: Self.marks, dropped: dropped, font: Theme.display(24)).opacity(tidied ? 0 : 1)
                    Text(Self.cleaned).font(Theme.display(24)).foregroundStyle(Theme.text).opacity(tidied ? 1 : 0)
                }
                .frame(minHeight: 120, alignment: .top)
                .animation(.easeInOut(duration: 0.3), value: tidied)
            }
        } note: {
            Label("Nothing you say leaves your phone.", systemImage: "lock.fill")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .padding(.bottom, 20)
        } actions: {
            PrimaryButton(title: "Next") { onboarding.advance() }
        }
        .task {
            // Loops: the messy sentence, the fillers falling away, a pause on the clean one.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1700))
                dropped = true
                try? await Task.sleep(for: .milliseconds(650))
                tidied = true
                try? await Task.sleep(for: .milliseconds(2400))
                tidied = false
                dropped = false
            }
        }
    }
}

private struct MicrophoneStep: View {
    let onboarding: OnboardingModel
    @State private var asked = false
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StepPages {
            StepTitle(title: "Dictate needs your", accent: "microphone.")
        } stage: {
            ZStack {
                Circle().stroke(Theme.accent.opacity(0.35), lineWidth: 2)
                    .frame(width: 132, height: 132)
                    .scaleEffect(pulse ? 1.25 : 0.9)
                    .opacity(pulse ? 0 : 1)
                Circle().fill(Theme.accent).frame(width: 96, height: 96)
                Image(systemName: "mic.fill").font(.system(size: 38)).foregroundStyle(Theme.onAccent)
            }
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true }
            }
        } note: {
            FactList(facts: [
                ("iphone", "Apple's speech model turns your voice into text on this iPhone."),
                ("icloud.slash", "The audio is never uploaded, and nothing is sent anywhere."),
                ("clock.arrow.circlepath", "Recordings made in the app are deleted after 7 days."),
            ])
            .padding(.bottom, 20)
        } actions: {
            if asked, !onboarding.microphoneGranted {
                Text("The microphone is off for Dictate. Turn it on in Settings to carry on.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 16)
                PrimaryButton(title: "Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else {
                PrimaryButton(title: onboarding.microphoneGranted ? "Continue" : "Allow microphone") {
                    Task {
                        await onboarding.requestMicrophone()
                        asked = true
                    }
                }
            }
        }
        .onChange(of: onboarding.microphoneGranted) { _, granted in
            // Granted in Settings after a refusal: carry on without another tap.
            if granted, asked { onboarding.advance() }
        }
    }
}

private struct FirstDictationStep: View {
    let model: AppModel
    @State private var dropped = false
    @State private var tidied = false

    private var session: DictationSession { model.session }

    var body: some View {
        StepPages {
            StepTitle(title: title.plain, accent: title.accent, detail: detail)
        } stage: {
            content
        } note: {
        } actions: {
            control
        }
        .onChange(of: session.state) { _, state in
            guard case .done = state else {
                dropped = false
                tidied = false
                return
            }
            // The removed words fall away, then the tidied text takes their place.
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                dropped = true
                try? await Task.sleep(for: .milliseconds(800))
                tidied = true
            }
        }
        .onDisappear {
            if case .recording = session.state { model.stopDictation() }
        }
    }

    private var title: (plain: String, accent: String?) {
        if case .done = session.state { return ("That's", "it.") }
        return ("Try it.", "Say anything.")
    }

    private var detail: String {
        switch session.state {
        case .done: "It's on your clipboard too, ready to paste."
        case .recording: "Tap the button again when you're done."
        case .starting, .cleaning: "One moment."
        default: "Tap the mic and talk for a few seconds. Ums are welcome."
        }
    }

    @ViewBuilder private var content: some View {
        switch session.state {
        case .recording(let partial, _):
            VStack(spacing: 22) {
                LevelDots(level: model.micLevel, color: Theme.accent)
                Text(partial.isEmpty ? "Listening…" : partial)
                    .font(Theme.display(24))
                    .foregroundStyle(partial.isEmpty ? Theme.secondary : Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(6)
                    .truncationMode(.head)
            }
        case .cleaning(let raw, _):
            Card(label: "Tidying up") {
                Text(raw).font(Theme.display(22)).foregroundStyle(Theme.secondary)
            }
        case .done(let dictation):
            Card(label: "Dictate typed") {
                if let cleaned = dictation.cleanedText, !tidied {
                    FillerDrop(
                        marks: DroppedWords.mark(raw: dictation.rawText, cleaned: cleaned), dropped: dropped,
                        font: Theme.display(22))
                } else {
                    Text(dictation.bestText).font(Theme.display(22)).foregroundStyle(Theme.text)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: tidied)
        case .empty:
            Text("Didn't catch anything. Try once more.").foregroundStyle(Theme.secondary)
        case .failed(let message):
            Text(message).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        default:
            // Something to say, for anyone stuck for words.
            Card(label: "Try saying") {
                Text("“Um, so I’m, I’m running like ten minutes late, uh, start without me.”")
                    .font(Theme.display(22).italic())
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    @ViewBuilder private var control: some View {
        switch session.state {
        case .done:
            PrimaryButton(title: "Next") { model.onboarding.advance() }
            QuietButton(title: "Try again") { model.startDictation() }
        case .recording:
            micButton(systemImage: "stop.fill", label: "Stop") { model.stopDictation() }
        case .starting, .cleaning:
            micButton(systemImage: "mic.fill", label: "Working") {}.disabled(true).opacity(0.4)
        default:
            micButton(systemImage: "mic.fill", label: "Start dictation") { model.startDictation() }
        }
    }

    private func micButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 30))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 84, height: 84)
                .background(Theme.accent, in: Circle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("onboardingMic")
        .padding(.bottom, 12)
    }
}

private struct KeyboardSetupStep: View {
    let onboarding: OnboardingModel
    /// True once the user has been to Settings and come back.
    @State private var wentToSettings = false
    @State private var added = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        StepPages(gap: 16) {
            StepTitle(
                title: added ? "Keyboard" : "Add the Dictate",
                accent: added ? "added." : "keyboard.",
                detail: added
                    ? "One more step: try it."
                    : "So you can dictate in WhatsApp, Messages and everywhere else. These steps stay with you in Settings.")
        } stage: {
            if added {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 84))
                    .foregroundStyle(Theme.accentText)
                    .transition(.scale.combined(with: .opacity))
            } else {
                SetupGuidePlayer(guide: onboarding.guide)
                    .aspectRatio(3 / 2, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.hairline))
                    .accessibilityLabel(
                        "Steps: tap Keyboards, turn on Dictate, turn on Allow Full Access, tap Allow, come back to Dictate.")
                FactList(facts: [
                    ("lock.fill", "Full Access lets the keyboard use the microphone and your dictionary. It doesn't send what you type or say anywhere.")
                ])
                .padding(.top, 12)
            }
        } note: {
        } actions: {
            if !added {
                PrimaryButton(title: wentToSettings ? "Open Settings again" : "Open Settings") {
                    wentToSettings = true
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                if wentToSettings {
                    QuietButton(title: "I've turned it on") { onboarding.confirmKeyboard() }
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: added)
        .onAppear { onboarding.guide.play(dark: colorScheme == .dark) }
        .onDisappear { onboarding.guide.stop() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, wentToSettings else { return }
            onboarding.guide.stop()
            onboarding.refresh()
            if onboarding.keyboardEnabled {
                added = true
                Task {
                    try? await Task.sleep(for: .milliseconds(1300))
                    onboarding.advance()
                }
            } else {
                onboarding.guide.play(dark: colorScheme == .dark)
            }
        }
    }
}

private struct KeyboardPracticeStep: View {
    let onboarding: OnboardingModel
    @State private var text = ""
    @FocusState private var focused: Bool

    private var dictated: Bool { text.split(separator: " ").count >= 2 }

    var body: some View {
        StepPages(stageAtTop: true, gap: 12) {
            StepTitle(
                title: dictated ? "You're" : "Now try the",
                accent: dictated ? "dictating." : "keyboard.",
                detail: dictated ? "That works the same in every app." : nil)
            VStack(alignment: .leading, spacing: 12) {
                row(done: onboarding.keyboardOnScreen || dictated) {
                    Text("Hold \(Image(systemName: "globe")) on the keyboard and pick Dictate")
                }
                row(done: dictated) {
                    Text("Tap \(Image(systemName: "mic.fill")), say something, then \(Image(systemName: "checkmark"))")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 18)
        } stage: {
            TextField("Your message appears here", text: $text, axis: .vertical)
                .focused($focused)
                .font(.title3)
                .lineLimit(2...5)
                .padding(16)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(Theme.text)
                .padding(.top, 18)
                .accessibilityIdentifier("practiceField")
            if !dictated {
                Text("If the keyboard asks for Full Access, turn it on in Settings, General, Keyboard, Keyboards, Dictate.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
            }
        } note: {
        } actions: {
            if dictated {
                PrimaryButton(title: "Next") {
                    focused = false
                    onboarding.advance()
                }
            }
        }
        .animation(.snappy, value: dictated)
        .animation(.snappy, value: onboarding.keyboardOnScreen)
        .onAppear { focused = true }
        .task {
            // The keyboard leaves a note in the shared folder while it is on screen.
            while !Task.isCancelled {
                onboarding.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func row(done: Bool, @ViewBuilder label: () -> Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Theme.accentText : Theme.secondary)
            label()
                .font(.body)
                .foregroundStyle(done ? Theme.secondary : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ModelStep: View {
    let model: AppModel

    private var state: ModelDownloader.State { model.downloader.state }

    var body: some View {
        StepPages {
            StepTitle(title: "Get the better", accent: "cleanup model.")
        } stage: {
            switch state {
            case .downloading, .ready, .failed:
                Card(label: label) {
                    switch state {
                    case .downloading(let fraction):
                        ProgressView(value: fraction).tint(Theme.accent)
                        Text("Keep Dictate open until it finishes. You can carry on meanwhile.")
                            .font(.footnote).foregroundStyle(Theme.secondary)
                    case .ready:
                        Label("Qwen3.5 2B is on this iPhone", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.accentText)
                    case .failed(let message):
                        Text(message).font(.footnote).foregroundStyle(Theme.secondary)
                    case .notDownloaded:
                        EmptyView()
                    }
                }
            case .notDownloaded:
                FactList(facts: [
                    (
                        "sparkles",
                        AppleCleaner.isAvailable
                            ? "Qwen3.5 2B tidies text in the app better than the built-in model."
                            : "Qwen3.5 2B tidies text in the app: punctuation, lists and slips of the tongue."
                    ),
                    ("iphone", "It runs on this iPhone, so nothing you say leaves it."),
                    ("arrow.down.circle", "One download, \(Settings.defaultOpenModelDownload). Wi-Fi recommended."),
                    (
                        "keyboard",
                        AppleCleaner.isAvailable
                            ? "The keyboard keeps using Apple's model, which is built in."
                            : "The keyboard takes out ums, repeats and slips with plain rules."
                    ),
                ])
            }
        } note: {
        } actions: {
            switch state {
            case .notDownloaded, .failed:
                PrimaryButton(title: "Download (\(Settings.defaultOpenModelDownload))", systemImage: "arrow.down.circle") {
                    Task { await model.downloader.download() }
                }
                QuietButton(title: "Later, in Settings") { model.onboarding.skip() }
            case .downloading, .ready:
                PrimaryButton(title: "Next") { model.onboarding.advance() }
            }
        }
    }

    private var label: String {
        switch state {
        case .downloading(let fraction): "Downloading \(Int(fraction * 100))%"
        case .ready: "Ready"
        case .failed: "Download stopped"
        case .notDownloaded: "Optional"
        }
    }
}

private struct DoneStep: View {
    let onboarding: OnboardingModel
    @State private var shown = false

    var body: some View {
        StepPages(stageOnLeft: true) {
        } stage: {
            BarsMark(height: 110, shown: shown, swaying: true)
        } note: {
            StepTitle(title: "You're", accent: "set.")
            VStack(spacing: 10) {
                tip("button.programmable", "Put Start dictation on the Action Button to begin from anywhere.")
                tip("switch.2", "Add the Dictate button to Control Center.")
                tip("character.book.closed", "Teach it names it gets wrong in Settings, Dictionary.")
            }
            .padding(.vertical, 20)
        } actions: {
            PrimaryButton(title: "Start dictating") { onboarding.finish() }
        }
        .onAppear { shown = true }
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.accentText).frame(width: 24)
            Text(text).font(.subheadline).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    }
}
