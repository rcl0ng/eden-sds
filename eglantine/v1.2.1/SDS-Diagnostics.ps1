param(
    [string]$Root = 'D:\RetroBatLink',
    [ValidateSet('Collect','ForceQuit')][string]$Action = 'Collect',
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'SDS-Diagnostics'),
    [switch]$IncludePrivateConfig
)

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$sdsPath = Join-Path $rootPath 'SunshineDualScreen'
$configDir = Join-Path $sdsPath 'config'

if ($Action -eq 'ForceQuit') {
    & (Join-Path $PSScriptRoot 'Quit-SDS-Session.ps1') -Root $rootPath -Action Interactive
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
if ($IncludePrivateConfig) {
    $summary.Add('Full config requested. This archive can contain Sunshine credentials, keys, and pairing state.')
} else {
    $summary.Add('Known Sunshine credential files and key directories are excluded. Review before sharing.')
}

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

function Add-DiagnosticFolder(
    [string]$Directory,
    [string]$EntryPrefix,
    [switch]$TopLevelLogs,
    [switch]$FilterPrivateConfig
) {
    try {
        $rootFolder = Get-Item -LiteralPath $Directory -Force -ErrorAction Stop
        if (!$rootFolder.PSIsContainer) { throw 'Expected a directory.' }
    } catch {
        $summary.Add("Unavailable folder ${EntryPrefix}: $($_.Exception.Message)")
        return
    }

    $prefixLength = $rootFolder.FullName.TrimEnd('\').Length + 1
    $pending = [Collections.Generic.Stack[object]]::new()
    $pending.Push($rootFolder)
    while ($pending.Count) {
        $folder = $pending.Pop()
        if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            $summary.Add("Skipped linked folder $($folder.FullName)")
            continue
        }
        try {
            $items = Get-ChildItem -LiteralPath $folder.FullName -Force -ErrorAction Stop
        } catch {
            $summary.Add("Missing or incomplete folder $($folder.FullName) - $($_.Exception.Message)")
            continue
        }
        foreach ($item in $items) {
            $relative = $item.FullName.Substring($prefixLength).Replace('\','/')
            $entryName = "$EntryPrefix/$relative"
            if ($FilterPrivateConfig -and !$IncludePrivateConfig -and
                $item.Name -match '^(?:credentials|secrets|certs|keys)$|^(?:sunshine[-_]state|sunshine[-_]credentials|credentials)\.json(?:[._-].*)?$|\.(?:pem|key|pfx|p12)(?:[._-].*)?$') {
                $summary.Add("Excluded private config path $entryName")
                continue
            }
            if ($item.PSIsContainer) {
                if (!$TopLevelLogs) { $pending.Push($item) }
                continue
            }
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                $summary.Add("Skipped linked file $entryName")
                continue
            }
            if ($TopLevelLogs -and $item.Name -notmatch '\.log(?:[.\d_-].*)?$|(?:^|[-_.])logs?(?:[-_.].*)?\.txt(?:[._-].*)?$') { continue }
            if ($item.DirectoryName -ieq $output -and
                $item.Name -match '^SDS-(?:Diagnostics-.*\.zip(?:\.tmp)?|Memory-.*\.tmp)$') { continue }
            Add-DiagnosticFile $item.FullName $entryName
        }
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
    Add-DiagnosticFolder $configDir 'SunshineDualScreen/config' -FilterPrivateConfig
    Add-DiagnosticFolder $sdsPath 'SunshineDualScreen' -TopLevelLogs
    Add-DiagnosticFolder $rootPath 'RetroBatLink' -TopLevelLogs

    foreach ($folder in @($sdsPath, $rootPath)) {
        $archiveRoot = if ($folder -eq $sdsPath) { 'SunshineDualScreen' } else { 'RetroBatLink' }
        foreach ($name in 'log','logs') {
            $logDir = Join-Path $folder $name
            if (Test-Path -LiteralPath $logDir -PathType Container) {
                Add-DiagnosticFolder $logDir "$archiveRoot/$name"
            }
        }
    }

    foreach ($name in 'emulationstation','emulationstation\.emulationstation','.emulationstation') {
        $logDir = Join-Path $rootPath $name
        if (Test-Path -LiteralPath $logDir -PathType Container) {
            Add-DiagnosticFolder $logDir "RetroBatLink/$($name.Replace('\','/'))" -TopLevelLogs
        }
    }

    foreach ($seat in 'P1','P2','Room') {
        $seatPath = Join-Path $rootPath "emulators\SDS-NX2-$seat"
        if ($seat -eq 'Room' -and !(Test-Path -LiteralPath $seatPath -PathType Container)) { continue }
        Add-DiagnosticFolder $seatPath "$seat/root" -TopLevelLogs
        foreach ($name in 'user\log','user\logs','log','logs') {
            $logDir = Join-Path $seatPath $name
            if (Test-Path -LiteralPath $logDir -PathType Container) {
                Add-DiagnosticFolder $logDir "$seat/$($name.Replace('\','/'))"
            } elseif ($name -eq 'user\log' -and $seat -ne 'Room') {
                $summary.Add("No emulator log directory found for $seat in $logDir")
            }
        }
    }

    $writer = [IO.StreamWriter]::new($archive.CreateEntry('Collection.txt').Open())
    try { foreach ($line in $summary) { $writer.WriteLine($line) } }
    finally { $writer.Dispose() }
    $archive.Dispose()
    $archive = $null
    [IO.File]::Move($partial, $zipPath)
    Write-Host "ZIP saved: $zipPath"
    if ($IncludePrivateConfig) { Write-Host 'Full config archive for local use. It can contain Sunshine credentials and pairing state.' }
    $summary | Where-Object { $_ -match '^(Missing|No |Memory snapshot failed)' } | ForEach-Object { Write-Warning $_ }
} finally {
    if ($archive) { $archive.Dispose() }
    if ($fileStream) { $fileStream.Dispose() }
    foreach ($tempPath in $partial,$memoryPath) {
        if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force }
    }
}
