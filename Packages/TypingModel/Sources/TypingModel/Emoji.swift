import Foundation

/// Dictate's door into Hex's English emoji index (Unicode emoji-test and CLDR names and
/// keywords, plus chat words), memory-mapped and searched in place.
public final class EmojiIndex: @unchecked Sendable {
    let library: EmojiLibrary

    public enum Category: Int, CaseIterable, Sendable {
        case smileysPeople, animalsNature, foodDrink, activity, travelPlaces, objects, symbols, flags

        public var title: String { EmojiCategory(rawValue: rawValue)!.title }
        public var symbol: String { EmojiCategory(rawValue: rawValue)!.symbol }
    }

    /// nil when the index can't be read.
    public init?() {
        guard let library = EmojiLibrary.load(language: "en", bundle: .module) else { return nil }
        self.library = library
    }

    /// Every emoji the system font draws, in catalog order, with its category.
    public var all: [(emoji: String, category: Category)] {
        library.entries.map { ($0.emoji, Category(rawValue: $0.category.rawValue)!) }
    }

    /// Emoji whose name or keywords start with the query's words, best first.
    public func search(_ query: String, recent: [String] = [], limit: Int = 60) -> [String] {
        EmojiSuggester.search(query, library: library, usage: usage(recent), limit: limit).map { library.entries[$0].emoji }
    }

    /// Strong matches for a word ("pizza" is 🍕), for the strip. Empty for common words.
    public func emoji(for word: String, limit: Int = 1) -> [String] {
        guard let folded = EmojiText.words(in: word).last else { return [] }
        return EmojiSuggester.forWord(folded, library: library, limit: limit).map { library.entries[$0].emoji }
    }

    private func usage(_ recent: [String]) -> [Int: Float] {
        var out: [Int: Float] = [:]
        for (rank, emoji) in recent.enumerated() {
            if let entry = library.entryByEmoji[emoji] { out[entry] = max(0.2, 1 - Float(rank) * 0.05) }
        }
        return out
    }
}
