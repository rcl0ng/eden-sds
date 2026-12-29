param([switch]$Rollback)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Flycast-BattleCable.ps1"

$root = 'D:\RetroBatLink'
$sds = "$root\SunshineDualScreen"
$hostPath = "$sds\SunshineDualScreen.exe"
$systems = "$root\emulationstation\.emulationstation\es_systems.cfg"
$native = "$sds\Native-Scripts\Launch-TeknoParrot-Native.ps1"
$backupRoot = "$root\SDS-backups"
$payload = Join-Path $PSScriptRoot 'Payload'
$baseline = '8AEF315F409438F703061D8D22F98D32A54B0ABDB957DA7A6E1ACD316C4D61B9'
$romPath = "$root\roms\switch2-eglantine"
$profiles = @("$root\emulators\SDS-NX2-P1","$root\emulators\SDS-NX2-P2","$root\emulators\SDS-NX2-Room")
$targets = [ordered]@{
    'host.exe' = $hostPath
    'es_systems.cfg' = $systems
    'native.ps1' = $native
    'Launch-Eglantine.ps1' = "$sds\Launch-Eglantine.ps1"
    'Eglantine-Input.ps1' = "$sds\Eglantine-Input.ps1"
}
$stageDir = $null
$backup = $null

function Hash([string]$Path) {(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
function Replace-File([string]$Source,[string]$Target) {
    $tmp = "$Target.$([Guid]::NewGuid().ToString('N')).stage"
    $previous = "$tmp.previous"
    try {
        Copy-Item -LiteralPath $Source -Destination $tmp
        if ((Hash $Source) -ne (Hash $tmp)) {throw "Could not verify staged file $Target."}
        if (Test-Path -LiteralPath $Target) {[IO.File]::Replace($tmp,$Target,$previous)}
        else {Move-Item -LiteralPath $tmp -Destination $Target}
    } finally {
        Remove-Item -LiteralPath $tmp,$previous -Force -ErrorAction SilentlyContinue
    }
}
function Restore-Files([string]$Backup,[object[]]$Records) {
    foreach ($record in $Records) {
        $target = $targets[$record.name]
        if ($record.original) {Replace-File (Join-Path $Backup $record.name) $target}
        elseif (Test-Path -LiteralPath $target -PathType Leaf) {Remove-Item -LiteralPath $target -Force}
    }
}

try {
    $running = @(Get-Process SunshineDualScreen,retrobat,emulationstation,eglantine,eden-cli,flycast -ErrorAction SilentlyContinue |
        Where-Object {$_.Path -and $_.Path.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)})
    if ($running.Count) {throw 'Close SDS, RetroBat Link, Eglantine and Flycast before running this update.'}

    if ($Rollback) {
        $item = Get-ChildItem -LiteralPath $backupRoot -Directory -Filter 'Eglantine-*' |
            Sort-Object Name -Descending | Where-Object {
                Test-Path -LiteralPath (Join-Path $_.FullName 'installed.json')
            } | Select-Object -First 1
        if (!$item) {throw 'No Eglantine update backup found.'}
        $backup = $item.FullName
        $manifest = Join-Path $backup 'installed.json'
        $records = @(Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json)
        foreach ($record in $records) {
            $target = $targets[$record.name]
            if (!$target -or !(Test-Path -LiteralPath $target) -or (Hash $target) -ne $record.installed) {
                throw "A file changed after install: $target. Backup: $backup"
            }
            if ($record.original -and (Hash (Join-Path $backup $record.name)) -ne $record.original) {
                throw "Backup checksum mismatch: $($record.name)"
            }
        }
        foreach ($folder in $profiles) {
            if ((Test-Path -LiteralPath $folder) -and (Test-Path -LiteralPath (Join-Path $backup (Split-Path $folder -Leaf)))) {
                throw "Cannot archive $folder because the backup already contains that directory."
            }
        }
        Restore-Files $backup $records
        foreach ($folder in $profiles) {
            if (Test-Path -LiteralPath $folder) {Move-Item -LiteralPath $folder -Destination $backup}
        }
        Rename-Item -LiteralPath $manifest -NewName 'restored.json'
        Write-Host "Rollback complete. Your Eglantine profiles are archived in $backup"
        exit 0
    }

    if ((Hash $hostPath) -ne $baseline) {throw 'This update expects the SDS Quit App Test host.'}
    if (!(Test-Path -LiteralPath "$sds\Native-LAN\SDS-NativeRunner.exe" -PathType Leaf)) {
        throw 'The current SDS native runner is required.'
    }
    $expected = (Get-Content -LiteralPath "$payload\SHA256.txt" -Raw).Trim()
    if ((Hash "$payload\SunshineDualScreen.exe") -ne $expected) {throw 'Host payload checksum mismatch.'}
    $roomExpected = (Get-Content -LiteralPath "$payload\RoomSHA256.txt" -Raw).Trim()
    if ((Hash "$payload\SDS-NX2-Room.exe") -ne $roomExpected) {throw 'Room companion checksum mismatch.'}
    foreach ($folder in $profiles) {
        if (Test-Path -LiteralPath $folder) {throw "Existing Eglantine profile at $folder. Preserve it before reinstalling."}
    }
    foreach ($newFile in 'Launch-Eglantine.ps1','Eglantine-Input.ps1') {
        if (Test-Path -LiteralPath $targets[$newFile]) {throw "Existing file: $($targets[$newFile])"}
    }

    $doc = [Xml.XmlDocument]::new()
    $doc.PreserveWhitespace = $true
    $doc.Load($systems)
    if ($doc.DocumentElement.Name -ne 'systemList' -or $doc.SelectSingleNode("/systemList/system[name='switch2-eglantine']")) {
        throw 'Unexpected or duplicate Switch 2 frontend definition.'
    }
    $fragment = [Xml.XmlDocument]::new()
    $fragment.Load("$PSScriptRoot\es_systems-eglantine.cfg")
    [void]$doc.DocumentElement.AppendChild($doc.ImportNode($fragment.DocumentElement,$true))
    $patchedNative = Add-FlycastBattleCable ([IO.File]::ReadAllText($native))
    $archive = & "$PSScriptRoot\Download-Eglantine.ps1"

    $stageDir = Join-Path $root ('.eglantine-stage-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $stageDir -ItemType Directory
    $expanded = Join-Path $stageDir 'expanded'
    Expand-Archive -LiteralPath $archive -DestinationPath $expanded
    $program = & "$PSScriptRoot\Inspect-Eglantine.ps1" $expanded
    foreach ($folder in $profiles) {
        $destination = Join-Path $stageDir (Split-Path $folder -Leaf)
        Copy-Item -LiteralPath $program -Destination $destination -Recurse
        $null = New-Item -Path (Join-Path $destination 'user') -ItemType Directory -Force
    }

    Copy-Item -LiteralPath "$payload\SDS-NX2-Room.exe" -Destination "$stageDir\SDS-NX2-Room"
    $probe = "$stageDir\SDS-NX2-Room\InputProbe"
    $null = New-Item -Path $probe -ItemType Directory
    $sdlArchive = Join-Path (Split-Path $archive -Parent) 'SDL3-3.4.22-win32-x64.zip'
    Expand-Archive -LiteralPath $sdlArchive -DestinationPath $probe
    if (!(Test-Path -LiteralPath "$probe\SDL3.dll" -PathType Leaf)) {throw 'The controller probe DLL is missing.'}

    $doc.Save("$stageDir\es_systems.cfg")
    [IO.File]::WriteAllText("$stageDir\native.ps1",$patchedNative,[Text.UTF8Encoding]::new($true))
    $sources = @{
        'host.exe'="$payload\SunshineDualScreen.exe"; 'es_systems.cfg'="$stageDir\es_systems.cfg";
        'native.ps1'="$stageDir\native.ps1"; 'Launch-Eglantine.ps1'="$PSScriptRoot\Launch-Eglantine.ps1";
        'Eglantine-Input.ps1'="$PSScriptRoot\Eglantine-Input.ps1"
    }
    $backup = Join-Path $backupRoot ('Eglantine-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    $null = New-Item -ItemType Directory -Path $backup
    $records = @(
        foreach ($name in $targets.Keys) {
            $file = $targets[$name]
            $original = $null
            if (Test-Path -LiteralPath $file -PathType Leaf) {
                Copy-Item -LiteralPath $file -Destination (Join-Path $backup $name)
                $original = Hash $file
                if ((Hash (Join-Path $backup $name)) -ne $original) {throw "Backup failed for $name"}
            }
            [pscustomobject]@{name=$name;original=$original;installed=(Hash $sources[$name])}
        }
    )
    $published = @()
    try {
        foreach ($folder in $profiles) {
            Move-Item -LiteralPath (Join-Path $stageDir (Split-Path $folder -Leaf)) -Destination $folder
            $published += $folder
        }
        foreach ($record in $records) {Replace-File $sources[$record.name] $targets[$record.name]}
        $null = New-Item -Path $romPath -ItemType Directory -Force
        ConvertTo-Json -InputObject $records | Set-Content -LiteralPath (Join-Path $backup 'installed.json') -Encoding UTF8
    } catch {
        Restore-Files $backup $records
        foreach ($folder in $published) {Move-Item -LiteralPath $folder -Destination $backup}
        throw
    }
    Write-Host "Installed the Eglantine and Flycast update. Rollback: $backup"
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
} finally {
    if ($stageDir -and (Test-Path -LiteralPath $stageDir)) {Remove-Item -LiteralPath $stageDir -Recurse -Force}
}
