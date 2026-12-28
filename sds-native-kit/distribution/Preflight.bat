@echo off
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "D:\RetroBatLink\SunshineDualScreen\Native-Scripts\Preflight-Native.ps1"
if errorlevel 1 echo Stopped. Review the error above.
pause
