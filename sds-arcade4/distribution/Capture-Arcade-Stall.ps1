param([string]$Root='D:\RetroBatLink')
$ErrorActionPreference='Stop';$base=Join-Path $Root 'SunshineDualScreen';$config=Join-Path $base 'config'
Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
public static class SDSGameDump {
 [DllImport("dbghelp.dll",SetLastError=true)] static extern bool MiniDumpWriteDump(IntPtr process,uint pid,IntPtr file,uint kind,IntPtr exception,IntPtr stream,IntPtr callback);
 public static void Write(int pid,string path){using(var p=Process.GetProcessById(pid))using(var f=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)){if(!MiniDumpWriteDump(p.Handle,(uint)pid,f.SafeFileHandle.DangerousGetHandle(),0x1000|0x20,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero))throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());}}
}
'@
$stamp=Get-Date -Format yyyyMMdd-HHmmss;$dest=Join-Path ([Environment]::GetFolderPath('Desktop')) "SDS-Arcade-Stall-$stamp.zip"
$temp=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Arcade-Stall-'+[guid]::NewGuid());[void][IO.Directory]::CreateDirectory($temp)
try{
 $report=New-Object 'Collections.Generic.List[string]';[void]$report.Add("Stall capture local=$(Get-Date -Format o) UTC=$([datetime]::UtcNow.ToString('o')); only currently published SDS arcade game processes. No termination or session reset.")
 foreach($seat in 1,2){
  try{
   $marker=Join-Path $config "p$seat.pid";$gameId=[int]([IO.File]::ReadAllText($marker).Trim())
   $process=Get-CimInstance Win32_Process -Filter "ProcessId=$gameId"
   $prefix=[IO.Path]::GetFullPath("$Root\emulators\SDS-TEKNOPARROT-P$seat").TrimEnd('\')+'\'
   if(!$process -or !$process.ExecutablePath -or !$process.ExecutablePath.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or $process.Name -match '^(TeknoParrotUi|SDS-Injector\d+|SDS-NativeRunner)\.exe$'){throw 'No validated arcade game PID for this seat'}
   [void]$report.Add("P$seat PID=$gameId executable=$($process.ExecutablePath) created=$($process.CreationDate)")
   $live=Get-Process -Id $gameId
   [void]$report.Add(($live|Select-Object Id,ProcessName,StartTime,CPU,Responding,WorkingSet64|Format-List|Out-String))
   [void]$report.Add(($live.Threads|Select-Object Id,ThreadState,@{n='WaitReason';e={if($_.ThreadState -eq 'Wait'){$_.WaitReason}}}|Format-Table -AutoSize|Out-String))
   # Revalidate immediately before dumping to reduce PID-reuse ambiguity.
   $check=Get-CimInstance Win32_Process -Filter "ProcessId=$gameId"
   if(!$check -or $check.CreationDate -ne $process.CreationDate -or $check.ExecutablePath -ne $process.ExecutablePath){throw 'Game process changed during collection'}
   [SDSGameDump]::Write($gameId,"$temp\P$seat-$gameId.dmp")
   [void]$report.Add("P$seat small game dump saved. Capture may briefly pause the game; not a full-heap dump.")
  }catch{[void]$report.Add("P$seat capture unavailable: $($_.Exception.Message)")}
 }
 foreach($name in 'launcher.log','sds.log','sunshine.log','audio1.log','audio2.log','screens.txt'){
  $path=Join-Path $config $name;if(Test-Path -LiteralPath $path -PathType Leaf){$info=Get-Item $path;[void]$report.Add("$name disk last-write=$($info.LastWriteTime.ToString('o')) bytes=$($info.Length)");Get-Content -LiteralPath $path -Tail 3000|Set-Content "$temp\$name" -Encoding UTF8}
 }
 [IO.File]::WriteAllLines("$temp\Stall-report.txt",$report,[Text.UTF8Encoding]::new($false))
 Compress-Archive -Path "$temp\*" -DestinationPath $dest -CompressionLevel Optimal
 Write-Host "Saved $dest"
 Write-Host 'Review before sharing: small dumps contain process stack memory and logs include local paths.'
}finally{Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}
