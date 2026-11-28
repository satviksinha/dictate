import Foundation

/// The small rules a keyboard follows while typing, kept apart from the keyboard's views so
/// they can be tested.
public enum TypingRules {
    /// True when the next letter starts a sentence: an empty box, a new line, or a space after
    /// a full stop, question mark or exclamation mark.
    public static func startsSentence(before text: String?) -> Bool {
        guard let text, !text.isEmpty else { return true }
        if text.last == "\n" { return true }
        guard text.last == " " else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let end = trimmed.last else { return true }
        return end == "." || end == "?" || end == "!" || end == "\n"
    }

    /// True when a second space right after a word should become ". " instead.
    public static func doubleSpaceMakesFullStop(before text: String?) -> Bool {
        guard let text, text.count >= 2, text.last == " " else { return false }
        let previous = text[text.index(text.endIndex, offsetBy: -2)]
        return previous.isLetter || previous.isNumber
    }

    /// The letters (and apostrophes) right before the cursor: the word being typed.
    public static func currentWord(before text: String?) -> String {
        guard let text else { return "" }
        return String(text.reversed().prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed())
    }
}
