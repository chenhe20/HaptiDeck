# Run in the same x64 MSVC environment as build-preview.ps1 after the VST3 build.
$ErrorActionPreference='Stop'
Set-Location (Split-Path (Split-Path $PSScriptRoot))
$module='.build\vst\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3'
('#define PLUGIN_SHA256 "'+(Get-FileHash $module).Hash+'"') | Set-Content -Encoding ascii .build\plugin_hash.h
$libs='user32.lib','ole32.lib','uuid.lib','shell32.lib','shlwapi.lib','advapi32.lib','bcrypt.lib','xmllite.lib','propsys.lib'
cl.exe /nologo /std:c++17 /utf-8 /O2 /MT /EHsc /guard:cf /I.build /Fo.build\ windows/pri/Integration.cpp /Fe.build/windows/HaptiDeckPRI.exe /link /guard:cf $libs
if($LASTEXITCODE){throw 'PRI integration compile failed'}
cl.exe /nologo /std:c++17 /utf-8 /O2 /MT /EHsc /I.build /Fo.build\pri-test.obj windows/pri/check.cpp /Fe.build/pri-test.exe /link $libs
if($LASTEXITCODE){throw 'PRI integration test compile failed'}
& .\.build\pri-test.exe
if($LASTEXITCODE){throw 'PRI integration tests failed'}
