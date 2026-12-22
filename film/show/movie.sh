#!/bin/bash
set -euo pipefail
out=.build/show
xcrun swiftc -O film/show/render.swift -o "$out/render"
if [ "$#" -gt 0 ]; then
  "$out/render" "$@" | ffmpeg -loglevel error -y -f rawvideo -pixel_format rgba -video_size 3840x2160 -framerate 60 -i - -vf scale=1280:720 -start_number 1 "$out/sample%02d.png"
else
  "$out/render" | ffmpeg -loglevel error -y -f rawvideo -pixel_format rgba -video_size 3840x2160 -framerate 60 -i - -f f32le -ar 48000 -ac 2 -i "$out/output.f32" -c:v h264_videotoolbox -b:v 56M -profile:v high -vf 'scale=out_color_matrix=bt709,format=nv12' -colorspace bt709 -color_primaries bt709 -color_trc bt709 -af volume=-3dB -c:a aac -b:a 256k -movflags +faststart -metadata title='Undertone — 触碰音乐' -metadata comment='PS5 Controller by Taohid Animation, prepared by SafaElmali, adapted for Undertone. https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6 CC BY 4.0 https://creativecommons.org/licenses/by/4.0/' "$out/Undertone-Motion-4K.mp4"
fi
