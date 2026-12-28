@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Rollback.ps1"
if errorlevel 1 echo Stopped. Review the error above.
pause
