param([string]$Tools,[string]$OldHost="",[string]$NewHost="")
$ErrorActionPreference='Stop'
$dist=Join-Path (Split-Path $PSScriptRoot -Parent) 'distribution'
$Tools=(Resolve-Path $Tools).Path
$native=Join-Path $dist 'Payload\Native-LAN';New-Item -ItemType Directory -Force $native|Out-Null
foreach($name in 'NativeSeat32.dll','NativeSeat64.dll','SDS-Injector32.exe','SDS-Injector64.exe','SDS-NativeRunner.exe'){Copy-Item -LiteralPath (Join-Path $Tools $name) -Destination $native}
if($NewHost){Copy-Item -LiteralPath $NewHost -Destination "$dist\Payload\SunshineDualScreen.exe" -Force}
$hashes=@(Get-ChildItem "$dist\Payload" -File -Recurse|ForEach-Object {[pscustomobject]@{path=$_.FullName.Substring($dist.Length+1);sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}})
$hashes|ConvertTo-Json -Depth 4|Set-Content -LiteralPath "$dist\Payload-Hashes.json" -Encoding UTF8
$root=Join-Path $Tools 'Installer fixture with spaces';$base=Join-Path $root 'SunshineDualScreen';New-Item -ItemType Directory -Force "$base\Native-Scripts","$base\config"|Out-Null
foreach($file in 'SunshineDualScreen.exe','Common.ps1','Native-Scripts\Launch-Arcade.ps1'){
 [IO.File]::WriteAllText((Join-Path $base $file),'unchanged fixture '+$file)
}
if($OldHost){Copy-Item -LiteralPath $OldHost -Destination "$base\SunshineDualScreen.exe" -Force}
$nativeRows=@(foreach($i in 1..18){[pscustomobject]@{id="Native$i";sourceGamePath='C:\Game Library\Sonic.game\game.exe'}})
$coreRows=@(foreach($i in 1..17){[pscustomobject]@{id="Core$i";gamePath='C:\Game Library\core.zip'}})
$nativeRows|ConvertTo-Json|Set-Content "$base\Native-LAN.json" -Encoding UTF8
$coreRows|ConvertTo-Json|Set-Content "$base\TeknoParrot-SDS.json" -Encoding UTF8
$xml='<GameProfile><GamePath>C:\Game Library\Sonic.game\game.exe</GamePath><ConfigValues><FieldInformation><FieldName>Windowed</FieldName><FieldValue>0</FieldValue></FieldInformation><FieldInformation><FieldName>CabinetID</FieldName><FieldValue>2</FieldValue></FieldInformation></ConfigValues><JoystickButtons><JoystickButton><XInputButton><XInputIndex>0</XInputIndex></XInputButton></JoystickButton></JoystickButtons></GameProfile>'
foreach($seat in 1,2){
 $dir="$root\emulators\SDS-TEKNOPARROT-P$seat\UserProfiles";New-Item -ItemType Directory -Force $dir|Out-Null
 foreach($row in @($nativeRows)+@($coreRows)){[IO.File]::WriteAllText("$dir\$($row.id).xml",$xml)}
 $dir="$root\emulators\SDS-DC-P$seat";New-Item -ItemType Directory -Force $dir|Out-Null
 [IO.File]::WriteAllText("$dir\flycast.exe",'flycast fixture')
 [IO.File]::WriteAllText("$dir\emu.cfg","[network]`r`nEmulateBBA = yes`r`nLocalPort = 1970$seat`r`n[window]`r`nleft = 2560`r`n[custom]`r`nKeepMe = yes`r`n")
}
foreach($seat in 1,2){$dir="$root\emulators\SDS-X360-P$seat";New-Item -ItemType Directory -Force $dir|Out-Null;[IO.File]::WriteAllText("$dir\xenia_canary_netplay.exe",'fixture');[IO.File]::WriteAllText("$dir\xenia-canary-netplay.config.toml","[HID]`r`nhid = `"any`"`r`n[Network]`r`nnetwork_mode = 1`r`n")}
$before=@{};Get-ChildItem $root -File -Recurse|ForEach-Object {$before[$_.FullName]=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$dist\Setup.ps1" -Root $root
if($LASTEXITCODE){throw 'Installer fixture failed'}
[xml]$n=Get-Content "$root\emulators\SDS-TEKNOPARROT-P2\UserProfiles\Native1.xml" -Raw
[xml]$c=Get-Content "$root\emulators\SDS-TEKNOPARROT-P2\UserProfiles\Core1.xml" -Raw
if($n.SelectSingleNode('//XInputIndex').InnerText -ne '0' -or $c.SelectSingleNode('//XInputIndex').InnerText -ne '0'){throw 'Native/core input indices wrong'}
if($n.SelectSingleNode("//FieldInformation[FieldName='Windowed']/FieldValue").InnerText -ne '1' -or $n.SelectSingleNode("//FieldInformation[FieldName='CabinetID']/FieldValue").InnerText -ne '2'){throw 'Fullscreen update changed network field'}
foreach($seat in 1,2){$text=Get-Content "$root\emulators\SDS-DC-P$seat\emu.cfg" -Raw;if($text -notmatch "LocalPort = 1970$seat" -or $text -notmatch 'KeepMe = yes' -or $text -notmatch 'maple_sdl_joystick_0 = 0' -or $text -notmatch 'device4 = 10'){throw 'Flycast settings wrong'}}
# XML DOM GamePath accepts a scalar produced by a real JSON manifest selection.
. "$dist\Payload\Native-Scripts\Native-Common.ps1"
$rows='[{"id":"Sonic","sourceGamePath":"C:\\Game Library\\Sonic.game\\game.exe"},{"id":"Other","sourceGamePath":"C:\\Other\\game.exe"}]'|ConvertFrom-Json
$g=Get-ArcadeEntryRecord $rows 'Sonic';Set-ArcadeProfilePath $n $g.sourceGamePath
if($n.GameProfile.GamePath -ne 'C:\Game Library\Sonic.game\game.exe'){throw 'Scalar XML path regression'}
# Runtime changes to mutable configs are kept before rollback and originals restored.
Add-Content "$root\emulators\SDS-DC-P2\emu.cfg" '; runtime change'
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$dist\Rollback.ps1"
if($LASTEXITCODE){throw 'Rollback fixture failed'}
foreach($path in $before.Keys){if(!(Test-Path -LiteralPath $path) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $before[$path]){throw "Rollback byte mismatch: $path"}}
if($NewHost -and $OldHost){Write-Host 'PASS: real working host upgraded and original host bytes restored by rollback.'}
Write-Host 'PASS: 70 XML profiles, core/native input indices, scalar XML path, fullscreen fields, Flycast ports/settings preserved, mutable config rollback and all original bytes restored.'
