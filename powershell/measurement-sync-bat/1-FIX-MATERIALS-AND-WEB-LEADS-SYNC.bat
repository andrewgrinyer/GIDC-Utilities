@echo off
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0fix-materials-web-leads-sync.ps1" > "%~dp0materials-web-leads-fix-result.txt" 2>&1
start notepad "%~dp0materials-web-leads-fix-result.txt"
echo Saved as materials-web-leads-fix-result.txt in this folder. Send it to Claude.
pause
