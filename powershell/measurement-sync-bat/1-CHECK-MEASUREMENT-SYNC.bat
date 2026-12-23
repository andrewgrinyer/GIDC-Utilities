@echo off
cd /d "%~dp0"
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0check-measurement-sync.ps1" > "%~dp0measurement-sync-check-result.txt" 2>&1
start notepad "%~dp0measurement-sync-check-result.txt"
echo Saved as measurement-sync-check-result.txt in this folder. Send Claude a photo of it.
pause
