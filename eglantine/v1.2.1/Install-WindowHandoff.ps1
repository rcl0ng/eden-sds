param([string]$Root = 'D:\RetroBatLink')

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$base = Join-Path $rootPath 'SunshineDualScreen'
$launcher = Join-Path $base 'Launch-Eglantine.ps1'
$lockPath = Join-Path $base 'config\game.lock'
. (Join-Path $PSScriptRoot 'Update-Launcher.ps1')

if (!(Test-Path -LiteralPath $launcher -PathType Leaf)) {
    throw "The installed SDS Eglantine launcher was not found at $launcher."
}
try {
    $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
} catch [IO.IOException] {
    throw 'Close the active SDS game session before updating its launcher.'
}

$stage = $null
try {
    if (Get-Process -Name 'eden-cli','eglantine*','SDS-NX2-Room' -ErrorAction SilentlyContinue) {
        throw 'Close both Eglantine game windows and the local room before updating the launcher.'
    }
    $source = [IO.File]::ReadAllText($launcher)
    if (!$source.Contains('# SDS matched Eglantine launcher v1')) {
        throw 'This update expects the installed SDS matched Eglantine launcher.'
    }
    $updated = Add-SdsWindowHandoff $source
    if ($updated -ceq $source) {
        Write-Host 'The Eglantine window handoff is already installed.'
        return
    }

    $tokens = $null
    $parseErrors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput(
        $updated, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count) { throw $parseErrors[0].Message }

    $tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
    $backupDir = Join-Path $rootPath "SDS-backups\Eglantine-Window-Handoff\$tag"
    $backup = Join-Path $backupDir 'Launch-Eglantine.ps1'
    $stage = "$launcher.$tag.tmp"
    $null = New-Item -ItemType Directory -Path $backupDir -Force
    [IO.File]::WriteAllText($stage, $updated, [Text.UTF8Encoding]::new($true))
    if ([IO.File]::ReadAllText($launcher) -cne $source) {
        throw 'The launcher changed while preparing the update. Retry with the game closed.'
    }
    [IO.File]::Replace($stage, $launcher, $backup)
    Write-Host 'Installed the Eglantine window handoff.'
    Write-Host "Launcher backup: $backup"
} finally {
    if ($stage) { Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue }
    $lock.Dispose()
}
