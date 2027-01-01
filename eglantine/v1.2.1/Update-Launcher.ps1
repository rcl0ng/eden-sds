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
    if ($base.Contains('# SDS dual tuning v2')) { return (Add-SdsSessionPerformance $base) }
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
    return (Add-SdsSessionPerformance ($text.Replace("`n", $newline)))
}

function Add-SdsSessionPerformance([string]$Source) {
    if ($Source.Contains('# SDS session performance v3')) { return (Add-SdsAutoGraphics $Source) }
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    $roomLine = '    $room = [Diagnostics.Process]::Start($roomInfo)'
    $flagsLine = '        # Set explicit 0/1 flags for each native process, including legacy switches.'
    $tuningLine = '    LowHints = $false'
    foreach ($line in $roomLine,$flagsLine,$tuningLine) {
        $first = $text.IndexOf($line, [StringComparison]::Ordinal)
        if ($first -lt 0 -or $first -ne $text.LastIndexOf($line, [StringComparison]::Ordinal)) {
            throw "Cannot safely add session performance settings. Check this line: $line"
        }
    }
    $defaults = @'
    # SDS session performance v3
    RamSavers = $false
    LowLatency = $false
    WarmShaders = $false
    RollingLogs = $false
'@
    $flags = @'
        $info.EnvironmentVariables['SDS_RAM_SAVERS'] = [string][int]$sdsTuning.RamSavers
        $info.EnvironmentVariables['SDS_LOW_LATENCY'] = [string][int]$sdsTuning.LowLatency
        $info.EnvironmentVariables['SDS_WARM_MKW_SHADERS'] = [string][int]$sdsTuning.WarmShaders
'@
    $sampler = @'
    if ($sdsTuning.RollingLogs) {
        try {
            $null = Start-Job -Name "SDS-Telemetry-$runId" -ArgumentList $traceFolder,$config,$room.Id,$room.StartTime.Ticks -ScriptBlock {
                param($Folder,$ConfigDir,$RoomId,$RoomStart)
                $samplePath = Join-Path $Folder 'resources.csv'
                $previousPath = Join-Path $Folder 'resources.previous.csv'
                $header = 'utc,available_mib,commit_mib,commit_limit_mib,page_reads_per_sec,p1_pid,p1_private_mib,p1_working_mib,p1_gpu_dedicated_mib,p1_gpu_shared_mib,p2_pid,p2_private_mib,p2_working_mib,p2_gpu_dedicated_mib,p2_gpu_shared_mib,room_trace_last_write_utc'
                $count = 0
                try {
                    while ($true) {
                        $roomProcess = Get-Process -Id $RoomId -ErrorAction SilentlyContinue
                        if (!$roomProcess -or $roomProcess.StartTime.Ticks -ne $RoomStart) { break }
                        $now = [DateTime]::UtcNow.ToString('o')
                        $mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -OperationTimeoutSec 3 -ErrorAction SilentlyContinue
                        $gpu = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory -OperationTimeoutSec 3 -ErrorAction SilentlyContinue)
                        $row = @($now,$null,$null,$null,$null)
                        if ($mem) {
                            $row[1] = $mem.AvailableMBytes
                            $row[2] = [long]($mem.CommittedBytes / 1MB)
                            $row[3] = [long]($mem.CommitLimit / 1MB)
                            $row[4] = $mem.PageReadsPersec
                        }
                        foreach ($seat in 1,2) {
                            $marker = Get-Content -LiteralPath (Join-Path $ConfigDir "p$seat.pid") -TotalCount 1 -ErrorAction SilentlyContinue
                            $gameId = 0
                            $process = if ([int]::TryParse([string]$marker, [ref]$gameId) -and $gameId -gt 0) {
                                Get-Process -Id $gameId -ErrorAction SilentlyContinue
                            }
                            if ($process -and $process.ProcessName -eq 'eden-cli') {
                                $rows = @($gpu | Where-Object { $_.Name -match "^pid_${gameId}_" })
                                $row += @($gameId,[long]($process.PrivateMemorySize64 / 1MB),[long]($process.WorkingSet64 / 1MB))
                                if ($rows.Count) {
                                    $row += @([long](($rows | Measure-Object DedicatedUsage -Sum).Sum / 1MB),
                                              [long](($rows | Measure-Object SharedUsage -Sum).Sum / 1MB))
                                } else { $row += @($null,$null) }
                            } else { $row += @($null,$null,$null,$null,$null) }
                        }
                        $roomLog = Get-Item -LiteralPath (Join-Path $Folder 'room.log') -ErrorAction SilentlyContinue
                        $lastRoomWrite = if ($roomLog) { $roomLog.LastWriteTimeUtc.ToString('o') }
                        $row += @($lastRoomWrite)
                        if ($count -eq 60) {
                            Move-Item -LiteralPath $samplePath -Destination $previousPath -Force -ErrorAction Stop
                            $count = 0
                        }
                        if ($count -eq 0) { [IO.File]::WriteAllText($samplePath, $header + [Environment]::NewLine) }
                        [IO.File]::AppendAllText($samplePath, ($row -join ',') + [Environment]::NewLine)
                        $count++
                        Start-Sleep -Seconds 2
                    }
                } catch {
                    $_.Exception.Message | Set-Content -LiteralPath (Join-Path $Folder 'resources.error.txt') -Encoding UTF8
                }
            }
        } catch {
            Note "SDS resource sampler could not start: $($_.Exception.Message)"
        }
    }
'@
    $text = $text.Replace($tuningLine, $tuningLine + "`n" + $defaults.Replace("`r`n","`n"))
    $text = $text.Replace($flagsLine, $flags.Replace("`r`n","`n") + "`n" + $flagsLine)
    $text = $text.Replace($roomLine, $roomLine + "`n" + $sampler.Replace("`r`n","`n"))
    return (Add-SdsAutoGraphics ($text.Replace("`n", $newline)))
}


function Add-SdsAutoGraphics([string]$Source) {
    if ($Source.Contains('# SDS Auto graphics v4')) { return (Add-SdsCadenceFrameGen $Source) }
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    $settings = '    RollingLogs = $false'
    $flags = "        " + '$info.EnvironmentVariables[''SDS_RAM_SAVERS''] = [string][int]$sdsTuning.RamSavers'
    foreach ($anchor in $settings,$flags) {
        $first = $text.IndexOf($anchor,[StringComparison]::Ordinal)
        if ($first -lt 0 -or $first -ne $text.LastIndexOf($anchor,[StringComparison]::Ordinal)) {
            throw "Cannot safely add SDS Auto and graphics options. Check this line: $anchor"
        }
    }
    $addedSettings = @'
    # SDS Auto graphics v4
    MkwAutoFps = $false
    NvidiaDlss = $false
    NvidiaReflex = $false
'@
    $addedFlags = @'
        $info.EnvironmentVariables['SDS_MKW_AUTO_FPS'] = [string][int]$sdsTuning.MkwAutoFps
        $info.EnvironmentVariables['SDS_ENABLE_DLSS'] = [string][int]$sdsTuning.NvidiaDlss
        $info.EnvironmentVariables['SDS_ENABLE_REFLEX'] = [string][int]$sdsTuning.NvidiaReflex
        Note "P$seat Auto=$($sdsTuning.MkwAutoFps) DLSS=$($sdsTuning.NvidiaDlss) Reflex=$($sdsTuning.NvidiaReflex)"
'@
    $text = $text.Replace($settings,$settings + "`n" + $addedSettings.Replace("`r`n","`n"))
    $text = $text.Replace($flags,$addedFlags.Replace("`r`n","`n") + "`n" + $flags)
    return (Add-SdsCadenceFrameGen ($text.Replace("`n",$newline)))
}

function Add-SdsCadenceFrameGen([string]$Source) {
    if ($Source.Contains('# SDS cadence-aware frame gen')) { return (Add-SdsRaceMetrics $Source) }
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    $setting = '    NvidiaReflex = $false'
    $flag = '        $info.EnvironmentVariables[''SDS_ENABLE_REFLEX''] = [string][int]$sdsTuning.NvidiaReflex'
    foreach ($anchor in $setting,$flag) {
        $first = $text.IndexOf($anchor,[StringComparison]::Ordinal)
        if ($first -lt 0 -or $first -ne $text.LastIndexOf($anchor,[StringComparison]::Ordinal)) {
            throw "Cannot safely add cadence-aware frame generation. Check this line: $anchor"
        }
    }
    $text = $text.Replace($setting, $setting + "`n" + '    # SDS cadence-aware frame gen' +
                         "`n" + '    CadenceFrameGen2x = $false')
    $addedFlag = '        $info.EnvironmentVariables[''SDS_FRAME_GEN_CADENCE_2X''] = [string][int]$sdsTuning.CadenceFrameGen2x'
    $addedLog = '        Note "P$seat CadenceFrameGen2x=$($sdsTuning.CadenceFrameGen2x)"'
    $text = $text.Replace($flag, $flag + "`n" + $addedFlag + "`n" + $addedLog)
    return (Add-SdsRaceMetrics ($text.Replace("`n",$newline)))
}

function Add-SdsRaceMetrics([string]$Source) {
    if ($Source.Contains('# SDS race metrics and buffers')) { return (Add-SdsSharedWarmup $Source) }
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    $setting = '    CadenceFrameGen2x = $false'
    $flag = '        $info.EnvironmentVariables[''SDS_FRAME_GEN_CADENCE_2X''] = [string][int]$sdsTuning.CadenceFrameGen2x'
    foreach ($anchor in $setting,$flag) {
        $first = $text.IndexOf($anchor,[StringComparison]::Ordinal)
        if ($first -lt 0 -or $first -ne $text.LastIndexOf($anchor,[StringComparison]::Ordinal)) {
            throw "Cannot safely add the three-buffer option. Check this line: $anchor"
        }
    }
    $text = $text.Replace($setting, $setting + "`n" + '    # SDS race metrics and buffers' +
                         "`n" + '    ThreePresentBuffers = $false')
    $addedFlag = '        $info.EnvironmentVariables[''SDS_THREE_PRESENT_BUFFERS''] = [string][int]$sdsTuning.ThreePresentBuffers'
    $text = $text.Replace($flag, $flag + "`n" + $addedFlag)
    return (Add-SdsSharedWarmup ($text.Replace("`n",$newline)))
}

function Add-SdsSharedWarmup([string]$Source) {
    if ($Source.Contains('# SDS standalone MKW shader builder')) { return (Add-SdsPreparedCachePath $Source) }
    if ($Source.Contains('# SDS shared shader warmup and RAM budget')) {
        return (Add-SdsPreparedCachePath ($Source.Replace('# SDS shared shader warmup and RAM budget',
                    '# SDS shared shader warmup and RAM budget' + [Environment]::NewLine +
                    '    # SDS standalone MKW shader builder')))
    }
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    $setting = '    ThreePresentBuffers = $false'
    $seedCondition = '        if ($sdsTuning.ReadOnlySeed) {'
    $seedPath = '            $info.EnvironmentVariables[''SDS_PIPELINE_CACHE_SEED''] = Join-Path $config "eglantine-cache-seeds\$seedKey"'
    $ramFlag = '        $info.EnvironmentVariables[''SDS_RAM_SAVERS''] = [string][int]$sdsTuning.RamSavers'
    foreach ($anchor in $setting,$seedCondition,$seedPath,$ramFlag) {
        $first = $text.IndexOf($anchor,[StringComparison]::Ordinal)
        if ($first -lt 0 -or $first -ne $text.LastIndexOf($anchor,[StringComparison]::Ordinal)) {
            throw "Cannot safely add shared shader warmup. Check this line: $anchor"
        }
    }
    $defaults = @'
    # SDS shared shader warmup and RAM budget
    # SDS standalone MKW shader builder
    SharedShaderWarmup = $false
    SharedMemoryBudget = $false
'@
    $seedFlags = @'
            if ($sdsTuning.SharedShaderWarmup) {
                $info.EnvironmentVariables['SDS_SHARED_SHADER_POOL'] = $info.EnvironmentVariables['SDS_PIPELINE_CACHE_SEED']
            }
'@
    $memoryFlags = @'
        $info.EnvironmentVariables['SDS_SHARED_MEMORY_BUDGET'] = [string][int]$sdsTuning.SharedMemoryBudget
        if ($sdsTuning.SharedMemoryBudget) {
            $info.EnvironmentVariables['SDS_RAM_SAVERS'] = '1'
        }
        Note "P$seat SharedShaderWarmup=$($sdsTuning.SharedShaderWarmup) SharedMemoryBudget=$($sdsTuning.SharedMemoryBudget)"
'@
    $text = $text.Replace($setting, $setting + "`n" + $defaults.Replace("`r`n","`n"))
    $text = $text.Replace($seedCondition, '        if ($sdsTuning.ReadOnlySeed -or $sdsTuning.SharedShaderWarmup) {')
    $text = $text.Replace($seedPath, $seedPath + "`n" + $seedFlags.Replace("`r`n","`n"))
    $text = $text.Replace($ramFlag, $ramFlag + "`n" + $memoryFlags.Replace("`r`n","`n"))
    return (Add-SdsPreparedCachePath ($text.Replace("`n",$newline)))
}

function Add-SdsPreparedCachePath([string]$Source) {
    if ($Source.Contains('# SDS versioned driver cache pool')) { return (Add-SdsWindowHandoff $Source) }
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    $before = @'
            $info.EnvironmentVariables['SDS_PIPELINE_CACHE_SEED'] = Join-Path $config "eglantine-cache-seeds\$seedKey"
            if ($sdsTuning.SharedShaderWarmup) {
                $info.EnvironmentVariables['SDS_SHARED_SHADER_POOL'] = $info.EnvironmentVariables['SDS_PIPELINE_CACHE_SEED']
            }
'@
    $before = $before.Replace("`r`n","`n")
    $first = $text.IndexOf($before,[StringComparison]::Ordinal)
    if ($first -lt 0 -or $first -ne $text.LastIndexOf($before,[StringComparison]::Ordinal)) {
        throw 'Cannot locate the SDS shader cache paths in the launcher.'
    }
    $after = @'
            # SDS versioned driver cache pool
            if ($sdsTuning.ReadOnlySeed) {
                $info.EnvironmentVariables['SDS_PIPELINE_CACHE_SEED'] = Join-Path $config "eglantine-cache-seeds\$seedKey"
            }
            if ($sdsTuning.SharedShaderWarmup) {
                $poolHash = [Security.Cryptography.SHA256]::Create()
                try {
                    $poolKey = [BitConverter]::ToString($poolHash.ComputeHash(
                        [Text.Encoding]::UTF8.GetBytes("sds-driver-v1|$($romStamp.ToUpperInvariant())"))).Replace('-', '')
                } finally { $poolHash.Dispose() }
                $info.EnvironmentVariables['SDS_SHARED_SHADER_POOL'] = Join-Path $config "eglantine-driver-pools\$poolKey"
                Note "P$seat driver cache pool $poolKey"
            }
'@
    $text = $text.Replace($before,$after.Replace("`r`n","`n"))
    return (Add-SdsWindowHandoff ($text.Replace("`n",$newline)))
}

function Add-SdsWindowHandoff([string]$Source) {
    if ($Source.Contains('# SDS Eglantine window handoff v2')) { return $Source }
    $upgrade = $Source.Contains('# SDS Eglantine window handoff')
    $newline = if ($Source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $text = $Source.Replace("`r`n", "`n")
    function Replace-SdsHandoffAnchor([string]$Body, [string]$Before, [string]$After) {
        $Before = $Before.Replace("`r`n", "`n")
        $After = $After.Replace("`r`n", "`n")
        $first = $Body.IndexOf($Before, [StringComparison]::Ordinal)
        if ($first -lt 0 -or $first -ne $Body.LastIndexOf($Before, [StringComparison]::Ordinal)) {
            throw "Cannot safely update the window handoff. Missing or ambiguous launcher line: $Before"
        }
        return $Body.Replace($Before, $After)
    }

    $before = @'
$code = 0
'@
    $after = @'
$code = 0

# SDS Eglantine window handoff v2
$seatWindows = @{}
$hiddenFrontends = @{}

function Invoke-EglantineWindowHandoff([bool]$AlreadyPlaced) {
    if (!(('SdsEglantineWindows' -as [type]))) {
        Add-Type -TypeDefinition $sdsEglantineWindowCode
    }

    $windows = @{}
    foreach ($seat in 1,2) {
        $expected = $seatWindows[$seat]
        $process = Get-Process -Id $expected.Id -ErrorAction SilentlyContinue
        if (!$process -or $process.Path -ine $expected.App) { return $false }
        $handle = $process.MainWindowHandle
        if (![SdsEglantineWindows]::OwnsWindow($handle, $process.Id) -or
            ![SdsEglantineWindows]::IsWindowVisible($handle)) { return $false }
        $windows[$seat] = $handle
    }

    $front = [SdsEglantineWindows]::GetForegroundWindow()
    $rootPrefix = $root.TrimEnd('\') + '\'
    $retroBatPath = Join-Path $root 'retrobat.exe'
    $frontendWasActive = $false
    $hidFrontend = $false
    foreach ($frontend in (Get-Process -Name 'emulationstation','retrobat' -ErrorAction SilentlyContinue)) {
        $path = $frontend.Path
        if (!$path -or !($path -ieq $retroBatPath -or
            ($frontend.ProcessName -ieq 'emulationstation' -and
             $path.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)))) { continue }
        $handle = $frontend.MainWindowHandle
        if (![SdsEglantineWindows]::OwnsWindow($handle, $frontend.Id) -or
            ![SdsEglantineWindows]::IsWindowVisible($handle) -or
            [SdsEglantineWindows]::IsIconic($handle)) { continue }

        if ([SdsEglantineWindows]::ShowWindowAsync($handle, 0)) {
            $hiddenFrontends[$handle] = $frontend.Id
            $hidFrontend = $true
            if ($handle -eq $front) { $frontendWasActive = $true }
        }
    }

    if ($AlreadyPlaced -and !$hidFrontend) { return $true }

    $p2Raised = [SdsEglantineWindows]::Raise($windows[2])
    $p1Raised = [SdsEglantineWindows]::Raise($windows[1])
    $p1Activated = $frontendWasActive -and [SdsEglantineWindows]::SetForegroundWindow($windows[1])
    Note "Window handoff P1 raised=$p1Raised P2 raised=$p2Raised P1 foreground=$p1Activated RetroBat hidden=$($hiddenFrontends.Count)"
    return $true
}

function Restore-EglantineFrontend {
    foreach ($handle in $hiddenFrontends.Keys) {
        if ([SdsEglantineWindows]::OwnsWindow($handle, $hiddenFrontends[$handle])) {
            [void][SdsEglantineWindows]::ShowWindowAsync($handle, 5)
        }
    }
}

$sdsEglantineWindowCode = @"
using System;
using System.Runtime.InteropServices;

public static class SdsEglantineWindows {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr window, int command);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr window, IntPtr insertAfter,
        int x, int y, int width, int height, uint flags);

    public static bool OwnsWindow(IntPtr window, int processId) {
        uint owner;
        return window != IntPtr.Zero &&
            GetWindowThreadProcessId(window, out owner) != 0 && owner == (uint)processId;
    }

    public static bool Raise(IntPtr window) {
        const uint NoSize = 0x0001, NoMove = 0x0002, NoActivate = 0x0010;
        const uint NoOwnerZOrder = 0x0200, Async = 0x4000;
        return SetWindowPos(window, IntPtr.Zero, 0, 0, 0, 0,
            NoSize | NoMove | NoActivate | NoOwnerZOrder | Async);
    }
}
"@
'@
    if ($upgrade) {
        $pattern = '(?ms)^# SDS Eglantine window handoff\n.*?^"@(?=\n|$)'
        $match = [regex]::Matches($text, $pattern)
        if ($match.Count -ne 1) { throw 'Cannot locate the installed SDS window handoff block.' }
        $before = '$code = 0' + "`n`n" + $match[0].Value
    }
    $text = Replace-SdsHandoffAnchor $text $before $after

    $before = @'
        $markers[$marker] = [string]$pidValue
'@
    $after = @'
        $markers[$marker] = [string]$pidValue
        $seatWindows[$seat] = [pscustomobject]@{ Id = $pidValue; App = $plan.App }
'@
    if (!$upgrade) { $text = Replace-SdsHandoffAnchor $text $before $after }

    $before = @'
    $held = [Diagnostics.Stopwatch]::new()
'@
    $after = @'
    $handoffClock = [Diagnostics.Stopwatch]::StartNew()
    $nextHandoffAttempt = 0
    $handoffDone = $false
    $handoffWarning = $false
    $handoffDisabled = $false
    $held = [Diagnostics.Stopwatch]::new()
'@
    if ($upgrade) {
        $before = @'
    $handoffClock = [Diagnostics.Stopwatch]::StartNew()
    $nextHandoffAttempt = 0
    $handoffDone = $false
    $held = [Diagnostics.Stopwatch]::new()
'@
    }
    $text = Replace-SdsHandoffAnchor $text $before $after

    $before = @'
        $buttons = [SDSWindow]::Buttons(0)
'@
    $after = @'
        if (!$handoffDisabled -and $handoffClock.ElapsedMilliseconds -ge $nextHandoffAttempt) {
            try {
                $handoffDone = (Invoke-EglantineWindowHandoff $handoffDone) -or $handoffDone
                if (!$handoffDone -and !$handoffWarning -and $handoffClock.ElapsedMilliseconds -ge 20000) {
                    Note "Window handoff still waiting for both Eglantine windows"
                    $handoffWarning = $true
                }
            } catch {
                Note "Window handoff failed: $($_.Exception.Message)"
                $handoffDisabled = $true
            }
            $nextHandoffAttempt = $handoffClock.ElapsedMilliseconds + 500
        }
        $buttons = [SDSWindow]::Buttons(0)
'@
    if ($upgrade) {
        $before = @'
        if (!$handoffDone -and $handoffClock.ElapsedMilliseconds -ge $nextHandoffAttempt) {
            try {
                $handoffDone = Invoke-EglantineWindowHandoff
                if (!$handoffDone -and $handoffClock.ElapsedMilliseconds -ge 20000) {
                    Note 'Window handoff timed out waiting for both Eglantine windows'
                    $handoffDone = $true
                }
            } catch {
                Note "Window handoff failed: $($_.Exception.Message)"
                $handoffDone = $true
            }
            $nextHandoffAttempt = $handoffClock.ElapsedMilliseconds + 250
        }
        $buttons = [SDSWindow]::Buttons(0)
'@
    }
    $text = Replace-SdsHandoffAnchor $text $before $after

    $before = @'
    if ($lock) {$lock.Dispose()}
'@
    $after = @'
    try { Restore-EglantineFrontend }
    catch { Note "RetroBat window restore failed: $($_.Exception.Message)" }
    if ($lock) {$lock.Dispose()}
'@
    if (!$upgrade) { $text = Replace-SdsHandoffAnchor $text $before $after }

    return $text.Replace("`n", $newline)
}
