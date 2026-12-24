# =====================================================================
#  GIDC  ·  Phase 1 jamb install probe 2   (READ ONLY, 24 Dec 2026)
#  What a Revisit booking changes on the order (order status), and where
#  Access's Outlook items go (calendar emails, Outlook status), plus any
#  table that looks like an email template. Mode=Read, nothing written or
#  sent. Prints counts, statuses, ids and email DOMAINS only.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Day($v) { if (Blank $v) { return "" }; return ([datetime]$v).ToString("yyyy-MM-dd", $inv) }
$cn = New-Object -ComObject ADODB.Connection; $ok = $false
foreach ($ver in @("16.0", "12.0")) { if ($ok) { break }; try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $ok = $true } catch { } }
if (-not $ok) { throw "Could not open $Database read only" }
function Rows($sql) { $out = New-Object System.Collections.Generic.List[object]; $rs = $cn.Execute($sql)
  while (-not $rs.EOF) { $h = [ordered]@{}; for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }; $out.Add($h); $rs.MoveNext() }
  $rs.Close(); return , $out }
try {
  $os = @{}; foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $os[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }
  "== order statuses: " + (($os.Keys | Sort-Object | ForEach-Object { "$_=" + $os[$_] }) -join ", ")
  "== open orders with a revisit booked today or later, by status and whether an install date is set"
  (Rows "select OrderStatusID, iif(InstallBookedDate is null,'no install date','install date') as I, count(*) as N from Orders where RevisitBookedDate >= Date() group by OrderStatusID, iif(InstallBookedDate is null,'no install date','install date')").ToArray() |
    ForEach-Object { "   {0,4}  {1,-28} {2}" -f $_["N"], $os[[int]$_["OrderStatusID"]], $_["I"] }
  "== orders with a revisit booked BEFORE their install date (last 18 months)"
  (Rows "select OrderNo, OrderStatusID, RevisitBookedDate, InstallBookedDate from Orders where RevisitBookedDate >= DateAdd('m',-18,Date()) and InstallBookedDate > RevisitBookedDate order by RevisitBookedDate").ToArray() |
    ForEach-Object { "   order {0} revisit {1} install {2} status now {3}" -f (Str $_["OrderNo"]), (Day $_["RevisitBookedDate"]), (Day $_["InstallBookedDate"]), $os[[int]$_["OrderStatusID"]] }
  "== orders with a revisit booked and NO install date (last 18 months)"
  (Rows "select OrderNo, OrderStatusID, RevisitBookedDate from Orders where RevisitBookedDate >= DateAdd('m',-18,Date()) and InstallBookedDate is null").ToArray() |
    ForEach-Object { "   order {0} revisit {1} status now {2}" -f (Str $_["OrderNo"]), (Day $_["RevisitBookedDate"]), $os[[int]$_["OrderStatusID"]] }
  "== truck appointments last 6 months: calendar email domain, Outlook status"
  (Rows "select ApptCalendarName, ApptCalendarEmail, OutlookApptStatus, AutoApptID from Appointments where ApptCalendarTableName='def_Trucks' and ApptDateTime >= DateAdd('m',-6,Date())").ToArray() |
    Group-Object { "auto=" + (Str $_["AutoApptID"]) + " cal=" + (Str $_["ApptCalendarName"]) + " email@" + ((Str $_["ApptCalendarEmail"]) -replace '^.*@', '') + " outlook=" + (Str $_["OutlookApptStatus"]) } |
    Sort-Object Name | ForEach-Object { "   {0,5}  {1}" -f $_.Count, $_.Name }
  "== def_Trucks"
  foreach ($r in (Rows "select * from def_Trucks")) { "   " + (($r.Keys | ForEach-Object { $v = Str $r[$_]; if ($v -match '@') { $v = '...@' + ($v -replace '^.*@', '') }; "$_=$v" }) -join " | ") }
  "== tables whose name looks like email, template, letter or outlook"
  $rs = $cn.OpenSchema(20); while (-not $rs.EOF) { $n = $rs.Fields.Item("TABLE_NAME").Value; $t = $rs.Fields.Item("TABLE_TYPE").Value
    if ($t -eq "TABLE" -and $n -match '(?i)mail|templ|letter|outlook|notif|message') { "   " + $n + "  rows=" + (Rows "select count(*) as N from [$n]")[0]["N"] }; $rs.MoveNext() }; $rs.Close()
  "== def_AutoEmail (every column; long text cut at 400)"
  foreach ($r in (Rows "select * from def_AutoEmail")) { "   " + (($r.Keys | ForEach-Object { $v = Str $r[$_]; if ($v.Length -gt 400) { $v = $v.Substring(0, 400) + "..." }; "$_=" + ($v -replace "[\r\n]+", " / ") }) -join " | ") }
} finally { $cn.Close() }
""
"Read only. Nothing was changed or sent."
