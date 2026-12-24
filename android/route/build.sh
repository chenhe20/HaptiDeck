#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
if [[ -z "${JAVA_HOME:-}" && -x /usr/libexec/java_home ]]; then
  export JAVA_HOME="$(/usr/libexec/java_home -v 21)"
fi
dest=".build/LiveMix"
mkdir -p "$dest"
classes=$(mktemp -d)
trap 'rm -rf "$classes"' EXIT
jar="$sdk/platforms/android-36/android.jar"
"${JAVA_HOME:+$JAVA_HOME/bin/}javac" --release 11 -cp "$jar" -d "$classes" \
  android/route/Route.java android/src/main/java/studio/undertone/MediaRoute.java
"$sdk/build-tools/36.0.0/d8" --min-api 33 --lib "$jar" --output "$dest/route.jar" \
  "$classes"/*.class "$classes"/studio/undertone/*.class
cp android/build/outputs/apk/debug/HaptiDeck-debug.apk "$dest/HaptiDeck.apk"
cp android/route/LiveMix.command "$dest/"
chmod +x "$dest/LiveMix.command"
