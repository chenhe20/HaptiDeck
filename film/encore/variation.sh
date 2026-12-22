#!/bin/bash
# Requires the two dry masters and the original 20 s Chorus cut.
set -euo pipefail
work="$PWD/.build/variation"
out="$work/.build/show"
original="$PWD/.build/chorus/session/.build/show"
mkdir -p "$out"
cp -R Sources film README.md "$work/"
export ENCORE=1 CHORUS=1 MIX_LEVEL=.32
if [[ "${SKIP_RIG:-0}" != 1 ]];then
  cp "$original"/{input.f32,score.bin,DualSense.blend,Joy-Con.blend,Switch-Pro.blend} "$out/"
  (cd "$work" && python3 film/encore/variation.py && bash film/show/panels.sh &&
   python3 film/encore/retain.py "$original" && bash film/motion/rig.sh && python3 film/show/assets.py)
fi
cd "$work"
PORTRAIT=1 bash film/show/movie.sh
ffmpeg -v error -y -i "$out/HaptiDeck-Vertical-Chorus.mp4" -vf 'scale=1080:1920:flags=lanczos' -c:v h264_videotoolbox -profile:v high -b:v 18M -c:a copy -movflags +faststart HaptiDeck-Variation-9x16.mp4
PORTRAIT=0 bash film/show/movie.sh
cp "$out/HaptiDeck-4K-Chorus.mp4" HaptiDeck-Variation-4K.mp4
