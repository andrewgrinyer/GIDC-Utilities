# READ ONLY. The Doors panel "Templated / Ordered / Hardware Ordered" Yes No N/A values
# (Andrew 20 Dec 2026: Ordered must be No on a written order). Numbers only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $OrderNo = 5308)
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Show($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1)
  while (-not $rs.EOF) { $p = @(); foreach ($f in $rs.Fields) { $v = $f.Value; if ($null -eq $v) { $v = "NULL" }; $p += "$($f.Name)=$v" }; $p -join " | "; $rs.MoveNext() }; $rs.Close() }
"== def_ProductTypeDetails for doors (type 1)"
Show "select ProductTypeDetailID, ProductTypeDetailName, SortOrder from def_ProductTypeDetails where ProductTypeID = 1 order by SortOrder"
"== order $($OrderNo): its door product detail rows"
Show "select d.ProductSelectedDetailID, d.ProductSelectedID, d.ProductTypeDetailID, t.ProductTypeDetailName, d.ProductTypeDetailValue_Checkbox from ((ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = p.EstimateID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where o.OrderNo = $OrderNo and p.ProductTypeID = 1 order by t.SortOrder"
"== values used for Templated / Ordered / Hardware Ordered on door orders made in the last 60 days, by order status"
Show "select t.ProductTypeDetailName, d.ProductTypeDetailValue_Checkbox, count(*) as N from ((ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = p.EstimateID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where p.ProductTypeID = 1 and o.SalesDate >= Date() - 60 and t.ProductTypeDetailName in ('Templated', 'Ordered', 'Hardware Ordered') group by t.ProductTypeDetailName, d.ProductTypeDetailValue_Checkbox"
$cn.Close()
