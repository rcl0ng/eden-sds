$ErrorActionPreference = 'Stop'
Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' | ForEach-Object {
    $tokens = $null
    $errorsFound = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$errorsFound)
    if ($errorsFound.Count) { throw ($errorsFound | Out-String) }
}

. (Join-Path $PSScriptRoot 'Update-Launcher.ps1')
$fixture = @'
$roomPort = 24873
    $password = [Guid]::NewGuid().ToString('N')
    $roomInfo.Arguments = $password
    $room = [Diagnostics.Process]::Start($roomInfo)
        $info.EnvironmentVariables['SDS_NATIVE_LOG'] = "$config\launcher.log"
        $runner = [Diagnostics.Process]::Start($info)
        Note "P$seat PID=$pidValue invited to localhost room as $nickname"
    $held = [Diagnostics.Stopwatch]::new()
    foreach ($runner in $runners) {if ($runner.HasExited) {Note "Native runner exited with $($runner.ExitCode)"}}
'@
$fixture = $fixture.Replace("`r`n", "`n")
foreach ($initial in $fixture, ($fixture.Replace("`n", "`r`n"))) {
    $patched = ConvertTo-MatchedSdsLauncher $initial
    $old = ConvertTo-BaseSdsLauncher $initial
    if ((ConvertTo-MatchedSdsLauncher $old) -cne $patched -or !$patched.Contains('SDS_NVN_WORKERS')) {
        throw 'The v1 launcher did not migrate to dual tuning.'
    }
    # Exercise the emitted environment block without starting any game processes.
    $begin = $patched.IndexOf('$info.EnvironmentVariables[''SDS_MKW_AUTO_FPS'']')
    $end = $patched.IndexOf('if ($sdsTuning.PipelineWorkers)', $begin)
    $block = [scriptblock]::Create($patched.Substring($begin, $end - $begin))
    & {
        function Note([string]$Line) {}
        $seat = 1
        $info = [Diagnostics.ProcessStartInfo]::new()
        $sdsTuning = [pscustomobject]@{
            PipelineWorkers=$false; PressureEviction=$false; MatchDynamic=$false
            NvnWorkers=$false; GentleEviction=$false; SplitBudget=$false; LowHints=$false
            RamSavers=$false; LowLatency=$false; WarmShaders=$false
            MkwAutoFps=$false; NvidiaDlss=$false; NvidiaReflex=$false
        }
        & $block
        $names = @('SDS_CAP_PIPELINE_BUILDERS','SDS_PRESSURE_PIPELINE_EVICTION',
                   'SDS_MATCH_MKW_FPS','SDS_NVN_WORKERS','SDS_GENTLE_EVICTION',
                   'SDS_SPLIT_NVN_BUDGET','SDS_PACING_HINTS',
                   'SDS_RAM_SAVERS','SDS_LOW_LATENCY','SDS_WARM_MKW_SHADERS',
                   'SDS_MKW_AUTO_FPS','SDS_ENABLE_DLSS','SDS_ENABLE_REFLEX')
        foreach ($name in $names) {
            if ($info.EnvironmentVariables[$name] -ne '0') { throw "Expected $name OFF" }
        }
        foreach ($setting in $sdsTuning.PSObject.Properties) { $setting.Value = $true }
        & $block
        foreach ($name in $names) {
            $expected = if ($name -eq 'SDS_PRESSURE_PIPELINE_EVICTION') { '0' } else { '1' }
            if ($info.EnvironmentVariables[$name] -ne $expected) { throw "Incorrect value for $name" }
        }
        $sdsTuning.GentleEviction = $false
        & $block
        if ($info.EnvironmentVariables['SDS_PRESSURE_PIPELINE_EVICTION'] -ne '1') {
            throw 'Legacy pressure eviction test failed.'
        }
    }
    if ((ConvertTo-MatchedSdsLauncher $patched) -cne $patched) { throw 'Launcher upgrade was not idempotent.' }
    $tokens = $null
    $errorsFound = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($patched, [ref]$tokens, [ref]$errorsFound)
    if ($errorsFound.Count) { throw ($errorsFound | Out-String) }
    if ($patched -notmatch '(?m)^\s*LegacyRoom\s*=\s*\$false\s*$' -or -not $patched.Contains('--sds-matched-room')) {
        throw 'The upgraded launcher did not default to matched room.'
    }
}

$trace = Join-Path $env:RUNNER_TEMP 'sds-matched-room-smoke.log'
$start = [Diagnostics.ProcessStartInfo]::new()
$start.FileName = Join-Path $PSScriptRoot 'Payload\eden-cli.exe'
$start.Arguments = '--sds-matched-room'
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardInput = $true
$start.EnvironmentVariables['SDS_ROOM_TRACE'] = $trace
$start.EnvironmentVariables['SDS_MATCHED_ROOM_PASSWORD'] = [Guid]::NewGuid().ToString('N')
$room = [Diagnostics.Process]::Start($start)
try {
    $wait = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($room.HasExited) { throw "Matched room exited early with status $($room.ExitCode)." }
        $endpoints = @(Get-NetUDPEndpoint -LocalPort 24873 -OwningProcess $room.Id -ErrorAction SilentlyContinue)
        if ($endpoints) { break }
        Start-Sleep -Milliseconds 150
    } while ($wait.ElapsedMilliseconds -lt 12000)
    if (!$endpoints -or @($endpoints | Where-Object LocalAddress -ne '127.0.0.1').Count) {
        throw 'Matched room did not bind exclusively to 127.0.0.1:24873.'
    }
    $room.StandardInput.WriteLine('quit')
    $room.StandardInput.Flush()
    if (!$room.WaitForExit(8000) -or $room.ExitCode -ne 0) { throw 'Matched room failed clean shutdown.' }
    if (!(Select-String -LiteralPath $trace -SimpleMatch 'room-listening' -Quiet) -or
        !(Select-String -LiteralPath $trace -SimpleMatch 'room-closed' -Quiet)) {
        throw 'Matched room smoke test did not emit its lifecycle trace.'
    }
} finally {
    if (!$room.HasExited) { $room.Kill() }
    $room.Dispose()
}
