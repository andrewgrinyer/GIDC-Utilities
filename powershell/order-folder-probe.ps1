# READ ONLY probe (20 Dec 2026, portal 2.41): where the office's ESTIMATE folders
# live beside Customer Orders, and how recent dealer ones are named. Lists only.
$ErrorActionPreference = 'Continue'
$root = 'D:\ServerFolders\Customer Quotations and Designs'
"== top of $root"
Get-ChildItem -LiteralPath $root -Directory | ForEach-Object { "  " + $_.Name + "   (" + $_.LastWriteTime.ToString('yyyy-MM-dd') + ")" }
foreach ($top in (Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -ne 'Customer Orders' })) {
  "== $($top.Name): first two levels"
  Get-ChildItem -LiteralPath $top.FullName -Directory | Sort-Object Name | Select-Object -Last 6 | ForEach-Object {
    "  " + $_.Name
    Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 4 | ForEach-Object { "    " + $_.Name }
  }
}
"== folders made since 1 Dec 2026 anywhere under $root (3 levels), dealer codes"
$since = Get-Date '2026-12-01'
Get-ChildItem -LiteralPath $root -Directory -Recurse -Depth 3 -ErrorAction SilentlyContinue |
  Where-Object { $_.CreationTime -ge $since -and $_.Name -cmatch '^[A-Z]{2,5} ' } |
  Sort-Object CreationTime | Select-Object -Last 40 |
  ForEach-Object { "  " + $_.CreationTime.ToString('yyyy-MM-dd HH:mm') + "  " + $_.FullName.Substring($root.Length) + "   [" + ((Get-ChildItem -LiteralPath $_.FullName -File -ErrorAction SilentlyContinue | Select-Object -First 5 | ForEach-Object Name) -join ' | ') + "]" }
"== newest 15 retail folders made since 1 Dec (to compare estimate vs sold naming)"
Get-ChildItem -LiteralPath $root -Directory -Recurse -Depth 3 -ErrorAction SilentlyContinue |
  Where-Object { $_.CreationTime -ge $since -and $_.Name -match ', ' } | Sort-Object CreationTime | Select-Object -Last 15 |
  ForEach-Object { "  " + $_.CreationTime.ToString('yyyy-MM-dd HH:mm') + "  " + $_.FullName.Substring($root.Length) }
