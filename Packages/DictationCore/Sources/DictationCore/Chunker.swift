import Foundation

/// Splits a long transcript so a small model never has to hold several minutes of text at once.
public enum Chunker {
    public static let maxWords = 120

    /// Chunks of at most `maxWords` words, split at sentence ends where possible.
    public static func chunks(_ text: String) -> [String] {
        let tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return [] }

        var sentences: [[String]] = []
        var current: [String] = []
        for token in tokens {
            current.append(token)
            let endsSentence = token.last.map { ".!?".contains($0) } ?? false
            if endsSentence || current.count == maxWords {
                sentences.append(current)
                current = []
            }
        }
        if !current.isEmpty { sentences.append(current) }

        var chunks: [[String]] = []
        var chunk: [String] = []
        for sentence in sentences {
            if !chunk.isEmpty, chunk.count + sentence.count > maxWords {
                chunks.append(chunk)
                chunk = []
            }
            chunk += sentence
        }
        if !chunk.isEmpty { chunks.append(chunk) }
        return chunks.map { $0.joined(separator: " ") }
    }
}
