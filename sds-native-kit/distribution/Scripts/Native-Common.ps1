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

