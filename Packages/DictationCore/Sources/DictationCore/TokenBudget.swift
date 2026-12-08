import Foundation

public enum TokenBudget {
    /// Enough room to repeat the transcript with punctuation, and not much more.
    public static func maxOutputTokens(for raw: String) -> Int {
        TextStats.words(raw).count * 2 + 32
    }
}
