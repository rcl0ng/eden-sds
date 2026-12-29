$ErrorActionPreference='Stop'
function Assert-Closed([string]$Root){
 $prefix=[IO.Path]::GetFullPath($Root).TrimEnd('\')+'\'
 $busy=@(Get-CimInstance Win32_Process|Where-Object {$_.ExecutablePath -and $_.ExecutablePath.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.Name -match '(?i)^(SunshineDualScreen|emulationstation|retrobat|TeknoParrotUi|TeknoModel\d+|TeknoV.*|TeknoZeus|TeknoVegas|flycast|xenia_canary_netplay|pcsx2-qt|duckstation-qt|rpcs3|Dolphin|PPSSPPWindows64|Gearboy|Gearsystem|Gearlynx|SDS-NativeRunner)\.exe$'})
 if($busy.Count){throw ('Exit SDS, RetroBat and the SDS games first. Still running: '+(($busy|ForEach-Object {"$($_.Name) PID $($_.ProcessId)"}) -join ', '))}
 $gameLock=Join-Path $Root 'SunshineDualScreen\config\game.lock'
 if(Test-Path -LiteralPath $gameLock){$h=[IO.File]::Open($gameLock,'Open','ReadWrite','None');$h.Dispose()}
}
function Get-Hash([string]$Path){return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
function Add-Change($List,[string]$Relative,[byte[]]$Bytes){
 if([IO.Path]::IsPathRooted($Relative) -or $Relative -match '(^|[\\/])\.\.([\\/]|$)'){throw 'Unsafe update path'}
 if(@($List|Where-Object {$_.relative -ieq $Relative}).Count){throw "Duplicate update target $Relative"}
 [void]$List.Add([pscustomobject]@{relative=$Relative;bytes=$Bytes})
}
function Text-Bytes([string]$Text){return [Text.UTF8Encoding]::new($false).GetBytes($Text)}
function Commit-Changes([string]$Root,$Changes){
 $backup=Join-Path $Root ('SDS-backups\OutRunElf2-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
 [void][IO.Directory]::CreateDirectory($backup)
 $records=New-Object 'Collections.Generic.List[object]'
 foreach($change in $Changes){
  $target=Join-Path $Root $change.relative;$saved=Join-Path $backup ('original\'+$change.relative);$stage=Join-Path $backup ('staged\'+$change.relative)
  [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($stage));[IO.File]::WriteAllBytes($stage,$change.bytes)
  $existed=Test-Path -LiteralPath $target -PathType Leaf;$before=$null
  if($existed){[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($saved));Copy-Item -LiteralPath $target -Destination $saved;$before=Get-Hash $target;if((Get-Hash $saved) -ne $before){throw "Backup verification failed: $target"}}
  [void]$records.Add([pscustomobject]@{relative=$change.relative;existed=[bool]$existed;before=$before;after=(Get-Hash $stage)})
 }
 $receipt=[pscustomobject]@{version='OutRunElf2';root=[IO.Path]::GetFullPath($Root);created=(Get-Date -Format s);state='prepared';files=@($records.ToArray())}
 $receipt|ConvertTo-Json -Depth 6|Set-Content -LiteralPath "$backup\rollback.json" -Encoding UTF8
 $applied=New-Object 'Collections.Generic.List[object]'
 try{
  foreach($row in $records){
   $target=Join-Path $Root $row.relative
   if($row.existed){if((Get-Hash $target) -ne $row.before){throw "File changed during update: $target"}}elseif(Test-Path -LiteralPath $target){throw "Target appeared during update: $target"}
   [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target));[void]$applied.Add($row)
   Copy-Item -LiteralPath (Join-Path $backup ('staged\'+$row.relative)) -Destination $target -Force
   if((Get-Hash $target) -ne $row.after){throw "Installed file verification failed: $target"}
  }
  $receipt.state='installed';$receipt|ConvertTo-Json -Depth 6|Set-Content -LiteralPath "$backup\rollback.json" -Encoding UTF8
 }catch{
  foreach($row in $applied){$target=Join-Path $Root $row.relative;if($row.existed){Copy-Item -LiteralPath (Join-Path $backup ('original\'+$row.relative)) -Destination $target -Force}else{Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue}}
  throw
 }
 [IO.File]::WriteAllText("$PSScriptRoot\Last-Backup.txt",$backup,[Text.UTF8Encoding]::new($false))
 return $backup
}
