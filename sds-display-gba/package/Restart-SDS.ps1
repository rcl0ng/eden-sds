param([Parameter(Mandatory=$true)][int]$PreviousHostId)
$ErrorActionPreference='Stop'
$base=$PSScriptRoot
$log="$base\config\startup.log"
function Note([string]$message){Add-Content -LiteralPath $log -Value "$(Get-Date -Format o) Restart $message" -Encoding UTF8}
try {
    $previous=Get-Process -Id $PreviousHostId -ErrorAction SilentlyContinue
    if($previous){
        if($previous.Path -ne "$base\SunshineDualScreen.exe"){throw 'The selected process is not this SDS host.'}
        if(!$previous.WaitForExit(25000)){throw 'The previous SDS host did not exit within 25 seconds.'}
    }
    $start="$base\Start-with-Logging.bat"
    if(!(Test-Path -LiteralPath $start -PathType Leaf)){throw "Missing $start"}
    Start-Sleep -Seconds 4
    $running=Get-Process SunshineDualScreen -ErrorAction SilentlyContinue | Where-Object Path -eq "$base\SunshineDualScreen.exe"
    if(!$running){
        Note 'Starting the installed quiet launcher.'
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName=$env:ComSpec
        $info.Arguments='/d /c ""'+$start+'""'
        $info.WorkingDirectory=$base
        $info.UseShellExecute=$false
        $info.CreateNoWindow=$true
        [void][Diagnostics.Process]::Start($info)
    }
}catch{Note "ERROR $($_.Exception.Message)";exit 1}
