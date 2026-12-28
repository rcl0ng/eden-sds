param([string]$InstallerDirectory=$PSScriptRoot)
$ErrorActionPreference='Stop'
$InstallerDirectory=[IO.Path]::GetFullPath($InstallerDirectory)
$setup=Join-Path $InstallerDirectory 'Setup.ps1';$manifest=Join-Path $InstallerDirectory 'payload\hashes.json'
if(!(Test-Path -LiteralPath $setup -PathType Leaf) -or !(Test-Path -LiteralPath $manifest -PathType Leaf)){throw 'Extract these fix files into the Test1a installer folder beside Install.bat, then run Apply-Daytona-Fix.bat.'}
$hashes=Get-Content -LiteralPath $manifest -Raw -Encoding UTF8|ConvertFrom-Json
$property=$hashes.PSObject.Properties['Setup.ps1']
if(!$property -or $property.Value -ne (Get-FileHash -LiteralPath $setup).Hash){throw 'Setup.ps1 differs from its installer checksum. No files changed. Use a fresh extraction of Test1a.'}
$text=[IO.File]::ReadAllText($setup)
$old='if($game.id -eq ''Daytona3NSE'' -and !(Test-Path -LiteralPath $source -PathType Leaf)){'
$new='if($game.id -eq ''Daytona3NSE'' -and ([string]::IsNullOrWhiteSpace($source) -or !(Test-Path -LiteralPath $source -PathType Leaf))){'
$oldGeneral='if(!$source -or !(Test-Path -LiteralPath $source -PathType Leaf))'
$newGeneral='if([string]::IsNullOrWhiteSpace($source) -or !(Test-Path -LiteralPath $source -PathType Leaf))'
if($text.Contains($new) -and $text.Contains($newGeneral)){Write-Host 'Daytona empty-path fix is already applied. Run Install.bat.';return}
if(([regex]::Matches($text,[regex]::Escape($old))).Count -ne 1 -or ([regex]::Matches($text,[regex]::Escape($oldGeneral))).Count -ne 1){throw 'This installer does not match the expected Test1a path checks. No files changed.'}
$updated=$text.Replace($old,$new).Replace($oldGeneral,$newGeneral)
$t=$null;$e=$null;[void][Management.Automation.Language.Parser]::ParseInput($updated,[ref]$t,[ref]$e)
if($e.Count){throw 'Patch syntax validation failed. No files changed.'}
$backup=Join-Path $InstallerDirectory ('SDS-InstallerFix-backups\Daytona-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
[void][IO.Directory]::CreateDirectory($backup)
Copy-Item -LiteralPath $setup -Destination "$backup\Setup.ps1"
Copy-Item -LiteralPath $manifest -Destination "$backup\hashes.json"
if((Get-FileHash "$backup\Setup.ps1").Hash -ne (Get-FileHash $setup).Hash -or (Get-FileHash "$backup\hashes.json").Hash -ne (Get-FileHash $manifest).Hash){throw 'Installer backup verification failed. No installer files changed.'}
try{
 [IO.File]::WriteAllText($setup,$updated,[Text.UTF8Encoding]::new($true))
 $property.Value=(Get-FileHash -LiteralPath $setup).Hash
 $json=$hashes|ConvertTo-Json -Depth 8
 [IO.File]::WriteAllText($manifest,$json,[Text.UTF8Encoding]::new($true))
 $check=Get-Content -LiteralPath $manifest -Raw -Encoding UTF8|ConvertFrom-Json
 if($check.'Setup.ps1' -ne (Get-FileHash -LiteralPath $setup).Hash){throw 'Updated installer checksum verification failed'}
 Write-Host 'Fixed the empty Daytona path checks and updated the installer checksum.'
 Write-Host "Installer-file backup: $backup"
 Write-Host 'Run Install.bat again. The fix changed only this extracted installer, not your installed SDS or emulator files.'
}catch{Copy-Item -LiteralPath "$backup\Setup.ps1" -Destination $setup -Force;Copy-Item -LiteralPath "$backup\hashes.json" -Destination $manifest -Force;throw}
