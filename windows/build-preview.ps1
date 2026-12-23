# Run from PowerShell 7. Requires VS 2022 C++, Rust MSVC, Python and pip.
param([string]$Python='python')
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot)
$vc=(Get-ChildItem 'C:\Program Files\Microsoft Visual Studio\2022\*\VC\Tools\MSVC\*' -Directory |
  Sort-Object Name -Descending | Select-Object -First 1).FullName
if (!$vc) {throw 'MSVC 2022 not found'}
New-Item -ItemType Directory -Force .build/tools,.build/windows | Out-Null
$t="$PWD\.build\tools"
$sdk="$t\c"
$inc="$sdk\Include\10.0.26100.0"
$env:Path="$vc\bin\Hostx64\x64;$sdk\bin\10.0.26100.0\x64;$env:Path"
$env:INCLUDE="$vc\include;$inc\ucrt;$inc\um;$inc\shared;$inc\winrt;$inc\cppwinrt"
$env:LIB="$vc\lib\x64;$sdk\um\x64;$sdk\ucrt\x64"
$env:CARGO_TARGET_DIR="$PWD\.build\rust"
$env:RUSTFLAGS='-C target-feature=+crt-static'
$sdl="$t\SDL3-3.4.22"
$wv="$t\webview\build\native"

function Get-VerifiedFile($name,$url,$hash) {
  $path=Join-Path $t $name
  if (!(Test-Path -LiteralPath $path)) {
    curl.exe -fsSL --retry 3 --connect-timeout 12 $url -o $path
    if ($LASTEXITCODE) {throw "Download failed for $name"}
  }
  if ((Get-FileHash $path).Hash -ne $hash) {throw "Check SHA-256 of $path"}
}
$version='10.0.26100.9169'
foreach ($item in @(
  @('microsoft.windows.sdk.cpp','475269434dcd808a67853773272f972c3229c0e10c3ddc821290e70cc0f6904d'),
  @('microsoft.windows.sdk.cpp.x64','df6226a051e320942abfbd57848b43d18772996ecd66beadad240f2a56ed2f7b'))) {
  $name=$item[0]
  Get-VerifiedFile "$name.zip" "https://api.nuget.org/v3-flatcontainer/$name/$version/$name.$version.nupkg" $item[1]
  if (!(Test-Path "$t\$name.done")) {
    tar.exe -xf "$t\$name.zip" -C $t 'c/*'
    if ($LASTEXITCODE) {throw 'SDK extraction failed'}
    Set-Content "$t\$name.done" $version
  }
}
Get-VerifiedFile sdl.zip 'https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/SDL3-devel-3.4.22-VC.zip' '8e2abf2c6a0d91593b1cc9af6da5368f916da7fc8defae1bb1921247ba30954b'
Get-VerifiedFile webview.zip 'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.2903.40/microsoft.web.webview2.1.0.2903.40.nupkg' 'ef128016dd1e51c59178c827ed5b8aa3322c57afa8675d930f8109505542ad74'
Get-VerifiedFile opus.tar.gz 'https://downloads.xiph.org/releases/opus/opus-1.5.2.tar.gz' '65c1d2f78b9f2fb20082c38cbe47c951ad5839345876e46941612ee87f9a7ce1'
if (!(Test-Path "$sdl\include")) {tar.exe -xf "$t\sdl.zip" -C $t}
if (!(Test-Path $wv)) {Expand-Archive "$t\webview.zip" "$t\webview" -Force}
if (!(Test-Path "$t\opus-1.5.2\include")) {tar.exe -xf "$t\opus.tar.gz" -C $t}
$cmake="$t\devtools\cmake\data\bin\cmake.exe"
$ninja="$t\devtools\bin\ninja.exe"
if (!(Test-Path $cmake) -or !(Test-Path $ninja)) {
  & $Python -m pip install --target "$t\devtools" cmake==4.5.1 ninja==1.13.2
  if ($LASTEXITCODE) {throw 'Build tools failed'}
}
& $cmake -S "$t\opus-1.5.2" -B "$t\opus" -G Ninja "-DCMAKE_MAKE_PROGRAM=$ninja" -DCMAKE_BUILD_TYPE=Release "-DCMAKE_POLICY_VERSION_MINIMUM=3.5" -DOPUS_STATIC_RUNTIME=ON -DOPUS_BUILD_TESTING=OFF -DOPUS_BUILD_PROGRAMS=OFF
if ($LASTEXITCODE) {throw 'CMake configure failed'}
& $cmake --build "$t\opus" --parallel 6
if ($LASTEXITCODE) {throw 'Opus build failed'}
cargo test --locked --release --manifest-path windows/ble/Cargo.toml --target x86_64-pc-windows-msvc
if ($LASTEXITCODE){throw 'BLE tests failed'}
cargo build --locked --release --manifest-path windows/ble/Cargo.toml --target x86_64-pc-windows-msvc
if ($LASTEXITCODE) {throw 'BLE compilation failed'}
$ble=".build\rust\x86_64-pc-windows-msvc\release\haptideck_ble.lib"
rc.exe /nologo /i windows /i portable\ui /i Resources\Pairing /fo .build\app.res windows\app.rc
if ($LASTEXITCODE){throw 'rc'}
$targets=@('.build\windows\HaptiDeck.exe','.build\qa\HaptiDeck.exe')
New-Item -ItemType Directory -Force .build\qa | Out-Null
foreach($target in $targets) {
  $qa=if($target -like '*\qa\*'){'/DHAPTIDECK_QA'}else{'/UHAPTIDECK_QA'}
  cl.exe /nologo $qa /std:c++17 /utf-8 /O2 /MT /EHsc /D_CRT_SECURE_NO_WARNINGS /I"$t\opus-1.5.2\include" /I"$sdl\include" /I"$wv\include" /Fo.build\ windows\main.cpp Sources\Engine.cpp Sources\Speaker.cpp "/Fe$target" /link /SUBSYSTEM:WINDOWS "$t\opus\opus.lib" .build\app.res $ble "$wv\x64\WebView2Loader.dll.lib" "$sdl\lib\x64\SDL3.lib" bthprops.lib runtimeobject.lib synchronization.lib kernel32.lib ntdll.lib ws2_32.lib bcrypt.lib userenv.lib advapi32.lib ole32.lib uuid.lib gdi32.lib user32.lib shell32.lib comdlg32.lib ksuser.lib crypt32.lib oleaut32.lib propsys.lib mmdevapi.lib
  if ($LASTEXITCODE){throw 'cl'}
}
Copy-Item "$sdl\lib\x64\SDL3.dll","$wv\x64\WebView2Loader.dll",media\Beat.wav .build/windows -Force
Copy-Item "$sdl\lib\x64\SDL3.dll","$wv\x64\WebView2Loader.dll",media\Beat.wav .build/qa -Force

Copy-Item "$sdl\LICENSE.txt" .build/windows/SDL-LICENSE.txt
Copy-Item "$t\webview\LICENSE.txt" .build/windows/WebView2-LICENSE.txt
Copy-Item "$t\webview\NOTICE.txt" .build/windows/WebView2-NOTICE.txt
Copy-Item "$t\opus-1.5.2\COPYING" .build/windows/Opus-LICENSE.txt
Copy-Item Resources/Pairing/Credits.txt .build/windows/Pairing-Credits.txt
Copy-Item LICENSE,WaveBird-LICENSE.txt,third_party/windows-rs.txt .build/windows/
Copy-Item third_party/dr_libs/LICENSE .build/windows/dr_libs-LICENSE.txt
foreach($test in 'portable\check.cpp','windows\parity.cpp','windows\joy2.cpp','windows\probe.cpp') {
  $name=[IO.Path]::GetFileNameWithoutExtension($test)
  cl.exe /nologo /std:c++17 /utf-8 /O2 /MT /EHsc /DUT_TEST /I"$t\opus-1.5.2\include" /Fo.build\ $test Sources\Engine.cpp Sources\Speaker.cpp "/Fe.build\$name.exe" /link "$t\opus\opus.lib" mmdevapi.lib user32.lib ole32.lib uuid.lib ksuser.lib
  if ($LASTEXITCODE) {throw "$name compile failed"}
  if ($name -ne 'probe') {
    & ".\.build\$name.exe"
    if ($LASTEXITCODE) {throw "$name failed"}
  }
}

cl.exe /nologo /std:c++17 /utf-8 /O2 /MT /EHsc /Fo.build\ windows/apo/outputs.cpp /Fe.build/outputs.exe /link ole32.lib uuid.lib cfgmgr32.lib advapi32.lib
if ($LASTEXITCODE) {throw 'Output inventory compile failed'}

# Exercise DualSense timing with a packet sink, without touching a paired pad.
cl.exe /nologo /std:c++17 /utf-8 /O2 /MT /EHsc /DUT_TEST /I"$t\opus-1.5.2\include" /I"$sdl\include" /Fo.build\ windows\feedback.cpp Sources\Engine.cpp Sources\Speaker.cpp /Fe.build\windows\feedback-test.exe /link "$t\opus\opus.lib" "$sdl\lib\x64\SDL3.lib" user32.lib ole32.lib
if ($LASTEXITCODE) {throw 'DualSense feedback test compile failed'}
& .\.build\windows\feedback-test.exe
if ($LASTEXITCODE) {throw 'DualSense feedback tests failed'}

# Isolated Windows SDK host. This does not register a system effect.
cl.exe /nologo /std:c++17 /utf-8 /O2 /MT /EHsc /LD /guard:cf /Fo.build\ windows/apo/Server.cpp Sources/Engine.cpp /Fe.build/HaptiDeckAPO.dll /link /guard:cf /MANIFEST:NO audiobaseprocessingobject.lib /NODEFAULTLIB:atls.lib audiomediatypecrt.lib ole32.lib uuid.lib ksuser.lib advapi32.lib
if ($LASTEXITCODE) {throw 'APO DLL compile failed'}
cl.exe /nologo /std:c++17 /utf-8 /O2 /MT /EHsc /Fo.build\ windows/apo/check.cpp Sources/Engine.cpp /Fe.build/apo-check.exe /link /NODEFAULTLIB:atls.lib audiomediatypecrt.lib ole32.lib uuid.lib ksuser.lib advapi32.lib
if ($LASTEXITCODE) {throw 'APO host compile failed'}
& .\.build\apo-check.exe
if ($LASTEXITCODE) {throw 'APO host test failed'}

$prevTest=$env:HAPTIDECK_TEST_HOST
try {
  $env:HAPTIDECK_TEST_HOST='1'
  & "$PSScriptRoot/vst3/build.ps1" -Python $Python
} finally { $env:HAPTIDECK_TEST_HOST=$prevTest }
& "$PSScriptRoot/pri/build.ps1"
