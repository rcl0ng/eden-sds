param([string]$Tools,[string]$OldTools,[string]$HostFile)
$ErrorActionPreference='Stop';$Tools=(Resolve-Path $Tools).Path;$OldTools=(Resolve-Path $OldTools).Path
$dist=Join-Path (Split-Path $PSScriptRoot -Parent) 'distribution';$payload=Join-Path $dist 'Payload';New-Item -ItemType Directory -Force "$payload\Native-LAN"|Out-Null
foreach($n in 'NativeSeat32.dll','NativeSeat64.dll','SDS-Injector32.exe','SDS-Injector64.exe','SDS-NativeRunner.exe'){Copy-Item "$Tools\$n" "$payload\Native-LAN\$n" -Force}
$rows=@(Get-ChildItem $payload -File -Recurse|ForEach-Object {[pscustomobject]@{path=$_.FullName.Substring($dist.Length+1);sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash}});$rows|ConvertTo-Json|Set-Content "$dist\Payload-Hashes.json" -Encoding UTF8
$root=Join-Path $Tools 'Arcade4 fixture with spaces';$base="$root\SunshineDualScreen";New-Item -ItemType Directory -Force "$base\Native-LAN","$base\Native-Scripts","$base\config"|Out-Null
Copy-Item $HostFile "$base\SunshineDualScreen.exe"
foreach($n in 'NativeSeat32.dll','NativeSeat64.dll','SDS-Injector32.exe','SDS-Injector64.exe','SDS-NativeRunner.exe'){Copy-Item "$OldTools\$n" "$base\Native-LAN\$n"}
[IO.File]::WriteAllText("$base\Native-Scripts\Launch-TeknoParrot-Native.ps1",[IO.File]::ReadAllText("$dist\Baseline-Launcher.ps1").Replace("`r`n","`n"),[Text.UTF8Encoding]::new($false))
$before=@{};Get-ChildItem $root -File -Recurse|ForEach-Object {$before[$_.FullName]=(Get-FileHash $_.FullName -Algorithm SHA256).Hash}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$dist\Setup.ps1" -Root $root
if($LASTEXITCODE){throw 'Install failed'}
# C# window helper compiles on Windows PowerShell 5.1; no fake input/global click.
$launcher=Get-Content "$payload\Native-Scripts\Launch-TeknoParrot-Native.ps1" -Raw
$match=[regex]::Match($launcher,"(?s)Add-Type -TypeDefinition @'\r?\n(.*?)\r?\n'@")
if(!$match.Success){throw 'Window helper not found'}
Add-Type -TypeDefinition $match.Groups[1].Value
[void][SDSNativeWindows]::Windows();[void][SDSNativeWindows]::ForegroundPid()
if([SDSNativeWindows]::FocusLaunch(-123,0,0,0)){throw 'Focus accepted missing window'}
Write-Host 'PASS: C# window helper compiled and refuses missing target.'
# Capture live small dumps from validated seat processes without stopping them.
$children=@();$zip=$null
try{
 foreach($seat in 1,2){$dir="$root\emulators\SDS-TEKNOPARROT-P$seat\Games\fixture";New-Item -ItemType Directory -Force $dir|Out-Null;$bits=if($seat -eq 1){64}else{32};Copy-Item "$Tools\SeatProbe$bits.exe" "$dir\Game.exe";$p=Start-Process "$dir\Game.exe" -ArgumentList @('hold',('"'+$dir+'\probe.pid"')) -PassThru -WindowStyle Hidden;$children+=,$p;Set-Content "$base\config\p$seat.pid" $p.Id}
 & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$base\Capture-Arcade-Stall.ps1" -Root $root
 if($LASTEXITCODE){throw 'Stall collector failed'}
 $zip=Get-ChildItem ([Environment]::GetFolderPath('Desktop')) -Filter SDS-Arcade-Stall-*.zip|Sort-Object LastWriteTime -Descending|Select-Object -First 1
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($zip.FullName)
 try{$dumps=@($archive.Entries|Where-Object {$_.Name -like '*.dmp'});if($dumps.Count -ne 2){throw 'Missing seat dumps'};foreach($entry in $dumps){$stream=$entry.Open();try{$b=New-Object byte[] 4;[void]$stream.Read($b,0,4);if([Text.Encoding]::ASCII.GetString($b) -ne 'MDMP'){throw 'Invalid dump'}}finally{$stream.Dispose()}}}finally{$archive.Dispose()}
 foreach($p in $children){if($p.HasExited){throw 'Collector terminated a game'}}
 Write-Host 'PASS: two real live seat minidumps generated; both processes retained.'
}finally{foreach($p in $children){if(!$p.HasExited){$p.Kill();$p.WaitForExit()}};if($zip){Remove-Item $zip.FullName}}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$dist\Rollback.ps1"
if($LASTEXITCODE){throw 'Rollback failed'}
foreach($path in $before.Keys){if((Get-FileHash $path -Algorithm SHA256).Hash -ne $before[$path]){throw "Rollback mismatch $path"}}
Write-Host 'PASS: actual Stability3 host unchanged; helper/launcher upgrade and byte-exact rollback.'
