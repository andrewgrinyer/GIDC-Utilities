@echo off
rem GIDC nightly backup. Asks for administrator rights, then runs gidc-backup-restore.ps1
net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "Start-Process -FilePath \"%~f0\" -Verb RunAs"
  exit /b
)
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-backup-restore.ps1"
echo.
pause
