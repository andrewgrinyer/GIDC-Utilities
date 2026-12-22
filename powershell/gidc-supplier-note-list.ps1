# READ ONLY. Supplier tracker (22 Dec 2026): the door product's Ordered note (detail 2) per order,
# orders sold in the last 400 days. Prints order number, the note text and the sold date only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
$rs = New-Object -ComObject ADODB.Recordset
$rs.Open("select o.OrderNo as Ord, d.ProductTypeDetailValue_Text as T from (ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID where ps.ProductTypeID = 1 and d.ProductTypeDetailID = 2 and o.SalesDate >= Date() - 400", $cn, 0, 1)
$out = @(); while (-not $rs.EOF) { $out += "$($rs.Fields.Item('Ord').Value)=$([string]$rs.Fields.Item('T').Value)"; $rs.MoveNext() }; $rs.Close(); $cn.Close()
"NOTES " + ($out -join ";")
