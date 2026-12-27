$ErrorActionPreference='Stop'
$root='D:\RetroBatLink'
$stamp=(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)
$stage=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Xemu-Diagnostic-'+$stamp)
[void][IO.Directory]::CreateDirectory($stage)
function Note($text){Add-Content "$stage\warnings.txt" $text;Write-Host $text}
function Copy-SharedTail([string]$source,[string]$destination){
 try{
  $stream=[IO.File]::Open($source,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  try{
   $length=$stream.Length;$limit=2MB;$start=[Math]::Max(0,$length-$limit)
   [void]$stream.Seek($start,[IO.SeekOrigin]::Begin)
   $buffer=New-Object byte[] ([int]($length-$start))
   $read=0
   while($read -lt $buffer.Length){$count=$stream.Read($buffer,$read,$buffer.Length-$read);if(!$count){break};$read+=$count}
   $text=[Text.Encoding]::UTF8.GetString($buffer,0,$read)
   $header="Source: $source`r`nModified: $([IO.File]::GetLastWriteTime($source).ToString('o'))`r`nOriginal bytes: $length; captured from offset: $start`r`n---`r`n"
   [IO.File]::WriteAllText($destination,$header+$text,[Text.UTF8Encoding]::new($false))
  }finally{$stream.Dispose()}
 }catch{Note "CHECK: Could not collect $source -- $($_.Exception.Message)"}
}
foreach($n in 1,2){
 $dir="$root\emulators\SDS-XBOX-P$n"
 foreach($name in 'sds-net.log','xemu.log','xemu.toml'){
  if(Test-Path "$dir\$name"){Copy-SharedTail "$dir\$name" "$stage\P$n-$name.txt"}
 }
}
Get-CimInstance Win32_Process -Filter "Name = 'xemu.exe'"|Select-Object ProcessId,ExecutablePath,CommandLine,CreationDate|ConvertTo-Json -Depth 4|Set-Content "$stage\processes.json"
Get-NetUDPEndpoint|Where-Object LocalPort -in 9361,9362,29361,29362|Select-Object LocalAddress,LocalPort,OwningProcess|Export-Csv "$stage\udp-owners.csv" -NoTypeInformation
foreach($name in 'launcher.log','sds.log'){
 $path="$root\SunshineDualScreen\config\$name"
 if(Test-Path $path){Copy-SharedTail $path "$stage\$name.txt"}
}
$zip=Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) ('SDS-Xemu-Diagnostic-'+$stamp+'.zip')
Compress-Archive "$stage\*" $zip
Remove-Item $stage -Recurse -Force
Write-Host "Upload this ZIP: $zip"
