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
    /// How much each one says about what follows differs, so each sets how sure the rest must be.
    private enum Lead {
        /// "go to", "open", "tap".
        case going
        /// "in", "under": everyday words ("in general, then"), so only a sure start counts.
        case place
    }
    private static let leads: [(words: [String], kind: Lead)] = [
        // Not "going to": that is mostly something about to be done ("going to edit, then publish").
        (["go", "to"], .going), (["head", "to"], .going),
        (["navigate", "to"], .going), (["open"], .going), (["tap"], .going), (["click"], .going),
        (["select"], .going), (["choose"], .going), (["in"], .place), (["into"], .place), (["inside"], .place),
        (["under"], .place), (["from"], .place),
    ]
    /// A first name built on one of these is a menu for sure.
    private static let settingsWords: Set<String> = ["settings", "preferences"]
    /// What can follow them and still be the same place: "the Settings app".
    private static let settingsTails: Set<String> = ["app", "page", "menu", "screen", "tab"]
    /// These name menus too, but are also everyday words, so they start a path only when they
    /// are the whole first name: "go to general, then keyboard" but not "go to general assembly,
    /// then lunch". Without any root, "go to work, then the gym" would be a path.
    private static let everydayRoots: Set<String> = [
        "account", "profile", "options", "general", "privacy", "file", "edit", "view", "tools", "control", "system",
        "accessibility", "notifications", "display", "keyboard", "apps",
    ]
    /// "the File menu" is a menu; "the set menu" is dinner.
    private static let menuNames: Set<String> = everydayRoots.union([
        "apple", "help", "window", "format", "insert", "start", "share", "history", "bookmarks",
    ])
    /// What can come before "settings" after "in" or "under": "in account settings".
    private static let settingsOwners: Set<String> = everydayRoots.union(["app", "phone", "iphone", "ipad", "mac", "device"])

    private enum Root { case sure, everyday }

    /// What kind of start the first name of a path is, if it is one.
    private static func root(of first: [Word], after lead: Lead) -> Root? {
        var cores = first.map { $0.core.lowercased() }
        let hadThe = cores.first == "the"
        if hadThe { cores.removeFirst() }
        if cores.count == 2, cores[1] == "menu", menuNames.contains(cores[0]) { return .sure }
        if let at = cores.firstIndex(where: settingsWords.contains) {
            let owners = cores[..<at]
            let tails = cores[(at + 1)...]
            let plain = owners.count <= 1 && owners.allSatisfy(settingsOwners.contains)
                && tails.count <= 1 && tails.allSatisfy(settingsTails.contains)
            // "In clinical settings then outcomes improve" is why "in" and "under" need the
            // plain form. After "go to" or "open", "Chrome settings" is fine.
            if plain || lead != .place { return .sure }
        }
        if !hadThe, cores.count == 1, everydayRoots.contains(cores[0]) { return .everyday }
        return nil
    }
    /// A name on a menu does not start with or contain these.
    private static let notNames: Set<String> = [
        "the", "a", "an", "my", "your", "i", "we", "you", "he", "she", "it", "they", "this", "that", "tell", "wait",
        "come", "call", "reply", "turn", "tap", "click", "press", "scroll", "go", "send", "text", "check", "see", "do",
        "let", "me", "us", "him", "her", "them", "is", "are", "was", "be", "back", "then", "try", "again", "restart",
        "just", "please", "maybe", "look", "ask", "everything", "something", "nothing", "these", "those", "some",
        "all", "other", "such", "free", "search", "find", "enable", "disable", "toggle", "switch", "change", "type",
        "enter", "pick", "hit", "make", "use", "set", "put", "get",
    ]
    /// The sentence carries on at one of these, so the last name ends before it.
    private static let carriesOn: Set<String> = [
        "and", "to", "so", "if", "where", "which", "but", "or", "because", "when", "for",
    ]
    private static let longestName = 3

    private static func layOutMenuPaths(_ words: inout [Word]) {
        var index = 0
        while index < words.count {
            if let lead = leads.first(where: { matches($0.words, at: index, in: words) }),
                let path = path(startingAt: index + lead.words.count, after: lead.kind, in: words)
            {
                words.replaceSubrange(index + lead.words.count..<path.end, with: path.words)
                index += lead.words.count + path.words.count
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
    private static func path(startingAt start: Int, after lead: Lead, in words: [Word]) -> (words: [Word], end: Int)? {
        var names: [[Word]] = []
        var cursor = start
        var ended = false
        // Where the "then" before the name being read starts.
        var thenStart: Int?
        var upcomingThenStart: Int?
        while !ended {
            thenStart = upcomingThenStart
            upcomingThenStart = nil
            // One name: up to "then", or for the last one up to where the sentence carries on.
            var name: [Word] = []
            var foundThen = false
            let nameStart = cursor
            while cursor < words.count {
                let word = words[cursor]
                let lower = word.core.lowercased()
                if lower == "then" || (lower == "and" && cursor + 1 < words.count && words[cursor + 1].core.lowercased() == "then") {
                    // "settings, then general" has nothing after "then". "In general, then, prices
                    // rise" does: that "then" is an aside.
                    let then = lower == "then" ? word : words[cursor + 1]
                    guard then.trailing.isEmpty, word.trailing.isEmpty || lower == "then" else { return nil }
                    upcomingThenStart = cursor
                    cursor += lower == "then" ? 1 : 2
                    foundThen = true
                    break
                }
                // "Privacy and Security" is one name. "Keyboard and turn it on" is not.
                // A transcriber can put a comma in the middle ("privacy, and security, then"). That
                // is still one name when a "then" follows it.
                if lower == "and", let last = name.last, word.trailing.isEmpty, last.trailing.isEmpty || last.trailing == ",",
                    andJoinsAName(
                        at: cursor, room: longestName - name.count - 1, mustLeadToThen: !last.trailing.isEmpty, in: words)
                {
                    name[name.count - 1] = Word(last.core)
                    name.append(word)
                    cursor += 1
                    continue
                }
                if !names.isEmpty, carriesOn.contains(lower) {
                    ended = true
                    break
                }
                name.append(word)
                cursor += 1
                // A full stop or question mark ends the path; so does a comma with no "then" after it.
                if word.endsSentence { ended = true; break }
                let commaInsideName = word.trailing == "," && cursor < words.count && words[cursor].core.lowercased() == "and"
                    && andJoinsAName(at: cursor, room: longestName - name.count - 1, mustLeadToThen: true, in: words)
                if !word.trailing.isEmpty, !nextIsThen(at: cursor, in: words), !commaInsideName { ended = true; break }
            }
            if cursor >= words.count, !foundThen { ended = true }
            guard isName(name, first: names.isEmpty) else {
                // "Settings, then General, then turn it on": the path is over and the rest is
                // what to do there, so it ends before that "then".
                guard names.count >= 2 else { return nil }
                cursor = thenStart ?? nameStart
                break
            }
            names.append(name)
            if foundThen, cursor >= words.count { return nil }
        }
        guard names.count >= 2, let root = root(of: names[0], after: lead) else { return nil }
        // An everyday word needs more to go on: three names in a row, and not after "in" or
        // "under". Missing a path leaves the sentence as it was said; a wrong one changes it.
        if root == .everyday, names.count < 3 || lead == .place { return nil }

        var written: [Word] = []
        for (position, name) in names.enumerated() {
            let last = position == names.count - 1
            for (offset, word) in name.enumerated() {
                let lower = word.core.lowercased()
                let keepsCase = (position == 0 && offset == 0 && lower == "the") || (lower == "menu" && offset == name.count - 1)
                    || (lower == "and" && offset > 0)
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

    /// Whether the "and" at `index` sits inside a name: a word or two that could be on a menu
    /// follow it, and the name then ends at punctuation or at the next "then".
    private static func andJoinsAName(at index: Int, room: Int, mustLeadToThen: Bool, in words: [Word]) -> Bool {
        var cursor = index + 1
        var taken = 0
        while cursor < words.count, taken < room {
            let word = words[cursor]
            let lower = word.core.lowercased()
            guard !notNames.contains(lower), !carriesOn.contains(lower),
                lower.range(of: #"^[a-z0-9&-]+$"#, options: .regularExpression) != nil
            else { return false }
            taken += 1
            cursor += 1
            if nextIsThen(at: cursor, in: words), !word.endsSentence { return true }
            if !word.trailing.isEmpty { return !mustLeadToThen }
        }
        return false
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
            // No apostrophe: "we'll" and "it's" start a clause, not a name.
            !notNames.contains(core) && core.range(of: #"^[a-z0-9&-]+$"#, options: .regularExpression) != nil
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
