# Run after build-preview.ps1. Put NSIS 3.11 and the signed standalone
# WebView2 x64 redistributable in .build/tools as documented in README.
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot)
$t=Join-Path $PWD '.build\tools'
$signature=Get-AuthenticodeSignature "$t\WebView2Runtime.exe"
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '^CN=Microsoft Corporation,') {throw 'WebView2 signature check failed'}
if ((Get-Item .build/windows/HaptiDeck.exe).VersionInfo.FileVersion -ne '0.12.0.47') {throw 'Build Windows preview 47 first'}
& "$PSScriptRoot\pri\fetch.ps1"
$hash=(Get-FileHash .build\vst\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3).Hash
if((Get-Content .build\plugin_hash.h) -ne ('#define PLUGIN_SHA256 "'+$hash+'"')) {throw 'Rebuild PRI integration for this VST3'}
& "$t\nsis-3.11\makensis.exe" /INPUTCHARSET UTF8 /V2 windows\install.nsi
if ($LASTEXITCODE) { throw 'Installer build failed' }
Get-FileHash ..\HaptiDeck-0.12.0.47-Windows-x64-Setup.exe | Format-List
