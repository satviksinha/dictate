import Testing
@testable import DictationCore

@Suite struct ContractionsTests {
    @Test func missingApostrophesAreAdded() {
        #expect(Contractions.fix("dont") == "don't")
        #expect(Contractions.fix("cant") == "can't")
        #expect(Contractions.fix("youre") == "you're")
        #expect(Contractions.fix("im") == "I'm")
        #expect(Contractions.fix("ive") == "I've")
        #expect(Contractions.fix("i") == "I")
    }

    @Test func capitalsYouTypedAreKept() {
        #expect(Contractions.fix("Dont") == "Don't")
        #expect(Contractions.fix("DONT") == "DON'T")
    }

    @Test func realWordsAreLeftAlone() {
        // These are words too; changing them is wrong too often.
        for word in ["well", "were", "its", "id", "hell", "shell", "wed", "ill", "shed", "hello"] {
            #expect(Contractions.fix(word) == nil)
        }
    }
}

@Suite struct SmartQuotesTests {
    @Test func quotesCurlByPosition() {
        #expect(SmartQuotes.curl("\"", before: "") == "“")
        #expect(SmartQuotes.curl("\"", before: "He said ") == "“")
        #expect(SmartQuotes.curl("\"", before: "He said “hi") == "”")
        #expect(SmartQuotes.curl("'", before: "don") == "’")
        #expect(SmartQuotes.curl("'", before: "the ") == "‘")
        #expect(SmartQuotes.curl("'", before: "(") == "‘")
    }

    @Test func otherCharactersPassThrough() {
        #expect(SmartQuotes.curl("a", before: "") == "a")
    }
}

@Suite struct AutocorrectTests {
    /// A spell checker with a fixed vocabulary, standing in for UITextChecker.
    struct FakeChecker: SpellChecking {
        var words: Set<String>
        var guesses: [String: [String]]
        func isWord(_ word: String) -> Bool { words.contains(word.lowercased()) }
        func guesses(for word: String) -> [String] { guesses[word.lowercased()] ?? [] }
    }

    let checker = FakeChecker(
        words: ["the", "this", "thing", "hello", "teh", "github"],
        guesses: ["thsi": ["this", "thus"], "helo": ["hello", "help"], "wierd": ["weird"], "xqzv": ["zap"]])

    private func correct(_ word: String, protected: Set<String> = []) -> String? {
        Autocorrect(checker: checker, protected: protected).correction(for: word)
    }

    @Test func misspellingsAreFixed() {
        #expect(correct("thsi") == "this")
        #expect(correct("helo") == "hello")
        #expect(correct("wierd") == "weird")
    }

    @Test func wordsTheCheckerKnowsStay() {
        #expect(correct("teh") == nil)
        #expect(correct("hello") == nil)
    }

    @Test func farGuessesAreRefused() {
        // "zap" is three edits from "xqzv": a guess that far is not a typo fix.
        #expect(correct("xqzv") == nil)
    }

    @Test func protectedAndCapitalisedWordsStay() {
        #expect(correct("helo", protected: ["helo"]) == nil)
        #expect(correct("Thsi") == "This")
        #expect(correct("THSI") == nil)
        #expect(correct("iPhoen") == nil)
    }

    @Test func shortWordsAndNonWordsStay() {
        #expect(correct("a") == nil)
        #expect(correct("123") == nil)
        #expect(correct("www.helo") == nil)
        #expect(correct("@helo") == nil)
    }

    @Test func contractionsComeFirst() {
        #expect(correct("dont") == "don't")
        #expect(correct("im") == "I'm")
    }

    @Test func editDistanceCountsTranspositionsOnce() {
        #expect(Autocorrect.distance("thsi", "this") == 1)
        #expect(Autocorrect.distance("helo", "hello") == 1)
        #expect(Autocorrect.distance("abc", "xyz") == 3)
    }
}

@Suite struct TextReplacementTests {
    @Test func shortcutsExpandOnWholeWord() {
        let replacements = TextReplacements(["omw": "On my way!", "addr": "12 Example Road"])
        #expect(replacements.expansion(for: "omw") == "On my way!")
        #expect(replacements.expansion(for: "OMW") == "On my way!")
        #expect(replacements.expansion(for: "om") == nil)
    }
}
