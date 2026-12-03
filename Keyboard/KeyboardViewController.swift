import DictationCore
import TypingModel
import UIKit

/// The Dictate keyboard: ordinary typing keys with a microphone in the bar above them.
/// It records and transcribes by itself (`InKeyboardDictation`), tidies the text with Apple's
/// model and types it. If recording here ever fails, it asks the app instead, which listens in
/// the background and hands the transcript back through the shared folder.
final class KeyboardViewController: UIInputViewController {
    private enum Mode: Equatable {
        case idle
        /// The app is being opened to turn listening on.
        case opening
        /// Start was sent; waiting for the app to say it is recording.
        case waitingToRecord
        case recording
        /// Stop was sent; waiting for the whole transcript.
        case finishing
        case cleaning
        case notice(String)
    }

    private var mode: Mode = .idle { didSet { modeSince = .now; render() } }
    private var modeSince = Date.now
    /// The id of the start command this keyboard last sent. Only states answering it count.
    private var turn: UUID?
    private var link: KeyboardLink? { DictateLink.link }
    /// The shared folder needs Full Access on a phone. The simulator does not enforce that and
    /// offers no way to grant it from outside, so there the check is skipped.
    private var canReachApp: Bool {
        #if targetEnvironment(simulator)
            true
        #else
            hasFullAccess
        #endif
    }
    private var observer: DarwinObserver?
    private var timer: Timer?
    private let memory = UserDefaults(suiteName: DictateLink.group)
    private lazy var typing = TypingAssistant(memory: memory)
    private let haptics = UIImpactFeedbackGenerator(style: .light)

    /// The emoji keyboard: off, browsing the panel, or searching with the keys.
    private enum EmojiMode: Equatable { case off, browsing, searching }
    private var emojiMode: EmojiMode = .off { didSet { render() } }
    private lazy var emojiRecents = EmojiRecents(defaults: memory)
    private lazy var emojiPanel: EmojiPanel? = typing.emojiIndex.map { EmojiPanel(index: $0, recents: emojiRecents) }
    private lazy var emojiSearch: EmojiSearchBar? = typing.emojiIndex.map { EmojiSearchBar(index: $0, recents: emojiRecents) }
    private var barContents: [UIView] = []
    private var cleaning: Task<Void, Never>?
    /// The recorder that works inside the keyboard. Made on first use.
    private var inKeyboard: InKeyboardDictation?
    /// True from the mic tap until the text is typed, while the keyboard records by itself.
    private var recordingHere = false
    private var lastSeenNote = Date.distantPast
    /// Set when recording inside the keyboard failed: for the rest of this keyboard session
    /// the mic goes through the app, as it did before.
    private var inKeyboardBroken = false
    private static let longestRecording: TimeInterval = 5 * 60
    /// True right after a suggestion was picked, which adds a space: punctuation typed next
    /// goes before that space.
    private var autoSpace = false
    private var lastKeyWasSpace = false

    private let keyPad = KeyPad()
    private let panel = UIView()
    private let preview = UILabel()
    private let status = UILabel()
    private let source = UILabel()
    private let waveform = Waveform()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var levelTimer: Timer?
    private let message = UILabel()
    private let suggestionRow = UIStackView()
    private let mic = UIButton(type: .custom)
    private let done = UIButton(type: .custom)
    private let globe = UIButton(type: .system)
    private let undo = UIButton(type: .system)
    private let cancel = UIButton(type: .system)
    /// Tidies the paragraph before the cursor with Apple's model.
    private let tidy = UIButton(type: .system)
    /// A rewrite under way, shown in the bar and cancelled if the keyboard goes.
    private var rewriting: Task<Void, Never>?
    /// The last text typed and the transcript it was tidied from, while the two can be swapped.
    private var swappable: (typed: String, raw: String)? { didSet { render() } }

    private static let accent = UIColor(red: 1.0, green: 0.54, blue: 0.24, alpha: 1)

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        buildLayout()
        typing.load(from: self, dictionary: link?.readDictionary())
        render()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        observer = DarwinObserver(DictateLink.stateChanged) { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MemoryLog.sample()
            Task { @MainActor in self?.refresh() }
        }
        MemoryLog.note("appeared")
        globe.isHidden = !needsInputModeSwitchKey
        keyPad.returnTitle = ReturnKeyLabel.title(for: textDocumentProxy.returnKeyType)
        // Tells the app's setup screens that the keyboard is on screen with Full Access.
        try? link?.keyboardSeen(at: .now)
        if mode == .opening { mode = .idle }
        // A recording with no keyboard driving it (this one was restarted mid-dictation):
        // end it. The app keeps what was said.
        if mode == .idle, let state = link?.readState(), state.phase == .recording, state.isListening(now: .now) {
            send(.stop)
        }
        refresh()
        updateTyping()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        observer = nil
        timer?.invalidate()
        timer = nil
        keyPad.stopRepeatingDelete()
        rewriting?.cancel()
        rewriting = nil
        levelTimer?.invalidate()
        levelTimer = nil
        // Nobody is looking at the keyboard any more: do not leave a recording running.
        // The app saves what was said.
        if recordingHere {
            // What was heard is kept in the app, uncleaned, like a recording the app made.
            let startedAt = inKeyboard?.startedAt
            let heard = inKeyboard?.cancel() ?? ""
            cleaning?.cancel()
            cleaning = nil
            if mode != .cleaning, !heard.isEmpty, let startedAt {
                save(raw: heard, id: UUID(), startedAt: startedAt, result: nil)
            }
            recordingHere = false
            mode = .idle
        } else if mode == .recording || mode == .waitingToRecord || mode == .finishing {
            send(.stop)
            mode = .idle
        }
    }

    // MARK: Actions

    private func micTapped() {
        guard canReachApp, let link else {
            mode = .notice("Turn on Allow Full Access for Dictate in Settings, General, Keyboard, Keyboards.")
            return
        }
        if recordingHere {
            stopRecordingHere()
            return
        }
        switch mode {
        case .recording:
            send(.stop)
            mode = .finishing
        case .idle, .notice, .opening:
            if !inKeyboardBroken, InKeyboardDictation.isAllowed {
                startRecordingHere()
            } else if link.readState()?.isListening(now: .now) == true {
                start()
            } else {
                try? link.requestStart(at: .now)
                mode = open(DictateLink.listenURL) ? .opening : .notice(Self.openAppNotice)
            }
        case .waitingToRecord, .finishing, .cleaning:
            break
        }
    }

    private func cancelTapped() {
        if recordingHere {
            // Nothing is typed or saved.
            inKeyboard?.cancel()
            cleaning?.cancel()
            cleaning = nil
            recordingHere = false
            mode = .idle
            return
        }
        switch mode {
        case .waitingToRecord, .recording, .finishing:
            send(.cancel)
            turn = nil
            mode = .idle
        case .cleaning:
            // The words stay saved in the app; nothing is typed here.
            cleaning?.cancel()
            cleaning = nil
            mode = .idle
        default:
            break
        }
    }

    // MARK: Recording inside the keyboard

    private func startRecordingHere() {
        swappable = nil
        preview.text = ""
        recordingHere = true
        mode = .waitingToRecord
        let recorder = inKeyboard ?? InKeyboardDictation(host: view)
        inKeyboard = recorder
        recorder.onEvent = { [weak self] event in self?.handle(event) }
        MemoryLog.note("mic-tapped")
        recorder.start(dictionary: link?.readDictionary())
    }

    private func handle(_ event: InKeyboardDictation.Event) {
        guard recordingHere else { return }
        switch event {
        case .started(let microphone):
            source.text = microphone
            if mode == .waitingToRecord { mode = .recording }
            MemoryLog.note("recording")
        case .level(let level):
            waveform.level = level
        case .text(let heard):
            if mode == .recording { preview.text = heard }
        case .failed:
            // Recording here did not work (iOS may have closed this route). Carry out the tap
            // through the app instead, and keep doing so until the keyboard is next loaded.
            let startedAt = inKeyboard?.startedAt
            let heard = inKeyboard?.cancel() ?? ""
            inKeyboardBroken = true
            if mode == .waitingToRecord {
                recordingHere = false
                mode = .idle
                micTapped()
            } else if mode == .recording, !heard.isEmpty, let startedAt {
                // It broke off mid-sentence: what was heard is still tidied and typed.
                finish(raw: heard, id: UUID(), recordedHereAt: startedAt)
            } else if mode == .recording {
                recordingHere = false
                mode = .notice("Recording stopped. Tap to try again.")
            }
        }
    }

    private func stopRecordingHere() {
        guard mode == .recording || mode == .waitingToRecord, let recorder = inKeyboard else { return }
        let startedAt = recorder.startedAt ?? .now
        mode = .finishing
        MemoryLog.note("stop-tapped")
        Task { @MainActor in
            let heard = await recorder.stop()
            MemoryLog.note("heard words=\(heard.split(separator: " ").count)")
            guard recordingHere, mode == .finishing else { return }
            if heard.isEmpty {
                recordingHere = false
                mode = .notice("Didn't catch anything.")
            } else {
                finish(raw: heard, id: UUID(), recordedHereAt: startedAt)
            }
        }
    }

    /// Leaves a dictation the keyboard made by itself for the app's history.
    private func save(raw: String, id: UUID, startedAt: Date, result: LinkResult?) {
        var dictation = Dictation(
            id: id, createdAt: startedAt, durationSeconds: Date.now.timeIntervalSince(startedAt), rawText: raw,
            cleanupStatus: .uncleaned, hasAudio: false)
        if let result { dictation.apply(result) }
        try? link?.writeDictation(dictation)
    }

    private func start() {
        swappable = nil
        link?.clearStartRequest()
        try? link?.keyboardSeen(at: .now)
        turn = send(.start)
        preview.text = ""
        mode = .waitingToRecord
    }

    @discardableResult
    private func send(_ kind: LinkCommand.Kind) -> UUID {
        let command = LinkCommand(kind: kind, sentAt: .now)
        try? link?.send(command)
        DictateLink.post(DictateLink.commandSent)
        return command.id
    }

    /// Gives up on the current dictation. Always tells the app to stop, so a recording is never
    /// left running with nobody watching it.
    private func abandon(_ message: String) {
        send(.stop)
        mode = .notice(message)
    }

    /// Reads what the app last said and moves on accordingly. Called on every change the app
    /// announces, and twice a second so a silent app is noticed.
    private func refresh() {
        // "Still here", every couple of seconds, for the app's setup screens.
        if Date.now.timeIntervalSince(lastSeenNote) > 2 {
            lastSeenNote = .now
            try? link?.keyboardSeen(at: .now)
        }
        if recordingHere {
            if mode == .recording, let startedAt = inKeyboard?.startedAt,
                Date.now.timeIntervalSince(startedAt) > Self.longestRecording
            {
                stopRecordingHere()
            }
            return
        }
        guard let link else { return }
        let now = Date.now
        let latest = link.readState()
        let listening = latest?.isListening(now: now) == true
        let waited = now.timeIntervalSince(modeSince)
        // What the app says about the dictation this keyboard started. Anything else in the
        // file is left over from an earlier one.
        let state = latest?.turn == turn ? latest : nil
        if mode == .waitingToRecord || mode == .recording { try? link.keyboardSeen(at: now) }

        switch mode {
        case .idle, .notice:
            // Back from opening the app: carry out the tap that sent us there.
            if listening, link.startRequested(now: now) { start() } else { renderStatus(listening: listening) }
        case .opening:
            // The user is on their way to the app. The first moments are the switch itself, so
            // nothing starts then. After that, a listening app means they are back.
            if waited > 1.5, listening, link.startRequested(now: now) {
                start()
            } else if waited > 6, !listening {
                link.clearStartRequest()
                mode = .notice(Self.openAppNotice)
            }
        case .waitingToRecord:
            if state?.phase == .recording {
                mode = .recording
            } else if state?.phase == .failed {
                mode = .notice(state?.message ?? "Couldn't start recording.")
            } else if state?.phase == .finished {
                mode = .finishing
                refresh()
            } else if waited > 4 {
                abandon("Dictate didn't answer. Tap to try again.")
            }
        case .recording:
            guard let state, listening || state.phase == .finished else {
                abandon("Listening stopped. What you said is saved in Dictate.")
                return
            }
            switch state.phase {
            case .recording:
                preview.text = state.text
                if let microphone = state.microphone { source.text = microphone }
            case .finished, .failed: mode = .finishing; refresh()
            case .idle: break
            }
        case .finishing:
            if let state, state.phase == .finished {
                if state.text.isEmpty {
                    mode = .notice("Didn't catch anything.")
                } else if let id = state.dictationID, id.uuidString != memory?.string(forKey: "lastTyped") {
                    finish(raw: state.text, id: id)
                }
            } else if state?.phase == .failed {
                mode = .notice(state?.message ?? "Couldn't hear that. Try again.")
            } else if waited > 8 {
                abandon("Dictate didn't answer. What you said is saved in the app.")
            }
        case .cleaning:
            break
        }
    }

    /// Tidies the transcript with Apple's model, which runs inside iOS and so works from a
    /// keyboard, then types the result. If the tidy-up fails or is rejected, the transcript is typed.
    private func finish(raw: String, id: UUID, recordedHereAt: Date? = nil) {
        memory?.set(id.uuidString, forKey: "lastTyped")
        preview.text = raw
        mode = .cleaning
        cleaning = Task { @MainActor in
            let started = Date.now
            // Without Apple's model (an iPhone 15 or older), and whenever its answer is rejected or
            // late, the rules still take out stutters and the like.
            let model: (any Cleaner)? = AppleCleaner.isAvailable ? AppleCleaner() : nil
            let result = await CleanupPipeline(cleaner: model, chunkTimeout: .seconds(8), guardLevel: .strict).run(raw) {
                [weak self] partial in
                Task { @MainActor in
                    guard let self, self.mode == .cleaning else { return }
                    self.preview.text = partial
                }
            }
            MemoryLog.note("cleaned status=\(result.status.rawValue)")
            guard !Task.isCancelled, mode == .cleaning else { return }
            cleaning = nil
            let typed = type(result.text)
            swappable = result.text == raw ? nil : (typed, raw)
            let outcome = LinkResult(
                dictationID: id, run: result, cleanerName: result.cleanedByRules ? RuleCleanup.name : model?.name,
                seconds: Date.now.timeIntervalSince(started))
            if let recordedHereAt {
                save(raw: raw, id: id, startedAt: recordedHereAt, result: outcome)
                recordingHere = false
            } else {
                try? link?.writeResult(outcome)
            }
            mode = .idle
            updateTyping()
        }
    }

    /// Types the text, with a space first when it would otherwise run into the previous word.
    /// Returns exactly what was inserted.
    @discardableResult
    private func type(_ text: String) -> String {
        let proxy = textDocumentProxy
        var text = text
        if let last = proxy.documentContextBeforeInput?.last, !last.isWhitespace { text = " " + text }
        proxy.insertText(text)
        return text
    }

    /// Swaps the tidied text just typed for the exact words that were said. Only while the
    /// tidied text is still the last thing in the box.
    private func useOriginal() {
        guard let swap = swappable else { return }
        swappable = nil
        let proxy = textDocumentProxy
        guard proxy.documentContextBeforeInput?.hasSuffix(swap.typed) == true else { return }
        for _ in swap.typed { proxy.deleteBackward() }
        proxy.insertText((swap.typed.hasPrefix(" ") ? " " : "") + swap.raw)
    }

    /// What to say when listening is off and the keyboard won't open the app itself.
    private static let openAppNotice: String = {
        #if KEYBOARD_OPENS_APP_NO
            "Open the Dictate app to start listening, then come back here."
        #else
            "Open the Dictate app once, then come back and tap again."
        #endif
    }()

    /// Opens the app. A keyboard has no supported way to do this, so it reaches the hosting
    /// process's application object through the responder chain, as other dictation keyboards do.
    /// App Review's keyboard rules (4.4.1) forbid launching other apps, so a build with
    /// `DICTATE_KEYBOARD_OPENS_APP=NO` leaves this out and asks the user to open the app instead.
    /// The start request is still written, so the dictation begins when they come back.
    private func open(_ url: URL) -> Bool {
        #if KEYBOARD_OPENS_APP_NO
            return false
        #else
            return openThroughResponderChain(url)
        #endif
    }

    #if !KEYBOARD_OPENS_APP_NO
    private func openThroughResponderChain(_ url: URL) -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector), NSStringFromClass(Swift.type(of: current)).contains("Application") {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let implementation = unsafeBitCast(current.method(for: selector), to: Open.self)
                implementation(current, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = current.next
        }
        return false
    }
    #endif

    // MARK: Typing

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateTyping()
    }

    /// A new selection may offer rewrites, and a cleared one takes them away.
    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        updateTyping()
    }

    /// Autocorrect stays out of fields that ask for it off, and of addresses.
    private var autocorrects: Bool {
        let proxy = textDocumentProxy
        if proxy.autocorrectionType == .no { return false }
        switch proxy.keyboardType {
        case .URL, .emailAddress, .twitter: return false
        default: return true
        }
    }

    private var smartQuotes: Bool { textDocumentProxy.smartQuotesType != .no }

    /// The letter keys where they are now, for reading taps as words.
    private var letterKeys: EnglishTyping.Keys? {
        keyPad.letterGeometry.map { .init(centres: $0.centres, pitch: $0.pitch, bottomRowY: $0.bottomRowY, space: $0.space) }
    }

    /// The word before the one being typed, which steers corrections and predictions.
    private var previousWord: String? {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let current = TypingRules.currentWord(before: before)
        let rest = before.dropLast(current.count)
        // A sentence end means a fresh start: nothing before it predicts the next word.
        guard let last = rest.last(where: { !$0.isWhitespace }), last.isLetter || last == "'" || last == "’" else { return nil }
        let word = TypingRules.currentWord(before: String(rest.reversed().drop(while: { $0.isWhitespace }).reversed()))
        return word.isEmpty ? nil : word
    }

    private func handle(_ key: KeyPad.Key) {
        if emojiMode == .searching, let search = emojiSearch {
            // The keys type into the emoji search, not the document.
            switch key {
            case .character(let character): search.update(search.query + character)
            case .space: search.update(search.query + " ")
            case .delete, .deleteWord: search.update(String(search.query.dropLast()))
            case .ret, .emoji: emojiMode = .browsing
            default: break
            }
            return
        }
        if key == .emoji {
            emojiPanel?.refresh()
            emojiMode = .browsing
            return
        }
        swappable = nil
        if case .notice = mode { mode = .idle }
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput
        if key != .delete { typing.forgetCorrection() }
        // Delete straight after a swipe takes the whole swiped word, as Apple's keyboard does.
        if key == .delete, let swipe = typing.lastSwipe,
            TypingRules.currentWord(before: before) == swipe.word, before?.hasSuffix(swipe.word) == true
        {
            for _ in swipe.word { proxy.deleteBackward() }
            typing.forgetSwipe()
            lastKeyWasSpace = false
            updateTyping()
            return
        }
        typing.forgetSwipe()
        switch key {
        case .character(let character):
            if autoSpace, ".,?!:;".contains(character), before?.last == " " { proxy.deleteBackward() }
            let upper = keyPad.face == .letters && keyPad.shift != .off
            if ".,?!:;".contains(character) { correctWord(ending: character) }
            var typed = upper ? character.uppercased() : character
            if smartQuotes { typed = SmartQuotes.curl(typed, before: proxy.documentContextBeforeInput ?? "") }
            proxy.insertText(typed)
            if keyPad.shift == .once { keyPad.shift = .off }
            if keyPad.face != .letters, character == "'" { keyPad.face = .letters }
        case .space:
            if lastKeyWasSpace, TypingRules.doubleSpaceMakesFullStop(before: before) {
                proxy.deleteBackward()
                proxy.insertText(". ")
            } else if !correctWord(ending: " ") {
                proxy.insertText(" ")
            }
            if keyPad.face != .letters { keyPad.face = .letters }
        case .ret:
            proxy.insertText("\n")
        case .delete:
            if !undoCorrection() { proxy.deleteBackward() }
        case .deleteWord:
            deleteWord()
        case .moveCursor(let offset):
            proxy.adjustTextPosition(byCharacterOffset: offset)
        case .shift, .face, .emoji:
            break
        }
        lastKeyWasSpace = key == .space
        autoSpace = false
        updateTyping()
    }

    // MARK: Rewriting

    /// The ✨ button shows when there is a sentence or more before the cursor to tidy.
    private var canTidy: Bool {
        guard mode == .idle, rewriting == nil, emojiMode == .off, AppleRewriter.isAvailable else { return false }
        guard (textDocumentProxy.selectedText ?? "").isEmpty else { return false }
        let paragraph = Rewrite.paragraph(before: textDocumentProxy.documentContextBeforeInput ?? "")
        return TextStats.words(paragraph).count >= 3
    }

    private func rewriteSelection(_ selected: String, style: Rewrite.Style) {
        runRewrite(selected, style: style) { [weak self] result in
            guard let self, self.textDocumentProxy.selectedText == selected else { return nil }
            // Typing over a selection replaces it.
            self.textDocumentProxy.insertText(result)
            return (result, selected)
        }
    }

    /// Fixes the paragraph that ends at the cursor.
    private func tidyParagraph() {
        let paragraph = Rewrite.paragraph(before: textDocumentProxy.documentContextBeforeInput ?? "")
        // Spaces around the words stay as they are; only the words are rewritten.
        let body = String(paragraph.drop(while: { $0.isWhitespace }))
        let words = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let trailing = String(body.dropFirst(words.count))
        guard !words.isEmpty else { return }
        runRewrite(words, style: .fix) { [weak self] result in
            guard let self, (self.textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(body) else { return nil }
            for _ in body { self.textDocumentProxy.deleteBackward() }
            self.textDocumentProxy.insertText(result + trailing)
            return (result + trailing, body)
        }
    }

    /// Runs a rewrite with Apple's model and applies it with `apply`, if the text is still there.
    /// `apply` returns what it typed and what that replaced, so ↶ can put the old text back.
    private func runRewrite(
        _ text: String, style: Rewrite.Style, apply: @escaping (String) -> (typed: String, replaced: String)?
    ) {
        guard rewriting == nil else { return }
        typing.forgetCorrection()
        swappable = nil
        rewriting = Task { @MainActor [weak self] in
            defer {
                self?.rewriting = nil
                self?.updateTyping()
            }
            let result = try? await AppleRewriter.rewrite(text, style: style)
            guard let self, !Task.isCancelled else { return }
            guard let result else {
                self.mode = .notice("Couldn't rewrite that. Nothing was changed.")
                return
            }
            if let swap = apply(result) { self.swappable = (swap.typed, swap.replaced) }
        }
        updateTyping()
    }

    /// Types the word a swipe drew, with a space before it when it follows another word.
    private func swiped(_ points: [CGPoint], times: [TimeInterval]) {
        swappable = nil
        if case .notice = mode { mode = .idle }
        let proxy = textDocumentProxy
        typing.forgetCorrection()
        // A word half typed and then swiped after is ended first.
        if !TypingRules.currentWord(before: proxy.documentContextBeforeInput).isEmpty { proxy.insertText(" ") }
        let before = proxy.documentContextBeforeInput ?? ""
        let capital = keyPad.shift != .off
        guard let word = typing.readSwipe(
            points, times: times, previous: previousWord, keys: letterKeys, capital: capital, smartQuotes: smartQuotes)
        else { return }
        if let last = before.last, !last.isWhitespace, !"([{“‘\"'/@#".contains(last) { proxy.insertText(" ") }
        proxy.insertText(keyPad.shift == .locked ? word.uppercased() : word)
        if keyPad.shift == .once { keyPad.shift = .off }
        lastKeyWasSpace = false
        autoSpace = false
        UIDevice.current.playInputClick()
        updateTyping()
    }

    /// Corrects the word before the cursor as it ends. With a space as the ending, the space is
    /// typed here too, and true comes back.
    @discardableResult
    private func correctWord(ending terminator: String) -> Bool {
        let proxy = textDocumentProxy
        let word = TypingRules.currentWord(before: proxy.documentContextBeforeInput)
        guard autocorrects,
            let fix = typing.correction(for: word, previous: previousWord, keys: letterKeys, smartQuotes: smartQuotes)
        else { return false }
        for _ in word { proxy.deleteBackward() }
        proxy.insertText(fix)
        typing.didCorrect(.init(original: word, replacement: fix, terminator: terminator))
        if terminator == " " {
            proxy.insertText(" ")
            return true
        }
        return false
    }

    /// Delete straight after an autocorrection puts back what was typed, and remembers it.
    private func undoCorrection() -> Bool {
        guard let last = typing.lastCorrection else { return false }
        let proxy = textDocumentProxy
        let expected = last.replacement + last.terminator
        guard (proxy.documentContextBeforeInput ?? "").hasSuffix(expected) else {
            typing.forgetCorrection()
            return false
        }
        for _ in expected { proxy.deleteBackward() }
        proxy.insertText(last.original)
        typing.keep(last.original)
        return true
    }

    /// Deletes the word before the cursor, with the spaces after it; or one mark of punctuation.
    private func deleteWord() {
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        guard !before.isEmpty else {
            proxy.deleteBackward()
            return
        }
        var count = 0
        var rest = Substring(before)
        while let last = rest.last, last == " " {
            count += 1
            rest = rest.dropLast()
        }
        if let last = rest.last, !(last.isLetter || last.isNumber || last == "'" || last == "’") {
            count += 1
        } else {
            while let last = rest.last, last.isLetter || last.isNumber || last == "'" || last == "’" {
                count += 1
                rest = rest.dropLast()
            }
        }
        for _ in 0..<max(count, 1) { proxy.deleteBackward() }
    }

    /// Sets shift for the start of a sentence and refreshes the suggestions.
    private func updateTyping() {
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput
        if keyPad.shift != .locked {
            let wantsCapital: Bool
            switch proxy.autocapitalizationType {
            case .some(.none): wantsCapital = false
            case .some(.words): wantsCapital = before?.last.map { $0.isWhitespace } ?? true
            case .some(.allCharacters): wantsCapital = true
            default: wantsCapital = TypingRules.startsSentence(before: before)
            }
            keyPad.shift = wantsCapital ? .once : .off
        }
        let word = TypingRules.currentWord(before: before)
        typing.wordChanged(to: word)
        showSuggestions(for: word)
        render()
    }

    private func showSuggestions(for word: String) {
        suggestionRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard mode == .idle else { return }
        if rewriting != nil {
            let working = UILabel()
            working.text = "Rewriting…"
            working.font = .systemFont(ofSize: 15)
            working.textColor = .secondaryLabel
            working.textAlignment = .center
            suggestionRow.addArrangedSubview(working)
            return
        }
        // Text selected: offer to rewrite it.
        if let selected = textDocumentProxy.selectedText, !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            AppleRewriter.isAvailable
        {
            for style in Rewrite.Style.allCases {
                let button = UIButton(type: .system)
                button.setTitle(style == .fix ? "✨ Fix" : style.title, for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
                button.tintColor = .label
                button.addAction(UIAction { [weak self] _ in self?.rewriteSelection(selected, style: style) }, for: .touchUpInside)
                suggestionRow.addArrangedSubview(button)
            }
            return
        }
        let found = typing.suggestions(
            for: word, previous: previousWord, keys: letterKeys, autocorrects: autocorrects, smartQuotes: smartQuotes)
        guard !found.isEmpty else { return }
        func button(_ title: String, bold: Bool = false, action: @escaping () -> Void) -> UIButton {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 17, weight: bold ? .semibold : .regular)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.tintColor = .label
            button.addAction(UIAction { _ in action() }, for: .touchUpInside)
            return button
        }
        if let emoji = found.emoji {
            suggestionRow.addArrangedSubview(button(emoji) { [weak self] in
                self?.textDocumentProxy.insertText(emoji + " ")
                self?.updateTyping()
            })
        }
        if let typed = found.typed {
            // Keeps exactly what was typed, and remembers it.
            suggestionRow.addArrangedSubview(button("“\(typed)”") { [weak self] in
                self?.typing.keep(typed)
                self?.use(typed, replacing: word)
            })
        }
        if let correction = found.correction {
            suggestionRow.addArrangedSubview(button(correction, bold: true) { [weak self] in
                self?.use(correction, replacing: word)
            })
        }
        for other in found.others {
            suggestionRow.addArrangedSubview(button(other) { [weak self] in self?.use(other, replacing: word) })
        }
    }

    private func use(_ suggestion: String, replacing word: String) {
        let proxy = textDocumentProxy
        guard TypingRules.currentWord(before: proxy.documentContextBeforeInput) == word else { return }
        if let swipe = typing.lastSwipe, swipe.word == word {
            // Another reading of a swipe: swap the word, and leave the cursor after it.
            for _ in word { proxy.deleteBackward() }
            proxy.insertText(suggestion)
            typing.forgetSwipe()
            updateTyping()
            return
        }
        for _ in word { proxy.deleteBackward() }
        proxy.insertText(suggestion + " ")
        autoSpace = true
        lastKeyWasSpace = false
        UIDevice.current.playInputClick()
        updateTyping()
    }

    // MARK: Views

    private var isBusy: Bool {
        switch mode {
        case .waitingToRecord, .recording, .finishing, .cleaning: true
        default: false
        }
    }

    private func render() {
        let busy = isBusy
        keyPad.isHidden = busy || emojiMode == .browsing
        emojiPanel?.isHidden = busy || emojiMode != .browsing
        emojiSearch?.isHidden = busy || emojiMode != .searching
        barContents.forEach { $0.isHidden = emojiMode == .searching && !busy }
        if emojiMode == .searching {
            keyPad.face = .letters
            keyPad.shift = .off
        }
        panel.isHidden = !busy
        mic.isHidden = busy
        done.isHidden = !busy
        cancel.isHidden = !busy
        undo.isHidden = busy || swappable == nil
        tidy.isHidden = !canTidy
        done.isEnabled = mode == .recording || mode == .waitingToRecord
        let working = mode == .finishing || mode == .cleaning
        done.configuration?.image = working ? nil : UIImage(systemName: "checkmark")
        done.alpha = working ? 0.6 : 1
        working ? spinner.startAnimating() : spinner.stopAnimating()
        waveform.isWaiting = mode != .recording
        source.isHidden = mode != .recording
        if mode == .recording, levelTimer == nil, !recordingHere {
            levelTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let link = self.link else { return }
                    self.waveform.level = link.readLevel()
                }
            }
        } else if mode != .recording {
            levelTimer?.invalidate()
            levelTimer = nil
            waveform.level = 0
        }

        var note: String?
        switch mode {
        case .idle:
            if !canReachApp {
                note = "Allow Full Access to dictate."
            } else if swappable != nil {
                note = "↶ puts back your exact words"
            } else if (textDocumentProxy.documentContextBeforeInput ?? "").isEmpty,
                (textDocumentProxy.documentContextAfterInput ?? "").isEmpty
            {
                note = "Tap the mic to speak →"
            }
        case .opening: note = "Opening Dictate. Come back here when it says listening."
        case .notice(let text): note = text
        case .waitingToRecord: status.text = "Starting"
        case .recording: status.text = "Listening"
        case .finishing: status.text = "Finishing"
        case .cleaning: status.text = "Tidying up"
        }
        if busy {
            message.isHidden = true
            suggestionRow.isHidden = true
        } else {
            message.text = note
            message.isHidden = note == nil
            suggestionRow.isHidden = note != nil
        }
    }

    private func renderStatus(listening: Bool) {
        render()
    }

    private func barButton(_ symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system, primaryAction: UIAction { _ in action() })
        button.setImage(
            UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)),
            for: .normal)
        button.tintColor = .label
        button.accessibilityLabel = label
        return button
    }

    private func roundButton(_ button: UIButton, symbol: String, label: String, action: @escaping () -> Void) {
        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = Self.accent
        configuration.baseForegroundColor = .black
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
        configuration.contentInsets = .zero
        button.configuration = configuration
        button.accessibilityLabel = label
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    }

    private func buildLayout() {
        // Top bar.
        globe.setImage(UIImage(systemName: "globe"), for: .normal)
        globe.tintColor = .label
        globe.accessibilityLabel = "Next keyboard"
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        globe.isHidden = true

        let undoButton = barButton("arrow.uturn.backward", label: "Use my exact words") { [weak self] in self?.useOriginal() }
        undo.setImage(undoButton.image(for: .normal), for: .normal)
        undo.tintColor = .label
        undo.accessibilityLabel = undoButton.accessibilityLabel
        undo.addAction(UIAction { [weak self] _ in self?.useOriginal() }, for: .touchUpInside)

        var cancelLook = UIButton.Configuration.filled()
        cancelLook.cornerStyle = .capsule
        cancelLook.baseBackgroundColor = .systemGray3
        cancelLook.baseForegroundColor = .label
        cancelLook.image = UIImage(systemName: "xmark")
        cancelLook.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        cancelLook.contentInsets = .zero
        cancel.configuration = cancelLook
        cancel.translatesAutoresizingMaskIntoConstraints = false
        cancel.widthAnchor.constraint(equalToConstant: 40).isActive = true
        cancel.heightAnchor.constraint(equalToConstant: 40).isActive = true
        cancel.accessibilityLabel = "Cancel dictation"
        cancel.addAction(UIAction { [weak self] _ in self?.cancelTapped() }, for: .touchUpInside)

        roundButton(mic, symbol: "mic.fill", label: "Start dictation") { [weak self] in self?.micTapped() }
        mic.accessibilityIdentifier = "dictateMic"
        roundButton(done, symbol: "checkmark", label: "Finish dictation") { [weak self] in self?.micTapped() }

        suggestionRow.axis = .horizontal
        suggestionRow.distribution = .fillEqually
        suggestionRow.spacing = 4

        message.font = .preferredFont(forTextStyle: .footnote)
        message.textColor = .secondaryLabel
        message.textAlignment = .center
        message.numberOfLines = 2
        message.adjustsFontSizeToFitWidth = true

        tidy.setImage(
            UIImage(systemName: "sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)),
            for: .normal)
        tidy.tintColor = Self.accent
        tidy.accessibilityLabel = "Fix what I typed"
        tidy.addAction(UIAction { [weak self] _ in self?.tidyParagraph() }, for: .touchUpInside)
        let leading = UIStackView(arrangedSubviews: [globe, undo, tidy, cancel])
        leading.spacing = 4
        let middle = UIView()
        for view in [suggestionRow, message] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            middle.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: middle.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: middle.trailingAnchor),
                view.topAnchor.constraint(equalTo: middle.topAnchor),
                view.bottomAnchor.constraint(equalTo: middle.bottomAnchor),
            ])
        }
        let trailing = UIView()
        for button in [mic, done] {
            button.translatesAutoresizingMaskIntoConstraints = false
            trailing.addSubview(button)
            NSLayoutConstraint.activate([
                button.centerXAnchor.constraint(equalTo: trailing.centerXAnchor),
                button.centerYAnchor.constraint(equalTo: trailing.centerYAnchor),
                button.widthAnchor.constraint(equalToConstant: 40),
                button.heightAnchor.constraint(equalToConstant: 40),
            ])
        }
        leading.setContentHuggingPriority(.required, for: .horizontal)
        middle.setContentHuggingPriority(.defaultLow, for: .horizontal)
        middle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = UIStackView(arrangedSubviews: [leading, middle, trailing])
        bar.spacing = 6
        bar.alignment = .fill
        barContents = [leading, middle, trailing]
        if let emojiSearch {
            emojiSearch.isHidden = true
            emojiSearch.onEmoji = { [weak self] emoji in self?.textDocumentProxy.insertText(emoji) }
            emojiSearch.onDone = { [weak self] in self?.emojiMode = .browsing }
            emojiSearch.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(emojiSearch)
            NSLayoutConstraint.activate([
                emojiSearch.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
                emojiSearch.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
                emojiSearch.topAnchor.constraint(equalTo: bar.topAnchor),
                emojiSearch.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            ])
        }

        // Recording panel, shown in place of the keys.
        // Like Wispr: the waveform, then "Listening" and the microphone's name, centred.
        // The words heard so far sit below, quiet, so the speaker can glance at them.
        status.font = .systemFont(ofSize: 16, weight: .medium)
        status.textColor = .label
        status.textAlignment = .center
        source.font = .systemFont(ofSize: 14)
        source.textColor = .secondaryLabel
        source.textAlignment = .center
        source.text = "iPhone Microphone"
        preview.numberOfLines = 2
        preview.lineBreakMode = .byTruncatingHead
        preview.font = .systemFont(ofSize: 14)
        preview.textColor = .tertiaryLabel
        preview.textAlignment = .center
        waveform.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let labels = UIStackView(arrangedSubviews: [status, source])
        labels.axis = .vertical
        labels.spacing = 2
        let panelStack = UIStackView(arrangedSubviews: [waveform, labels, preview])
        panelStack.axis = .vertical
        panelStack.spacing = 14
        panelStack.setCustomSpacing(28, after: labels)

        spinner.color = .label
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        done.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: done.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: done.centerYAnchor),
        ])
        panelStack.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(panelStack)

        keyPad.onKey = { [weak self] key in self?.handle(key) }
        keyPad.onCharacterTap = { [weak self] point in self?.typing.noteTap(point) }
        keyPad.onSwipe = { [weak self] points, times in self?.swiped(points, times: times) }
        // A light tap on every key, as Apple's keyboard gives. iOS only lets a keyboard with
        // Full Access use the haptic engine.
        keyPad.onTouchDown = { [weak self] in
            guard let self, self.hasFullAccess else { return }
            self.haptics.impactOccurred(intensity: 0.6)
        }

        let keys = UIView()
        var keyViews: [UIView] = [keyPad, panel]
        if let emojiPanel {
            keyViews.append(emojiPanel)
            emojiPanel.isHidden = true
            emojiPanel.onEmoji = { [weak self] emoji in self?.textDocumentProxy.insertText(emoji) }
            emojiPanel.onDelete = { [weak self] in self?.textDocumentProxy.deleteBackward() }
            emojiPanel.onClose = { [weak self] in self?.emojiMode = .off }
            emojiPanel.onSearch = { [weak self] in
                self?.emojiSearch?.update("")
                self?.emojiMode = .searching
            }
        }
        for view in keyViews {
            view.translatesAutoresizingMaskIntoConstraints = false
            keys.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: keys.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: keys.trailingAnchor),
                view.topAnchor.constraint(equalTo: keys.topAnchor),
                view.bottomAnchor.constraint(equalTo: keys.bottomAnchor),
            ])
        }

        let stack = UIStackView(arrangedSubviews: [bar, keys])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let height = view.heightAnchor.constraint(equalToConstant: 44 + KeyPad.height + 8)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height,
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
            bar.heightAnchor.constraint(equalToConstant: 44),
            keys.heightAnchor.constraint(equalToConstant: KeyPad.height),
            leading.widthAnchor.constraint(greaterThanOrEqualToConstant: 32),
            {
                // As narrow as its visible buttons allow, so the suggestions get the room.
                let snug = leading.widthAnchor.constraint(equalToConstant: 32)
                snug.priority = .defaultHigh
                return snug
            }(),
            trailing.widthAnchor.constraint(equalToConstant: 52),
            panelStack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            panelStack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
            panelStack.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
        ])
        bar.isLayoutMarginsRelativeArrangement = true
        bar.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 4)
    }
}

/// Lets the keys click like the system keyboard when the user has keyboard clicks on.
extension UIInputView: @retroactive UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}
