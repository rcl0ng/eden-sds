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
    MatchDynamic = 'Match Mario Kart World dynamic FPS (respects fixed 30)'
    NvnWorkers = 'Limit NVN compile and warmup pools'
    GentleEviction = 'Emulated GPU gentle eviction (64 per pass)'
    SplitBudget = 'Split NVN cache targets (1024 MiB images + 512 MiB mirrors each)'
    LowHints = 'Pace Windows cold hints and log call times'
    RamSavers = 'Reclaim idle Vulkan texture allocations when RAM is low'
    TextureCacheTest = 'Emulated GPU texture-cache targets (1536 MiB expected / 2304 MiB critical per seat)'
    LowLatency = 'Limit intermediate Vulkan presentation to two frames'
    ThreePresentBuffers = 'Use three intermediate Vulkan presentation buffers'
    WarmShaders = 'Warm Mario Kart World Emulated GPU shader records at launch'
    SharedShaderWarmup = 'Prepare shared MKW shaders and reuse the peer driver cache'
    SharedMemoryBudget = 'Give both seats a common system RAM floor for optional work'
    RollingLogs = 'Record rolling RAM, page reads and GPU memory'
    MkwAutoFps = 'Mario Kart World 1.8.0 linked race Auto 60/30/20/15 (speed HUD works either way)'
    NvidiaDlss = 'Request NVIDIA DLSS where temporal inputs are available'
    NvidiaReflex = 'Request NVIDIA Reflex render pacing'
    CadenceFrameGen2x = 'Cadence-aware 2x frame gen on both seats (requires frame gen and async Vulkan)'
    LegacyRoom = 'Use the old SDS-NX2-Room executable'
}
$renderer = [regex]'(?im)^\[Renderer\][^\r\n]*\r?\n(?<body>[\s\S]*?)(?=^\[|\z)'
function Invoke-SdsPerformanceTrace([ValidateSet('Start','Stop')][string]$Action) {
    $wpr = Join-Path $env:SystemRoot 'System32\wpr.exe'
    if (!(Test-Path -LiteralPath $wpr -PathType Leaf)) {
        throw 'Windows Performance Recorder (wpr.exe) was not found.'
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $principal = [Security.Principal.WindowsPrincipal]::new($identity)
        if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            throw 'Open SDS-Settings.bat as administrator to use CPU/GPU recording.'
        }
    } finally {
        $identity.Dispose()
    }

    $instance = 'SDS-Eglantine'
    $captureDir = Join-Path $configDir 'performance-trace'
    $started = Join-Path $captureDir 'active-start.txt'
    [void][IO.Directory]::CreateDirectory($captureDir)
    if ($Action -eq 'Start') {
        & $wpr -start CPU -start GPU -instancename $instance
        if ($LASTEXITCODE -ne 0) { throw "WPR start failed (exit $LASTEXITCODE)." }
        Set-Content -LiteralPath $started -Value (Get-Date -Format o) -Encoding UTF8
        Write-Host 'CPU/GPU recording started in memory mode. Stop it shortly after the race or disconnect.'
        return
    }

    # The collector only includes the last completed recording.
    $stage = Join-Path (Split-Path -Parent $configDir) ('.sds-performance-' + [Guid]::NewGuid().ToString('N') + '.etl')
    $capture = Join-Path $captureDir 'SDS-CPU-GPU.etl'
    & $wpr -stop $stage -instancename $instance
    if ($LASTEXITCODE -ne 0) {
        throw "WPR stop failed (exit $LASTEXITCODE). Any partial recording is at $stage."
    }
    Move-Item -LiteralPath $stage -Destination $capture -Force
    $begin = if (Test-Path -LiteralPath $started) { Get-Content -LiteralPath $started -Raw }
    Set-Content -LiteralPath (Join-Path $captureDir 'SDS-CPU-GPU.txt') -Encoding UTF8 -Value @(
        "Recording started $(([string]$begin).Trim())"
        "Recording saved $(Get-Date -Format o)"
        'Capture includes system-wide sampled CPU and GPU activity.'
    )
    Remove-Item -LiteralPath $started -ErrorAction SilentlyContinue
    Write-Host "Recording saved at $capture. Use L to include it with the SDS logs."
}

function Get-AsyncPresentationStatus {
    foreach ($path in $profiles) {
        $source = Get-Content -LiteralPath $path -Raw -ErrorAction Stop
        $section = $renderer.Match($source)
        $saved = $section.Groups['body'].Value
        [bool]($saved -match '(?im)^[ \t]*async_presentation[ \t]*=[ \t]*true[ \t]*\r?$' -and
               $saved -match '(?im)^[ \t]*async_presentation\\default[ \t]*=[ \t]*false[ \t]*\r?$')
    }
}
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
    if ($settings.GentleEviction) { $settings.PressureEviction = $false }
    return $settings
}

function Set-RendererBoolean([ValidateSet('frame_gen','async_presentation')][string]$Name,
                             [bool]$Enabled) {
    $changes = @()
    $applied = @()
    $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
    $backup = Join-Path $rootPath "SDS-backups\Eglantine-Matched-Room\$tag-$Name"
    $keyPattern = [regex]('(?im)^[ \t]*' + $Name + '(?:\\default)?[ \t]*=[^\r\n]*(?:\r?\n|\z)')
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
            $updated = $keyPattern.Replace($body.Value, '')
            if ($updated -and !$updated.EndsWith("`n")) { $updated += $newline }
            $updated += "$Name=$value${newline}$Name\default=false$newline"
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
            Write-Host "$Name set to $value for both seats. Backups: $backup"
        } else {
            Write-Host "$Name is already $value for both seats."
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

function Add-TextureCacheTestToLauncher {
    $marker = '# SDS texture-cache test'
    $source = [IO.File]::ReadAllText($launcher, $utf8)
    if ($source.Contains($marker)) { return }

    $defaults = [regex]'(?m)^    RollingLogs = \$false(?=\r?$)'
    $seatFlags = [regex]'(?m)^        \$info\.EnvironmentVariables\[''SDS_RAM_SAVERS''\] = \[string\]\[int\]\$sdsTuning\.RamSavers(?=\r?$)'
    if ($defaults.Matches($source).Count -ne 1 -or $seatFlags.Matches($source).Count -ne 1) {
        throw 'Cannot add the texture-cache test to this launcher layout.'
    }

    $newline = if ($source.Contains("`r`n")) { "`r`n" } else { "`n" }
    $settingsMatch = $defaults.Match($source)
    $updated = $source.Insert($settingsMatch.Index + $settingsMatch.Length,
        "$newline    $marker$newline    TextureCacheTest = `$false")
    $launchFlags = @'
        if ($sdsTuning.TextureCacheTest) {
            $info.EnvironmentVariables['EDEN_NX2_TC_EXPECTED_MIB'] = '1536'
            $info.EnvironmentVariables['EDEN_NX2_TC_CRITICAL_MIB'] = '2304'
            Note "P$seat texture-cache test: expected 1536 MiB, critical 2304 MiB"
        }
'@
    $updated = $updated.Insert($seatFlags.Match($updated).Index,
        $launchFlags.Replace("`r`n", "`n").Replace("`n", $newline) + $newline)

    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($updated, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw "The updated SDS launcher did not parse. $($errors[0].Message)" }

    $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
    $backupDir = Join-Path $rootPath "SDS-backups\Eglantine-Matched-Room\$tag-TextureCache"
    $backup = Join-Path $backupDir 'Launch-Eglantine.ps1'
    $stage = "$launcher.$tag.tmp"
    try {
        $null = New-Item -ItemType Directory -Path $backupDir -Force
        $bytes = [IO.File]::ReadAllBytes($launcher)
        $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
        if ([IO.File]::ReadAllText($launcher, $utf8) -cne $source) {
            throw 'The SDS launcher changed during setup. Retry the texture-cache toggle.'
        }
        [IO.File]::WriteAllText($stage, $updated, [Text.UTF8Encoding]::new($bom, $true))
        [IO.File]::Replace($stage, $launcher, $backup)
        Write-Host "Launcher backup: $backup"
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Force }
    }
}


function Test-SdsShaderSnapshot([string]$Staging, [int]$Seat) {
    $drivers = @(Get-ChildItem -LiteralPath $Staging -Directory -Filter 'driver-*')
    if ($drivers.Count -ne 1) { return $false }
    $directory = $drivers[0].FullName
    try {
        $marker = Get-Content -LiteralPath (Join-Path $directory "p$Seat-ready") -Raw -ErrorAction Stop
        $snapshot = Get-Item -LiteralPath (Join-Path $directory 'builder.bin') -ErrorAction Stop
    } catch { return $false }

    $expectedBytes = 0L
    return ([long]::TryParse($marker, [ref]$expectedBytes) -and
            $expectedBytes -gt 44 -and $snapshot.Length -eq $expectedBytes)
}

function Build-SharedMkwShaderCache {
    $romPath = (Read-Host 'Enter the Mario Kart World file path used by SDS, or press Enter to cancel').Trim().Trim('"')
    if (!$romPath) { return }
    $game = Get-Item -LiteralPath $romPath -ErrorAction Stop
    if ($game.PSIsContainer -or $game -isnot [IO.FileInfo]) { throw 'Choose the game file used to launch MKW in SDS.' }

    $seatApps = @(foreach ($seat in 1,2) {
        Join-Path $rootPath "emulators\SDS-NX2-P$seat\eden-cli.exe"
    })
    $appStamp = (Get-FileHash -LiteralPath $seatApps[0] -Algorithm SHA256).Hash
    if ((Get-FileHash -LiteralPath $seatApps[1] -Algorithm SHA256).Hash -ne $appStamp) {
        throw 'Both seats must have the same Eglantine build before preparing their shared cache.'
    }
    $romStamp = '{0}|{1}|{2}' -f $game.FullName, $game.Length, $game.LastWriteTimeUtc.Ticks
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        $seedKey = [BitConverter]::ToString($hash.ComputeHash(
            [Text.Encoding]::UTF8.GetBytes("sds-driver-v1|$($romStamp.ToUpperInvariant())"))).Replace('-', '')
    } finally { $hash.Dispose() }

    $pool = Join-Path $configDir "eglantine-driver-pools\$seedKey"
    $staging = Join-Path $pool ('builder-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $staging -Force
    try {
        for ($i = 0; $i -lt $seatApps.Count; $i++) {
            $seat = $i + 1
            Write-Host "Preparing recorded MKW shaders from P$seat's Emulated GPU cache..."
            $info = New-Object Diagnostics.ProcessStartInfo
            $info.FileName = $seatApps[$i]
            $info.WorkingDirectory = Split-Path -Parent $seatApps[$i]
            $info.Arguments = '"' + $game.FullName + '"'
            $info.UseShellExecute = $false
            $info.EnvironmentVariables['SDS_BUILD_SHARED_SHADER_CACHE'] = '1'
            $info.EnvironmentVariables['SDS_SHARED_SHADER_POOL'] = $staging
            $info.EnvironmentVariables['SDS_NATIVE_SEAT'] = [string]$seat
            $info.EnvironmentVariables['SDS_MKW_AUTO_FPS'] = '0'
            $info.EnvironmentVariables.Remove('EDEN_NX2_SAVESTATE_LOAD')
            $info.EnvironmentVariables.Remove('EDEN_CLI_RESTART_HANDOFF')
            $info.EnvironmentVariables.Remove('SDS_PIPELINE_CACHE_SEED')
            $process = [Diagnostics.Process]::Start($info)
            try {
                $exitGrace = $null
                $stoppedAfterPublish = $false
                while (!$process.WaitForExit(500)) {
                    if (!(Test-SdsShaderSnapshot -Staging $staging -Seat $seat)) {
                        $exitGrace = $null
                        continue
                    }
                    if (!$exitGrace) {
                        $exitGrace = [Diagnostics.Stopwatch]::StartNew()
                        continue
                    }
                    if ($exitGrace.Elapsed.TotalSeconds -lt 15) { continue }

                    try {
                        $process.Kill()
                        $stoppedAfterPublish = $true
                    } catch {
                        if (!$process.HasExited) { throw }
                    }
                    if (!$process.WaitForExit(10000)) {
                        throw "The completed P$seat shader-builder process could not be stopped."
                    }
                    if ($stoppedAfterPublish) {
                        Write-Host "P$seat cache verified. Closed the builder after its shutdown stalled."
                    }
                    break
                }
                if ($process.ExitCode -ne 0 -and !$stoppedAfterPublish) {
                    throw "P$seat shader preparation exited with code $($process.ExitCode). Check its Eglantine log."
                }
                if (!(Test-SdsShaderSnapshot -Staging $staging -Seat $seat)) {
                    throw "P$seat exited without publishing a complete driver cache. Check its Eglantine log."
                }
            } finally { $process.Dispose() }
        }

        $drivers = @(Get-ChildItem -LiteralPath $staging -Directory -Filter 'driver-*')
        if ($drivers.Count -ne 1 -or
            !(Test-Path -LiteralPath (Join-Path $drivers[0].FullName 'p1-ready') -PathType Leaf) -or
            !(Test-Path -LiteralPath (Join-Path $drivers[0].FullName 'p2-ready') -PathType Leaf)) {
            throw 'The builder did not produce a verified shared cache for both seats. Check both logs and confirm both seats use the same Vulkan adapter and have recorded shaders.'
        }
        $driver = $drivers[0]
        $source = Join-Path $driver.FullName 'builder.bin'
        $destinationDir = Join-Path $pool $driver.Name
        $null = New-Item -ItemType Directory -Path $destinationDir -Force
        $destination = Join-Path $destinationDir 'builder.bin'
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            [IO.File]::Replace($source, $destination, (Join-Path $staging 'previous-builder.bin'))
        } else {
            [IO.File]::Move($source, $destination)
        }

        $settings = Read-SdsSettings
        $settings.SharedShaderWarmup = $true
        Save-SdsSettings $settings
        Write-Host "Prepared cache: $destination"
        Write-Host 'Shared shader cache prepared. Z is on for the next launch.'
    } finally {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$keys = @($options.Keys)
while ($true) {
    $settings = Read-SdsSettings
    Write-Host ''
    Write-Host 'SDS Eglantine settings for the next launch'
    try {
        & (Join-Path $PSScriptRoot 'NX-Graphics-Tests.ps1') -Root $rootPath -Action Show
        & (Join-Path $PSScriptRoot 'Multi-Instance-Tests.ps1') -Root $rootPath -Action Show
    } catch { Write-Warning $_.Exception.Message }
    Write-Host ''
    $dual = Select-String -LiteralPath $launcher -SimpleMatch '# SDS dual tuning v2' -Quiet
    if (!$dual) { Write-Warning 'Run the new Build.bat and Install.bat before enabling 6-10.' }
    for ($i = 0; $i -lt 10; $i++) {
        $key = $keys[$i]
        $status = if ($settings[$key]) { 'ON' } else { 'OFF' }
        Write-Host "$($i + 1)  $($options[$key]) [$status]"
    }
    $mode = if ($settings.LegacyRoom) { 'Legacy' } else { 'Matched' }
    Write-Host "R  Switch room [$mode]"
    Write-Host 'A  Odin   (P1) renderer, resolution or frame gen'
    Write-Host 'B  Magmi  (P2) renderer, resolution or frame gen'
    Write-Host 'F  Turn frame gen ON on both seats'
    Write-Host 'G  Turn frame gen OFF on both seats'
    Write-Host 'V  Graphics presets and NVN cache budget'
    Write-Host 'S  Startup presets and worker counts'
    $sessionBuild = Select-String -LiteralPath $launcher -SimpleMatch '# SDS session performance v3' -Quiet
    $sessionKeys = [ordered]@{C='RamSavers'; U='TextureCacheTest'; D='LowLatency'; W='WarmShaders'; T='RollingLogs'}
    if (Select-String -LiteralPath $launcher -SimpleMatch '# SDS Auto graphics v4' -Quiet) {
        $sessionKeys['K'] = 'MkwAutoFps'
        $sessionKeys['J'] = 'NvidiaDlss'
        $sessionKeys['N'] = 'NvidiaReflex'
    }
    if (Select-String -LiteralPath $launcher -SimpleMatch '# SDS cadence-aware frame gen' -Quiet) {
        $sessionKeys['H'] = 'CadenceFrameGen2x'
    }
    $raceMetrics = Select-String -LiteralPath $launcher -SimpleMatch '# SDS race metrics and buffers' -Quiet
    if ($raceMetrics) {
        $sessionKeys['P'] = 'ThreePresentBuffers'
        try {
            $asyncStatus = @(Get-AsyncPresentationStatus | ForEach-Object { if ($_) { 'ON' } else { 'OFF' } })
            Write-Host "E  Toggle async Vulkan presentation (P1 $($asyncStatus[0]), P2 $($asyncStatus[1]))"
        } catch {
            Write-Host 'E  Toggle async Vulkan presentation on both seats'
        }
    }
    if (Select-String -LiteralPath $launcher -SimpleMatch '# SDS shared shader warmup and RAM budget' -Quiet) {
        $sessionKeys['Z'] = 'SharedShaderWarmup'
        $sessionKeys['I'] = 'SharedMemoryBudget'
    }
    if ($sessionBuild) {
        foreach ($entry in $sessionKeys.GetEnumerator()) {
            $status = if ($settings[$entry.Value]) { 'ON' } else { 'OFF' }
            Write-Host "$($entry.Key)  $($options[$entry.Value]) [$status]"
        }
    }
    $standaloneBuilder = Select-String -LiteralPath $launcher -SimpleMatch '# SDS standalone MKW shader builder' -Quiet
    if ($standaloneBuilder) { Write-Host 'BUILD  Prepare the MKW shader cache for both seats before launch' }
    Write-Host 'M  Capture a memory snapshot'
    Write-Host 'TRACE     Start CPU/GPU recording (administrator)'
    Write-Host 'STOPTRACE Save CPU/GPU recording'
    Write-Host 'L  Collect all SDS logs, config and memory into one ZIP'
    Write-Host 'LF Collect logs and full config for local use (includes credentials)'
    Write-Host 'X  Quit the entire SDS session, including RetroBat'
    Write-Host 'Q  Quit'
    $choice = (Read-Host 'Choose an option').Trim().ToUpperInvariant()
    if ($choice -eq 'Q') { break }
    if ($choice -in 'TRACE','STOPTRACE') {
        try {
            $action = if ($choice -eq 'TRACE') { 'Start' } else { 'Stop' }
            Invoke-SdsPerformanceTrace -Action $action
        } catch {
            Write-Warning $_.Exception.Message
        }
        continue
    }
    $helper = switch ($choice) {
        'A' { 'NX-Graphics-Tests.ps1' }
        'B' { 'NX-Graphics-Tests.ps1' }
        'V' { 'NX-Graphics-Tests.ps1' }
        'S' { 'Multi-Instance-Tests.ps1' }
        'M' { 'Check-NX-Memory.ps1' }
        'L' { 'SDS-Diagnostics.ps1' }
        'LF' { 'SDS-Diagnostics.ps1' }
        'X' { 'SDS-Diagnostics.ps1' }
    }
    if ($helper) {
        $extra = @{}
        if ($choice -in 'A','B') {
            $extra.Action = if ($choice -eq 'A') { 'Odin' } else { 'Magmi' }
        }
        if ($choice -eq 'X') { $extra.Action = 'ForceQuit' }
        if ($choice -eq 'LF') { $extra.IncludePrivateConfig = $true }
        try { & (Join-Path $PSScriptRoot $helper) -Root $rootPath @extra }
        catch { Write-Warning $_.Exception.Message }
        continue
    }
    if ($choice -notmatch '^(?:[1-9RFG]|10)$' -and !($raceMetrics -and $choice -eq 'E') -and
        !($standaloneBuilder -and $choice -eq 'BUILD') -and
        !($sessionBuild -and $sessionKeys.Contains($choice))) {
        Write-Host 'Choose a key shown in the menu.'
        continue
    }
    $lock = $null
    try {
        $lock = [IO.File]::Open((Join-Path $configDir 'game.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
            throw 'Close both game windows before changing the next launch.'
        }
        if ($choice -eq 'BUILD') {
            Build-SharedMkwShaderCache
        } elseif ($choice -in 'F','G') {
            Set-RendererBoolean 'frame_gen' ($choice -eq 'F')
        } elseif ($choice -eq 'E') {
            $asyncStatus = @(Get-AsyncPresentationStatus)
            Set-RendererBoolean 'async_presentation' ($asyncStatus -contains $false)
        } else {
            $settings = Read-SdsSettings
            $key = if ($choice -eq 'R') { 'LegacyRoom' }
                elseif ($sessionKeys.Contains($choice)) { $sessionKeys[$choice] }
                else { $keys[([int]$choice) - 1] }
            if (!$dual -and $key -in $keys[5..9]) { throw 'Install the dual tuning build first.' }
            $settings[$key] = !$settings[$key]
            if ($settings[$key] -and $key -eq 'ThreePresentBuffers') { $settings.LowLatency = $false }
            if ($settings[$key] -and $key -eq 'LowLatency') { $settings.ThreePresentBuffers = $false }
            if ($settings[$key] -and $key -eq 'GentleEviction') { $settings.PressureEviction = $false }
            if ($settings[$key] -and $key -eq 'PressureEviction') { $settings.GentleEviction = $false }
            if ($key -eq 'TextureCacheTest' -and $settings[$key]) {
                Add-TextureCacheTestToLauncher
            }
            Save-SdsSettings $settings
        }
    } catch {
        Write-Warning $_.Exception.Message
    } finally {
        if ($lock) { $lock.Dispose() }
    }
}
