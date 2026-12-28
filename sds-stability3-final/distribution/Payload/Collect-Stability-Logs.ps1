param([string]$Root='D:\RetroBatLink')
$ErrorActionPreference='Stop';$base=Join-Path $Root 'SunshineDualScreen'
$stamp=Get-Date -Format yyyyMMdd-HHmmss;$temp=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Stability3-'+[guid]::NewGuid());[void][IO.Directory]::CreateDirectory($temp)
try{
 $report=New-Object 'Collections.Generic.List[string]';[void]$report.Add("Collected from disk $(Get-Date -Format o); UTC $([datetime]::UtcNow.ToString('o')). Does not depend on the SDS web server.")
 foreach($name in 'launcher.log','sds.log','sunshine.log','startup.log','audio1.log','audio2.log','screens.txt'){
  $path=Join-Path $base "config\$name"
  if(Test-Path -LiteralPath $path -PathType Leaf){$f=Get-Item -LiteralPath $path;[void]$report.Add("$name bytes=$($f.Length) last-write=$($f.LastWriteTime.ToString('o'))");Get-Content -LiteralPath $path -Tail 2500|Set-Content -LiteralPath "$temp\$name" -Encoding UTF8}
 }
 $hostFile=Join-Path $base 'SunshineDualScreen.exe';if(Test-Path -LiteralPath $hostFile){[void]$report.Add("Host SHA256 $((Get-FileHash -LiteralPath $hostFile -Algorithm SHA256).Hash)")}
 [void]$report.Add((Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($Root.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)}|Select-Object ProcessId,ParentProcessId,Name,ExecutablePath|Format-Table -AutoSize|Out-String))
 Add-Type -AssemblyName System.Windows.Forms;[void]$report.Add(([Windows.Forms.Screen]::AllScreens|Select-Object DeviceName,Primary,Bounds|Format-List|Out-String))
 [void]$report.Add((Get-PnpDevice -Class Monitor -PresentOnly -ErrorAction SilentlyContinue|Select-Object Status,FriendlyName,InstanceId|Format-List|Out-String))
 [IO.File]::WriteAllLines("$temp\Snapshot.txt",$report,[Text.UTF8Encoding]::new($false))
 try{
  $events=@(Get-WinEvent -FilterHashtable @{LogName='Application';Id=1000,1001;StartTime=(Get-Date).AddHours(-24)} -ErrorAction Stop|Where-Object {$_.ToXml() -match '(?i)SunshineDualScreen|TeknoParrotUi|pcsx2-qt|xenia_canary|flycast|duckstation|rpcs3'}|Select-Object -First 25)
  $events|Select-Object TimeCreated,Id,ProviderName,Message|Format-List|Out-File "$temp\Windows-Crash-Events.txt" -Encoding UTF8
 }catch{$_|Out-String|Set-Content "$temp\Windows-Crash-Events.txt" -Encoding UTF8}
 $dumpDir=Join-Path $base 'config\crash-dumps'
 if(Test-Path -LiteralPath $dumpDir){$dest=Join-Path $temp 'crash-dumps';[void][IO.Directory]::CreateDirectory($dest);Get-ChildItem -LiteralPath $dumpDir -File|Sort-Object LastWriteTime -Descending|Select-Object -First 4|Copy-Item -Destination $dest}
 foreach($seat in 1,2){
  foreach($system in 'PS2','X360','DC'){
   $dir="$Root\emulators\SDS-$system-P$seat"
   foreach($name in 'logs\emulog.txt','logs\PCSX2.log','flycast.log'){$path=Join-Path $dir $name;if(Test-Path -LiteralPath $path -PathType Leaf){Get-Content -LiteralPath $path -Tail 1500|Set-Content -LiteralPath (Join-Path $temp "$system-P$seat-$([IO.Path]::GetFileName($name))") -Encoding UTF8}}
   if($system -eq 'PS2'){$exe=Join-Path $dir 'pcsx2-qt.exe';if(Test-Path -LiteralPath $exe){(Get-Item $exe).VersionInfo|Format-List FileVersion,ProductVersion|Out-File "$temp\PCSX2-P$seat-version.txt" -Encoding UTF8}}
  }
 }
 $dest=Join-Path ([Environment]::GetFolderPath('Desktop')) "SDS-Stability3-Logs-$stamp.zip";Compress-Archive -Path "$temp\*" -DestinationPath $dest -CompressionLevel Optimal
 Write-Host "Saved $dest"
}finally{Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}
