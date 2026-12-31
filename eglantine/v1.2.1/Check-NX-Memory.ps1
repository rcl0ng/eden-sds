param(
    [string]$Root = 'D:\RetroBatLink',
    [string]$ReportPath = (Join-Path $PSScriptRoot ('SDS-Memory-{0}.txt' -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))),
    [switch]$Quiet
)
$ErrorActionPreference = 'Stop'
$report = & {
    'SDS memory snapshot at {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')
    $memory = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
    'Physical memory available: {0:N0} MB' -f $memory.AvailableMBytes
    'System commit: {0:N2} / {1:N2} GB' -f ($memory.CommittedBytes / 1GB), ($memory.CommitLimit / 1GB)
    'Kernel pools: {0:N2} GB paged, {1:N2} GB nonpaged' -f ($memory.PoolPagedBytes / 1GB), ($memory.PoolNonpagedBytes / 1GB)
    'Cache: {0:N2} GB' -f ($memory.CacheBytes / 1GB)
    ''
    $pageFileSettings = Get-CimInstance Win32_ComputerSystem
    'Windows automatically manages page files: {0}' -f $pageFileSettings.AutomaticManagedPagefile
    Get-CimInstance Win32_PageFileUsage | ForEach-Object {
        'Page file {0}: {1} MB allocated, {2} MB in use, {3} MB peak' -f $_.Name,
            $_.AllocatedBaseSize, $_.CurrentUsage, $_.PeakUsage
    }
    ''
    $seats = @{}
    foreach ($seat in 1,2) {
        $marker = Join-Path $Root "SunshineDualScreen\config\p$seat.pid"
        $idText = Get-Content -LiteralPath $marker -TotalCount 1 -ErrorAction SilentlyContinue
        $gameId = 0
        if ([int]::TryParse([string]$idText, [ref]$gameId) -and $gameId -gt 0) {
            $seats[$gameId] = "P$seat"
        }
    }
    'GPU memory by SDS seat (across adapters)'
    try {
        $gpuRows = @(Get-CimInstance -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory)
        foreach ($gameId in ($seats.Keys | Sort-Object { $seats[$_] })) {
            $seat = $seats[$gameId]
            $rows = @($gpuRows | Where-Object { $_.Name -match "^pid_${gameId}_" })
            if ($rows.Count -eq 0) {
                "{0} (PID {1}): no GPU counters for this process yet" -f $seat, $gameId
                continue
            }
            $dedicated = ($rows | Measure-Object -Property DedicatedUsage -Sum).Sum
            $shared = ($rows | Measure-Object -Property SharedUsage -Sum).Sum
            '{0} (PID {1}): {2:N2} GiB dedicated, {3:N2} GiB shared' -f $seat, $gameId,
                ($dedicated / 1GB), ($shared / 1GB)
        }
        if ($seats.Count -eq 0) { 'No active SDS seat markers.' }
    } catch {
        'Windows per-process GPU memory counters were unavailable. Compare shared GPU memory in Task Manager.'
    }
    ''
    'Processes sorted by private memory (top 25)'
    Get-Process -ErrorAction SilentlyContinue | Sort-Object PrivateMemorySize64 -Descending |
        Select-Object -First 25 ProcessName,Id,@{Name='Seat'; Expression={$seats[$_.Id]}},
        @{Name='Private GB'; Expression={ '{0:N2}' -f ($_.PrivateMemorySize64 / 1GB) }},
        @{Name='Working set GB'; Expression={ '{0:N2}' -f ($_.WorkingSet64 / 1GB) }} |
        Format-Table -AutoSize | Out-String -Width 140
    $event = Get-WinEvent -FilterHashtable @{
        LogName='System'
        ProviderName='Microsoft-Windows-Resource-Exhaustion-Detector'
        Id=2004
        StartTime=(Get-Date).AddDays(-2)
    } -MaxEvents 1 -ErrorAction SilentlyContinue
    if ($event) {
        "Latest low-virtual-memory event: $($event.TimeCreated)"
        $event.Message
    } else {
        'No low-virtual-memory event found in the last two days.'
    }
}
$report | Set-Content -LiteralPath $reportPath -Encoding UTF8
if (!$Quiet) {
    $report | Write-Host
    Write-Host "Saved: $reportPath"
}
