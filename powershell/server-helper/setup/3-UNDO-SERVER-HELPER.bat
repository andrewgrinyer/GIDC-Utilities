@echo off
rem GIDC server helper: takes it all back off. Double click. Asks for administrator rights itself.
net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp04-undo-server-helper.ps1"
echo.
pause
