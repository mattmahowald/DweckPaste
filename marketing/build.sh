#!/bin/bash
# Makes the film: DweckPaste.mp4 at 1080p. Needs node, ffmpeg, python3 with numpy, Playwright with Chromium, and the Inter font.
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build
[ -d node_modules/gsap ] || npm install --silent
python3 music.py build/music.wav & music=$!
node render.cjs build/silent.mp4 2
wait $music
# Level to -14 LUFS, what the big video sites play at, with one plain gain so the music keeps its dynamics.
lufs=$(ffmpeg -hide_banner -i build/music.wav -af ebur128 -f null - 2>&1 | awk '/I:/{v=$2} END{print v}')
gain=$(python3 -c "print(-14 - ($lufs))")
tags="-color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart"
ffmpeg -v error -y -i build/silent.mp4 -i build/music.wav -af "volume=${gain}dB" -c:v libx264 -preset medium -crf 19 -pix_fmt yuv420p $tags -c:a aac -b:a 256k -shortest DweckPaste.mp4
