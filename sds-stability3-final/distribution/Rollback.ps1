param([string]$Backup='')
. "$PSScriptRoot\Update-Common.ps1"
if(!$Backup){$Backup=[IO.File]::ReadAllText("$PSScriptRoot\Last-Backup.txt").Trim()}
$receipt=Get-Content -LiteralPath "$Backup\rollback.json" -Raw|ConvertFrom-Json
if($receipt.version -ne 'Stability3' -or $receipt.state -ne 'installed'){throw 'Not an installed Arcade XML rollback receipt'}
$Root=[string]$receipt.root;Assert-Closed $Root
foreach($row in $receipt.files){
 $target=Join-Path $Root $row.relative
 if(!(Test-Path -LiteralPath $target -PathType Leaf) -or ((Get-Hash $target) -ne $row.after -and $row.relative -notmatch '(?i)\.(xml|cfg|ini|toml)$')){throw "File changed since this update: $target. No files restored; inspect before rolling back a later change."}
 if($row.existed -and (Get-Hash (Join-Path $Backup ('original\'+$row.relative))) -ne $row.before){throw 'Rollback backup failed integrity check'}
}
$pending="$Root\SunshineDualScreen\config\gc-widescreen.pending.json"
if(Test-Path -LiteralPath $pending){& "$Root\SunshineDualScreen\Launch-gamecube.ps1" -Rom 'SDS-RESTORE-ONLY';if($LASTEXITCODE){throw 'Interrupted GC settings recovery failed; rollback stopped'}}
foreach($row in $receipt.files){
 $target=Join-Path $Root $row.relative
 $current=Join-Path $Backup ('before-rollback\'+$row.relative);[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($current));Copy-Item -LiteralPath $target -Destination $current -Force
 if((Get-Hash $current) -ne (Get-Hash $target)){throw 'Before-rollback backup failed'}
 if($row.existed){Copy-Item -LiteralPath (Join-Path $Backup ('original\'+$row.relative)) -Destination $target -Force;if((Get-Hash $target) -ne $row.before){throw "Restore verification failed: $target"}}
 else{Remove-Item -LiteralPath $target -Force}
}
$receipt.state='rolled-back';$receipt|ConvertTo-Json -Depth 6|Set-Content -LiteralPath "$Backup\rollback.json" -Encoding UTF8
Write-Host 'Verified rollback complete. Start SDS normally.'
