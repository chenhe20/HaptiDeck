# A disposable hosted runner verifies the actual user installation, without a pad.
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot)
$dir="$env:LOCALAPPDATA\Programs\HaptiDeck"
$registry='HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\HaptiDeck'
if ((Test-Path $dir) -or (Test-Path $registry)) { throw 'Use a clean Windows account' }
$setup=Start-Process '.build\HaptiDeck-Windows-x64.exe' -ArgumentList '/S' -PassThru -Wait
if ($setup.ExitCode) { throw "Installation failed ($($setup.ExitCode))" }
if ((Get-ItemProperty $registry).DisplayVersion -ne '1.0.0') {throw 'Missing uninstall registration'}
$paths=@('HaptiDeck.exe','SDL3.dll','WebView2Loader.dll','Beat.wav','VST3\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3')
foreach ($file in $paths) {
  $src=if ($file.StartsWith('VST3\')) {'.build\vst\'+$file.Substring(5)} else {'.build\windows\'+$file}
  if ((Get-FileHash "$dir\$file").Hash -ne (Get-FileHash $src).Hash) {throw "Incorrect payload for $file"}
}
foreach ($file in @($paths[0], $paths[4])) {
  $binary=[IO.File]::ReadAllBytes("$dir\$file")
  foreach ($encoding in [Text.Encoding]::ASCII,[Text.Encoding]::Unicode) {
    $source=$encoding.GetString($binary)
    if ($source -match '--(?:ui-)?smoke|HAPTIDECK_TEST_HOST|[A-Z]:\\Users\\|/Users/') {throw "Unexpected test or user-specific metadata in $file"}
  }
}
if (Get-ChildItem $dir -Recurse -Include '*.pdb','*.log','*test*.exe','HaptiDeckPRI.exe','*.zip') {throw 'Unexpected files in installation'}
$env:SDL_AUDIO_DRIVER='dummy'
$process=Start-Process "$dir\HaptiDeck.exe" -PassThru
try {
  for ($i=0;$i -lt 60;$i++) {
    $process.Refresh()
    if ($process.HasExited) {throw 'Application exited early'}
    if ($process.MainWindowHandle -and $process.MainWindowTitle -eq 'HaptiDeck') {break}
    Start-Sleep -Milliseconds 500
  }
  Start-Sleep -Seconds 3
  $process.Refresh()
  if ($process.HasExited -or !$process.MainWindowHandle -or !$process.Responding) { throw 'Application window unavailable' }
  $webview=Get-CimInstance Win32_Process -Filter "Name='msedgewebview2.exe' AND ParentProcessId=$($process.Id)"
  if (!$webview) {throw 'WebView2 unavailable'}
} finally {
  if (!$process.HasExited) { $process.Kill($true); $process.WaitForExit() }
}
$remove=Start-Process "$dir\Uninstall.exe" -ArgumentList '/S' -PassThru -Wait
if ($remove.ExitCode -or (Test-Path $registry) -or (Test-Path "$dir\HaptiDeck.exe")) { throw 'Uninstall failed' }
Write-Host 'Install, payload, application launch, WebView2 and uninstall passed.'
