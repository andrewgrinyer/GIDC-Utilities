# READ ONLY. GDL (Glissade + GDL Wood) door line sizes as the office entered them,
# to learn the GDL window's sizing rules (Andrew 20 Dec 2026). Prints numbers only:
# no names, addresses, notes or prices. Opens Access read only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
$rs = New-Object -ComObject ADODB.Recordset
$rs.Open("select top 1 * from DoorOrders", $cn, 0, 1)
$cols = @(); foreach ($f in $rs.Fields) { $cols += $f.Name }; $rs.Close()
"== DoorOrders columns"; $cols -join ", "
$keep = @($cols | Where-Object { $_ -match "Width|Height|Length|Overlap|Quantity|Number$|TypeID|Core|Thick|Rail|Stile|Pine|Strip|Status|Jamb|Bump|Valance|Track|Roller|Guide|Pull" -and $_ -notmatch "Note" })
$sel = "d.OrderID, d.DoorOpeningNumber, " + (($keep | Where-Object { $_ -ne "DoorOpeningNumber" } | ForEach-Object { "d.[$_]" }) -join ", ")
$q = "select top 60 $sel, o.SalesDate from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where d.DoorProductTypeID in (2, 3) order by o.SalesDate desc, d.OrderID, d.DoorOpeningNumber"
$rs = New-Object -ComObject ADODB.Recordset; $rs.Open($q, $cn, 0, 1)
"== last 60 GDL lines (non blank fields only, one line each)"
while (-not $rs.EOF) {
  $parts = @(); foreach ($f in $rs.Fields) { $v = $f.Value; if ($null -ne $v -and "$v" -ne "" -and "$v" -ne "0" -and "$v" -ne "False") { $parts += "$($f.Name)=$v" } }
  ($parts -join " | ") -replace "Door", ""
  $rs.MoveNext()
}
$rs.Close()
"== panels on those lines (style id, model, position) for the last 20 GDL orders"
$rs = New-Object -ComObject ADODB.Recordset
$rs.Open("select p.DoorOrderID, p.DoorNumber, p.DoorPosition, p.DoorStyleID, p.DoorModel from DoorOrderPanels p where p.DoorOrderID in (select top 20 d.DoorOrderID from DoorOrders d where d.DoorProductTypeID in (2, 3) order by d.DoorOrderID desc) order by p.DoorOrderID, p.DoorNumber", $cn, 0, 1)
while (-not $rs.EOF) { "{0} {1}{2} style {3} model {4}" -f $rs.Fields.Item(0).Value, $rs.Fields.Item(1).Value, $rs.Fields.Item(2).Value, $rs.Fields.Item(3).Value, $rs.Fields.Item(4).Value; $rs.MoveNext() }
$rs.Close(); $cn.Close()
