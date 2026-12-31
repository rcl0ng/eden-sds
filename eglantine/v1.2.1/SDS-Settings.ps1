param([string]$Root = 'D:\RetroBatLink')

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$configDir = Join-Path $rootPath 'SunshineDualScreen\config'
$file = Join-Path $configDir 'eglantine-sds-lab.json'
$launcher = Join-Path $rootPath 'SunshineDualScreen\Launch-Eglantine.ps1'
$profiles = @(foreach ($seat in 1,2) {
    Join-Path $rootPath "emulators\SDS-NX2-P$seat\user\config\sdl2-config.ini"
})
if (!(Select-String -LiteralPath $launcher -SimpleMatch '# SDS matched Eglantine launcher v1' -Quiet)) {
    throw 'Install the matched-room package first.'
}

$options = [ordered]@{
    ReadyStagger = 'Launch P2 after P1 presents 120 frames'
    PipelineWorkers = 'Limit pipeline-build pool to four workers per seat'
    BackgroundShaders = 'Share one background shader slot'
    PressureEviction = 'Evict cold pipelines earlier under memory pressure'
    ReadOnlySeed = 'Seed empty Emulated GPU caches from a completed run'
    LegacyRoom = 'Use the old SDS-NX2-Room executable'
}
$renderer = [regex]'(?im)^\[Renderer\][^\r\n]*\r?\n(?<body>[\s\S]*?)(?=^\[|\z)'
$frameGen = [regex]'(?im)^[ \t]*frame_gen(?:\\default)?[ \t]*=[^\r\n]*(?:\r?\n|\z)'
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function Read-SdsSettings {
    $settings = [ordered]@{}
    $saved = if (Test-Path -LiteralPath $file -PathType Leaf) {
        Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    }
    foreach ($key in $options.Keys) {
        $value = if ($saved) { $saved.PSObject.Properties[$key] }
        $settings[$key] = [bool]($value -and $value.Value -eq $true)
    }
    return $settings
}

function Set-FrameGen([bool]$Enabled) {
    $changes = @()
    $applied = @()
    $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
    $backup = Join-Path $rootPath "SDS-backups\Eglantine-Matched-Room\$tag-FrameGen"
    $value = $Enabled.ToString().ToLowerInvariant()
    try {
        foreach ($path in $profiles) {
            $bytes = [IO.File]::ReadAllBytes($path)
            $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
            $offset = if ($bom) { 3 } else { 0 }
            $source = $utf8.GetString($bytes, $offset, $bytes.Length - $offset)
            $section = $renderer.Matches($source)
            if ($section.Count -ne 1) { throw "Expected exactly one Renderer section in $path" }
            $body = $section[0].Groups['body']
            $newline = if ($source.Contains("`r`n")) { "`r`n" } else { "`n" }
            $updated = $frameGen.Replace($body.Value, '')
            if ($updated -and !$updated.EndsWith("`n")) { $updated += $newline }
            $updated += "frame_gen=$value${newline}frame_gen\default=false$newline"
            $output = $source.Remove($body.Index, $body.Length).Insert($body.Index, $updated)
            if ($output -ceq $source) { continue }
            $seat = [Array]::IndexOf($profiles, $path) + 1
            $change = [pscustomobject]@{
                Path = $path; Stage = "$path.$tag.tmp"; Backup = Join-Path $backup "P$seat-sdl2-config.ini"
            }
            $changes += $change
            [IO.File]::WriteAllText($change.Stage, $output, [Text.UTF8Encoding]::new($bom, $true))
        }
        if ($changes.Count) {
            $null = New-Item -ItemType Directory -Path $backup
            foreach ($change in $changes) {
                [IO.File]::Replace($change.Stage, $change.Path, $change.Backup)
                $applied += $change
            }
            Write-Host "Frame gen set to $value for both seats. Backups: $backup"
        } else {
            Write-Host "Frame gen is already $value for both seats."
        }
    } catch {
        foreach ($change in $applied) {
            try { [IO.File]::Copy($change.Backup, $change.Path, $true) }
            catch { Write-Warning "Restore $($change.Path) from $($change.Backup)." }
        }
        throw
    } finally {
        foreach ($change in $changes) {
            if (Test-Path -LiteralPath $change.Stage) {
                Remove-Item -LiteralPath $change.Stage -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

function Save-SdsSettings($Settings) {
    $stage = "$file.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($stage, ($Settings | ConvertTo-Json), $utf8)
        if (Test-Path -LiteralPath $file -PathType Leaf) {
            [IO.File]::Replace($stage, $file, "$file.bak")
        } else {
            [IO.File]::Move($stage, $file)
        }
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Force }
    }
}

$keys = @($options.Keys)
while ($true) {
    $settings = Read-SdsSettings
    Write-Host ''
    Write-Host 'SDS Eglantine settings for the next launch'
    for ($i = 0; $i -lt 5; $i++) {
        $key = $keys[$i]
        $status = if ($settings[$key]) { 'ON' } else { 'OFF' }
        Write-Host "$($i + 1)  $($options[$key]) [$status]"
    }
    $mode = if ($settings.LegacyRoom) { 'Legacy' } else { 'Matched' }
    Write-Host "R  Switch room [$mode]"
    for ($i = 0; $i -lt $profiles.Count; $i++) {
        $profile = Get-Content -LiteralPath $profiles[$i] -Raw
        $body = $renderer.Match($profile).Groups['body'].Value
        $status = if ($body -match '(?im)^\s*frame_gen\s*=\s*true\s*$' -and
                      $body -match '(?im)^\s*frame_gen\\default\s*=\s*false\s*$') { 'ON' } else { 'OFF' }
        Write-Host "   P$($i + 1) frame gen [$status]"
    }
    Write-Host 'F  Turn frame gen ON on both seats'
    Write-Host 'G  Turn frame gen OFF on both seats'
    Write-Host 'V  Graphics presets and NVN cache budget'
    Write-Host 'S  Startup presets and worker counts'
    Write-Host 'M  Capture a memory snapshot'
    Write-Host 'Q  Quit'
    $choice = (Read-Host 'Choose an option').Trim().ToUpperInvariant()
    if ($choice -eq 'Q') { break }
    $helper = switch ($choice) {
        'V' { 'NX-Graphics-Tests.ps1' }
        'S' { 'Multi-Instance-Tests.ps1' }
        'M' { 'Check-NX-Memory.ps1' }
    }
    if ($helper) {
        try { & (Join-Path $PSScriptRoot $helper) -Root $rootPath }
        catch { Write-Warning $_.Exception.Message }
        continue
    }
    if ($choice -notmatch '^[1-5RFG]$') {
        Write-Host 'Choose 1-5, R, F, G, V, S, M, or Q.'
        continue
    }
    $lock = $null
    try {
        $lock = [IO.File]::Open((Join-Path $configDir 'game.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
            throw 'Close both game windows before changing the next launch.'
        }
        if ($choice -in 'F','G') {
            Set-FrameGen ($choice -eq 'F')
        } else {
            $settings = Read-SdsSettings
            $key = if ($choice -eq 'R') { 'LegacyRoom' } else { $keys[([int]$choice) - 1] }
            $settings[$key] = !$settings[$key]
            Save-SdsSettings $settings
        }
    } catch {
        Write-Warning $_.Exception.Message
    } finally {
        if ($lock) { $lock.Dispose() }
    }
}
