#!/bin/bash
# Run with the existing Undertone app listening, default delay, a paired DualSense at rest.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
clang++ -std=c++17 -O2 -c Sources/Engine.cpp -o .build/probe-engine.o
opus=$(brew --prefix opus)
clang++ -O2 -I"$opus/include/opus" -std=c++17 -c Sources/Speaker.cpp -o .build/speaker.o
swiftc -swift-version 5 -import-objc-header Sources/Engine.h Sources/{Capture,Session,Output,Switch,Nintendo,Stage,Performance}.swift Tests/Motion.swift .build/probe-engine.o .build/speaker.o "$opus/lib/libopus.a" -lc++ -lz -o .build/Motion
swiftc -parse-as-library Tests/Timing.swift -o .build/Timing
python3 Tests/beats.py
.build/Motion 6.2 --peaks .build/times > .build/timing.txt &
pid=$!
sleep 0.30
.build/Timing .build/beats.wav > .build/times
wait "$pid"
cat .build/timing.txt
