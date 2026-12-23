# Read only: print a few Prodim door PDFs (base64) from job folders on the cut
# schedule so the Cutting screen's page layout code can be tested on real
# drawings (Andrew 18 Dec 2026: one drawing did not move its bottom text).
param([int] $Count = 14, [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders")
$ErrorActionPreference = "Stop"
$since = (Get-Date).AddDays(-75)
$files = @()
foreach ($y in (Get-Date).Year, ((Get-Date).Year - 1)) {
  $root = Join-Path $OrdersRoot $y; if (-not (Test-Path -LiteralPath $root)) { continue }
  foreach ($m in Get-ChildItem -LiteralPath $root -Directory) {
    foreach ($job in Get-ChildItem -LiteralPath $m.FullName -Directory -ErrorAction SilentlyContinue) {
      foreach ($f in Get-ChildItem -LiteralPath $job.FullName -Recurse -File -Filter *.pdf -ErrorAction SilentlyContinue) {
        if ($f.Name -match '^\d{1,4}[A-Za-z]?\.pdf$' -and $f.LastWriteTime -gt $since -and $f.Length -lt 400KB) { $files += $f }
      }
    }
  }
}
Write-Host "$($files.Count) door PDFs in the last 75 days"
# spread over jobs: one per folder, newest jobs first
$pick = $files | Sort-Object LastWriteTime -Descending | Group-Object DirectoryName | Select-Object -First $Count | ForEach-Object { $_.Group | Get-Random }
$i = 0
foreach ($f in $pick) {
  $i++
  Write-Host ("=====PDF {0} {1} bytes {2}" -f $i, $f.Length, ($f.Name))
  $b = [Convert]::ToBase64String([IO.File]::ReadAllBytes($f.FullName))
  for ($k = 0; $k -lt $b.Length; $k += 4000) { Write-Host ("B64 " + $b.Substring($k, [Math]::Min(4000, $b.Length - $k))) }
  Write-Host "=====END"
}
