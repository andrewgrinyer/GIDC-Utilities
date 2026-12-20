@echo off
cd /d "%~dp0"
echo GIDC Access front end code reader.
echo It works on a COPY of the front end with all code switched off. Nothing is changed.
echo This can take a few minutes. Access runs hidden in the background.
echo.
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0gidc-access-front-end-code.ps1"
echo.
echo Please send access-front-end-code.zip from this folder back in the chat.
pause
