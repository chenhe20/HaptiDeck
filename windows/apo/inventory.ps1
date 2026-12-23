# Read-only diagnostics, no elevation required. A match is a lab candidate only.
param([string]$Probe="$PSScriptRoot\outputs.exe")
$ErrorActionPreference='Stop'
. "$PSScriptRoot\profiles.ps1"
$profiles=@(Read-DeckProfiles)
$rows=& $Probe
if($LASTEXITCODE){throw "Endpoint discovery failed ($LASTEXITCODE)"}
$rows | ConvertFrom-Csv -Delimiter ([char]9) | ForEach-Object {
  $candidate=Find-DeckProfile $_ $profiles
  if(!$candidate){$candidate='Review'}
  $_ | Add-Member -NotePropertyName LabCandidate -NotePropertyValue $candidate -PassThru
}
