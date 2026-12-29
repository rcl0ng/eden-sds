param([switch]$Rollback)
$ErrorActionPreference='Stop'
$root='D:\RetroBatLink'
$hostPath=Join-Path $root 'SunshineDualScreen\SunshineDualScreen.exe'
$backupRoot=Join-Path $root 'SDS-backups'
$payload=Join-Path $PSScriptRoot 'Payload'
$baseline='CECDB417DDA0FD252F85AEFA01E51BD58550612799A8042B90BE6770EEDA65AF'
function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
function Replace-Host([string]$Source,[string]$Expected){
    $stage=$hostPath+'.'+[guid]::NewGuid().ToString('N')+'.stage'
    $replaced=$stage+'.previous'
    try {
        Copy-Item -LiteralPath $Source -Destination $stage
        if((Hash $stage) -ne $Expected){throw 'Staged host checksum mismatch.'}
        [IO.File]::Replace($stage,$hostPath,$replaced)
    }finally{
        Remove-Item -LiteralPath $stage,$replaced -Force -ErrorAction SilentlyContinue
    }
}
try {
    $running=@(Get-Process SunshineDualScreen,retrobat,emulationstation,visualboyadvance-m -ErrorAction SilentlyContinue |
               Where-Object {$_.Path -and $_.Path.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)})
    if($running.Count){throw 'Close SDS, RetroBat Link, and its games first.'}
    if($Rollback){
        $backup=Get-ChildItem -LiteralPath $backupRoot -Directory -Filter 'QuitApp-*' |
            Sort-Object Name -Descending |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'installed.json') } |
            Select-Object -First 1
        if(!$backup){throw 'No Quit App backup found.'}
        $manifest=Join-Path $backup.FullName 'installed.json'
        $record=Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
        if((Hash $hostPath) -notin $record.installed,$record.original){throw 'The host changed since this update.'}
        Replace-Host (Join-Path $backup.FullName 'SunshineDualScreen.exe') $record.original
        Rename-Item -LiteralPath $manifest -NewName 'restored.json'
        Write-Host "Rolled back. Backup directory $($backup.FullName)"
        exit 0
    }
    $incoming=(Get-Content -LiteralPath (Join-Path $payload 'SHA256.txt') -Raw).Trim()
    $source=Join-Path $payload 'SunshineDualScreen.exe'
    if((Hash $source) -ne $incoming){throw 'Package host checksum mismatch.'}
    $old=Hash $hostPath
    if($old -eq $incoming){Write-Host 'The Quit App test is already installed.';exit 0}
    if($old -ne $baseline){throw "This update is for the GBA Loopback and Shutdown test. Installed host SHA256 $old"}
    $directory=Join-Path $backupRoot ('QuitApp-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    New-Item -ItemType Directory -Path $directory | Out-Null
    $backupHost=Join-Path $directory 'SunshineDualScreen.exe'
    Copy-Item -LiteralPath $hostPath -Destination $backupHost
    if((Hash $backupHost) -ne $old){throw 'Original host backup checksum mismatch.'}
    @{original=$old;installed=$incoming} | ConvertTo-Json |
        Set-Content -LiteralPath (Join-Path $directory 'installed.json') -Encoding ASCII
    Replace-Host $source $incoming
    Write-Host "Quit App test installed. Rollback files in $directory"
}catch{Write-Host $_.Exception.Message -ForegroundColor Red;exit 1}
