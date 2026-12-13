@echo off
rem Computer Check-Up Kit: double-click to check this PC, before or after your work.
rem It changes no settings; it saves its findings in the Check-Ups folder on this stick.
setlocal
cd /d "%~dp0"
set "CHECKUP_SELF=%~f0"

net session >nul 2>&1
if not errorlevel 1 goto run

echo Asking for administrator permission so every check can run...
powershell -NoProfile -Command "Start-Process -FilePath $env:CHECKUP_SELF -Verb RunAs" >nul 2>&1
if errorlevel 1 goto noadmin
exit /b

:noadmin
echo Administrator permission was not given. Running with fewer checks.

:run
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0collect\Assess-Windows.ps1" %*
echo.
pause