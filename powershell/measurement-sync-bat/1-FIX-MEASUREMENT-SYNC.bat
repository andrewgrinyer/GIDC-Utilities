@echo off
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0fix-measurement-sync.ps1" > "%~dp0measurement-sync-fix-result.txt" 2>&1
start notepad "%~dp0measurement-sync-fix-result.txt"
echo Saved as measurement-sync-fix-result.txt in this folder. Send it to Claude.
pause
