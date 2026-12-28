# SDS-STABILITY3-GC - scoped widescreen profiles; LAN Edition retained unchanged.
param([Parameter(Mandatory=$true)][string]$Rom)
$ErrorActionPreference='Stop';$base=$PSScriptRoot;$root=Split-Path $base -Parent
. "$base\Native-Scripts\Native-Common.ps1"
$old="$base\Launch-gamecube.Before-Stability3.ps1"
$pending="$base\config\gc-widescreen.pending.json"
$code=0;$saved=@();$session=Join-Path $root ('SDS-backups\GC-Widescreen-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
function Restore-GCJournal {
 if(Test-Path -LiteralPath $pending){
  $entries=Get-Content -LiteralPath $pending -Raw|ConvertFrom-Json
  foreach($item in $entries){
   if($item.path -notmatch ('^'+[regex]::Escape($root)+'\\emulators\\SDS-GC-P[12]\\User\\')){throw 'GC recovery path outside player settings'}
   if($item.existed){Copy-Item -LiteralPath $item.backup -Destination $item.path -Force}else{Remove-Item -LiteralPath $item.path -Force -ErrorAction SilentlyContinue}
  }
  Remove-Item -LiteralPath $pending -Force
  Write-NativeLog 'GC interrupted session settings restored from disk journal'
 }
}
function Save-GCSetting([string]$Path,[string]$Text){
 $original=$null;$existed=Test-Path -LiteralPath $Path -PathType Leaf;if($existed){$original=[IO.File]::ReadAllBytes($Path)}
 [void][IO.Directory]::CreateDirectory($session);$backup=Join-Path $session ($script:saved.Count.ToString()+'.original.ini');if($existed){[IO.File]::WriteAllBytes($backup,$original)}
 $script:saved+=,[pscustomobject]@{path=$Path;bytes=$original;existed=$existed;backup=$backup}
 $script:saved|Select-Object path,existed,backup|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $pending -Encoding UTF8
 [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path));[IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))
}
function Section-Body([string]$Text,[string]$Name){$m=[regex]::Match($Text,'(?ms)^\['+[regex]::Escape($Name)+'\]\s*\r?\n(.*?)(?=^\[|\z)');if($m.Success){return $m.Groups[1].Value};return ''}
function Section-Set([string]$Text,[string]$Name,[string]$Body){$pattern='(?ms)^\['+[regex]::Escape($Name)+'\]\s*\r?\n.*?(?=^\[|\z)';$replacement="[$Name]`r`n$Body`r`n";if([regex]::IsMatch($Text,$pattern)){return [regex]::Replace($Text,$pattern,[Text.RegularExpressions.MatchEvaluator]{param($m)$replacement})};return $Text+"`r`n"+$replacement}
try{
 Restore-GCJournal
 if($Rom -eq 'SDS-RESTORE-ONLY'){exit 0}
 if(!(Test-Path -LiteralPath $old -PathType Leaf)){throw 'Missing original GameCube launcher backup'}
 if([IO.Path]::GetFileName($Rom) -match '(?i)LAN[ _-]*Edition'){Write-NativeLog 'GC LAN Edition: existing launcher, widescreen and settings retained'; & $old -Rom $Rom;exit $LASTEXITCODE}
 $file=[IO.File]::OpenRead($Rom)
 try{
  $header=New-Object byte[] 9;if($file.Read($header,0,9) -ne 9){throw 'Cannot read GameCube disc header'}
  if([Text.Encoding]::ASCII.GetString($header,0,4) -eq 'CISO'){if($header[8] -ne 1){throw 'Unsupported CISO first-block layout'};$file.Position=0x8000;[void]$file.Read($header,0,9)}
  $id=[Text.Encoding]::ASCII.GetString($header,0,6);$revision=$header[7]
 }finally{$file.Dispose()}
 $db=Get-Content "$base\Widescreen\GameCube.json" -Raw -Encoding UTF8|ConvertFrom-Json
 $patch=$db.$id
 if(!$patch){Write-NativeLog "GC no matching widescreen profile for $id; existing settings retained";& $old -Rom $Rom;exit $LASTEXITCODE}
 Write-NativeLog "GC widescreen selected ID=$id revision=$revision; source=$($patch.source); temporary settings for both players"
 foreach($seat in 1,2){
  $user="$root\emulators\SDS-GC-P$seat\User";$ini="$user\GameSettings\$id.ini";$text=if(Test-Path -LiteralPath $ini){[IO.File]::ReadAllText($ini)}else{''}
  $gecko=Section-Body $text 'Gecko';$gecko=$gecko.TrimEnd()+"`r`n`$SDS 16:9 Widescreen`r`n"+($patch.code -join "`r`n")
  $text=Section-Set $text 'Gecko' $gecko
  $enabled=Section-Body $text 'Gecko_Enabled';$enabled=($enabled -split '\r?\n'|Where-Object {$_ -and $_ -notmatch '(?i)wide|16:9'}) -join "`r`n"
  $text=Section-Set $text 'Gecko_Enabled' ($enabled+"`r`n`$SDS 16:9 Widescreen")
  $text=Set-IniValues $text 'Video_Settings' @{AspectRatio='1';wideScreenHack='False'}
  Save-GCSetting $ini $text
  $dolphin="$user\Config\Dolphin.ini";$text=if(Test-Path -LiteralPath $dolphin){[IO.File]::ReadAllText($dolphin)}else{''}
  Save-GCSetting $dolphin (Set-IniValues $text 'Core' @{EnableCheats='True'})
 }
 & $old -Rom $Rom;$code=$LASTEXITCODE
}catch{Write-NativeLog "GC widescreen launcher error: $($_.Exception.Message)";$code=1}
finally{
 $restoreIndex=0
 foreach($item in $saved){
  [void][IO.Directory]::CreateDirectory($session)
  if(Test-Path -LiteralPath $item.path){Copy-Item -LiteralPath $item.path -Destination (Join-Path $session ($restoreIndex.ToString()+'.runtime.ini'))}
  $restoreIndex++
  if($item.existed){[IO.File]::WriteAllBytes($item.path,$item.bytes)}else{Remove-Item -LiteralPath $item.path -Force -ErrorAction SilentlyContinue}
 }
 if($saved.Count){Remove-Item -LiteralPath $pending -Force -ErrorAction SilentlyContinue;Write-NativeLog "GC temporary widescreen settings restored; runtime copies kept in $session"}
}
exit $code
