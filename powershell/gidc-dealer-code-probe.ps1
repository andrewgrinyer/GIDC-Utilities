# =====================================================================
#  GIDC · Dealer jobs on Cutting with no dealer code in the last name
#  (READ ONLY, Andrew 21 Dec 2026). Orders with a Schedule Cut Date from
#  two weeks back to six weeks ahead whose first name is a house number
#  (a dealer job) but whose last name does not start with a code like
#  "CDC ". Shows the order, the name and the client record's name fields.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$c = New-Object -ComObject ADODB.Connection
foreach ($v in @("16.0", "12.0")) { try { $c.Open("Provider=Microsoft.ACE.OLEDB.$v;Data Source=$Database;Mode=Read"); break } catch { } }
function Rows($sql) { $rs = $c.Execute($sql); $out = @(); while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; return $out }
$ids = @(Rows "select ProductTypeDetailID from def_ProductTypeDetails where ProductTypeDetailName = 'Schedule Cut Date'" | ForEach-Object { $_.ProductTypeDetailID })
$lo = (Get-Date).Date.AddDays(-14).ToString("MM/dd/yyyy"); $hi = (Get-Date).Date.AddDays(42).ToString("MM/dd/yyyy")
$orders = Rows "select distinct ps.OrderID from ProductsSelected as ps inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID where ps.ProductTypeID = 1 and d.ProductTypeDetailID in ($($ids -join ',')) and d.ProductTypeDetailValue_Text <> '' and d.ProductTypeDetailValue_DateTime >= #$lo# and d.ProductTypeDetailValue_DateTime < #$hi#"
$n = 0; $dealer = 0
foreach ($o in $orders) {
  $r = @(Rows "select o.OrderNo, e.LastName, e.FirstName, e.ClientID from Orders as o inner join Estimates as e on e.EstimateID = o.EstimateID where o.OrderID = $($o.OrderID)")[0]
  if (-not $r) { continue }; $n++
  $first = "$($r.FirstName)".Trim(); $last = "$($r.LastName)".Trim()
  if ($first -notmatch '^\d+[A-Za-z]?$') { continue }; $dealer++
  if ($last -cmatch '^[A-Z]{2,5}\s') { continue }
  $client = ""
  if ("$($r.ClientID)" -ne "") { try { $cl = @(Rows "select * from Clients where ClientID = $($r.ClientID)")[0]; $client = (($cl.Keys | Where-Object { $_ -match 'Name|Code' } | Sort-Object | ForEach-Object { "$_=$($cl[$_])" }) -join "; ") } catch { $client = "(Clients not read: $($_.Exception.Message))" } }
  "NO CODE  order $($r.OrderNo) | $last, $first | $client"
}
"Checked $n orders on the cut schedule window, $dealer dealer jobs."
$c.Close()
