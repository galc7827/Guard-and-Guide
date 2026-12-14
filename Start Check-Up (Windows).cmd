@echo off
rem Computer Check-Up Kit: double-click to open the check-up window on this PC.
rem BEFORE and AFTER only read information; UPDATE changes only what you choose. Findings are
rem saved in the Check-Ups folder on this stick.
rem It asks Windows for administrator permission so every check can run (with No, it runs
rem with fewer checks). This black window closes by itself.
setlocal
set "CHECKUP_SCRIPT=%~dp0collect\Assess-Windows.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$a = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"' + $env:CHECKUP_SCRIPT + '\" -Start'; try { Start-Process -FilePath powershell.exe -ArgumentList $a -Verb RunAs -WindowStyle Hidden -ErrorAction Stop } catch { Start-Process -FilePath powershell.exe -ArgumentList $a -WindowStyle Hidden }"
