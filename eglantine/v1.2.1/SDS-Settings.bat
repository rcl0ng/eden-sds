@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0SDS-Settings.ps1" %*
if errorlevel 1 pause
