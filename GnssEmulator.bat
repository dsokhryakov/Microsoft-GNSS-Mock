@echo off
setlocal

set "SCRIPT_DIR=%~dp0scripts"
set "PS_SCRIPT=%SCRIPT_DIR%\GnssEmulator.ps1"

if not exist "%PS_SCRIPT%" (
    echo GnssEmulator.ps1 not found at "%PS_SCRIPT%"
    pause
    exit /b 1
)

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting Administrator privileges...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell.exe -ArgumentList '-NoProfile -ExecutionPolicy Bypass -NoExit -File ""%PS_SCRIPT%""' -Verb RunAs"
    echo.
    echo Elevated window opened. You can close this window.
    pause
    exit /b 0
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -NoExit -File "%PS_SCRIPT%"
endlocal
