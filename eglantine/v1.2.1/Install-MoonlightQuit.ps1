param([string]$Root = 'D:\RetroBatLink')

$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$hostFolder = Join-Path $rootPath 'SunshineDualScreen'
$settings = Join-Path $hostFolder 'config\apps.json'
$helperSource = Join-Path $PSScriptRoot 'Quit-SDS-Session.ps1'
$helperPath = Join-Path $hostFolder 'Quit-SDS-Session.ps1'
$hidden = Join-Path $hostFolder 'SDS-Hidden.exe'
$lockPath = Join-Path $hostFolder 'config\game.lock'
$hostExe = Join-Path $hostFolder 'SunshineDualScreen.exe'

foreach ($file in $settings,$helperSource,$hidden) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing required SDS file: $file" }
}
try {
    $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
} catch [IO.IOException] { throw 'End the active SDS game before changing its Moonlight configuration.' }

$tag = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
$backup = Join-Path $rootPath "SDS-backups\Moonlight-Quit\$tag"
$jsonStage = "$settings.$tag.tmp"
$helperStage = "$helperPath.$tag.tmp"
try {
    $source = [IO.File]::ReadAllText($settings)
    $config = ConvertFrom-Json -InputObject $source
    $link = @($config.apps | Where-Object { $_.name -eq 'RetroBat Link' -and $_.cmd -match 'LinkSession\.ps1' })
    if ($link.Count -ne 1) { throw 'Expected one RetroBat Link app backed by LinkSession.ps1.' }

    $command = '"{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" -Action' -f $hidden,$helperPath
    $begin = "$command Begin"
    $end = "$command End"
    $installedHooks = @($link[0].'prep-cmd' | Where-Object { $_.do -eq $begin -and $_.undo -eq $end -and !$_.elevated })
    $refreshOnly = $installedHooks.Count -eq 1
    if (!$refreshOnly -and (Get-Process -Name SunshineDualScreen -ErrorAction SilentlyContinue | Where-Object Path -eq $hostExe)) {
        throw 'Quit the SDS host first, then run this installer and start SDS again.'
    }
    $prep = @($link[0].'prep-cmd' | Where-Object {
        $_ -and !($_.do -eq $begin -and $_.undo -eq $end)
    })
    if (@($prep | Where-Object { $_.do -match 'Quit-SDS-Session\.ps1' -or $_.undo -match 'Quit-SDS-Session\.ps1' }).Count) {
        throw 'The RetroBat Link tile already has a different SDS quit hook. Inspect the prep commands before continuing.'
    }
    $null = New-Item -ItemType Directory -Path $backup -Force
    if (!$refreshOnly) {
        $prep += [pscustomobject]@{ do = $begin; undo = $end; elevated = $false }
        $link[0] | Add-Member -NotePropertyName 'prep-cmd' -NotePropertyValue $prep -Force
        $updated = ConvertTo-Json -InputObject $config -Depth 30
        $null = ConvertFrom-Json -InputObject $updated
        [IO.File]::WriteAllText($jsonStage, $updated + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
    }
    Copy-Item -LiteralPath $helperSource -Destination $helperStage
    if ([IO.File]::ReadAllText($settings) -cne $source) {
        throw 'The Moonlight app configuration changed during installation. Try again.'
    }

    if (Test-Path -LiteralPath $helperPath -PathType Leaf) {
        [IO.File]::Replace($helperStage, $helperPath, (Join-Path $backup 'Quit-SDS-Session.ps1'))
    } else {
        [IO.File]::Move($helperStage, $helperPath)
    }
    if ($refreshOnly) {
        Write-Host 'Updated the Moonlight Quit helper. The running SDS host can stay up.'
    } else {
        [IO.File]::Replace($jsonStage, $settings, (Join-Path $backup 'apps.json'))
        Write-Host 'Installed the Moonlight Quit hook on RetroBat Link. Start SDS to load it.'
    }
    Write-Host "Backup folder: $backup"
} finally {
    Remove-Item -LiteralPath $jsonStage,$helperStage -Force -ErrorAction SilentlyContinue
    $lock.Dispose()
}
