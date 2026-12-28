param([string]$Kit)
$ErrorActionPreference='Stop';$Kit=(Resolve-Path $Kit).Path
$work=Join-Path ([IO.Path]::GetTempPath()) ('SDS-NativeFixture-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $work 'RetroBatLink';$pkg=Join-Path $work 'package';$base="$root\SunshineDualScreen";$es="$root\emulationstation\.emulationstation"
function Put($Path,$Text){[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path));[IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))}
function Need($Yes,$Message){if(!$Yes){throw "Fixture assertion: $Message"}}
try{

 $patchDirectory=Join-Path $work 'patch-fixture'
 $oldDaytona='if($game.id -eq ''Daytona3NSE'' -and !(Test-Path -LiteralPath $source -PathType Leaf)){'
 $newDaytona='if($game.id -eq ''Daytona3NSE'' -and ([string]::IsNullOrWhiteSpace($source) -or !(Test-Path -LiteralPath $source -PathType Leaf))){'
 $oldGeneral='if(!$source -or !(Test-Path -LiteralPath $source -PathType Leaf))'
 $newGeneral='if([string]::IsNullOrWhiteSpace($source) -or !(Test-Path -LiteralPath $source -PathType Leaf))'
 $oldSetup=(Get-Content "$Kit\installer\Setup.ps1" -Raw).Replace($newDaytona,$oldDaytona).Replace($newGeneral,$oldGeneral)
 Put "$patchDirectory\Setup.ps1" $oldSetup
 Put "$patchDirectory\payload\hashes.json" (@{'Setup.ps1'=(Get-FileHash "$patchDirectory\Setup.ps1").Hash}|ConvertTo-Json)
 & "$Kit\installer\Apply-Daytona-Fix.ps1" -InstallerDirectory $patchDirectory
 Need ((Get-Content "$patchDirectory\Setup.ps1" -Raw).Contains($newDaytona)) 'Small patch fixes the actual setup source'
 $patchHashes=Get-Content "$patchDirectory\payload\hashes.json" -Raw|ConvertFrom-Json
 Need ($patchHashes.'Setup.ps1' -eq (Get-FileHash "$patchDirectory\Setup.ps1").Hash) 'Small patch updates the integrity manifest'
 & "$Kit\installer\Apply-Daytona-Fix.ps1" -InstallerDirectory $patchDirectory

 [void][IO.Directory]::CreateDirectory($pkg);Copy-Item "$Kit\installer\Setup.ps1" $pkg
 foreach($n in 1,2){
  Put "$root\emulators\SDS-TEKNOPARROT-P$n\TeknoParrotUi.exe" 'working-copy'
  Put "$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\sharedscreen.xml" '<GameProfile><GamePath>unused</GamePath></GameProfile>'
  Put "$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\nested\duplicate.xml" '<GameProfile />'
  Put "$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\keep.txt" 'non-profile retained'
  Put "$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\core.xml" '<GameProfile />'
 }
 foreach($f in 'Common.ps1','Launch-teknoparrot.ps1','SDS-Hidden.exe'){Put "$base\$f" 'existing'}
 Put "$base\SunshineDualScreen.exe" 'old-host'
 Put "$pkg\payload\SunshineDualScreen.exe" 'new-host'
 Put "$pkg\payload\Native-LAN\NativeSeat32.dll" 'native-dll'
 Put "$pkg\Scripts\Launch-Arcade.ps1" 'exit 0'
 Put "$es\es_systems.cfg" '<systemList><system><name>teknoparrot</name><theme>teknoparrot</theme><path>old</path><extension>.xml</extension><command>old</command></system></systemList>'
 $source="$work\Library\Sonic.game\game.exe";Put $source 'owned game';$second="$work\image.chd";Put $second 'secondary image'
 Put "$base\TeknoParrot-SDS.json" (ConvertTo-Json -InputObject @(@{id='core';gamePath=$source;title='Existing core';core='TeknoModel2'}))
 Put "$pkg\Native-LAN.json" (ConvertTo-Json -InputObject @(@{id='Sonic';title='Sonic';sourceGamePath=$source;core='TeknoParrot';operatorNote='test'},@{id='Missing';title='Missing';sourceGamePath="$work\absent.game\game.exe";core='TeknoParrot'},@{id='Daytona3NSE';title='Daytona';sourceGamePath='';core='TeknoParrot'}))
 Put "$pkg\Core-IDs.txt" 'core'
 foreach($n in 1,2){
  Put "$pkg\Profiles\P$n\UserProfiles\Sonic.xml" '<GameProfile><ProfileName>Sonic</ProfileName><GamePath>template</GamePath><EmulatorType>TeknoParrot</EmulatorType><JoystickButtons><JoystickButtons><XInputButton><XInputIndex>0</XInputIndex></XInputButton></JoystickButtons></JoystickButtons></GameProfile>'
  Put "$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles\Sonic.xml" ('<GameProfile><GamePath>old</GamePath><GamePath2>'+[Security.SecurityElement]::Escape($second)+'</GamePath2></GameProfile>')
 }
 Put "$pkg\payload\accepted-hosts.txt" (Get-FileHash "$base\SunshineDualScreen.exe").Hash
 $h=@{};foreach($f in Get-ChildItem "$pkg\payload" -Recurse -File){$h[$f.FullName.Substring($pkg.Length+1)]=(Get-FileHash $f.FullName).Hash}
 Put "$pkg\payload\hashes.json" ($h|ConvertTo-Json)
 Put "$root\roms\teknoparrot-sds\gamelist.xml" '<gameList><game><path>./core.sdsarcade</path><name>My existing title</name><image>D:/ExistingArtwork/core.png</image><playcount>9</playcount></game></gameList>'
 $before=@{};foreach($file in Get-ChildItem $root -Recurse -File){$before[$file.FullName]=(Get-FileHash $file.FullName).Hash}
 & "$pkg\Setup.ps1" -Root $root -Fixture
 Need ((Get-Content "$base\Native-LAN.json" -Raw|ConvertFrom-Json).Count -eq 1) 'Missing path must not activate'
 Need (@((Get-Content "$base\Native-LAN-Staged.json" -Raw|ConvertFrom-Json)|Where-Object {$_.id -eq 'Daytona3NSE'}).Count -eq 1) 'Empty Daytona path must be staged without calling Test-Path on an empty string'
 foreach($n in 1,2){
  $dir="$root\emulators\SDS-TEKNOPARROT-P$n\UserProfiles"
  Need (!(Test-Path "$dir\sharedscreen.xml")) 'Unused profile archived'
  Need (Test-Path "$dir\keep.txt") 'Non-profile retained'
  Need (Test-Path "$dir\core.xml") 'Existing core profile retained'
  [xml]$xml=Get-Content "$dir\Sonic.xml" -Raw;Need ($xml.GameProfile.GamePath2 -eq $second) 'Secondary image preserved'
 }
 [xml]$sys=Get-Content "$es\es_systems_teknoparrot.cfg" -Raw
 Need ($sys.systemList.system.extension -eq '.sdsarcade .sdsnative') 'Both launcher extensions'
 $collection=Get-Content "$es\collections\custom-teknoparrot.cfg";Need ($collection.Count -eq 2) 'Core and native entries in collection'

 [xml]$games=Get-Content "$root\roms\teknoparrot-sds\gamelist.xml" -Raw
 Need (@($games.SelectNodes('/gameList/game[path="./Sonic.sdsnative"]')).Count -eq 1) 'Native metadata path includes the wrapper filename'
 Need (@($games.SelectNodes('/gameList/game[path="./core.sdsarcade"]')).Count -eq 1) 'Core metadata path includes the wrapper filename'

 $kept=$games.SelectSingleNode('/gameList/game[path="./core.sdsarcade"]')
 Need ($kept.SelectSingleNode('name').InnerText -eq 'My existing title' -and $kept.image -eq 'D:/ExistingArtwork/core.png' -and $kept.playcount -eq '9') 'Future installer preserves existing artwork, title and play history'
 & "$pkg\Setup.ps1" -Root $root -Fixture -Undo
 foreach($path in $before.Keys){Need ((Get-FileHash -LiteralPath $path).Hash -eq $before[$path]) "Exact rollback $path"}
 Need (!(Test-Path "$base\Native-LAN.json")) 'New manifest removed on rollback'
 Need (!(Test-Path "$root\roms\teknoparrot-sds\Sonic.sdsnative")) 'New wrapper removed on rollback'
 Write-Host 'Installer fixture passed: optional missing path, XML archive, private pad index, CHD preservation, frontend registration and byte-exact rollback.'
}finally{Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue}
