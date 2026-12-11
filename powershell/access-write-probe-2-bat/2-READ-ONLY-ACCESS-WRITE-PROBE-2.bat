@echo off
cd /d "%~dp0"
echo GIDC Access write probe 2. READ ONLY: nothing in Access is changed.
echo.
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-access-write-probe-2.ps1"
echo.
echo Nothing in Access was changed. The result is access-write-probe-2-result.txt in this folder.
echo Please send that file back in the chat.
pause
