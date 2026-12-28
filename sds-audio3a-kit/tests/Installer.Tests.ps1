param([string]$Kit)
$ErrorActionPreference='Stop'
$Kit=(Get-Item -LiteralPath $Kit).FullName
Write-Host "Installer test engine: $($PSVersionTable.PSVersion)"
$work=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Audio3a-tests-'+[guid]::NewGuid().ToString('N'))
$root="$work\Link";$base="$root\SunshineDualScreen";$es="$root\emulationstation\.emulationstation";$testKit="$work\kit"
foreach($d in @($base,$es,"$es\collections","$root\roms\teknoparrot-sds",$testKit,"$testKit\payload")){[void][IO.Directory]::CreateDirectory($d)}
Copy-Item "$Kit\Setup.ps1","$Kit\ExitShortcut.ps1","$Kit\Collect-Audio3.ps1" $testKit
$setup=Get-Content -LiteralPath "$testKit\Setup.ps1" -Raw -Encoding UTF8
$setup=$setup.Replace("`$root='D:\RetroBatLink'",("`$root='"+$root.Replace("'","''")+"'"))
[IO.File]::WriteAllText("$testKit\Setup.ps1",$setup,[Text.UTF8Encoding]::new($true))
[IO.File]::WriteAllText("$base\SunshineDualScreen.exe",'old host fixture')
[IO.File]::WriteAllText("$testKit\payload\SunshineDualScreen.exe",'new host fixture')
$oldLauncher='while($true){$b=3;if($b -ge 0 -and ($b -band 48) -eq 48){$held.Start();if($held.ElapsedMilliseconds -ge 600){break}}else{$held.Reset()};Start-Sleep -Milliseconds 100}'
[IO.File]::WriteAllText("$base\Launch-teknoparrot.ps1",$oldLauncher)
[IO.File]::WriteAllText("$work\game.zip",'fixture only')
[IO.File]::WriteAllText("$work\game.chd",'fixture only')
# Deliberately use a root JSON array with two entries: this reproduces the PS5.1 bug.
$manifest=@(@{id='vr';gamePath="$work\game.zip";core='TeknoModel1'},@{id='wingwar';gamePath="$work\game.zip";core='TeknoModel1'})
$manifest|ConvertTo-Json|Set-Content "$base\TeknoParrot-SDS.json" -Encoding UTF8
@('vr','wingwar')|Set-Content "$testKit\payload\arcade-ids.txt"
$hashes=@{}
foreach($id in @('vr','wingwar')){foreach($n in 1,2){
 $template="$testKit\Profiles\P$n\UserProfiles\$id.xml";$dest="$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\$id.xml"
 foreach($p in @($template,$dest)){[void][IO.Directory]::CreateDirectory((Split-Path $p -Parent))}
 $xml="<GameProfile><ProfileName>$id</ProfileName><EmulatorType>TeknoModel1</EmulatorType><GamePath>template</GamePath><GamePath2>template-second</GamePath2><ConfigValues><FieldInformation><CategoryName>Network</CategoryName><FieldName>Link Role</FieldName><FieldValue>$(if($n -eq 1){'Master'}else{'Slave'})</FieldValue></FieldInformation></ConfigValues><XInputButton><XInputIndex>$($n-1)</XInputIndex></XInputButton></GameProfile>"
 [IO.File]::WriteAllText($template,$xml)
 [xml]$old=$xml;$old.GameProfile.GamePath='old-primary';$old.GameProfile.GamePath2="$work\game.chd";$old.Save($dest)
 $hashes[$dest]=(Get-FileHash $dest).Hash
}}
$xml='<systemList><system><name>teknoparrot</name><path>old</path><extension>.zip</extension><command>stock</command><theme>teknoparrot</theme></system><system><name>psplink</name><path>keep</path></system></systemList>'
foreach($f in @("$es\es_systems.cfg","$es\es_systems_teknoparrot.cfg")){[IO.File]::WriteAllText($f,$xml);$hashes[$f]=(Get-FileHash $f).Hash}
$hashes["$base\SunshineDualScreen.exe"]=(Get-FileHash "$base\SunshineDualScreen.exe").Hash
$hashes["$base\Launch-teknoparrot.ps1"]=(Get-FileHash "$base\Launch-teknoparrot.ps1").Hash
@((Get-FileHash "$base\SunshineDualScreen.exe").Hash,(Get-FileHash "$testKit\payload\SunshineDualScreen.exe").Hash)|Set-Content "$testKit\payload\previous-host-hashes.txt"
$payload=@{}
foreach($rel in @('payload\SunshineDualScreen.exe','Collect-Audio3.ps1','ExitShortcut.ps1')){$payload[$rel]=(Get-FileHash "$testKit\$rel").Hash}
$payload|ConvertTo-Json|Set-Content "$testKit\payload\hashes.json" -Encoding UTF8
& "$testKit\Setup.ps1"
if([IO.File]::ReadAllLines("$es\collections\custom-teknoparrot.cfg").Count -ne 2){throw 'JSON root-array regression: expected two arcade entries.'}
foreach($id in @('vr','wingwar')){foreach($n in 1,2){
 [xml]$p=Get-Content "$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\$id.xml" -Raw
 if([string]$p.GameProfile.GamePath2 -ne "$work\game.chd"){throw 'Existing CHD path changed'}
 if([int]$p.GameProfile.XInputButton.XInputIndex -ne ($n-1)){throw 'Controller index mismatch'}
 if([string]$p.GameProfile.GamePath -ne "$work\game.zip"){throw 'Primary path mismatch'}
}}
[xml]$check=Get-Content "$es\es_systems_teknoparrot.cfg" -Raw
if($check.SelectSingleNode("/systemList/system[name='teknoparrot']/extension").InnerText -ne '.sdsarcade'){throw 'Override repair failed'}
if($check.SelectSingleNode("/systemList/system[name='psplink']/path").InnerText -ne 'keep'){throw 'Unrelated system changed'}
if([IO.File]::ReadAllText("$base\Launch-teknoparrot.ps1") -notmatch 'ElapsedMilliseconds -ge 100' -or [IO.File]::ReadAllText("$base\Launch-teknoparrot.ps1") -notmatch 'Start-Sleep -Milliseconds 25'){throw 'Exit shortcut mismatch'}
& "$testKit\Setup.ps1" -Undo
foreach($f in $hashes.Keys){if((Get-FileHash $f).Hash -ne $hashes[$f]){throw "Rollback hash mismatch: $f"}}
foreach($f in @("$es\collections\custom-teknoparrot.cfg","$root\roms\teknoparrot-sds\vr.sdsarcade","$root\roms\teknoparrot-sds\wingwar.sdsarcade")){if(Test-Path $f){throw "New file not rolled back: $f"}}
# Unavailable arcade files must not prevent the host/shortcut update.
foreach($g in $manifest){$g.gamePath="$work\missing.zip"}
$manifest|ConvertTo-Json|Set-Content "$base\TeknoParrot-SDS.json" -Encoding UTF8
& "$testKit\Setup.ps1"
if((Get-FileHash "$base\SunshineDualScreen.exe").Hash -ne (Get-FileHash "$testKit\payload\SunshineDualScreen.exe").Hash){throw 'Missing arcade paths blocked host update'}
if(Test-Path "$es\collections\custom-teknoparrot.cfg"){throw 'Zero matches rewrote arcade collection'}
& "$testKit\Setup.ps1" -Undo
foreach($f in $hashes.Keys){if((Get-FileHash $f).Hash -ne $hashes[$f]){throw 'Zero-match rollback failed'}}
Write-Host 'PASS: two-element JSON array, paired pad indices, CHD preservation, entry recreation, 100 ms exit, exact rollback, optional arcade path failure.'
