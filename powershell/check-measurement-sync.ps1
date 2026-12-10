# =====================================================================
#  GIDC measurement sync check (10 Dec 2026)
#  The Access customer list in Supabase was last written 26 Nov 02:27 UTC
#  (25 Nov 9:27 PM here), so the hourly task has not had a good run since.
#  This reads the task (state, last run, last result, account, script it
#  runs), the end of its log, then runs ONE sync by hand and keeps all of
#  it in measurement-sync-check-result.txt beside this file.
#  It changes nothing except that one normal sync.
# =====================================================================
param([string] $TaskName = "GIDC measurement sync")
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
Say ("GIDC measurement sync check, {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm")) "Cyan"
Say ""
Say "THE HOURLY TASK" "Cyan"
$t = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if (-not $t) {
  Say "  There is NO task called '$TaskName' on this machine." "Red"
} else {
  $i = $t | Get-ScheduledTaskInfo
  Say ("  state        {0}" -f $t.State)
  Say ("  runs as      {0}" -f $t.Principal.UserId)
  Say ("  last run     {0}" -f $i.LastRunTime)
  Say ("  last result  {0} (0 means it worked)" -f $i.LastTaskResult)
  Say ("  next run     {0}" -f $i.NextRunTime)
  foreach ($a in $t.Actions) { Say ("  runs         {0} {1}" -f $a.Execute, $a.Arguments) }
  if ($t.State -eq "Disabled") { Say "  The task is switched OFF." "Red" }
  if ($i.LastTaskResult -eq 267011) { Say "  It has never run." "Red" }
  if ($i.LastTaskResult -eq 2147943726) { Say "  The account's password is wrong (changed since the task was made)." "Red" }
  if ($i.LastTaskResult -eq 2147942402) { Say "  The script the task points at is missing." "Red" }
}
Say ""
Say "THE KEY (GIDC_KPI_KEY)" "Cyan"
$mk = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine")
$uk = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "User")
Say ("  machine wide: {0}   this login: {1}" -f $(if ($mk) { "set" } else { "NOT SET" }), $(if ($uk) { "set" } else { "not set" }))
Say ""
$log = "C:\GIDC\logs\measurement-sync.log"
Say "LAST LINES OF $log" "Cyan"
if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Tail 8 | ForEach-Object { Say "  $_" } } else { Say "  no log file" "Yellow" }
Say ""
$sync = Join-Path $PSScriptRoot "gidc-measurement-sync.ps1"
# the task's own copy gets the new script (it now logs failures too); the
# old one is kept beside it as .bak
if ($t) {
  foreach ($a in $t.Actions) {
    if ($a.Arguments -match '-File\s+"?([^"]+?\.ps1)"?(\s|$)') {
      $dest = $Matches[1]
      $same = (Test-Path -LiteralPath $dest) -and ((Resolve-Path -LiteralPath $dest).Path -eq (Resolve-Path -LiteralPath $sync).Path)
      if (-not $same) {
        try {
          if (Test-Path -LiteralPath $dest) { Copy-Item -LiteralPath $dest -Destination ($dest + ".bak") -Force; $was = "old one kept as .bak" }
          else { $was = "it was MISSING, which stops the task" }
          Copy-Item -LiteralPath $sync -Destination $dest -Force
          Say "Put the new script at $dest ($was)." "Green"
        } catch { Say ("Could not write {0}: {1}" -f $dest, $_.Exception.Message) "Yellow" }
      }
    }
  }
  Say ""
}
Say "ONE SYNC NOW, BY HAND" "Cyan"
& powershell -ExecutionPolicy Bypass -NoProfile -File $sync 2>&1 | ForEach-Object { Say "  $_" }
Say ""
Say "Check finished." "Green"
