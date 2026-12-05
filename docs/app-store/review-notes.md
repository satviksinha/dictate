# Notes for App Review

Paste the section below into App Store Connect, under App Review Information, Notes.

---

Dictate is a dictation app and keyboard. Everything runs on the iPhone: Apple's SpeechTranscriber turns speech into text, and a language model on the phone removes filler words and fixes punctuation. No account is needed and nothing is sent to a server.

How to test the app:
1. Open Dictate. A short setup flow asks for the microphone, has you try one dictation and helps you add the keyboard. The dictation, keyboard and model steps can be skipped.
2. On the main screen, tap the orange microphone button, say a sentence with an "um" in it, and tap the stop button. The cleaned text appears and is copied.
3. Optional: in Settings (gear icon), tap "Download Qwen3.5 2B" to get the 1.7 GB model. Without it, Dictate uses Apple's on-device model (Apple Intelligence must be on). Without either, it types the transcript with stutters and taken-back numbers removed by plain rules.

How to test the keyboard:
1. The setup flow's Open Settings button goes to Dictate's page in Settings: tap Keyboards, turn on Dictate and Allow Full Access. A checklist floats over Settings in Picture in Picture while you do this. (Or: Settings > General > Keyboard > Keyboards > Add New Keyboard > Dictate.)
2. In Messages or Notes, switch to the Dictate keyboard with the globe key.
3. Tap the microphone on the keyboard, speak, tap the check mark. The cleaned text is typed. The app does not need to be open.

Why the keyboard works this way:
- The keyboard records with a WKWebView that it owns: the page calls getUserMedia, and the audio goes to Apple's SpeechAnalyzer inside the keyboard. The user grants the microphone in the Dictate app first. The orange microphone indicator shows while it records. No audio is saved or sent anywhere.
- The keyboard asks for Full Access for the microphone and for the App Group folder it shares with the app (the personal dictionary and the text of keyboard dictations). Typing with the keyboard works without Full Access.
- Fallback: only if recording inside the keyboard fails, the app records for the keyboard. It then keeps an audio session open in the background for up to an hour, with the orange indicator showing, and a Listening button on the app's home screen turns it off.
- The keyboard cleans text with Apple's Foundation Models framework, which works inside an extension. On an iPhone without Apple Intelligence it uses plain rules instead, which only remove filler sounds, repeats and a number or day the speaker took back.

Devices: transcription uses Apple's SpeechTranscriber, which iPhone 11 and iPhone SE (2nd generation) do not support. On those phones the app says so when a dictation is started.

Network use: only the optional model download from huggingface.co, started by the user in Settings, and the speech model iOS downloads itself.

Source code: https://github.com/satviksinha/dictate

## If App Review rejects the keyboard under 4.4.1

The keyboard normally never opens the app: it records by itself. Only its fallback opens the app, when recording inside the keyboard has failed, which guideline 4.4.1 forbids ("launch other apps besides Settings"). Wispr Flow's keyboard does the same in some cases and is on the App Store, so this build is submitted as it is. If it is rejected, build the keyboard that never opens the app:

```bash
xcodebuild -scheme Dictate DICTATE_KEYBOARD_OPENS_APP=NO archive
```

In the fallback, that keyboard says "Open the Dictate app to start listening, then come back here." The dictation starts on its own when the user comes back within 30 seconds.
