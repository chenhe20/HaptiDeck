#!/bin/bash
set -euo pipefail
if [[ "${VARIETY:-0}" == 1 ]]; then export RUSH=1; fi
if [[ "${RUSH:-0}" == 1 ]]; then export FIELD=1; fi
work="$PWD/.build/groove"
name=Groove
frames=(102 396 550 676 758 924)
if [[ "${PUNCH:-0}" == 1 ]];then
  work="$PWD/.build/punch"
  name=Punch
  frames=(102 194 267 396 550 676 758 924)
fi
if [[ "${GRIP:-0}" == 1 ]];then
  export PUNCH=1
  work="$PWD/.build/grip"
  name=Grip
  frames=(939 942 954 966 984 1000 1012 1013)
fi
if [[ "${FIELD:-0}" == 1 ]];then
  export GRIP=1 PUNCH=1
  work="$PWD/.build/footer"
  name=Footer
  frames=(306 350 400 454 470 517 539 542 550 574 945)
fi
if [[ "${RUSH:-0}" == 1 ]]; then
  work="$PWD/.build/rush"
  name=Rush
  frames=(58 106 163 232 269 313 337 550 558 610 677 738 765 825 1120)
fi
if [[ "${VARIETY:-0}" == 1 ]]; then
  work="$PWD/.build/variety"
  name=Variety
fi
out="$work/.build/show"
original="$PWD/.build/chorus/session/.build/show"
mkdir -p "$out"
cp -R Sources film README.md "$work/"
export ENCORE=1 CHORUS=1 GROOVE=1 MIX_LEVEL=.21
if [[ "${SKIP_RIG:-0}" != 1 ]];then
  cp "$original"/{input.f32,score.bin,DualSense.blend,Joy-Con.blend,Switch-Pro.blend} "$out/"
  cp "$original/score.bin" "$out/original.bin"
  if [[ "${GRIP:-0}" == 1 ]];then
    (cd "$work" && RIG_ONLY=1 blender -b -t 6 --python-exit-code 1 -P film/show/nintendo.py -- joy)
  fi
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
