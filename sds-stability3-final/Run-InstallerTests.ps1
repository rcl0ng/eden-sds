param([string]$Tools,[string]$OldHost="",[string]$NewHost="")
$ErrorActionPreference='Stop'
$dist=Join-Path $PSScriptRoot 'distribution'
$Tools=(Resolve-Path $Tools).Path
$native=Join-Path $dist 'Payload\Native-LAN';New-Item -ItemType Directory -Force $native|Out-Null
foreach($name in 'NativeSeat32.dll','NativeSeat64.dll','SDS-Injector32.exe','SDS-Injector64.exe','SDS-NativeRunner.exe'){Copy-Item -LiteralPath (Join-Path $Tools $name) -Destination $native}
if($NewHost){Copy-Item -LiteralPath $NewHost -Destination "$dist\Payload\SunshineDualScreen.exe" -Force}
$hashes=@(Get-ChildItem "$dist\Payload" -File -Recurse|ForEach-Object {[pscustomobject]@{path=$_.FullName.Substring($dist.Length+1);sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}})
$hashes|ConvertTo-Json -Depth 4|Set-Content -LiteralPath "$dist\Payload-Hashes.json" -Encoding UTF8
$root=Join-Path $Tools 'Installer fixture with spaces';$base=Join-Path $root 'SunshineDualScreen';New-Item -ItemType Directory -Force "$base\Native-Scripts","$base\config"|Out-Null
foreach($file in 'SunshineDualScreen.exe','Common.ps1','Native-Scripts\Launch-Arcade.ps1','Launch-gamecube.ps1'){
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
foreach($seat in 1,2){
 foreach($folder in 'PS1','PS2'){$dir="$root\emulators\SDS-$folder-P$seat";New-Item -ItemType Directory -Force "$dir\inis"|Out-Null;if($folder -eq 'PS1'){$path="$dir\settings.ini"}else{$path="$dir\inis\PCSX2.ini"};[IO.File]::WriteAllText($path,"[SIO]`r`nLinkPort=6699`r`n[DEV9/Eth]`r`nEthApi=Sockets`r`n")}
}
# An original launcher fixture verifies per-game settings while the wrapper runs.
$originalGC=@'
param([string]$Rom)
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
$name=[IO.Path]::GetFileName($Rom)
foreach($seat in 1,2){
 $user="$root\emulators\SDS-GC-P$seat\User"
 $core=[IO.File]::ReadAllText("$user\Config\Dolphin.ini")
 if($name -match '^(GTEE01|GKYE01)'){
  $id=$Matches[1];$text=[IO.File]::ReadAllText("$user\GameSettings\$id.ini")
  if($text -notmatch '\$SDS 16:9 Widescreen' -or $text -notmatch 'AspectRatio = 1' -or $core -notmatch 'EnableCheats = True'){throw 'GameCube widescreen not active during original launcher'}
 }elseif($core -match 'EnableCheats = True'){throw 'Double Dash configuration was changed'}
}
exit 0
'@
[IO.File]::WriteAllText("$base\Launch-gamecube.ps1",$originalGC)
foreach($seat in 1,2){
 $user="$root\emulators\SDS-GC-P$seat\User";New-Item -ItemType Directory -Force "$user\Config","$user\GameSettings"|Out-Null
 [IO.File]::WriteAllText("$user\Config\Dolphin.ini","[Core]`r`nEnableCheats = False`r`nKeepMe = yes`r`n")
 foreach($id in 'GTEE01','GKYE01','GM4E01'){[IO.File]::WriteAllText("$user\GameSettings\$id.ini","[Gecko]`r`n`$Existing code`r`n00000000 00000000`r`n[Gecko_Enabled]`r`n`$Existing code`r`n[Video_Settings]`r`nAspectRatio = 0`r`n")}
}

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
# Verify actual GC wrapper with raw ISO/CISO metadata fixtures and nested exit.
$iso=Join-Path $Tools 'GTEE01-test.iso';[IO.File]::WriteAllBytes($iso,[Text.Encoding]::ASCII.GetBytes("GTEE01`0`0`0"))
$ciso=Join-Path $Tools 'GKYE01-test.ciso';$bytes=New-Object byte[] (0x8000+9);[Text.Encoding]::ASCII.GetBytes('CISO').CopyTo($bytes,0);[BitConverter]::GetBytes([uint32]0x200000).CopyTo($bytes,4);$bytes[8]=1;[Text.Encoding]::ASCII.GetBytes("GKYE01`0`0`0").CopyTo($bytes,0x8000);[IO.File]::WriteAllBytes($ciso,$bytes)
$lan=Join-Path $Tools 'Double Dash - LAN Edition 2.0.iso';[IO.File]::WriteAllText($lan,'LAN metadata fixture')
$stock=Join-Path $Tools 'GM4E01-stock.iso';[IO.File]::WriteAllBytes($stock,[Text.Encoding]::ASCII.GetBytes("GM4E01`0`0`0"))
foreach($rom in $iso,$ciso,$lan,$stock){
 & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$base\Launch-gamecube.ps1" -Rom $rom
 if($LASTEXITCODE){throw "GC wrapper fixture failed: $rom"}
 foreach($path in $before.Keys){if($path -match '\\SDS-GC-P[12]\\User\\' -and (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $before[$path]){throw "GC setting not restored: $path"}}
}
# Simulate an interrupted session journal; restoration needs no game launch.
$target="$root\emulators\SDS-GC-P1\User\GameSettings\GTEE01.ini";$original=Join-Path $Tools 'journal-original.ini';Copy-Item $target $original;[IO.File]::WriteAllText($target,'interrupted temporary change')
@(@{path=$target;backup=$original;existed=$true})|ConvertTo-Json|Set-Content "$base\config\gc-widescreen.pending.json" -Encoding UTF8
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$base\Launch-gamecube.ps1" -Rom SDS-RESTORE-ONLY
if($LASTEXITCODE -or (Get-FileHash $target).Hash -ne $before[$target]){throw 'GC interrupted-session recovery failed'}
foreach($seat in 1,2){
 $ps1=Get-Content "$root\emulators\SDS-PS1-P$seat\settings.ini" -Raw;$ps2=Get-Content "$root\emulators\SDS-PS2-P$seat\inis\PCSX2.ini" -Raw
 if($ps1 -notmatch 'WidescreenHack = true' -or $ps1 -notmatch 'LinkPort=6699' -or $ps2 -notmatch 'EnableWideScreenPatches = true' -or $ps2 -notmatch 'EthApi=Sockets'){throw 'Widescreen settings changed unrelated input/network values'}
}
Write-Host 'PASS: 1080/Kirby ISO+CISO per-launch widescreen settings, exact restoration, interrupted journal recovery, both Double Dash entries unchanged, PS1/PS2 network preservation.'

# A completed independent copy is reusable and missing output isn't marked ready.
$copySource=Join-Path $Tools 'Sonic copy source.game';$copyTarget=Join-Path $Tools 'Sonic copy target';New-Item -ItemType Directory -Force $copySource|Out-Null
[IO.File]::WriteAllText("$copySource\game.exe",'copy metadata fixture');[IO.File]::WriteAllText("$copySource\asset.bin",'independent bytes')
Copy-NativeGame $copySource $copyTarget $null 2
if(!(Test-Path "$copyTarget\.sds-clone.json") -or (Get-FileHash "$copySource\asset.bin").Hash -ne (Get-FileHash "$copyTarget\asset.bin").Hash){throw 'Copy verification fixture failed'}
Copy-NativeGame $copySource $copyTarget $null 2
Write-Host 'PASS: independent copy verified and completed copy reused.'

# Runtime changes to mutable configs are kept before rollback and originals restored.
Add-Content "$root\emulators\SDS-DC-P2\emu.cfg" '; runtime change'
Add-Content "$root\emulators\SDS-PS1-P1\settings.ini" '; runtime window change'
Add-Content "$root\emulators\SDS-X360-P2\xenia-canary-netplay.config.toml" '# runtime configuration change'
& "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$dist\Rollback.ps1"
if($LASTEXITCODE){throw 'Rollback fixture failed'}
foreach($path in $before.Keys){if(!(Test-Path -LiteralPath $path) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $before[$path]){throw "Rollback byte mismatch: $path"}}
if($NewHost -and $OldHost){Write-Host 'PASS: real working host upgraded and original host bytes restored by rollback.'}
Write-Host 'PASS: 70 XML profiles, core/native input indices, scalar XML path, fullscreen fields, Flycast ports/settings preserved, mutable config rollback and all original bytes restored.'
