param([Parameter(Mandatory=$true)][string]$Rom)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Common.ps1"
. "$PSScriptRoot\Eglantine-Input.ps1"

$room = $null
$lock = $null
$runners = @()
$markers = @{}
$runId = [Guid]::NewGuid().ToString('N')
$pidFiles = @()
$roomPort = 24873
$code = 0

function Note([string]$Message) {
    Add-Content -LiteralPath "$config\launcher.log" -Value "$(Get-Date -Format o) Eglantine $Message" -Encoding UTF8
}

try {
    $item = Get-Item -LiteralPath $Rom
    if ($item.PSIsContainer -or $item.Extension -notin '.xci','.nsp','.nup') {throw 'Choose a Switch 2 game image.'}
    $lock = [IO.File]::Open("$config\game.lock",'OpenOrCreate','ReadWrite','None')
    $server = Get-Process SunshineDualScreen -ErrorAction SilentlyContinue |
        Where-Object Path -eq "$PSScriptRoot\SunshineDualScreen.exe" | Select-Object -First 1
    if (!$server) {throw 'Start Sunshine Dual Screen first.'}
    Initialize-Windows
    if (@(Get-Seats).Count -lt 2) {throw 'Two SDS displays must be available.'}
    $null = Get-SilentDevice
    foreach ($seat in 1,2) {
        if (!(Test-Path -LiteralPath "$config\p$seat.online") -or [SDSWindow]::Buttons($seat-1) -lt 0) {
            throw "P$seat needs an active stream and controller."
        }
    }
    $runnerExe = "$PSScriptRoot\Native-LAN\SDS-NativeRunner.exe"
    if (!(Test-Path -LiteralPath $runnerExe -PathType Leaf)) {throw 'The SDS native input runner is missing.'}
    $plans = @(
        foreach ($seat in 1,2) {
            $directory = "$root\emulators\SDS-NX2-P$seat"
            $portable = Join-Path $directory 'user'
            $app = Join-Path $directory 'eden-cli.exe'
            if (!(Test-Path -LiteralPath $portable -PathType Container) -or
                !(Test-Path -LiteralPath $app -PathType Leaf)) {throw "P$seat portable Eglantine is missing."}
            [pscustomobject]@{Seat=$seat;Root=$directory;User=$portable;App=$app}
        }
    )
    foreach ($hint in 'SDL_DIRECTINPUT_ENABLED','SDL_JOYSTICK_DIRECTINPUT','SDL_JOYSTICK_RAWINPUT',
        'SDL_JOYSTICK_WGI','SDL_JOYSTICK_HIDAPI','SDL_JOYSTICK_GAMEINPUT') {
        [Environment]::SetEnvironmentVariable($hint,'0','Process')
    }
    $env:SDL_XINPUT_ENABLED = '1'
    $env:SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS = '1'
    $roomDir = "$root\emulators\SDS-NX2-Room"
    foreach ($plan in $plans) {Initialize-EglantineInput "$roomDir\InputProbe" $plan.User $plan.Seat}

    if (Get-NetUDPEndpoint -LocalPort $roomPort -ErrorAction SilentlyContinue) {
        throw "UDP port $roomPort is already in use. Close the previous Eglantine room."
    }
    $password = [Guid]::NewGuid().ToString('N')
    $roomInfo = [Diagnostics.ProcessStartInfo]::new()
    $roomInfo.FileName = Join-Path $roomDir 'eden-room.exe'
    $roomPrefix = ''
    if (!(Test-Path -LiteralPath $roomInfo.FileName -PathType Leaf)) {
        $roomInfo.FileName = Join-Path $roomDir 'eglantine.exe'
        $roomPrefix = '--room '
    }
    $roomInfo.WorkingDirectory = $roomDir
    $roomInfo.UseShellExecute = $false
    $roomInfo.CreateNoWindow = $true
    $roomInfo.RedirectStandardInput = $true
    $roomInfo.Arguments = $roomPrefix + ('--room-name SDS-NX2 --preferred-game "Mario Kart World" --bind-address 127.0.0.1 --port {0} --max-members 2 --password {1}' -f $roomPort,$password)
    $room = [Diagnostics.Process]::Start($roomInfo)
    $wait = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($room.HasExited) {throw "The local room exited before listening ($($room.ExitCode)). Check eden-room.log."}
        $endpoints = @(Get-NetUDPEndpoint -LocalPort $roomPort -OwningProcess $room.Id -ErrorAction SilentlyContinue)
        if ($endpoints.Count) {
            if (@($endpoints | Where-Object LocalAddress -ne '127.0.0.1').Count) {throw 'The room did not bind exclusively to localhost.'}
            break
        }
        Start-Sleep -Milliseconds 150
    } while ($wait.ElapsedMilliseconds -lt 9000)
    if (!$endpoints.Count) {throw 'The room never opened the localhost UDP endpoint.'}
    Note "Private room listening on 127.0.0.1:$roomPort"

    foreach ($plan in $plans) {
        $seat = $plan.Seat
        $nickname = if ($seat -eq 1) {'Ronald'} else {'Betty'}
        $pidFile = "$config\nx2-$runId-p$seat.pid"
        $pidFiles += $pidFile
        $info = [Diagnostics.ProcessStartInfo]::new()
        $info.FileName = $runnerExe
        $info.WorkingDirectory = Split-Path $runnerExe -Parent
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardInput = $true
        $arguments = '--multiplayer "{0}:{1}@127.0.0.1:{2}" "{3}"' -f $nickname,$password,$roomPort,$item.FullName
        $info.Arguments = '"{0}" "{1}" "{2}" "{3}"' -f $plan.App,$plan.Root,$pidFile,$arguments.Replace('"','\"')
        $info.EnvironmentVariables['SDS_NATIVE_SEAT'] = [string]$seat
        $info.EnvironmentVariables['SDS_NATIVE_MODE'] = 'input'
        $info.EnvironmentVariables['SDS_NATIVE_SEAT_ROOT'] = $plan.Root
        $info.EnvironmentVariables['SDS_NATIVE_LOG'] = "$config\launcher.log"
        foreach ($flag in 'SDS_NATIVE_TEST','SDS_XINPUT_TEST','SDS_PROBE_CHILD') {$info.EnvironmentVariables.Remove($flag)}
        $runner = [Diagnostics.Process]::Start($info)
        $runners += $runner
        $wait.Restart()
        while (!(Test-Path -LiteralPath $pidFile) -and !$runner.HasExited -and !$room.HasExited -and
               $wait.ElapsedMilliseconds -lt 10000) {Start-Sleep -Milliseconds 100}
        if (!(Test-Path -LiteralPath $pidFile) -or $runner.HasExited -or $room.HasExited) {
            throw "P$seat Eglantine runner did not start. Check the seat's portable log."
        }
        $pidValue = [int][IO.File]::ReadAllText($pidFile).Trim()
        if ($pidValue -le 0) {throw "P$seat returned an invalid emulator PID."}
        $marker = "$config\p$seat.pid"
        [IO.File]::WriteAllText($marker,[string]$pidValue)
        $markers[$marker] = [string]$pidValue
        Note "P$seat PID=$pidValue invited to localhost room as $nickname"
    }
    $held = [Diagnostics.Stopwatch]::new()
    $released = $false
    while (!$runners[0].HasExited -and !$runners[1].HasExited -and !$room.HasExited -and !$server.HasExited) {
        $buttons = [SDSWindow]::Buttons(0)
        if ($buttons -ge 0 -and ($buttons -band 48) -eq 48) {
            if ($released) {
                $held.Start()
                if ($held.ElapsedMilliseconds -ge 100) {Note 'P1 Select+Start';break}
            }
        } else {$released = $true; $held.Reset()}
        Start-Sleep -Milliseconds 25
    }
    foreach ($runner in $runners) {if ($runner.HasExited) {Note "Native runner exited with $($runner.ExitCode)"}}
    if ($room.HasExited) {Note "Room exited with $($room.ExitCode)"}
} catch {
    Note "ERROR $($_.Exception.Message)"
    $code = 1
} finally {
    foreach ($runner in $runners) {
        try {
            if (!$runner.HasExited) {$runner.StandardInput.WriteLine('quit');$runner.StandardInput.Flush()}
        } catch {}
    }
    foreach ($runner in $runners) {
        try {if (!$runner.WaitForExit(6000)) {$runner.Kill();[void]$runner.WaitForExit(2000)}} catch {} finally {$runner.Dispose()}
    }
    if ($room) {
        try {
            if (!$room.HasExited) {
                $room.StandardInput.WriteLine('quit')
                $room.StandardInput.Flush()
                if (!$room.WaitForExit(2000)) {$room.Kill();[void]$room.WaitForExit(2000)}
            }
        } catch {try {if (!$room.HasExited){$room.Kill()}} catch {}} finally {$room.Dispose()}
    }
    foreach ($marker in $markers.Keys) {
        if ((Test-Path -LiteralPath $marker) -and ([IO.File]::ReadAllText($marker).Trim() -eq $markers[$marker])) {
            Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
        }
    }
    foreach ($file in $pidFiles) {Remove-Item -LiteralPath $file,($file+'.members'),($file+'.members.next') -Force -ErrorAction SilentlyContinue}
    if ($lock) {$lock.Dispose()}
    Note 'Game pair and local room closed'
}
exit $code
