@echo off
REM Read only. Looks at the Factory Door Pro screen, changes nothing.
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp02-gidc-factory-door-screen-probe.ps1"
