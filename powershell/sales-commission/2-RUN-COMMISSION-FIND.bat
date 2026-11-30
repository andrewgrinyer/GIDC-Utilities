@echo off
rem Finds how Access builds the sales commission summary. Read only.
set PS64=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe
set PS32=%SystemRoot%\SysWOW64\WindowsPowerShell\v1.0\powershell.exe
"%PS64%" -ExecutionPolicy Bypass -NoProfile -File "%~dp01-gidc-commission-find.ps1" -OutFile "%~dp0gidc-commission-find-result.txt"
if %ERRORLEVEL%==3 if exist "%PS32%" (
  echo.
  echo Trying again with 32 bit PowerShell to match Office...
  "%PS32%" -ExecutionPolicy Bypass -NoProfile -File "%~dp01-gidc-commission-find.ps1" -OutFile "%~dp0gidc-commission-find-result.txt"
)
echo.
echo Saved as gidc-commission-find-result.txt in this folder. Send that file back.
pause
