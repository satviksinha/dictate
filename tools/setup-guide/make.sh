#!/bin/sh
# Builds App/Resources/setup-guide.mp4: each step held 3 s, with a short cross-fade.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
frames="$(mktemp -d)"
swift "$here/make.swift" "$frames"
ffmpeg -loglevel error -y \
  -loop 1 -t 3.3 -i "$frames/step1.png" -loop 1 -t 3.3 -i "$frames/step2.png" \
  -loop 1 -t 3.3 -i "$frames/step3.png" -loop 1 -t 3.3 -i "$frames/step4.png" \
  -loop 1 -t 3.3 -i "$frames/step5.png" \
  -filter_complex "[0][1]xfade=duration=0.3:offset=3[a];[a][2]xfade=duration=0.3:offset=6[b];[b][3]xfade=duration=0.3:offset=9[c];[c][4]xfade=duration=0.3:offset=12,format=yuv420p" \
  -r 30 -c:v libx264 -preset slow -crf 20 -movflags +faststart "$here/../../App/Resources/setup-guide.mp4"
rm -rf "$frames"
