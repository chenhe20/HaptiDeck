# Called by build-preview.ps1 in the configured MSVC / Windows SDK environment.
param([string]$Python='python', [switch]$Installer)
$ErrorActionPreference='Stop'
Set-Location (Split-Path (Split-Path $PSScriptRoot))
$tool="$pwd\.build\tools"
$cmake="$tool\devtools\cmake\data\bin\cmake.exe"
$ninja="$tool\devtools\bin\ninja.exe"
if ($Installer) {
  $cmake=(Get-Command cmake.exe).Source
  $ninja=(Get-Command ninja.exe).Source
}
$vst="$tool\vst3sdk"
$revision='3cdf9ca5d1f5b1b21e0a86832aa4abe55607bd96'
if(!(Test-Path "$vst\.git")){
  git clone --depth 1 --branch v3.8.1_build_84 https://github.com/steinbergmedia/vst3sdk.git $vst
  if($LASTEXITCODE){throw 'VST SDK download failed'}
}
if((git -C $vst rev-parse HEAD) -ne $revision){throw 'Unexpected SDK revision'}
git -C $vst submodule update --init --depth 1 -- base cmake pluginterfaces public.sdk
if($LASTEXITCODE){throw 'VST SDK submodule update failed'}
$b="$pwd\.build\vst"
& $cmake -S windows/vst3 -B $b -G Ninja "-DCMAKE_MAKE_PROGRAM=$ninja" "-DSTEINBERG_SDK=$vst" "-DHAPTIDECK_RELEASE=$($Installer.IsPresent)" -DCMAKE_BUILD_TYPE=Release
if($LASTEXITCODE){throw 'VST configure failed'}
& $cmake --build $b --target HaptiDeck validator moduleinfotool --parallel 6
if($LASTEXITCODE){throw 'VST compile failed'}
$bundle="$b\HaptiDeck.vst3"
New-Item -Type Directory "$bundle\Contents\Resources" -Force | Out-Null
& "$b\bin\moduleinfotool.exe" -create -version 1.0.0.49 -path $bundle -output "$bundle\Contents\Resources\moduleinfo.json"
if($LASTEXITCODE){throw 'VST moduleinfo generation failed'}
& "$b\bin\validator.exe" $bundle *> "$b\validator.txt"
if($LASTEXITCODE -or !(Select-String -Path "$b\validator.txt" -Pattern 'Result: \d+ tests passed, 0 tests failed')){
  throw 'VST validator failed'
}
Get-Content "$b\validator.txt" -Tail 2
Copy-Item "$vst\LICENSE.txt" "$b\Steinberg-LICENSE.txt" -Force
Copy-Item LICENSE,windows\vst3\README.md $b -Force
# The host comparison uses a separate IPC namespace that is absent from the installer.
if ($Installer) { return }
cl.exe /nologo /O2 /MT /EHsc /utf-8 /std:c++17 /Fo.build\vst\ windows\vst3\sender.cpp Sources\Engine.cpp /Fe.build\vst\sender.exe /link advapi32.lib
if($LASTEXITCODE){throw 'Control test compile failed'}
if(!(Test-Path "$tool\testhost\pedalboard")){
  & $Python -m pip install --only-binary=:all: --target "$tool\testhost" pedalboard==0.9.26 numpy==2.5.5
  if($LASTEXITCODE){throw 'Standalone host dependencies failed'}
}
$previous=$env:PYTHONPATH
try {
  $env:PYTHONPATH="$tool\testhost"
  & $Python -X utf8 windows\vst3\test.py
  if($LASTEXITCODE){throw 'VST render comparison failed'}
} finally {$env:PYTHONPATH=$previous}
Compress-Archive -LiteralPath $bundle,"$b\Steinberg-LICENSE.txt","$b\LICENSE","$b\README.md" -DestinationPath .build\HaptiDeck-VST3-Windows-x64.zip -Force
