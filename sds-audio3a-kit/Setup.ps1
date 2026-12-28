param([switch]$Undo)
$ErrorActionPreference='Stop'
$root='D:\RetroBatLink';$base="$root\SunshineDualScreen";$es="$root\emulationstation\.emulationstation";$backups="$root\SDS-backups"
if(Get-Process SunshineDualScreen,emulationstation,Gearboy,Gearlynx,Gearsystem,TeknoParrotUi,TeknoModel1,TeknoModel2,TeknoVUnit,TeknoZeus,TeknoVegas -ErrorAction SilentlyContinue){throw 'Exit SDS from its tray, RetroBat and the test emulators before applying or undoing this update.'}
function Copy-Verified($from,$to){Copy-Item -LiteralPath $from -Destination $to -Force;if((Get-FileHash -LiteralPath $from).Hash -ne (Get-FileHash -LiteralPath $to).Hash){throw "Copy verification failed: $to"}}
function Restore($b){$saved=Get-Content "$b\state.json" -Raw -Encoding UTF8|ConvertFrom-Json;foreach($f in $saved){if($f.existed){Copy-Verified "$b\$($f.backup)" $f.path}elseif(Test-Path -LiteralPath $f.path){Remove-Item -LiteralPath $f.path -Force}}}
if($Undo){
 $b=Get-ChildItem $backups -Directory -Filter 'SDS-Audio3a-*'|Where-Object {(Test-Path "$($_.FullName)\installed.txt") -and !(Test-Path "$($_.FullName)\restored.txt")}|Sort-Object Name -Descending|Select-Object -First 1
 if(!$b){throw 'No completed Audio3 snapshot found.'}
 Restore $b.FullName;'restored'|Set-Content "$($b.FullName)\restored.txt";Write-Host 'Previous host and TeknoParrot frontend files restored.';return
}
$expected=Get-Content "$PSScriptRoot\payload\hashes.json" -Raw -Encoding UTF8|ConvertFrom-Json
foreach($f in $expected.PSObject.Properties){if(!(Test-Path -LiteralPath "$PSScriptRoot\$($f.Name)") -or (Get-FileHash -LiteralPath "$PSScriptRoot\$($f.Name)").Hash -ne $f.Value){throw "Update payload mismatch: $($f.Name)"}}
$hostFile="$base\SunshineDualScreen.exe"
$accepted=@(Get-Content "$PSScriptRoot\payload\previous-host-hashes.txt")
if(!(Test-Path $hostFile) -or (Get-FileHash $hostFile).Hash -notin $accepted){throw 'Installed host differs from the verified Stability 024 baseline. No files changed. Send Collect-Audio.bat output before replacing it.'}
 . "$PSScriptRoot\ExitShortcut.ps1"
$shortcutPlans=@(Get-SDSExitShortcutPlans $base)
$targets=@($hostFile,"$base\Collect-Audio3.ps1")+@($shortcutPlans|Where-Object changed|ForEach-Object {$_.path})
$tp=Test-Path "$base\TeknoParrot-SDS.json"
$entries=@();$missing=@();$profilePlans=@();$systems=$null;$override=$null
if($tp){
 if(!(Test-Path "$base\Launch-teknoparrot.ps1")){throw 'Missing installed TeknoParrot SDS launcher.'}
 [xml]$systems=Get-Content "$es\es_systems.cfg" -Raw
 $source=$systems.SelectSingleNode("/systemList/system[name='teknoparrot']")
 if(!$source){throw 'Missing TeknoParrot base definition.'}
 $overridePath="$es\es_systems_teknoparrot.cfg"
 if(Test-Path $overridePath){[xml]$override=Get-Content $overridePath -Raw}else{$override=New-Object Xml.XmlDocument;[void]$override.AppendChild($override.CreateElement('systemList'))}
 $node=$override.SelectSingleNode("/systemList/system[name='teknoparrot']")
 if(!$node){$node=$override.ImportNode($source,$true);[void]$override.DocumentElement.AppendChild($node)}
 foreach($n in @($source,$node)){
  foreach($key in 'path','extension','command'){
   $e=$n.SelectSingleNode($key);if(!$e){$e=$n.OwnerDocument.CreateElement($key);[void]$n.AppendChild($e)}
   $e.InnerText=switch($key){
    'path'{"$root\roms\teknoparrot-sds"}
    'extension'{'.sdsarcade'}
    'command'{'"D:\RetroBatLink\SunshineDualScreen\SDS-Hidden.exe" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "D:\RetroBatLink\SunshineDualScreen\Launch-teknoparrot.ps1" -Rom %ROM%'}
   }
  }
 }
 $manifest=Get-Content "$base\TeknoParrot-SDS.json" -Raw -Encoding UTF8|ConvertFrom-Json
 $known=@(Get-Content "$PSScriptRoot\payload\arcade-ids.txt")
 foreach($g in $manifest){
  if($g.id -notin $known){continue}
  $path="$root\roms\teknoparrot-sds\$($g.id).sdsarcade"
  if(!(Test-Path -LiteralPath $g.gamePath -PathType Leaf)){$missing+=$g.gamePath;continue}
  if((Test-Path -LiteralPath $path) -and [IO.File]::ReadAllText($path).Trim() -ne $g.id){throw "SDS entry content changed: $path. No files changed."}
  foreach($n in 1,2){
   $template="$PSScriptRoot\Profiles\P$n\UserProfiles\$($g.id).xml"
   [xml]$profile=Get-Content -LiteralPath $template -Raw -Encoding UTF8
   if([string]$profile.GameProfile.ProfileName -ne $g.id -or [string]$profile.GameProfile.EmulatorType -ne $g.core){throw "Profile identity mismatch: $template"}
   $destination="$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\$($g.id).xml"
   if(!(Test-Path -LiteralPath (Split-Path $destination -Parent) -PathType Container)){throw "Missing installed profile directory: $destination"}
   if(Test-Path -LiteralPath $destination){
    [xml]$existing=Get-Content -LiteralPath $destination -Raw -Encoding UTF8
    $second=[string]$existing.GameProfile.GamePath2
    if($second){$secondNode=$profile.GameProfile.SelectSingleNode('GamePath2');if(!$secondNode){throw "Unexpected secondary path schema: $destination"};$secondNode.InnerText=$second}
   }
   $profile.GameProfile.GamePath=[string]$g.gamePath
   foreach($index in $profile.SelectNodes('//XInputButton/XInputIndex')){if([int]$index.InnerText -ne ($n-1)){throw "Profile controller mismatch: $destination"}}
   $profilePlans+=@{doc=$profile;path=$destination;id=$g.id;seat=$n}
   $targets+=$destination
  }
  $targets+=$path
  $entries+=$path.Replace('\','/')
 }
 if(!$entries.Count){
  $tp=$false
  Write-Warning 'No accessible arcade paths matched. Installing host audio/shortcuts; arcade files will be retained. See Missing-arcade-paths.txt in the backup.'
 }else{$targets+=@("$es\es_systems.cfg",$overridePath,"$es\collections\custom-teknoparrot.cfg")}
}
$b=Join-Path $backups ('SDS-Audio3a-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
[void][IO.Directory]::CreateDirectory($b);$state=@()
foreach($path in $targets){$exists=Test-Path -LiteralPath $path;$name='file-'+$state.Count;if($exists){Copy-Verified $path "$b\$name"};$state+=@{path=$path;backup=$name;existed=[bool]$exists}}
$state|ConvertTo-Json -Depth 4|Set-Content "$b\state.json" -Encoding UTF8
try{
 Copy-Verified "$PSScriptRoot\payload\SunshineDualScreen.exe" $hostFile
 Copy-Verified "$PSScriptRoot\Collect-Audio3.ps1" "$base\Collect-Audio3.ps1"
 foreach($p in $shortcutPlans){
  if($p.changed){[IO.File]::WriteAllText($p.path,$p.text,[Text.UTF8Encoding]::new($true))}
  Write-Host "100 ms Select+Start / 25 ms polling: $([IO.Path]::GetFileName($p.path))"
 }
 if($tp){
  [void][IO.Directory]::CreateDirectory("$root\roms\teknoparrot-sds")
  [void][IO.Directory]::CreateDirectory("$es\collections")
  foreach($p in $profilePlans){
   $p.doc.Save($p.path)
   $save="$root\saves\SDS-TeknoParrot\P$($p.seat)\$($p.id)"
   [void][IO.Directory]::CreateDirectory($save)
  }
  foreach($entry in $entries){[IO.File]::WriteAllText($entry,[IO.Path]::GetFileNameWithoutExtension($entry),[Text.UTF8Encoding]::new($false))}
  $systems.Save("$es\es_systems.cfg");$override.Save($overridePath)
  [IO.File]::WriteAllLines("$es\collections\custom-teknoparrot.cfg",[string[]]$entries,[Text.UTF8Encoding]::new($false))
  [xml]$check=Get-Content $overridePath -Raw
  if($check.SelectSingleNode("/systemList/system[name='teknoparrot']/extension").InnerText -ne '.sdsarcade'){throw 'TeknoParrot override validation failed.'}
  Write-Host "TeknoParrot: $($entries.Count) linked-cabinet entries indexed; paired input/network/widescreen profiles installed."
 }
 $missing|Set-Content "$b\Missing-arcade-paths.txt"
 'installed'|Set-Content "$b\installed.txt"
 Write-Host "Installed host audio-route update. Verified rollback: $b"
 Write-Host 'Start SDS normally. Test Tetris DX for 20 seconds on both handhelds; exit with Select+Start, then run Collect-Audio.bat.'
 Write-Host 'Arcade profiles updated; handheld binaries/settings, saves and Resume scripts retained.'
}catch{Restore $b;throw}
