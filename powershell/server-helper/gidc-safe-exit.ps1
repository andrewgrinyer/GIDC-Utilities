# =====================================================================
#  GIDC  :  run an Access sync and end it cleanly
#
#  Since 6 Dec 2026 the Access engine (ACE OLEDB, Office Click to Run)
#  often crashes PowerShell while it shuts down, AFTER the sync has done
#  its work and sent its data (MSVCP140.dll / mso98win32client.dll,
#  exit code -1073741819 = 0xC0000005). The job then shows as failed and
#  the alert emails go out even though nothing was wrong.
#
#  This runs the sync inside this PowerShell, keeps its own exit code, and
#  then ends the process at once, skipping the Access engine's shut down
#  where the crash happens. Same trick as Leave in gidc-measurement-sync.ps1
#  (20 Dec), done here once so the syncs themselves need no change.
#
#    powershell.exe -File C:\GIDC\jobs\gidc-safe-exit.ps1 -GidcScript C:\GIDC\gidc-web-leads-sync.ps1 [its own arguments]
#
#  A real failure (the sync ends with exit 1, or throws) still ends with 1.
# =====================================================================
# A plain param block (no [Parameter]) on purpose: every argument the wrapper
# does not know, such as -LeadSwitch 2026-08-01, lands in $args for the sync.
param([string] $GidcScript)
$Script = $GidcScript
$Rest = @($args)

function Quote([string] $s) {
  if ($s -match '^-[A-Za-z][A-Za-z0-9]*:?$') { return $s }   # a parameter name
  return "'" + ($s -replace "'", "''") + "'"
}

$code = 1
if (-not $Script) {
  Write-Host "Say which sync to run: -GidcScript <path>" -ForegroundColor Red
} elseif (-not (Test-Path -LiteralPath $Script)) {
  Write-Host "Cannot find $Script" -ForegroundColor Red
} else {
  $line = "& " + (Quote $Script)
  foreach ($r in @($Rest)) { if ($null -ne $r -and $r -ne '') { $line += " " + (Quote $r) } }
  $global:LASTEXITCODE = 0
  try {
    & ([scriptblock]::Create($line))
    $code = if ($LASTEXITCODE -is [int]) { [int]$LASTEXITCODE } else { 0 }
  } catch {
    Write-Host ("FAILED: " + $_.Exception.Message) -ForegroundColor Red
    $code = 1
  }
}

# typed into an open PowerShell window: end the script, never the window
if ([Environment]::CommandLine -notmatch '-File') { exit $code }
try {
  [Console]::Out.Flush(); [Console]::Error.Flush()
  $me = [System.Diagnostics.Process]::GetCurrentProcess()
  $native = [System.Diagnostics.Process].Assembly.GetType('Microsoft.Win32.NativeMethods')
  $end = $native.GetMethod('TerminateProcess', [System.Reflection.BindingFlags]'Static,Public,NonPublic')
  [void]$end.Invoke($null, @($me.SafeHandle, $code))
} catch { }
exit $code
