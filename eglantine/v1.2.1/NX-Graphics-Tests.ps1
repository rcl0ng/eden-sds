param(
    [string]$Root = 'D:\RetroBatLink',
    [ValidateSet('Menu','Odin','Magmi','Show','Reference','NoFrameGen','P2Emulated','P1Emulated','P1RendererOnly','HalfScale','CacheBudget','AutoCache','Restore')]
    [string]$Action = 'Menu',
    [ValidateRange(1,65536)][int]$BudgetMiB = 1536
)

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$backupRoot = Join-Path $rootPath 'SDS-backups\Eglantine-Graphics-Tests'
$baseline = Join-Path $backupRoot 'Original-Graphics.json'
$launcher = Join-Path $rootPath 'SunshineDualScreen\Launch-Eglantine.ps1'
$cacheBlockPattern = [regex]'(?m)^[ \t]*# BEGIN SDS graphics menu NVN cache budget\r?\n[\s\S]*?^[ \t]*# END SDS graphics menu NVN cache budget(?:\r?\n|\z)'
$cacheAmountPattern = '(?m)^[ 	]*\$info\.EnvironmentVariables\[''EDEN_NX2_NVN_STORAGE_BUDGET_MIB''\][ 	]*=[ 	]*''(?<mib>[0-9]+)'''
$settings = @('graphics_path','nx2_render_target','resolution_setup','frame_gen')
$rendererPattern = [regex]'(?im)^\[Renderer\][^\r\n]*\r?\n(?<body>[\s\S]*?)(?=^\[|\z)'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$profiles = @(
    (Join-Path $rootPath 'emulators\SDS-NX2-P1\user\config\sdl2-config.ini')
    (Join-Path $rootPath 'emulators\SDS-NX2-P2\user\config\sdl2-config.ini')
)

$presetNvn = [ordered]@{graphics_path='0'; nx2_render_target='1'; resolution_setup='3'; frame_gen='false'}
$presetEmulated = [ordered]@{graphics_path='1'; nx2_render_target='0'; resolution_setup='2'; frame_gen='false'}
$presetHalf = [ordered]@{graphics_path='0'; nx2_render_target='0'; resolution_setup='1'; frame_gen='false'}
$presetReference = [ordered]@{graphics_path='0'; nx2_render_target='1'; resolution_setup='3'; frame_gen='true'}

function Get-KeyPattern([string]$Key) {
    return [regex]::new('(?im)^[ \t]*' + [regex]::Escape($Key) + '[ \t]*=(?<value>[^\r\n]*)(?=\r?$)')
}

function Get-ConfigState([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
    $offset = if ($bom) { 3 } else { 0 }
    $text = $utf8.GetString($bytes, $offset, $bytes.Length - $offset)
    $sections = $rendererPattern.Matches($text)
    if ($sections.Count -ne 1) {
        throw "Expected exactly one Renderer section in $Path."
    }
    $body = $sections[0].Groups['body']
    $values = [ordered]@{}
    foreach ($key in $settings) {
        foreach ($name in $key, "$key\default") {
            $found = (Get-KeyPattern $name).Matches($body.Value)
            if ($found.Count -gt 1) {
                throw "Duplicate Renderer key '$name' in $Path."
            }
            $values[$name] = if ($found.Count -eq 1) { $found[0].Groups['value'].Value } else { $null }
        }
    }
    [pscustomobject]@{Path=$Path; Bytes=$bytes; Bom=$bom; Text=$text; Body=$body; Values=$values}
}

function New-PresetValues($Preset) {
    $values = [ordered]@{}
    foreach ($key in $settings) {
        $values[$key] = [string]$Preset[$key]
        $values["$key\default"] = 'false'
    }
    return ,$values
}

function Get-PatchedText($State, $Values) {
    $body = $State.Body.Value
    $newline = if ($State.Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    foreach ($entry in $Values.GetEnumerator()) {
        $found = (Get-KeyPattern $entry.Key).Match($body)
        if ($found.Success) {
            $value = $found.Groups['value']
            if ($null -eq $entry.Value) {
                $end = $found.Index + $found.Length
                if ($end -lt $body.Length -and $body[$end] -eq "`r") { $end++ }
                if ($end -lt $body.Length -and $body[$end] -eq "`n") { $end++ }
                $body = $body.Remove($found.Index, $end - $found.Index)
            } else {
                $body = $body.Remove($value.Index, $value.Length).Insert($value.Index, [string]$entry.Value)
            }
        } elseif ($null -ne $entry.Value) {
            if ($body.Length -and !$body.EndsWith("`n")) { $body += $newline }
            $body += "$($entry.Key)=$($entry.Value)$newline"
        }
    }
    return $State.Text.Remove($State.Body.Index, $State.Body.Length).Insert($State.Body.Index, $body)
}

function Get-SavedValues($Record) {
    $values = [ordered]@{}
    foreach ($key in $settings) {
        foreach ($name in $key, "$key\default") {
            $property = $Record.PSObject.Properties[$name]
            if (!$property -or ($null -ne $property.Value -and
                ($property.Value -isnot [string] -or $property.Value -match '[\r\n]'))) {
                throw 'The saved original settings file is invalid.'
            }
            $values[$name] = $property.Value
        }
    }
    return ,$values
}

function Get-CacheBlock([string]$Source) {
    $blocks = $cacheBlockPattern.Matches($Source)
    if ($blocks.Count -gt 1) { throw 'More than one managed NVN budget block was found.' }
    if ($blocks.Count -eq 0) { return $null }
    return $blocks[0]
}

function Get-InstalledCacheBudget {
    if (!(Test-Path -LiteralPath $launcher -PathType Leaf)) {
        return 'launcher file missing'
    }
    $block = Get-CacheBlock ([IO.File]::ReadAllText($launcher, $utf8))
    if (!$block) { return 'SDS default (1536 MiB ceiling)' }
    $amount = [regex]::Match($block.Value, $cacheAmountPattern)
    if (!$amount.Success) { throw 'The managed NVN budget block does not contain a valid number.' }
    return "$($amount.Groups['mib'].Value) MiB per NVN seat"
}

function Open-SdsGameLock {
    $gameLockPath = Join-Path $rootPath 'SunshineDualScreen\config\game.lock'
    if (Test-Path -LiteralPath (Split-Path $gameLockPath -Parent) -PathType Container) {
        try {
            return [IO.File]::Open($gameLockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        } catch [IO.IOException] {
            throw 'SDS has a game session open. Quit both seats, then retry.'
        }
    }
}

function Assert-EglantineClosed {
    if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
        throw 'Exit the game and Eglantine room on both seats before applying a test.'
    }
}

function Set-NvnCacheBudget([int]$MiB) {
    Assert-EglantineClosed
    if (!(Test-Path -LiteralPath $launcher -PathType Leaf)) {
        throw "Cannot find the SDS Eglantine launcher at $launcher."
    }
    $lock = $null
    $stage = $null
    try {
        $lock = Open-SdsGameLock
        $bytes = [IO.File]::ReadAllBytes($launcher)
        $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
        $offset = if ($bom) { 3 } else { 0 }
        $source = $utf8.GetString($bytes, $offset, $bytes.Length - $offset)
        $old = Get-CacheBlock $source
        $underlying = if ($old) { $source.Remove($old.Index, $old.Length) } else { $source }
        if ($MiB -eq 0) {
            $updated = $underlying
        } else {
            if ($underlying -match '\bEDEN_NX2_NVN_STORAGE_BUDGET_MIB\b') {
                throw 'The launcher already sets a custom NVN cache budget outside this menu. No changes made.'
            }
            $anchor = [regex]'(?m)^(?<indent>[ \t]*)\$runner[ \t]*=[ \t]*\[Diagnostics\.Process\]::Start\(\$info\)[ \t]*(?=\r?$)'
            $starts = $anchor.Matches($underlying)
            $seatPattern = '(?m)^[ \t]*\$info\.EnvironmentVariables\[[''"]SDS_NATIVE_SEAT[''"]\][ \t]*=[ \t]*\[string\]\$seat[ \t]*\r?$'
            if ($starts.Count -ne 1 -or $underlying -notmatch $seatPattern) {
                throw "This launcher does not match the supported SDS layout. No changes made. File: $launcher"
            }
            $line = $starts[0]
            $newline = if ($source.Contains("`r`n")) { "`r`n" } else { "`n" }
            $block = @(
                '# BEGIN SDS graphics menu NVN cache budget'
                ('$info.EnvironmentVariables[''EDEN_NX2_NVN_STORAGE_BUDGET_MIB''] = ''{0}''' -f $MiB)
                ('Note "P$seat NVN storage cache override: {0} MiB"' -f $MiB)
                '# END SDS graphics menu NVN cache budget'
            ) | ForEach-Object { $line.Groups['indent'].Value + $_ }
            $updated = $underlying.Insert($line.Index, ($block -join $newline) + $newline)
        }
        if ($updated -ceq $source) {
            Write-Host 'The selected cache-budget setting is already in place.'
            return
        }
        $tokens = $null
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($updated, [ref]$tokens, [ref]$errors)
        if ($errors.Count) { throw "The patched launcher did not parse. $($errors[0].Message)" }

        $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
        $folder = Join-Path $backupRoot "$tag-NvnCache"
        $null = New-Item -ItemType Directory -Path $folder -Force
        $backup = Join-Path $folder 'Launch-Eglantine.ps1'
        $stage = "$launcher.$tag.tmp"
        [IO.File]::WriteAllText($stage, $updated, [Text.UTF8Encoding]::new($bom, $true))
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($launcher)) -cne
            [Convert]::ToBase64String($bytes)) {
            throw 'Another program changed the launcher during setup. Retry with the game closed.'
        }
        [IO.File]::Replace($stage, $launcher, $backup)
        Write-Host "NVN cache budget: $(Get-InstalledCacheBudget)."
        Write-Host "Launcher backup: $backup"
        Write-Host 'Applies on the next launch through RetroBat Link.'
    } finally {
        if ($stage -and (Test-Path -LiteralPath $stage)) {
            Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
        }
        if ($lock) { $lock.Dispose() }
    }
}

function Show-Current {
    for ($i = 0; $i -lt $profiles.Count; $i++) {
        $state = Get-ConfigState $profiles[$i]
        $v = $state.Values
        $path = if ($v['graphics_path\default'] -eq 'false' -and $v['graphics_path'] -eq '0') {
            'NVN (VTX-HLE)'
        } else { 'Emulated GPU' }
        $scale = switch ($v['resolution_setup']) {
            '1' { '0.5x' }
            '2' { '0.75x' }
            '3' { '1x' }
            default { "scale code $($v['resolution_setup'])" }
        }
        if ($v['resolution_setup\default'] -ne 'false') { $scale = '1x' }
        $target = $scale
        if ($path -eq 'NVN (VTX-HLE)' -and $v['nx2_render_target\default'] -eq 'false') {
            $target = switch ($v['nx2_render_target']) {
                '1' { '720p preset' }
                '2' { '1080p preset' }
                '3' { '1440p preset' }
                '4' { '2160p preset' }
                default { $scale }
            }
        }
        $fg = if ($v['frame_gen\default'] -eq 'false' -and $v['frame_gen'] -eq 'true') { 'on' } else { 'off' }
        Write-Host ('P{0}  {1,-14} {2,-16} Frame gen {3}' -f ($i + 1), $path, $target, $fg)
    }
    $tuningPath = Join-Path $rootPath 'SunshineDualScreen\config\eglantine-sds-lab.json'
    $note = ''
    if ((Test-Path -LiteralPath $tuningPath) -and
        (Get-Content -LiteralPath $tuningPath -Raw | ConvertFrom-Json).SplitBudget -eq $true) {
        $note = ' (option 9 limits images to at most 1024 MiB per seat)'
    }
    Write-Host "NVN storage cache: $(Get-InstalledCacheBudget)$note"
}

function Set-GraphicsTest([string]$Choice, [int]$Seat = 0, [string]$Edit = '') {
    Assert-EglantineClosed
    $null = New-Item -ItemType Directory -Path $backupRoot -Force
    $lockPath = Join-Path $backupRoot 'settings.lock'
    $lock = $null
    $gameLock = $null
    $plans = @()
    $applied = @()
    try {
        $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $gameLock = Open-SdsGameLock
        $states = @($profiles | ForEach-Object { Get-ConfigState $_ })
        $values = @(switch ($Choice) {
            'Seat' {
                if ($Seat -notin 1,2) { throw 'Invalid seat.' }
                $one = [ordered]@{}
                switch ($Edit) {
                    'H' { $one.graphics_path = '0' }
                    'E' { $one.graphics_path = '1' }
                    'F' { $one.frame_gen = 'true' }
                    'G' { $one.frame_gen = 'false' }
                    { $_ -in '1','2','3' } {
                        $one.resolution_setup = $Edit
                        $one.nx2_render_target = '0'
                    }
                    { $_ -in '4','5' } {
                        $v = $states[$Seat-1].Values
                        if ($v.graphics_path -ne '0' -or $v['graphics_path\default'] -ne 'false') {
                            throw 'Select H for NVN first, or use a scale (1-3) with Emulated GPU.'
                        }
                        $one.nx2_render_target = if ($Edit -eq '4') { '1' } else { '2' }
                        $one.resolution_setup = '3'
                    }
                    default { throw 'Invalid seat setting.' }
                }
                foreach ($name in @($one.Keys)) { $one["$name\default"] = 'false' }
                foreach ($number in 1,2) {
                    if ($number -eq $Seat) { ,$one } else { ,([ordered]@{}) }
                }
            }
            'Reference'  { New-PresetValues $presetReference; New-PresetValues $presetReference }
            'NoFrameGen' { New-PresetValues $presetNvn; New-PresetValues $presetNvn }
            'P2Emulated' { New-PresetValues $presetNvn; New-PresetValues $presetEmulated }
            'P1Emulated' { New-PresetValues $presetEmulated; New-PresetValues $presetNvn }
            'P1RendererOnly' {
                [ordered]@{graphics_path=$presetEmulated.graphics_path; 'graphics_path\default'='false'}
                [ordered]@{}
            }
            'HalfScale'  { New-PresetValues $presetHalf; New-PresetValues $presetHalf }
            'Restore' {
                if (!(Test-Path -LiteralPath $baseline -PathType Leaf)) {
                    throw 'No original settings have been saved yet.'
                }
                $saved = Get-Content -LiteralPath $baseline -Raw | ConvertFrom-Json
                if ($saved.Version -ne 1 -or $saved.Root -ine $rootPath) {
                    throw 'The saved original settings do not match this SDS install.'
                }
                Get-SavedValues $saved.P1
                Get-SavedValues $saved.P2
            }
        })
        $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
        $backup = Join-Path $backupRoot "$tag-$Choice"
        for ($i = 0; $i -lt $states.Count; $i++) {
            $state = $states[$i]
            $updated = Get-PatchedText $state $values[$i]
            if ($updated -ceq $state.Text) { continue }
            $plans += [pscustomobject]@{
                State=$state; Text=$updated; Stage="$($state.Path).$tag.tmp"
                Backup=(Join-Path $backup "P$($i + 1)-sdl2-config.ini")
            }
        }
        if (!$plans.Count) { Write-Host 'These settings are already in place.'; return }

        if (!(Test-Path -LiteralPath $baseline)) {
            $record = [ordered]@{Version=1; Root=$rootPath; P1=$states[0].Values; P2=$states[1].Values}
            $baselineStage = "$baseline.$tag.tmp"
            try {
                [IO.File]::WriteAllText($baselineStage, ($record | ConvertTo-Json -Depth 5), $utf8)
                [IO.File]::Move($baselineStage, $baseline)
            } finally {
                if (Test-Path -LiteralPath $baselineStage) { Remove-Item -LiteralPath $baselineStage -Force }
            }
        }
        $null = New-Item -ItemType Directory -Path $backup -Force
        foreach ($plan in $plans) {
            [IO.File]::WriteAllText($plan.Stage, $plan.Text, [Text.UTF8Encoding]::new($plan.State.Bom, $true))
        }
        foreach ($plan in $plans) {
            $path = $plan.State.Path
            if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -cne
                [Convert]::ToBase64String($plan.State.Bytes)) {
                throw "A program changed $path. Close the game and retry."
            }
            [IO.File]::Replace($plan.Stage, $path, $plan.Backup)
            $applied += $plan
        }
        Write-Host "Applied $Choice. Backups saved in $backup."
        Write-Host 'Launch through RetroBat Link for the next test.'
    } catch {
        foreach ($plan in $applied) {
            try {
                [IO.File]::Copy($plan.Backup, $plan.State.Path, $true)
            } catch {
                Write-Warning "Automatic rollback failed for $($plan.State.Path). Backup: $($plan.Backup)"
            }
        }
        throw
    } finally {
        foreach ($plan in $plans) {
            if (Test-Path -LiteralPath $plan.Stage) {
                Remove-Item -LiteralPath $plan.Stage -Force -ErrorAction SilentlyContinue
            }
        }
        if ($gameLock) { $gameLock.Dispose() }
        if ($lock) { $lock.Dispose() }
    }
}

function Edit-OneSeat([int]$Seat) {
    $label = if ($Seat -eq 1) { 'Odin' } else { 'Magmi' }
    while ($true) {
        Show-Current
        Write-Host "P$Seat $label only. The other profile stays unchanged."
        Write-Host 'H  NVN (VTX-HLE)     E  Emulated GPU    (renderer only)'
        Write-Host '1  0.5x             2  0.75x           3  1x'
        Write-Host '4  NVN 720p         5  NVN 1080p'
        Write-Host 'F  Frame gen ON     G  Frame gen OFF   Q  Back'
        $edit = (Read-Host 'Choose one setting').Trim().ToUpperInvariant()
        if ($edit -eq 'Q') { return }
        try { Set-GraphicsTest 'Seat' $Seat $edit } catch { Write-Warning $_.Exception.Message }
    }
}

if ($Action -eq 'Odin') { Edit-OneSeat 1; return }
if ($Action -eq 'Magmi') { Edit-OneSeat 2; return }
if ($Action -eq 'Show') { Show-Current; return }
if ($Action -eq 'CacheBudget') { Set-NvnCacheBudget $BudgetMiB; return }
if ($Action -eq 'AutoCache') { Set-NvnCacheBudget 0; return }
if ($Action -ne 'Menu') { Set-GraphicsTest $Action; Show-Current; return }

$choices = @{
    '1'='Reference'; '2'='NoFrameGen'; '3'='P2Emulated'
    '4'='P1Emulated'; '5'='HalfScale'; '8'='P1RendererOnly'; 'R'='Restore'
}
Write-Host 'SDS Eglantine graphics tests'
Write-Host "Profiles under $rootPath"
while ($true) {
    Write-Host ''
    try { Show-Current } catch { Write-Warning $_.Exception.Message }
    Write-Host ''
    Write-Host '1  Both NVN 720p, frame gen ON'
    Write-Host '2  Both NVN 720p, frame gen OFF'
    Write-Host '3  P1 NVN 720p, P2 Emulated GPU 0.75x, frame gen OFF'
    Write-Host '4  P1 Emulated GPU 0.75x, P2 NVN 720p, frame gen OFF'
    Write-Host '5  Both NVN 0.5x (experimental), frame gen OFF'
    Write-Host '6  Set NVN storage cache budget for both seats (default 1536 MiB)'
    Write-Host '7  Remove manual NVN cache override'
    Write-Host '8  Switch only P1 to Emulated GPU, keep current scale and frame gen'
    Write-Host 'A  Edit Odin only    B  Edit Magmi only'
    Write-Host 'M  Save a memory snapshot'
    Write-Host 'R  Restore the original graphics settings'
    Write-Host 'Q  Back to SDS settings'
    $selection = (Read-Host 'Choose an option').Trim().ToUpperInvariant()
    if ($selection -eq 'Q') { break }
    try {
        if ($selection -eq 'A') { Edit-OneSeat 1 }
        elseif ($selection -eq 'B') { Edit-OneSeat 2 }
        elseif ($selection -eq 'M') {
            & (Join-Path $PSScriptRoot 'Check-NX-Memory.ps1') -Root $rootPath
        } elseif ($selection -eq '6') {
            $typed = (Read-Host 'Cache budget per NVN seat in MiB (Enter for 1536)').Trim()
            $limit = 1536
            if ($typed -and (![int]::TryParse($typed, [ref]$limit) -or $limit -lt 1 -or $limit -gt 65536)) {
                throw 'Enter a whole number between 1 and 65536 MiB.'
            }
            Set-NvnCacheBudget $limit
        } elseif ($selection -eq '7') {
            Set-NvnCacheBudget 0
        } elseif ($choices.ContainsKey($selection)) {
            Set-GraphicsTest $choices[$selection]
        } else {
            Write-Host 'Choose 1-8, A, B, M, R, or Q.'
        }
    } catch { Write-Warning $_.Exception.Message }
}
