@echo off
cd /d "%~dp0"
echo GIDC production board: reads Access once and sends it, in this window, so any problem shows here.
echo.
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-production-board-sync.ps1" -Once
echo.
pause
