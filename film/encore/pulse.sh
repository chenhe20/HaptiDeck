#!/bin/bash
# Run from the repository root. Build only from a supplied, cleared 20 s master.
set -euo pipefail
export ENCORE=1 CHORUS=1 GROOVE=1 PUNCH=1 GRIP=1 FIELD=1 RUSH=1 VARIETY=1 PULSE=1 MIX_LEVEL=.26
work="$PWD/.build/pulse"
out="$work/.build/show"
mkdir -p "$out"
for item in film Sources README.md; do
  [[ -e "$work/$item" ]] || ln -s "../../$item" "$work/$item"
done
case "${1:-}" in
 prepare)
  : "${2:?Provide a 20-second audio file including the 300 ms player intro}"
  source_dir="${SCENES:-$PWD/.build/show}"
  cp "$source_dir"/{DualSense.blend,Joy-Con.blend,Switch-Pro.blend} "$out/"
  ffmpeg -v error -y -i "$2" -t 20 -f f32le -ar 48000 -ac 2 "$out/master.f32"
  cd "$work"
  python3 film/encore/timeline.py
  python3 film/encore/groove.py
  bash film/show/panels.sh
  ;;
 rig)
  cd "$work"
  bash film/motion/rig.sh
  python3 film/show/assets.py
  ;;
 preview)
  cd "$work"
  shift
  if [[ $# == 0 ]]; then set -- 0 32 99 265 304 451 547 661 786 828 852 860 966 1020 1160; fi
  bash film/show/movie.sh "$@"
  ;;
 render|master)
  cd "$work"
  if [[ "$1" == render ]]; then
    PORTRAIT=0 bash film/show/movie.sh
    PORTRAIT=1 bash film/show/movie.sh
  fi
  # One constant gain, preserving the bass transient and stereo balance.
  track=(-f f32le -ar 48000 -ac 2 -i "$out/film.f32")
  gain=$(ffmpeg -nostdin -hide_banner "${track[@]}" -af ebur128=peak=true -f null - 2>&1 |
    awk '$1=="I:" {g=-14.7-$2; found=1} $1=="Peak:" {p=-1.8-$2; peak=1}
         END {if(!found || !peak)exit 1; printf "%.2f",(g<p ? g:p)}')
  ffmpeg -v error -y "${track[@]}" -af "volume=${gain}dB,afade=t=in:d=0.004,afade=t=out:st=19.59:d=0.41" -c:a aac -b:a 256k "$out/master.m4a"
  for tag in 4K 9x16; do
    input="$out/HaptiDeck-4K-Chorus.mp4"
    video=(-c:v copy)
    if [[ "$tag" == 9x16 ]]; then
      input="$out/HaptiDeck-Vertical-Chorus.mp4"
      video=(-vf scale=1080:1920:flags=lanczos -c:v h264_videotoolbox -profile:v high -b:v 18M)
    fi
    ffmpeg -v error -y -i "$input" -i "$out/master.m4a" -map 0:v:0 -map 1:a:0 -map_metadata 0 "${video[@]}" -c:a copy -movflags +faststart "HaptiDeck-Pulse-$tag.mp4"
  done
  ;;
 *) echo "Usage: bash film/encore/pulse.sh prepare INPUT | rig | preview [frames] | render | master" >&2; exit 2 ;;
esac
