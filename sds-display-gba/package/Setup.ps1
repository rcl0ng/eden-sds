param([switch]$Rollback,[switch]$Preflight)
$ErrorActionPreference='Stop'
$root='D:\RetroBatLink'
$sds="$root\SunshineDualScreen"
$backupRoot="$root\SDS-backups"
$systems="$root\emulationstation\.emulationstation\es_systems.cfg"
$roms='D:\RetroBat\roms\gba2players'
$release="$PSScriptRoot\Payload"
$utf8=[Text.UTF8Encoding]::new($false)

function Require([string]$path,[string]$kind='Leaf'){
    if(!(Test-Path -LiteralPath $path -PathType $kind)){throw "Required $kind missing: $path"}
}
function Check-Closed {
    $running=@(Get-Process SunshineDualScreen,retrobat,emulationstation,visualboyadvance-m -ErrorAction SilentlyContinue |
        Where-Object {$_.Path -and $_.Path.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)})
    if($running.Count){throw 'Quit SDS from the tray and close RetroBat Link and both VBA-M windows first.'}
}
function Restore-Update($entries,[string]$backup){
    foreach($entry in $entries){
        if($entry.original){Copy-Item -LiteralPath (Join-Path $backup $entry.original) -Destination $entry.path -Force}
        elseif(Test-Path -LiteralPath $entry.path -PathType Leaf){Remove-Item -LiteralPath $entry.path -Force}
    }
}
try {
    if($Rollback -and $Preflight){throw 'Choose one mode.'}
    if($Rollback){
        Check-Closed
        Require $backupRoot Container
        $last=Get-ChildItem -LiteralPath $backupRoot -Directory -Filter 'DisplayGBA-*' |
            Sort-Object Name -Descending | Where-Object { Test-Path -LiteralPath "$($_.FullName)\applied.json" } | Select-Object -First 1
        if(!$last){throw 'No installed Display/GBA update was found.'}
        $entries=@(Get-Content -LiteralPath "$($last.FullName)\applied.json" -Raw | ConvertFrom-Json |
            Where-Object { $_.path -notmatch '(?i)\\SDS-GBA-P[12]\\vbam\.ini$' })
        foreach($entry in $entries){
            Require $entry.path
            if((Get-FileHash -LiteralPath $entry.path).Hash -ne $entry.installed){throw "File changed since installation: $($entry.path). Backup: $($last.FullName)"}
            if($entry.original){Require (Join-Path $last.FullName $entry.original)}
        }
        Restore-Update $entries $last.FullName
        Rename-Item -LiteralPath "$($last.FullName)\applied.json" -NewName 'restored.json'
        Write-Host "Rolled back from $($last.FullName). Save folders retained."
        exit 0
    }
    foreach($path in @($systems,"$sds\Common.ps1","$sds\SDS-Hidden.exe","$sds\Start-with-Logging.bat",
        "$sds\LinkSession.ps1","$sds\SunshineDualScreen.exe","$release\SunshineDualScreen.exe",
        "$release\VBA-M\visualboyadvance-m.exe","$release\SHA256.txt")){Require $path}
    Require $roms Container
    if(!(Get-ChildItem -LiteralPath $roms -File | Where-Object Extension -in '.gba','.zip' | Select-Object -First 1)){
        throw "No .gba or .zip entries in $roms"
    }
    $current=(Get-FileHash -LiteralPath "$sds\SunshineDualScreen.exe").Hash
    $incoming=(Get-Content -LiteralPath "$release\SHA256.txt" -Raw).Trim()
    if((Get-FileHash -LiteralPath "$release\SunshineDualScreen.exe").Hash -ne $incoming){throw 'New host checksum mismatch.'}
    if($current -ne '5F4C2206779207311995E933FE56CD56FEC44D27CF8C64E40C2628BDA3B18BD2' -and $current -ne $incoming){
        throw "Unexpected installed SDS host ($current). This updater targets Arcade6."
    }
    if($Preflight){Write-Host 'Arcade6 baseline, GBA library and installer payload found.';exit 0}
    Check-Closed

    $doc=[Xml.XmlDocument]::new();$doc.PreserveWhitespace=$true;$doc.Load($systems)
    if($doc.DocumentElement.Name -ne 'systemList'){throw 'Unexpected es_systems.cfg format.'}
    $fragment=[Xml.XmlDocument]::new();$fragment.Load("$PSScriptRoot\es_systems-gba.cfg")
    $incomingGba=$doc.ImportNode($fragment.SelectSingleNode('/systemList/system'),$true)
    $matches=$doc.SelectNodes("/systemList/system[name='gba']")
    if($matches.Count -gt 1){throw 'Multiple GBA definitions already exist in SDS.'}
    if($matches.Count -eq 1){[void]$doc.DocumentElement.ReplaceChild($incomingGba,$matches[0])}
    else{[void]$doc.DocumentElement.AppendChild($incomingGba)}

    $backup=Join-Path $backupRoot ('DisplayGBA-'+(Get-Date -Format yyyyMMdd-HHmmss-fff)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
    $stage="$backup\stage"
    [void][IO.Directory]::CreateDirectory($stage)
    $systemStage="$stage\es_systems.cfg"
    $doc.Save($systemStage)
    $copy=[ordered]@{}
    $copy["$sds\SunshineDualScreen.exe"]="$release\SunshineDualScreen.exe"
    $copy["$sds\LinkSession.ps1"]="$PSScriptRoot\LinkSession.ps1"
    $copy["$sds\Restart-SDS.ps1"]="$PSScriptRoot\Restart-SDS.ps1"
    $copy["$sds\Launch-GBA.ps1"]="$PSScriptRoot\Launch-GBA.ps1"
    $copy[$systems]=$systemStage
    $emulatorFiles=@(Get-ChildItem -LiteralPath "$release\VBA-M" -File -Recurse)
    foreach($seat in 1,2){
        $dir="$root\emulators\SDS-GBA-P$seat"
        foreach($f in $emulatorFiles){
            $part=$f.FullName.Substring((Join-Path $release 'VBA-M').Length+1)
            if($part -ieq 'vbam.ini'){continue}
            $copy[(Join-Path $dir $part)]=$f.FullName
        }
        $ini="$dir\vbam.ini"
        if(!(Test-Path -LiteralPath $ini -PathType Leaf)){
            $seatIni="$stage\vbam-$seat.ini"
            $joy='Joy'+$seat
            $configDirectory=$dir.Replace('\','/')
            $iniText=@"
[GBA]
LinkAuto=1
LinkType=1
LinkProto=1
LinkFast=0
LinkTimeout=2000
[General]
BatteryDir=$configDirectory/saves
StateDir=$configDirectory/states
[preferences]
LinkNumPlayers=2
pauseWhenInactive=0
[Joypad]
Default=1
SDLGameControllerMode=1
[Joypad/1]
A=$joy-Button0
B=$joy-Button1
Select=$joy-Button4
Start=$joy-Button6
L=$joy-Button9
R=$joy-Button10
Up=$joy-Button11,$joy-Axis1-
Down=$joy-Button12,$joy-Axis1+
Left=$joy-Button13,$joy-Axis0-
Right=$joy-Button14,$joy-Axis0+
"@
            [IO.File]::WriteAllText($seatIni,$iniText,$utf8)
            $copy[$ini]=$seatIni
        }
    }

    $record=@(foreach($target in $copy.Keys){
        $original=$null
        if(Test-Path -LiteralPath $target -PathType Leaf){
            $original='original-'+[guid]::NewGuid().ToString('N')
            $dest=Join-Path $backup $original
            Copy-Item -LiteralPath $target -Destination $dest
            if((Get-FileHash -LiteralPath $dest).Hash -ne (Get-FileHash -LiteralPath $target).Hash){throw "Backup verification failed: $target"}
        }
        [pscustomobject]@{path=$target;original=$original;installed=(Get-FileHash -LiteralPath $copy[$target]).Hash}
    })
    try {
        foreach($seat in 1,2){
            foreach($subdir in 'saves','states'){[void][IO.Directory]::CreateDirectory("$root\emulators\SDS-GBA-P$seat\$subdir")}
        }
        foreach($entry in $record){
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($entry.path))
            Copy-Item -LiteralPath $copy[$entry.path] -Destination $entry.path -Force
            if((Get-FileHash -LiteralPath $entry.path).Hash -ne $entry.installed){throw "Verification failed: $($entry.path)"}
        }
        [IO.File]::WriteAllText("$backup\applied.json",(ConvertTo-Json -InputObject $record),$utf8)
    }catch{Restore-Update $record $backup;throw}
    Write-Host "Installed Display/GBA update. Rollback backup: $backup"
    Write-Host 'Start SDS normally and launch a GBA game after both handheld controllers are ready.'
}catch{Write-Host $_.Exception.Message -ForegroundColor Red;exit 1}
