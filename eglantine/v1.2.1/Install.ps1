param(
    [string]$Root = 'D:\RetroBatLink',
    [switch]$Rollback,
    [switch]$RestoreSnapshot,
    [switch]$BuildIfMissing,
    [string]$Backup
)

$ErrorActionPreference = 'Stop'
if ($RestoreSnapshot -and (!$Rollback -or [string]::IsNullOrWhiteSpace($Backup))) {
    throw 'RestoreSnapshot requires Rollback and the path to an explicit install backup.'
}
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$backupRoot = Join-Path $rootPath 'SDS-backups\Eglantine-Matched-Room'
. (Join-Path $PSScriptRoot 'Update-Launcher.ps1')
$launcher = Join-Path $rootPath 'SunshineDualScreen\Launch-Eglantine.ps1'
if (!(Test-Path -LiteralPath $launcher -PathType Leaf)) { throw "Missing SDS launcher: $launcher" }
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
$cadenceStamp = Join-Path $PSScriptRoot 'Payload\sds-driver-cache-size.sha256'
if (!$Rollback -and $BuildIfMissing -and
    (!(Test-Path -LiteralPath $exe -PathType Leaf) -or
     !(Test-Path -LiteralPath $hashPath -PathType Leaf) -or
     !(Test-Path -LiteralPath $cadenceStamp -PathType Leaf))) {
    if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
        throw 'Close both Eglantine instances and the local room before starting the build and install.'
    }
    & (Join-Path $PSScriptRoot 'Build.ps1')
}

$lock = $null
$plans = @()
$applied = @()
$launcherInput = $null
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
        if (!(Test-Path -LiteralPath $cadenceStamp -PathType Leaf) -or
            (Get-Content -LiteralPath $cadenceStamp -Raw).Trim() -ine $payloadDigest) {
            throw 'This payload predates the larger SDS shared driver-cache limit. Run Build.bat successfully before installing.'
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
            if ($RestoreSnapshot) {
                Assert-WindowsX64 $inputFile
            } elseif ($current -ine $saved.Installed -and $current -ine $targetDigest) {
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

    $launcherCurrent = Get-Digest $launcher
    $launcherBackup = Join-Path $transaction 'Launch-Eglantine.ps1'
    if ($Rollback) {
        if (!$record.Launcher) { throw 'The backup does not include an SDS launcher.' }
        $launcherInput = Join-Path $Backup 'Launch-Eglantine.ps1'
        $launcherDigest = $record.Launcher.Original
        if ((Get-Digest $launcherInput) -ine $launcherDigest) {
            throw 'The launcher backup failed verification.'
        }
        if ($RestoreSnapshot) {
            $tokens = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile(
                $launcherInput, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors.Count) { throw $parseErrors[0].Message }
        } elseif ($launcherCurrent -ine $record.Launcher.Installed -and $launcherCurrent -ine $launcherDigest) {
            throw 'The launcher was edited after installation.'
        }
    } else {
        $launcherInput = Join-Path (Split-Path $launcher -Parent) "sds-launcher-$tag.tmp"
        $launcherSource = [IO.File]::ReadAllText($launcher)
        $launcherText = ConvertTo-MatchedSdsLauncher $launcherSource
        $tokens = $null
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($launcherText, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count) { throw $parseErrors[0].Message }
        if ($launcherText -ceq $launcherSource) {
            $launcherDigest = $launcherCurrent
        } else {
            [IO.File]::WriteAllText($launcherInput, $launcherText, [Text.UTF8Encoding]::new($true))
            $launcherDigest = Get-Digest $launcherInput
        }
    }
    if ($launcherDigest -ine $launcherCurrent) {
        $plans += [pscustomobject]@{
            Target=$launcher; Input=$launcherInput; OutputHash=$launcherDigest; Prior=$launcherCurrent
            Stage="$launcher.$tag.tmp"; Backup=$launcherBackup
        }
    }
    if (!$plans.Count) { Write-Host 'The requested SDS installation is already in place.'; return }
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

    if (!$Rollback -or $RestoreSnapshot) {
        foreach ($target in $targets) {
            $backupFile = Join-Path $transaction $target.Name
            if (!(Test-Path -LiteralPath $backupFile)) {
                Copy-Item -LiteralPath $target.Path -Destination $backupFile
            }
        }
        if (!(Test-Path -LiteralPath $launcherBackup)) {
            Copy-Item -LiteralPath $launcher -Destination $launcherBackup
        }
        $manifestStage = Join-Path $transaction 'install.tmp'
        [ordered]@{ Root=$rootPath; Seats=$seats; Launcher=@{ Original=$launcherCurrent; Installed=$launcherDigest } } | ConvertTo-Json -Depth 5 |
            Set-Content -LiteralPath $manifestStage -Encoding UTF8
        [IO.File]::Move($manifestStage, (Join-Path $transaction 'install.json'))
    }
    Write-Host "Both SDS seats and the launcher are ready. Backup: $transaction"
    if (!$Rollback) { Write-Host 'Use SDS-Settings.bat to select the room, frame gen, and performance options.' }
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
    if (!$Rollback -and $launcherInput -and (Test-Path -LiteralPath $launcherInput -PathType Leaf)) {
        Remove-Item -LiteralPath $launcherInput -Force -ErrorAction SilentlyContinue
    }
    if ($lock) { $lock.Dispose() }
}
