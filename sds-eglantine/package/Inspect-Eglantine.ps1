param([Parameter(Mandatory=$true)][string]$ExtractedDirectory)
$root = @(Get-ChildItem -LiteralPath $ExtractedDirectory -Filter 'eglantine.exe' -File -Recurse |
    Where-Object {Test-Path -LiteralPath (Join-Path $_.DirectoryName 'eden-cli.exe') -PathType Leaf})
if ($root.Count -ne 1) {throw 'The release must contain one folder with eglantine.exe and eden-cli.exe.'}
return $root[0].DirectoryName
