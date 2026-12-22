#!/bin/bash
set -euo pipefail
work="$PWD/.build/chorus/session"
mkdir -p "$work"
cp -R film README.md "$work/"
export ENCORE=1 CHORUS=1
if [[ "${SKIP_RIG:-0}" != 1 ]]; then
  python3 film/encore/chorus.py .build/encore/session/.build/show "${1:-.build/show}"
  (cd "$work" && bash film/motion/rig.sh && python3 film/show/assets.py)
fi
cd "$work"
PORTRAIT=1 bash film/show/movie.sh
ffmpeg -v error -y -i .build/show/HaptiDeck-Vertical-Chorus.mp4 -vf 'scale=1080:1920:flags=lanczos' -c:v h264_videotoolbox -profile:v high -b:v 18M -c:a copy -movflags +faststart ../HaptiDeck-Chorus-9x16.mp4
PORTRAIT=0 bash film/show/movie.sh
cp .build/show/HaptiDeck-4K-Chorus.mp4 ../HaptiDeck-Chorus-4K.mp4
