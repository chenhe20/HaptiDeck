#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
opus="${OPUS_PREFIX:-$(brew --prefix opus)}"
clang++ -O2 -std=c++17 -I"$opus/include/opus" -ISources Tests/RoomQuality.cpp Sources/{Engine,Speaker}.cpp "$opus/lib/libopus.a" -lz -o .build/quality
.build/quality
