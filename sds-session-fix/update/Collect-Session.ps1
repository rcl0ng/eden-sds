$ErrorActionPreference='Stop';$base='D:\RetroBatLink\SunshineDualScreen';$config=Join-Path $base 'config';$name='SDS-SessionRouting-'+(Get-Date -Format yyyyMMdd-HHmmss);$temp=Join-Path ([IO.Path]::GetTempPath()) ($name+'-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($temp)
try{
 foreach($name in @('sds.log','sunshine.log','launcher.log','startup.log','audio1.log','audio2.log')){
  $file=Join-Path $config $name
  if(Test-Path -LiteralPath $file){Get-Content -LiteralPath $file -Tail 2500 -Encoding UTF8|Where-Object {$_ -notmatch '(?i)password|secret|token|authorization|private.key|certificate|uniqueid|rikey|pin='}|Set-Content (Join-Path $temp $name) -Encoding UTF8}
 }
 foreach($name in @('screens.txt','p1.online','p2.online','p1.pid','p2.pid','p1.audio.pid','p2.audio.pid','p1.native.active','p2.native.active')){if(Test-Path -LiteralPath "$config\$name"){Copy-Item -LiteralPath "$config\$name" -Destination $temp}}
 (Get-FileHash "$base\SunshineDualScreen.exe").Hash|Set-Content "$temp\Host-SHA256.txt"
 $out=Join-Path ([Environment]::GetFolderPath('Desktop')) ('SDS-SessionRouting-'+(Get-Date -Format yyyyMMdd-HHmmss)+'.zip')
 Compress-Archive -Path "$temp\*" -DestinationPath $out;Write-Host "Logs saved: $out"
}finally{Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}
