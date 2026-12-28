param([switch]$Undo,[string]$Root='D:\RetroBatLink',[switch]$Fixture)
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\');$base=Join-Path $Root 'SunshineDualScreen';$es=Join-Path $Root 'emulationstation\.emulationstation';$backups=Join-Path $Root 'SDS-backups'
if(!$Fixture){
 $busy=@(Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($Root+'\',[StringComparison]::OrdinalIgnoreCase) -and ($_.Name -match '^(SunshineDualScreen|emulationstation|TeknoParrotUi|SDS-NativeRunner|ElfLdr2|OpenParrotLoader|OpenParrotLoader64|TeknoModel1|TeknoModel2|TeknoVUnit|TeknoZeus|TeknoVegas)\.exe$' -or $_.ExecutablePath -like ($Root+'\emulators\SDS-TEKNOPARROT-P?\*'))})
 if($busy.Count){throw 'Exit SDS from its tray, RetroBat Link and both TeknoParrot players before installing or undoing. No processes will be terminated.'}
 if(Test-Path "$base\config\game.lock"){
  try{$check=[IO.File]::Open("$base\config\game.lock",'Open','ReadWrite','None');$check.Dispose()}catch{throw 'An SDS game launcher is still active. Exit the game first.'}
 }
}
function Copy-Verified([string]$From,[string]$To){
 [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To));Copy-Item -LiteralPath $From -Destination $To -Force
 if((Get-FileHash -LiteralPath $From).Hash -ne (Get-FileHash -LiteralPath $To).Hash){throw "Backup/copy verification failed: $To"}
}
function Restore-Snapshot([string]$Folder){
 $state=Get-Content -LiteralPath "$Folder\state.json" -Raw|ConvertFrom-Json
 foreach($item in $state){
  if($item.existed){Copy-Verified "$Folder\$($item.backup)" $item.path}
  elseif(Test-Path -LiteralPath $item.path -PathType Leaf){Remove-Item -LiteralPath $item.path -Force}
 }
}
if($Undo){
 $old=Get-ChildItem -LiteralPath $backups -Directory -Filter 'NativeLAN-*'|Where-Object {(Test-Path "$($_.FullName)\installed.txt") -and !(Test-Path "$($_.FullName)\restored.txt")}|Sort-Object Name -Descending|Select-Object -First 1
 if(!$old){throw 'No completed native LAN installation snapshot is available.'}
 Restore-Snapshot $old.FullName;'restored'|Set-Content "$($old.FullName)\restored.txt"
 Write-Host 'Previous host, XMLs, launchers and collection restored. Independent Games folders retained for saves.';return
}
if(!(Test-Path -LiteralPath "$base\Common.ps1") -or !(Test-Path -LiteralPath "$base\Launch-teknoparrot.ps1") -or !(Test-Path -LiteralPath "$base\SDS-Hidden.exe")){throw 'Install the existing SDS / TeknoParrot setup first. This update keeps the established core launcher.'}
$hashes=Get-Content "$PSScriptRoot\payload\hashes.json" -Raw|ConvertFrom-Json
foreach($property in $hashes.PSObject.Properties){
 $path=Join-Path $PSScriptRoot $property.Name
 if(!(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FileHash -LiteralPath $path).Hash -ne $property.Value){throw "Payload integrity check failed: $($property.Name)"}
}
$hostFile=Join-Path $base 'SunshineDualScreen.exe';$accepted=Get-Content "$PSScriptRoot\payload\accepted-hosts.txt"
if(!(Test-Path -LiteralPath $hostFile) -or (Get-FileHash -LiteralPath $hostFile).Hash -notin $accepted){throw 'The installed SDS host is not one of the verified Audio3 / Stability024 builds. No files changed. Send its version/logs before replacing it.'}
foreach($seat in 1,2){if(!(Test-Path -LiteralPath "$Root\emulators\SDS-TEKNOPARROT-P$seat\TeknoParrotUi.exe")){throw "Missing P$seat TeknoParrotUi.exe. Finish copying your working D:\RetroBat\emulators\teknoparrot installation into that SDS player folder first."}}
$native=Get-Content "$PSScriptRoot\Native-LAN.json" -Raw|ConvertFrom-Json
$core=Get-Content "$base\TeknoParrot-SDS.json" -Raw|ConvertFrom-Json
$coreIds=@(Get-Content "$PSScriptRoot\Core-IDs.txt")
$ready=@();$unresolved=@();$plans=@();$targets=@();$entries=@();$coreKeep=@()
foreach($game in $core){
 if($game.id -in $coreIds -and (Test-Path -LiteralPath $game.gamePath -PathType Leaf)){$coreKeep+=,$game.id;$entries+=Join-Path $Root "roms\teknoparrot-sds\$($game.id).sdsarcade"}
}
foreach($game in $native){
 $source=[string]$game.sourceGamePath
 if($game.id -eq 'Daytona3NSE' -and ([string]::IsNullOrWhiteSpace($source) -or !(Test-Path -LiteralPath $source -PathType Leaf))){
  $folder='D:\Game Library\Large Roms\Arcade (TeknoParrot)\Daytona3.game'
  if(Test-Path -LiteralPath $folder -PathType Container){
   $matches=@(Get-ChildItem -LiteralPath $folder -Recurse -File -Filter 'Daytona.exe')
   if($matches.Count -eq 1){$source=$matches[0].FullName}
  }
 }
 if([string]::IsNullOrWhiteSpace($source) -or !(Test-Path -LiteralPath $source -PathType Leaf)){$unresolved+=,$game;continue}
 $game.sourceGamePath=$source;$ready+=,$game
 $entries+=Join-Path $Root "roms\teknoparrot-sds\$($game.id).sdsnative"
}
if(!$ready.Count){throw 'None of the 18 native game executables can be found. No files changed. Check the original game-library paths.'}
foreach($seat in 1,2){
 $profiles=Join-Path $Root "emulators\SDS-TEKNOPARROT-P$seat\UserProfiles"
 if((Test-Path -LiteralPath $profiles) -and ((Get-Item -LiteralPath $profiles -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Player profile folder is a junction/symlink. Keep a separate real UserProfiles folder before updating: $profiles"}
 $allExisting=@(Get-ChildItem -LiteralPath $profiles -Recurse -File -ErrorAction SilentlyContinue)
 foreach($file in $allExisting){$targets+=$file.FullName}
 foreach($game in $ready){
  [xml]$xml=Get-Content -LiteralPath "$PSScriptRoot\Profiles\P$seat\UserProfiles\$($game.id).xml" -Raw
  $xml.GameProfile.GamePath=$game.sourceGamePath
  $destination=Join-Path $profiles "$($game.id).xml"
  # Retain configured secondary images/CHDs from each installed player profile.
  if(Test-Path -LiteralPath $destination){
   [xml]$existing=Get-Content -LiteralPath $destination -Raw
   $secondary=$existing.GameProfile.SelectSingleNode('GamePath2')
   if($secondary -and $secondary.InnerText){$node=$xml.GameProfile.SelectSingleNode('GamePath2');if(!$node){$node=$xml.CreateElement('GamePath2');[void]$xml.GameProfile.AppendChild($node)};$node.InnerText=$secondary.InnerText}
  }
  $plans+=@{path=$destination;doc=$xml};$targets+=$destination
 }
}
$scriptDest=Join-Path $base 'Native-Scripts'
foreach($file in Get-ChildItem "$PSScriptRoot\Scripts" -File){$targets+=Join-Path $scriptDest $file.Name}
$tools=Join-Path $base 'Native-LAN'
foreach($file in Get-ChildItem "$PSScriptRoot\payload\Native-LAN" -File){$targets+=Join-Path $tools $file.Name}
$targets+=@($hostFile,"$base\Native-LAN.json","$base\Native-LAN-Staged.json","$es\es_systems.cfg","$es\es_systems_teknoparrot.cfg","$es\collections\custom-teknoparrot.cfg")
$targets+=$entries
$targets+=Join-Path $Root 'roms\teknoparrot-sds\gamelist.xml'
[xml]$systems=Get-Content "$es\es_systems.cfg" -Raw
$node=$systems.SelectSingleNode("/systemList/system[name='teknoparrot']")
if(!$node){throw 'Missing TeknoParrot system in es_systems.cfg. No files changed.'}
$overridePath=Join-Path $es 'es_systems_teknoparrot.cfg'
if(Test-Path -LiteralPath $overridePath){[xml]$override=Get-Content -LiteralPath $overridePath -Raw}else{$override=New-Object Xml.XmlDocument;[void]$override.AppendChild($override.CreateElement('systemList'))}
$other=$override.SelectSingleNode("/systemList/system[name='teknoparrot']")
if(!$other){$other=$override.ImportNode($node,$true);[void]$override.DocumentElement.AppendChild($other)}
foreach($n in @($node,$other)){
 foreach($key in 'path','extension','command','theme'){
  $e=$n.SelectSingleNode($key);if(!$e){$e=$n.OwnerDocument.CreateElement($key);[void]$n.AppendChild($e)}
  $e.InnerText=switch($key){
   'path'{Join-Path $Root 'roms\teknoparrot-sds'}
   'extension'{'.sdsarcade .sdsnative'}
   'theme'{'teknoparrot'}
   'command'{'"'+$base+'\SDS-Hidden.exe" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+$scriptDest+'\Launch-Arcade.ps1" -Rom %ROM%'}
  }
 }
}
$snapshot=Join-Path $backups ('NativeLAN-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
[void][IO.Directory]::CreateDirectory($snapshot)
$state=@()
foreach($path in $targets|Sort-Object -Unique){
 $exists=Test-Path -LiteralPath $path -PathType Leaf;$name='files\'+$state.Count
 if($exists){Copy-Verified $path (Join-Path $snapshot $name)}
 $state+=@{path=$path;existed=[bool]$exists;backup=$name}
}
ConvertTo-Json -InputObject @($state) -Depth 5|Set-Content "$snapshot\state.json" -Encoding UTF8
try{
 # Every original profile has a verified snapshot before any active profile is moved/replaced.
 $allowed=@($coreKeep)+@($ready|ForEach-Object id)
 $archived=@()
 foreach($seat in 1,2){
  $profiles=Join-Path $Root "emulators\SDS-TEKNOPARROT-P$seat\UserProfiles"
  foreach($f in Get-ChildItem -LiteralPath $profiles -Recurse -File -Filter '*.xml' -ErrorAction SilentlyContinue){
   $isDirect=$f.DirectoryName.TrimEnd('\') -ieq $profiles.TrimEnd('\')
   if($isDirect -and $f.Extension -ieq '.xml' -and $f.BaseName -in $allowed){continue}
   $relative=$f.FullName.Substring($profiles.Length).TrimStart('\')
   $archivedFile=Join-Path $snapshot "Unused-Profiles\P$seat\$relative"
   Copy-Verified $f.FullName $archivedFile
   $archived+=$f.FullName;Remove-Item -LiteralPath $f.FullName -Force
  }
 }
 Copy-Verified "$PSScriptRoot\payload\SunshineDualScreen.exe" $hostFile
 foreach($file in Get-ChildItem "$PSScriptRoot\Scripts" -File){Copy-Verified $file.FullName (Join-Path $scriptDest $file.Name)}
 foreach($file in Get-ChildItem "$PSScriptRoot\payload\Native-LAN" -File){Copy-Verified $file.FullName (Join-Path $tools $file.Name)}
 foreach($plan in $plans){[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($plan.path));$plan.doc.Save($plan.path)}
 ConvertTo-Json -InputObject @($ready) -Depth 8|Set-Content "$base\Native-LAN.json" -Encoding UTF8
 ConvertTo-Json -InputObject @($unresolved) -Depth 8|Set-Content "$base\Native-LAN-Staged.json" -Encoding UTF8
 foreach($entry in $entries){
  [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($entry));[IO.File]::WriteAllText($entry,[IO.Path]::GetFileNameWithoutExtension($entry),[Text.UTF8Encoding]::new($false))
 }
 $list=New-Object Xml.XmlDocument;[void]$list.AppendChild($list.CreateElement('gameList'))
 $oldGames=@{};$oldPath=Join-Path $Root 'roms\teknoparrot-sds\gamelist.xml'
 if(Test-Path -LiteralPath $oldPath -PathType Leaf){
  [xml]$prior=Get-Content -LiteralPath $oldPath -Raw -Encoding UTF8
  foreach($previous in $prior.SelectNodes('/gameList/game')){
   $p=$previous.SelectSingleNode('path');if(!$p -or !$p.InnerText){continue}
   $leaf=[IO.Path]::GetFileName($p.InnerText.Replace('/','\')).ToLowerInvariant()
   if($leaf -match '\.sds(native|arcade)$' -and !$oldGames.ContainsKey($leaf)){$oldGames[$leaf]=$previous}
  }
 }
 foreach($entry in $entries){
  $filename=[IO.Path]::GetFileName($entry);$key=$filename.ToLowerInvariant()
  if($oldGames.ContainsKey($key)){$gameNode=$list.ImportNode($oldGames[$key],$true)}else{$gameNode=$list.CreateElement('game')}
  [void]$list.DocumentElement.AppendChild($gameNode)
  $id=[IO.Path]::GetFileNameWithoutExtension($entry)
  $nativeGame=@($ready|Where-Object {$_.id -eq $id});$coreGame=@($core|Where-Object {$_.id -eq $id})
  $title=$id;if($nativeGame.Count){$title=$nativeGame[0].title}elseif($coreGame.Count -and $coreGame[0].title){$title=$coreGame[0].title}
  foreach($oldNode in @($gameNode.SelectNodes('path'))){[void]$gameNode.RemoveChild($oldNode)}
  $e=$list.CreateElement('path');$e.InnerText='./'+$filename;[void]$gameNode.PrependChild($e)
  if(!$gameNode.SelectSingleNode('name')){$e=$list.CreateElement('name');$e.InnerText=[string]$title;[void]$gameNode.AppendChild($e)}
 }
 $list.Save((Join-Path $Root 'roms\teknoparrot-sds\gamelist.xml'))
 $systems.Save("$es\es_systems.cfg");$override.Save($overridePath)
 [void][IO.Directory]::CreateDirectory("$es\collections")
 $collection=[string[]]@($entries|ForEach-Object {$_.Replace('\','/')}|Sort-Object -Unique)
 foreach($name in 'custom-teknoparrot.cfg'){[IO.File]::WriteAllLines("$es\collections\$name",$collection,[Text.UTF8Encoding]::new($false))}
 $archived|Set-Content "$snapshot\Archived-Profiles.txt"
 $ready|Select-Object id,title,sourceGamePath,operatorNote|Export-Csv "$snapshot\Native-Readiness.csv" -NoTypeInformation
 $unresolved|Select-Object id,sourceGamePath|Export-Csv "$snapshot\Unresolved-paths.csv" -NoTypeInformation
 'installed'|Set-Content "$snapshot\installed.txt"
 Write-Host "Installed $($ready.Count) of 18 native LAN candidate pairs; $($coreKeep.Count) established core entries retained."
 Write-Host "Archived $($archived.Count) unused profile files. Verified rollback: $snapshot"
 if($unresolved.Count){Write-Warning ('Not added to active entries: '+(($unresolved|ForEach-Object id)-join ', ')+'. Check Unresolved-paths.csv; run installer again after correcting source paths.')}
 Write-Host 'First launch makes two independent full game-folder copies. Allow disk space/time; copy progress goes into SDS Live Logs.'
 Write-Host 'Both native profiles use logical XInput 0 inside their isolated process. P1 maps physical slot 0; P2 maps physical slot 1.'
 Write-Host 'Start SDS normally, connect both handhelds with mouse mode off, then test Sonic & SEGA All-Stars Racing first.'
}catch{try{Restore-Snapshot $snapshot;Write-Warning 'Installation failed; pre-install files restored.'}catch{Write-Warning "Rollback needs attention: $_"};throw}

