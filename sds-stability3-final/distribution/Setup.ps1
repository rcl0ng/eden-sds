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
 if($current -notin @('5555074E5EB95EF28A7EDD9DFFE64F74D71EDE13D4622D2053FA4460EA3BEDBA',$next)){throw "This update requires your verified Test2 display-recovery host. Installed SHA256: $current. No files changed."}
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
   $index=0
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
foreach($seat in 1,2){
 $relative="emulators\SDS-X360-P$seat\xenia-canary-netplay.config.toml";$path=Join-Path $Root $relative
 if(!(Test-Path -LiteralPath "$Root\emulators\SDS-X360-P$seat\xenia_canary_netplay.exe" -PathType Leaf)){throw "Missing P$seat Xenia netplay executable"}
 if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing Xenia config: $path"}
 $text=[IO.File]::ReadAllText($path);$text=Set-IniValues $text 'HID' @{hid='"xinput"'}
 Add-Change $changes $relative (Text-Bytes $text)
}
# Widescreen changes are limited to installed portable SDS copies.
$wideReport=New-Object 'Collections.Generic.List[string]'
foreach($seat in 1,2){
 $relative="emulators\SDS-PS1-P$seat\settings.ini";$path=Join-Path $Root $relative
 if(Test-Path -LiteralPath $path -PathType Leaf){
  $text=[IO.File]::ReadAllText($path);$text=Set-IniValues $text 'GPU' @{WidescreenHack='true'};$text=Set-IniValues $text 'Display' @{AspectRatio='16:9'}
  Add-Change $changes $relative (Text-Bytes $text);[void]$wideReport.Add("PS1 P${seat}: geometry widescreen enabled; existing game overrides and SIO link settings retained.")
 }
 $relative="emulators\SDS-PS2-P$seat\inis\PCSX2.ini";$path=Join-Path $Root $relative
 if(Test-Path -LiteralPath $path -PathType Leaf){
  $text=[IO.File]::ReadAllText($path);$text=Set-IniValues $text 'EmuCore' @{EnableWideScreenPatches='true'}
  Add-Change $changes $relative (Text-Bytes $text);[void]$wideReport.Add("PS2 P${seat}: built-in matching widescreen patches enabled; aspect/network/input settings retained. Games without a matching patch are not guaranteed widescreen.")
 }
}
$originalGC="$base\Launch-gamecube.ps1";$savedGC="$base\Launch-gamecube.Before-Stability3.ps1"
if(Test-Path -LiteralPath $originalGC -PathType Leaf){
 if([IO.File]::ReadAllText($originalGC) -match 'SDS-STABILITY3-GC'){
  if(!(Test-Path -LiteralPath $savedGC -PathType Leaf)){throw 'Missing original GameCube launcher; refusing recursive wrapper'}
 }else{Add-Change $changes 'SunshineDualScreen\Launch-gamecube.Before-Stability3.ps1' ([IO.File]::ReadAllBytes($originalGC))}
 [void]$wideReport.Add('GC: temporary USA game-ID-specific Gecko widescreen profiles for GTEE01 and GKYE01; original settings restored after exit; Both Double Dash entries retain their existing settings.')
}else{throw 'Missing current GameCube launcher; no files changed'}
[void]$wideReport.Add('Dreamcast: built-in game-specific widescreen hacks enabled; generic geometry expansion disabled to avoid stacking hacks. Games without a matching built-in profile keep their existing aspect behavior.')
Add-Change $changes 'SunshineDualScreen\config\widescreen-status.txt' (Text-Bytes ($wideReport -join "`r`n"))

$hostHash=Get-Hash "$base\SunshineDualScreen.exe"
$backup=Commit-Changes $Root $changes
if(!$hostUpgrade -and (Get-Hash "$base\SunshineDualScreen.exe") -ne $hostHash){throw 'Host changed unexpectedly during update'}
Write-Host "Installed Stability3: $count player profiles; private UI instances; borderless fullscreen; private Xenia/core inputs, exit handoff, copy progress and crash capture."
Write-Host "Verified rollback: $backup"
Write-Host 'Start SDS normally. Test Xenia, Manx TT and Sonic; after each exit check RetroBat controls without reconnecting. Flycast link remains untested; DuckStation controls/link are confirmed.'
Write-Host 'Resume, starter roles, pairings, game data, saves, collections, drivers and regular RetroBat were retained. HDMI monitor/dongle duplication is preserved.'
