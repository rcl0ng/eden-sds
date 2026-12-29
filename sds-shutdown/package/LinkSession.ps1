$ErrorActionPreference='Stop'
$base=$PSScriptRoot
$root=Split-Path $base -Parent
$log="$base\config\launcher.log"
function Note([string]$message){Add-Content -LiteralPath $log -Value "$(Get-Date -Format o) LinkSession $message" -Encoding UTF8}
$server=Get-Process SunshineDualScreen -ErrorAction SilentlyContinue | Where-Object Path -eq "$base\SunshineDualScreen.exe" | Select-Object -First 1
if(!$server){throw 'Expected an SDS host for this Link session.'}
$mutex=[Threading.Mutex]::new($false,'Local\SDS-LinkSession-023')
try {
    try{if(!$mutex.WaitOne(0)){exit 0}}catch [Threading.AbandonedMutexException]{}
    $frontend=Get-Process emulationstation -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -and $_.Path.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)
    }
    if(!$frontend){
        try {
            . "$base\Common.ps1"
            Initialize-Windows
            $wait=[Diagnostics.Stopwatch]::StartNew()
            while($wait.ElapsedMilliseconds -lt 5000 -and !$server.HasExited -and
                  !(Test-Path -LiteralPath "$base\config\p1.online")){
                Start-Sleep -Milliseconds 100
            }
            if($server.HasExited){exit 0}
            $seats=@(Get-Seats)
            $monitorIndex=$null
            $routesFile="$base\config\screens.txt"
            if(Test-Path -LiteralPath $routesFile -PathType Leaf){
                $routes=@(Get-Content -LiteralPath $routesFile)
                if($routes.Count){
                    Add-Type -AssemblyName System.Windows.Forms
                    $all=[Windows.Forms.Screen]::AllScreens
                    $ordered=@($all | Where-Object Primary)+@($all | Where-Object { !$_.Primary })
                    for($i=0;$i -lt $ordered.Count;$i++){
                        if($ordered[$i].DeviceName -eq $routes[0]){$monitorIndex=$i;break}
                    }
                }
            }
            $ini=Join-Path $root 'retrobat.ini'
            if($seats.Count -gt 0 -and (Test-Path -LiteralPath $ini -PathType Leaf)){
                $r=$seats[0]
                $reader=[IO.StreamReader]::new($ini,$true)
                try{$text=$reader.ReadToEnd();$encoding=$reader.CurrentEncoding}finally{$reader.Dispose()}
                $section=[regex]::Match($text,'(?ms)^\[EmulationStation\][^\S\r\n]*\r?\n(?<body>.*?)(?=^\[|\z)')
                if($section.Success){
                    $body=$section.Groups['body']
                    $updated=$body.Value
                    $settings=[ordered]@{
                        Fullscreen='0'; FullscreenBorderless='0'; ForceFullscreenRes='0'
                        WindowXSize=[string]$r.Width; WindowYSize=[string]$r.Height
                    }
                    if($null -ne $monitorIndex){$settings['MonitorIndex']=[string]$monitorIndex}
                    foreach($setting in $settings.GetEnumerator()){
                        $key='(?im)^'+$setting.Key+'[ \t]*=[^\r\n]*'
                        $line=$setting.Key+'='+$setting.Value
                        if($updated -match $key){$updated=[regex]::Replace($updated,$key,$line)}
                        else{$updated=$updated.TrimEnd("`r","`n")+"`r`n"+$line+"`r`n"}
                    }
                    if($updated -cne $body.Value){
                        $temp=$ini+'.'+[guid]::NewGuid().ToString('N')
                        [IO.File]::WriteAllText($temp,$text.Substring(0,$body.Index)+$updated+$text.Substring($body.Index+$body.Length),$encoding)
                        try{[IO.File]::Replace($temp,$ini,$temp+'.bak')}
                        finally{Remove-Item -LiteralPath $temp,($temp+'.bak') -Force -ErrorAction SilentlyContinue}
                    }
                    Note "Frontend start dimensions $($r.Width)x$($r.Height), monitor index=$monitorIndex, windowed"
                }
            }
        }catch{Note "Could not set startup dimensions: $($_.Exception.Message)"}
        $env:SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS='1'
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName="$root\retrobat.exe"
        $info.WorkingDirectory=$root
        $info.UseShellExecute=$false
        $info.CreateNoWindow=$true
        $p=[Diagnostics.Process]::Start($info)
        Note "Started RetroBat PID=$($p.Id); no automatic relaunch after exit."
    }
    # Sunshine owns this command for the lifetime of the app. A frontend quit
    # leaves the session on its virtual desktop until Moonlight ends the app.
    $server.WaitForExit()
    Note 'SDS host exited.'
}catch{Note "ERROR $($_.Exception.Message)";exit 1}
finally{try{$mutex.ReleaseMutex()}catch{};$mutex.Dispose();$server.Dispose()}
