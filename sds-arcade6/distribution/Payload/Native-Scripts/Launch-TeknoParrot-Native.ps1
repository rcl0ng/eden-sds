param([Parameter(Mandatory=$true)][string]$Rom,[ValidateSet('arcade','flycast','xenia')][string]$Kind='arcade')
$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot;$root=Split-Path -Parent $base;$config=Join-Path $base 'config'
. "$PSScriptRoot\Native-Common.ps1"
. "$PSScriptRoot\Arcade-ProfileRules.ps1"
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
 [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr w);
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr w,int cmd);
 [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr w,IntPtr after,int x,int y,int cx,int cy,uint flags);
 [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a,uint b,bool attach);
 [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();

 public static int ForegroundPid(){uint p;GetWindowThreadProcessId(GetForegroundWindow(),out p);return (int)p;}

 public static bool RaiseGame(int pid,int frontend){
  IntPtr game=IntPtr.Zero;long best=0;EnumWindows((w,x)=>{uint p;Rect r;GetWindowThreadProcessId(w,out p);if(IsWindowVisible(w)&&GetWindow(w,4)==IntPtr.Zero){if(p==frontend&&frontend!=0)SetWindowPos(w,new IntPtr(1),0,0,0,0,0x0001|0x0002|0x0010);if(p==pid&&GetClientRect(w,out r)){long area=(long)r.r*r.b;if(area>best){best=area;game=w;}}}return true;},IntPtr.Zero);
  return game!=IntPtr.Zero&&SetWindowPos(game,IntPtr.Zero,0,0,0,0,0x0001|0x0002|0x0010|0x0040);
 }
 public static bool FocusLaunch(int pid,int frontend,int root1,int root2){
  IntPtr target=IntPtr.Zero;long best=0;EnumWindows((w,x)=>{uint p;Rect r;GetWindowThreadProcessId(w,out p);if(p==pid&&IsWindowVisible(w)&&GetWindow(w,4)==IntPtr.Zero&&GetClientRect(w,out r)){long area=(long)r.r*r.b;if(area>best){best=area;target=w;}}return true;},IntPtr.Zero);
  if(target==IntPtr.Zero)return false;IntPtr fg=GetForegroundWindow();uint fgPid;uint fgThread=GetWindowThreadProcessId(fg,out fgPid);
  if(fgPid!=0&&fgPid!=pid&&fgPid!=frontend&&fgPid!=root1&&fgPid!=root2)return false;
  // Lower only the verified SDS frontend when it actually owns focus.
  // No hidden frontend, persistent topmost flag, or synthetic clicks.
  if(frontend!=0&&fgPid==frontend)SetWindowPos(fg,new IntPtr(1),0,0,0,0,0x0001|0x0002|0x0010);
  uint mine=GetCurrentThreadId();bool joined=false;
  try{if(fgThread!=0&&fgThread!=mine)joined=AttachThreadInput(mine,fgThread,true);ShowWindowAsync(target,5);SetWindowPos(target,IntPtr.Zero,0,0,0,0,0x0001|0x0002|0x0040);SetForegroundWindow(target);return ForegroundPid()==pid;}
  finally{if(joined)AttachThreadInput(mine,fgThread,false);}
 }
 public static bool Focus(int pid){IntPtr target=IntPtr.Zero;long best=0;EnumWindows((w,x)=>{uint p;Rect r;GetWindowThreadProcessId(w,out p);if(p==pid&&IsWindowVisible(w)&&GetWindow(w,4)==IntPtr.Zero&&GetClientRect(w,out r)){long a=(long)r.r*r.b;if(a>best){best=a;target=w;}}return true;},IntPtr.Zero);return target!=IntPtr.Zero&&SetForegroundWindow(target);}

 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
 [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr w,uint type);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out uint p);
 [StructLayout(LayoutKind.Sequential)] struct Rect{public int l,t,r,b;}
 [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr w,out Rect r);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr w,System.Text.StringBuilder b,int n);
 public static Window[] Windows(){var list=new List<Window>();EnumWindows((w,x)=>{uint p;Rect r;var cls=new System.Text.StringBuilder(128);GetClassName(w,cls,128);if(IsWindowVisible(w)&&GetWindow(w,4)==IntPtr.Zero&&cls.ToString()!="#32770"&&cls.ToString()!="ConsoleWindowClass"&&GetClientRect(w,out r)&&r.r>100&&r.b>80){GetWindowThreadProcessId(w,out p);list.Add(new Window{Pid=(int)p,Area=(long)r.r*r.b});}return true;},IntPtr.Zero);return list.ToArray();}
}
'@
$lock=$null;$runners=@();$owned=@{};$published=@{};$code=0;$stopReason="runner-ended";$runId=[guid]::NewGuid().ToString("N");$gameHandles=@{};$gameGone=@{}
function Write-OwnerFile([string]$Name,[int]$Number){
 $file=Join-Path $config $Name
 [IO.File]::WriteAllText($file,[string]$Number,[Text.Encoding]::ASCII);$script:published[$file]=[string]$Number
}
function Get-SeatGamePid($All,$Windows,[int]$Top,[string]$Folder,[string]$MembershipFile=""){
 $ids=New-Object 'Collections.Generic.HashSet[int]';[void]$ids.Add($Top)
 do{$added=$false;foreach($p in $All){if($ids.Contains([int]$p.ParentProcessId) -and !$ids.Contains([int]$p.ProcessId)){[void]$ids.Add([int]$p.ProcessId);$added=$true}}}while($added)
 if($MembershipFile -and (Test-Path -LiteralPath $MembershipFile)){
  try{$members=@([IO.File]::ReadAllLines($MembershipFile));if($members.Count -gt 0 -and $members[0] -eq [string]$Top){foreach($item in $members|Select-Object -Skip 1){$number=0;if([int]::TryParse($item,[ref]$number) -and $number -gt 0){[void]$ids.Add($number)}}}}catch{}
 }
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
 if($Kind -in 'flycast','xenia'){
  $id=$Kind;$mode='input';[string]$sourceGame=(Get-Item -LiteralPath $Rom -ErrorAction Stop).FullName
  if($Kind -eq 'flycast' -and [IO.Path]::GetExtension($sourceGame) -notin '.chd','.gdi','.cdi','.cue','.iso'){throw 'Use an actual Dreamcast game image'}
 }else{
  $extension=[IO.Path]::GetExtension($Rom)
  if($extension -ieq '.xml'){
   [xml]$selected=Get-Content -LiteralPath $Rom -Raw -Encoding UTF8
   [string]$id=$selected.SelectSingleNode('/GameProfile/ProfileName').InnerText
   $nativeRows=Get-Content "$base\Native-LAN.json" -Raw|ConvertFrom-Json
   $coreRows=Get-Content "$base\TeknoParrot-SDS.json" -Raw|ConvertFrom-Json
   $mode=if(@($nativeRows|Where-Object {$_.id -ceq $id}).Count -eq 1){'native'}elseif(@($coreRows|Where-Object {$_.id -ceq $id}).Count -eq 1){'core'}else{throw 'XML does not identify a configured SDS game'}
   Write-NativeLog "Known XML entry $Rom resolved to SDS $id ($mode); using the separate P1/P2 profiles."
  }else{$id=[IO.File]::ReadAllText($Rom).Trim()}
  if($id -notmatch '^[A-Za-z0-9_-]+$'){throw 'Invalid arcade entry ID'}
  if($extension -ine '.xml'){$mode=if([IO.Path]::GetExtension($Rom) -ieq '.sdsarcade'){'core'}elseif([IO.Path]::GetExtension($Rom) -ieq '.sdsnative'){'native'}else{throw 'Unsupported arcade launcher entry extension'}}
  $manifestPath=if($mode -eq 'core'){"$base\TeknoParrot-SDS.json"}else{"$base\Native-LAN.json"}
  $manifest=Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8|ConvertFrom-Json
  $g=Get-ArcadeEntryRecord $manifest $id
  $raw=if($mode -eq 'core'){$g.gamePath}else{$g.sourceGamePath}
  if($raw -isnot [string] -or [string]::IsNullOrWhiteSpace($raw)){throw 'Manifest game path must be one nonempty string'}
  [string]$sourceGame=[IO.Path]::GetFullPath($raw)
 }
 if(!(Test-Path -LiteralPath $sourceGame -PathType Leaf)){throw "Missing source game file: $sourceGame"}
 Write-NativeLog "Starting ${id}: P1 physical pad 0, P2 physical pad 1; mode=$mode (each instance sees private pad 0; network mode retained)."
 Initialize-Windows;$seats=@(Get-Seats);$null=Get-SilentDevice
 if($seats.Count -lt 2){throw 'Two SDS displays must be ready'}
 $ready=$false
 for($i=0;$i -lt 60;$i++){
  if((Test-Path "$config\audio.ready") -and (Test-Path "$config\p1.online") -and (Test-Path "$config\p2.online") -and [SDSNativeWindows]::Buttons(0) -ge 0 -and [SDSNativeWindows]::Buttons(1) -ge 0){$ready=$true;break}
  Start-Sleep -Milliseconds 200
 }
 if(!$ready){throw 'Both handheld streams/controllers and silent playback must be ready. Press a gamepad button on each handheld, with mouse mode off.'}
 $source=if($mode -eq 'native'){Get-NativeGameRoot $sourceGame}else{''}
 $plans=@()
 foreach($n in 1,2){
  $folder=if($Kind -eq 'flycast'){"$root\emulators\SDS-DC-P$n"}elseif($Kind -eq 'xenia'){"$root\emulators\SDS-X360-P$n"}else{"$root\emulators\SDS-TEKNOPARROT-P$n"}
  $image=if($Kind -eq 'flycast'){'flycast.exe'}elseif($Kind -eq 'xenia'){'xenia_canary_netplay.exe'}else{'TeknoParrotUi.exe'}
  $ui=Join-Path $folder $image
  if(!(Test-Path -LiteralPath $ui)){throw "Missing $ui"}
  if(Get-CimInstance Win32_Process -Filter "Name='$image'"|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($folder+'\',[StringComparison]::OrdinalIgnoreCase)}){throw "Close previous player $n TeknoParrot instance before launching another pair."}
  [string]$executablePath=$sourceGame
  if($mode -eq 'native'){
   [string]$dest=Join-Path $folder "Games\$id"
   Assert-NativeOwnedPath $dest $folder
   Copy-NativeGame $source $dest $seats[0] $n
   [string]$relative=$sourceGame.Substring($source.Length).TrimStart('\')
   $executablePath=[IO.Path]::Combine($dest,$relative)
   if(!(Test-Path -LiteralPath $executablePath -PathType Leaf)){throw "Copied executable missing: $executablePath"}
  }
  $profile=''
  if($Kind -eq 'flycast'){
   Set-FlycastSeatConfig (Join-Path $folder 'emu.cfg')
   Write-NativeLog "P$n Flycast: private logical XInput 0 -> physical slot $($n-1); SDL XInput only; Dreamcast port A; original network retained."
  }elseif($Kind -eq 'xenia'){
   $profile=Join-Path $folder 'xenia-canary-netplay.config.toml'
   if(!(Test-Path -LiteralPath $profile -PathType Leaf)){throw "Missing Xenia config: $profile"}
   Write-NativeLog "P$n Xenia: state, keystrokes and rumble private pad 0 -> physical slot $($n-1); network settings retained."
  }else{
   $profile=Join-Path $folder "UserProfiles\$id.xml"
   [xml]$doc=Get-Content -LiteralPath $profile -Raw -Encoding UTF8
   Set-ArcadeProfilePath $doc $executablePath
   Set-ArcadeFullscreen $doc
   $repair=Repair-ArcadeProfile $doc
   Write-NativeLog "P$n profile normalization: $repair; current widescreen selections retained."
   $expectedIndex=0
   if($doc.SelectNodes('//XInputButton/XInputIndex')|Where-Object {[int]$_.InnerText -ne $expectedIndex}){throw "Profile input index mismatch P$n mode=$mode expected=$expectedIndex"}
   Write-NativeLog "P$n profile=$profile executable=$executablePath value-type=$($executablePath.GetType().FullName) mode=$mode"
   $doc.Save($profile)
  }
  $plans+=@{folder=$folder;ui=$ui;profile=$profile;pidfile="$config\native-p$n.root.pid"}
 }
 foreach($n in 1,2){
  $plan=$plans[$n-1];Remove-Item -LiteralPath $plan.pidfile,($plan.pidfile+".members"),($plan.pidfile+".members.next") -Force -ErrorAction SilentlyContinue
  $pi=New-Object Diagnostics.ProcessStartInfo
  $pi.FileName="$base\Native-LAN\SDS-NativeRunner.exe";$pi.WorkingDirectory="$base\Native-LAN";$pi.UseShellExecute=$false;$pi.CreateNoWindow=$true;$pi.RedirectStandardInput=$true
  $arguments=if($Kind -eq 'flycast'){'"'+$sourceGame+'"'}elseif($Kind -eq 'xenia'){'--config="'+$plan.profile+'" --network_mode=1 --storage_root="'+$plan.folder+'" --target="'+$sourceGame+'"'}else{'--profile='+$id+'.xml --startMinimized'}
  $pi.Arguments='"'+$plan.ui+'" "'+$plan.folder+'" "'+$plan.pidfile+'" "'+$arguments.Replace('"','\"')+'"'
  $pi.EnvironmentVariables['SDS_NATIVE_SEAT']=[string]$n
  $pi.EnvironmentVariables['SDS_NATIVE_MODE']=if($mode -eq 'core'){'core-input'}else{$mode}
  $pi.EnvironmentVariables['SDS_NATIVE_SEAT_ROOT']=$plan.folder
  $pi.EnvironmentVariables['SDS_NATIVE_LOG']="$config\launcher.log"
  $pi.EnvironmentVariables['SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS']='1'
  if($Kind -eq 'flycast'){
   foreach($name in 'SDL_DIRECTINPUT_ENABLED','SDL_JOYSTICK_RAWINPUT','SDL_JOYSTICK_WGI','SDL_JOYSTICK_HIDAPI'){$pi.EnvironmentVariables[$name]='0'}
   $pi.EnvironmentVariables['SDL_XINPUT_ENABLED']='1'
  }
  $pi.EnvironmentVariables.Remove('SDS_NATIVE_TEST');$pi.EnvironmentVariables.Remove('SDS_XINPUT_TEST');$pi.EnvironmentVariables.Remove('SDS_PROBE_CHILD')
  $runner=[Diagnostics.Process]::Start($pi);$runners+=,$runner
  $timer=[Diagnostics.Stopwatch]::StartNew()
  while(!(Test-Path -LiteralPath $plan.pidfile) -and !$runner.HasExited -and $timer.ElapsedMilliseconds -lt 30000){Start-Sleep -Milliseconds 100}
  if($runner.HasExited -or !(Test-Path -LiteralPath $plan.pidfile)){throw "P$n native runner did not initialize; see NativeLAN lines above in Live Logs."}
  $top=[int][IO.File]::ReadAllText($plan.pidfile)
  $owned[$n]=$top
  if($Kind -eq 'arcade'){Write-OwnerFile "p$n.native.active" $top};Write-OwnerFile "p$n.audio.pid" $top
  if($Kind -in 'flycast','xenia'){Write-OwnerFile "p$n.pid" $top}
  Write-NativeLog "P$n UI root PID=$top; audio process-tree capture selected; display=$($seats[$n-1]); waiting for game window."
 }
 $held=[Diagnostics.Stopwatch]::new();$next=[datetime]::MinValue;$start=Get-Date;$gameIds=@{};$released=$false;$focusDone=$false;$focusAfter=[datetime]::MaxValue;$focusAttempts=0;$nextTelemetry=[datetime]::MinValue;$cpuPrevious=@{}
 :PairLoop while(!$runners[0].HasExited -and !$runners[1].HasExited){
  $buttons=[SDSNativeWindows]::Buttons(0)
  if($buttons -ge 0 -and ($buttons -band 48) -eq 48){if($released){$held.Start();if($held.ElapsedMilliseconds -ge 100){$stopReason='P1 Select+Start';Write-NativeLog 'P1 Select+Start (100 ms): closing owned game trees; RetroBat and SDS retained.';break}}}else{$released=$true;$held.Reset()}
  if((Get-Date) -ge $next){
   $next=(Get-Date).AddSeconds(1)
   if(!(Get-Process SunshineDualScreen -ErrorAction SilentlyContinue)){$stopReason='host exited';Write-NativeLog 'Host exited; closing native game trees.';break}
   $all=@(Get-CimInstance Win32_Process);$windows=[SDSNativeWindows]::Windows()
   foreach($n in 1,2){
    $found=Get-SeatGamePid $all $windows $owned[$n] $plans[$n-1].folder ($plans[$n-1].pidfile+".members")
    if($found -and $gameIds[$n] -ne $found){
     if($gameHandles.ContainsKey($n)){$previous=$gameHandles[$n];try{if($previous.HasExited){Write-NativeLog "P$n prior game PID=$($previous.Id) exited code=$($previous.ExitCode); new game handoff PID=$found"}}catch{};$previous.Dispose()}
     try{$processHandle=[Diagnostics.Process]::GetProcessById($found);$null=$processHandle.Handle;$gameHandles[$n]=$processHandle;$gameGone.Remove($n)}catch{}
     $gameIds[$n]=$found;Write-OwnerFile "p$n.pid" $found;if($Kind -eq 'arcade' -and $mode -eq 'native'){Write-OwnerFile "p$n.audio.pid" $found;Write-NativeLog "P$n native audio target switched UI=$($owned[$n]) -> actual game PID=$found (game process tree)."}
     Write-NativeLog "P$n visible game PID=$found registered for native display placement; audio target=$((Get-Content "$config\p$n.audio.pid" -Raw).Trim()).";if($n -eq 1){$focusAfter=(Get-Date).AddMilliseconds(600)}}
    if($gameHandles.ContainsKey($n)){
     try{if($gameHandles[$n].HasExited){if(!$gameGone.ContainsKey($n)){$gameGone[$n]=Get-Date;Write-NativeLog "P$n game PID=$($gameHandles[$n].Id) exited code=$($gameHandles[$n].ExitCode); waiting up to 5 seconds for an owned game handoff."};if(((Get-Date)-$gameGone[$n]).TotalSeconds -ge 5){$stopReason="P$n game exited";break PairLoop}}}catch{}
    }
    if($n -eq 1 -and $found -and !$focusDone -and (Get-Date) -ge $focusAfter){
     $focusAttempts++;$fg=[SDSNativeWindows]::ForegroundPid()
     if($Kind -eq 'arcade'){
      $front=@($all|Where-Object {$_.Name -eq 'emulationstation.exe' -and $_.ExecutablePath -and $_.ExecutablePath.StartsWith($root.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)}|Select-Object -First 1)
      $frontPid=if($front.Count){[int]$front[0].ProcessId}else{0}
      $raised=[SDSNativeWindows]::RaiseGame($found,$frontPid);Write-NativeLog "P1 launch stacking PID=$found above frontend=$frontPid result=$raised; no activation."
      $allow=@(0,$found,$frontPid,[int]$owned[1],[int]$owned[2]) -contains $fg
      if(!$allow){$focusDone=$true;Write-NativeLog "P1 launch handoff deferred: desktop PID=$fg owns focus; stacking only, no focus change."}
      else{$focused=[SDSNativeWindows]::FocusLaunch($found,$frontPid,[int]$owned[1],[int]$owned[2]);Write-NativeLog "P1 launch handoff attempt=$focusAttempts PID=$found foreground-before=$fg result=$focused";if($focused -or $focusAttempts -ge 6){$focusDone=$true}else{$focusAfter=(Get-Date).AddSeconds(1)}}
     }else{$focusDone=$true;$focused=[SDSNativeWindows]::Focus($found);Write-NativeLog "P1 foreground handoff PID=$found result=$focused"}
    }
    if($Kind -eq 'arcade' -and $found -and (Get-Date) -ge $nextTelemetry){
     try{$process=Get-Process -Id $found -ErrorAction Stop;$cpu=$process.TotalProcessorTime.TotalMilliseconds;$delta=if($cpuPrevious.ContainsKey($n)){$cpu-[double]$cpuPrevious[$n]}else{-1};$cpuPrevious[$n]=$cpu
      $waits=@($process.Threads|Where-Object {$_.ThreadState -eq 'Wait'}|Group-Object WaitReason|ForEach-Object {"$($_.Name):$($_.Count)"}) -join ','
      Write-NativeLog "P$n game-health PID=$found CPU-delta-ms=$delta responding=$($process.Responding) threads=$($process.Threads.Count) waits=$waits foreground=$([SDSNativeWindows]::ForegroundPid()) (low CPU alone does not prove a hang)."
     }catch{Write-NativeLog "P$n game-health unavailable: $($_.Exception.Message)"}
    }
   }
   if((Get-Date) -ge $nextTelemetry){$nextTelemetry=(Get-Date).AddSeconds(5)}
   if(((Get-Date)-$start).TotalSeconds -gt 300 -and $gameIds.Count -lt 2){throw 'A native game window did not appear on both players within 300 seconds; see shim/child/dialog lines in Live Logs.'}
  }
  Start-Sleep -Milliseconds 25
 }
 foreach($n in 1,2){if($runners[$n-1].HasExited){Write-NativeLog "P$n runner ended code=$($runners[$n-1].ExitCode)"}}
}catch{$stopReason="exception: $($_.Exception.Message)";Write-NativeLog "ERROR line=$($_.InvocationInfo.ScriptLineNumber) $($_.Exception.Message)";$code=1}
finally{
 $exitRows=@(foreach($n in $owned.Keys){
  $handle=$gameHandles[$n];$exited=$null;$exit=$null;try{if($handle){$exited=$handle.HasExited;if($exited){$exit=$handle.ExitCode}}}catch{}
  [pscustomobject]@{Seat=$n;UIRoot=$owned[$n];GamePID=if($handle){$handle.Id}else{$null};GameExited=$exited;GameExitCode=$exit;RunnerExited=if($runners.Count -ge $n){$runners[$n-1].HasExited}else{$null}}
 })
 $record=[pscustomobject]@{UTC=[datetime]::UtcNow.ToString('o');Run=$runId;Reason=$stopReason;Seats=$exitRows}
 $json=$record|ConvertTo-Json -Depth 5 -Compress
 Write-NativeLog "Pair exit before cleanup: $json"
 try{[IO.File]::AppendAllText("$config\arcade-exits.jsonl",$json+"`r`n",[Text.UTF8Encoding]::new($false))}catch{}
 foreach($p in $runners){try{if(!$p.HasExited){$p.StandardInput.WriteLine('quit');$p.StandardInput.Flush()}}catch{}}
 foreach($p in $runners){try{if(!$p.WaitForExit(10000)){Write-NativeLog "Runner $($p.Id) timed out; stopping owned runner/job only.";$p.Kill();[void]$p.WaitForExit(3000)}}catch{Write-NativeLog "Runner cleanup: $($_.Exception.Message)"}}
 foreach($f in $published.Keys){if((Test-Path -LiteralPath $f) -and [IO.File]::ReadAllText($f).Trim() -eq $published[$f]){Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue}}
 foreach($n in $owned.Keys){$f="$config\native-p$n.root.pid";if((Test-Path -LiteralPath $f) -and [IO.File]::ReadAllText($f).Trim() -eq [string]$owned[$n]){Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue}}
 foreach($handle in $gameHandles.Values){$handle.Dispose()}
 if($lock){$lock.Dispose()}
 Write-NativeLog "Launcher finished exit=$code; Resume retained."
}
exit $code


