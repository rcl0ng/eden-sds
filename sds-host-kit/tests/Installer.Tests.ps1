param([string]$Kit)
$ErrorActionPreference='Stop'
$Kit=(Get-Item $Kit).FullName
$work=Join-Path ([IO.Path]::GetTempPath()) ('SDS-setup-test-'+[guid]::NewGuid().ToString('N'))
$root="$work\Link";$base="$root\SunshineDualScreen";$es="$root\emulationstation\.emulationstation"
foreach($d in @($base,$es,"$es\collections","$root\roms\teknoparrot-sds","$work\kit")){[void][IO.Directory]::CreateDirectory($d)}
Copy-Item "$Kit\*" "$work\kit" -Recurse -Force
$setup=Get-Content "$Kit\Setup.ps1" -Raw
$setup=$setup.Replace("`$root='D:\RetroBatLink'",("`$root='"+$root.Replace("'","''")+"'"))
[IO.File]::WriteAllText("$work\kit\Setup.ps1",$setup)
Copy-Item "$Kit\payload\SunshineDualScreen.exe" "$base\SunshineDualScreen.exe"
$oldLauncher='while($true){$b=3;if($b -ge 0 -and ($b -band 48) -eq 48){$held.Start();if($held.ElapsedMilliseconds -ge 600){break}}else{$held.Reset()};Start-Sleep -Milliseconds 100}'
[IO.File]::WriteAllText("$base\Launch-teknoparrot.ps1",$oldLauncher)
'fixture'|Set-Content "$work\game.zip"
@(@{id='vr';gamePath="$work\game.zip";core='TeknoModel1'})|ConvertTo-Json|Set-Content "$base\TeknoParrot-SDS.json"
'vr'|Set-Content "$root\roms\teknoparrot-sds\vr.sdsarcade"
$xml='<systemList><system><name>teknoparrot</name><path>old</path><extension>.zip</extension><command>stock</command><theme>teknoparrot</theme></system><system><name>psplink</name><path>keep</path><command>keep</command></system></systemList>'
[IO.File]::WriteAllText("$es\es_systems.cfg",$xml)
[IO.File]::WriteAllText("$es\es_systems_teknoparrot.cfg",$xml)
$oldHost=(Get-FileHash "$base\SunshineDualScreen.exe").Hash
& "$work\kit\Setup.ps1"
[xml]$check=Get-Content "$es\es_systems_teknoparrot.cfg" -Raw
$tp=$check.SelectSingleNode("/systemList/system[name='teknoparrot']")
if($tp.path -ne "$root\roms\teknoparrot-sds" -or $tp.extension -ne '.sdsarcade' -or $tp.command -notmatch 'Launch-teknoparrot.ps1'){throw 'Override repair failed'}
if($check.SelectSingleNode("/systemList/system[name='psplink']/path").InnerText -ne 'keep'){throw 'Unrelated system changed'}
if([IO.File]::ReadAllText("$base\Launch-teknoparrot.ps1") -notmatch 'ElapsedMilliseconds -ge 100'){throw '100 ms shortcut not applied'}
if([IO.File]::ReadAllText("$base\Launch-teknoparrot.ps1") -notmatch 'Start-Sleep -Milliseconds 25'){throw '25 ms polling not applied'}
if([IO.File]::ReadAllLines("$es\collections\custom-teknoparrot.cfg").Count -ne 1){throw 'Collection rebuild failed'}
& "$work\kit\Setup.ps1" -Undo
if([IO.File]::ReadAllText("$es\es_systems.cfg") -ne $xml -or [IO.File]::ReadAllText("$es\es_systems_teknoparrot.cfg") -ne $xml){throw 'Rollback did not restore exact XML bytes'}
if(Test-Path "$es\collections\custom-teknoparrot.cfg"){throw 'Rollback did not remove newly created collection'}
if((Get-FileHash "$base\SunshineDualScreen.exe").Hash -ne $oldHost){throw 'Host rollback mismatch'}
if([IO.File]::ReadAllText("$base\Launch-teknoparrot.ps1") -ne $oldLauncher){throw 'Rollback did not restore exact launcher bytes'}
Write-Host 'Installer apply/rollback fixture passed.' 
