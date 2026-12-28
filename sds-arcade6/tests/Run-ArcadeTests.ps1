param([string]$Tools,[switch]$Managed)
$ErrorActionPreference='Stop';$Tools=(Resolve-Path $Tools).Path
$kind=if($Managed){'managed'}else{'native'};$root=Join-Path $Tools ('arcade-tests-'+$kind);New-Item -ItemType Directory -Force $root|Out-Null
$processes=@();$stock=$null
function Start-Probe($Exe,$Dir,$PidFile,$ChildArguments,$Seat,$Mode,$Bits){
 $p=New-Object Diagnostics.ProcessStartInfo
 $p.FileName="$Tools\SDS-NativeRunner.exe";$p.WorkingDirectory=$Tools;$p.UseShellExecute=$false;$p.CreateNoWindow=$true;$p.RedirectStandardInput=$true
 $p.Arguments='"'+$Exe+'" "'+$Dir+'" "'+$PidFile+'" "'+$ChildArguments.Replace('"','\"')+'"'
 $p.EnvironmentVariables['SDS_NATIVE_SEAT']=[string]$Seat;$p.EnvironmentVariables['SDS_NATIVE_MODE']=$Mode
 $p.EnvironmentVariables['SDS_NATIVE_TEST']='1';$p.EnvironmentVariables['SDS_NATIVE_SEAT_ROOT']=$Dir
 $p.EnvironmentVariables['SDS_NATIVE_LOG']="$root\native.log";$p.EnvironmentVariables['SDS_XINPUT_TEST']="$Tools\PadFixture$Bits.dll"
 return [Diagnostics.Process]::Start($p)
}
try{
 if(!$Managed){foreach($mode in 'input','core','core-input'){
  $runs=@();foreach($seat in 1,2){$bits=if($seat -eq 1){64}else{32};$out="$root\$mode-$seat.txt";$p=Start-Probe "$Tools\SeatProbe$bits.exe" $Tools "$root\$mode-$seat.pid" "$mode $seat `"$out`"" $seat $mode $bits;$processes+=,$p;$runs+=,$p}
  foreach($p in $runs){if(!$p.WaitForExit(20000) -or $p.ExitCode){throw "$mode runner failed"}}
  foreach($seat in 1,2){$r=Get-Content "$root\$mode-$seat.txt" -Raw;if($r -notlike 'PASS*'){throw $r};Write-Host $r}
 }
 }
 $stockDir="$root\Stock";New-Item -ItemType Directory -Force $stockDir|Out-Null
 Copy-Item "$Tools\SeatProbe64.exe" "$stockDir\TeknoParrotUi.exe"
 $pi=New-Object Diagnostics.ProcessStartInfo;$pi.FileName="$stockDir\TeknoParrotUi.exe";$pi.Arguments='hold "'+$root+'\stock.pid"';$pi.UseShellExecute=$false;$pi.CreateNoWindow=$true;$stock=[Diagnostics.Process]::Start($pi)
 foreach($seat in 1,2){
  $bits=if($seat -eq 1){64}else{32};$folder="$root\emulators\SDS-TEKNOPARROT-P$seat";$control="$root\control$seat"
  New-Item -ItemType Directory -Force $folder,$control|Out-Null
  $fixture=if($Managed){"$Tools\ManagedUi$bits.exe"}else{"$Tools\SeatProbe$bits.exe"};Copy-Item $fixture "$folder\TeknoParrotUi.exe"
  Set-Content "$control\stock.pid" $stock.Id
  $p=Start-Probe "$folder\TeknoParrotUi.exe" $folder "$root\ui$seat.pid" "ui `"$control`" `"$root\ui$seat.txt`"" $seat 'core' $bits;$processes+=,$p
 }
 $until=(Get-Date).AddSeconds(20)
 while((!(Test-Path "$root\ui1.pid") -or !(Test-Path "$root\ui2.pid")) -and (Get-Date) -lt $until){Start-Sleep -Milliseconds 100}
 Copy-Item "$root\ui2.pid" "$root\control1\other.pid";Copy-Item "$root\ui1.pid" "$root\control2\other.pid"
 foreach($seat in 1,2){
  while(!(Test-Path "$root\ui$seat.txt") -and (Get-Date) -lt $until){Start-Sleep -Milliseconds 100}
  $r=Get-Content "$root\ui$seat.txt" -Raw;if($r -notlike 'PASS*'){throw $r};Write-Host $r
 }
 if($stock.HasExited){throw 'Stock UI was interrupted'}
 Write-Host 'Arcade tests passed: both bitnesses; UI seat isolation; stock UI retained; core network/pads unchanged; input-only named and ordinal XInput routing.'
}finally{
 foreach($p in $processes){if(!$p.HasExited){$p.StandardInput.WriteLine('quit');$p.StandardInput.Flush();if(!$p.WaitForExit(8000)){$p.Kill()}}}
 if($stock -and !$stock.HasExited){$stock.Kill();[void]$stock.WaitForExit(5000)}
}
