$ErrorActionPreference='Stop'
. "$PSScriptRoot\profiles.ps1"
$profiles=@(Read-DeckProfiles)
$count=0
foreach($p in $profiles){
  $inf=New-DeckExtension $p
  if($inf.Contains('@') -or !$inf.Contains("Render,$($p.hardware)") -or
     $inf -match 'MSFX|DelReg|DelService|CopyFiles'){throw "Invalid binding $($p.name)"}
  if($p.effects.StartsWith('{') -and
     !$inf.Contains('15",0x00010002,"'+$p.effects+'",%Id%')){throw 'Missing OEM effect'}
  foreach($ref in $p.interfaces){
    if(!$inf.Contains("AddInterface=%Audio%,$ref,Speaker")){throw "No binding for $ref"}
    $row=[pscustomobject]@{
      HardwareId=$p.hardware; Driver=$p.driver; Interface=$ref.ToLowerInvariant()
      Pin=$p.pin; Channels=2; Rate=48000; Effects=$p.effects; SystemFX='allowed'; Format='float32'
    }
    if((Find-DeckProfile $row $profiles) -ne $p.name){throw "No candidate for $ref"}
    ++$count
    $changes=@{HardwareId='USB\UNKNOWN';Driver='0.0.0.0';Interface='Capture';Pin='unknown'
               Channels=16;Rate=8000;Effects='occupied';SystemFX='off';Format='review'}
    foreach($key in $changes.Keys){
      $other=$row.PSObject.Copy()
      $other.$key=$changes[$key]
      if(Find-DeckProfile $other $profiles){throw "False positive on $ref after changing $key"}
      ++$count
    }
  }
}
Write-Output "$count profile checks passed"
