# =====================================================================
#  GIDC  ·  put the new web leads sync in place and send once
#
#  Andrew, 15 December 2026: the sheet's "sales" tab gets every sold
#  retail order. 16 December: the load goes in parts, as the one big
#  load timed out in Supabase. This puts the new script in
#  C:\GIDC (where GIDC live runs it at 42 past each hour), keeps the old script beside it as
#  gidc-web-leads-sync.ps1.old, copies in the new one from this folder,
#  checks it is still there 5 seconds later, then runs it once so the
#  sold orders go up now rather than at the next hour.
#
#  Run from 2-PUT-IN-AND-SEND-NOW.bat, as administrator.
# =====================================================================
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$new = Join-Path $here "gidc-web-leads-sync.ps1"
Say ("GIDC web leads sync, put in place, {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm")) "Cyan"
if (-not (Test-Path -LiteralPath $new)) { Say "gidc-web-leads-sync.ps1 is not beside this file. Unzip the whole zip first." "Red"; exit 1 }

# 16 Dec: the sync now runs from GIDC live (C:\GIDC\jobs\jobs.json) as
# C:\GIDC\gidc-web-leads-sync.ps1. The old hourly task is only looked at
# when that file is not there.
$target = "C:\GIDC\gidc-web-leads-sync.ps1"; $wd = "C:\GIDC"
if (-not (Test-Path -LiteralPath $target)) {
  $t = Get-ScheduledTask -TaskName "GIDC web leads sync" -ErrorAction SilentlyContinue
  if ($t) {
    foreach ($a in $t.Actions) {
      if ($a.Arguments -match '-File\s+"?([^"]+?\.ps1)"?(\s|$)') { $target = $Matches[1] }
      if ($a.WorkingDirectory) { $wd = $a.WorkingDirectory }
    }
  }
}
Say ("Putting the new script in {0}" -f $target)

$run = $new
if ($target -and ((Resolve-Path -LiteralPath $new).Path -ne $target)) {
  $dir = Split-Path -Parent $target
  try {
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null; Say "Made the missing folder $dir" "Yellow" }
    if (Test-Path -LiteralPath $target) { Copy-Item -LiteralPath $target -Destination ($target + ".old") -Force; Say "Kept the old one as $target.old" }
    Copy-Item -LiteralPath $new -Destination $target -Force
    $size = (Get-Item -LiteralPath $new).Length
    Start-Sleep -Seconds 5
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target).Length -eq $size)) {
      Say "OK, the new script is in place and still there 5 seconds later." "Green"
      $run = $target
    } else {
      Say "The new script is GONE again 5 seconds later. Something on the server (antivirus?) removes it." "Red"
    }
  } catch { Say ("COULD NOT COPY IT: " + $_.Exception.Message) "Red"; Say "Running the one in this folder instead, once." "Yellow" }
}

Say ""
Say "ONE RUN NOW" "Cyan"
Push-Location $(if ($wd -and (Test-Path -LiteralPath $wd)) { $wd } else { Split-Path -Parent $run })
& powershell -ExecutionPolicy Bypass -NoProfile -File $run 2>&1 | ForEach-Object { Say "  $_" }
$code = $LASTEXITCODE
Pop-Location
Say ""
if ($code -eq 0) { Say "Finished. The task sends every hour from now on, and the sheet adds new sales each morning." "Green" }
else { Say "The run did not finish cleanly. Send Claude what it says above." "Red" }
