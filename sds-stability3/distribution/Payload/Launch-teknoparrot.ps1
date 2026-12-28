param([Parameter(Mandatory=$true)][string]$Rom)
& "$PSScriptRoot\Native-Scripts\Launch-Arcade.ps1" -Rom $Rom
exit $LASTEXITCODE
