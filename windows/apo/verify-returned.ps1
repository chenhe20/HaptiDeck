# Run against the extracted effect/ and <profile>/ folders from Partner Center.
# Catalog membership is necessary, not sufficient for WHCP or protected playback.
param(
  [Parameter(Mandatory=$true)][string]$PackageRoot,
  [Parameter(Mandatory=$true)][string[]]$Profile,
  [Parameter(Mandatory=$true)][string]$SignTool
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\profiles.ps1"
$profiles=@(Read-DeckProfiles)
$SignTool=(Resolve-Path -LiteralPath $SignTool).Path
$root=(Resolve-Path -LiteralPath $PackageRoot).Path
$files=@{effect='HaptiDeckAPO'}
foreach($name in $Profile){
  if($name -notin $profiles.name){throw "Unrecognized profile $name"}
  $files[$name]="HaptiDeck$name"
}
$failed=@()
foreach($folder in $files.Keys){
  $stem=$files[$folder]
  $path=Join-Path $root $folder
  $cat=(Get-Item -LiteralPath "$path\$stem.cat").FullName
  $inf=(Get-Item -LiteralPath "$path\$stem.inf").FullName
  $expected=if($folder -eq 'effect'){Get-Content "$PSScriptRoot\HaptiDeckAPO.inf" -Raw}
            else{New-DeckExtension ($profiles | Where-Object name -eq $folder)}
  if((Get-Content $inf -Raw).Trim() -cne $expected.Trim()){throw "Unexpected INF $inf"}
  $sig=Get-AuthenticodeSignature -LiteralPath $cat
  if($sig.Status -ne 'Valid' -or
     $sig.SignerCertificate.GetNameInfo('SimpleName',$false) -ne 'Microsoft Windows Hardware Compatibility Publisher'){
    $failed+="$stem.cat ($($sig.Status), check publisher)"
  }
  $members=@($inf)
  if($folder -eq 'effect'){$members+=(Get-Item -LiteralPath "$path\$stem.dll").FullName}
  foreach($member in $members){
    & $SignTool verify /kp /c $cat $member
    if($LASTEXITCODE){$failed+=[IO.Path]::GetFileName($member)}
  }
}
if($failed.Count){throw "Signature or catalog membership failed for $($failed -join ', ')"}
Write-Output 'Catalog checks passed. Confirm WHCP submission results and run endpoint tests before release.'
