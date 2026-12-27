param([switch]$Undo)
$ErrorActionPreference='Stop'
$root='D:\RetroBatLink';$base="$root\SunshineDualScreen"
$backup=Join-Path "$root\SDS-backups" ('Eden-SDS-NativeRoom-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
if($Undo){
 $latest=Get-ChildItem "$root\SDS-backups" -Directory -Filter 'Eden-SDS-NativeRoom-*' | Where-Object {Test-Path "$($_.FullName)\manifest.xml"} | Sort-Object LastWriteTime -Descending | Select-Object -First 1
 if(!$latest){throw 'No Eden SDS rollback snapshot found.'}
 $backup=$latest.FullName
}
$manifest="$backup\manifest.xml"
if(Get-Process SunshineDualScreen,eden,emulationstation -ErrorAction SilentlyContinue){throw 'Exit SDS, Eden and RetroBat before installation.'}
function Restore{
 foreach($r in @(Import-Clixml $manifest)){
  if($r.exists){Copy-Item -LiteralPath "$backup\$($r.id).bak" -Destination $r.path -Force}
  else{Remove-Item -LiteralPath $r.path -Force -ErrorAction SilentlyContinue}
 }
 Move-Item $backup ($backup+'-restored-'+[guid]::NewGuid().ToString('N'))
}
if($Undo){Restore;return}
if(Test-Path $backup){throw 'Update already installed. Undo before reapplying.'}
if(!(Test-Path "$PSScriptRoot\eden\sds-local-room-build.txt")){throw 'Compiled SDS Eden payload required.'}
$baseline="$root\SDS-backups\Eden-AutoRoom-1\Pair.ps1"
if(!(Test-Path $baseline)){throw 'Requires the verified launcher backup from Eden AutoRoom 1.'}
$pair=[IO.File]::ReadAllText($baseline)
$old=@'
'switch'{'-f -g '+$q}
'@
$new=@'
'switch'{
   $role=if($n -eq 1){'--sds-host'}else{'--sds-join'}
   '-f '+$role+' -g '+$q
  }
'@
$waitAnchor="   }else{Start-Sleep -Milliseconds 850}"
$waitNew=@'
   }elseif($System -eq 'switch'){
    $ready=$false
    for($wait=0;$wait -lt 100;$wait++){
     if($p.HasExited){throw 'P1 Eden exited before room readiness'}
     if(Get-NetUDPEndpoint -LocalPort 24872 -OwningProcess $p.Id -ErrorAction SilentlyContinue){$ready=$true;break}
     Start-Sleep -Milliseconds 200
    }
    if(!$ready){throw 'P1 Eden local room readiness timed out'}
    Log-Pair 'P1 local room ready. Starting Connie.'
   }else{Start-Sleep -Milliseconds 850}
'@
if(!$pair.Contains($old) -or !$pair.Contains($waitAnchor)){throw 'Unrecognized pre-AutoRoom launcher. No files changed.'}
$pair=$pair.Replace($old,$new).Replace($waitAnchor,$waitNew)
$errors=$null
[void][Management.Automation.Language.Parser]::ParseInput($pair,[ref]$null,[ref]$errors)
if($errors){throw ($errors -join '; ')}
$destinations=@()
foreach($n in 1,2){
 $dir="$root\emulators\SDS-SWITCH-P$n"
 if(!(Test-Path "$dir\eden.exe")){throw "Missing portable Eden $dir"}
 foreach($file in @(Get-ChildItem "$PSScriptRoot\eden" -File -Recurse)){
  $rel=$file.FullName.Substring(("$PSScriptRoot\eden").Length).TrimStart('\')
  $destinations+=[pscustomobject]@{source=$file.FullName;path="$dir\$rel"}
 }
}
$files=@("$base\Pair.ps1")+@($destinations.path)
[void][IO.Directory]::CreateDirectory($backup)
$rows=@(for($i=0;$i -lt $files.Count;$i++){
 $p=$files[$i];$exists=Test-Path -LiteralPath $p -PathType Leaf
 if($exists){
  Copy-Item -LiteralPath $p -Destination "$backup\$i.bak"
  if((Get-FileHash $p).Hash -ne (Get-FileHash "$backup\$i.bak").Hash){throw "Backup failed $p"}
 }
 [pscustomobject]@{id=$i;path=$p;exists=$exists}
})
$rows|Export-Clixml $manifest
try{
 foreach($file in $destinations){
  [void][IO.Directory]::CreateDirectory((Split-Path $file.path -Parent))
  Copy-Item -LiteralPath $file.source -Destination $file.path -Force
  if((Get-FileHash $file.source).Hash -ne (Get-FileHash $file.path).Hash){throw "Copy failed $($file.path)"}
 }
 [IO.File]::WriteAllText("$base\Pair.ps1",$pair,[Text.UTF8Encoding]::new($false))
}catch{Restore;throw}
Write-Host 'Installed P1 native local room and Connie join. Start through your usual SDS shortcut.'
