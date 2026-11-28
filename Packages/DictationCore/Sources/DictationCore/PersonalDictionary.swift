import Foundation

/// One of the user's own words: how it should be written, and what the transcriber tends to
/// write instead. "GitHub" is heard as "get hub"; "Figma" as "fig ma".
public struct DictionaryEntry: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var term: String
    public var heardAs: [String]

    public init(id: UUID = UUID(), term: String, heardAs: [String] = []) {
        self.id = id
        self.term = term
        self.heardAs = heardAs
    }
}

/// Corrects a transcript using the user's dictionary.
///
/// Apple's SpeechTranscriber ignores vocabulary hints (measured 2026-11-25: 77 recordings, no
/// transcript changed), so names are fixed in the text after transcription instead. The rules
/// are exact and predictable: whole words only, any capitalisation, longest phrase first.
public struct PersonalDictionary: Codable, Sendable, Equatable {
    public var entries: [DictionaryEntry]

    public init(entries: [DictionaryEntry] = []) {
        self.entries = entries
    }

    public func apply(to text: String) -> String {
        var rules: [(phrase: String, term: String)] = []
        for entry in entries {
            let term = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            // The term itself is a rule too, so "github" gets its proper capitals.
            for phrase in entry.heardAs + [term] {
                let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { rules.append((trimmed, term)) }
            }
        }
        // Longest first, so "whisper flow" is handled before "whisper".
        rules.sort { $0.phrase.count > $1.phrase.count }

        var result = text
        for rule in rules {
            let words = rule.phrase.split(whereSeparator: \.isWhitespace)
                .map { NSRegularExpression.escapedPattern(for: String($0)) }
            let pattern = "(?<![\\p{L}\\p{N}])" + words.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            result = regex.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result),
                withTemplate: NSRegularExpression.escapedTemplate(for: rule.term))
        }
        return result
    }
}

/// Keeps the dictionary in one JSON file on the device.
public final class FileDictionaryStore: Sendable {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// nil when no dictionary has been saved yet.
    public func load() -> PersonalDictionary? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PersonalDictionary.self, from: data)
    }

    public func save(_ dictionary: PersonalDictionary) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(dictionary).write(to: url, options: .atomic)
        // The dictionary holds personal names: keep it out of iCloud and computer backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var file = url
        try? file.setResourceValues(values)
    }
}
