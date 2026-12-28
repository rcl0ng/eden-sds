param([Parameter(Mandatory=$true)][string]$Rom)
$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot
if([IO.Path]::GetExtension($Rom) -ieq '.sdsnative'){
 & "$PSScriptRoot\Launch-TeknoParrot-Native.ps1" -Rom $Rom
}else{
 & "$base\Launch-teknoparrot.ps1" -Rom $Rom
}
exit $LASTEXITCODE

