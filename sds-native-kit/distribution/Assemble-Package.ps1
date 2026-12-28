param([Parameter(Mandatory=$true)][string]$HostDirectory,[Parameter(Mandatory=$true)][string]$HelperDirectory,[Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$OutputDirectory=[IO.Path]::GetFullPath($OutputDirectory)
if($OutputDirectory.StartsWith($PSScriptRoot.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Output must be outside the distribution source folder'}
if((Test-Path -LiteralPath $OutputDirectory) -and @(Get-ChildItem -LiteralPath $OutputDirectory -Force).Count){throw 'Choose an empty output directory'}
$inputs=Get-Content "$PSScriptRoot\release-inputs.json" -Raw|ConvertFrom-Json
foreach($p in $inputs.binary_sha256.PSObject.Properties){
 $source=if($p.Name -eq 'SunshineDualScreen.exe'){Join-Path $HostDirectory $p.Name}else{Join-Path $HelperDirectory ([IO.Path]::GetFileName($p.Name))}
 if(!(Test-Path -LiteralPath $source) -or (Get-FileHash -LiteralPath $source).Hash -ne $p.Value){throw "Pinned binary mismatch: $($p.Name)"}
}
[void][IO.Directory]::CreateDirectory($OutputDirectory)
Copy-Item -Path "$PSScriptRoot\*" -Destination $OutputDirectory -Recurse
Remove-Item -LiteralPath "$OutputDirectory\Assemble-Package.ps1" -Force
foreach($p in $inputs.binary_sha256.PSObject.Properties){
 $source=if($p.Name -eq 'SunshineDualScreen.exe'){Join-Path $HostDirectory $p.Name}else{Join-Path $HelperDirectory ([IO.Path]::GetFileName($p.Name))}
 $target=Join-Path "$OutputDirectory\payload" $p.Name
 [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target));Copy-Item -LiteralPath $source -Destination $target
}
$archive=Join-Path $OutputDirectory 'SDS-Audio3-Source.zip'
$stream=[IO.File]::Create($archive)
try{foreach($part in Get-ChildItem "$repo\sds-host-kit\source\part-*"|Sort-Object Name){$inputFile=[IO.File]::OpenRead($part.FullName);try{$inputFile.CopyTo($stream)}finally{$inputFile.Dispose()}}}finally{$stream.Dispose()}
if((Get-FileHash $archive).Hash -ne (Get-Content "$repo\sds-host-kit\source.sha256" -Raw).Trim()){throw 'Host source archive digest mismatch'}
Compress-Archive -LiteralPath "$repo\sds-native-kit" -DestinationPath "$OutputDirectory\Native-LAN-Source.zip"
$hashes=@{}
foreach($file in Get-ChildItem $OutputDirectory -Recurse -File){$hashes[$file.FullName.Substring($OutputDirectory.Length+1)]=(Get-FileHash -LiteralPath $file.FullName).Hash}
$hashes|ConvertTo-Json|Set-Content "$OutputDirectory\payload\hashes.json" -Encoding UTF8
Write-Host "Assembled verified experimental update: $OutputDirectory"
