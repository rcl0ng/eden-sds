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
foreach ($initial in $fixture, ($fixture.Replace("`n", "`r`n"))) {
    $patched = ConvertTo-MatchedSdsLauncher $initial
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
