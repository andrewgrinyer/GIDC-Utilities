# READ ONLY. Order Details list probe (Andrew 23 Dec 2026: "the order board needs to
# have all orders, doors, gdl's and closets...just not show the dealer orders").
# Opens the back end with Mode=Read and writes nothing. Prints counts and codes only,
# never a customer name.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $Days = 730)
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 260 } catch { "  (failed: $($_.Exception.Message))" } }
$since = "o.SalesDate >= Date() - $Days"
Show "def_ProductTypes" "select * from def_ProductTypes"
Show "def_SaleTypes (any table named like it)" "select * from def_SaleTypes"
Show "def_OrderStatus" "select OrderStatusID, OrderStatusName from def_OrderStatus"
Show "ProductsSelected columns sample" "select top 1 * from ProductsSelected"
Show "Orders sold in window by status" "select o.OrderStatusID as OS, count(*) as N from Orders o where $since group by o.OrderStatusID"
Show "Orders sold in window by sale type x status" "select e.SaleTypeID as ST, o.OrderStatusID as OS, count(*) as N from Orders o left join Estimates e on e.EstimateID = o.EstimateID where $since group by e.SaleTypeID, o.OrderStatusID"
Show "Orders by product type picked (ProductsSelected, Selected) x sale type" "select p.ProductTypeID as PT, e.SaleTypeID as ST, count(*) as N from (Orders o left join Estimates e on e.EstimateID = o.EstimateID) inner join ProductsSelected p on p.EstimateID = o.EstimateID where $since group by p.ProductTypeID, e.SaleTypeID"
Show "Orders by DoorOrders product type x sale type (orders)" "select d.DoorProductTypeID as PT, e.SaleTypeID as ST, count(*) as N from (Orders o left join Estimates e on e.EstimateID = o.EstimateID) inner join (select distinct OrderID, DoorProductTypeID from DoorOrders) d on d.OrderID = o.OrderID where $since group by d.DoorProductTypeID, e.SaleTypeID"
Show "Orders with no DoorOrders line, by sale type x status" "select e.SaleTypeID as ST, o.OrderStatusID as OS, count(*) as N from Orders o left join Estimates e on e.EstimateID = o.EstimateID where $since and not exists (select 1 from DoorOrders d where d.OrderID = o.OrderID) group by e.SaleTypeID, o.OrderStatusID"
# dealer tag at the front of the last name (3 capitals and a space), by sale type
$tags = @{}
foreach ($r in (Rows "select c.LastName as L, e.SaleTypeID as ST, o.OrderStatusID as OS, o.DealerID as D from ((Orders o left join Estimates e on e.EstimateID = o.EstimateID) left join Customers c on c.CustomerID = e.CustomerID) where $since")) {
  $l = "$($r.L)"; $t = if ($l -cmatch '^([A-Z]{3,4})\s') { $Matches[1] } else { "(none)" }
  $k = "tag=$t  saletype=$($r.ST)  dealerid=" + $(if ("$($r.D)".Trim()) { "set" } else { "empty" })
  $tags[$k] = 1 + [int]$tags[$k]
}
"== Last name tag x sale type x DealerID (window)"; $tags.GetEnumerator() | Sort-Object Name | ForEach-Object { "  {0,-50} {1}" -f $_.Name, $_.Value }
"== Orders columns"; (Rows "select top 1 * from Orders")[0].PSObject.Properties.Name -join ", "
"== Estimates columns"; (Rows "select top 1 * from Estimates")[0].PSObject.Properties.Name -join ", "
$cn.Close()
