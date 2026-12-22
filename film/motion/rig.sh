#!/bin/bash
set -eu
mkdir -p .build/kine
for k in Joy-Con DualSense Switch-Pro;do
  blender -b ".build/show/$k.blend" -t 6 --python-exit-code 1 -P film/motion/rig.py -- "$k" >".build/kine/$k.log" 2>&1 || { tail -12 ".build/kine/$k.log";exit 1; }
  tail -5 ".build/kine/$k.log"
  blender -b ".build/kine/$k.blend" -t 4 --python-exit-code 1 -P film/motion/check.py
done
