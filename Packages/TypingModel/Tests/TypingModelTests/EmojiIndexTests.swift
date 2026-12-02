import Testing
@testable import TypingModel

@Suite struct EmojiIndexTests {
    let index = EmojiIndex()!

    @Test func catalogLoadsWithEveryCategory() {
        #expect(index.all.count > 1000)
        #expect(Set(index.all.map(\.category)).count == EmojiIndex.Category.allCases.count)
    }

    @Test func searchFindsByName() {
        #expect(index.search("pizza").first == "🍕")
        #expect(index.search("red heart").contains("❤️"))
        #expect(index.search("thumbs").contains("👍"))
    }

    @Test func wordsSuggestTheirEmoji() {
        #expect(index.emoji(for: "pizza") == ["🍕"])
        #expect(index.emoji(for: "the").isEmpty)
    }
}
