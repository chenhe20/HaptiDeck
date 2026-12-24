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
wv=.build/tools/webview2-1.0.2903.40
if [[ ! -f "$wv.nupkg" ]]; then
    curl -fLsS --retry 3 https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.2903.40/microsoft.web.webview2.1.0.2903.40.nupkg -o "$wv.nupkg"
fi
echo "ef128016dd1e51c59178c827ed5b8aa3322c57afa8675d930f8109505542ad74  $wv.nupkg" | { if command -v sha256sum >/dev/null; then sha256sum -c -; else shasum -a 256 -c -; fi; }
py=python3
if [[ "${OS:-}" == Windows_NT ]]; then py=python; fi
"$py" -m zipfile -e "$wv.nupkg" "$wv"
cp "$wv/build/native/x64/WebView2Loader.dll" .build/windows/
cp "$wv/LICENSE.txt" .build/windows/WebView2-LICENSE.txt
cp "$wv/NOTICE.txt" .build/windows/WebView2-NOTICE.txt
opus=.build/tools/opus-1.5.2
if [[ ! -f "$opus.tar.gz" ]]; then
    curl -fLsS --retry 3 https://downloads.xiph.org/releases/opus/opus-1.5.2.tar.gz -o "$opus.tar.gz"
fi
echo "65c1d2f78b9f2fb20082c38cbe47c951ad5839345876e46941612ee87f9a7ce1  $opus.tar.gz" | { if command -v sha256sum >/dev/null; then sha256sum -c -; else shasum -a 256 -c -; fi; }
tar xzf "$opus.tar.gz" -C .build/tools
root="$PWD"
if [[ "${OS:-}" == Windows_NT ]]; then root="$(cygpath -m "$PWD")"; fi
cmake -S "$opus" "-DCMAKE_C_FLAGS=-ffile-prefix-map=$root=." -B .build/opus -G Ninja -DCMAKE_C_COMPILER="${CC:-gcc}" -DCMAKE_SYSTEM_NAME=Windows -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DOPUS_BUILD_TESTING=OFF -DOPUS_BUILD_PROGRAMS=OFF
cmake --build .build/opus --parallel 4
cp "$opus/COPYING" .build/windows/Opus-LICENSE.txt
CXX="${CXX:-g++}"
"${WINDRES:-windres}" -I windows -I portable/ui -I Resources/Pairing windows/app.rc -O coff -o .build/app.res
export CARGO_TARGET_DIR="$PWD/.build/rust"
# rustc receives native Windows paths from Cargo, not the shell's /c/... aliases.
if [[ "${OS:-}" == Windows_NT ]]; then
  export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$(cygpath -w "$HOME")=build-user --remap-path-prefix=$(cygpath -w "$PWD")=workspace"
else
  export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=build-user --remap-path-prefix=$PWD=workspace"
fi
# The Windows runner executes these tests. Cross builds can only type-check them.
if [[ "${OS:-}" == Windows_NT ]]; then
  cargo test --manifest-path windows/ble/Cargo.toml --locked --release --target x86_64-pc-windows-gnu
else
  cargo check --tests --manifest-path windows/ble/Cargo.toml --locked --release --target x86_64-pc-windows-gnu
fi
cargo build --manifest-path windows/ble/Cargo.toml --locked --release --target x86_64-pc-windows-gnu
ble="$CARGO_TARGET_DIR/x86_64-pc-windows-gnu/release/libhaptideck_ble.a"
flags=(-O2 "-ffile-prefix-map=$root=." -std=c++17 -static -s -Wall)
build_panel() {
  "$CXX" "${flags[@]}" "$1" -municode -mwindows -I"$D/include" -isystem "$wv/build/native/include" -I"$opus/include" windows/main.cpp Sources/Engine.cpp Sources/Speaker.cpp .build/opus/libopus.a .build/app.res "$ble" "$wv/build/native/x64/WebView2Loader.dll.lib" "$D/lib/libSDL3.dll.a" -lbthprops -lmmdevapi -loleaut32 -lpropsys -lruntimeobject -lsynchronization -lkernel32 -lntdll -lws2_32 -lbcrypt -luserenv -ladvapi32 -lole32 -luuid -lgdi32 -luser32 -lshell32 -lcomdlg32 -lksuser -lcrypt32 -o "$2/HaptiDeck.exe"
}
mkdir -p .build/qa
build_panel -DHAPTIDECK_RELEASE .build/windows
build_panel -DHAPTIDECK_QA .build/qa
"$CXX" "${flags[@]}" portable/check.cpp Sources/Engine.cpp -o .build/check.exe
"$CXX" "${flags[@]}" -DUT_TEST -I"$opus/include" windows/parity.cpp Sources/Engine.cpp Sources/Speaker.cpp .build/opus/libopus.a -o .build/parity.exe
"$CXX" "${flags[@]}" windows/joy2.cpp Sources/Engine.cpp -ladvapi32 -o .build/joy2.exe
cp "$D/bin/SDL3.dll" media/Beat.wav .build/windows/
cp "$base/LICENSE.txt" .build/windows/SDL-LICENSE.txt
cp Resources/Pairing/Credits.txt .build/windows/Pairing-Credits.txt
cp LICENSE WaveBird-LICENSE.txt third_party/windows-rs.txt .build/windows/
cp third_party/dr_libs/LICENSE .build/windows/dr_libs-LICENSE.txt
cp .build/windows/SDL3.dll .build/windows/WebView2Loader.dll media/Beat.wav .build/qa/
