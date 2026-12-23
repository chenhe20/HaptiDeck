# Offline authoring only. Never generate a new INF at install time.
function Read-DeckProfiles {
  $seen=@{}
  foreach($p in (Get-Content "$PSScriptRoot\profiles.json" -Raw | ConvertFrom-Json)){
    if($p.name -notmatch '^[A-Z0-9]+$' -or $p.extension -notmatch '^[0-9a-f-]{36}$' -or
       $p.hardware -notmatch '^(USB|HDAUDIO|BTHENUM|INTELAUDIO)\\[a-z0-9_&{}-]+$' -or
       $p.driver -notmatch '^\d+\.\d+\.\d+\.\d+$' -or !$p.interfaces.Count -or
       $p.pin -notmatch '^\{[0-9a-f-]{36}\}$'){throw "Invalid profile $($p.name)"}
    foreach($id in $p.name,$p.hardware,([guid]$p.extension).ToString()){
      if($seen[$id]){throw "Duplicate profile $id"}
      $seen[$id]=$true
    }
    foreach($ref in $p.interfaces){
      if($ref -notmatch '^[a-z0-9_.-]{1,80}$'){throw "Invalid interface $ref"}
    }
    if($p.effects -notin 'empty','inbox','free-efx' -and
       ($p.effects -notmatch '^\{[0-9a-f-]{36}\}$' -or [guid]$p.effects -eq [guid]::Empty)){
      throw "Unknown effects layout $($p.name)"
    }
    if([guid]$p.pin -eq [guid]::Empty){throw 'Explicit pin required'}
    $p
  }
}

function New-DeckExtension($Profile) {
  $p=$Profile
  $template=Get-Content -Raw "$PSScriptRoot\extension.inf.in"
  $bindings=foreach($ref in $p.interfaces){"AddInterface=%Audio%,$ref,Speaker"}
  $fx='HKR,FX\0,"{D04E05A6-594B-4FB6-A80D-01AF5EED7D1D},'
  # NOCLOBBER on each added value. Never write MSFX, SFX or MFX.
  $registration=if($p.effects -in 'empty','inbox','free-efx'){
    if($p.effects -ne 'free-efx'){
      $fx+'0",0x00000002,"'+$p.pin+'"'
    }
    $fx+'7",0x00000002,%Id%'
    'HKR,FX\0,"{D3993A3F-99C2-4402-B5EC-A92A0367664B},7",0x00010002,"{C18E2F7E-933D-4965-B7D1-1EEF228D2AF3}"'
  }else{
    # Lab only. Existing single EFX and mode values remain untouched. Verify
    # composite selection and the OEM effect's behavior before release.
    $fx+'15",0x00010002,"'+$p.effects+'",%Id%'
  }
  $template.Replace('@EXTENSION@',$p.extension).Replace('@NAME@',$p.name).
    Replace('@HARDWARE@',$p.hardware).Replace('@INTERFACES@',($bindings -join [Environment]::NewLine)).
    Replace('@REGISTRATION@',($registration -join [Environment]::NewLine)) -replace '\r?\n',"`r`n"
}

function Find-DeckProfile($OutputInfo,$Profiles) {
  if($OutputInfo.Format -ne 'float32' -or $OutputInfo.SystemFX -ne 'allowed' -or [int]$OutputInfo.Channels -notin (1..8) -or
     [int]$OutputInfo.Rate -lt 16000 -or [int]$OutputInfo.Rate -gt 192000){return}
  foreach($p in $Profiles){
    if($p.hardware -eq $OutputInfo.HardwareId -and $p.driver -eq $OutputInfo.Driver -and
       $p.interfaces -contains $OutputInfo.Interface -and $p.pin -eq $OutputInfo.Pin -and
       $p.effects -eq $OutputInfo.Effects){return $p.name}
  }
}
