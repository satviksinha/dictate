import Foundation
import Testing
@testable import DictationCore

@Suite struct PersonalDictionaryTests {
    let dictionary = PersonalDictionary(entries: [
        DictionaryEntry(term: "GitHub", heardAs: ["get hub", "git hob"]),
        DictionaryEntry(term: "Figma", heardAs: ["fig ma"]),
        DictionaryEntry(term: "Claude", heardAs: ["clot"]),
        DictionaryEntry(term: "Wispr", heardAs: ["whisper"]),
        DictionaryEntry(term: "Wispr Flow", heardAs: ["whisper flow", "whisper floor"]),
        DictionaryEntry(term: "C++", heardAs: ["c plus plus"]),
    ])

    @Test func replacesWhatWasHeardWithTheTerm() {
        #expect(dictionary.apply(to: "open fig ma and check the traces") == "open Figma and check the traces")
    }

    @Test func matchesAnyCaseAndKeepsPunctuation() {
        #expect(dictionary.apply(to: "Get hub, is down. Ask clot!") == "GitHub, is down. Ask Claude!")
    }

    @Test func onlyReplacesWholeWords() {
        #expect(dictionary.apply(to: "my clothes are in the closet") == "my clothes are in the closet")
    }

    @Test func fixesTheCasingOfATermHeardCorrectly() {
        #expect(dictionary.apply(to: "github and FIGMA") == "GitHub and Figma")
    }

    @Test func longerPhrasesWinOverShorterOnes() {
        #expect(dictionary.apply(to: "I use whisper flow, not whisper") == "I use Wispr Flow, not Wispr")
    }

    @Test func toleratesExtraSpacesInsideAPhrase() {
        #expect(dictionary.apply(to: "open fig  ma") == "open Figma")
    }

    @Test func handlesTermsWithSymbols() {
        #expect(dictionary.apply(to: "written in c plus plus") == "written in C++")
    }

    @Test func keepsPossessives() {
        #expect(dictionary.apply(to: "get hub's dashboard") == "GitHub's dashboard")
    }

    @Test func blankEntriesAreIgnored() {
        let odd = PersonalDictionary(entries: [DictionaryEntry(term: "  ", heardAs: ["", " "])])
        #expect(odd.apply(to: "nothing changes here") == "nothing changes here")
    }

    @Test func emptyDictionaryLeavesTextAlone() {
        #expect(PersonalDictionary(entries: []).apply(to: "get hub") == "get hub")
    }

    @Test func storeRoundTripsAndStartsEmpty() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dict-\(UUID().uuidString).json")
        let store = FileDictionaryStore(url: url)
        #expect(store.load() == nil)
        try store.save(dictionary)
        #expect(store.load() == dictionary)
    }
}
