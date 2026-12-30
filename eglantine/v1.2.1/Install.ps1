param(
    [string]$Root = 'D:\RetroBatLink',
    [switch]$Rollback,
    [switch]$BuildIfMissing,
    [string]$Backup
)

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$backupRoot = Join-Path $rootPath 'SDS-backups\Eglantine-Native-FPS-Test'
$lockPath = Join-Path $rootPath 'SunshineDualScreen\config\game.lock'
$targets = @(foreach ($seat in 1,2) {
    $folder = Join-Path $rootPath "emulators\SDS-NX2-P$seat"
    $path = Join-Path $folder 'eden-cli.exe'
    if (!(Test-Path -LiteralPath (Join-Path $folder 'user') -PathType Container) -or
        !(Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Expected an installed SDS Eglantine P$seat profile at $folder."
    }
    [pscustomobject]@{ Seat=$seat; Path=$path; Name="P$seat-eden-cli.exe" }
})

function Get-Digest([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Assert-WindowsX64([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $reader = [IO.BinaryReader]::new($stream)
    try {
        if ($stream.Length -lt 128 -or $reader.ReadUInt16() -ne 0x5A4D) {
            throw "The payload is not a Windows executable: $Path"
        }
        $stream.Position = 60
        $header = $reader.ReadInt32()
        if ($header -lt 64 -or $header -gt $stream.Length - 26) {
            throw "The executable header is invalid: $Path"
        }
        $stream.Position = $header
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "The payload is not a Windows x64 executable: $Path"
        }
    } finally { $reader.Dispose() }
}

$exe = Join-Path $PSScriptRoot 'Payload\eden-cli.exe'
$hashPath = Join-Path $PSScriptRoot 'Payload\eden-cli.sha256'
if (!$Rollback -and $BuildIfMissing -and
    (!(Test-Path -LiteralPath $exe -PathType Leaf) -or
     !(Test-Path -LiteralPath $hashPath -PathType Leaf))) {
    if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
        throw 'Close both Eglantine instances and the local room before starting the build and install.'
    }
    & (Join-Path $PSScriptRoot 'Build.ps1')
}

$lock = $null
$plans = @()
$applied = @()
try {
    if (!(Test-Path -LiteralPath (Split-Path $lockPath -Parent) -PathType Container)) {
        throw 'The SDS config folder was not found.'
    }
    try {
        $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    } catch [IO.IOException] { throw 'An SDS game session is still open. Quit both seats, then retry.' }
    if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
        throw 'Close both Eglantine instances and the local room before replacing the binaries.'
    }

    $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
    $transaction = Join-Path $backupRoot $tag
    if ($Rollback) {
        if (!$Backup) {
            $previous = Get-ChildItem -LiteralPath $backupRoot -Directory | Sort-Object Name -Descending |
                Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'install.json') -PathType Leaf } |
                Select-Object -First 1
            if (!$previous) { throw 'No completed SDS custom installation backup was found.' }
            $Backup = $previous.FullName
        }
        $manifestPath = Join-Path $Backup 'install.json'
        $record = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        if ($record.Root -ine $rootPath -or $record.Seats.Count -ne 2) {
            throw 'This backup does not match the current SDS install.'
        }
    } else {
        if (!(Test-Path -LiteralPath $exe -PathType Leaf) -or
            !(Test-Path -LiteralPath $hashPath -PathType Leaf)) {
            throw 'The compiled payload is missing. Run Build.bat on a Windows x64 build machine first.'
        }
        $payloadDigest = (Get-Content -LiteralPath $hashPath -Raw).Trim()
        if ($payloadDigest -notmatch '^[a-fA-F0-9]{64}$' -or (Get-Digest $exe) -ine $payloadDigest) {
            throw 'The payload SHA-256 does not match its manifest.'
        }
        Assert-WindowsX64 $exe
    }

    $seats = @()
    foreach ($target in $targets) {
        $current = Get-Digest $target.Path
        if ($Rollback) {
            $saved = @($record.Seats | Where-Object Seat -eq $target.Seat)
            if ($saved.Count -ne 1) { throw "Backup entry missing for P$($target.Seat)." }
            $saved = $saved[0]
            $inputFile = Join-Path $Backup $target.Name
            $targetDigest = $saved.Original
            if ((Get-Digest $inputFile) -ine $targetDigest) {
                throw "Backup verification failed for P$($target.Seat)."
            }
            if ($current -ine $saved.Installed -and $current -ine $targetDigest) {
                throw "P$($target.Seat) has been updated since this backup. No files were replaced."
            }
        } else {
            $inputFile = $exe
            $targetDigest = $payloadDigest
        }
        $seats += [ordered]@{ Seat=$target.Seat; Original=$current; Installed=$targetDigest }
        if ($current -ieq $targetDigest) { continue }
        $plans += [pscustomobject]@{
            Target=$target.Path; Input=$inputFile; OutputHash=$targetDigest; Prior=$current
            Stage="$($target.Path).$tag.tmp"; Backup=(Join-Path $transaction $target.Name)
        }
    }
    if (!$plans.Count) { Write-Host 'Both seats are already on the requested binaries.'; return }
    $null = New-Item -ItemType Directory -Path $transaction -Force

    foreach ($plan in $plans) {
        Copy-Item -LiteralPath $plan.Input -Destination $plan.Stage
        if ((Get-Digest $plan.Stage) -ine $plan.OutputHash) { throw 'A staged binary failed verification.' }
    }
    foreach ($plan in $plans) {
        if ((Get-Digest $plan.Target) -ine $plan.Prior) { throw "File changed during setup: $($plan.Target)" }
        [IO.File]::Replace($plan.Stage, $plan.Target, $plan.Backup)
        $applied += $plan
    }
    foreach ($plan in $plans) {
        if ((Get-Digest $plan.Target) -ine $plan.OutputHash -or (Get-Digest $plan.Backup) -ine $plan.Prior) {
            throw "Installed file or backup verification failed: $($plan.Target)"
        }
    }

    if (!$Rollback) {
        foreach ($target in $targets) {
            $backupFile = Join-Path $transaction $target.Name
            if (!(Test-Path -LiteralPath $backupFile)) {
                Copy-Item -LiteralPath $target.Path -Destination $backupFile
            }
        }
        $manifestStage = Join-Path $transaction 'install.tmp'
        [ordered]@{ Root=$rootPath; Seats=$seats } | ConvertTo-Json -Depth 5 |
            Set-Content -LiteralPath $manifestStage -Encoding UTF8
        [IO.File]::Move($manifestStage, (Join-Path $transaction 'install.json'))
    }
    Write-Host "Both SDS seats are ready. Backup: $transaction"
} catch {
    foreach ($plan in $applied) {
        try {
            Copy-Item -LiteralPath $plan.Backup -Destination $plan.Stage -Force
            [IO.File]::Replace($plan.Stage, $plan.Target, "$($plan.Backup).failed")
        } catch { Write-Warning "Rollback failed for $($plan.Target). Backup: $($plan.Backup)" }
    }
    throw
} finally {
    foreach ($plan in $plans) {
        if (Test-Path -LiteralPath $plan.Stage) {
            Remove-Item -LiteralPath $plan.Stage -Force -ErrorAction SilentlyContinue
        }
    }
    if ($lock) { $lock.Dispose() }
}
