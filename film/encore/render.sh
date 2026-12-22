#!/bin/bash
set -euo pipefail
work="$PWD/.build/encore/session"
cp -R film "$work/"
cd "$work"
export ENCORE=1
if [[ "${SKIP_RIG:-0}" != 1 ]];then
  bash film/motion/rig.sh
  python3 film/show/assets.py
fi
PORTRAIT=1 bash film/show/movie.sh
ffmpeg -v error -y -i .build/show/HaptiDeck-Vertical-Encore.mp4 -vf 'scale=1080:1920:flags=lanczos' -c:v h264_videotoolbox -profile:v high -b:v 18M -c:a copy -movflags +faststart ../HaptiDeck-Encore-9x16.mp4
PORTRAIT=0 bash film/show/movie.sh
ffmpeg -v error -y -i .build/show/HaptiDeck-4K-Encore.mp4 -map 0 -c copy -movflags +faststart ../HaptiDeck-Encore-4K.mp4
