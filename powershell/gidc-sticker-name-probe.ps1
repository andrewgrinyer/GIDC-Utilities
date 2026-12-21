# =====================================================================
#  GIDC · Sticker name probe (READ ONLY, Andrew 21 Dec 2026)
#  Stickers print LastName + the house number from the address. This
#  shows only the SHAPE of recent addresses (no names, no streets), so the
#  number rule can be checked against real data: letters become w, digit
#  runs become N, unit words are kept. Never writes anything.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $Orders = 600)
$c = New-Object -ComObject ADODB.Connection
foreach ($v in @("16.0", "12.0")) { try { $c.Open("Provider=Microsoft.ACE.OLEDB.$v;Data Source=$Database;Mode=Read"); break } catch { } }
$rs = $c.Execute("select top $Orders e.FirstName, e.Address1 from Orders as o inner join Estimates as e on e.EstimateID = o.EstimateID order by o.OrderID desc")
$shapes = @{}
while (-not $rs.EOF) {
  $f = "$($rs.Fields.Item('FirstName').Value)".Trim(); $a = "$($rs.Fields.Item('Address1').Value)".Trim()
  $fk = if ($f -match '^\d+[A-Za-z]?$') { "first=number" } elseif ($f -eq '') { "first=blank" } else { "first=name" }
  $s = $a -replace '(?i)\b(unit|apt|suite|ste|lot|rr|po box|box)\b', { $_.Value.ToUpper() }
  $s = [regex]::Replace($s, '[A-Za-z]+', { param($m) if ($m.Value -cmatch '^(UNIT|APT|SUITE|STE|LOT|RR|PO|BOX)$') { $m.Value } elseif ($m.Value.Length -eq 1) { 'L' } else { 'w' } })
  $s = [regex]::Replace($s, '\d+', 'N'); $s = ($s -replace '(w\s*)+', 'w ').Trim()
  if ($s -eq '') { $s = '(blank)' }
  $k = "$fk | $s"; $shapes[$k] = 1 + [int]$shapes[$k]; $rs.MoveNext()
}
$c.Close()
$shapes.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "{0,4}  {1}" -f $_.Value, $_.Key } | Out-String -Width 200
