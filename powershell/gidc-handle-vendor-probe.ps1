# READ ONLY (Mode=Read, writes nothing). Handle supplier tool, 22 Dec 2026.
# Question (Andrew): do we know which supplier (Cedar Shoppe or Elmira) each
# hardware order was sent to? Looks for anything in Access that says so:
#  1. tables / columns whose names speak of email, log, sent, supplier, hardware, vendor, note
#  2. the Hardware Ordered detail row of each handle order, every value column (date / text)
#  3. every text column of every table keyed by OrderID or EstimateID, searched for
#     "cedar", "elmira", "jrd" on the open handle orders only
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 400 } catch { "  (failed: $($_.Exception.Message))" } }

# all columns of user tables
$cols = @(); $rs = $cn.OpenSchema(4)
while (-not $rs.EOF) { $t = "$($rs.Fields.Item('TABLE_NAME').Value)"
  if ($t -notmatch '^(MSys|~)') { $cols += [pscustomobject]@{ T = $t; C = "$($rs.Fields.Item('COLUMN_NAME').Value)"; Ty = [int]$rs.Fields.Item('DATA_TYPE').Value } }
  $rs.MoveNext() }
$rs.Close()
"== tables: $(@($cols | Select-Object -ExpandProperty T -Unique).Count)"
"== table names with email/log/sent/supplier/hardware/vendor/purchase/history"
$cols | Select-Object -ExpandProperty T -Unique | Where-Object { $_ -match 'mail|log|sent|suppl|hardw|vendor|purch|hist|PO' } | ForEach-Object { "  $_" }
"== columns with email/sent/supplier/hardware/vendor/ordered in the name"
$cols | Where-Object { $_.C -match 'mail|sent|suppl|hardw|vendor|ordered|PONum|PurchaseOrder' } | ForEach-Object { "  $($_.T).$($_.C) ($($_.Ty))" }

# open handle orders, same rule as the sync (Hardware Ordered radio, real handles, not past install, not complete)
$q = "select o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, e.LastName,
             (select max(d.ProductTypeDetailValue_Checkbox) from (ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID)
               where p.EstimateID = o.EstimateID and p.ProductTypeID = 1 and d.ProductTypeDetailID = 3) as Hw
        from Orders o left join Estimates e on e.EstimateID = o.EstimateID
       where o.OrderStatusID not in (10, 13, 14) and (o.InstallBookedDate is null or o.InstallBookedDate >= Date())
         and exists (select 1 from DoorOrders d where d.OrderID = o.OrderID and d.DoorHandleID > 0 and d.DoorHandleTypeID <> 12)"
$orders = @(Rows $q | Where-Object { "$($_.Hw)" -ne '3' })
"== open handle orders: $($orders.Count)"
$oids = ($orders | ForEach-Object { [int]$_.OrderID }) -join ','
$eids = ($orders | ForEach-Object { [int]$_.EstimateID }) -join ','

Show "Hardware Ordered detail rows, all columns" "select p.EstimateID, d.* from ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID where p.ProductTypeID = 1 and d.ProductTypeDetailID in (3, 23) and p.EstimateID in ($eids)"
Show "door product details (type 1) names" "select ProductTypeDetailID, ProductTypeDetailName from def_ProductTypeDetails where ProductTypeID = 1"
Show "handle lines: supplier columns" "select d.OrderID, d.DoorHandleID, h.DoorHandle, h.DoorHandleSupplier from DoorOrders d left join def_DoorHandles h on h.DoorHandleID = d.DoorHandleID where d.OrderID in ($oids) and d.DoorHandleID > 0"

# text search
"== text search for cedar / elmira / jrd in tables keyed by OrderID or EstimateID"
$textTypes = @(129, 130, 200, 201, 202, 203)
$tables = $cols | Group-Object T
foreach ($g in $tables) {
  $names = @($g.Group | ForEach-Object { $_.C })
  $key = if ($names -contains 'OrderID') { 'OrderID' } elseif ($names -contains 'EstimateID') { 'EstimateID' } else { $null }
  if (-not $key) { continue }
  $ids = if ($key -eq 'OrderID') { $oids } else { $eids }
  foreach ($c in @($g.Group | Where-Object { $textTypes -contains $_.Ty })) {
    $sql = "select [$key] as K, [$($c.C)] as V from [$($g.Name)] where [$key] in ($ids) and ([$($c.C)] alike '%cedar%' or [$($c.C)] alike '%elmira%' or [$($c.C)] alike '%jrd%')"
    try { foreach ($r in (Rows $sql)) { $v = "$($r.V)" -replace '\s+', ' '; if ($v.Length -gt 200) { $v = $v.Substring(0, 200) }; "  HIT $($g.Name).$($c.C) $key=$($r.K): $v" } } catch { "  (skip $($g.Name).$($c.C): $($_.Exception.Message))" }
  }
}
"== orders"
foreach ($o in $orders) { "  O $($o.OrderNo) id=$($o.OrderID) est=$($o.EstimateID) $($o.LastName) sold=$(if ($o.SalesDate -is [datetime]) { $o.SalesDate.ToString('yyyy-MM-dd') }) hw=$($o.Hw)" }
"END"
$cn.Close()
