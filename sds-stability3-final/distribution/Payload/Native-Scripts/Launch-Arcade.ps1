param([Parameter(Mandatory=$true)][string]$Rom)
& "$PSScriptRoot\Launch-TeknoParrot-Native.ps1" -Rom $Rom
exit $LASTEXITCODE
