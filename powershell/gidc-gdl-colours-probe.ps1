# READ ONLY. GDL frame / insert colour ids on recent GDL lines (raw, null vs 0), and the
# def_DoorColours rows they point at (Andrew 20 Dec 2026). Numbers and colour names only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Show($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1)
  while (-not $rs.EOF) { $p = @(); foreach ($f in $rs.Fields) { $v = $f.Value; if ($null -eq $v) { $v = "NULL" }; $p += "$($f.Name)=$v" }; $p -join " | "; $rs.MoveNext() }; $rs.Close() }
"== recent GDL lines: raw colour ids"
Show "select top 25 d.OrderID, d.DoorOpeningNumber, d.DoorProductTypeID, d.DoorTypeID, d.DoorFrameColourID, d.DoorInsertTypeID, d.DoorInsertColourID, d.DoorStyleModelList, d.DoorOrderOverlap, d.DoorRollerSetNumber, d.DoorTrackNumber from DoorOrders d where d.DoorProductTypeID in (2, 3) order by d.DoorOrderID desc"
"== def_DoorColours for product 2 and 3"
Show "select * from def_DoorColours where DoorProductTypeID in (2, 3) order by DoorProductTypeID, DoorColourID"
$cn.Close()
