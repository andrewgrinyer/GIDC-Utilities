# READ ONLY. Supplier tracker (22 Dec 2026): Andrew says Access has a note saying the date the
# doors were ordered. Find which table/column holds it and how it is written. Opens the back end
# with Mode=Read; prints table/column names, counts and short snippets around the word "order".
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
"== tables with note / comment / history / log in the name, and their columns"
$sch = $cn.OpenSchema(20); $tables = @()
while (-not $sch.EOF) { if ($sch.Fields.Item("TABLE_TYPE").Value -eq "TABLE") { $tables += [string]$sch.Fields.Item("TABLE_NAME").Value }; $sch.MoveNext() }
$tables | Where-Object { $_ -match 'note|comment|histor|log|memo|activit|event|journal' } | ForEach-Object {
  $t = $_; $rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from [$t]", $cn, 0, 1)
  "  $t : " + (($rs.Fields | ForEach-Object { "$($_.Name)($($_.Type))" }) -join ", "); $rs.Close() }
""
"== text/memo columns (types 130, 203) in Orders, Estimates, DoorOrders, ProductsSelected"
$textCols = @{}
foreach ($t in @("Orders","Estimates","DoorOrders","ProductsSelected")) {
  $rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from [$t]", $cn, 0, 1)
  $c = @($rs.Fields | Where-Object { $_.Type -eq 130 -or $_.Type -eq 203 } | ForEach-Object { $_.Name }); $rs.Close()
  $textCols[$t] = $c; "  $t : " + ($c -join ", ") }
""
"== product detail rows (type 1) with text: names and counts on orders sold in the last 120 days"
Rows "select t.ProductTypeDetailID as ID, t.ProductTypeDetailName as Name, count(*) as N from ((ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where ps.ProductTypeID = 1 and o.SalesDate >= Date() - 120 and d.ProductTypeDetailValue_Text is not null and d.ProductTypeDetailValue_Text <> '' group by t.ProductTypeDetailID, t.ProductTypeDetailName" | Format-Table -AutoSize | Out-String -Width 200
function Snip($s) { $s = [string]$s; $i = $s.ToLower().IndexOf("order"); if ($i -lt 0) { return "" }; $a = [Math]::Max(0, $i - 50); return ($s.Substring($a, [Math]::Min(130, $s.Length - $a)) -replace '\s+', ' ') }
"== text that mentions door(s) + order(ed) in Orders / Estimates / ProductsSelected columns, orders sold last 120 days (first 40)"
$n = 0
foreach ($t in @("Orders","Estimates","ProductsSelected")) { foreach ($c in $textCols[$t]) {
  $join = if ($t -eq "Orders") { "select o.OrderNumber as Ord, o.[$c] as V from Orders o" } elseif ($t -eq "Estimates") { "select o.OrderNumber as Ord, e.[$c] as V from Orders o inner join Estimates e on e.EstimateID = o.EstimateID" } else { "select o.OrderNumber as Ord, e.[$c] as V from Orders o inner join ProductsSelected e on e.EstimateID = o.EstimateID" }
  try { $r = Rows "$join where o.SalesDate >= Date() - 120 and e.[$c] like '*order*'".Replace("e.[$c] like","$(if ($t -eq 'Orders') {'o'} else {'e'}).[$c] like") } catch { "  $t.$c failed: $($_.Exception.Message)"; continue }
  $hit = @($r | Where-Object { [string]$_.V -match '(?i)door' -or [string]$_.V -match '(?i)ordered' })
  if ($hit.Count) { "  $t.$c : $($hit.Count) orders"; foreach ($h in ($hit | Select-Object -First 8)) { if ($n -lt 40) { "     $($h.Ord): $(Snip $h.V)"; $n++ } } }
} }
""
"== the same in any note/history table that has an OrderID or EstimateID column"
foreach ($t in ($tables | Where-Object { $_ -match 'note|comment|histor|log|memo|activit|event|journal' })) {
  $rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from [$t]", $cn, 0, 1)
  $names = @($rs.Fields | ForEach-Object { $_.Name }); $txt = @($rs.Fields | Where-Object { $_.Type -eq 130 -or $_.Type -eq 203 } | ForEach-Object { $_.Name }); $rs.Close()
  $key = if ($names -contains "OrderID") { "OrderID" } elseif ($names -contains "EstimateID") { "EstimateID" } else { $null }
  "  $t key=$key rows=" + (Rows "select count(*) as N from [$t]")[0].N
  if (-not $key) { continue }
  foreach ($c in $txt) {
    try { $r = Rows "select top 400 o.OrderNumber as Ord, x.[$c] as V from [$t] x inner join Orders o on o.$key = x.$key where o.SalesDate >= Date() - 120 and x.[$c] like '*order*'" } catch { "    $c failed: $($_.Exception.Message)"; continue }
    $hit = @($r | Where-Object { [string]$_.V -match '(?i)door' })
    "    $t.$c : $($r.Count) mention order, $($hit.Count) also door"
    foreach ($h in ($hit | Select-Object -First 12)) { "       $($h.Ord): $(Snip $h.V)" }
  }
}
$cn.Close()
