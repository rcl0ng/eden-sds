@echo off
setlocal
set "SDS_COLLECTOR_SELF=%~f0"
echo SDS Arcade Settings Collector - read only
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:SDS_COLLECTOR_SELF);$m='#'+' SDS-POWERSHELL-START';$p=$s.Substring($s.LastIndexOf($m)+$m.Length);& ([ScriptBlock]::Create($p))"
set "SDS_COLLECTOR_EXIT=%errorlevel%"
if not "%SDS_COLLECTOR_EXIT%"=="0" echo Collection stopped. Review the message above.
pause
exit /b %SDS_COLLECTOR_EXIT%
# SDS-POWERSHELL-START
param([string]$Root='D:\RetroBatLink',[string]$OutputDirectory='')
$ErrorActionPreference='Stop'
$Root=[IO.Path]::GetFullPath($Root).TrimEnd('\');$base=Join-Path $Root 'SunshineDualScreen'
if(!$OutputDirectory){$OutputDirectory=[Environment]::GetFolderPath('Desktop')}
if(!(Test-Path -LiteralPath $Root -PathType Container)){throw "SDS root not found: $Root. No installed files changed."}
if(!(Test-Path -LiteralPath $OutputDirectory -PathType Container)){throw "Output directory missing: $OutputDirectory"}
$stamp=Get-Date -Format yyyyMMdd-HHmmss-fff
$temp=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Arcade-Collect-'+[guid]::NewGuid().ToString('N'))
$zip=Join-Path $OutputDirectory "SDS-Arcade-Settings-$stamp.zip"
[void][IO.Directory]::CreateDirectory($temp)
$inventory=New-Object 'Collections.Generic.List[object]';$notes=New-Object 'Collections.Generic.List[string]';$profileRows=New-Object 'Collections.Generic.List[object]';$fields=New-Object 'Collections.Generic.List[object]';$seen=@{};$script:totalBytes=0
$secret='(?i)password|passwd|secret|token|api[ _-]?key|license[ _-]?key|auth[ _-]?(key|token)'
function Note([string]$Text){[void]$notes.Add($Text)}
function Write-Report([string]$Name,$Value){
 $path=Join-Path $temp $Name;[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path));$Value|Out-String -Width 300|Set-Content -LiteralPath $path -Encoding UTF8
}
function Read-SharedText([string]$Path){
 $share=[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
 $f=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,$share)
 try{$r=New-Object IO.StreamReader($f);try{return $r.ReadToEnd()}finally{$r.Dispose()}}finally{$f.Dispose()}
}
function Redact-Text([string]$Text){
 $lines=$Text -split '\r?\n'
 return (($lines|ForEach-Object {if($_ -match ('^\s*["'']?[^=:\r\n]*('+ $secret +')[^=:\r\n]*["'']?\s*[=:]')){($_ -replace '([=:]).*$', '$1 [REDACTED]')}else{$_}}) -join "`r`n")
}
function Capture([IO.FileInfo]$File,[switch]$Log,[switch]$Profile){
 try{
  if($seen.ContainsKey($File.FullName)){return};$seen[$File.FullName]=$true
  if($File.Attributes -band [IO.FileAttributes]::ReparsePoint){Note "Skipped reparse file $($File.FullName)";return}
  if($File.Name -match '(?i)^(auth|account|license|credentials|tokens?)([._-]|$)' -or $File.Extension -in '.key','.pem','.pfx'){return}
  if(!$Log -and $File.Length -gt 2MB){Note "Settings file over 2 MiB omitted: $($File.FullName)";return}
  $before=$File.LastWriteTimeUtc
  if($Log){$text=(Get-Content -LiteralPath $File.FullName -Tail 4000 -ErrorAction Stop) -join "`r`n";if($text.Length -gt 524288){$text=$text.Substring($text.Length-524288)}}else{$text=Read-SharedText $File.FullName}
  $validProfile=$false
  if($Profile){
   $doc=New-Object Xml.XmlDocument;$doc.XmlResolver=$null;$doc.LoadXml($text)
   if($doc.DocumentElement.Name -ne 'GameProfile'){Note "Skipped non-game XML $($File.FullName)";return}
   $validProfile=$true
   $name=if($doc.GameProfile.ProfileName){[string]$doc.GameProfile.ProfileName}else{$File.BaseName}
   $seat=if($File.FullName -match 'SDS-TEKNOPARROT-P([12])\\'){[int]$Matches[1]}else{0}
   $indexes=@($doc.SelectNodes('//XInputButton/XInputIndex')|ForEach-Object {$_.InnerText}|Sort-Object -Unique)
   [void]$profileRows.Add([pscustomobject]@{Seat=$seat;Profile=$name;File=$File.FullName;GamePath=[string]$doc.GameProfile.GamePath;EmulationProfile=[string]$doc.GameProfile.EmulationProfile;XInputIndices=($indexes -join ',');NonzeroIndex=(@($indexes|Where-Object {$_ -ne '0'}).Count -gt 0)})
   foreach($field in $doc.SelectNodes('//FieldInformation')){
    $label=[string]$field.FieldName;$value=[string]$field.FieldValue
    if($label -match $secret){$field.FieldValue='[REDACTED]';$value='[REDACTED]'}
    if($label -match '(?i)network|adapter|interface|cab|node|link|lan|port|ip|controller|xinput|display|resolution|wide|stretch|aspect'){
     [void]$fields.Add([pscustomobject]@{Seat=$seat;Profile=$name;Category=[string]$field.CategoryName;Setting=$label;Value=$value})
    }
   }
   foreach($node in $doc.SelectNodes('//*[not(*)]')){if($node.LocalName -match $secret){$node.InnerText='[REDACTED]'}}
   $text=$doc.OuterXml
  }elseif($File.Extension -eq '.xml'){
   try{$doc=New-Object Xml.XmlDocument;$doc.XmlResolver=$null;$doc.LoadXml($text);foreach($node in $doc.SelectNodes('//*[not(*)]')){if($node.LocalName -match $secret){$node.InnerText='[REDACTED]'}};$text=$doc.OuterXml}catch{$text=Redact-Text $text}
  }else{$text=Redact-Text $text}
  $relative=$File.FullName.Substring($Root.Length).TrimStart('\');$dest=Join-Path $temp ('files\'+$relative)
  [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
  $bytes=[Text.UTF8Encoding]::new($false).GetBytes($text)
  if($script:totalBytes+$bytes.Length -gt 40MB){Note "40 MiB collection budget reached; omitted $($File.FullName)";return}
  [IO.File]::WriteAllBytes($dest,$bytes);$script:totalBytes+=$bytes.Length
  $after=Get-Item -LiteralPath $File.FullName
  [void]$inventory.Add([pscustomobject]@{Source=$File.FullName;ArchivePath=('files\'+$relative);OriginalBytes=$File.Length;CapturedBytes=$bytes.Length;LastWriteUTC=$before.ToString('o');ChangedWhileReading=($before -ne $after.LastWriteTimeUtc);LogTail=[bool]$Log;GameProfile=$validProfile;OriginalSHA256=if(!$Log){(Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash}else{'log tail only'}})
 }catch{Note "Could not read $($File.FullName): $($_.Exception.Message)"}
}
function Walk([string]$Path,[int]$Depth,[string]$Mode='settings'){
 if(!(Test-Path -LiteralPath $Path -PathType Container)){return}
 try{
  foreach($entry in Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop){
   if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
   if($entry.PSIsContainer){
    if($Depth -gt 0 -and $entry.Name -notmatch '(?i)^(roms?|chds?|assets?|textures?|shaders?|cache|downloads?|Games|UserProfiles|screenshots?|nvram|saves?|save-backup|auth|accounts?)$'){Walk $entry.FullName ($Depth-1) $Mode}
   }elseif($entry.Extension -match '(?i)^\.(ini|cfg|conf|toml|json|xml)$'){
    if($Mode -ne 'logs'){Capture $entry}
   }elseif($entry.Extension -eq '.log' -or ($entry.Extension -eq '.txt' -and $entry.Name -match '(?i)log|debug|network|diagnostic|error|console')){Capture $entry -Log}
  }
 }catch{Note "Could not list ${Path}: $($_.Exception.Message)"}
}
try{
 Note "Read-only collection started local=$(Get-Date -Format o) UTC=$([datetime]::UtcNow.ToString('o'))"
 Note 'Only temporary/output files are written. No settings, processes, drivers, packet filters or network configuration are changed. No packet capture is started.'
 Note 'Logs/configs can include local paths, IP/MAC addresses and incidental private text; review before public sharing. Known credential fields are redacted; binary saves/ROMs/keys are excluded.'
 Write-Host 'Collecting current P1/P2 game XMLs, core settings and diagnostic logs...'
 foreach($seat in 1,2){
  $folder=Join-Path $Root "emulators\SDS-TEKNOPARROT-P$seat"
  if(!(Test-Path -LiteralPath $folder -PathType Container)){Note "Missing player folder: $folder";continue}
  $profiles=Join-Path $folder 'UserProfiles'
  if(Test-Path -LiteralPath $profiles){foreach($file in Get-ChildItem -LiteralPath $profiles -Filter *.xml -File){Capture $file -Profile}}
  Walk $folder 0
  foreach($name in 'TeknoModel1','TeknoModel2','TeknoVegas','TeknoZeus','TeknoVUnit','TeknoDenver','TeknoFlagstaff','OpenParrotWin32','OpenParrotWin64','Config','Configs','Settings','logs','Logs','log'){
   Walk (Join-Path $folder $name) 4
  }
  # Locate additional version-dependent Tekno core folders without traversing game assets.
  foreach($dir in Get-ChildItem -LiteralPath $folder -Directory){if($dir.Name -match '^Tekno' -and $dir.Name -ne 'TeknoParrotUi'){Walk $dir.FullName 3}}
  # Native-game writable text settings only. No game-content traversal or binary saves.
  $games=Join-Path $folder 'Games'
  if(Test-Path -LiteralPath $games){foreach($game in Get-ChildItem -LiteralPath $games -Directory){
   if($game.Name -notmatch '(?i)mkdx|ssasr|sonic|rush|manx|vonu|virtual'){continue}
   Walk $game.FullName 0
   foreach($sub in 'config','configs','settings','ini','logs','log'){Walk (Join-Path $game.FullName $sub) 3}
   foreach($sub in 'save','saves','nvram'){
    $path=Join-Path $game.FullName $sub
    if(Test-Path -LiteralPath $path){Write-Report "reports\P$seat-$($game.Name)-$sub-file-metadata.txt" (Get-ChildItem -LiteralPath $path -File -Recurse -ErrorAction SilentlyContinue|Select-Object -First 300 FullName,Length,LastWriteTimeUtc)}
   }
  }}
 }
 foreach($name in 'Native-LAN.json','TeknoParrot-SDS.json'){$path=Join-Path $base $name;if(Test-Path -LiteralPath $path){Capture (Get-Item -LiteralPath $path)}}
 foreach($name in 'launcher.log','sds.log','sunshine.log','startup.log','audio1.log','audio2.log','screens.txt','widescreen-status.txt'){
  foreach($path in @((Join-Path "$base\config" $name),(Join-Path $base $name))){if(Test-Path -LiteralPath $path -PathType Leaf){Capture (Get-Item -LiteralPath $path) -Log}}
 }
 $profileRows|Export-Csv "$temp\Profile-controller-summary.csv" -NoTypeInformation -Encoding UTF8
 $fields|Export-Csv "$temp\Profile-network-video-controller-fields.csv" -NoTypeInformation -Encoding UTF8
 $fields|Where-Object {$_.Profile -match '(?i)rush'}|Export-Csv "$temp\Rush-network-video-settings.csv" -NoTypeInformation -Encoding UTF8
 Write-Host 'Reading adapter/IP information and current game port ownership...'
 $all=@();try{$all=@(Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($Root+'\',[StringComparison]::OrdinalIgnoreCase)})
 Write-Report 'reports\SDS-processes.txt' ($all|Select-Object ProcessId,ParentProcessId,Name,ExecutablePath,CreationDate|Format-Table -AutoSize)}catch{Note "Process report: $($_.Exception.Message)"}
 $ids=@($all|ForEach-Object {[int]$_.ProcessId})
 try{Write-Report 'reports\Network-adapters.txt' (Get-NetAdapter -IncludeHidden|Select-Object Name,InterfaceDescription,ifIndex,Status,MacAddress,LinkSpeed|Format-Table -AutoSize)}catch{Note "Adapter report: $($_.Exception.Message)"}
 try{Write-Report 'reports\IPv4-addresses.txt' (Get-NetIPAddress -AddressFamily IPv4|Select-Object InterfaceAlias,InterfaceIndex,IPAddress,PrefixLength,AddressState|Format-Table -AutoSize)}catch{Note "IPv4 report: $($_.Exception.Message)"}
 try{Write-Report 'reports\IPv4-interface-metrics.txt' (Get-NetIPInterface -AddressFamily IPv4|Select-Object InterfaceAlias,InterfaceIndex,ConnectionState,Dhcp,InterfaceMetric,NlMtu|Format-Table -AutoSize)}catch{Note "Interface report: $($_.Exception.Message)"}
 try{Write-Report 'reports\IPv4-default-routes.txt' (Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0'|Select-Object InterfaceAlias,InterfaceIndex,NextHop,RouteMetric|Format-Table -AutoSize)}catch{Note "Route report: $($_.Exception.Message)"}
 try{Write-Report 'reports\Game-UDP-endpoints.txt' (Get-NetUDPEndpoint|Where-Object {$ids -contains [int]$_.OwningProcess -or ($_.LocalPort -ge 43000 -and $_.LocalPort -le 43020)}|Select-Object LocalAddress,LocalPort,OwningProcess|Format-Table -AutoSize)}catch{Note "UDP report: $($_.Exception.Message)"}
 try{Write-Report 'reports\Game-TCP-endpoints.txt' (Get-NetTCPConnection|Where-Object {$ids -contains [int]$_.OwningProcess}|Select-Object LocalAddress,LocalPort,RemoteAddress,RemotePort,State,OwningProcess|Format-Table -AutoSize)}catch{Note "TCP report: $($_.Exception.Message)"}
 $binaryInfo=New-Object 'Collections.Generic.List[object]'
 foreach($path in @("$base\SunshineDualScreen.exe","$base\Native-LAN\NativeSeat32.dll","$base\Native-LAN\NativeSeat64.dll","$base\Native-Scripts\Launch-TeknoParrot-Native.ps1")){
  if(Test-Path -LiteralPath $path){$f=Get-Item -LiteralPath $path;[void]$binaryInfo.Add([pscustomobject]@{Path=$path;Bytes=$f.Length;Version=$f.VersionInfo.FileVersion;SHA256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash})}
 }
 foreach($seat in 1,2){$folder=Join-Path $Root "emulators\SDS-TEKNOPARROT-P$seat";if(Test-Path -LiteralPath $folder){
  foreach($name in 'TeknoParrotUi.exe','TeknoModel2\TeknoModel2.exe','TeknoVegas\TeknoVegas.exe'){$path=Join-Path $folder $name;if(Test-Path -LiteralPath $path){$f=Get-Item $path;[void]$binaryInfo.Add([pscustomobject]@{Path=$path;Bytes=$f.Length;Version=$f.VersionInfo.FileVersion;SHA256=(Get-FileHash $path -Algorithm SHA256).Hash})}}
 }}
 $binaryInfo|Export-Csv "$temp\Installed-versions-and-hashes.csv" -NoTypeInformation -Encoding UTF8
 $inventory|Export-Csv "$temp\Collected-file-inventory.csv" -NoTypeInformation -Encoding UTF8
 Note "Collected $($profileRows.Count) game profiles; $($inventory.Count) text files; payload bytes=$script:totalBytes. Active files may change while games run; ChangedWhileReading flags are included."
 Note 'NonzeroIndex in the profile summary flags values to investigate; GUI controller numbering can differ. No correction is performed.'
 Note "Finished local=$(Get-Date -Format o) UTC=$([datetime]::UtcNow.ToString('o'))"
 [IO.File]::WriteAllLines("$temp\Collection-notes.txt",$notes,[Text.UTF8Encoding]::new($false))
 Compress-Archive -Path "$temp\*" -DestinationPath $zip -CompressionLevel Optimal
 Write-Host '';Write-Host "Saved: $zip";Write-Host "Collected $($profileRows.Count) profiles and $($inventory.Count) text files. No installed files changed. Upload this ZIP."
}finally{if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}}
