@echo off
cd /d "%~dp0"
echo GIDC production board: one look at Access, shown here. NOTHING is sent.
echo.
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-production-board-sync.ps1" -WhatIf
echo.
echo Check the days and counts above against the paper schedules.
pause
