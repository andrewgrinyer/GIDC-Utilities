# =====================================================================
#  Tools 3.142 server files (24 Dec 2026, Andrew yes on the 3.142 card).
#  This small folder exists because downloading all of powershell/ file by
#  file takes longer than the Server Action allows. Copies of:
#    gidc-installer-sync.ps1  (Phase 1 jambs marker)
#    gidc-ordered-sync.ps1    (thread vlsnur: Revisit is not "doors received")
#  install-files.ps1 keeps the older copies in C:\GIDC\install-backups\<time>\.
#  The installer sync job is "always" in GIDC live: stopping the running
#  copy makes it start again on the new file. Safe to run twice.
#  Server Action: folder powershell/pack-3142, script powershell/pack-3142/install-3142.ps1
# =====================================================================
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/pack-3142' -To 'C:\GIDC' -Files 'gidc-installer-sync.ps1', 'gidc-ordered-sync.ps1'
foreach ($f in 'gidc-installer-sync.ps1', 'gidc-ordered-sync.ps1') {
  $a = (Get-FileHash -LiteralPath (Join-Path 'C:\GIDC' $f) -Algorithm SHA1).Hash
  $b = (Get-FileHash -LiteralPath (Join-Path $env:GIDC_REPO ('powershell\pack-3142\' + $f)) -Algorithm SHA1).Hash
  Write-Host "$f live SHA1 $a, branch $b, $(if ($a -eq $b) { 'MATCH' } else { 'DIFFERENT' })"
  if ($a -ne $b) { throw "$f did not install" }
}
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-installer-sync.ps1*' } |
  ForEach-Object { Write-Host "Stopping the running installer sync (pid $($_.ProcessId)); GIDC live starts it again."; Stop-Process -Id $_.ProcessId -Force }
Write-Host 'Done.' -ForegroundColor Green
