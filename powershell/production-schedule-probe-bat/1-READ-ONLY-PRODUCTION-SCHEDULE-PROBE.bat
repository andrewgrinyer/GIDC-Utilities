@echo off
cd /d "%~dp0"
echo GIDC production schedule probe. READ ONLY: nothing in Access is changed.
echo.
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-production-schedule-probe.ps1"
echo.
echo If it says DAO is not available, close this and double click 2-TRY-32-BIT.bat instead.
echo Send production-schedule-probe.txt from this folder back in the chat.
pause
