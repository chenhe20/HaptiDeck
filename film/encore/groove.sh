#!/bin/bash
set -euo pipefail
work="$PWD/.build/groove"
name=Groove
frames=(102 396 550 676 758 924)
if [[ "${PUNCH:-0}" == 1 ]];then
  work="$PWD/.build/punch"
  name=Punch
  frames=(102 194 267 396 550 676 758 924)
fi
out="$work/.build/show"
original="$PWD/.build/chorus/session/.build/show"
mkdir -p "$out"
cp -R Sources film README.md "$work/"
export ENCORE=1 CHORUS=1 GROOVE=1 MIX_LEVEL=.21
if [[ "${SKIP_RIG:-0}" != 1 ]];then
  cp "$original"/{input.f32,score.bin,DualSense.blend,Joy-Con.blend,Switch-Pro.blend} "$out/"
  cp "$original/score.bin" "$out/original.bin"
  (cd "$work" && python3 film/encore/groove.py && bash film/show/panels.sh &&
   bash film/motion/rig.sh && python3 film/show/assets.py)
fi
cd "$work"
if [[ "${PREVIEW:-0}" == 1 ]];then
  PORTRAIT=1 bash film/show/movie.sh "${frames[@]}"
  exit
fi
PORTRAIT=1 bash film/show/movie.sh
ffmpeg -v error -y -i "$out/HaptiDeck-Vertical-Chorus.mp4" -vf 'scale=1080:1920:flags=lanczos' -c:v h264_videotoolbox -profile:v high -b:v 18M -c:a copy -movflags +faststart HaptiDeck-$name-9x16.mp4
PORTRAIT=0 bash film/show/movie.sh
cp "$out/HaptiDeck-4K-Chorus.mp4" HaptiDeck-$name-4K.mp4
