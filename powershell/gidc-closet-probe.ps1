# Read only probe (24 Dec 2026): what closet PDFs sit in customer order folders,
# so the apps copy only closet DRAWINGS (Andrew: no pricing or forms). Lists, for
# the last 4 sale months, every PDF whose path has "closet" in it, plus PDFs in
# folders that hold one, with size and page count. Changes nothing. Safe to run twice.
param([string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders", [int] $Months = 4)
$en = [Globalization.CultureInfo]::GetCultureInfo('en-US')
function Pages($p) { try { $t = [IO.File]::ReadAllText($p, [Text.Encoding]::GetEncoding(28591)); return ([regex]::Matches($t, '/Type\s*/Page[^s]')).Count } catch { return -1 } }
$names = @{}
for ($m = 0; $m -lt $Months; $m++) {
  $d = (Get-Date).AddMonths(-$m)
  $dir = Join-Path (Join-Path $OrdersRoot $d.Year) ('{0} {1}' -f $d.Month, $d.ToString('MMMM', $en))
  if (-not (Test-Path -LiteralPath $dir)) { continue }
  foreach ($c in Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue) {
    $all = @(Get-ChildItem -LiteralPath $c.FullName -File -Filter *.pdf -Recurse -Depth 2 -ErrorAction SilentlyContinue)
    $hit = @($all | Where-Object { $_.FullName.Substring($c.FullName.Length) -match '(?i)closet' })
    if (-not $hit.Count) { continue }
    Write-Output ("== " + $d.ToString('yyyy-MM') + " " + $c.Name.Split(',')[0])
    foreach ($f in $hit) { Write-Output ("  {0} | {1} KB | {2} pages" -f $f.FullName.Substring($c.FullName.Length), [int]($f.Length / 1KB), (Pages $f.FullName)) }
    foreach ($f in $hit) { $k = ($f.Name -replace '(?i)^.*?(closet)', '$1' -replace '\d+', '#').ToLowerInvariant(); $names[$k] = 1 + [int]$names[$k] }
  }
}
Write-Output "== name patterns after the word closet:"
$names.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 30 | ForEach-Object { Write-Output ("  {0}  x{1}" -f $_.Key, $_.Value) }
