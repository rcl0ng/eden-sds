$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot;$root=Split-Path -Parent $base
$desktop=[Environment]::GetFolderPath('Desktop');$name='SDS-NativeLAN-'+(Get-Date -Format yyyyMMdd-HHmmss)
$temp=Join-Path ([IO.Path]::GetTempPath()) ($name+'-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temp)
try{
 foreach($f in 'launcher.log','sunshine.log','sds.log','audio1.log','audio2.log','p1.pid','p2.pid','p1.audio.pid','p2.audio.pid','p1.native.active','p2.native.active'){
  $path=Join-Path $base "config\$f";if(Test-Path -LiteralPath $path){Copy-Item -LiteralPath $path -Destination (Join-Path $temp $f)}
 }
 foreach($f in 'Native-LAN.json','Native-LAN-Staged.json'){if(Test-Path -LiteralPath "$base\$f"){Copy-Item -LiteralPath "$base\$f" -Destination $temp}}
 Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)}|Select-Object Name,ProcessId,ParentProcessId,ExecutablePath|Export-Csv "$temp\Owned-processes.csv" -NoTypeInformation
 Get-NetUDPEndpoint -ErrorAction SilentlyContinue|Select-Object LocalAddress,LocalPort,OwningProcess|Export-Csv "$temp\UDP.csv" -NoTypeInformation
 foreach($seat in 1,2){
  $folder="$root\emulators\SDS-TEKNOPARROT-P$seat\UserProfiles"
  $report=@()
  foreach($file in Get-ChildItem -LiteralPath $folder -Filter '*.xml'){
   [xml]$x=Get-Content -LiteralPath $file.FullName -Raw
   $report+=@{id=$file.BaseName;gamePath=[string]$x.GameProfile.GamePath;core=[string]$x.GameProfile.EmulatorType;indices=@($x.SelectNodes('//XInputButton/XInputIndex')|ForEach-Object InnerText|Sort-Object -Unique);network=@($x.SelectNodes('//FieldInformation[CategoryName="Network"]')|Where-Object {$_.FieldName -in @('Ip','Gateway','MachineID','Cab1IP','Cab2IP','Enable')}|ForEach-Object {@{field=[string]$_.FieldName;value=[string]$_.FieldValue}})}
  }
  ConvertTo-Json -InputObject @($report) -Depth 6|Set-Content "$temp\P$seat-profile-summary.json" -Encoding UTF8
 }
 $out=Join-Path $desktop ($name+'.zip');Compress-Archive -Path "$temp\*" -DestinationPath $out
 Write-Host "Diagnostic ZIP ready: $out"
}finally{Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}

