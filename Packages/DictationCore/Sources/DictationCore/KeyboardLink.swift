import Foundation

/// What the app tells the keyboard. The app rewrites this whenever anything changes.
public struct LinkState: Codable, Sendable, Equatable {
    public enum Phase: String, Codable, Sendable {
        case idle, recording, finished, failed
    }

    /// A heartbeat older than this means the app is gone.
    public static let staleAfter: TimeInterval = 4

    /// Refreshed about once a second while the app holds the microphone open.
    public var heartbeat: Date
    /// When the app will close the microphone if nothing more is dictated.
    public var listeningUntil: Date
    public var phase: Phase
    public var dictationID: UUID?
    /// The id of the start command this state answers. The keyboard ignores recording, finished
    /// and failed states that are not for the start it sent, so an old state is never mistaken
    /// for news.
    public var turn: UUID?
    /// The transcript so far while recording; the whole transcript once finished.
    public var text: String
    /// What to show when `phase` is `.failed`.
    public var message: String?
    /// The microphone being listened to, as iOS names it ("iPhone Microphone", "AirPods Pro").
    public var microphone: String?

    public init(
        heartbeat: Date, listeningUntil: Date, phase: Phase, dictationID: UUID? = nil, turn: UUID? = nil,
        text: String, message: String? = nil
    ) {
        self.turn = turn
        self.heartbeat = heartbeat
        self.listeningUntil = listeningUntil
        self.phase = phase
        self.dictationID = dictationID
        self.text = text
        self.message = message
    }

    /// True while the app is alive with the microphone open, so a dictation can start at once.
    public func isListening(now: Date) -> Bool {
        now < listeningUntil && now.timeIntervalSince(heartbeat) < Self.staleAfter
    }
}

/// What the keyboard asks of the app.
public struct LinkCommand: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case start, stop
        /// Stop and throw the recording away.
        case cancel
    }

    /// Commands older than this are ignored: they were meant for an app that was not there.
    public static let staleAfter: TimeInterval = 15

    public var id: UUID
    public var kind: Kind
    public var sentAt: Date

    public init(id: UUID = UUID(), kind: Kind, sentAt: Date) {
        self.id = id
        self.kind = kind
        self.sentAt = sentAt
    }
}

/// How the keyboard's cleanup of one dictation went, sent back so the app's history has it.
public struct LinkResult: Codable, Sendable, Equatable {
    public var dictationID: UUID
    public var cleanedText: String?
    public var status: Dictation.CleanupStatus
    public var cleanerName: String?
    public var cleanupSeconds: Double?
    public var rejectedCleanup: String?
    public var rejectionReason: GuardVerdict.Reason?

    public init(
        dictationID: UUID, cleanedText: String?, status: Dictation.CleanupStatus, cleanerName: String?,
        cleanupSeconds: Double?, rejectedCleanup: String? = nil, rejectionReason: GuardVerdict.Reason? = nil
    ) {
        self.dictationID = dictationID
        self.cleanedText = cleanedText
        self.status = status
        self.cleanerName = cleanerName
        self.cleanupSeconds = cleanupSeconds
        self.rejectedCleanup = rejectedCleanup
        self.rejectionReason = rejectionReason
    }

    public init(dictationID: UUID, run: CleanupResult, cleanerName: String?, seconds: Double) {
        self.init(
            dictationID: dictationID, cleanedText: run.status == .uncleaned ? nil : run.text, status: run.status,
            cleanerName: cleanerName, cleanupSeconds: seconds,
            rejectedCleanup: run.rejectedOutputs.isEmpty ? nil : run.rejectedOutputs.joined(separator: "\n\n"),
            rejectionReason: run.rejections.first)
    }
}

extension Dictation {
    public mutating func apply(_ result: LinkResult) {
        cleanedText = result.cleanedText
        cleanupStatus = result.status
        cleanerName = result.cleanerName
        cleanupSeconds = result.cleanupSeconds
        rejectedCleanup = result.rejectedCleanup
        rejectionReason = result.rejectionReason
    }
}

/// Small files in a folder both the app and the keyboard can reach. The keyboard cannot use the
/// microphone, so it asks the app to record and reads the transcript back from here.
public struct KeyboardLink: Sendable {
    private let directory: URL
    private var fm: FileManager { .default }

    public init(directory: URL) {
        self.directory = directory
    }

    private var stateURL: URL { directory.appendingPathComponent("state.json") }
    private var startRequestURL: URL { directory.appendingPathComponent("start-request.json") }
    private var presenceURL: URL { directory.appendingPathComponent("keyboard-seen.json") }
    private var levelURL: URL { directory.appendingPathComponent("level") }
    private var commands: URL { directory.appendingPathComponent("commands", isDirectory: true) }
    private var results: URL { directory.appendingPathComponent("results", isDirectory: true) }

    private func write<Value: Encodable>(_ value: Value, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    private func read<Value: Decodable>(_ type: Value.Type, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Reads and removes every file in a folder, oldest name first.
    private func drain<Value: Decodable>(_ type: Value.Type, from folder: URL) -> [Value] {
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return files.compactMap { url in
            defer { try? fm.removeItem(at: url) }
            return read(type, from: url)
        }
    }

    // MARK: App to keyboard

    public func writeState(_ state: LinkState) throws {
        try write(state, to: stateURL)
    }

    public func readState() -> LinkState? {
        read(LinkState.self, from: stateURL)
    }

    // MARK: Keyboard to app

    public func send(_ command: LinkCommand) throws {
        // The name sorts by send time, so commands are taken in order.
        let name = String(format: "%017.3f-%@.json", command.sentAt.timeIntervalSince1970, command.id.uuidString)
        try write(command, to: commands.appendingPathComponent(name))
    }

    /// Every waiting command, in the order sent. Each is returned once. Stale ones are dropped.
    public func takeCommands(now: Date) -> [LinkCommand] {
        drain(LinkCommand.self, from: commands).filter {
            now.timeIntervalSince($0.sentAt) < LinkCommand.staleAfter
        }
    }

    public func writeResult(_ result: LinkResult) throws {
        try write(result, to: results.appendingPathComponent("\(result.dictationID.uuidString).json"))
    }

    public func takeResults() -> [LinkResult] {
        drain(LinkResult.self, from: results)
    }

    // MARK: Voice level

    /// How loud the speaker is right now, 0 to 1. Written about 20 times a second while the
    /// keyboard records, so it is four raw bytes rather than JSON.
    public func writeLevel(_ level: Float) throws {
        var value = min(max(level, 0), 1)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(bytes: &value, count: MemoryLayout<Float>.size).write(to: levelURL, options: .atomic)
    }

    public func readLevel() -> Float {
        guard let data = try? Data(contentsOf: levelURL), data.count == MemoryLayout<Float>.size else { return 0 }
        return data.withUnsafeBytes { $0.load(as: Float.self) }
    }

    // MARK: In-keyboard dictation

    private var dictations: URL { directory.appendingPathComponent("dictations", isDirectory: true) }
    private var dictionaryURL: URL { directory.appendingPathComponent("dictionary.json") }

    /// A dictation the keyboard recorded and cleaned by itself, left for the app's history.
    public func writeDictation(_ dictation: Dictation) throws {
        try write(dictation, to: dictations.appendingPathComponent("\(dictation.id.uuidString).json"))
    }

    /// The keyboard's dictations since the last call, oldest first. Each is handed over once.
    public func takeDictations() -> [Dictation] {
        drain(Dictation.self, from: dictations).sorted { $0.createdAt < $1.createdAt }
    }

    /// The app's copy of the personal dictionary, for the keyboard to apply.
    public func writeDictionary(_ dictionary: PersonalDictionary) throws {
        try write(dictionary, to: dictionaryURL)
    }

    public func readDictionary() -> PersonalDictionary? {
        read(PersonalDictionary.self, from: dictionaryURL)
    }

    // MARK: Keyboard presence

    /// How long the keyboard may go quiet before the app treats it as gone.
    public static let presenceWindow: TimeInterval = 5

    /// The keyboard says "still here" about twice a second while it is recording.
    public func keyboardSeen(at date: Date) throws {
        try write(date, to: presenceURL)
    }

    public func keyboardPresent(now: Date) -> Bool {
        guard let date = read(Date.self, from: presenceURL) else { return false }
        return abs(now.timeIntervalSince(date)) < Self.presenceWindow
    }

    // MARK: Start request

    /// The keyboard notes that the user tapped the microphone before it sends them to the app
    /// to open it. Back in the keyboard, a fresh request means: start recording now.
    public func requestStart(at date: Date) throws {
        try write(date, to: startRequestURL)
    }

    public func startRequested(now: Date) -> Bool {
        guard let date = read(Date.self, from: startRequestURL) else { return false }
        let age = now.timeIntervalSince(date)
        return age >= 0 && age < 30
    }

    public func clearStartRequest() {
        try? fm.removeItem(at: startRequestURL)
    }
}
