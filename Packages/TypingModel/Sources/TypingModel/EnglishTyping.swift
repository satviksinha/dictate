import CoreGraphics
import Foundation

/// Dictate's door into the typing model: Hex's English word list and word-pair model
/// (`en.hextm`, memory-mapped) and its decoder, which reads what you meant from where your
/// fingers landed. Copied from Hex (github.com/anomalyco/hex, MIT); see THIRD_PARTY_NOTICES.md.
public final class EnglishTyping: @unchecked Sendable {
    let model: TypingDecoderModel
    private let decoder: TypingDecoder
    private let swipe: SwipeDecoder
    /// Proper spellings of words the model keeps lowercase ("chatgpt" is "ChatGPT").
    private let spellings: [String: String]

    /// nil when the model file can't be read.
    public init?() {
        guard let url = Bundle.module.url(forResource: "en", withExtension: "hextm"),
            let model = TypingDecoderModel(url: url)
        else { return nil }
        self.model = model
        decoder = TypingDecoder(model: model)
        swipe = SwipeDecoder(model: model)
        var spellings: [String: String] = [:]
        if let url = Bundle.module.url(forResource: "en", withExtension: "spellings"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        {
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t")
                if parts.count == 2 { spellings[String(parts[0])] = String(parts[1]) }
            }
        }
        self.spellings = spellings
    }

    /// Where the letter keys are, in the key pad's points.
    public struct Keys: Sendable, Equatable {
        public var centres: [Character: CGPoint]
        /// Key width plus gap, and row height plus gap.
        public var pitch: CGSize
        public var bottomRowY: CGFloat
        public var space: CGRect?

        public init(centres: [Character: CGPoint], pitch: CGSize, bottomRowY: CGFloat, space: CGRect?) {
            self.centres = centres
            self.pitch = pitch
            self.bottomRowY = bottomRowY
            self.space = space
        }
    }

    public struct Decision: Sendable, Equatable {
        /// What space should type instead, or nil to keep what was typed.
        public var replacement: String?
        /// Other readings for the strip, best first.
        public var readings: [String]
    }

    public func isWord(_ word: String) -> Bool { model.index(of: word.lowercased()) != nil }

    /// Reads a word from its taps. `typed` is the letters the keys resolved, one per tap.
    public func decide(
        typed: String, taps: [CGPoint], previous: String?, literalIsValid: Bool, keys: Keys
    ) -> Decision? {
        let lower = typed.lowercased()
        let geometry = TypingDecoder.Keys(
            centres: keys.centres, pitch: keys.pitch, bottomRowY: keys.bottomRowY, space: keys.space)
        guard
            let decision = decoder.decide(
                taps: taps, typed: lower, previous: previous?.lowercased(), literalIsValid: literalIsValid,
                keys: geometry)
        else { return nil }
        return Decision(
            replacement: decision.replacement.map { spelled($0) },
            readings: decision.readings.map { spelled($0.text) })
    }

    /// Reads a finger's path across the letter keys as words, best first. `times` are the
    /// touches' timestamps, which let pauses count as letters. Empty when the path is too short.
    public func swipe(path: [CGPoint], times: [TimeInterval]?, previous: String?, keys: Keys, limit: Int = 4) -> [String] {
        let geometry = TypingDecoder.Keys(
            centres: keys.centres, pitch: keys.pitch, bottomRowY: keys.bottomRowY, space: keys.space)
        return swipe.decode(path, times: times, keys: geometry, previous: previous?.lowercased(), limit: limit)
            .map { spelled($0.text) }
    }

    /// Words that finish `prefix`, likeliest first given the word before.
    public func completions(of prefix: String, after previous: String?, limit: Int = 3) -> [String] {
        Array(
            model.completions(of: prefix.lowercased(), after: previous?.lowercased(), allowing: { _ in true })
                .prefix(limit)
        ).map(spelled)
    }

    /// The likeliest next words after `previous`.
    public func nextWords(after previous: String, limit: Int = 3) -> [String] {
        Array(model.nextWords(after: previous.lowercased(), allowing: { _ in true }).prefix(limit)).map(spelled)
    }

    private func spelled(_ word: String) -> String { spellings[word] ?? word }
}
