function Write-NativeLog([string]$Message){
 $line="$(Get-Date -Format s) NativeLAN $Message"+[Environment]::NewLine
 try{[IO.File]::AppendAllText("$PSScriptRoot\..\config\launcher.log",$line,[Text.UTF8Encoding]::new($false))}catch{}
}
function Get-NativeGameRoot([string]$Path){
 $full=[IO.Path]::GetFullPath($Path);$dir=[IO.Path]::GetDirectoryName($full)
 while($dir -and ([IO.Path]::GetPathRoot($dir).TrimEnd('\') -ne $dir.TrimEnd('\'))){
  if([IO.Path]::GetExtension($dir) -ieq '.game'){return $dir}
  $dir=[IO.Path]::GetDirectoryName($dir)
 }
 throw "Native game path must be inside an extracted .game folder: $Path"
}
function Assert-NativeOwnedPath([string]$Path,[string]$Parent){
 $a=[IO.Path]::GetFullPath($Path);$b=[IO.Path]::GetFullPath($Parent).TrimEnd('\')+'\'
 if(!$a.StartsWith($b,[StringComparison]::OrdinalIgnoreCase)){throw "Path is outside the player folder: $Path"}
}
function Copy-NativeGame([string]$Source,[string]$Destination){
 $marker=Join-Path $Destination '.sds-clone.json'
 if(Test-Path -LiteralPath $marker){
  $record=Get-Content -LiteralPath $marker -Raw|ConvertFrom-Json
  if($record.source -ne $Source){throw "Game copy source changed: $Destination. Keep it for saves and inspect before replacing."}
  return
 }
 $files=@(Get-ChildItem -LiteralPath $Source -Recurse -File -Force -ErrorAction Stop)
 if(@($files|Where-Object {$_.Attributes -band [IO.FileAttributes]::ReparsePoint}).Count){throw 'Game source contains file links. Inspect it before creating independent copies.'}
 [long]$bytes=($files|Measure-Object Length -Sum).Sum
 $volume=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Destination))
 if($volume.AvailableFreeSpace -lt ($bytes+1GB)){throw "Not enough free disk space for the separate native game folder ($([math]::Round($bytes/1GB,1)) GB): $Destination"}
 [void][IO.Directory]::CreateDirectory($Destination)
 $copyLog=Join-Path $Destination 'SDS-Copy.log'
 Write-NativeLog "Preparing independent game copy $Source -> $Destination; bytes=$bytes; this may take several minutes. Progress: $copyLog"
 $args='"'+$Source+'" "'+$Destination+'" /E /XJ /COPY:DAT /DCOPY:DA /R:1 /W:1 /NP /LOG:"'+$copyLog+'"'
 $info=New-Object Diagnostics.ProcessStartInfo
 $info.FileName="$env:SystemRoot\System32\robocopy.exe";$info.Arguments=$args;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
 $copy=[Diagnostics.Process]::Start($info)
 while(!$copy.WaitForExit(5000)){Write-NativeLog "Copying $Destination; see SDS-Copy.log"}
 if($copy.ExitCode -ge 8){throw "Game folder copy failed ($($copy.ExitCode)); see $copyLog. Partial copy kept for retry."}
 foreach($file in $files){
  $relative=$file.FullName.Substring($Source.TrimEnd('\').Length).TrimStart('\');$target=Join-Path $Destination $relative
  if(!(Test-Path -LiteralPath $target -PathType Leaf) -or (Get-Item -LiteralPath $target).Length -ne $file.Length){throw "Copy length verification failed: $target"}
 }
 @{source=$Source;created=(Get-Date -Format s);files=$files.Count;bytes=$bytes}|ConvertTo-Json|Set-Content -LiteralPath $marker -Encoding UTF8
 Write-NativeLog "Independent copy ready $Destination; files=$($files.Count)"
}



function Get-ArcadeEntryRecord($Rows,[string]$Id){
 $found=@();foreach($row in $Rows){if([string]$row.id -ceq $Id){$found+=,$row}}
 if($found.Count -ne 1){throw "Expected one arcade manifest record for $Id; found $($found.Count)"}
 return $found[0]
}
function Set-ArcadeProfilePath([xml]$Document,[string]$Executable){
 if([string]::IsNullOrWhiteSpace($Executable)){throw 'Empty arcade executable path'}
 [string]$value=[IO.Path]::GetFullPath($Executable)
 $node=$Document.SelectSingleNode('/GameProfile/GamePath')
 if(!$node){throw 'Profile is missing /GameProfile/GamePath'}
 $node.InnerText=$value
}

# Supported XML fields only. Windowed rendering plus SDS borderless placement
# fills each seat monitor without two exclusive-fullscreen games fighting focus.
function Set-ArcadeFullscreen([xml]$Document){
 foreach($field in $Document.SelectNodes('/GameProfile/ConfigValues/FieldInformation')){
  $name=$field.SelectSingleNode('FieldName').InnerText -replace '[ _-]',''
  $value=$field.SelectSingleNode('FieldValue');if(!$value){continue}
  if($name -in 'Windowed','WindowedMode','BorderlessFullscreen','BorderlessWindow','Borderless'){$value.InnerText='1'}
  if($name -eq 'DisplayMode'){
   $choices=@($field.SelectNodes('FieldOptions/string')|ForEach-Object {$_.InnerText})
   $selected=@($choices|Where-Object {$_ -match '(?i)borderless'})
   if(!$selected.Count){$selected=@($choices|Where-Object {$_ -match '(?i)^windowed$'})}
   if($selected.Count){$value.InnerText=[string]$selected[0]}
  }
 }
}
function Set-IniValues([string]$Text,[string]$Section,$Values){
 $lines=New-Object 'Collections.Generic.List[string]'
 foreach($line in ($Text -split '\r?\n')){[void]$lines.Add($line)}
 $start=-1;$end=$lines.Count
 for($i=0;$i -lt $lines.Count;$i++){
  if($lines[$i] -match '^\s*\[([^]]+)\]\s*$'){
   if($start -ge 0){$end=$i;break}
   if($Matches[1] -ieq $Section){$start=$i}
  }
 }
 if($start -lt 0){[void]$lines.Add('');[void]$lines.Add("[$Section]");$start=$lines.Count-1;$end=$lines.Count}
 foreach($key in $Values.Keys){
  for($i=$end-1;$i -gt $start;$i--){if($lines[$i] -match ('^\s*'+[regex]::Escape($key)+'\s*=')){$lines.RemoveAt($i);$end--}}
  $lines.Insert($end,"$key = $($Values[$key])");$end++
 }
 return $lines -join "`r`n"
}
function Set-FlycastSeatConfig([string]$Path){
 if(!(Test-Path -LiteralPath $Path -PathType Leaf)){throw "Missing portable Flycast config: $Path"}
 $text=[IO.File]::ReadAllText($Path)
 $settings=@{DisableXInput='no';RawInput='no';device1='0';device2='10';device3='10';device4='10';maple_sdl_keyboard='-1';maple_sdl_mouse='-1'}
 # The input-only helper exposes one XInput pad, so a fresh SDL process has ID 0.
 foreach($i in 0..31){$settings["maple_sdl_joystick_$i"]='-1'}
 $settings['maple_sdl_joystick_0']='0'
 # Disable stale saved device assignments; do not change VMU or BBA settings.
 foreach($m in [regex]::Matches($text,'(?m)^\s*(maple_[^=\r\n]+)\s*=')){$settings[$m.Groups[1].Value.Trim()]='-1'}
 $settings['maple_sdl_joystick_0']='0'
 $text=Set-IniValues $text 'input' $settings
 $text=Set-IniValues $text 'window' @{fullscreen='no';maximized='no'}
 [IO.File]::WriteAllText($Path,$text,[Text.UTF8Encoding]::new($false))
}
