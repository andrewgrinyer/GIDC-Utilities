# =====================================================================
#  GIDC server helper, UNDO. Puts the server back the way it was:
#   * every job moved into GIDC live / nightly goes back to its old task
#     (the old task is switched back on)
#   * removes the tasks GIDC live and GIDC nightly
#   * stops and removes the GitHub runner (task GIDC GitHub runner)
#  Files in C:\GIDC\jobs and C:\GIDC\runner are left (harmless).
#  Safe to run twice.
# =====================================================================
$ErrorActionPreference = 'Continue'
Write-Host 'Undoing the GIDC server helper...' -ForegroundColor Cyan
$jobs = 'C:\GIDC\jobs'
foreach ($n in @('GIDC live', 'GIDC nightly', 'GIDC GitHub runner')) {
  if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) {
    Disable-ScheduledTask -TaskName $n | Out-Null
    Stop-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
  }
}
if ((Test-Path "$jobs\switched.json") -and (Test-Path "$jobs\jobs.json")) {
  $moved = @((Get-Content "$jobs\switched.json" -Raw | ConvertFrom-Json).moved)
  $all = @((Get-Content "$jobs\jobs.json" -Raw | ConvertFrom-Json).jobs)
  foreach ($m in $moved) {
    $j = $all | Where-Object { $_.name -eq $m } | Select-Object -First 1
    if ($j -and $j.oldTask -and (Get-ScheduledTask -TaskName $j.oldTask -ErrorAction SilentlyContinue)) {
      Enable-ScheduledTask -TaskName $j.oldTask | Out-Null
      Write-Host "  old task '$($j.oldTask)' switched back on" -ForegroundColor Green
    }
  }
  Set-Content -LiteralPath "$jobs\switched.json" -Value '{ "moved": [] }' -Encoding UTF8
}
foreach ($n in @('GIDC live', 'GIDC nightly', 'GIDC GitHub runner')) {
  if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $n -Confirm:$false; Write-Host "  task '$n' removed" }
}
Get-Service -Name 'actions.runner.*' -ErrorAction SilentlyContinue | ForEach-Object {
  Stop-Service $_.Name -Force -ErrorAction SilentlyContinue
  & sc.exe delete $_.Name | Out-Null
  Write-Host "  GitHub runner service $($_.Name) removed"
}
if (Test-Path 'C:\GIDC\runner\.runner') { Remove-Item 'C:\GIDC\runner\.runner' -Force }
Write-Host 'Done. The server is back to how it was before the helper.' -ForegroundColor Green
