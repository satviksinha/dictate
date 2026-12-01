# Notes for App Review

Paste the section below into App Store Connect, under App Review Information, Notes.

---

Dictate is a dictation app and keyboard. Everything runs on the iPhone: Apple's SpeechTranscriber turns speech into text, and a language model on the phone removes filler words and fixes punctuation. No account is needed and nothing is sent to a server.

How to test the app:
1. Open Dictate and allow the microphone and speech recognition.
2. Tap the microphone, say a sentence with an "um" in it, and tap the check mark. The cleaned text appears and is copied.
3. Optional: in Settings (gear icon), tap Download model to get the 1.7 GB Qwen3.5 2B model. Without it, Dictate uses Apple's on-device model (Apple Intelligence must be on). Without either, it gives the plain transcript.

How to test the keyboard:
1. Settings > General > Keyboard > Keyboards > Add New Keyboard > Dictate, then turn on Allow Full Access.
2. In Messages or Notes, switch to the Dictate keyboard with the globe key.
3. Tap the microphone on the keyboard. The first time, Dictate opens to start listening; go back to Messages.
4. Tap the microphone again, speak, tap the check mark. The cleaned text is typed.

Why the keyboard works this way:
- iOS doesn't give keyboard extensions the microphone. The Dictate app records instead, and the keyboard asks it to start and stop through the App Group folder they share. This is the only reason the keyboard asks for Full Access. Typing with the keyboard works without Full Access.
- For the keyboard to reach it, the app keeps an audio session open in the background for a listening period the user sets (an hour by default). The orange microphone indicator shows the whole time, and the user can turn listening off on the app's main screen or in Settings. Audio is only kept between the user's tap on the microphone and their tap on the check mark.
- The keyboard cleans text with Apple's Foundation Models framework, which works inside an extension.

Network use: only the optional model download from huggingface.co, started by the user in Settings, and the speech model iOS downloads itself.

Source code: https://github.com/satviksinha/dictate

## If App Review rejects the keyboard under 4.4.1

The keyboard opens the app on the first microphone tap, which guideline 4.4.1 forbids ("launch other apps besides Settings"). Wispr Flow's keyboard does the same in some cases and is on the App Store, so this build is submitted as it is. If it is rejected, build the keyboard that never opens the app:

```bash
xcodebuild -scheme Dictate DICTATE_KEYBOARD_OPENS_APP=NO archive
```

That keyboard says "Open the Dictate app to start listening, then come back here." The dictation starts on its own when the user comes back within 30 seconds. In the notes above, replace keyboard step 3 with: "Open the Dictate app once and return to Messages. The app is now listening for the keyboard."
