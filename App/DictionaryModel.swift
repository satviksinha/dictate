import DictationCore
import Foundation
import Observation

/// The user's personal dictionary, as the app sees it: editable, saved on every change, and
/// readable from the background thread that corrects transcripts.
@MainActor @Observable
final class DictionaryModel {
    private(set) var entries: [DictionaryEntry] = []
    @ObservationIgnored private let store: FileDictionaryStore
    @ObservationIgnored private let snapshot = Snapshot()

    /// A new install starts empty: the words worth adding are the ones your own speech gets wrong.
    static let starter: [DictionaryEntry] = []

    init(url: URL) {
        store = FileDictionaryStore(url: url)
        if let saved = store.load() {
            entries = saved.entries
        } else {
            entries = Self.starter
            try? store.save(PersonalDictionary(entries: entries))
        }
        snapshot.set(PersonalDictionary(entries: entries))
        share()
    }

    /// The keyboard transcribes by itself, so it needs its own copy of the dictionary.
    private func share() {
        try? DictateLink.link?.writeDictionary(PersonalDictionary(entries: entries))
    }

    /// Safe to call from any thread.
    nonisolated func correct(_ text: String) -> String {
        snapshot.get().apply(to: text)
    }

    func save(_ entry: DictionaryEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
        persist()
    }

    func delete(_ entry: DictionaryEntry) {
        entries.removeAll { $0.id == entry.id }
        persist()
    }

    private func persist() {
        entries.sort { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
        let dictionary = PersonalDictionary(entries: entries)
        try? store.save(dictionary)
        snapshot.set(dictionary)
        share()
    }

    private final class Snapshot: @unchecked Sendable {
        private let lock = NSLock()
        private var value = PersonalDictionary()
        func get() -> PersonalDictionary { lock.withLock { value } }
        func set(_ new: PersonalDictionary) { lock.withLock { value = new } }
    }
}
