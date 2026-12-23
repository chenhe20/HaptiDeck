# Separate upstream distribution, including the build sources and JUCE revision.
$ErrorActionPreference='Stop'
$cache=Join-Path (Split-Path (Split-Path $PSScriptRoot)) '.build\PRI-release'
New-Item -ItemType Directory -Force -Path $cache | Out-Null
function Get-VerifiedPRIFile($name,$url,$sha) {
  $path=Join-Path $cache $name
  if(!(Test-Path -LiteralPath $path)) {
    curl.exe --fail --location --silent --show-error --retry 3 --proto '=https' --proto-redir '=https' -o "$path.download" $url
    if($LASTEXITCODE -or (Get-FileHash "$path.download").Hash -ne $sha){throw "Download or hash failed for $name"}
    Move-Item -LiteralPath "$path.download" -Destination $path
  }
  if((Get-FileHash -LiteralPath $path).Hash -ne $sha){throw "Unexpected PRI artifact $name"}
}
Get-VerifiedPRIFile 'PRISystemRack-Setup-1.0.1.exe' 'https://github.com/pritezza/PRISystemRack/releases/download/v1.0.1/PRISystemRack-Setup-1.0.1.exe' '99a8bf90722ee206cfe5450e548331e561e767973d41e6ce87843e6f2ee44301'
Get-VerifiedPRIFile 'source.zip' 'https://codeload.github.com/pritezza/PRISystemRack/zip/refs/tags/v1.0.1' '32EF0AA5004975D038A25592927FAD185D6CC1EB791102F70287350E1779B789'
Get-VerifiedPRIFile 'JUCE.zip' 'https://codeload.github.com/juce-framework/JUCE/zip/ea77444750de45e036e0279bb0291144bf8e3688' '209D628457F1A1F8129F3A1E88EA99B6384F41157D6E06D32D9C802C1ED08AD4'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z=[IO.Compression.ZipFile]::OpenRead("$cache\source.zip")
try {
  [IO.Compression.ZipFileExtensions]::ExtractToFile($z.GetEntry('PRISystemRack-1.0.1/LICENSE'),"$cache\AGPL-3.0.txt",$true)
} finally { $z.Dispose() }
