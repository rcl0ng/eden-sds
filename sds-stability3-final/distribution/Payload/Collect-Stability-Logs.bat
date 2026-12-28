@echo off
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Collect-Stability-Logs.ps1"
if errorlevel 1 echo Collection stopped. Read the error above.
pause
