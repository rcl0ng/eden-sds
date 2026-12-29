param([Parameter(Mandatory=$true)][string]$Rom)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Common.ps1"
$lock=$null
$processes=@()
$markers=@{}
$code=0
$linkStatus=@{}
function Log([string]$message) {
    Add-Content -LiteralPath "$config\launcher.log" -Value "$(Get-Date -Format o) VBA-M $message" -Encoding UTF8
}
function Wait-LinkStatus($Process,[string]$Path,[string]$Prefix,[int]$TimeoutMs) {
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do {
        try { $lines=@(Get-Content -LiteralPath $Path -ErrorAction Stop) }
        catch [System.IO.IOException] { $lines=@() }
        catch [System.Management.Automation.ItemNotFoundException] { $lines=@() }
        $failed=$lines | Where-Object { $_.StartsWith('ERROR') } | Select-Object -First 1
        if($failed){throw $failed}
        if($lines | Where-Object { $_.StartsWith($Prefix) } | Select-Object -First 1){return}
        if($Process.HasExited){throw "VBA-M exited during TCP startup ($($Process.ExitCode))."}
        if($server.HasExited){throw 'SDS exited during TCP startup.'}
        Start-Sleep -Milliseconds 75
    }while($timer.ElapsedMilliseconds -lt $TimeoutMs)
    throw "Timed out waiting for TCP state: $Prefix"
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
    $launchId=[guid]::NewGuid().ToString('N')
    Log "Local TCP cable 127.0.0.1:5738, ROM=$($item.Name)"
    foreach($seat in 1,2) {
        $dir="$root\emulators\SDS-GBA-P$seat"
        $exe="$dir\SDS-Loopback\visualboyadvance-m.exe"
        if(!(Test-Path -LiteralPath $exe -PathType Leaf)){throw "Missing $exe"}
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName=$exe
        $info.WorkingDirectory=$dir
        $info.UseShellExecute=$false
        $info.CreateNoWindow=$true
        $info.Arguments='--config "{0}" "{1}" GBA/LinkAuto=0 GBA/LinkType=1 GBA/LinkProto=0 preferences/pauseWhenInactive=0' -f "$dir\vbam.ini",$item.FullName
        foreach($setting in 'SDL_JOYSTICK_HIDAPI','SDL_JOYSTICK_DIRECTINPUT','SDL_JOYSTICK_GAMEINPUT','SDL_JOYSTICK_RAWINPUT','SDL_JOYSTICK_WGI'){
            $info.EnvironmentVariables[$setting]='0'
        }
        $info.EnvironmentVariables['SDL_XINPUT_ENABLED']='1'
        $info.EnvironmentVariables['SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS']='1'
        $linkStatus[$seat]="$config\gba-tcp-$launchId-p$seat.txt"
        [IO.File]::WriteAllText($linkStatus[$seat],'')
        $info.EnvironmentVariables['SDS_VBAM_TCP_STATUS']=$linkStatus[$seat]
        $info.EnvironmentVariables['SDS_VBAM_TCP_ROLE']=if($seat -eq 1){'server'}else{'client'}
        $p=[Diagnostics.Process]::Start($info)
        $processes+=@($p)
        $marker="$config\p$seat.pid"
        [IO.File]::WriteAllText($marker,[string]$p.Id)
        $markers[$marker]=[string]$p.Id
        Log "P$seat PID=$($p.Id), config=$dir\vbam.ini"
        if($seat -eq 1) {
            Wait-LinkStatus $p $linkStatus[1] 'LISTENING' 12000
            Log 'P1 is listening on 127.0.0.1:5738'
        }
    }
    Wait-LinkStatus $processes[1] $linkStatus[2] 'CONNECTED' 20000
    Wait-LinkStatus $processes[0] $linkStatus[1] 'CONNECTED' 4000
    Log 'TCP cable connected on both seats'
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
    foreach($seat in ($linkStatus.Keys | Sort-Object)){
        $path=$linkStatus[$seat]
        if(Test-Path -LiteralPath $path){
            foreach($line in (Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)){Log "P$seat TCP $line"}
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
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
