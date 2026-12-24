# READ ONLY. Lists how invoice files are named in recent customer order
# folders (Andrew 24 Dec: the installer app should open the invoice saved in
# the customer's folder). Changes nothing; prints names only.
param(
  [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders",
  [int] $Months = 3
)
$en = [Globalization.CultureInfo]::GetCultureInfo('en-US')
$folders = @()
for ($m = 0; $m -lt $Months; $m++) {
  $d = (Get-Date).AddMonths(-$m)
  $dir = Join-Path (Join-Path $OrdersRoot $d.Year) ('{0} {1}' -f $d.Month, $d.ToString('MMMM', $en))
  if (Test-Path -LiteralPath $dir) { $folders += @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue) }
}
"customer folders: $($folders.Count)"
$withInv = 0; $ext = @{}; $names = @{}; $where = @{}
foreach ($f in $folders) {
  $files = @(Get-ChildItem -LiteralPath $f.FullName -File -Recurse -Depth 2 -ErrorAction SilentlyContinue)
  $inv = @($files | Where-Object { $_.FullName.Substring($f.FullName.Length) -match '(?i)inv' })
  if ($inv.Count) { $withInv++ }
  foreach ($i in $inv) {
    $e = $i.Extension.ToLowerInvariant(); $ext[$e] = 1 + [int]$ext[$e]
    $rel = $i.FullName.Substring($f.FullName.Length + 1)
    $sub = Split-Path $rel -Parent; if (-not $sub) { $sub = '(top)' } else { $sub = ($sub -replace '\d+', '#') }
    $where[$sub] = 1 + [int]$where[$sub]
    $pat = ($i.BaseName -replace '\d', '#')
    $names[$pat] = 1 + [int]$names[$pat]
  }
}
"folders with a file or subfolder named *inv*: $withInv of $($folders.Count)"
"--- extensions"; $ext.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "{0,5}  {1}" -f $_.Value, $_.Key }
"--- subfolder (digits as #)"; $where.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 25 | ForEach-Object { "{0,5}  {1}" -f $_.Value, $_.Key }
"--- name shapes (digits as #)"; $names.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 60 | ForEach-Object { "{0,5}  {1}" -f $_.Value, $_.Key }
"--- 12 newest examples"
$folders | Sort-Object LastWriteTime -Descending | Select-Object -First 40 | ForEach-Object {
  $f = $_; Get-ChildItem -LiteralPath $f.FullName -File -Recurse -Depth 2 -ErrorAction SilentlyContinue | Where-Object { $_.FullName.Substring($f.FullName.Length) -match '(?i)inv' } |
    ForEach-Object { "{0}  {1}" -f $_.LastWriteTime.ToString('yyyy-MM-dd'), $_.FullName.Substring($OrdersRoot.Length) }
} | Select-Object -First 12
"--- top level file names in 15 newest folders (digits as #, to spot invoices without inv in the name)"
$folders | Sort-Object LastWriteTime -Descending | Select-Object -First 15 | ForEach-Object {
  $f = $_; $n = @(Get-ChildItem -LiteralPath $f.FullName -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name -replace '\d', '#' })
  "[{0}] {1}" -f $f.Name.Split(',')[0], ($n -join ' | ')
}
