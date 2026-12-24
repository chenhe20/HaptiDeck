# Run after windows/build.sh and windows/vst3/build.ps1 -Installer.
# An explicit -WithPRI requires the separate MSVC integration build.
param([switch]$WithPRI)
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot)
$t=Join-Path $PWD '.build\tools'
$runtime="$t\WebView2Runtime.exe"
if (!(Test-Path $runtime)) {
  curl.exe -fLsS --retry 3 'https://go.microsoft.com/fwlink/p/?LinkId=2124701' -o $runtime
  if ($LASTEXITCODE) {throw 'WebView2 download failed'}
}
$signature=Get-AuthenticodeSignature $runtime
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '^CN=Microsoft Corporation,') {throw 'WebView2 signature check failed'}
if ((Get-Item .build/windows/HaptiDeck.exe).VersionInfo.FileVersion -ne '1.0.0.49') {throw 'Incorrect application version'}
$nsis="$t\nsis-3.11\makensis.exe"
if (!(Test-Path $nsis)) { $nsis="${env:ProgramFiles(x86)}\NSIS\makensis.exe" }
if (!(Test-Path $nsis)) { $nsis=(Get-Command makensis.exe).Source }
$options=@('/INPUTCHARSET','UTF8','/V2')
$suffix=''
if ($WithPRI) {
  & "$PSScriptRoot\pri\fetch.ps1"
  $hash=(Get-FileHash .build\vst\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3).Hash
  if((Get-Content .build\plugin_hash.h) -ne ('#define PLUGIN_SHA256 "'+$hash+'"')) {throw 'Rebuild PRI integration for this VST3'}
  $options+='/DWITH_PRI'
  $suffix='-PRI'
}
& $nsis @options windows\install.nsi
if ($LASTEXITCODE) { throw 'Installer build failed' }
Get-FileHash ".build\HaptiDeck-Windows-x64$suffix.exe" | Format-List
