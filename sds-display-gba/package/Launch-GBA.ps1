param([Parameter(Mandatory=$true)][string]$Rom)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Common.ps1"
$lock=$null
$processes=@()
$markers=@{}
$code=0
function Log([string]$message) {
    Add-Content -LiteralPath "$config\launcher.log" -Value "$(Get-Date -Format o) VBA-M $message" -Encoding UTF8
}
try {
    $item=Get-Item -LiteralPath $Rom
    if($item.PSIsContainer -or !$item.FullName.StartsWith('D:\RetroBat\roms\gba2players\',[StringComparison]::OrdinalIgnoreCase) -or
       $item.Extension -notin '.gba','.zip'){throw 'Select a GBA game from the RetroBat Link GBA system.'}
    $lock=[IO.File]::Open("$config\game.lock",'OpenOrCreate','ReadWrite','None')
    $server=Get-Process SunshineDualScreen | Where-Object Path -eq "$PSScriptRoot\SunshineDualScreen.exe" | Select-Object -First 1
    if(!$server){throw 'Start Sunshine Dual Screen first.'}
    Initialize-Windows
    $seats=@(Get-Seats)
    $null=Get-SilentDevice
    if($seats.Count -lt 2 -or !(Test-Path -LiteralPath "$config\audio.ready")){throw 'Two virtual displays and silent playback must be ready.'}
    foreach($seat in 1,2) {
        if(!(Test-Path -LiteralPath "$config\p$seat.online") -or [SDSWindow]::Buttons($seat-1) -lt 0){
            throw "P$seat needs an active Moonlight stream and controller. Press a button with mouse mode off."
        }
    }
    Log "Local IPC cable, ROM=$($item.Name)"
    foreach($seat in 1,2) {
        $dir="$root\emulators\SDS-GBA-P$seat"
        $exe="$dir\visualboyadvance-m.exe"
        if(!(Test-Path -LiteralPath $exe -PathType Leaf)){throw "Missing $exe"}
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName=$exe
        $info.WorkingDirectory=$dir
        $info.UseShellExecute=$false
        $info.CreateNoWindow=$true
        $info.Arguments='--config "{0}" "{1}" GBA/LinkAuto=1 GBA/LinkType=1 GBA/LinkProto=1 preferences/pauseWhenInactive=0' -f "$dir\vbam.ini",$item.FullName
        foreach($setting in 'SDL_JOYSTICK_HIDAPI','SDL_JOYSTICK_DIRECTINPUT','SDL_JOYSTICK_GAMEINPUT','SDL_JOYSTICK_RAWINPUT','SDL_JOYSTICK_WGI'){
            $info.EnvironmentVariables[$setting]='0'
        }
        $info.EnvironmentVariables['SDL_XINPUT_ENABLED']='1'
        $info.EnvironmentVariables['SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS']='1'
        $p=[Diagnostics.Process]::Start($info)
        $processes+=@($p)
        $marker="$config\p$seat.pid"
        [IO.File]::WriteAllText($marker,[string]$p.Id)
        $markers[$marker]=[string]$p.Id
        Log "P$seat PID=$($p.Id), config=$dir\vbam.ini"
        if($seat -eq 1){
            $timer=[Diagnostics.Stopwatch]::StartNew()
            do{
                if($p.HasExited){throw "P1 exited before link startup ($($p.ExitCode))."}
                $p.Refresh()
                Start-Sleep -Milliseconds 100
            }until($p.MainWindowHandle -ne [IntPtr]::Zero -or $timer.ElapsedMilliseconds -ge 5000)
            Start-Sleep -Milliseconds 500
        }
    }
    $held=[Diagnostics.Stopwatch]::new()
    while(!$processes[0].HasExited -and !$processes[1].HasExited -and !$server.HasExited){
        $buttons=[SDSWindow]::Buttons(0)
        if($buttons -ge 0 -and ($buttons -band 48) -eq 48){
            $held.Start()
            if($held.ElapsedMilliseconds -ge 100){Log 'P1 Select+Start';break}
        }else{$held.Reset()}
        Start-Sleep -Milliseconds 25
    }
    foreach($p in $processes){if($p.HasExited){Log "PID $($p.Id) exit=$($p.ExitCode)"}}
}catch{
    Log "ERROR line=$($_.InvocationInfo.ScriptLineNumber) $($_.Exception.Message)"
    $code=1
}finally{
    foreach($p in $processes){try{if(!$p.HasExited){[void]$p.CloseMainWindow()}}catch{}}
    foreach($p in $processes){
        try{if(!$p.WaitForExit(4000)){$p.Kill();[void]$p.WaitForExit(2000)}}catch{}finally{$p.Dispose()}
    }
    foreach($path in $markers.Keys){
        if((Test-Path -LiteralPath $path) -and ([IO.File]::ReadAllText($path) -eq $markers[$path])){
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }
    if($lock){$lock.Dispose()}
    Log 'Pair closed; the SDS session remains available.'
}
exit $code
