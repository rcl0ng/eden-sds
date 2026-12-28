$ErrorActionPreference='Stop'
$root=Join-Path $env:TEMP ('SDS-Collector-Fixture-'+[guid]::NewGuid());$out=Join-Path $env:TEMP ('SDS-Collector-Output-'+[guid]::NewGuid())
New-Item -ItemType Directory -Force $root,$out|Out-Null
try{
 foreach($seat in 1,2){
  $folder="$root\emulators\SDS-TEKNOPARROT-P$seat";New-Item -ItemType Directory -Force "$folder\UserProfiles","$folder\TeknoModel2\logs","$folder\TeknoVegas\settings","$folder\Games\MKDXUSA106\config","$folder\Games\MKDXUSA106\save"|Out-Null
  $index=$seat-1
  $xml="<GameProfile><ProfileName>sfrush2049</ProfileName><GamePath>D:\Game Library\rush.zip</GamePath><ConfigValues><FieldInformation><CategoryName>Network</CategoryName><FieldName>Network Interface</FieldName><FieldValue>Ethernet $seat</FieldValue></FieldInformation><FieldInformation><FieldName>API Token</FieldName><FieldValue>TOPSECRET</FieldValue></FieldInformation></ConfigValues><JoystickButtons><JoystickButton><XInputButton><XInputIndex>$index</XInputIndex></XInputButton></JoystickButton></JoystickButtons></GameProfile>"
  [IO.File]::WriteAllText("$folder\UserProfiles\sfrush2049.xml",$xml)
  [IO.File]::WriteAllText("$folder\TeknoModel2\core.ini","Controller = $index`r`nWidth=1280`r`nPassword=TOPSECRET")
  [IO.File]::WriteAllText("$folder\TeknoModel2\logs\network.log",'fixture diagnostic log')
  [IO.File]::WriteAllText("$folder\TeknoVegas\settings\config.json",'{"controller":1}')
  [IO.File]::WriteAllText("$folder\Games\MKDXUSA106\config\game.ini",'Cabinet=1')
  [IO.File]::WriteAllText("$folder\Games\MKDXUSA106\save\nvram.bin",'BINARY-SAVE-EXCLUDED')
  [IO.File]::WriteAllText("$folder\auth.ini",'Token=DO-NOT-COPY')
  [IO.File]::WriteAllText("$folder\Games\MKDXUSA106\game.exe",'GAME-EXCLUDED')
 }
 New-Item -ItemType Directory -Force "$root\SunshineDualScreen\config"|Out-Null
 [IO.File]::WriteAllText("$root\SunshineDualScreen\config\launcher.log",'current disk NativeLAN fixture')
 $before=@{};Get-ChildItem $root -File -Recurse|ForEach-Object {$before[$_.FullName]=(Get-FileHash $_.FullName).Hash}
 $bat=Join-Path $PSScriptRoot 'Collect-SDS-Arcade-Settings.bat';$text=[IO.File]::ReadAllText($bat);$marker='#'+' SDS-POWERSHELL-START';$body=$text.Substring($text.LastIndexOf($marker)+$marker.Length)
 $t=$null;$e=$null;[void][Management.Automation.Language.Parser]::ParseInput($body,[ref]$t,[ref]$e);if($e.Count){throw ($e|Out-String)}
 & ([ScriptBlock]::Create($body)) -Root $root -OutputDirectory $out
 $zips=@(Get-ChildItem $out -Filter *.zip);if($zips.Count -ne 1){throw 'No output ZIP'}
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $zip=[IO.Compression.ZipFile]::OpenRead($zips[0].FullName)
 try{
  $names=@($zip.Entries|ForEach-Object {$_.FullName.Replace('\','/')})
  foreach($seat in 1,2){foreach($suffix in @("UserProfiles/sfrush2049.xml","TeknoModel2/core.ini","TeknoModel2/logs/network.log","TeknoVegas/settings/config.json","Games/MKDXUSA106/config/game.ini")){if(!($names -contains "files/emulators/SDS-TEKNOPARROT-P$seat/$suffix")){throw "Missing collected P$seat $suffix"}}}
  if($names -match '(?i)auth.ini|nvram.bin|game.exe'){throw 'Excluded file content collected'}
  foreach($entry in $zip.Entries){if($entry.Length){$r=New-Object IO.StreamReader($entry.Open());try{$s=$r.ReadToEnd();if($s.Contains('TOPSECRET') -or $s.Contains('DO-NOT-COPY') -or $s.Contains('BINARY-SAVE-EXCLUDED')){throw 'Excluded credential/save content collected'}}finally{$r.Dispose()}}}
  $entry=$zip.Entries|Where-Object {$_.Name -eq 'Profile-controller-summary.csv'};$r=New-Object IO.StreamReader($entry.Open());try{$csv=$r.ReadToEnd()|ConvertFrom-Csv;if(@($csv).Count -ne 2 -or ($csv|Where-Object {$_.Seat -eq '2'}).NonzeroIndex -ne 'True'){throw 'P2 nonzero index not reported'}}finally{$r.Dispose()}
 }finally{$zip.Dispose()}
 foreach($file in $before.Keys){if((Get-FileHash $file).Hash -ne $before[$file]){throw "Installed source changed: $file"}}
 if(@(Get-ChildItem $root -File -Recurse).Count -ne $before.Count){throw 'Source file count changed'}
 Write-Host 'PASS: standalone BAT payload parsed; P1/P2 profiles, core/native settings and network logs captured; P2 index=1 flagged; credentials redacted; binary saves/games excluded; every source file unchanged.'
}finally{Remove-Item $root,$out -Recurse -Force -ErrorAction SilentlyContinue}
