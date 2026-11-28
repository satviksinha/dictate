import Foundation

/// Where dictations live on disk. One folder per dictation.
public protocol DictationStore: Sendable {
    /// `<root>/<id>/audio.caf`. Creates the dictation's folder.
    func audioURL(for id: UUID) -> URL
    /// Saves the transcript so far, so a crash loses at most the last few seconds.
    func writePartial(_ text: String, for id: UUID) throws
    /// Writes the record and removes the partial transcript.
    func save(_ dictation: Dictation) throws
    /// Newest first.
    func all() throws -> [Dictation]
    func delete(_ id: UUID) throws
    func deleteAll() throws
    /// Deletes audio past the retention window. Returns the number of files removed.
    func pruneAudio(now: Date) throws -> Int
    /// Turns folders left behind by a crash into uncleaned dictations.
    func recoverOrphans(now: Date) throws -> [Dictation]
}

public final class FileDictationStore: DictationStore {
    public static let audioRetention: TimeInterval = 7 * 24 * 3600

    private let root: URL
    private var fm: FileManager { .default }

    public init(root: URL) {
        self.root = root
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func metaURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("meta.json") }
    private func partialURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("partial.txt") }
    private func rawAudioURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("audio.caf") }

    private func ensureFolder(_ id: UUID) {
        if !fm.fileExists(atPath: root.path) {
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            // Dictations stay on this device: keep them out of iCloud and computer backups.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var folder = root
            try? folder.setResourceValues(values)
        }
        try? fm.createDirectory(at: folder(id), withIntermediateDirectories: true)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public func audioURL(for id: UUID) -> URL {
        ensureFolder(id)
        return rawAudioURL(id)
    }

    public func writePartial(_ text: String, for id: UUID) throws {
        ensureFolder(id)
        try Data(text.utf8).write(to: partialURL(id), options: .atomic)
    }

    public func save(_ dictation: Dictation) throws {
        ensureFolder(dictation.id)
        try Self.encoder.encode(dictation).write(to: metaURL(dictation.id), options: .atomic)
        try? fm.removeItem(at: partialURL(dictation.id))
    }

    private func folderIDs() -> [UUID] {
        let names = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        return names.compactMap(UUID.init(uuidString:))
    }

    private func load(_ id: UUID) -> Dictation? {
        guard let data = try? Data(contentsOf: metaURL(id)) else { return nil }
        return try? Self.decoder.decode(Dictation.self, from: data)
    }

    public func all() throws -> [Dictation] {
        folderIDs().compactMap(load).sorted { $0.createdAt > $1.createdAt }
    }

    public func delete(_ id: UUID) throws {
        guard fm.fileExists(atPath: folder(id).path) else { return }
        try fm.removeItem(at: folder(id))
    }

    public func deleteAll() throws {
        for id in folderIDs() { try delete(id) }
    }

    public func pruneAudio(now: Date) throws -> Int {
        var removed = 0
        for var dictation in try all() where !dictation.isTestCase {
            guard now.timeIntervalSince(dictation.createdAt) > Self.audioRetention else { continue }
            let audio = rawAudioURL(dictation.id)
            guard fm.fileExists(atPath: audio.path) else { continue }
            try fm.removeItem(at: audio)
            dictation.hasAudio = false
            try save(dictation)
            removed += 1
        }
        return removed
    }

    public func recoverOrphans(now: Date) throws -> [Dictation] {
        var recovered: [Dictation] = []
        // A record still marked pending means the app died during cleanup.
        for var dictation in try all() where dictation.cleanupStatus == .pending {
            dictation.cleanupStatus = .uncleaned
            try save(dictation)
            recovered.append(dictation)
        }
        for id in folderIDs() where !fm.fileExists(atPath: metaURL(id).path) {
            let hasAudio = fm.fileExists(atPath: rawAudioURL(id).path)
            let partial = (try? String(contentsOf: partialURL(id), encoding: .utf8)) ?? ""
            guard hasAudio || !partial.isEmpty else {
                try? fm.removeItem(at: folder(id))
                continue
            }
            let attributes = try? fm.attributesOfItem(atPath: folder(id).path)
            let created = (attributes?[.creationDate] as? Date) ?? now
            let dictation = Dictation(
                id: id, createdAt: created, durationSeconds: 0, rawText: partial,
                cleanupStatus: .uncleaned, hasAudio: hasAudio)
            try save(dictation)
            recovered.append(dictation)
        }
        return recovered
    }
}
