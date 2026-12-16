# Dictate

[![Download on the App Store](https://toolbox.marketingtools.apple.com/api/badges/download-on-the-app-store/black/en-us?size=250x83)](https://apps.apple.com/app/id6843225770)

<a href="https://www.producthunt.com/posts/dictate-on-device-dictation">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.producthunt.com/widgets/embed-image/v1/featured.svg?post_id=1364323&theme=dark">
    <img src="https://api.producthunt.com/widgets/embed-image/v1/featured.svg?post_id=1364323&theme=light" alt="Dictate on Product Hunt" width="250" height="54">
  </picture>
</a>

Free on the App Store, for iPhone on iOS 26 or later. US English only for now.



https://github.com/user-attachments/assets/afdf50a8-eda5-468a-aa17-18ef1876584a



Speak, and get a tidy message typed into any app on your iPhone. Everything runs on the phone: the speech is transcribed by Apple's on-device speech model, the fillers and stumbles are cleaned up by a small language model on the phone, and nothing is sent to a server.

It started as a private alternative to cloud dictation apps such as Wispr Flow, for typing long messages in Telegram and WhatsApp.

## What it does

- **Dictate in the app.** Tap, talk, tap. The raw transcript is copied straight away and replaced by the cleaned text a second or two later.
- **Dictate from the keyboard.** A full keyboard with a microphone in the bar above it. It records and transcribes by itself, without opening the app. Speak, tap ✓, and the cleaned text is typed where your cursor is. The arrow key puts back your exact words if the cleanup changed something you wanted.
- **A keyboard for typing too.** English (US) only.
  - **Autocorrect** that reads where your fingers landed, plus next-word prediction and swipe typing. These use [Hex](https://github.com/anomalyco/hex)'s English model, MIT.
  - **Your contact names and iOS text replacements.**
  - **Keys:** pop-ups, long-press accents, space-bar cursor, emoji with search.
  - **Rewrite with Apple's on-device model:** select text for Fix, Formal, Casual or Shorter. ↶ undoes it.
- **Cleanup that keeps your words.** It removes um, uh and stutters, fixes punctuation, and lays out numbered lists, bullet lists, menu paths (Settings > Privacy > Microphone) and quotes. A checker compares every cleanup with what you said. If the model added, dropped or changed anything, its answer is thrown away and a set of plain rules tidies your words instead: they remove stutters and a number, time or day you took back ("at 7, actually no, 7:30"), and they cannot add a word. The same rules do the cleanup on iPhones with no model, such as an iPhone 15 without a downloaded model.
- **Personal dictionary.** Names the transcriber gets wrong, with what it hears instead ("GitHub", heard as "get hub").
- **History.** Every dictation is kept on the phone, grouped by day, with what the cleanup changed (recordings for 7 days).
- **Developer tools (debug builds only).** Mark dictations that came out wrong as test cases and compare the cleanup models on them. TestFlight and App Store builds leave these out.

## How it works

```
microphone ──▶ Apple SpeechAnalyzer ──▶ personal dictionary ──▶ cleanup model ──▶ checker ──▶ text
               (on-device, English)                              Qwen3.5 2B (MLX),
                                                                 S1-mini by Superwhisper (MLX)
                                                                 or Apple's built-in model
```

- **Transcription:** Apple's `SpeechTranscriber` (iOS 26), English only for now.
- **Cleanup in the app:** [Qwen3.5 2B](https://huggingface.co/mlx-community/Qwen3.5-2B-4bit) in 4-bit, run on the phone's GPU with [MLX Swift](https://github.com/ml-explore/mlx-swift). It is a one-time 1.7 GB download, pinned to a fixed revision. Apple's built-in model is the fallback.
- **A smaller model, if you prefer:** [S1-mini by Superwhisper](https://huggingface.co/mlx-community/S1-mini-MLX-4bit), a 0.6B model trained only to tidy dictation, also in 4-bit on MLX. It is a 350 MB download. It takes its own fixed prompt (`S1MiniPrompt`), not Dictate's rules and examples. Settings has both downloads, and either can be removed again. Only one of the two is held in memory at a time.
- **Cleanup in the keyboard:** Apple's built-in model. iOS doesn't let a background app or a keyboard use the GPU, so the open model can't run there.
- **How the keyboard records:** iOS doesn't let a keyboard record through the normal audio APIs. A web page may ask for the microphone, though, so the keyboard runs a hidden web view whose page captures the audio and passes it to Apple's speech model inside the keyboard. [Hex](https://github.com/anomalyco/hex)'s keyboard works the same way. iOS labels this microphone use "Unknown" in Control Center, because WebKit does the recording in its own process. The keyboard needs Allow Full Access for the microphone and for the folder it shares with the app (your dictionary and history).
- **Fallback:** if recording inside the keyboard fails, the keyboard asks the app instead. The app listens in the background, records when the keyboard asks through the shared folder, and hands the transcript back.

## Measured so far

Measured on one person's dictations: 77 recordings (41 minutes) and 119 messages of up to 150 words, compared with what Wispr Flow produced for the same speech.

- **Transcription:** Apple's on-device transcriber disagreed with Wispr Flow's raw transcript on about 6% of words, mostly names and spelling variants. Transcribing live gave the same result as transcribing the finished recording.
- **Cleanup:** both models moved the transcript closer to Wispr Flow's cleaned text more often than further from it: Apple's model 19 closer and 1 further, Qwen3.5 2B 9 closer and 2 further. Most messages needed no change at all.
- **S1-mini by Superwhisper:** on the same 119 messages, run on a Mac, 39 closer to Wispr Flow's text and 8 further. It changes more than the other two. It writes spoken numbers as digits ("line one hundred and sixty five" becomes "line 165") and settles corrections, and in a few messages it also changed the grammar or dropped a word ("were all of them" lost "were"). The checker threw away 2 of its 119 answers. It does not lay out numbered lists. On the Mac it took about 0.2 s a message, against 1.3 s for Qwen3.5 2B. It has not been timed on an iPhone yet.
- **Formatting:** 16 of 17 test cases (numbered lists, bullets, menu paths, quotes, and plain messages that must stay plain) for both models.
- **Speed on an iPhone 17:** about 1.9 s for Qwen3.5 2B to clean a 40 to 50-word message in the app. From the keyboard, which uses Apple's model, about 2.5 to 3 s from tapping ✓ to the clean text being typed. Most of the cleanup time goes on the model reading the same 1,400-token prompt on every message. Caching that prompt is the next thing to try.

These are small samples from a single speaker. Treat them as a sanity check, not a benchmark.

## Building it

To use Dictate, [get it from the App Store](https://apps.apple.com/app/id6843225770). The steps below are for building it yourself.

You need a Mac with Xcode (built with 27.2; older versions untested), an iPhone on iOS 26 or later with Apple Intelligence turned on (for Apple's model), and an Apple ID. A free account works, but apps signed with it stop opening after 7 days and need Developer Mode on the phone.

```bash
brew install xcodegen
xcodebuild -downloadComponent MetalToolchain   # MLX needs it
cp Config/Signing.example.xcconfig Config/Signing.xcconfig
```

Edit `Config/Signing.xcconfig`: your team ID and a bundle prefix you own. Then:

```bash
xcodegen generate
open Dictate.xcodeproj
```

Run the `Dictate` scheme on your phone. MLX doesn't run in the simulator. Launch with `-uiTestFakes` there to get scripted speech and cleanup.

On the phone:

1. Open Dictate and allow the microphone. In Settings (the gear), download the model.
2. To use the keyboard: Settings, General, Keyboard, Keyboards, Add New Keyboard, Dictate, then turn on Allow Full Access. In any app, hold the globe key and pick Dictate.

The engine (recording state, store, cleanup checker, dictionary, keyboard link) is a Swift package with its own tests:

```bash
swift test --package-path Packages/DictationCore
```

## Repository layout

| Path | What it is |
|---|---|
| `App/` | The SwiftUI app: recording, history, settings, model download. `Onboarding/` is the first-run flow and its animations |
| `Keyboard/` | The keyboard extension. `InKeyboard/` is the recorder and speech feed that run inside it |
| `Link/` | What the app and the keyboard share (App Group folder, notifications) |
| `Controls/`, `Shared/` | The Control Center button and the "Start dictation" shortcut |
| `Packages/DictationCore/` | Everything that can be tested without a phone |
| `tools/` | Mac tools used to choose the transcriber, the model and the prompt. `setup-guide/` draws the video that floats over Settings during setup |

## Limits

- English only.
- Words you take back stay in. "Friday, actually no, Thursday" comes out as you said it.
- The keyboard's typing is English (US) only. Third-party keyboards can't use Apple's autocorrect, so Dictate brings its own. It is good, but not Apple's.
- Recording inside the keyboard relies on WebKit allowing the microphone in a keyboard's web view. Apple doesn't document this, and a future iOS might close it. The keyboard then falls back to recording through the app, which it opens through an undocumented route.
- Keyboard dictations are saved as text only. Recordings are kept for dictations made in the app.
- Tested on one iPhone 17 only.

## License

See [LICENSE](LICENSE).
