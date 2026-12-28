param([Parameter(Mandatory=$true)][string]$Rom)
$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot;$root=Split-Path -Parent $base;$config=Join-Path $base 'config'
. "$PSScriptRoot\Native-Common.ps1"
. "$base\Common.ps1"
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class SDSNativeWindows {
 [StructLayout(LayoutKind.Sequential)] struct State {public uint packet;public ushort buttons;public byte lt,rt;public short lx,ly,rx,ry;}
 [DllImport("xinput1_4.dll")] static extern uint XInputGetState(uint i,out State s);
 public static int Buttons(int n){State s;return XInputGetState((uint)n,out s)==0?s.buttons:-1;}
 public class Window {public int Pid;public long Area;}
 delegate bool Callback(IntPtr w,IntPtr x);
 [DllImport("user32.dll")] static extern bool EnumWindows(Callback cb,IntPtr l);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
 [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr w,uint type);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out uint p);
 [StructLayout(LayoutKind.Sequential)] struct Rect{public int l,t,r,b;}
 [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr w,out Rect r);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr w,System.Text.StringBuilder b,int n);
 public static Window[] Windows(){var list=new List<Window>();EnumWindows((w,x)=>{uint p;Rect r;var cls=new System.Text.StringBuilder(128);GetClassName(w,cls,128);if(IsWindowVisible(w)&&GetWindow(w,4)==IntPtr.Zero&&cls.ToString()!="#32770"&&cls.ToString()!="ConsoleWindowClass"&&GetClientRect(w,out r)&&r.r>100&&r.b>80){GetWindowThreadProcessId(w,out p);list.Add(new Window{Pid=(int)p,Area=(long)r.r*r.b});}return true;},IntPtr.Zero);return list.ToArray();}
}
'@
$lock=$null;$runners=@();$owned=@{};$published=@{};$code=0
function Write-OwnerFile([string]$Name,[int]$Number){
 $file=Join-Path $config $Name
 [IO.File]::WriteAllText($file,[string]$Number,[Text.Encoding]::ASCII);$script:published[$file]=[string]$Number
}
function Get-SeatGamePid($All,$Windows,[int]$Top,[string]$Folder){
 $ids=New-Object 'Collections.Generic.HashSet[int]';[void]$ids.Add($Top)
 do{$added=$false;foreach($p in $All){if($ids.Contains([int]$p.ParentProcessId) -and !$ids.Contains([int]$p.ProcessId)){[void]$ids.Add([int]$p.ProcessId);$added=$true}}}while($added)
 $good=New-Object 'Collections.Generic.HashSet[int]'
 foreach($p in $All){
  if(!$ids.Contains([int]$p.ProcessId) -or !$p.ExecutablePath -or $p.Name -match '^(TeknoParrotUi|SDS-Injector\d+|SDS-NativeRunner)\.exe$'){continue}
  if($p.ExecutablePath.StartsWith($Folder.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){[void]$good.Add([int]$p.ProcessId)}
 }
 $w=$Windows|Where-Object {$good.Contains($_.Pid)}|Sort-Object Area -Descending|Select-Object -First 1
 if($w){return [int]$w.Pid};return 0
}
try{
 $lock=[IO.File]::Open("$config\game.lock",'OpenOrCreate','ReadWrite','None')
 $id=[IO.File]::ReadAllText($Rom).Trim()
 if($id -notmatch '^[A-Za-z0-9_-]+$'){throw 'Invalid arcade entry ID'}
 $manifest=Get-Content "$base\Native-LAN.json" -Raw|ConvertFrom-Json
 $g=@($manifest|Where-Object {$_.id -ceq $id});if($g.Count -ne 1){throw "Native profile not registered: $id"};$g=$g[0]
 Write-NativeLog "Starting ${id}: P1 physical pad 0, P2 physical pad 1; each game sees logical pad 0."
 Initialize-Windows;$seats=@(Get-Seats);$null=Get-SilentDevice
 if($seats.Count -lt 2){throw 'Two SDS displays must be ready'}
 $ready=$false
 for($i=0;$i -lt 60;$i++){
  if((Test-Path "$config\audio.ready") -and (Test-Path "$config\p1.online") -and (Test-Path "$config\p2.online") -and [SDSNativeWindows]::Buttons(0) -ge 0 -and [SDSNativeWindows]::Buttons(1) -ge 0){$ready=$true;break}
  Start-Sleep -Milliseconds 200
 }
 if(!$ready){throw 'Both handheld streams/controllers and silent playback must be ready. Press a gamepad button on each handheld, with mouse mode off.'}
 $source=Get-NativeGameRoot $g.sourceGamePath
 $plans=@()
 foreach($n in 1,2){
  $folder="$root\emulators\SDS-TEKNOPARROT-P$n"
  $ui=Join-Path $folder 'TeknoParrotUi.exe'
  if(!(Test-Path -LiteralPath $ui)){throw "Missing $ui"}
  if(Get-CimInstance Win32_Process -Filter "Name='TeknoParrotUi.exe'"|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($folder+'\',[StringComparison]::OrdinalIgnoreCase)}){throw "Close previous player $n TeknoParrot instance before launching another pair."}
  $dest=Join-Path $folder "Games\$id"
  Assert-NativeOwnedPath $dest $folder
  Copy-NativeGame $source $dest
  $relative=$g.sourceGamePath.Substring($source.Length).TrimStart('\')
  $game=Join-Path $dest $relative
  if(!(Test-Path -LiteralPath $game -PathType Leaf)){throw "Copied executable missing: $game"}
  $profile=Join-Path $folder "UserProfiles\$id.xml"
  [xml]$doc=Get-Content -LiteralPath $profile -Raw
  $doc.GameProfile.GamePath=$game
  if($doc.SelectNodes('//XInputButton/XInputIndex')|Where-Object {$_.InnerText -ne '0'}){throw "Native profile expects a private logical pad 0: $profile"}
  $doc.Save($profile)
  $plans+=@{folder=$folder;ui=$ui;profile=$profile;pidfile="$config\native-p$n.root.pid"}
 }
 foreach($n in 1,2){
  $plan=$plans[$n-1];Remove-Item -LiteralPath $plan.pidfile -Force -ErrorAction SilentlyContinue
  $pi=New-Object Diagnostics.ProcessStartInfo
  $pi.FileName="$base\Native-LAN\SDS-NativeRunner.exe";$pi.WorkingDirectory="$base\Native-LAN";$pi.UseShellExecute=$false;$pi.CreateNoWindow=$true;$pi.RedirectStandardInput=$true
  $arguments='--profile='+$id+'.xml --startMinimized'
  $pi.Arguments='"'+$plan.ui+'" "'+$plan.folder+'" "'+$plan.pidfile+'" "'+$arguments+'"'
  $pi.EnvironmentVariables['SDS_NATIVE_SEAT']=[string]$n
  $pi.EnvironmentVariables['SDS_NATIVE_SEAT_ROOT']=$plan.folder
  $pi.EnvironmentVariables['SDS_NATIVE_LOG']="$config\launcher.log"
  $pi.EnvironmentVariables['SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS']='1'
  $pi.EnvironmentVariables.Remove('SDS_NATIVE_TEST');$pi.EnvironmentVariables.Remove('SDS_XINPUT_TEST');$pi.EnvironmentVariables.Remove('SDS_PROBE_CHILD')
  $runner=[Diagnostics.Process]::Start($pi);$runners+=,$runner
  $timer=[Diagnostics.Stopwatch]::StartNew()
  while(!(Test-Path -LiteralPath $plan.pidfile) -and !$runner.HasExited -and $timer.ElapsedMilliseconds -lt 30000){Start-Sleep -Milliseconds 100}
  if($runner.HasExited -or !(Test-Path -LiteralPath $plan.pidfile)){throw "P$n native runner did not initialize; see NativeLAN lines above in Live Logs."}
  $top=[int][IO.File]::ReadAllText($plan.pidfile)
  $owned[$n]=$top
  Write-OwnerFile "p$n.native.active" $top;Write-OwnerFile "p$n.audio.pid" $top
  Write-NativeLog "P$n UI root PID=$top; audio process-tree capture selected; display=$($seats[$n-1]); waiting for game window."
 }
 $held=[Diagnostics.Stopwatch]::new();$next=[datetime]::MinValue;$start=Get-Date;$gameIds=@{};$released=$false
 while(!$runners[0].HasExited -and !$runners[1].HasExited){
  $buttons=[SDSNativeWindows]::Buttons(0)
  if($buttons -ge 0 -and ($buttons -band 48) -eq 48){if($released){$held.Start();if($held.ElapsedMilliseconds -ge 100){Write-NativeLog 'P1 Select+Start (100 ms): closing owned game trees; RetroBat and SDS retained.';break}}}else{$released=$true;$held.Reset()}
  if((Get-Date) -ge $next){
   $next=(Get-Date).AddSeconds(1)
   if(!(Get-Process SunshineDualScreen -ErrorAction SilentlyContinue)){Write-NativeLog 'Host exited; closing native game trees.';break}
   $all=@(Get-CimInstance Win32_Process);$windows=[SDSNativeWindows]::Windows()
   foreach($n in 1,2){
    $found=Get-SeatGamePid $all $windows $owned[$n] $plans[$n-1].folder
    if($found -and $gameIds[$n] -ne $found){$gameIds[$n]=$found;Write-OwnerFile "p$n.pid" $found;Write-NativeLog "P$n visible game PID=$found registered for native display placement; audio root=$($owned[$n])."}
   }
   if(((Get-Date)-$start).TotalSeconds -gt 180 -and $gameIds.Count -lt 2){throw 'A native game window did not appear on both players within 180 seconds; see shim/child/dialog lines in Live Logs.'}
  }
  Start-Sleep -Milliseconds 25
 }
 foreach($n in 1,2){if($runners[$n-1].HasExited){Write-NativeLog "P$n runner ended code=$($runners[$n-1].ExitCode)"}}
}catch{Write-NativeLog "ERROR line=$($_.InvocationInfo.ScriptLineNumber) $($_.Exception.Message)";$code=1}
finally{
 foreach($p in $runners){try{if(!$p.HasExited){$p.StandardInput.WriteLine('quit');$p.StandardInput.Flush()}}catch{}}
 foreach($p in $runners){try{if(!$p.WaitForExit(10000)){Write-NativeLog "Runner $($p.Id) timed out; stopping owned runner/job only.";$p.Kill();[void]$p.WaitForExit(3000)}}catch{Write-NativeLog "Runner cleanup: $($_.Exception.Message)"}}
 foreach($f in $published.Keys){if((Test-Path -LiteralPath $f) -and [IO.File]::ReadAllText($f).Trim() -eq $published[$f]){Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue}}
 foreach($n in $owned.Keys){$f="$config\native-p$n.root.pid";if((Test-Path -LiteralPath $f) -and [IO.File]::ReadAllText($f).Trim() -eq [string]$owned[$n]){Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue}}
 if($lock){$lock.Dispose()}
 Write-NativeLog "Launcher finished exit=$code; Resume retained."
}
exit $code

