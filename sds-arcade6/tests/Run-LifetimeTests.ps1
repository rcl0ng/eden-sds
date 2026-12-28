param([string]$Tools)
$ErrorActionPreference='Stop';$Tools=(Resolve-Path $Tools).Path
$result=Join-Path $Tools 'handoff-result.txt';$pidfile=Join-Path $Tools 'handoff-root.pid'
$p=$null
try{
 $pi=New-Object Diagnostics.ProcessStartInfo;$pi.FileName="$Tools\SDS-NativeRunner.exe";$pi.WorkingDirectory=$Tools;$pi.UseShellExecute=$false;$pi.CreateNoWindow=$true;$pi.RedirectStandardInput=$true
 $arg='handoff "'+$result+'"';$pi.Arguments='"'+$Tools+'\SeatProbe64.exe" "'+$Tools+'" "'+$pidfile+'" "'+$arg.Replace('"','\"')+'"'
 $pi.EnvironmentVariables['SDS_NATIVE_TEST']='1';$pi.EnvironmentVariables['SDS_NATIVE_SEAT']='2';$pi.EnvironmentVariables['SDS_NATIVE_MODE']='core-input';$pi.EnvironmentVariables['SDS_NATIVE_SEAT_ROOT']=$Tools;$pi.EnvironmentVariables['SDS_NATIVE_LOG']="$Tools\lifetime.log"
 $p=[Diagnostics.Process]::Start($pi);$until=(Get-Date).AddSeconds(15)
 while(!(Test-Path $result) -and !$p.HasExited -and (Get-Date) -lt $until){Start-Sleep -Milliseconds 100}
 if(!(Test-Path $result)){throw 'Handoff root failed'}
 $ids=([IO.File]::ReadAllText($result).Trim() -split ' ');$rootId=[int]$ids[0];$childId=[int]$ids[1]
 $published=$false;$until=(Get-Date).AddSeconds(8);$members=@()
 while(!$p.HasExited -and (Get-Date) -lt $until){
  try{$members=@([IO.File]::ReadAllLines($pidfile+'.members'));$published=($members.Count -gt 1 -and $members[0] -eq [string]$rootId -and $members -contains [string]$childId -and !(Get-Process -Id $rootId -ErrorAction SilentlyContinue))}catch{}
  if($published){break};Start-Sleep -Milliseconds 100
 }
 if($p.HasExited -or !(Get-Process -Id $childId -ErrorAction SilentlyContinue)){throw 'Root exit killed live owned child'}
 if(!$published){Write-Host "Expected root=$rootId child=$childId published=[$($members -join ',')]";Get-Content "$Tools\lifetime.log";throw 'Job members not published after root exit'}
 $p.StandardInput.WriteLine('quit');$p.StandardInput.Flush();if(!$p.WaitForExit(10000)){throw 'Runner quit timeout'}
 if(Get-Process -Id $childId -ErrorAction SilentlyContinue){throw 'Owned child survived explicit quit'}
 if((Get-Content "$Tools\lifetime.log" -Raw) -notmatch 'UI root exited'){throw 'Root exit not logged'}
 Write-Host 'PASS: UI root exits, owned game child survives, membership remains published; explicit quit cleans owned job.'
}finally{if($p){if(!$p.HasExited){$p.StandardInput.Close();if(!$p.WaitForExit(10000)){$p.Kill()}};$p.Dispose()}}
