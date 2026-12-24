# Install pack for gidc-safe-exit (24 Dec 2026). Safe to run twice.
# Copies of powershell/gidc-materials-sync.ps1 and the server-helper files, so
# the Server Action only has to download this small folder.
$ErrorActionPreference = 'Continue'
$h = $PSScriptRoot
function Put($file, $to) {
  $dest = Join-Path $to $file
  if ((Test-Path $dest) -and ((Get-FileHash $dest).Hash -eq (Get-FileHash (Join-Path $h $file)).Hash)) { Write-Output "  same already  $dest"; return }
  $bk = Join-Path 'C:\GIDC\install-backups' ((Get-Date).ToString('yyyy-MM-dd_HHmmss') + '_safe-exit')
  if (Test-Path $dest) { New-Item -ItemType Directory -Path $bk -Force | Out-Null; Copy-Item $dest (Join-Path $bk $file) -Force; Write-Output "  old copy kept in $bk" }
  Copy-Item (Join-Path $h $file) $dest -Force; Write-Output "  installed     $dest"
}
Put 'gidc-materials-sync.ps1' 'C:\GIDC'
foreach ($f in 'gidc-safe-exit.ps1', 'gidc-safe-exit-install.ps1', 'README.md') { Put $f 'C:\GIDC\jobs' }
& C:\GIDC\jobs\gidc-safe-exit-install.ps1 6>&1 | Out-String
& C:\GIDC\jobs\gidc-job-switch.ps1 -Name "KPI import" -To new -WaitMinutes 5 6>&1 | Out-String
"== JOBS NOW"
(Get-Content C:\GIDC\jobs\jobs.json -Raw | ConvertFrom-Json).jobs | Where-Object { $_.name -match 'web leads|sales map|KPI|materials' } | ForEach-Object { "$($_.name) | $($_.arguments)" }
"KPI task: " + (Get-ScheduledTask 'GIDC KPI import').State
exit 0
