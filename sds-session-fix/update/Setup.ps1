param([switch]$Undo,[string]$Root='D:\RetroBatLink',[switch]$Fixture)
$ErrorActionPreference='Stop';$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\');$base=Join-Path $Root 'SunshineDualScreen';$backups=Join-Path $Root 'SDS-backups';$hostFile=Join-Path $base 'SunshineDualScreen.exe'
if(!$Fixture){
 $busy=@(Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($Root+'\',[StringComparison]::OrdinalIgnoreCase) -and ($_.Name -match '^(SunshineDualScreen|emulationstation|PPSSPPWindows64|Gearboy|Gearlynx|Gearsystem|TeknoParrotUi|SDS-NativeRunner)\.exe$' -or $_.ExecutablePath -like ($Root+'\emulators\SDS-TEKNOPARROT-P?\*'))})
 if($busy.Count){throw 'Exit SDS from its tray, RetroBat Link and all SDS games before installing or rolling back. No processes will be terminated.'}
 $lock=Join-Path $base 'config\game.lock';if(Test-Path -LiteralPath $lock){try{$f=[IO.File]::Open($lock,'Open','ReadWrite','None');$f.Dispose()}catch{throw 'An SDS game launcher is still active. Exit it first.'}}
}
function Copy-Verified($From,$To){Copy-Item -LiteralPath $From -Destination $To -Force;if((Get-FileHash -LiteralPath $From).Hash -ne (Get-FileHash -LiteralPath $To).Hash){throw "Copy verification failed: $To"}}
if($Undo){
 $old=Get-ChildItem -LiteralPath $backups -Directory -Filter 'SessionRouting-*'|Where-Object {(Test-Path "$($_.FullName)\installed.txt") -and !(Test-Path "$($_.FullName)\restored.txt")}|Sort-Object LastWriteTimeUtc -Descending|Select-Object -First 1
 if(!$old){throw 'No completed session-routing backup was found'}
 $state=Get-Content "$($old.FullName)\state.json" -Raw|ConvertFrom-Json
 if((Get-FileHash "$($old.FullName)\SunshineDualScreen.exe").Hash -ne $state.originalHash){throw 'Saved host backup failed its checksum. No files changed.'}
 Copy-Verified "$($old.FullName)\SunshineDualScreen.exe" $hostFile
 'restored'|Set-Content "$($old.FullName)\restored.txt";Write-Host 'Previous SDS host restored. Configuration, pairings, game metadata and emulator settings retained.';return
}
if(!(Test-Path -LiteralPath "$base\Common.ps1") -or !(Test-Path -LiteralPath "$base\config\apps.json")){throw 'Existing RetroBatLink SDS installation not found'}
$hashes=Get-Content "$PSScriptRoot\payload\hashes.json" -Raw|ConvertFrom-Json
foreach($p in $hashes.PSObject.Properties){$file=Join-Path $PSScriptRoot $p.Name;if(!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-FileHash -LiteralPath $file).Hash -ne $p.Value){throw "Payload checksum mismatch: $($p.Name)"}}
$known=Get-Content "$PSScriptRoot\payload\accepted-hosts.txt"
if(!(Test-Path -LiteralPath $hostFile) -or (Get-FileHash -LiteralPath $hostFile).Hash -notin $known){throw 'Installed SDS host is not a recognized baseline. No files changed. Send its SHA256 before replacing it.'}
$backup=Join-Path $backups ('SessionRouting-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
[void][IO.Directory]::CreateDirectory($backup)
Copy-Verified $hostFile "$backup\SunshineDualScreen.exe"
@{originalHash=(Get-FileHash $hostFile).Hash;newHash=$hashes.'payload\SunshineDualScreen.exe'}|ConvertTo-Json|Set-Content "$backup\state.json" -Encoding UTF8
try{
 Copy-Verified "$PSScriptRoot\payload\SunshineDualScreen.exe" $hostFile
 'installed'|Set-Content "$backup\installed.txt"
 Write-Host 'Installed SDS fresh-session routing test build.'
 Write-Host "Verified rollback: $backup"
 Write-Host 'A fresh session starter is P1; the joining handheld is P2. Resume retains the current assignments.'
 Write-Host 'Start SDS normally. Test each handheld as starter after Quit Session, then test reverse reconnect order with Resume.'
}catch{Copy-Verified "$backup\SunshineDualScreen.exe" $hostFile;throw}
