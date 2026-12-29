@echo off
setlocal
set "SDS_SEAT=%~1"
if not defined SDS_SEAT set /p "SDS_SEAT=Set up Eglantine for which seat (1 or 2)? "
if not "%SDS_SEAT%"=="1" if not "%SDS_SEAT%"=="2" exit /b 1
set "NX2=D:\RetroBatLink\emulators\SDS-NX2-P%SDS_SEAT%"
if not exist "%NX2%\eglantine.exe" (
  echo Install the SDS Eglantine update first.
  pause
  exit /b 1
)
pushd "%NX2%"
start "" "%NX2%\eglantine.exe"
popd
