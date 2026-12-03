import Foundation

/// Layout that must come out the same on every phone, whatever the model did: a menu path said
/// with "then" between the names, and a web address said with "slash". A model usually writes
/// these, but not every time, so they are also done here by fixed rules after it.
///
/// Nothing here changes which words were said, apart from the "then" and "slash" that stand for
/// the arrow and the stroke.
public enum SpokenLayout {
    public static func apply(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { apply(line: String($0)) }
            .joined(separator: "\n")
    }

    private static func apply(line: String) -> String {
        var words = line.split(separator: " ", omittingEmptySubsequences: false).map { Word(String($0)) }
        joinWebAddresses(&words)
        layOutMenuPaths(&words)
        return words.map(\.text).joined(separator: " ")
    }

    // MARK: Web addresses

    /// Two words that are one word in an address: example.com/sign up is example.com/signup.
    private static let joinedInAddresses: [String: Set<String>] = [
        "sign": ["up", "in"], "log": ["in", "out"], "check": ["out"], "set": ["up"], "opt": ["in", "out"],
    ]

    private static func joinWebAddresses(_ words: inout [Word]) {
        var index = 0
        while index < words.count {
            defer { index += 1 }
            guard words[index].core.range(of: #"^(https?://)?([A-Za-z0-9-]+\.)+[A-Za-z]{2,}(/\S*)?$"#, options: .regularExpression) != nil
            else { continue }
            // The address grows while the words after it belong to it.
            while words[index].trailing.isEmpty, index + 1 < words.count {
                let next = words[index + 1]
                if next.core.lowercased() == "slash", next.trailing.isEmpty, index + 2 < words.count,
                    words[index + 2].core.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil
                {
                    let segment = words[index + 2]
                    words[index] = Word(words[index].core + "/" + segment.core.lowercased() + segment.trailing)
                    words.removeSubrange(index + 1...index + 2)
                } else if let last = words[index].core.split(separator: "/").last, words[index].core.contains("/"),
                    joinedInAddresses[last.lowercased()]?.contains(next.core.lowercased()) == true
                {
                    words[index] = Word(words[index].core + next.core.lowercased() + next.trailing)
                    words.remove(at: index + 1)
                } else {
                    break
                }
            }
        }
    }

    // MARK: Menu paths

    /// What comes straight before a path: "go to Settings", "under Settings", "open the File menu".
    private static let leads: [[String]] = [
        ["go", "to"], ["going", "to"], ["head", "to"], ["navigate", "to"], ["open"], ["in"], ["into"], ["inside"],
        ["under"], ["tap"], ["click"], ["select"], ["choose"], ["from"],
    ]
    /// A path starts at one of these. Without it, "go to work, then the gym" would be a path.
    private static let roots: Set<String> = [
        "settings", "preferences", "menu", "account", "profile", "options", "general", "privacy", "file", "edit",
        "view", "tools", "control", "system", "accessibility", "notifications", "display", "keyboard", "apps",
    ]
    /// A name on a menu does not start with or contain these.
    private static let notNames: Set<String> = [
        "the", "a", "an", "my", "your", "i", "we", "you", "he", "she", "it", "they", "this", "that", "tell", "wait",
        "come", "call", "reply", "turn", "tap", "click", "press", "scroll", "go", "send", "text", "check", "see", "do",
        "let", "me", "us", "him", "her", "them", "is", "are", "was", "be", "back", "then",
    ]
    /// The sentence carries on at one of these, so the last name ends before it.
    private static let carriesOn: Set<String> = [
        "and", "to", "so", "if", "where", "which", "but", "or", "because", "when", "for",
    ]
    private static let longestName = 3

    private static func layOutMenuPaths(_ words: inout [Word]) {
        var index = 0
        while index < words.count {
            if let lead = leads.first(where: { matches($0, at: index, in: words) }),
                let path = path(startingAt: index + lead.count, in: words)
            {
                words.replaceSubrange(index + lead.count..<path.end, with: path.words)
                index += lead.count + path.words.count
            } else {
                index += 1
            }
        }
    }

    private static func matches(_ phrase: [String], at index: Int, in words: [Word]) -> Bool {
        index + phrase.count <= words.count
            && zip(phrase, words[index...]).allSatisfy { $0 == $1.core.lowercased() && $1.trailing.isEmpty }
    }

    /// The names of a path that starts at `start`, written with arrows, and where it ends.
    private static func path(startingAt start: Int, in words: [Word]) -> (words: [Word], end: Int)? {
        var names: [[Word]] = []
        var cursor = start
        var ended = false
        while !ended {
            // One name: up to "then", or for the last one up to where the sentence carries on.
            var name: [Word] = []
            var foundThen = false
            while cursor < words.count {
                let word = words[cursor]
                let lower = word.core.lowercased()
                if lower == "then" || (lower == "and" && cursor + 1 < words.count && words[cursor + 1].core.lowercased() == "then") {
                    guard word.trailing.isEmpty || lower == "then" else { return nil }
                    cursor += lower == "then" ? 1 : 2
                    foundThen = true
                    break
                }
                if !names.isEmpty, carriesOn.contains(lower) {
                    ended = true
                    break
                }
                name.append(word)
                cursor += 1
                // A full stop or question mark ends the path; so does a comma with no "then" after it.
                if word.endsSentence { ended = true; break }
                if !word.trailing.isEmpty, !nextIsThen(at: cursor, in: words) { ended = true; break }
            }
            if cursor >= words.count, !foundThen { ended = true }
            guard isName(name, first: names.isEmpty) else { return nil }
            names.append(name)
            if foundThen, cursor >= words.count { return nil }
        }
        guard names.count >= 2, names[0].contains(where: { roots.contains($0.core.lowercased()) }) else { return nil }

        var written: [Word] = []
        for (position, name) in names.enumerated() {
            let last = position == names.count - 1
            for (offset, word) in name.enumerated() {
                let lower = word.core.lowercased()
                let keepsCase = (position == 0 && offset == 0 && lower == "the") || (lower == "menu" && offset == name.count - 1)
                var text = keepsCase ? lower : capitalised(word.core)
                // Only the last name keeps its punctuation, and not a comma that led into "and".
                if last, offset == name.count - 1 {
                    let leadsIntoAnd = word.trailing == "," && cursor < words.count && words[cursor].core.lowercased() == "and"
                    if !leadsIntoAnd { text += word.trailing }
                }
                written.append(Word(text))
            }
            if !last { written.append(Word(">")) }
        }
        return (written, cursor)
    }

    private static func nextIsThen(at index: Int, in words: [Word]) -> Bool {
        guard index < words.count else { return false }
        let lower = words[index].core.lowercased()
        return lower == "then" || (lower == "and" && index + 1 < words.count && words[index + 1].core.lowercased() == "then")
    }

    private static func isName(_ name: [Word], first: Bool) -> Bool {
        var cores = name.map { $0.core.lowercased() }
        // "the File menu" is a name; "the door" is ruled out by having no root.
        if first, cores.first == "the" { cores.removeFirst() }
        guard (1...longestName).contains(cores.count) else { return false }
        return cores.allSatisfy { core in
            !notNames.contains(core) && core.range(of: #"^[a-z0-9&'’-]+$"#, options: .regularExpression) != nil
        }
            // Punctuation inside a name means it is not one name.
            && name.dropLast().allSatisfy { $0.trailing.isEmpty }
    }

    private static func capitalised(_ word: String) -> String {
        // A word that already has a capital (PDF, iCloud) is left as it is.
        guard !word.contains(where: \.isUppercase), let first = word.first else { return word }
        return first.uppercased() + word.dropFirst()
    }
}

/// A word with the punctuation after it.
private struct Word {
    let text: String
    /// Without the punctuation at its end.
    let core: String
    let trailing: String

    init(_ text: String) {
        self.text = text
        let marks = CharacterSet(charactersIn: ".,?!;:")
        trailing = String(text.reversed().prefix { $0.unicodeScalars.allSatisfy(marks.contains) }.reversed())
        core = String(text.dropLast(trailing.count))
    }

    var endsSentence: Bool { trailing.contains { ".?!".contains($0) } }
}
