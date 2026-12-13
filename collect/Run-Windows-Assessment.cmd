@echo off
rem Computer Check-Up Kit - double-click to run the Windows assessment.
rem It only reads information; it does not change anything on the PC.
setlocal
cd /d "%~dp0"

net session >nul 2>&1
if not errorlevel 1 goto run

echo Asking for administrator permission so every check can run...
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs" >nul 2>&1
if errorlevel 1 (
  echo Administrator permission was not given. Running with fewer checks.
  goto run
)
exit /b

:run
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Assess-Windows.ps1" %*
echo.
pause
