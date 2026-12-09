# =====================================================================
#  GIDC nightly backup, test run. Started by 2-TEST-BACKUP-NOW.bat.
#
#  Runs the real nightly task now, the same way it runs at night (same
#  account, same settings), waits for it, shows the report, then reads
#  the new backup back to prove it is whole. Changes nothing in
#  Supabase, Cloudflare or Resend.
# =====================================================================

. (Join-Path $PSScriptRoot "gidc-backup-common.ps1")
$TaskName = "GIDC nightly backup"
$resultFile = Join-Path $script:BackupRoot "LAST-BACKUP-RESULT.txt"
$before = $null; if (Test-Path -LiteralPath $resultFile) { $before = (Get-Item -LiteralPath $resultFile).LastWriteTime }

$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($task) {
  Write-Host "Starting the nightly task now, exactly as it runs at night..." -ForegroundColor Cyan
  Write-Host "The first run copies every Storage file and can take a while. Later nights only fetch what is new."
  Start-ScheduledTask -TaskName $TaskName
  Start-Sleep -Seconds 5
  $t0 = Get-Date
  while ((Get-ScheduledTask -TaskName $TaskName).State -eq "Running") {
    Start-Sleep -Seconds 10
    $m = [math]::Floor(((Get-Date) - $t0).TotalMinutes)
    Write-Host ("`r  still running, {0} minutes so far" -f $m) -NoNewline
  }
  Write-Host ""
  $info = Get-ScheduledTask -TaskName $TaskName | Get-ScheduledTaskInfo
  if ($info.LastTaskResult -ne 0 -and $info.LastTaskResult -ne 1) {
    Write-Host ("The task could not start properly (code {0}). Often the account password changed: run 1-SET-UP-NIGHTLY-BACKUP.bat again." -f $info.LastTaskResult) -ForegroundColor Red
  }
} else {
  Write-Host "The nightly task is not set up yet, so running the backup here in this window." -ForegroundColor Yellow
  & powershell.exe -ExecutionPolicy Bypass -NoProfile -File (Join-Path $PSScriptRoot "gidc-backup.ps1")
}

if (-not (Test-Path -LiteralPath $resultFile) -or ($before -ne $null -and (Get-Item -LiteralPath $resultFile).LastWriteTime -le $before)) {
  Write-Host "No new report was written. Look at C:\GIDC\logs\nightly-backup.log for the reason." -ForegroundColor Red
  exit 1
}
Write-Host ""
Write-Host ("=" * 62) -ForegroundColor Cyan
Get-Content -LiteralPath $resultFile | ForEach-Object {
  $c = "Gray"; if ($_ -match ' OK ') { $c = "Green" } elseif ($_ -match 'WARNING') { $c = "Yellow" } elseif ($_ -match 'FAILED') { $c = "Red" }
  Write-Host $_ -ForegroundColor $c
}
Write-Host ("=" * 62) -ForegroundColor Cyan
Write-Host ""
Write-Host "Now reading the new backup back to prove it is whole..." -ForegroundColor Cyan
& powershell.exe -ExecutionPolicy Bypass -NoProfile -File (Join-Path $PSScriptRoot "gidc-backup-restore.ps1") -Choice 1 -Newest
