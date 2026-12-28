param([string]$Kit)
$ErrorActionPreference='Stop';$Kit=(Resolve-Path $Kit).Path
$work=Join-Path ([IO.Path]::GetTempPath()) ('SDS-SessionUpdate-'+[guid]::NewGuid().ToString('N'));$root=Join-Path $work 'RetroBatLink';$base=Join-Path $root 'SunshineDualScreen';$pkg=Join-Path $work 'package'
function Put($p,$s){[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p));[IO.File]::WriteAllText($p,$s)}
try{
 Put "$base\SunshineDualScreen.exe" 'old verified host';Put "$base\Common.ps1" 'existing';Put "$base\config\apps.json" 'existing app and Resume settings'
 Put "$root\roms\teknoparrot-sds\gamelist.xml" '<gameList><game><path>./SSASR.sdsnative</path><image>preserve.png</image></game></gameList>'
 $kept=(Get-FileHash "$root\roms\teknoparrot-sds\gamelist.xml").Hash;$apps=(Get-FileHash "$base\config\apps.json").Hash
 [void][IO.Directory]::CreateDirectory($pkg);Copy-Item "$Kit\update\Setup.ps1" $pkg
 Put "$pkg\payload\SunshineDualScreen.exe" 'new verified host'
 Put "$pkg\payload\accepted-hosts.txt" (Get-FileHash "$base\SunshineDualScreen.exe").Hash
 Put "$pkg\payload\hashes.json" (@{'payload\SunshineDualScreen.exe'=(Get-FileHash "$pkg\payload\SunshineDualScreen.exe").Hash}|ConvertTo-Json)
 $old=(Get-FileHash "$base\SunshineDualScreen.exe").Hash
 & "$pkg\Setup.ps1" -Root $root -Fixture
 if((Get-FileHash "$base\SunshineDualScreen.exe").Hash -ne (Get-FileHash "$pkg\payload\SunshineDualScreen.exe").Hash){throw 'Updated host not installed'}
 if((Get-FileHash "$base\config\apps.json").Hash -ne $apps -or (Get-FileHash "$root\roms\teknoparrot-sds\gamelist.xml").Hash -ne $kept){throw 'Existing app/metadata changed'}
 & "$pkg\Setup.ps1" -Root $root -Fixture -Undo
 if((Get-FileHash "$base\SunshineDualScreen.exe").Hash -ne $old){throw 'Rollback did not restore original host'}
 Put "$base\SunshineDualScreen.exe" 'unknown host'
 $rejected=$false;try{& "$pkg\Setup.ps1" -Root $root -Fixture}catch{$rejected=$true}
 if(!$rejected -or (Get-Content "$base\SunshineDualScreen.exe" -Raw) -ne 'unknown host'){throw 'Unknown host guard failed'}
 Write-Host 'Session update fixture passed: verified host replacement, exact rollback, unknown-host rejection, app/metadata retained.'
}finally{Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue}
