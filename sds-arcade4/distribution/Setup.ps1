param([string]$Root='D:\RetroBatLink')
. "$PSScriptRoot\Update-Common.ps1"
$Root=[IO.Path]::GetFullPath($Root);$base=Join-Path $Root 'SunshineDualScreen'
Assert-Closed $Root
$hostFile=Join-Path $base 'SunshineDualScreen.exe'
if((Get-Hash $hostFile) -ne 'A102AD483A9B800C2631944F16738FCD854B12B0A9B3F83FD90DD70D99325707'){throw 'This update needs the installed Stability3 host. No files changed.'}
$baseline=Get-Content "$PSScriptRoot\Baseline-Hashes.json" -Raw|ConvertFrom-Json
$hashes=Get-Content "$PSScriptRoot\Payload-Hashes.json" -Raw|ConvertFrom-Json
foreach($row in $hashes){if((Get-Hash (Join-Path $PSScriptRoot $row.path)) -ne $row.sha256){throw "Damaged payload: $($row.path)"}}
foreach($row in $baseline){
 $target=Join-Path $base $row.path;$after=Join-Path "$PSScriptRoot\Payload" $row.path
 if(!(Test-Path -LiteralPath $target -PathType Leaf) -or (Get-Hash $target) -notin @($row.sha256,(Get-Hash $after))){throw "Installed file differs from verified Stability3 or this update: $target. No files changed."}
}
$changes=New-Object 'Collections.Generic.List[object]'
foreach($f in Get-ChildItem "$PSScriptRoot\Payload" -File -Recurse){$rel=$f.FullName.Substring((Join-Path $PSScriptRoot 'Payload').Length).TrimStart('\');Add-Change $changes ('SunshineDualScreen\'+$rel) ([IO.File]::ReadAllBytes($f.FullName))}
$backup=Commit-Changes $Root $changes
Write-Host "Installed Arcade4: bounded launch handoff, native-game audio target, passive network/pad diagnostics and stall collector. Verified rollback: $backup"
Write-Host 'Existing host, SF Rush core audio, Xenia isolation, Flycast, HDMI duplication, Resume, profiles and copies retained.'
Write-Host 'Start SDS normally; test native MKDX or Sonic. During a stall run Capture-Arcade-Stall.bat in this package or the installed SDS folder.'
