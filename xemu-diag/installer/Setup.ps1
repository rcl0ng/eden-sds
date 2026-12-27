param([switch]$Undo)
$ErrorActionPreference='Stop'
$root='D:\RetroBatLink';$base="$root\SunshineDualScreen"
$backups="$root\SDS-backups"
if(Get-Process xemu,SunshineDualScreen,emulationstation -ErrorAction SilentlyContinue){throw 'Exit SDS, RetroBat and both xemu instances before installing.'}
function Restore($folder){
 Copy-Item "$folder\Pair.ps1" "$base\Pair.ps1" -Force
 foreach($n in 1,2){Copy-Item "$folder\P$n-xemu.exe" "$root\emulators\SDS-XBOX-P$n\xemu.exe" -Force}
}
if($Undo){
 $saved=Get-ChildItem $backups -Directory -Filter 'Xemu-UDP-Diagnostic-*'|Where-Object {$_.Name -notlike '*-restored-*' -and (Test-Path "$($_.FullName)\installed.txt")} |Sort-Object Name -Descending|Select-Object -First 1
 if(!$saved){throw 'No installed diagnostic snapshot found.'}
 Restore $saved.FullName
 Move-Item $saved.FullName ($saved.FullName+'-restored-'+[guid]::NewGuid().ToString('N'));return
}
$payload="$PSScriptRoot\xemu.exe"
if(!(Test-Path $payload)){throw 'Missing compiled diagnostic xemu.exe.'}
$path="$base\Pair.ps1";$text=[IO.File]::ReadAllText($path)
$anchor=@'
 $pi.EnvironmentVariables['SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS']='1'
'@
$addition=@'
 if($System -eq 'xbox'){
  $pi.EnvironmentVariables['SDS_XEMU_NET_LOG']=Join-Path $dir 'sds-net.log'
  $pi.EnvironmentVariables['SDS_XEMU_SEAT']=[string]$n
 }
'@
if(!$text.Contains($anchor)){throw 'Unrecognized launcher. No files changed.'}
if(!$text.Contains("EnvironmentVariables['SDS_XEMU_NET_LOG']")){$text=$text.Replace($anchor,$anchor+[Environment]::NewLine+$addition)}
$e=$null;[void][Management.Automation.Language.Parser]::ParseInput($text,[ref]$null,[ref]$e);if($e){throw ($e -join ';')}
foreach($n in 1,2){if(!(Test-Path "$root\emulators\SDS-XBOX-P$n\xemu.exe")){throw "Missing P$n executable"}}
$backup=Join-Path $backups ('Xemu-UDP-Diagnostic-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
[void][IO.Directory]::CreateDirectory($backup)
Copy-Item $path "$backup\Pair.ps1"
if((Get-FileHash $path).Hash -ne (Get-FileHash "$backup\Pair.ps1").Hash){throw 'Launcher backup verification failed.'}
foreach($n in 1,2){
 $exe="$root\emulators\SDS-XBOX-P$n\xemu.exe"
 Copy-Item $exe "$backup\P$n-xemu.exe"
 if((Get-FileHash $exe).Hash -ne (Get-FileHash "$backup\P$n-xemu.exe").Hash){throw "P$n backup verification failed"}
}
try{
 foreach($n in 1,2){
  $exe="$root\emulators\SDS-XBOX-P$n\xemu.exe"
  Copy-Item $payload $exe -Force
  if((Get-FileHash $payload).Hash -ne (Get-FileHash $exe).Hash){throw "P$n copy verification failed"}
 }
 [IO.File]::WriteAllText($path,$text,[Text.UTF8Encoding]::new($false))
 'installed'|Set-Content "$backup\installed.txt"
}catch{Restore $backup;throw}
Write-Host "Diagnostic build installed for both Xbox instances. Backup: $backup"
Write-Host 'Launch OutRun normally. Try discovery, then run Collect.bat from this package.'
