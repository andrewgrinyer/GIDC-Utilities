# READ ONLY. Supplier tracker GDL check (22 Dec 2026). Andrew: an order with
# only GDL doors must never show, a mixed order shows only its regular doors.
# Lists, for open orders of the last 400 days: line counts by product type,
# every line with product type 0 or blank with its panel styles and the
# style's supplier and product type, and the mixed orders. Mode=Read.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $DaysBack = 400)
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return $out }
function Num0($v) { if ($null -eq $v -or $v -is [DBNull]) { 0 } else { [int]$v } }
function S($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([string]$v).Trim() } }
$since = "#" + (Get-Date).Date.AddDays(-$DaysBack).ToString("MM/dd/yyyy") + "#"
"== def_DoorStyles columns"
$rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from def_DoorStyles", $cn, 0, 1); ($rs.Fields | ForEach-Object { $_.Name }) -join ", "; $rs.Close()
$st = @{}; foreach ($r in (Rows "select * from def_DoorStyles")) { $st[[int]$r.DoorStyleID] = "{0} [{1}] supplier={2} mfg={3} ptype={4}" -f (S $r.DoorStyleMktgName), (S $r.DoorStyleMfgName), (S $r.DoorSupplier), (S $r.DoorMfg), (S $r.DoorProductTypeID) }
"== GDL styles (product type 2 or 3)"
foreach ($k in ($st.Keys | Sort-Object)) { if ($st[$k] -match "ptype=(2|3)$") { "  $k " + $st[$k] } }
"== open orders (not Completed/Cancelled/Invoiced) by product types present"
$q = "select o.OrderID, o.OrderNo, o.OrderStatusID, e.LastName, e.FirstName, d.DoorProductTypeID as PT, count(*) as N
        from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) left join Estimates e on e.EstimateID = o.EstimateID
       where o.SalesDate >= $since and o.OrderStatusID not in (10, 13, 14)
       group by o.OrderID, o.OrderNo, o.OrderStatusID, e.LastName, e.FirstName, d.DoorProductTypeID"
$ord = @{}
foreach ($r in (Rows $q)) { $k = [int]$r.OrderID; if (-not $ord[$k]) { $ord[$k] = @{ no = (S $r.OrderNo); st = (S $r.OrderStatusID); name = ((S $r.LastName) + " " + (S $r.FirstName)); pt = @{} } }
  $p = S $r.PT; if ($p -eq "") { $p = "null" }; $ord[$k].pt[$p] = [int]$r.N }
$mixed = 0; $gdlOnly = 0
foreach ($k in ($ord.Keys | Sort-Object)) { $o = $ord[$k]; $keys = @($o.pt.Keys)
  $door = ($keys | Where-Object { $_ -in @("1", "0", "null") }).Count; $gdl = ($keys | Where-Object { $_ -in @("2", "3") }).Count
  if ($door -and $gdl) { $mixed++; "  MIXED order {0} {1} status {2}: {3}" -f $o.no, $o.name, $o.st, (($keys | ForEach-Object { "type $_ x" + $o.pt[$_] }) -join ", ") }
  elseif ($gdl) { $gdlOnly++ } }
"  mixed: $mixed   gdl only: $gdlOnly   total open with lines: " + $ord.Count
"== lines with product type 0 or blank, open orders"
$q = "select o.OrderNo, d.DoorOrderID, d.DoorOpeningNumber, d.DoorProductTypeID as PT, d.DoorTypeID as T, d.DoorOrderWidth as W, d.DoorOrderHeight as H, d.DoorModel as M
        from DoorOrders d inner join Orders o on o.OrderID = d.OrderID
       where o.SalesDate >= $since and o.OrderStatusID not in (10, 13, 14) and (d.DoorProductTypeID = 0 or d.DoorProductTypeID is null)"
try { $z = Rows $q } catch { $q = $q -replace ", d.DoorModel as M", ""; $z = Rows $q }
"  " + $z.Count + " lines"
$pan = @{}; foreach ($r in (Rows "select p.DoorOrderID as L, p.DoorStyleID as S, p.DoorModel as M from (DoorOrderPanels p inner join DoorOrders d on d.DoorOrderID = p.DoorOrderID) inner join Orders o on o.OrderID = d.OrderID where o.SalesDate >= $since and (d.DoorProductTypeID = 0 or d.DoorProductTypeID is null)")) {
  $l = [int]$r.L; if (-not $pan[$l]) { $pan[$l] = @() }; $pan[$l] += ("style {0} = {1}; model {2}" -f (S $r.S), $st[[int](Num0 $r.S)], (S $r.M)) }
foreach ($r in $z) { "  order {0} opening {1} pt={2} type={3} {4}x{5} | {6}" -f (S $r.OrderNo), (S $r.DoorOpeningNumber), (S $r.PT), (S $r.T), (S $r.W), (S $r.H), (($pan[[int]$r.DoorOrderID] | Select-Object -Unique) -join " || ") }
$cn.Close()
