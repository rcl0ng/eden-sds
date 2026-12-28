param([string]$Tools,[string]$OldTools,[string]$HostFile,[string]$NewHost)
$ErrorActionPreference='Stop';$Tools=(Resolve-Path $Tools).Path;$OldTools=(Resolve-Path $OldTools).Path
$dist=Join-Path (Split-Path $PSScriptRoot -Parent) 'distribution';$payload=Join-Path $dist 'Payload';New-Item -ItemType Directory -Force "$payload\Native-LAN"|Out-Null
Copy-Item $NewHost "$payload\SunshineDualScreen.exe" -Force
foreach($n in 'NativeSeat32.dll','NativeSeat64.dll','SDS-Injector32.exe','SDS-Injector64.exe','SDS-NativeRunner.exe'){Copy-Item "$Tools\$n" "$payload\Native-LAN\$n" -Force}
@(Get-ChildItem $payload -File -Recurse|ForEach-Object {[pscustomobject]@{path=$_.FullName.Substring($dist.Length+1);sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash}})|ConvertTo-Json|Set-Content "$dist\Payload-Hashes.json" -Encoding UTF8
$root=Join-Path $Tools 'Arcade5 fixture with spaces';$base="$root\SunshineDualScreen";New-Item -ItemType Directory -Force "$base\Native-LAN","$base\Native-Scripts","$base\config"|Out-Null
Copy-Item $HostFile "$base\SunshineDualScreen.exe"
foreach($n in 'NativeSeat32.dll','NativeSeat64.dll','SDS-Injector32.exe','SDS-Injector64.exe','SDS-NativeRunner.exe'){Copy-Item "$OldTools\$n" "$base\Native-LAN\$n"}
[IO.File]::WriteAllText("$base\Native-Scripts\Launch-TeknoParrot-Native.ps1",[IO.File]::ReadAllText("$dist\Baseline-Launcher.ps1").Replace("`r`n","`n"),[Text.UTF8Encoding]::new($false))
$native=@([pscustomobject]@{id='MKDXUSA106'})+@(2..18|ForEach-Object {[pscustomobject]@{id="Native$_"}})
$core=@('manxtt','vonu','sf2049','sf2049se','sf2049te','sfrush','sfrushrk'|ForEach-Object {[pscustomobject]@{id=$_}})+@(1..10|ForEach-Object {[pscustomobject]@{id="Core$_"}})
$native|ConvertTo-Json|Set-Content "$base\Native-LAN.json" -Encoding UTF8;$core|ConvertTo-Json|Set-Content "$base\TeknoParrot-SDS.json" -Encoding UTF8
foreach($seat in 1,2){
 $folder="$root\emulators\SDS-TEKNOPARROT-P$seat";New-Item -ItemType Directory -Force "$folder\UserProfiles","$folder\TeknoVegas"|Out-Null
 Copy-Item "$Tools\SeatProbe64.exe" "$folder\TeknoVegas\TeknoVegas.exe"
 foreach($row in @($native)+@($core)){
  $xml=@"
<GameProfile><ProfileName>$($row.id)</ProfileName><EmulationProfile>$(if($row.id -in 'manxtt','vonu'){'TeknoModel2'}elseif($row.id -match '^(sf2049|sfrush)'){'TeknoVegas'}else{'NativeFixture'})</EmulationProfile><GamePath>C:\Games\test.zip</GamePath><ConfigValues>
<FieldInformation><FieldName>Stretch to Fullscreen</FieldName><FieldValue>1</FieldValue></FieldInformation>
<FieldInformation><FieldName>Widescreen</FieldName><FieldValue>1</FieldValue></FieldInformation>
<FieldInformation><FieldName>True Widescreen</FieldName><FieldValue>16:9</FieldValue></FieldInformation>
<FieldInformation><FieldName>Internal Resolution</FieldName><FieldValue>8</FieldValue></FieldInformation>
<FieldInformation><FieldName>CustomResolution</FieldName><FieldValue>0</FieldValue></FieldInformation>
<FieldInformation><FieldName>ResolutionWidth</FieldName><FieldValue>1360</FieldValue></FieldInformation>
<FieldInformation><FieldName>ResolutionHeight</FieldName><FieldValue>768</FieldValue></FieldInformation>
<FieldInformation><FieldName>Cabinet Id</FieldName><FieldValue>$seat</FieldValue></FieldInformation>
<FieldInformation><FieldName>Network Port</FieldName><FieldValue>43014</FieldValue></FieldInformation>
<FieldInformation><FieldName>Network Interface</FieldName><FieldValue>auto</FieldValue></FieldInformation>
<FieldInformation><FieldName>Save Root</FieldName><FieldValue>C:\Separate\P$seat</FieldValue></FieldInformation></ConfigValues>
<JoystickButtons><ButtonName>Coin</ButtonName><XInputButton><XInputIndex>1</XInputIndex><ButtonCode>32</ButtonCode><IsButton>true</IsButton></XInputButton><BindNameXi>Input Device 1 Back</BindNameXi><BindName>Input Device 1 Back</BindName></JoystickButtons>
<JoystickButtons><ButtonName>Start</ButtonName><XInputButton><XInputIndex>0</XInputIndex><ButtonCode>16</ButtonCode><IsButton>true</IsButton></XInputButton></JoystickButtons>
<JoystickButtons><ButtonName>Wheel</ButtonName><XInputButton><XInputIndex>1</XInputIndex><IsLeftThumbX>true</IsLeftThumbX></XInputButton><BindNameXi>Input Device 1 LeftThumbInput Device 1 X+</BindNameXi></JoystickButtons></GameProfile>
"@
  [IO.File]::WriteAllText("$folder\UserProfiles\$($row.id).xml",$xml)
 }
}
$before=@{};Get-ChildItem $root -File -Recurse|ForEach-Object {$before[$_.FullName]=(Get-FileHash $_.FullName).Hash}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$dist\Setup.ps1" -Root $root
if($LASTEXITCODE){throw 'Install failed'}
foreach($seat in 1,2){foreach($row in @($native)+@($core)){
 [xml]$doc=Get-Content "$root\emulators\SDS-TEKNOPARROT-P$seat\UserProfiles\$($row.id).xml" -Raw
 foreach($button in $doc.SelectNodes('//XInputButton')){if($button.XInputIndex -ne '0'){throw 'Private input index wrong'};foreach($name in 'BindNameXi','BindName'){if($button.ParentNode.SelectSingleNode($name).InnerText -match 'Input Device 1'){throw 'Stale binding label'}}}
 if($doc.SelectSingleNode("//JoystickButtons[ButtonName='Coin']/XInputButton/ButtonCode").InnerText -ne '32'){throw 'Coin button changed'}
 foreach($pair in @(@('Stretch to Fullscreen',$(if($row.id -in 'manxtt','vonu'){'1'}else{'0'})),@('Widescreen','1'),@('True Widescreen','16:9'),@('Internal Resolution','8'),@('CustomResolution','1'),@('ResolutionWidth','1920'),@('ResolutionHeight','1080'),@('Cabinet Id',[string]$seat),@('Network Port','43014'),@('Network Interface','auto'),@('Save Root',"C:\Separate\P$seat"))){if($doc.SelectSingleNode("//FieldInformation[FieldName='$($pair[0])']/FieldValue").InnerText -ne $pair[1]){throw "Setting changed incorrectly: $($pair[0])"}}
}}
. "$payload\Native-Scripts\Arcade-ProfileRules.ps1"
. "$payload\Native-Scripts\Rush-NetworkCheck.ps1"
$a=[pscustomobject]@{OK=$true;Text='192.168.0.113 Wi-Fi 2'};$b=[pscustomobject]@{OK=$true;Text='192.168.0.114 Other'}
if((Select-RushIPv4 '192.168.0.113' $a $a) -ne '192.168.0.113' -or (Select-RushIPv4 '192.168.0.113' $a $b) -ne ''){throw 'Unverified adapter was accepted'}
[xml]$d='<GameProfile><ConfigValues><FieldInformation><FieldName>Internal Resolution</FieldName><FieldValue>8</FieldValue></FieldInformation></ConfigValues></GameProfile>'
$null=Repair-ArcadeProfile $d;if($d.SelectNodes('//FieldInformation').Count -ne 1 -or $d.GameProfile.ConfigValues.FieldInformation.FieldValue -ne '8'){throw 'Invented custom resolution or changed multiplier'}
[xml]$model3='<GameProfile><EmulationProfile>TeknoModel3</EmulationProfile><ConfigValues><FieldInformation><FieldName>Widescreen</FieldName><FieldValue>1</FieldValue></FieldInformation><FieldInformation><FieldName>Stretch to Fullscreen</FieldName><FieldValue>0</FieldValue></FieldInformation></ConfigValues></GameProfile>'
$null=Repair-ArcadeProfile $model3
if($model3.SelectSingleNode("//FieldInformation[FieldName='Stretch to Fullscreen']/FieldValue").InnerText -ne '1'){throw 'Working Model 3 widescreen presentation not retained'}
if((Get-FileHash "$base\SunshineDualScreen.exe").Hash -ne (Get-FileHash $NewHost).Hash){throw 'New coordinated-display host not installed'}
$launcher=Get-Content "$payload\Native-Scripts\Launch-TeknoParrot-Native.ps1" -Raw;$m=[regex]::Match($launcher,"(?s)Add-Type -TypeDefinition @'\r?\n(.*?)\r?\n'@");Add-Type -TypeDefinition $m.Groups[1].Value
$tokens=$null;$parseErrors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($launcher,[ref]$tokens,[ref]$parseErrors)
$function=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-SeatGamePid'},$true)
. ([ScriptBlock]::Create($function.Extent.Text))
$membership=Join-Path $Tools 'selector-members.txt';[IO.File]::WriteAllText($membership,"1234`n9922`n")
$processes=@([pscustomobject]@{ProcessId=9922;ParentProcessId=7777;Name='Game.exe';ExecutablePath='C:\Seat\Game.exe'})
$windows=@([pscustomobject]@{Pid=9922;Area=100000})
if((Get-SeatGamePid $processes $windows 1234 'C:\Seat' $membership) -ne 9922){throw 'Owned child lost after UI/loader exit'}
[IO.File]::WriteAllText($membership,"9999`n9922`n")
if((Get-SeatGamePid $processes $windows 1234 'C:\Seat' $membership) -ne 0){throw 'Wrong-root membership accepted'}
Write-Host 'PASS: membership PID selector retains owned child after parent exits and rejects wrong-root membership.'
Write-Host 'PASS: 70 profiles, private index/labels, 1080p custom fields, Model 2/3 working widescreen presentation, Vegas fit, widescreen and internal scale retained.'
Write-Host 'PASS: adapter selection requires matching successful interface probes on both seats; unsupported resolution fields not invented.'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$dist\Rollback.ps1"
if($LASTEXITCODE){throw 'Rollback failed'}
foreach($path in $before.Keys){if((Get-FileHash $path).Hash -ne $before[$path]){throw "Rollback mismatch: $path"}}
Write-Host 'PASS: actual Arcade5 helpers/launcher and old host upgraded; original host/config/helper bytes restored exactly.'
