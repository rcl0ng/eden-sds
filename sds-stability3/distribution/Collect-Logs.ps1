param([string]$Root='D:\RetroBatLink')
$ErrorActionPreference='Stop'
$base=Join-Path $Root 'SunshineDualScreen'
$stamp=Get-Date -Format yyyyMMdd-HHmmss
$temp=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Arcade-Diagnostics-'+[guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($temp)
try{
 $report=New-Object 'Collections.Generic.List[string]'
 [void]$report.Add("SDS arcade / Flycast diagnostics $(Get-Date -Format s)")
 Add-Type -AssemblyName System.Windows.Forms
 [void]$report.Add('Active Windows desktop screens:')
 [void]$report.Add(([Windows.Forms.Screen]::AllScreens|Select-Object DeviceName,Primary,Bounds|Format-List|Out-String))
 [void]$report.Add('Detected monitor devices:')
 [void]$report.Add((Get-PnpDevice -Class Monitor -PresentOnly -ErrorAction SilentlyContinue|Select-Object Status,FriendlyName,InstanceId|Format-Table -AutoSize|Out-String))
 [void]$report.Add('EDID monitor names (when available):')
 try{[void]$report.Add((Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID|ForEach-Object {[pscustomobject]@{Instance=$_.InstanceName;Active=$_.Active;Name=(-join ($_.UserFriendlyName|Where-Object {$_ -ne 0}|ForEach-Object {[char]$_}))}}|Format-List|Out-String))}catch{[void]$report.Add($_.Exception.Message)}
 [void]$report.Add('SDS-owned processes:')
 [void]$report.Add((Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($Root.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)}|Select-Object ProcessId,ParentProcessId,Name,ExecutablePath|Format-Table -AutoSize|Out-String))
 [IO.File]::WriteAllLines("$temp\Display-and-processes.txt",$report,[Text.UTF8Encoding]::new($false))
 foreach($name in 'launcher.log','sds.log','sunshine.log','audio1.log','audio2.log','screens.txt','p1.pid','p2.pid','p1.audio.pid','p2.audio.pid','p1.native.active','p2.native.active'){
  foreach($path in @("$base\config\$name","$base\$name")){if(Test-Path -LiteralPath $path -PathType Leaf){Copy-Item -LiteralPath $path -Destination "$temp\$name" -Force;break}}
 }
 foreach($seat in 1,2){$dir="$Root\emulators\SDS-DC-P$seat";foreach($name in 'emu.cfg','flycast.log'){$path=Join-Path $dir $name;if(Test-Path -LiteralPath $path -PathType Leaf){Copy-Item -LiteralPath $path -Destination "$temp\Flycast-P$seat-$name"}}}
 $dest=Join-Path ([Environment]::GetFolderPath('Desktop')) "SDS-Arcade-Flycast-Logs-$stamp.zip"
 Compress-Archive -Path "$temp\*" -DestinationPath $dest -CompressionLevel Optimal
 Write-Host "Saved $dest"
}finally{Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}
