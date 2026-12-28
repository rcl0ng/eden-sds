param([Parameter(Mandatory=$true)][string]$Rom)
& "$PSScriptRoot\Native-Scripts\Launch-TeknoParrot-Native.ps1" -Rom $Rom -Kind xenia
exit $LASTEXITCODE
