# READ ONLY. Supplier tracker probe 4 (22 Dec 2026): how the front end stores
# the door dates (details 28 to 33): the DateTime value, the Text value next
# to it, and the column types, for a few orders. Mode=Read. Prints ids and dates only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
$rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from ProductsSelectedDetails", $cn, 0, 1)
foreach ($f in $rs.Fields) { "  column {0} type {1} size {2}" -f $f.Name, $f.Type, $f.DefinedSize }; $rs.Close()
$rs = New-Object -ComObject ADODB.Recordset
$rs.Open("select o.OrderNo, d.ProductSelectedDetailID, d.ProductTypeDetailID, d.ProductTypeDetailValue_Text, d.ProductTypeDetailValue_DateTime, d.DateTimeCreated, d.CreatedBy from (ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID where ps.ProductTypeID = 1 and o.OrderNo in ('5288','5295','5247','5291') and d.ProductTypeDetailID between 28 and 33 order by o.OrderNo, d.ProductTypeDetailID", $cn, 0, 1)
while (-not $rs.EOF) { "  order {0} row {1} detail {2} | text [{3}] | datetime [{4}] | created {5} by {6}" -f $rs.Fields.Item(0).Value, $rs.Fields.Item(1).Value, $rs.Fields.Item(2).Value, $rs.Fields.Item(3).Value, $rs.Fields.Item(4).Value, $rs.Fields.Item(5).Value, $rs.Fields.Item(6).Value; $rs.MoveNext() }
$rs.Close()
"== product type 1 rows per order (should be 1)"
$rs = New-Object -ComObject ADODB.Recordset
$rs.Open("select top 5 o.OrderNo, count(*) as N from ProductsSelected ps inner join Orders o on o.EstimateID = ps.EstimateID where ps.ProductTypeID = 1 group by o.OrderNo having count(*) > 1", $cn, 0, 1)
$n = 0; while (-not $rs.EOF) { $n++; "  order {0} has {1} product type 1 rows" -f $rs.Fields.Item(0).Value, $rs.Fields.Item(1).Value; $rs.MoveNext() }; $rs.Close(); "  orders with more than one: $n (top 5 shown)"
"== front end queries that read these details (names only)"
$cat = $cn.OpenSchema(4)   # adSchemaColumns not needed; list views
$cn.Close()
