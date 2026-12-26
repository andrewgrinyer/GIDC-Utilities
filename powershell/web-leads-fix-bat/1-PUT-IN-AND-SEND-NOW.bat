@echo off
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-install-web-leads-sync.ps1" > "%~dp0web-leads-fix-result.txt" 2>&1
type "%~dp0web-leads-fix-result.txt"
echo.
echo Saved as web-leads-fix-result.txt in this folder.
pause
