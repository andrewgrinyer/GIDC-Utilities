@echo off
rem GIDC server helper: double click. It asks Windows for administrator rights itself.
net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp02-install-server-helper.ps1"
echo.
pause
