param([Parameter(Mandatory=$true)][string]$WdkRoot)
$ErrorActionPreference='Stop'
$wdk=(Resolve-Path -LiteralPath $WdkRoot).Path
$verify="$wdk\tools\10.0.26100.0\x64\infverif.exe"
$catalog="$wdk\bin\10.0.26100.0\x86\Inf2Cat.exe"
$root=Split-Path (Split-Path $PSScriptRoot)
$dest=Join-Path $root ('.build\APO-Dev-'+[guid]::NewGuid().ToString('N'))
. "$PSScriptRoot\profiles.ps1"
& "$PSScriptRoot\test-profiles.ps1"
$profiles=@(Read-DeckProfiles)
New-Item -ItemType Directory "$dest\effect","$dest\lab"|Out-Null
Copy-Item "$root\.build\HaptiDeckAPO.dll","$PSScriptRoot\HaptiDeckAPO.inf" "$dest\effect"
foreach($p in $profiles){
  $folder=New-Item -ItemType Directory -Path "$dest\$($p.name)"
  New-DeckExtension $p | Set-Content -Encoding unicode -NoNewline -Path "$folder\HaptiDeck$($p.name).inf"
}
Copy-Item "$root\.build\outputs.exe","$PSScriptRoot\profiles.json","$PSScriptRoot\profiles.ps1","$PSScriptRoot\extension.inf.in","$PSScriptRoot\inventory.ps1" "$dest\lab"
Copy-Item "$root\.build\HaptiDeckAPO.dll","$root\.build\apo-check.exe" "$dest\lab"
Copy-Item "$PSScriptRoot\README.md","$root\LICENSE" $dest
& "$dest\lab\apo-check.exe" | Tee-Object -FilePath "$dest\lab\result.txt"
if($LASTEXITCODE){throw 'APO reference test failed'}
foreach($name in (@('effect')+$profiles.name)){
  $inf=(Get-ChildItem "$dest\$name\*.inf").FullName
  foreach($mode in '/h','/w'){
    & $verify $mode $inf
    if($LASTEXITCODE){throw "InfVerif $mode $name failed"}
  }
  & $catalog "/driver:$dest\$name" /os:10_CO_X64,10_NI_X64,10_GE_X64 /uselocaltime
  if($LASTEXITCODE){throw "$name catalog failed"}
}
Compress-Archive -Path "$dest\*" -DestinationPath "$root\..\HaptiDeck-APO-31-UNSIGNED-dev.zip" -Force
Write-Output "Unsigned lab artifacts at $dest"
