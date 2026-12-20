@echo off
cd /d "%~dp0"
rem Needs administrator rights to make the server task. Asks for them if it does not have them.
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Asking Windows for administrator rights...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
echo GIDC production board: setting up the task that keeps it running on this server.
echo It will ask which account to run as. Press Enter for the one shown, then type its password.
echo.
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-schedule-production-board-sync.ps1"
echo.
pause
