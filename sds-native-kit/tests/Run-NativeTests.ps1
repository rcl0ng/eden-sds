param([string]$Tools)
$ErrorActionPreference='Stop';$Tools=(Resolve-Path $Tools).Path
$results=Join-Path $Tools 'test-results';[void][IO.Directory]::CreateDirectory($results)
$processes=@()
try{
 foreach($seat in 1,2){
  $bits=if($seat -eq 1){64}else{32}
  $p=New-Object Diagnostics.ProcessStartInfo
  $p.FileName=Join-Path $Tools 'SDS-NativeRunner.exe';$p.WorkingDirectory=$Tools;$p.UseShellExecute=$false;$p.CreateNoWindow=$true;$p.RedirectStandardInput=$true
  $p.Arguments='"'+$Tools+'\SeatProbe'+$bits+'.exe" "'+$Tools+'" "'+$results+'\p'+$seat+'.pid" "'+$seat+' \"'+$results+'\p'+$seat+'.txt\""'
  $p.EnvironmentVariables['SDS_NATIVE_SEAT']=[string]$seat
  $p.EnvironmentVariables['SDS_NATIVE_TEST']='1'
  $p.EnvironmentVariables['SDS_NATIVE_SEAT_ROOT']=$Tools
  $p.EnvironmentVariables['SDS_NATIVE_LOG']="$results\native.log"
  $p.EnvironmentVariables['SDS_XINPUT_TEST']="$Tools\PadFixture$bits.dll"
  if($seat -eq 1){$p.EnvironmentVariables['SDS_PROBE_CHILD']="$Tools\SeatProbe32.exe"}
  $processes+=,[Diagnostics.Process]::Start($p)
 }
 foreach($p in $processes){if(!$p.WaitForExit(50000)){throw 'Native test timed out'};if($p.ExitCode -ne 0){throw "Runner failed $($p.ExitCode)"}}
 foreach($seat in 1,2){$r=Get-Content "$results\p$seat.txt" -Raw;if($r -notlike 'PASS*'){throw $r};Write-Host $r}
 if((Get-Content "$results\p1.txt.child" -Raw) -ne 'child-injected'){throw 'Cross-bitness child did not receive shim'}
 # Exercise quit cleanup while an unrelated application stays alive.
 $hold=New-Object Diagnostics.ProcessStartInfo
 $hold.FileName="$Tools\SeatProbe64.exe";$hold.Arguments='hold "'+$results+'\unrelated.pid"';$hold.UseShellExecute=$false;$hold.CreateNoWindow=$true
 $unrelated=[Diagnostics.Process]::Start($hold)
 try{
  $r=New-Object Diagnostics.ProcessStartInfo
  $r.FileName="$Tools\SDS-NativeRunner.exe";$r.WorkingDirectory=$Tools;$r.UseShellExecute=$false;$r.CreateNoWindow=$true;$r.RedirectStandardInput=$true
  $r.Arguments='"'+$Tools+'\SeatProbe64.exe" "'+$Tools+'" "'+$results+'\cleanup.pid" "hold \"'+$results+'\owned.pid\""'
  $r.EnvironmentVariables['SDS_NATIVE_SEAT']='1';$r.EnvironmentVariables['SDS_NATIVE_TEST']='1';$r.EnvironmentVariables['SDS_NATIVE_LOG']="$results\native.log"
  $owner=[Diagnostics.Process]::Start($r);$processes+=,$owner
  $until=(Get-Date).AddSeconds(15)
  while(!(Test-Path "$results\owned.pid") -and (Get-Date) -lt $until){Start-Sleep -Milliseconds 100}
  if(!(Test-Path "$results\owned.pid")){throw 'Cleanup fixture did not start'}
  $gamePid=[int](Get-Content "$results\owned.pid" -Raw)
  $owner.StandardInput.WriteLine('quit');$owner.StandardInput.Flush()
  if(!$owner.WaitForExit(10000)){throw 'Owned job did not exit'}
  if(Get-Process -Id $gamePid -ErrorAction SilentlyContinue){throw 'Owned game remained after quit'}
  if($unrelated.HasExited){throw 'Unrelated application was interrupted'}
 }finally{if(!$unrelated.HasExited){$unrelated.Kill();[void]$unrelated.WaitForExit(5000)}}
 Write-Host 'Native tests passed: x64/x86 private pads, IPC, UDP, MAC, cross-bitness child injection and owned-only quit cleanup.' 
}finally{foreach($p in $processes){if(!$p.HasExited){$p.StandardInput.WriteLine('quit');[void]$p.WaitForExit(8000);if(!$p.HasExited){$p.Kill()}}}}

