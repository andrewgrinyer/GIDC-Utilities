# READ ONLY (Mode=Read, writes nothing). Handle supplier tool, 22 Dec 2026.
# Andrew: the handle order status is the "Hardware Ordered" radio button on
# the order screen (door product detail row), never the order status; only
# orders with real handles (not Customer Supplied, not N/A).
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 300 } catch { "  (failed: $($_.Exception.Message))" } }
Show "door product details (type 1)" "select ProductTypeDetailID, ProductTypeDetailName, SortOrder from def_ProductTypeDetails where ProductTypeID = 1 order by SortOrder"
Show "Hardware Ordered rows: every value column, sample" "select top 8 d.* from (ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where t.ProductTypeDetailName = 'Hardware Ordered' order by d.ProductSelectedDetailID desc"
Show "Hardware Required values, orders sold last 400 days" "select d.ProductTypeDetailValue_Checkbox as V, count(*) as N from ((ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = p.EstimateID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where p.ProductTypeID = 1 and o.SalesDate >= Date() - 400 and t.ProductTypeDetailName = 'Hardware Required' group by d.ProductTypeDetailValue_Checkbox"
Show "Hardware Ordered values, orders sold last 400 days" "select d.ProductTypeDetailValue_Checkbox as V, count(*) as N from ((ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = p.EstimateID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where p.ProductTypeID = 1 and o.SalesDate >= Date() - 400 and t.ProductTypeDetailName = 'Hardware Ordered' group by d.ProductTypeDetailValue_Checkbox"
Show "def_DoorHandleTypes" "select * from def_DoorHandleTypes"
Show "def_DoorHandles" "select DoorHandleID, DoorHandle, DoorHandleSupplier, Active from def_DoorHandles"
$os = @{}; foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $os[[int]$r.OrderStatusID] = $r.OrderStatusName }
"== JSON open orders with handle lines and their Hardware Ordered value"
$q = "select o.OrderID, o.OrderNo, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, o.SupplierOrderHardware, e.LastName, e.FirstName, e.Address1,
             (select max(d.ProductTypeDetailValue_Checkbox) from (ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID
               where p.EstimateID = o.EstimateID and p.ProductTypeID = 1 and t.ProductTypeDetailName = 'Hardware Ordered') as HwOrdered,
             (select max(d.ProductTypeDetailValue_Checkbox) from (ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID
               where p.EstimateID = o.EstimateID and p.ProductTypeID = 1 and t.ProductTypeDetailName = 'Hardware Required') as HwRequired
        from Orders o left join Estimates e on e.EstimateID = o.EstimateID
       where o.SalesDate >= Date() - 400 and o.OrderStatusID not in (10, 13, 14)"
$orders = Rows $q
$lines = Rows "select d.OrderID, d.DoorOpeningNumber, d.DoorQuantity, d.DoorHandleID, d.DoorHandleTypeID, d.DoorHandleFinishID, d.DoorOrderStatusID, h.DoorHandle, ht.DoorHandleType, f.DoorHandleFinish
                 from (((DoorOrders d inner join Orders o on o.OrderID = d.OrderID) left join def_DoorHandles h on h.DoorHandleID = d.DoorHandleID)
                      left join def_DoorHandleTypes ht on ht.DoorHandleTypeID = d.DoorHandleTypeID) left join def_DoorHandleFinishes f on f.DoorHandleFinishID = d.DoorHandleFinishID
                where o.SalesDate >= Date() - 400 and o.OrderStatusID not in (10, 13, 14)"
$by = @{}; foreach ($l in $lines) { $k = [int]$l.OrderID; if (-not $by[$k]) { $by[$k] = @() }; $by[$k] += $l }
$out = foreach ($o in $orders) {
  $ls = @($by[[int]$o.OrderID] | Where-Object { $_ })
  [ordered]@{ order = "$($o.OrderNo)"; last = "$($o.LastName)"; first = "$($o.FirstName)"; addr = "$($o.Address1)"; status = $os[[int]$o.OrderStatusID]
    sold = $(if ($o.SalesDate -is [datetime]) { $o.SalesDate.ToString("yyyy-MM-dd") } else { "" }); install = $(if ($o.InstallBookedDate -is [datetime]) { $o.InstallBookedDate.ToString("yyyy-MM-dd") } else { "" })
    hw = "$($o.HwOrdered)"; req = "$($o.HwRequired)"; tick = "$($o.SupplierOrderHardware)"
    lines = @($ls | ForEach-Object { [ordered]@{ op = "$($_.DoorOpeningNumber)"; q = "$($_.DoorQuantity)"; hid = "$($_.DoorHandleID)"; h = "$($_.DoorHandle)"; t = "$($_.DoorHandleType)"; f = "$($_.DoorHandleFinish)"; s = "$($_.DoorOrderStatusID)" } }) }
}
"orders read: $(@($orders).Count), lines read: $(@($lines).Count)"
foreach ($x in $out) { if (@($x.lines | Where-Object { $_.hid -and $_.hid -ne "0" }).Count -gt 0 -or $x.hw -eq "1") { "J " + ($x | ConvertTo-Json -Depth 5 -Compress) } }
"JSONEND"
$cn.Close()
