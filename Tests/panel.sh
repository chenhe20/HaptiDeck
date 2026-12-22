#!/bin/bash
# Isolated UI smoke test. Needs a logged-in macOS desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.4
out=.build/panel
opus="${OPUS_PREFIX:-$(brew --prefix opus)}"
mkdir -p "$out"
cp -R Resources/Pairing "$out/"
# Compile the production controls, replacing only the live model and app lifecycle.
sed '/^final class Model:/,/^}/d; /^@main struct App/,$d; s/private func contextMenu()/func contextMenu()/' Sources/App.swift > "$out/Panel.swift"
clang++ -std=c++17 -I"$opus/include/opus" -c Sources/Speaker.cpp -o "$out/speaker.o"
clang++ -std=c++17 -c Sources/Engine.cpp -o "$out/engine.o"
xcrun swiftc -swift-version 5 -import-objc-header Sources/Engine.h \
    Sources/{Session,Capture,Output,Switch,Nintendo,Stage,Performance,Language}.swift \
    "$out/Panel.swift" Tests/PanelUX.swift "$out/engine.o" "$out/speaker.o" \
    "$opus/lib/libopus.a" -lc++ -lz -o "$out/PanelUX"
"$out/PanelUX"
