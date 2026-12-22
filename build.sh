#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.4
app=Undertone.app/Contents
opus="${OPUS_PREFIX:-$(brew --prefix opus)}"
mkdir -p .build
clang++ -std=c++17 -O2 -Wall -I"$opus/include/opus" -c Sources/Speaker.cpp -o .build/speaker.o
mkdir -p .build "$app/MacOS" "$app/Resources"
clang++ -std=c++17 -O2 -Wall -c Sources/Engine.cpp -o .build/engine.o
compile_swift() {
    local target="$1"
    shift
    xcrun swiftc -swift-version 5 -O -whole-module-optimization -import-objc-header Sources/Engine.h Sources/{Session,Capture,Output,Switch,Nintendo,Stage,Performance}.swift "$@" .build/engine.o .build/speaker.o "$opus/lib/libopus.a" -lc++ -lz -o "$target"
}
compile_swift .build/Undertone Sources/App.swift
cp .build/Undertone "$app/MacOS/Undertone"
cp "$opus/COPYING" "$app/Resources/Opus-LICENSE.txt"
cp Info.plist "$app/"
cp WaveBird-LICENSE.txt "$app/Resources/"
codesign --force --sign - --identifier studio.undertone.music Undertone.app
codesign --verify --strict Undertone.app
if [[ "${1:-}" == test ]]; then
    clang++ -DUT_TEST -std=c++17 -O2 -I"$opus/include/opus" -c Sources/Speaker.cpp -o .build/speaker.o
    compile_swift .build/check Tests/Offline.swift Tests/NintendoTests.swift Tests/PlayTests.swift Tests/StageDemo.swift
    .build/check
fi
