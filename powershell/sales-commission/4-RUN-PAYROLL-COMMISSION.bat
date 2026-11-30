@echo off
rem Pulls payroll commissions for the dates you pick. Read only.
set PS64=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe
set PS32=%SystemRoot%\SysWOW64\WindowsPowerShell\v1.0\powershell.exe
"%PS64%" -ExecutionPolicy Bypass -NoProfile -STA -File "%~dp03-gidc-payroll-commission.ps1"
if %ERRORLEVEL%==3 if exist "%PS32%" (
  "%PS32%" -ExecutionPolicy Bypass -NoProfile -STA -File "%~dp03-gidc-payroll-commission.ps1"
)
echo.
echo The spreadsheet is in C:\GIDC\sales-commission\output
pause
