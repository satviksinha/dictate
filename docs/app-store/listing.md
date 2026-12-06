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

App Store Connect requires the "iPhone with Dynamic Island (medium display)" slot, which takes 1206 x 2622 or 1179 x 2556. The eight in `screenshots/` are 1206 x 2622 with no alpha channel. `01` to `05` are from the Release build on the iPhone 18 Pro Max simulator, with made-up dictations, scaled down from 1320 x 2868.

People decide from the first image, and "on-device" in the name means little to most of them. So the first one carries a caption that says it plainly.

0. `00-on-device.png`: goes first. The home screen in a phone, under "Nothing you say leaves your iPhone." Made by `caption.swift`:

   ```bash
   swift docs/app-store/caption.swift docs/app-store/screenshots/01-home.png docs/app-store/screenshots/00-on-device.png "Nothing you say" "leaves your iPhone." "Dictation that runs on the phone. No account."
   ```

1. `01-home.png`: the home screen with a spoken list, a corrected number and a menu path.
2. `02-typed.png`: what Dictate typed for the corrected number.
3. `03-said.png`: the same dictation as it was said.
4. `04-list.png`: a spoken list laid out as a numbered list.
5. `05-dictionary.png`: the personal dictionary.
6. `06-listening.png`: the app mid-dictation, with live text.
7. `07-keyboard.png`: the Dictate keyboard listening in Notes, with live text.

The last two were taken on an iPhone 17 at that size.
