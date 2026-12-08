import Foundation

/// The words S1-mini by Superwhisper takes. It is not a chat model: it was trained on one fixed
/// system prompt and a control line ahead of the transcript, and its model card warns that it
/// garbles its output when either is changed. So it gets none of `CleanupPrompt`'s rules or
/// examples.
///
/// Settings chosen on 2026-12-09 with `tools/s1_run.py` on 119 real transcripts:
/// - `semi-formal` is the only styling that capitalises sentences and still keeps contractions.
/// - `prose`, because `lists` made a bullet list of names said in one sentence and lost a time
///   ("7:30 to 7:40" came back as "7:40").
public enum S1MiniPrompt {
    public static let system =
        "You are a text normalizer for speech-to-text transcripts. The input begins "
        + "with a control line specifying the styling, structure, and context settings; "
        + "clean the transcript to match those settings and output only the cleaned text."

    public static let controlLine = "[Styling: semi-formal] [Structure: prose] [Context: general]"

    public static func user(_ transcript: String) -> String {
        "\(controlLine)\n\(transcript)"
    }
}
