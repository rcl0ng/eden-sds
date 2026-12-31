function ConvertTo-BaseSdsLauncher([string]$Source) {
    if ($Source.Contains('# SDS matched Eglantine launcher v1')) { return $Source }
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    function Set-LauncherFragment([string]$Before, [string]$After) {
        $Before = $Before.Replace("`r`n", "`n")
        $After = $After.Replace("`r`n", "`n")
        $first = $text.IndexOf($Before, [StringComparison]::Ordinal)
        if ($first -lt 0 -or $first -ne $text.LastIndexOf($Before, [StringComparison]::Ordinal)) {
            throw "This SDS launcher layout differs from the supported version. Missing or ambiguous anchor: $Before"
        }
        return $text.Replace($Before, $After)
    }

    $text = Set-LauncherFragment '$roomPort = 24873' @'
$roomPort = 24873
# SDS matched Eglantine launcher v1
$sdsTuning = [pscustomobject]@{
    LegacyRoom = $false
    ReadyStagger = $false
    PipelineWorkers = $false
    BackgroundShaders = $false
    PressureEviction = $false
    ReadOnlySeed = $false
}
$tuningPath = Join-Path $config 'eglantine-sds-lab.json'
if (Test-Path -LiteralPath $tuningPath -PathType Leaf) {
    $storedTuning = Get-Content -LiteralPath $tuningPath -Raw | ConvertFrom-Json
    foreach ($property in $sdsTuning.PSObject.Properties) {
        $stored = $storedTuning.PSObject.Properties[$property.Name]
        if ($stored -and $stored.Value -is [bool]) { $property.Value = $stored.Value }
    }
}
$traceFolder = Join-Path $config "eglantine-sessions\$runId"
$readyPath = Join-Path $traceFolder 'p1.ready'
'@
    $text = Set-LauncherFragment '    $password = [Guid]::NewGuid().ToString(''N'')' @'
    $password = [Guid]::NewGuid().ToString('N')
    $null = New-Item -ItemType Directory -Path $traceFolder -Force
    $roomMode = if ($sdsTuning.LegacyRoom) { 'legacy' } else { 'matched' }
    Note "Session $runId room=$roomMode diagnostics=$traceFolder"
'@
    $text = Set-LauncherFragment @'
    $roomInfo.Arguments = $password
    $room = [Diagnostics.Process]::Start($roomInfo)
'@ @'
    if ($sdsTuning.LegacyRoom) {
        $roomInfo.Arguments = $password
    } else {
        $roomInfo.FileName = $plans[0].App
        $roomInfo.Arguments = '--sds-matched-room'
        $roomInfo.EnvironmentVariables['SDS_MATCHED_ROOM_PASSWORD'] = $password
        $roomInfo.EnvironmentVariables['SDS_ROOM_TRACE'] = Join-Path $traceFolder 'room.log'
    }
    $room = [Diagnostics.Process]::Start($roomInfo)
'@
    $text = Set-LauncherFragment '        $info.EnvironmentVariables[''SDS_NATIVE_LOG''] = "$config\launcher.log"' @'
        $info.EnvironmentVariables['SDS_NATIVE_LOG'] = "$config\launcher.log"
        $info.EnvironmentVariables['SDS_ROOM_TRACE'] = Join-Path $traceFolder "p$seat.log"
        if ($seat -eq 1 -and $sdsTuning.ReadyStagger) {
            $info.EnvironmentVariables['SDS_FIRST_FRAME_FILE'] = $readyPath
        }
        if ($sdsTuning.PressureEviction) {
            $info.EnvironmentVariables['SDS_PRESSURE_PIPELINE_EVICTION'] = '1'
        }
        if ($sdsTuning.ReadOnlySeed) {
            $romStamp = '{0}|{1}|{2}' -f $item.FullName, $item.Length, $item.LastWriteTimeUtc.Ticks
            $appStamp = (Get-FileHash -LiteralPath $plan.App -Algorithm SHA256).Hash
            $hash = [Security.Cryptography.SHA256]::Create()
            try {
                $seedKey = [BitConverter]::ToString($hash.ComputeHash(
                    [Text.Encoding]::UTF8.GetBytes("$appStamp|$romStamp"))).Replace('-', '')
            } finally { $hash.Dispose() }
            $info.EnvironmentVariables['SDS_PIPELINE_CACHE_SEED'] = Join-Path $config "eglantine-cache-seeds\$seedKey"
        }
'@
    $text = Set-LauncherFragment '        $runner = [Diagnostics.Process]::Start($info)' @'
        if ($sdsTuning.PipelineWorkers) {
            $info.EnvironmentVariables['SDS_CAP_PIPELINE_BUILDERS'] = '1'
        }
        if ($sdsTuning.BackgroundShaders) {
            $info.EnvironmentVariables['SDS_BACKGROUND_SHADER_MUTEX'] = "Local\SDS-Eglantine-$runId-Background"
        }
        $runner = [Diagnostics.Process]::Start($info)
'@
    $text = Set-LauncherFragment '        Note "P$seat PID=$pidValue invited to localhost room as $nickname"' @'
        Note "P$seat PID=$pidValue invited to localhost room as $nickname"
        if ($seat -eq 1 -and $sdsTuning.ReadyStagger) {
            $wait.Restart()
            while (!(Test-Path -LiteralPath $readyPath) -and !$runner.HasExited -and !$room.HasExited -and
                   !$server.HasExited -and $wait.ElapsedMilliseconds -lt 45000) {
                Start-Sleep -Milliseconds 100
            }
            if ($runner.HasExited -or $room.HasExited -or $server.HasExited) {
                throw 'The session exited while waiting for P1 frames.'
            }
            $milestone = if (Test-Path -LiteralPath $readyPath) { 'P1 presented 120 frames' } else { 'P1 readiness fallback' }
            Note "$milestone after $($wait.ElapsedMilliseconds) ms"
        }
'@
    $text = Set-LauncherFragment '    $held = [Diagnostics.Stopwatch]::new()' @'
    if (!$sdsTuning.LegacyRoom) {
        $wait.Restart()
        $accepted = 0
        $roomTrace = Join-Path $traceFolder 'room.log'
        while ($wait.ElapsedMilliseconds -lt 20000 -and !$room.HasExited -and
               !$runners[0].HasExited -and !$runners[1].HasExited -and $accepted -lt 2) {
            if (Test-Path -LiteralPath $roomTrace) {
                try {
                    $accepted = @(Select-String -LiteralPath $roomTrace -SimpleMatch 'member-register' -ErrorAction Stop).Count
                } catch [IO.IOException] {}
            }
            if ($accepted -lt 2) { Start-Sleep -Milliseconds 150 }
        }
        Note "Matched room accepted $accepted/2 registrations after $($wait.ElapsedMilliseconds) ms"
    }
    $held = [Diagnostics.Stopwatch]::new()
'@
    $text = Set-LauncherFragment '    foreach ($runner in $runners) {if ($runner.HasExited) {Note "Native runner exited with $($runner.ExitCode)"}}' @'
    for ($index = 0; $index -lt $runners.Count; $index++) {
        if ($runners[$index].HasExited) { Note "P$($index + 1) runner exited with $($runners[$index].ExitCode)" }
    }
    if ($server.HasExited) { Note "Sunshine exited with $($server.ExitCode)" }
'@
    return $text.Replace("`n", $newline)
}

function ConvertTo-MatchedSdsLauncher([string]$Source) {
    $base = ConvertTo-BaseSdsLauncher $Source
    if ($base.Contains('# SDS dual tuning v2')) { return $base }
    $newline = if ($base.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $base.Replace("`r`n", "`n")
    $defaults = @'
    # SDS dual tuning v2
    MatchDynamic = $false
    NvnWorkers = $false
    GentleEviction = $false
    SplitBudget = $false
    LowHints = $false
'@
    $envBlock = @'
        # Set explicit 0/1 flags for each native process, including legacy switches.
        $dualFlags = [ordered]@{
            SDS_CAP_PIPELINE_BUILDERS = $sdsTuning.PipelineWorkers
            SDS_PRESSURE_PIPELINE_EVICTION = ($sdsTuning.PressureEviction -and !$sdsTuning.GentleEviction)
            SDS_MATCH_MKW_FPS = $sdsTuning.MatchDynamic
            SDS_NVN_WORKERS = $sdsTuning.NvnWorkers
            SDS_GENTLE_EVICTION = $sdsTuning.GentleEviction
            SDS_SPLIT_NVN_BUDGET = $sdsTuning.SplitBudget
            SDS_PACING_HINTS = $sdsTuning.LowHints
        }
        foreach ($flag in $dualFlags.GetEnumerator()) {
            $value = [string][int][bool]$flag.Value
            $info.EnvironmentVariables[$flag.Key] = $value
            Note "P$seat $($flag.Key)=$value"
        }
'@
    $before = '    ReadOnlySeed = $false'
    $anchor = '        if ($sdsTuning.PipelineWorkers) {'
    foreach ($token in $before,$anchor) {
        $pos = $text.IndexOf($token, [StringComparison]::Ordinal)
        if ($pos -lt 0 -or $pos -ne $text.LastIndexOf($token, [StringComparison]::Ordinal)) {
            throw "Cannot safely upgrade the matched-room launcher. Check this line: $token"
        }
    }
    $text = $text.Replace($before, $before + "`n" + $defaults.Replace("`r`n","`n"))
    $text = $text.Replace($anchor, $envBlock.Replace("`r`n","`n") + "`n" + $anchor)
    return $text.Replace("`n", $newline)
}
