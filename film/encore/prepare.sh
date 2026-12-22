#!/bin/bash
set -euo pipefail
# Keep the published film, original scenes and editor's input untouched.
work="$PWD/.build/encore/session"
mkdir -p "$work/.build/show"
cp -R Sources film README.md "$work/"
cp .build/show/{DualSense,Joy-Con,Switch-Pro}.blend "$work/.build/show/"
if [[ -n "${1:-}" ]]; then
  cp "$1" "$work/.build/show/input.f32"
else
  (cd "$work" && python3 film/show/track.py)
fi
cd "$work"
export ENCORE=1 MIX_LEVEL=.32
python3 film/encore/ending.py
python3 film/encore/timeline.py
bash film/show/panels.sh
