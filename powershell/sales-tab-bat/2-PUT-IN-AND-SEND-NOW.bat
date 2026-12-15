@echo off
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-install-web-leads-sync.ps1" > "%~dp0sales-tab-send-result.txt" 2>&1
type "%~dp0sales-tab-send-result.txt"
echo.
echo Saved as sales-tab-send-result.txt in this folder.
pause
