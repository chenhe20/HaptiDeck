#!/bin/bash
set -euo pipefail
out=.build/show
size=3840x2160; preview=1280:720; name=HaptiDeck-4K
if [ "${PORTRAIT:-0}" = 1 ];then
  size=2160x3840; preview=720:1280; name=HaptiDeck-Vertical
fi
fade=19.59
duration=20
if [ "${CHORUS:-0}" = 1 ];then
  name="${name}-Chorus"
elif [ "${ENCORE:-0}" = 1 ];then
  name="${name}-Encore"
  fade=14.54
  duration=15
fi
xcrun swiftc -O film/show/render.swift -o "$out/render"
if [ "$#" -gt 0 ]; then
  "$out/render" "$@" | ffmpeg -loglevel error -y -f rawvideo -pixel_format rgba -video_size "$size" -framerate 60 -i - -vf scale="$preview" -start_number 1 "$out/sample%02d.png"
else
  "$out/render" | ffmpeg -loglevel error -y -f rawvideo -pixel_format rgba -video_size "$size" -framerate 60 -i - -f f32le -ar 48000 -ac 2 -i "$out/film.f32" -c:v h264_videotoolbox -b:v 56M -profile:v high -vf 'scale=out_color_matrix=bt709,format=nv12' -colorspace bt709 -color_primaries bt709 -color_trc bt709 -t "$duration" -af "volume=-3dB,afade=t=in:d=0.004,afade=t=out:st=$fade:d=0.41" -c:a aac -b:a 256k -movflags +faststart -metadata title='HaptiDeck' -metadata comment='PS5 Controller by Taohid Animation, prepared by SafaElmali, adapted for HaptiDeck. https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6 CC BY 4.0 https://creativecommons.org/licenses/by/4.0/' "$out/$name.mp4"
  ffmpeg -loglevel error -y -i "$out/$name.mp4" -map 0:v:0 -c:v copy -an -movflags +faststart "$out/$name-Silent.mp4"
fi
