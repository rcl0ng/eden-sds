param([string]$Root='D:\RetroBatLink')
. "$PSScriptRoot\Update-Common.ps1"
. "$PSScriptRoot\Payload\Native-Scripts\Native-Common.ps1"
$Root=[IO.Path]::GetFullPath($Root);$base=Join-Path $Root 'SunshineDualScreen'
Assert-Closed $Root
foreach($file in 'SunshineDualScreen.exe','Common.ps1','Native-LAN.json','TeknoParrot-SDS.json','Native-Scripts\Launch-Arcade.ps1'){
 if(!(Test-Path -LiteralPath (Join-Path $base $file) -PathType Leaf)){throw "This update needs the installed SDS native LAN package: missing $file"}
}
$hashes=Get-Content -LiteralPath "$PSScriptRoot\Payload-Hashes.json" -Raw|ConvertFrom-Json
foreach($row in $hashes){$file=Join-Path $PSScriptRoot $row.path;if((Get-Hash $file) -ne $row.sha256){throw "Update payload damaged: $($row.path)"}}
$hostUpgrade=Test-Path -LiteralPath "$PSScriptRoot\Payload\SunshineDualScreen.exe" -PathType Leaf
if($hostUpgrade){
 $current=Get-Hash "$base\SunshineDualScreen.exe";$next=Get-Hash "$PSScriptRoot\Payload\SunshineDualScreen.exe"
 if($current -notin @('5BD4018DAAA9BB24664C8AB8CF3E92F0C587E51117559955DBE0E1B9839B57F7',$next)){throw "Display recovery update requires the working Fresh Session Roles host. Installed SHA256: $current. No files changed."}
}
$changes=New-Object 'Collections.Generic.List[object]'
foreach($file in Get-ChildItem -LiteralPath "$PSScriptRoot\Payload" -File -Recurse){
 $relative=$file.FullName.Substring((Join-Path $PSScriptRoot 'Payload').Length).TrimStart('\')
 Add-Change $changes ('SunshineDualScreen\'+$relative) ([IO.File]::ReadAllBytes($file.FullName))
}
$native=Get-Content -LiteralPath "$base\Native-LAN.json" -Raw|ConvertFrom-Json
$core=Get-Content -LiteralPath "$base\TeknoParrot-SDS.json" -Raw|ConvertFrom-Json
$ids=@{};$count=0
foreach($group in @(@{rows=$native;mode='native'},@{rows=$core;mode='core'})){
 foreach($g in $group.rows){
  [string]$id=$g.id;if($id -notmatch '^[A-Za-z0-9_-]+$' -or $ids.ContainsKey($id)){throw 'Invalid or duplicate installed arcade manifest ID'};$ids[$id]=$true
  foreach($seat in 1,2){
   $relative="emulators\SDS-TEKNOPARROT-P$seat\UserProfiles\$id.xml";$path=Join-Path $Root $relative
   [xml]$xml=Get-Content -LiteralPath $path -Raw -Encoding UTF8
   $gameNode=$xml.SelectSingleNode('/GameProfile/GamePath');if(!$gameNode -or [string]::IsNullOrWhiteSpace($gameNode.InnerText)){throw "Missing XML executable path: $path"}
   Set-ArcadeProfilePath $xml $gameNode.InnerText
   Set-ArcadeFullscreen $xml
   $index=if($group.mode -eq 'native'){0}else{$seat-1}
   $bindings=$xml.SelectNodes('//XInputButton/XInputIndex');if(!$bindings.Count){throw "No XInput bindings in $path"}
   foreach($node in $bindings){$node.InnerText=[string]$index}
   $memory=New-Object IO.MemoryStream;$xml.Save($memory);Add-Change $changes $relative ($memory.ToArray());$memory.Dispose();$count++
  }
 }
}
if($native.Count -ne 18 -or $core.Count -ne 17){throw "Expected your installed 18 native + 17 core arcade entries; found $($native.Count) + $($core.Count). No files changed."}
foreach($seat in 1,2){
 $relative="emulators\SDS-DC-P$seat\emu.cfg";$path=Join-Path $Root $relative
 if(!(Test-Path -LiteralPath "$Root\emulators\SDS-DC-P$seat\flycast.exe" -PathType Leaf)){throw "Missing P$seat Flycast executable"}
 if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing $path"}
 # Prepare the INI in scratch; leave the installed file alone until verified backup.
 $temp=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Flycast-'+[guid]::NewGuid()+'.cfg')
 try{Copy-Item -LiteralPath $path -Destination $temp;Set-FlycastSeatConfig $temp;Add-Change $changes $relative ([IO.File]::ReadAllBytes($temp))}finally{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
}
$hostHash=Get-Hash "$base\SunshineDualScreen.exe"
$backup=Commit-Changes $Root $changes
if(!$hostUpgrade -and (Get-Hash "$base\SunshineDualScreen.exe") -ne $hostHash){throw 'Host changed unexpectedly during update'}
Write-Host "Installed XML launch update: $count player profiles; private UI instances; borderless fullscreen; Flycast private pads; logging."
Write-Host "Verified rollback: $backup"
Write-Host 'Start SDS normally. Test Sonic racing, then Manx TT, then Flycast. Then test switching HDMI away and back; display recovery is new and needs your hardware test.'
Write-Host 'Resume, starter roles, pairings, game data, saves, collections, drivers and regular RetroBat were retained. HDMI monitor/dongle duplication is preserved.'
