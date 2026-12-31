param(
    [string]$Root = 'D:\RetroBatLink',
    [ValidateSet('Collect','ForceQuit')][string]$Action = 'Collect',
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'SDS-Diagnostics')
)

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$sdsPath = Join-Path $rootPath 'SunshineDualScreen'
$configDir = Join-Path $sdsPath 'config'

if ($Action -eq 'ForceQuit') {
    $gamePaths = @(foreach ($seat in 1,2) {
        Join-Path $rootPath "emulators\SDS-NX2-P$seat\eden-cli.exe"
    })
    $roomPath = Join-Path $rootPath 'emulators\SDS-NX2-Room\SDS-NX2-Room.exe'
    $targets = @(Get-Process -Name 'SunshineDualScreen','eden-cli','SDS-NX2-Room' -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessName -eq 'SunshineDualScreen' -or $_.Path -in $gamePaths -or $_.Path -eq $roomPath })
    if (!$targets.Count) {
        Write-Host 'No matching SDS processes are running.'
        return
    }
    $targets | Select-Object ProcessName,Id,Path | Format-Table -AutoSize | Out-Host
    if ((Read-Host 'Force-quit these processes and disconnect both streams? Type YES').Trim() -ne 'YES') {
        Write-Host 'Force quit canceled.'
        return
    }
    foreach ($process in $targets) {
        try {
            if (!$process.HasExited) {
                Stop-Process -InputObject $process -Force -ErrorAction Stop
                if (!$process.WaitForExit(3000)) { throw 'Process exit timed out.' }
            }
            Write-Host "Stopped $($process.ProcessName) (PID $($process.Id))."
        } catch {
            Write-Warning "PID $($process.Id): $($_.Exception.Message)"
        }
    }
    return
}

Add-Type -AssemblyName System.IO.Compression
if (!(Test-Path -LiteralPath $configDir -PathType Container)) { throw "SDS config folder missing: $configDir" }
$output = (New-Item -ItemType Directory -Path $OutputDirectory -Force).FullName
$tag = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$zipPath = Join-Path $output "SDS-Diagnostics-$tag.zip"
$partial = "$zipPath.tmp"
$memoryPath = Join-Path $output "SDS-Memory-$tag.tmp"
$summary = [Collections.Generic.List[string]]::new()
$summary.Add("Collected $(Get-Date -Format o)")
$summary.Add('Logs copied during play can end mid-session. Check timestamps before comparing files.')
$summary.Add('The memory snapshot reflects collection time.')

function Add-DiagnosticFile([string]$Path, [string]$EntryName) {
    $sourceStream = $null
    $targetStream = $null
    try {
        $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
        $sourceStream = [IO.File]::Open($Path, 'Open', 'Read', $share)
        $lastWrite = [IO.File]::GetLastWriteTime($Path).ToString('o')
        $entry = $archive.CreateEntry($EntryName)
        $targetStream = $entry.Open()
        # Snapshot the current length so ongoing writes cannot extend the collection.
        $remaining = $sourceStream.Length
        $buffer = [byte[]]::new(65536)
        while ($remaining -gt 0) {
            $count = $sourceStream.Read($buffer, 0, [int][Math]::Min($buffer.Length, $remaining))
            if (!$count) { throw 'File shortened during collection.' }
            $targetStream.Write($buffer, 0, $count)
            $remaining -= $count
        }
        $summary.Add("Included $EntryName (source last written $lastWrite)")
    } catch {
        $summary.Add("Missing or incomplete $EntryName - $($_.Exception.Message)")
    } finally {
        if ($targetStream) { $targetStream.Dispose() }
        if ($sourceStream) { $sourceStream.Dispose() }
    }
}

$fileStream = $null
$archive = $null
try {
    $fileStream = [IO.File]::Open($partial, 'CreateNew', 'ReadWrite', 'None')
    $archive = [IO.Compression.ZipArchive]::new($fileStream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        & (Join-Path $PSScriptRoot 'Check-NX-Memory.ps1') -Root $rootPath -ReportPath $memoryPath -Quiet
        Add-DiagnosticFile $memoryPath 'SDS-Memory.txt'
    } catch {
        $summary.Add("Memory snapshot failed - $($_.Exception.Message)")
    }
    $session = Get-ChildItem -LiteralPath (Join-Path $configDir 'eglantine-sessions') -Directory -ErrorAction SilentlyContinue |
        Sort-Object CreationTimeUtc -Descending | Select-Object -First 1
    if ($session) {
        $summary.Add("Newest matched-room session folder: $($session.Name)")
        foreach ($name in 'p1.log','p2.log','room.log') {
            Add-DiagnosticFile (Join-Path $session.FullName $name) "session/$name"
        }
        foreach ($name in 'resources.previous.csv','resources.csv','resources.error.txt') {
            $path = Join-Path $session.FullName $name
            if (Test-Path -LiteralPath $path -PathType Leaf) { Add-DiagnosticFile $path "session/$name" }
        }
    } else {
        $summary.Add('No session trace folder found.')
    }

    foreach ($seat in 1,2) {
        $logsDir = Join-Path $rootPath "emulators\SDS-NX2-P$seat\user\log"
        $logs = @(Get-ChildItem -LiteralPath $logsDir -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(?:eglantine|eden|yuzu)_log.*\.txt$' } |
            Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 2)
        if (!$logs.Count) { $summary.Add("No emulator log found for P$seat in $logsDir") }
        foreach ($log in $logs) { Add-DiagnosticFile $log.FullName "P$seat/$($log.Name)" }
    }
    Add-DiagnosticFile (Join-Path $configDir 'launcher.log') 'launcher.log'

    $writer = [IO.StreamWriter]::new($archive.CreateEntry('Collection.txt').Open())
    try { foreach ($line in $summary) { $writer.WriteLine($line) } }
    finally { $writer.Dispose() }
    $archive.Dispose()
    $archive = $null
    [IO.File]::Move($partial, $zipPath)
    Write-Host "ZIP saved: $zipPath"
    $summary | Where-Object { $_ -match '^(Missing|No |Memory snapshot failed)' } | ForEach-Object { Write-Warning $_ }
} finally {
    if ($archive) { $archive.Dispose() }
    if ($fileStream) { $fileStream.Dispose() }
    foreach ($tempPath in $partial,$memoryPath) {
        if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force }
    }
}
