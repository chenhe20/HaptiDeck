#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tools .build/windows
version=3.4.22
base=.build/tools/SDL3-$version
if [ ! -d "$base" ];then
    curl -fLsS --retry 3 "https://github.com/libsdl-org/SDL/releases/download/release-$version/SDL3-devel-$version-mingw.tar.gz" -o .build/tools/SDL.tar.gz
    echo 'ae41d22d9ce52214e9d691415caaa1205d9e3eedd0a903a87b0202dba73975c0  .build/tools/SDL.tar.gz' | { if command -v sha256sum >/dev/null; then sha256sum -c -; else shasum -a 256 -c -; fi; }
    tar xzf .build/tools/SDL.tar.gz -C .build/tools
fi
D="$base/x86_64-w64-mingw32"
CXX="${CXX:-g++}"
"${WINDRES:-windres}" -I windows windows/app.rc -O coff -o .build/app.res
flags=(-O2 -std=c++17 -static -s -Wall)
"$CXX" "${flags[@]}" -municode -mwindows -I"$D/include" windows/main.cpp Sources/Engine.cpp .build/app.res "$D/lib/libSDL3.dll.a" -lole32 -luuid -lgdi32 -luser32 -lshell32 -lcomdlg32 -lksuser -o .build/windows/HaptiDeck.exe
"$CXX" "${flags[@]}" portable/check.cpp Sources/Engine.cpp -o .build/check.exe
cp "$D/bin/SDL3.dll" media/Beat.wav .build/windows/
cp "$base/LICENSE.txt" .build/windows/SDL-LICENSE.txt
cp LICENSE .build/windows/
