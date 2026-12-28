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
 Start-Sleep -Milliseconds 1800
 if($p.HasExited -or !(Get-Process -Id $childId -ErrorAction SilentlyContinue)){throw 'Root exit killed live owned child'}
 if(Get-Process -Id $rootId -ErrorAction SilentlyContinue){throw 'Fixture root did not exit'}
 $members=[IO.File]::ReadAllLines($pidfile+'.members');if($members[0] -ne [string]$rootId -or $members -notcontains [string]$childId){throw 'Job members not published after root exit'}
 $p.StandardInput.WriteLine('quit');$p.StandardInput.Flush();if(!$p.WaitForExit(10000)){throw 'Runner quit timeout'}
 if(Get-Process -Id $childId -ErrorAction SilentlyContinue){throw 'Owned child survived explicit quit'}
 if((Get-Content "$Tools\lifetime.log" -Raw) -notmatch 'UI root exited'){throw 'Root exit not logged'}
 Write-Host 'PASS: UI root exits, owned game child survives, membership remains published; explicit quit cleans owned job.'
}finally{if($p){if(!$p.HasExited){$p.StandardInput.Close();if(!$p.WaitForExit(10000)){$p.Kill()}};$p.Dispose()}}
