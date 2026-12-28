param([string]$Root='D:\RetroBatLink',[string]$Metadata=(Join-Path $PSScriptRoot 'SDS-Arcade-Metadata.xml'),[switch]$Undo)
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\');$folder=Join-Path $Root 'roms\teknoparrot-sds';$target=Join-Path $folder 'gamelist.xml';$backups=Join-Path $Root 'SDS-backups'
if(Get-CimInstance Win32_Process -Filter "Name='emulationstation.exe'"|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($Root+'\',[StringComparison]::OrdinalIgnoreCase)}){throw 'Close RetroBat Link before updating its gamelist. SDS may remain running.'}
function Copy-Verified($From,$To){Copy-Item -LiteralPath $From -Destination $To -Force;if((Get-FileHash -LiteralPath $From).Hash -ne (Get-FileHash -LiteralPath $To).Hash){throw "Copy verification failed: $To"}}
if($Undo){
 $last=Get-ChildItem -LiteralPath $backups -Directory -Filter 'ArcadeMetadata-*'|Where-Object {(Test-Path "$($_.FullName)\installed.txt") -and !(Test-Path "$($_.FullName)\restored.txt")}|Sort-Object LastWriteTimeUtc -Descending|Select-Object -First 1
 if(!$last){throw 'No completed metadata repair backup found'}
 $state=Get-Content "$($last.FullName)\state.json" -Raw|ConvertFrom-Json
 if($state.existed){Copy-Verified "$($last.FullName)\gamelist.xml" $target}else{Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue}
 'restored'|Set-Content "$($last.FullName)\restored.txt";Write-Host 'Previous gamelist restored. Launchers, games and system definitions retained.';return
}
if(!(Test-Path -LiteralPath $Metadata -PathType Leaf)){throw 'Missing SDS-Arcade-Metadata.xml beside the repair script'}
$wrappers=@(Get-ChildItem -LiteralPath $folder -File|Where-Object {$_.Extension -in '.sdsnative','.sdsarcade'}|Sort-Object Name)
if(!$wrappers.Count){throw 'No SDS launcher files found. No changes made.'}
[xml]$source=Get-Content -LiteralPath $Metadata -Raw -Encoding UTF8
$prepared=@{}
foreach($game in $source.SelectNodes('/gameList/game')){
 $path=[string]$game.path
 if([string]::IsNullOrWhiteSpace($path)){continue}
 $key=[IO.Path]::GetFileName($path.Replace('/','\')).ToLowerInvariant()
 if($prepared.ContainsKey($key)){throw "Duplicate source metadata: $key"};$prepared[$key]=$game
}
$existing=@{};$removed=0;$had=Test-Path -LiteralPath $target -PathType Leaf
if($had){
 [xml]$old=Get-Content -LiteralPath $target -Raw -Encoding UTF8
 foreach($game in $old.SelectNodes('/gameList/game')){
  $path=[string]$game.path
  if([string]::IsNullOrWhiteSpace($path) -or $path.Trim() -in './','.'){ $removed++;continue }
  $key=[IO.Path]::GetFileName($path.Replace('/','\')).ToLowerInvariant()
  if(!$existing.ContainsKey($key)){$existing[$key]=$game}else{$removed++}
 }
}
$new=New-Object Xml.XmlDocument;[void]$new.AppendChild($new.CreateElement('gameList'))
$matched=0;$missing=@();$stats=@('playcount','lastplayed','gametime','favorite','hidden','kidgame')
foreach($wrapper in $wrappers){
 $key=$wrapper.Name.ToLowerInvariant();$node=$new.CreateElement('game')
 if($existing.ContainsKey($key)){$node=$new.ImportNode($existing[$key],$true)}
 if($prepared.ContainsKey($key)){
  $from=$prepared[$key];$matched++
  foreach($attribute in $from.Attributes){$node.SetAttribute($attribute.Name,$attribute.Value)}
  foreach($child in $from.ChildNodes){
   if($child.NodeType -ne [Xml.XmlNodeType]::Element -or $child.Name -eq 'path' -or $child.Name -in $stats -or $child.Name -eq 'md5'){continue}
   foreach($prior in @($node.SelectNodes($child.Name))){[void]$node.RemoveChild($prior)}
   [void]$node.AppendChild($new.ImportNode($child,$true))
  }
 }
 foreach($prior in @($node.SelectNodes('path'))){[void]$node.RemoveChild($prior)}
 $pathNode=$new.CreateElement('path');$pathNode.InnerText='./'+$wrapper.Name;[void]$node.PrependChild($pathNode)
 if(!$node.SelectSingleNode('name')){$nameNode=$new.CreateElement('name');$nameNode.InnerText=$wrapper.BaseName;[void]$node.AppendChild($nameNode)}
 foreach($tag in @('image','thumbnail','marquee','video','fanart','manual','titleshot','boxback','map','bezel')){
  $media=$node.SelectSingleNode($tag)
  if($media -and $media.InnerText -and $media.InnerText -notmatch '^https?://' -and !(Test-Path -LiteralPath $media.InnerText -PathType Leaf)){$missing+=@{game=$wrapper.Name;field=$tag;path=$media.InnerText}}
 }
 [void]$new.DocumentElement.AppendChild($node)
}
if(!$matched){throw 'No metadata matched installed SDS entries. No changes made.'}
$backup=Join-Path $backups ('ArcadeMetadata-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
[void][IO.Directory]::CreateDirectory($backup)
if($had){Copy-Verified $target "$backup\gamelist.xml"}
@{existed=$had;target=$target}|ConvertTo-Json|Set-Content "$backup\state.json" -Encoding UTF8
try{
 $new.Save($target)
 [xml]$check=Get-Content -LiteralPath $target -Raw -Encoding UTF8
 if(@($check.SelectNodes('/gameList/game')).Count -ne $wrappers.Count){throw 'Gamelist entry count verification failed'}
 foreach($entry in $check.SelectNodes('/gameList/game')){if([string]$entry.path -notmatch '^\./[^/\\]+\.sds(native|arcade)$'){throw 'Gamelist contains an invalid launcher path'}}
 $missing|ForEach-Object {[pscustomobject]$_}|Export-Csv "$backup\Missing-media.csv" -NoTypeInformation
 'installed'|Set-Content "$backup\installed.txt"
 Write-Host "Repaired $($wrappers.Count) launcher entries; imported stock metadata for $matched; removed $removed invalid/duplicate records."
 Write-Host "Verified backup: $backup"
 if($missing.Count){Write-Warning "$($missing.Count) referenced media files were not found. See Missing-media.csv; no downloads or game-file changes were made."}
 Write-Host 'Restart RetroBat Link or update its game list. Existing artwork is referenced from your original library.'
}catch{if($had){Copy-Verified "$backup\gamelist.xml" $target}else{Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue};throw}
