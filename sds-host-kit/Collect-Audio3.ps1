$ErrorActionPreference='Stop'
$base='D:\RetroBatLink\SunshineDualScreen';$root=Split-Path $base -Parent
$stamp=Get-Date -Format yyyyMMdd-HHmmss
$out=Join-Path ([Environment]::GetFolderPath('Desktop')) ("SDS-Audio3-$stamp-"+[guid]::NewGuid().ToString('N').Substring(0,4))
[void][IO.Directory]::CreateDirectory($out)
foreach($n in 'audio1.log','audio2.log','audio.ready','p1.pid','p2.pid','screens.txt','launcher.log','sunshine.log','sds.log'){
 $p="$base\config\$n";if(Test-Path -LiteralPath $p){Copy-Item -LiteralPath $p -Destination "$out\$n" -Force -ErrorAction SilentlyContinue}
}
foreach($folder in 'GB','GG','LYNX') {foreach($n in 1,2){
 $dir="$root\emulators\SDS-$folder-P$n";$dest="$out\$folder-P$n";[void][IO.Directory]::CreateDirectory($dest)
 foreach($f in @('config.ini','sds-input.log')){if(Test-Path "$dir\$f"){Copy-Item "$dir\$f" $dest -ErrorAction SilentlyContinue}}
 Get-ChildItem $dir -Filter 'sds-*.log' -File -ErrorAction SilentlyContinue|Sort-Object LastWriteTime -Descending|Select-Object -First 4|Copy-Item -Destination $dest -ErrorAction SilentlyContinue
}}
Get-CimInstance Win32_Process|Where-Object {$_.Name -in 'SunshineDualScreen.exe','Gearboy.exe','Gearlynx.exe','Gearsystem.exe','TeknoParrotUi.exe','TeknoModel1.exe','TeknoModel2.exe','TeknoVUnit.exe','TeknoZeus.exe','TeknoVegas.exe'}|Select-Object Name,ProcessId,ParentProcessId,ExecutablePath,CommandLine|ConvertTo-Json -Depth 4|Set-Content "$out\processes.json" -Encoding UTF8
foreach($p in @("$base\SunshineDualScreen.exe","$base\Launch-Handheld.ps1","$base\Launch-teknoparrot.ps1")){if(Test-Path $p){Get-FileHash -LiteralPath $p|Format-List|Out-String|Add-Content "$out\hashes.txt"}}
try{. "$base\Common.ps1";Read-Playback|Select-Object Name,Adapter,Id,Status|ConvertTo-Json -Depth 3|Set-Content "$out\playback.json" -Encoding UTF8}catch{$_|Out-String|Set-Content "$out\playback-error.txt"}
$es="$root\emulationstation\.emulationstation"
foreach($p in @("$es\es_systems_teknoparrot.cfg","$es\collections\custom-teknoparrot.cfg")){if(Test-Path $p){Copy-Item -LiteralPath $p -Destination $out}}
Compress-Archive -LiteralPath @(Get-ChildItem -LiteralPath $out|ForEach-Object FullName) -DestinationPath "$out.zip"
Write-Host "Upload $out.zip"
