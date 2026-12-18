# Read only: where is the door style on an order? (Cutting screen "style not set", Andrew 18 Dec 2026)
param([string] $Client = "Byers", [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = $cn.Execute($sql); $out = @(); while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
$orders = Rows "select o.OrderID, o.OrderNo, e.LastName, e.FirstName from Orders o inner join Estimates e on e.EstimateID = o.EstimateID where e.LastName like '%$Client%' or e.FirstName like '%$Client%' order by o.OrderID desc"
$orders | Select-Object -First 5 | Format-Table -AutoSize | Out-String -Width 250 | Write-Host
$o = $orders | Select-Object -First 1
$lines = Rows "select * from DoorOrders where OrderID = $($o.OrderID)"
foreach ($l in $lines) {
  Write-Host "---- line $($l.DoorOrderID) opening $($l.DoorOpeningNumber)"
  $l.PSObject.Properties | Where-Object { $_.Name -match 'Style|Model|Type|Core|Insert|Frame|Panel|Glass|Design' } | ForEach-Object { Write-Host ("  {0} = {1}" -f $_.Name, $_.Value) }
  Rows "select * from DoorOrderPanels where DoorOrderID = $($l.DoorOrderID)" | Format-Table -AutoSize | Out-String -Width 250 | Write-Host
}
$ids = @($lines | ForEach-Object { $_.DoorOrderID }) -join ','
$sids = @(Rows "select distinct DoorStyleID from DoorOrderPanels where DoorOrderID in ($ids)" | ForEach-Object { $_.DoorStyleID } | Where-Object { $_ -ne $null -and "$_" -ne '' }) -join ','
Write-Host "def_DoorStyles rows for panel style ids: $sids"
if ($sids) { Rows "select * from def_DoorStyles where DoorStyleID in ($sids)" | Format-List | Out-String -Width 250 | Write-Host }
Write-Host "def_DoorStyles columns:"; (Rows "select top 1 * from def_DoorStyles")[0].PSObject.Properties.Name -join ', ' | Write-Host
$cn.Close()
