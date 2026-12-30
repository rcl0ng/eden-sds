@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" -Rollback %*
set "result=%errorlevel%"
echo.
pause
exit /b %result%
