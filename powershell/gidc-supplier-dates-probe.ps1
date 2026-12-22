# READ ONLY. Supplier door order tracker probe (22 Dec 2026).
# Which dates Access really has for door arrival, cut and delivery, how often
# each is filled on open orders, and the usual gap between them. Opens the
# back end with Mode=Read. Prints only ids, names, counts and day gaps: no
# customer details.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 260 } catch { "  (failed: $($_.Exception.Message))" } }

Show "def_ProductTypeDetails (all)" "select * from def_ProductTypeDetails order by ProductTypeID, SortOrder"

"== date columns in Orders, DoorOrders, Estimates"
foreach ($t in @("Orders","DoorOrders","DoorOrderPanels","Estimates")) {
  $rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from [$t]", $cn, 0, 1)
  foreach ($f in $rs.Fields) { if ($f.Type -eq 7 -or $f.Name -match 'date|eta|arriv|deliver|due|need') { "  $t.$($f.Name) (type $($f.Type))" } }
  $rs.Close()
}
""
$open = "o.OrderStatusID not in (10,13,14) and o.SalesDate >= Date() - 730"
Show "open orders: how many have each product detail date filled (product type 1)" "select t.ProductTypeDetailID as ID, t.ProductTypeDetailName as Name, count(*) as Rows_, sum(iif(d.ProductTypeDetailValue_DateTime is null,0,1)) as WithDate, sum(iif(d.ProductTypeDetailValue_Text is null or d.ProductTypeDetailValue_Text = '',0,1)) as WithText, min(d.ProductTypeDetailValue_DateTime) as Earliest, max(d.ProductTypeDetailValue_DateTime) as Latest from ((ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where ps.ProductTypeID = 1 and $open group by t.ProductTypeDetailID, t.ProductTypeDetailName"

Show "last 12 months all orders: how many have each date filled (product type 1)" "select t.ProductTypeDetailID as ID, t.ProductTypeDetailName as Name, count(*) as Rows_, sum(iif(d.ProductTypeDetailValue_DateTime is null,0,1)) as WithDate from ((ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where ps.ProductTypeID = 1 and o.SalesDate >= Date() - 365 group by t.ProductTypeDetailID, t.ProductTypeDetailName"

# gaps in days between the dates on the same order, last 12 months
$names = @{}
foreach ($r in (Rows "select ProductTypeDetailID, ProductTypeDetailName from def_ProductTypeDetails")) { $names[[int]$r.ProductTypeDetailID] = [string]$r.ProductTypeDetailName }
$per = @{}
foreach ($r in (Rows "select ps.EstimateID as E, d.ProductTypeDetailID as D, d.ProductTypeDetailValue_DateTime as V from (ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID where ps.ProductTypeID = 1 and o.SalesDate >= Date() - 365 and d.ProductTypeDetailValue_DateTime is not null")) {
  $e = [int]$r.E; if (-not $per.ContainsKey($e)) { $per[$e] = @{} }; $per[$e][[int]$r.D] = [datetime]$r.V }
$want = @("Door ETA","Arrival Date","Schedule Cut Date","Scheduled Prime Date","Scheduled Paint Date","Packaging Date","Delivery Date")
$ids = @{}; foreach ($k in $names.Keys) { if ($want -contains $names[$k]) { $ids[$names[$k]] = $k } }
"== ids found: " + (($ids.GetEnumerator() | Sort-Object Value | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ", ")
function Gap($a, $b) {
  if (-not $ids.ContainsKey($a) -or -not $ids.ContainsKey($b)) { "  $a -> $b : name not found"; return }
  $g = @(); foreach ($e in $per.Keys) { $x = $per[$e]; if ($x.ContainsKey($ids[$a]) -and $x.ContainsKey($ids[$b])) { $g += [int](($x[$ids[$b]] - $x[$ids[$a]]).TotalDays) } }
  if (-not $g) { "  $a -> $b : no orders with both"; return }
  $s = $g | Sort-Object; $n = $s.Count
  "  {0} -> {1}: {2} orders, days min {3}, 25% {4}, median {5}, 75% {6}, max {7}, same day {8}, ETA after other {9}" -f $a, $b, $n, $s[0], $s[[int]($n*0.25)], $s[[int]($n/2)], $s[[int]($n*0.75)], $s[$n-1], @($s | Where-Object { $_ -eq 0 }).Count, @($s | Where-Object { $_ -lt 0 }).Count
}
"== gaps in days, last 12 months (positive = second date is later)"
Gap "Door ETA" "Arrival Date"; Gap "Arrival Date" "Schedule Cut Date"; Gap "Door ETA" "Schedule Cut Date"
Gap "Schedule Cut Date" "Packaging Date"; Gap "Schedule Cut Date" "Delivery Date"; Gap "Packaging Date" "Delivery Date"; Gap "Arrival Date" "Delivery Date"
""
"== open orders with door lines Ordered (status 2): which dates they have"
$ord = @{}; foreach ($r in (Rows "select distinct o.EstimateID as E from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where $open and d.DoorProductTypeID = 1 and d.DoorProductionStatusID = 2")) { $ord[[int]$r.E] = 1 }
"  orders: " + $ord.Count
foreach ($w in $want) { if ($ids.ContainsKey($w)) { $c = 0; foreach ($e in $ord.Keys) { if ($per.ContainsKey($e) -and $per[$e].ContainsKey($ids[$w])) { $c++ } }; "  with $w : $c" } }
""
Show "who last changed Door ETA / Arrival Date rows (CreatedBy / modified columns, counts only)" "select top 1 * from ProductsSelectedDetails"
$cn.Close()
