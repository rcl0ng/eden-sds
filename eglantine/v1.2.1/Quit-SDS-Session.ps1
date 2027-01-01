param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [ValidateSet('Interactive','Begin','End','Drain')][string]$Action = 'Interactive',
    [string]$Token
)

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$sdsPath = Join-Path $rootPath 'SunshineDualScreen'
$configDir = Join-Path $sdsPath 'config'
$ticketPath = Join-Path $configDir 'moonlight-quit-session.json'
$hostExe = Join-Path $sdsPath 'SunshineDualScreen.exe'
$logPath = Join-Path $configDir 'launcher.log'

function Write-SdsQuitLog([string]$Message) {
    Add-Content -LiteralPath $logPath -Value "$(Get-Date -Format o) QuitSession $Message" -Encoding UTF8
}

function Get-SdsSessionProcesses([switch]$KeepHost) {
    $snapshot = @(Get-CimInstance -ClassName Win32_Process -Property ProcessId,ParentProcessId,CreationDate,Name,ExecutablePath,CommandLine)
    $byId = @{}
    $children = @{}
    foreach ($entry in $snapshot) {
        $processId = [int]$entry.ProcessId
        $parentId = [int]$entry.ParentProcessId
        $byId[$processId] = $entry
        if (!$children.ContainsKey($parentId)) {
            $children[$parentId] = [Collections.Generic.List[object]]::new()
        }
        $children[$parentId].Add($entry)
    }

    $rootPrefix = $rootPath.TrimEnd('\') + '\'
    $hostPrefix = $sdsPath.TrimEnd('\') + '\'
    $hostExe = Join-Path $sdsPath 'SunshineDualScreen.exe'
    $retroBatExe = Join-Path $rootPath 'retrobat.exe'
    $seatExes = @(foreach ($seat in 1,2) {
        Join-Path $rootPath "emulators\SDS-NX2-P$seat\eden-cli.exe"
    })
    $roomExe = Join-Path $rootPath 'emulators\SDS-NX2-Room\SDS-NX2-Room.exe'
    $supervisorPattern = '^(?:Start|Watch)(?:-[^"\r\n]+)?$'
    $workerPattern = '(?i)(?:^|\s)-(?:file|f)\s+"?' + [regex]::Escape($hostPrefix) +
        '(?<script>LinkSession|Start(?:-[^"\r\n]+)?|Watch(?:-[^"\r\n]+)?|Launch-[^"\r\n]+)\.ps1(?:"|\s|$)'
    $roots = [Collections.Generic.Queue[object]]::new()

    foreach ($entry in $snapshot) {
        $path = [string]$entry.ExecutablePath
        $underRoot = $path.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)
        $sdsWorker = $entry.Name -in 'powershell.exe','pwsh.exe' -and $entry.CommandLine -match $workerPattern
        if ($KeepHost -and ($path -eq $hostExe -or
            ($sdsWorker -and $Matches.script -match $supervisorPattern))) { continue }
        if ($path -in $seatExes -or $path -eq $roomExe -or $path -eq $retroBatExe -or
            $path -eq $hostExe -or ($underRoot -and $entry.Name -eq 'emulationstation.exe') -or
            ($path.StartsWith($hostPrefix, [StringComparison]::OrdinalIgnoreCase) -and
             $entry.Name -eq 'SDS-NativeRunner.exe') -or
            $sdsWorker) {
            $roots.Enqueue($entry)
        }
    }

    foreach ($seat in 1,2) {
        $marker = Get-Item -LiteralPath (Join-Path $configDir "p$seat.pid") -ErrorAction SilentlyContinue
        if (!$marker) { continue }
        $markerId = 0
        try { $markerValue = Get-Content -LiteralPath $marker.FullName -TotalCount 1 -ErrorAction Stop }
        catch { continue }
        if (![int]::TryParse([string]$markerValue, [ref]$markerId) -or !$byId.ContainsKey($markerId)) {
            continue
        }
        $entry = $byId[$markerId]
        $path = [string]$entry.ExecutablePath
        if ($entry.CreationDate -and $entry.CreationDate.ToUniversalTime() -le $marker.LastWriteTimeUtc -and
            $path.StartsWith($rootPrefix + 'emulators\', [StringComparison]::OrdinalIgnoreCase)) {
            $roots.Enqueue($entry)
        }
    }

    $owned = @{}
    while ($roots.Count) {
        $entry = $roots.Dequeue()
        $processId = [int]$entry.ProcessId
        if ($owned.ContainsKey($processId) -or !$entry.CreationDate -or $processId -eq $PID) { continue }
        if ($KeepHost -and ($entry.ExecutablePath -eq $hostExe -or
            ($entry.Name -in 'powershell.exe','pwsh.exe' -and $entry.CommandLine -match $workerPattern -and
             $Matches.script -match $supervisorPattern))) { continue }
        $owned[$processId] = $entry
        if (!$children.ContainsKey($processId)) { continue }
        foreach ($child in $children[$processId]) {
            if ($child.CreationDate -and $child.CreationDate -ge $entry.CreationDate) {
                $roots.Enqueue($child)
            }
        }
    }

    # Capture descendants before stopping any parents. End the stream host last.
    $owned.Values | Sort-Object @{Expression={ $_.ExecutablePath -eq $hostExe }}, @{Expression='CreationDate'; Descending=$true}
}


function Stop-SdsSessionProcesses([switch]$KeepHost) {
    foreach ($entry in (Get-SdsSessionProcesses -KeepHost:$KeepHost)) {
        $processId = [int]$entry.ProcessId
        $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if (!$process) { continue }
        try {
            if ($process.HasExited) { continue }
            $start = $process.StartTime.ToUniversalTime()
            if ([Math]::Abs(($start - $entry.CreationDate.ToUniversalTime()).TotalMilliseconds) -gt 1) {
                Write-Warning "Skipped PID $processId because its process identity changed."
                continue
            }
            Stop-Process -InputObject $process -Force -ErrorAction Stop
            if (!$process.WaitForExit(3000)) { throw 'Process exit timed out.' }
            $stopped = "Stopped $($entry.Name) (PID $processId)."
            Write-Host $stopped
            Write-SdsQuitLog $stopped
        } catch {
            if (!$process.HasExited) {
                $message = "PID ${processId}: $($_.Exception.Message)"
                Write-Warning $message
                Write-SdsQuitLog $message
            }
        } finally {
            $process.Dispose()
        }
    }

}

if ($Action -eq 'Interactive') {
    $targets = @(Get-SdsSessionProcesses)
    if (!$targets.Count) {
        Write-Host 'No SDS session processes are running.'
        return
    }
    $targets | Select-Object Name,ProcessId,ExecutablePath | Format-Table -AutoSize | Out-Host
    if ((Read-Host 'Quit the entire SDS session, including RetroBat and both streams? Type YES').Trim() -ne 'YES') {
        Write-Host 'Quit Session canceled.'
        return
    }


}
if ($Action -eq 'Drain') { Start-Sleep -Seconds 3 }

# Serialize an app-end cleanup against a new app start on the same Windows session.
$mutex = [Threading.Mutex]::new($false, 'Local\SDS-Session-Quit')
$held = $false
try {
    try {
        $timeout = if ($Action -eq 'End') { 250 } else { 5000 }
        $held = $mutex.WaitOne($timeout)
    } catch [Threading.AbandonedMutexException] { $held = $true }
    if (!$held) {
        if ($Action -eq 'End' -or $Action -eq 'Drain') { return }
        throw 'An SDS shutdown is already in progress.'
    }

    switch ($Action) {
        'Interactive' {
            Remove-Item -LiteralPath $ticketPath -Force -ErrorAction SilentlyContinue
            Write-SdsQuitLog 'Interactive full-session shutdown'
            Stop-SdsSessionProcesses
        }
        'Begin' {
            $hostProcess = Get-Process -Name SunshineDualScreen -ErrorAction SilentlyContinue |
                Where-Object Path -eq $hostExe | Select-Object -First 1
            if (!$hostProcess) { throw 'The installed Sunshine Dual Screen host is unavailable.' }
            try {
                $state = [ordered]@{
                    Token = [Guid]::NewGuid().ToString('N')
                    HostId = $hostProcess.Id
                    HostStart = [string]$hostProcess.StartTime.ToUniversalTime().Ticks
                }
                [IO.File]::WriteAllText($ticketPath, ($state | ConvertTo-Json -Compress))
                Write-SdsQuitLog "RetroBat Link started, token $($state.Token)"
            } finally { $hostProcess.Dispose() }
        }
        'End' {
            if (!(Test-Path -LiteralPath $ticketPath -PathType Leaf)) { return }
            $state = Get-Content -LiteralPath $ticketPath -Raw | ConvertFrom-Json
            if ($state.Token -notmatch '^[a-fA-F0-9]{32}$') { throw 'Invalid SDS session token.' }

            # Sunshine waits for its Undo command. Run shutdown after that command returns.
            $info = [Diagnostics.ProcessStartInfo]::new()
            $info.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $info.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -Action Drain -Token {2}' -f $PSCommandPath,$rootPath,$state.Token
            $info.WorkingDirectory = $sdsPath
            $info.UseShellExecute = $false
            $info.CreateNoWindow = $true
            $deferred = [Diagnostics.Process]::Start($info)
            $deferred.Dispose()
            Write-SdsQuitLog "RetroBat Link ended, queued app cleanup for token $($state.Token)"
        }
        'Drain' {
            if (!(Test-Path -LiteralPath $ticketPath -PathType Leaf)) { return }
            $state = Get-Content -LiteralPath $ticketPath -Raw | ConvertFrom-Json
            if ($state.Token -ne $Token) {
                Write-SdsQuitLog 'Canceled pending shutdown because a new app session started'
                return
            }
            $hostProcess = Get-Process -Name SunshineDualScreen -ErrorAction SilentlyContinue |
                Where-Object Path -eq $hostExe | Select-Object -First 1
            if ($hostProcess) {
                try {
                    if ($hostProcess.Id -ne $state.HostId -or
                        [string]$hostProcess.StartTime.ToUniversalTime().Ticks -ne $state.HostStart) {
                        Write-SdsQuitLog 'Canceled pending shutdown because the host was replaced'
                        return
                    }
                } finally { $hostProcess.Dispose() }
            }
            Remove-Item -LiteralPath $ticketPath -Force
            Write-SdsQuitLog "App cleanup for token $Token (Sunshine host stays running)"
            Stop-SdsSessionProcesses -KeepHost
        }
    }
} catch {
    Write-SdsQuitLog "ERROR $($_.Exception.Message)"
    throw
} finally {
    if ($held) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
