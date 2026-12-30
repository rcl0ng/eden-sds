param(
    [string]$Root = 'D:\RetroBatLink',
    [ValidateSet('Menu','Show','Baseline','Workers','Stagger')][string]$Action = 'Menu',
    [ValidateRange(1,32)][int]$Workers = 6,
    [ValidateRange(1,45)][int]$DelaySeconds = 8
)

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$launcher = Join-Path $rootPath 'SunshineDualScreen\Launch-Eglantine.ps1'
$gameLock = Join-Path $rootPath 'SunshineDualScreen\config\game.lock'
$backupRoot = Join-Path $rootPath 'SDS-backups\Eglantine-Multi-Instance-Tests'
$blockPattern = [regex]'(?m)^[ \t]*# BEGIN SDS multi-instance startup test: (?<mode>[^\r\n]+)\r?\n[\s\S]*?^[ \t]*# END SDS multi-instance startup test(?:\r?\n|\z)'
$startPattern = [regex]'(?m)^(?<indent>[ \t]*)\$runner[ \t]*=[ \t]*\[Diagnostics\.Process\]::Start\(\$info\)[ \t]*(?=\r?$)'
$seatPattern = '(?m)^[ \t]*\$info\.EnvironmentVariables\[[''"]SDS_NATIVE_SEAT[''"]\][ \t]*=[ \t]*\[string\]\$seat[ \t]*\r?$'
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function Get-TestBlock([string]$Source) {
    $hit = $blockPattern.Matches($Source)
    if ($hit.Count -gt 1) { throw 'The launcher contains multiple startup test blocks.' }
    if ($hit.Count -eq 1) { return $hit[0] }
}

function Show-StartupTest {
    $block = Get-TestBlock ([IO.File]::ReadAllText($launcher, $utf8))
    $mode = if ($block) { $block.Groups['mode'].Value } else { 'Baseline (no startup override from this tester)' }
    Write-Host "Next SDS launch: $mode"
}

function Set-StartupTest([string]$Mode, [int]$WorkerCount, [int]$Seconds) {
    if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
        throw 'Quit both games and the Eglantine room before changing the startup test.'
    }
    $lock = $null
    $stage = $null
    try {
        try {
            $lock = [IO.File]::Open($gameLock, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        } catch [IO.IOException] { throw 'SDS is still in a game session. Quit both seats, then retry.' }

        $bytes = [IO.File]::ReadAllBytes($launcher)
        $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
        $offset = if ($bom) { 3 } else { 0 }
        $source = $utf8.GetString($bytes, $offset, $bytes.Length - $offset)
        $old = Get-TestBlock $source
        $base = if ($old) { $source.Remove($old.Index, $old.Length) } else { $source }
        $updated = $base
        if ($Mode -ne 'Baseline') {
            $starts = $startPattern.Matches($base)
            if ($starts.Count -ne 1 -or $base -notmatch $seatPattern) {
                throw "The SDS launcher layout has changed. No changes made. File: $launcher"
            }
            $anchor = $starts[0]
            if ($Mode -eq 'Workers') {
                if ($base -match '\bEDEN_NX2_TRANSLATION_THREADS\b') {
                    throw 'The launcher already configures shader translation workers outside this tester.'
                }
                $lines = @(
                    "# BEGIN SDS multi-instance startup test: shader translation limit $WorkerCount per seat"
                    ('$info.EnvironmentVariables[''EDEN_NX2_TRANSLATION_THREADS''] = ''{0}''' -f $WorkerCount)
                    ('Note "P$seat shader translation worker limit: {0}"' -f $WorkerCount)
                    '# END SDS multi-instance startup test'
                )
            } else {
                $lines = @(
                    "# BEGIN SDS multi-instance startup test: P2 launch delay $Seconds seconds"
                    'if ($seat -eq 2 -and $runners.Count -eq 1) {'
                    ('    Note "P2 stagger: waiting up to {0} seconds after P1 startup"' -f $Seconds)
                    ('    if ($runners[0].WaitForExit({0}) -or $room.HasExited) {{' -f ($Seconds * 1000))
                    "        throw 'P1 or the room exited during the P2 launch delay.'"
                    '    }'
                    '}'
                    '# END SDS multi-instance startup test'
                )
            }
            $newline = if ($source.Contains("`r`n")) { "`r`n" } else { "`n" }
            $indented = $lines | ForEach-Object { $anchor.Groups['indent'].Value + $_ }
            $updated = $base.Insert($anchor.Index, ($indented -join $newline) + $newline)
        }

        if ($updated -ceq $source) { Write-Host 'This startup test is already selected.'; return }
        $tokens = $null
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($updated, [ref]$tokens, [ref]$errors)
        if ($errors.Count) { throw "The patched launcher did not parse. $($errors[0].Message)" }

        $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
        $dir = Join-Path $backupRoot $tag
        $null = New-Item -ItemType Directory -Path $dir -Force
        $backup = Join-Path $dir 'Launch-Eglantine.ps1'
        $stage = "$launcher.$tag.tmp"
        [IO.File]::WriteAllText($stage, $updated, [Text.UTF8Encoding]::new($bom, $true))
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($launcher)) -cne [Convert]::ToBase64String($bytes)) {
            throw 'The launcher changed during setup. No changes made.'
        }
        [IO.File]::Replace($stage, $launcher, $backup)
        Show-StartupTest
        Write-Host "Launcher backup: $backup"
    } finally {
        if ($stage -and (Test-Path -LiteralPath $stage)) {
            Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
        }
        if ($lock) { $lock.Dispose() }
    }
}

function Read-TestValue([string]$Prompt, [int]$Default, [int]$Max) {
    $typed = (Read-Host "$Prompt (Enter for $Default)").Trim()
    if (!$typed) { return $Default }
    $value = 0
    if (![int]::TryParse($typed, [ref]$value) -or $value -lt 1 -or $value -gt $Max) {
        throw "Enter a whole number from 1 to $Max."
    }
    return $value
}

if ($Action -eq 'Show') { Show-StartupTest; return }
if ($Action -ne 'Menu') { Set-StartupTest $Action $Workers $DelaySeconds; return }
while ($true) {
    Write-Host ''
    try { Show-StartupTest } catch { Write-Warning $_.Exception.Message }
    Write-Host '1  Baseline'
    Write-Host '2  Shader translation worker limit only'
    Write-Host '3  P2 launch delay only'
    Write-Host 'M  Capture a memory snapshot'
    Write-Host 'Q  Quit'
    $answer = (Read-Host 'Choose an option').Trim().ToUpperInvariant()
    if ($answer -eq 'Q') { break }
    try {
        switch ($answer) {
            '1' { Set-StartupTest Baseline $Workers $DelaySeconds }
            '2' { Set-StartupTest Workers (Read-TestValue 'Workers per seat' $Workers 32) $DelaySeconds }
            '3' { Set-StartupTest Stagger $Workers (Read-TestValue 'P2 delay in seconds' $DelaySeconds 45) }
            'M' { & (Join-Path $PSScriptRoot 'Check-NX-Memory.ps1') -Root $rootPath }
            default { Write-Host 'Choose 1, 2, 3, M, or Q.' }
        }
    } catch { Write-Warning $_.Exception.Message }
}
