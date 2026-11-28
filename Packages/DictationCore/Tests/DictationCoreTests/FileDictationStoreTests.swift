import Foundation
import Testing
@testable import DictationCore

@Suite struct FileDictationStoreTests {
    let root: URL
    let store: FileDictationStore
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 24 * 3600

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        store = FileDictationStore(root: root)
    }

    private func writeAudio(_ id: UUID) throws {
        try Data([1, 2, 3]).write(to: store.audioURL(for: id))
    }

    private func audioExists(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: store.audioURL(for: id).path)
    }

    @Test func saveThenAllReturnsNewestFirst() throws {
        let old = makeDictation(createdAt: now.addingTimeInterval(-100), raw: "old")
        let new = makeDictation(createdAt: now, raw: "new")
        try store.save(old)
        try store.save(new)
        #expect(try store.all().map(\.rawText) == ["new", "old"])
    }

    @Test func saveRemovesPartialFile() throws {
        let d = makeDictation()
        try store.writePartial("half", for: d.id)
        let partial = root.appendingPathComponent(d.id.uuidString).appendingPathComponent("partial.txt")
        #expect(FileManager.default.fileExists(atPath: partial.path))
        try store.save(d)
        #expect(!FileManager.default.fileExists(atPath: partial.path))
    }

    @Test func pruneRemovesAudioOlderThan7Days() throws {
        let d = makeDictation(createdAt: now.addingTimeInterval(-8 * day))
        try writeAudio(d.id)
        try store.save(d)
        #expect(try store.pruneAudio(now: now) == 1)
        #expect(!audioExists(d.id))
        #expect(try store.all().first?.hasAudio == false)
    }

    @Test func pruneKeepsRecentAudio() throws {
        let d = makeDictation(createdAt: now.addingTimeInterval(-6 * day))
        try writeAudio(d.id)
        try store.save(d)
        #expect(try store.pruneAudio(now: now) == 0)
        #expect(audioExists(d.id))
        #expect(try store.all().first?.hasAudio == true)
    }

    @Test func pruneKeepsTestCaseAudio() throws {
        let d = makeDictation(createdAt: now.addingTimeInterval(-30 * day), isTestCase: true)
        try writeAudio(d.id)
        try store.save(d)
        #expect(try store.pruneAudio(now: now) == 0)
        #expect(audioExists(d.id))
    }

    @Test func recoverOrphanWithPartialText() throws {
        let id = UUID()
        try writeAudio(id)
        try store.writePartial("hello there", for: id)
        let recovered = try store.recoverOrphans(now: now)
        #expect(recovered.count == 1)
        #expect(recovered.first?.id == id)
        #expect(recovered.first?.rawText == "hello there")
        #expect(recovered.first?.cleanupStatus == .uncleaned)
        #expect(recovered.first?.hasAudio == true)
        #expect(try store.all().count == 1)
    }

    @Test func recoverOrphanAudioOnly() throws {
        let id = UUID()
        try writeAudio(id)
        let recovered = try store.recoverOrphans(now: now)
        #expect(recovered.first?.rawText == "")
        #expect(recovered.first?.hasAudio == true)
    }

    @Test func recoverRemovesEmptyFolder() throws {
        let id = UUID()
        _ = store.audioURL(for: id)  // creates the folder, writes nothing
        let folder = root.appendingPathComponent(id.uuidString)
        #expect(FileManager.default.fileExists(atPath: folder.path))
        #expect(try store.recoverOrphans(now: now).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func recoverLeavesSavedDictationsAlone() throws {
        let d = makeDictation(raw: "saved")
        try writeAudio(d.id)
        try store.save(d)
        #expect(try store.recoverOrphans(now: now).isEmpty)
        #expect(try store.all().first?.rawText == "saved")
    }

    @Test func recoverMarksStalePendingAsUncleaned() throws {
        let d = makeDictation(raw: "mid cleanup", cleaned: nil, status: .pending)
        try store.save(d)
        let recovered = try store.recoverOrphans(now: now)
        #expect(recovered.map(\.id) == [d.id])
        #expect(try store.all().first?.cleanupStatus == .uncleaned)
    }

    @Test func deleteRemovesFolder() throws {
        let d = makeDictation()
        try store.save(d)
        try store.delete(d.id)
        #expect(try store.all().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(d.id.uuidString).path))
    }

    @Test func deleteAllEmptiesRoot() throws {
        try store.save(makeDictation())
        try store.save(makeDictation())
        try store.deleteAll()
        #expect(try store.all().isEmpty)
    }

    @Test func storeFolderIsExcludedFromBackup() throws {
        try store.save(makeDictation())
        #expect(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func allOnMissingRootIsEmpty() throws {
        #expect(try store.all().isEmpty)
    }
}
