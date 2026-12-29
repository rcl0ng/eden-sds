param([switch]$Rollback)
$ErrorActionPreference='Stop'
$root='D:\RetroBatLink'
$hostDir=Join-Path $root 'SunshineDualScreen'
$backupRoot=Join-Path $root 'SDS-backups'
$payload=Join-Path $PSScriptRoot 'Payload'
$baseHostHash='8B808B5771405E9E765B7B0FC51275F16BA4BF77C7A0CCCC80984CD5CA0AAEEB'
$targets=@('SunshineDualScreen.exe','Launch-GBA.ps1')
$destinations=@(
    (Join-Path $root 'emulators\SDS-GBA-P1\SDS-Loopback')
    (Join-Path $root 'emulators\SDS-GBA-P2\SDS-Loopback')
)

function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
function Assert-Closed {
    $running=@(Get-Process SunshineDualScreen,retrobat,emulationstation,visualboyadvance-m -ErrorAction SilentlyContinue |
        Where-Object {$_.Path -and $_.Path.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)})
    if($running.Count){throw 'Close SDS, RetroBat Link and its games before continuing.'}
}
function Restore-Originals([string]$Backup){
    foreach($name in $targets){
        Copy-Item -LiteralPath (Join-Path $Backup $name) -Destination (Join-Path $hostDir $name) -Force
    }
}
function Move-RuntimeAside([int]$Index,[string]$Backup){
    if(Test-Path -LiteralPath $destinations[$Index]){
        Move-Item -LiteralPath $destinations[$Index] -Destination (Join-Path $Backup "runtime-P$($Index+1)")
    }
}

try{
    Assert-Closed
    if($Rollback){
        $previous=Get-ChildItem -LiteralPath $backupRoot -Directory -Filter 'LoopbackShutdown-*' |
            Sort-Object Name -Descending |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'installed.json') } |
            Select-Object -First 1
        if(!$previous){throw 'No Loopback and Shutdown update backup was found.'}
        $backup=$previous.FullName
        $record=Get-Content -LiteralPath (Join-Path $backup 'installed.json') -Raw | ConvertFrom-Json
        foreach($name in $targets){
            if((Hash (Join-Path $hostDir $name)) -ne $record.installed.$name){
                throw "The installed $name changed after this update. Backup at $backup"
            }
            if((Hash (Join-Path $backup $name)) -ne $record.original.$name){throw "Invalid backup for $name."}
        }
        Restore-Originals $backup
        foreach($index in 0,1){Move-RuntimeAside $index $backup}
        Rename-Item -LiteralPath (Join-Path $backup 'installed.json') -NewName 'restored.json'
        Write-Host "Rollback complete. Backup $backup"
        exit 0
    }

    if((Hash (Join-Path $hostDir 'SunshineDualScreen.exe')) -ne $baseHostHash){
        throw 'This update expects SDS Shutdown Test 2. The installed host was not changed.'
    }
    foreach($destination in $destinations){
        $parent=Split-Path $destination -Parent
        if(!(Test-Path -LiteralPath (Join-Path $parent 'vbam.ini') -PathType Leaf) -or
           !(Test-Path -LiteralPath (Join-Path $parent 'visualboyadvance-m.exe') -PathType Leaf)){
            throw "Existing VBA-M seat installation missing in $parent"
        }
        if(Test-Path -LiteralPath $destination){throw "Update directory exists: $destination"}
    }
    $expected=Get-Content -LiteralPath (Join-Path $payload 'Hashes.json') -Raw | ConvertFrom-Json
    foreach($file in $expected){
        if((Hash (Join-Path $payload $file.path)) -ne $file.sha256){throw "Package checksum mismatch: $($file.path)"}
    }
    foreach($name in $targets){
        if(!(Test-Path -LiteralPath (Join-Path $hostDir $name) -PathType Leaf)){throw "Missing $name in $hostDir"}
    }

    $backup=Join-Path $backupRoot ('LoopbackShutdown-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    [void][IO.Directory]::CreateDirectory($backup)
    $record=@{original=@{}; installed=@{}}
    foreach($name in $targets){
        $original=Join-Path $hostDir $name
        $copy=Join-Path $backup $name
        Copy-Item -LiteralPath $original -Destination $copy
        $record.original[$name]=Hash $original
        if((Hash $copy) -ne $record.original[$name]){throw "Backup verification failed for $name"}
        $record.installed[$name]=Hash (Join-Path $payload $name)
    }
    $created=@()
    try {
        foreach($index in 0,1){
            $destination=$destinations[$index]
            New-Item -ItemType Directory -Path $destination | Out-Null
            $created+=@($index)
            Copy-Item -Path "$payload\VBA-M\*" -Destination $destination -Recurse
            foreach($file in ($expected | Where-Object { $_.path.StartsWith('VBA-M/') })){
                if((Hash (Join-Path $destination ($file.path.Substring(6)))) -ne $file.sha256){
                    throw "VBA-M copy verification failed for $($file.path)"
                }
            }
        }
        foreach($name in $targets){
            $path=Join-Path $hostDir $name
            Copy-Item -LiteralPath (Join-Path $payload $name) -Destination $path -Force
            if((Hash $path) -ne $record.installed[$name]){throw "Installed checksum mismatch for $name"}
        }
        ConvertTo-Json -InputObject $record | Set-Content -LiteralPath (Join-Path $backup 'installed.json') -Encoding UTF8
    }catch{
        Restore-Originals $backup
        foreach($index in $created){Move-RuntimeAside $index $backup}
        throw
    }
    Write-Host "Installed Loopback and Shutdown Test. Rollback files in $backup"
}catch{Write-Host $_.Exception.Message -ForegroundColor Red;exit 1}
