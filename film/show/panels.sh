#!/bin/bash
set -eu
mkdir -p .build/show
out=.build/show
# Capture the panel with an empty meter slot. Composite SwiftUI's actual
# rounded alpha over the same graphite surface, including its corners.
sed -e 's/if active {meter}/if active {meter.hidden()}/' -e '/^@main struct App/,$d' -e 's/private var page=0/private var page=demoPage/' -e 's/private var meter:some/fileprivate var meter:some/' Sources/App.swift > "$out/Film.swift"
cat film/show/sequence.swift >> "$out/Film.swift"
opus=$(brew --prefix opus)
clang++ -std=c++17 -O3 -c Sources/Engine.cpp -o "$out/engine.o"
clang++ -std=c++17 -O2 -I"$opus/include/opus" -c Sources/Speaker.cpp -o "$out/speaker.o"
xcrun swiftc -swift-version 5 -import-objc-header Sources/Engine.h Sources/{Session,Capture,Output,Switch,Nintendo,Stage,Performance,Language}.swift "$out"/{Film.swift,engine.o,speaker.o} "$opus/lib/libopus.a" -lc++ -lz -o "$out/panel"
(cd "$out" && ./panel)
