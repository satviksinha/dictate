# App Store listing

Character limits are App Store Connect's.

## Name (30)

"Dictate" alone was taken. The app record uses "Dictate: On-Device Dictation". The options were, in order of preference:

1. Dictate: Private Dictation (26)
2. Dictate: On-Device Dictation (28)
3. Dictate Keyboard (16)

## Subtitle (30)

Say it. Get it in writing. (26)

## Category

Primary: Productivity. Secondary: Utilities.

## Price

Free. No in-app purchases.

## Age rating

4+. Answer "None" to every content question.

## App Privacy

Data Not Collected.

## Privacy policy URL

https://github.com/satviksinha/dictate/blob/main/PRIVACY.md

## Support URL

https://github.com/satviksinha/dictate/issues

## Promotional text (170)

Say it out loud. Get it in writing. Dictate turns what you say into a message that reads as if you typed it, on your iPhone. What you say never leaves it. English only.

## Description (4000)

Say it out loud. Get it in writing.

Dictate turns what you say into a message that reads as if you typed it. It takes out the stutters and repeated words, keeps the number you corrected yourself to, fixes the punctuation, and lays out lists, menu paths and web addresses when you speak them. Then it types the result into WhatsApp, Telegram, Messages or any other app.

Everything runs on your iPhone. Apple's on-device speech model transcribes you, and a small language model on the phone cleans up the text. There's no account and no server, and nothing you say leaves the phone.

DICTATE IN THE APP
Tap, talk, tap. The text is copied and ready to paste.

DICTATE FROM THE KEYBOARD
A full keyboard with a microphone above the keys. Speak, tap the check mark, and the clean text is typed where your cursor is. If the cleanup changed something you wanted, one tap puts back your exact words.

YOUR WORDS, KEPT
A checker compares every cleanup with what you said. If the model added words you didn't say or dropped too much of what you did, Dictate throws its answer away and types your own words, with only stutters removed.

PERSONAL DICTIONARY
Add the names the transcriber gets wrong, with what it hears instead, and Dictate fixes them every time.

OPEN SOURCE
The code is on GitHub: github.com/satviksinha/dictate

Requirements: iOS 26 on an iPhone 12 or newer. US English only for now. On iPhones with Apple Intelligence, Apple's model does the cleanup. On other iPhones, plain rules remove ums, repeats and slips. The optional Qwen3.5 2B model for the app is a one-time 1.7 GB download.

## Keywords (100)

dictation,voice typing,speech to text,keyboard,transcribe,private,offline,on-device,voice notes,ai

## Screenshots

App Store Connect requires the "iPhone with Dynamic Island (medium display)" slot, which takes 1206 x 2622 or 1179 x 2556.

Upload the seven in `screenshots/captioned/`, in this order. Search results show the first three, so those carry the main points. People decide from these images, and "on-device" in the name means little to most of them, so each one says its point in a caption.

1. `01-on-device.png`: "Nothing you say leaves your iPhone." Over the home screen.
2. `02-any-app.png`: "Dictate in any app." Over the keyboard listening in Notes.
3. `03-listening.png`: "Say it out loud. Get it in writing." Over the app mid-dictation.
4. `04-corrections.png`: "Correct yourself as you go." Over what Dictate typed for a corrected number.
5. `05-original.png`: "See what you really said." Over the same dictation as it was said.
6. `06-lists.png`: "Say a list. Get a list." Over a spoken list laid out as a numbered list.
7. `07-names.png`: "Teach it the names it gets wrong." Over the personal dictionary.

All are 1206 x 2622 with no alpha channel. `captions.sh` draws them from the plain screenshots with `caption.swift`, in the app's own colours and heading font. To change a caption, edit the line in `captions.sh` and run:

```bash
sh docs/app-store/captions.sh
```

The plain screenshots are in `screenshots/`. `01` to `05` are from the Release build on the iPhone 18 Pro Max simulator, with made-up dictations, scaled down from 1320 x 2868. `06-listening.png` and `07-keyboard.png` were taken on an iPhone 17.
