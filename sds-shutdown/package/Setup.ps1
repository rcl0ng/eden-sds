param([switch]$Rollback,[switch]$Preflight)
$ErrorActionPreference='Stop'
$root='D:\RetroBatLink'
$base="$root\SunshineDualScreen"
$backupRoot="$root\SDS-backups"
$payload="$PSScriptRoot\Payload"
$originalHost='DCFB7D57547E3533CDE964BA21F48652AE09E7840A7FDECCFA3F4EFDFFCFE5FA'
$shutdownTest1='92BED6E234DEF422DCAB1C7A3F8EE3E6A2A7AF0E1C7C1FA1D044F14A91DA0BF5'
function Assert-Closed {
    $running=@(Get-Process SunshineDualScreen,retrobat,emulationstation,visualboyadvance-m -ErrorAction SilentlyContinue |
        Where-Object {$_.Path -and $_.Path.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)})
    if($running.Count){throw 'Close SDS and RetroBat Link before applying or rolling back this update.'}
}
function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
function Restore($Entries,[string]$Backup){
    foreach($entry in $Entries){
        Copy-Item -LiteralPath (Join-Path $Backup $entry.name) -Destination (Join-Path $base $entry.name) -Force
    }
}
try{
    if($Rollback -and $Preflight){throw 'Choose Preflight or Rollback.'}
    if($Rollback){
        Assert-Closed
        $last=Get-ChildItem -LiteralPath $backupRoot -Directory -Filter 'Shutdown-*' |
            Sort-Object Name -Descending | Where-Object { Test-Path -LiteralPath "$($_.FullName)\installed.json" } | Select-Object -First 1
        if(!$last){throw 'No SDS shutdown update backup found.'}
        $entries=Get-Content -LiteralPath "$($last.FullName)\installed.json" -Raw | ConvertFrom-Json
        foreach($entry in $entries){
            if((Hash (Join-Path $base $entry.name)) -ne $entry.installed){throw "$($entry.name) changed since the update. Backup at $($last.FullName)"}
            if((Hash (Join-Path $last.FullName $entry.name)) -ne $entry.original){throw 'Backup verification failed.'}
        }
        Restore $entries $last.FullName
        Rename-Item -LiteralPath "$($last.FullName)\installed.json" -NewName 'restored.json'
        Write-Host "Rolled back. Backup $($last.FullName)"
        exit 0
    }
    $incoming=(Get-Content -LiteralPath "$payload\SHA256.txt" -Raw).Trim()
    if((Hash "$payload\SunshineDualScreen.exe") -ne $incoming){throw 'Incoming host checksum mismatch.'}
    $old=Hash "$base\SunshineDualScreen.exe"
    if($old -notin $originalHost,$shutdownTest1,$incoming){throw "This update expects Display/GBA Test 1 or Shutdown Test 1. Installed host SHA256 $old."}
    if(!(Test-Path -LiteralPath "$base\LinkSession.ps1" -PathType Leaf)){throw 'The installed LinkSession.ps1 is missing.'}
    if($Preflight){Write-Host 'Host baseline and replacement checks passed.';exit 0}
    Assert-Closed
    if($old -eq $incoming -and (Hash "$base\LinkSession.ps1") -eq (Hash "$PSScriptRoot\LinkSession.ps1")){
        Write-Host 'Shutdown Test 2 is already installed.';exit 0
    }
    $backup=Join-Path $backupRoot ('Shutdown-'+(Get-Date -Format yyyyMMdd-HHmmss-fff)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
    [void][IO.Directory]::CreateDirectory($backup)
    $sources=@{'SunshineDualScreen.exe'="$payload\SunshineDualScreen.exe";'LinkSession.ps1'="$PSScriptRoot\LinkSession.ps1"}
    $entries=@(foreach($name in $sources.Keys){
        Copy-Item -LiteralPath "$base\$name" -Destination "$backup\$name"
        $original=Hash "$backup\$name"
        if($original -ne (Hash "$base\$name")){throw "Backup verification failed for $name"}
        [pscustomobject]@{name=$name;original=$original;installed=(Hash $sources[$name])}
    })
    try{
        foreach($entry in $entries){
            Copy-Item -LiteralPath $sources[$entry.name] -Destination "$base\$($entry.name)" -Force
            if((Hash "$base\$($entry.name)") -ne $entry.installed){throw "Failed verification for $($entry.name)"}
        }
        ConvertTo-Json -InputObject $entries | Set-Content -LiteralPath "$backup\installed.json" -Encoding UTF8
    }catch{Restore $entries $backup;throw}
    Write-Host "Installed Shutdown Test 2. Rollback files in $backup"
}catch{Write-Host $_.Exception.Message -ForegroundColor Red;exit 1}
