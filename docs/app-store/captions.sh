#!/bin/sh
# Redraws the captioned App Store screenshots from the plain ones.
#   sh docs/app-store/captions.sh
set -e
cd "$(dirname "$0")"
bin="$(mktemp -d)/caption"
swiftc -O caption.swift -o "$bin"
plain=screenshots
out=screenshots/captioned
mkdir -p "$out"

"$bin" $plain/01-home.png $out/01-on-device.png \
    "Nothing you say" "leaves your iPhone." "Dictation that runs on the phone. No account."
"$bin" $plain/07-keyboard.png $out/02-any-app.png \
    "Dictate in" "any app." "Switch to the Dictate keyboard and talk."
"$bin" $plain/06-listening.png $out/03-listening.png \
    "Say it out loud." "Get it in writing." "Your words appear as you speak."
"$bin" $plain/02-typed.png $out/04-corrections.png \
    "Correct yourself" "as you go." "Say 4, then 5. Dictate writes 5."
"$bin" $plain/03-said.png $out/05-original.png \
    "See what" "you really said." "The original is one tap away."
"$bin" $plain/04-list.png $out/06-lists.png \
    "Say a list." "Get a list." "First, second, third comes out as 1, 2, 3."
"$bin" $plain/05-dictionary.png $out/07-names.png \
    "Teach it the names" "it gets wrong." "Add a word once. It's spelled right from then on."
