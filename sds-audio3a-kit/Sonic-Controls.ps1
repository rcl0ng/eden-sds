param([switch]$Undo,[string]$Root='D:\RetroBatLink')
$ErrorActionPreference='Stop'
if(Get-Process SunshineDualScreen,emulationstation,TeknoParrotUi -ErrorAction SilentlyContinue){throw 'Exit SDS, RetroBat and TeknoParrot before updating Sonic controls.'}
$backupRoot=Join-Path $Root 'SDS-backups'
function Copy-Verified($a,$b){Copy-Item -LiteralPath $a -Destination $b -Force;if((Get-FileHash -LiteralPath $a).Hash -ne (Get-FileHash -LiteralPath $b).Hash){throw "Copy verification failed: $b"}}
function Restore($b){$state=Get-Content -LiteralPath (Join-Path $b 'state.json') -Raw -Encoding UTF8|ConvertFrom-Json;foreach($f in $state){Copy-Verified (Join-Path $b $f.backup) $f.path}}
if($Undo){
 $b=Get-ChildItem -LiteralPath $backupRoot -Directory -Filter 'SDS-SonicControls2-*'|Where-Object {(Test-Path (Join-Path $_.FullName 'installed.txt')) -and !(Test-Path (Join-Path $_.FullName 'restored.txt'))}|Sort-Object Name -Descending|Select-Object -First 1
 if(!$b){throw 'No completed Sonic controls snapshot found.'}
 Restore $b.FullName;'restored'|Set-Content -LiteralPath (Join-Path $b.FullName 'restored.txt');Write-Host 'Both original Sonic control profiles restored.';return
}
$plans=@()
foreach($n in 1,2){
 $path=Join-Path $Root "emulators\SDS-TEKNOPARROT-P$n\UserProfiles\SSASR.xml"
 $template=Join-Path $PSScriptRoot "Native-Drafts\P$n\UserProfiles\SSASR.xml"
 [xml]$old=Get-Content -LiteralPath $path -Raw -Encoding UTF8
 [xml]$new=Get-Content -LiteralPath $template -Raw -Encoding UTF8
 if([string]$old.GameProfile.EmulationProfile -ne [string]$new.GameProfile.EmulationProfile){throw "Sonic profile identity mismatch: $path"}
 $bindings=$old.SelectSingleNode('/GameProfile/JoystickButtons');$source=$new.SelectSingleNode('/GameProfile/JoystickButtons')
 if(!$bindings -or !$source){throw "Missing Sonic input schema: $path"}
 [void]$old.GameProfile.ReplaceChild($old.ImportNode($source,$true),$bindings)
 $api=$old.SelectSingleNode("/GameProfile/ConfigValues/FieldInformation[CategoryName='General' and FieldName='Input API']/FieldValue")
 if(!$api){throw "No Input API setting in $path"};$api.InnerText='XInput'
 foreach($index in $old.SelectNodes('//XInputButton/XInputIndex')){if([int]$index.InnerText -ne ($n-1)){throw 'Unexpected player index in payload'}}
 $plans+=@{path=$path;doc=$old;seat=$n}
}
$b=Join-Path $backupRoot ('SDS-SonicControls2-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
[void][IO.Directory]::CreateDirectory($b);$state=@()
foreach($p in $plans){$name='P'+$p.seat+'.xml';Copy-Verified $p.path (Join-Path $b $name);$state+=@{path=$p.path;backup=$name}}
$state|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $b 'state.json') -Encoding UTF8
try{
 foreach($p in $plans){$p.doc.Save($p.path);Write-Host "Sonic P$($p.seat): A accelerate, RT brake, LT item; left-stick steering; XInput $($p.seat-1)."}
 'installed'|Set-Content -LiteralPath (Join-Path $b 'installed.txt')
 Write-Host "Verified rollback: $b"
 Write-Host 'Input profiles updated only. Native-game SDS launch/audio/network integration remains pending.'
}catch{Restore $b;throw}
