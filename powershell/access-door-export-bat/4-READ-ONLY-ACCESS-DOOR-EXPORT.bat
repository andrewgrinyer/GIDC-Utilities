@echo off
cd /d "%~dp0"
echo GIDC Access door lines export. READ ONLY: nothing in Access is changed.
echo.
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-access-door-export.ps1"
echo.
echo Send access-door-lines.csv and access-door-panels.csv from this folder back in the chat.
pause
