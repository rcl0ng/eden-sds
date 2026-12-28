param([string]$Root='D:\RetroBatLink')
. "$PSScriptRoot\Update-Common.ps1"
. "$PSScriptRoot\Payload\Native-Scripts\Arcade-ProfileRules.ps1"
. "$PSScriptRoot\Payload\Native-Scripts\Rush-NetworkCheck.ps1"
$Root=[IO.Path]::GetFullPath($Root);$base=Join-Path $Root 'SunshineDualScreen'
Assert-Closed $Root
if((Get-Hash "$base\SunshineDualScreen.exe") -notin @('A102AD483A9B800C2631944F16738FCD854B12B0A9B3F83FD90DD70D99325707',(Get-Hash "$PSScriptRoot\Payload\SunshineDualScreen.exe"))){throw 'This update requires the installed Stability3 host with Arcade5, or this host for reinstall. No files changed.'}
$hashes=Get-Content "$PSScriptRoot\Payload-Hashes.json" -Raw|ConvertFrom-Json
foreach($row in $hashes){if((Get-Hash (Join-Path $PSScriptRoot $row.path)) -ne $row.sha256){throw "Damaged payload: $($row.path)"}}
$baseline=Get-Content "$PSScriptRoot\Baseline-Hashes.json" -Raw|ConvertFrom-Json
foreach($row in $baseline){$target=Join-Path $base $row.path;$after=Join-Path "$PSScriptRoot\Payload" $row.path;if(!(Test-Path -LiteralPath $target -PathType Leaf) -or (Get-Hash $target) -notin @($row.sha256,(Get-Hash $after))){throw "Installed helper/launcher is not the verified Arcade5 or this update: $target. No files changed."}}
$changes=New-Object 'Collections.Generic.List[object]'
foreach($f in Get-ChildItem "$PSScriptRoot\Payload" -Recurse -File){$rel=$f.FullName.Substring((Join-Path $PSScriptRoot 'Payload').Length).TrimStart('\');Add-Change $changes ('SunshineDualScreen\'+$rel) ([IO.File]::ReadAllBytes($f.FullName))}
$candidate=Get-RushAdapterCandidate;$probe=@();$report=New-Object 'Collections.Generic.List[string]'
[void]$report.Add("Rush network check $(Get-Date -Format o). Windows network configuration is not changed.")
if($candidate){[void]$report.Add("Active physical adapter candidate: $($candidate.Alias) IPv4=$($candidate.IP) index=$($candidate.Index) metric=$($candidate.Metric)")}
foreach($seat in 1,2){
 Write-Host "Checking P$seat TeknoVegas interface list (no game launch)..."
 $folder="$Root\emulators\SDS-TEKNOPARROT-P$seat"
 $r=Invoke-RushInterfaceProbe "$folder\TeknoVegas\TeknoVegas.exe" $folder;$probe+=,$r
 [void]$report.Add("P$seat --list-network-interfaces:`r`n$($r.Text)")
}
$selected=Select-RushIPv4 $(if($candidate){$candidate.IP}else{''}) $probe[0] $probe[1]
if($selected){[void]$report.Add("Selected explicit Rush interface $selected, confirmed in both core interface lists.")}
else{[void]$report.Add('No common candidate verified by both cores. Existing Rush interface settings retained; inspect this report. No guessed adapter or synthetic interface is written.')}
$native=Get-Content "$base\Native-LAN.json" -Raw|ConvertFrom-Json;$core=Get-Content "$base\TeknoParrot-SDS.json" -Raw|ConvertFrom-Json
$ids=@(@($native)+@($core)|ForEach-Object {[string]$_.id});if($ids.Count -ne 35 -or @($ids|Sort-Object -Unique).Count -ne 35){throw 'Expected the existing 35 distinct SDS arcade entries. No files changed.'}
$count=0;$audit=New-Object 'Collections.Generic.List[object]'
foreach($id in $ids){
 if($id -notmatch '^[a-zA-Z0-9_-]+$'){throw 'Invalid arcade ID'}
 foreach($seat in 1,2){
  $relative="emulators\SDS-TEKNOPARROT-P$seat\UserProfiles\$id.xml";$path=Join-Path $Root $relative
  [xml]$doc=Get-Content -LiteralPath $path -Raw -Encoding UTF8
  $result=Repair-ArcadeProfile $doc
  $policy=Get-ArcadeAspectPolicy $doc
  [void]$audit.Add([pscustomobject]@{Seat=$seat;Profile=$id;Core=$policy.Core;Options=$policy.Options;DesiredStretch=$policy.Stretch;Reason=$policy.Reason;RuntimePatchVerified=$policy.RuntimePatchVerified})
  if($id -match '(?i)^(sf2049|sf2049se|sf2049te|sfrush|sfrushrk)$'){
   $setting=$doc.SelectSingleNode("/GameProfile/ConfigValues/FieldInformation[FieldName='Network Interface']/FieldValue")
   if($setting -and $selected){$setting.InnerText=$selected}
   $cab=$doc.SelectSingleNode("/GameProfile/ConfigValues/FieldInformation[FieldName='Cabinet Id']/FieldValue")
   $port=$doc.SelectSingleNode("/GameProfile/ConfigValues/FieldInformation[FieldName='Network Port']/FieldValue")
   [void]$report.Add("$id P$seat Cabinet=$($cab.InnerText) Port=$($port.InnerText) Interface=$($setting.InnerText)")
  }
  $mem=New-Object IO.MemoryStream;$doc.Save($mem);Add-Change $changes $relative ($mem.ToArray());$mem.Dispose();$count++
  Write-Host "$id P${seat}: $result"
 }
}
[void]$report.Add('Cabinet IDs, matching pair ports, distinct saves and working widescreen options retained. An adapter check is not proof of linked gameplay.')
Add-Change $changes 'SunshineDualScreen\config\Rush-NetworkCheck.txt' (Text-Bytes ($report -join "`r`n"))
Add-Change $changes 'SunshineDualScreen\config\Arcade-Aspect-Audit.csv' (Text-Bytes (($audit|ConvertTo-Csv -NoTypeInformation) -join "`r`n"))
$backup=Commit-Changes $Root $changes
Write-Host "Installed Arcade6: $count normalized profiles; 1080p custom dimensions; per-core aspect policy; coordinated 1080p host; widescreen/audio retained. Verified rollback: $backup"
Write-Host 'Aspect audit: SunshineDualScreen\config\Arcade-Aspect-Audit.csv'
Write-Host 'Rush report: SunshineDualScreen\config\Rush-NetworkCheck.txt'
Write-Host 'Start SDS normally. Test P2 coin on Manx TT/Virtual-On, then Rush link and correct proportions. Export Live Logs afterward.'
