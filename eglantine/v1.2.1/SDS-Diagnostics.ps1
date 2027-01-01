param(
    [string]$Root = 'D:\RetroBatLink',
    [ValidateSet('Collect','ForceQuit')][string]$Action = 'Collect',
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'SDS-Diagnostics')
)

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$sdsPath = Join-Path $rootPath 'SunshineDualScreen'
$configDir = Join-Path $sdsPath 'config'

function Get-SdsSessionProcesses {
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
    $workerPattern = '(?i)(?:^|\s)-(?:file|f)\s+"?' + [regex]::Escape($hostPrefix) +
        '(?:LinkSession|Start(?:-[^"\r\n]+)?|Watch(?:-[^"\r\n]+)?|Launch-[^"\r\n]+)\.ps1(?:"|\s|$)'
    $roots = [Collections.Generic.Queue[object]]::new()

    foreach ($entry in $snapshot) {
        $path = [string]$entry.ExecutablePath
        $underRoot = $path.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)
        if ($path -in $seatExes -or $path -eq $roomExe -or $path -eq $retroBatExe -or
            $path -eq $hostExe -or ($underRoot -and $entry.Name -eq 'emulationstation.exe') -or
            ($path.StartsWith($hostPrefix, [StringComparison]::OrdinalIgnoreCase) -and
             $entry.Name -eq 'SDS-NativeRunner.exe') -or
            ($entry.Name -in 'powershell.exe','pwsh.exe' -and $entry.CommandLine -match $workerPattern)) {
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

if ($Action -eq 'ForceQuit') {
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

    foreach ($entry in (Get-SdsSessionProcesses)) {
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
            Write-Host "Stopped $($entry.Name) (PID $processId)."
        } catch {
            if (!$process.HasExited) { Write-Warning "PID ${processId}: $($_.Exception.Message)" }
        } finally {
            $process.Dispose()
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
