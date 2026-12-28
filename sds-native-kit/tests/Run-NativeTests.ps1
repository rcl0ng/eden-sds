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
 Write-Host 'Native seat tests passed for x64/x86; cross-bitness child injection passed.'
}finally{foreach($p in $processes){if(!$p.HasExited){$p.StandardInput.WriteLine('quit');[void]$p.WaitForExit(8000);if(!$p.HasExited){$p.Kill()}}}}
