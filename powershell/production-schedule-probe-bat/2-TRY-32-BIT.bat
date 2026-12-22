@echo off
cd /d "%~dp0"
echo GIDC production schedule probe, 32 bit PowerShell. READ ONLY.
echo.
C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-production-schedule-probe.ps1"
echo.
echo Send production-schedule-probe.txt from this folder back in the chat.
pause
