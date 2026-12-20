# =====================================================================
#  GIDC  ·  Production schedule probe, READ ONLY   (Tools 3.18, step 1)
#
#  Andrew, 14 Dec 2026: replace the paper Cut, Prime, Paint and Packaging
#  schedules on the shop board with a live TV page on the tools site,
#  with a door count per order such as "9/12 CUT".
#
#  Before anything is built this answers:
#    1. Which door production statuses exist (def_DoorProductionStatus).
#    2. Whether the shop sets them today: how many door lines on recent
#       scheduled orders sit at each status.
#    3. Whether the status is per door line (DoorOrders) or per door
#       (DoorOrderPanels), and whether anything records WHEN it changed.
#    4. How the printed "# of Panels" is counted, by finding the queries
#       behind the Cut / Prime / Paint / Packaging reports in the front
#       end, and by checking order by order against the 26 Oct Cut sheet
#       on the board (total 63 panels).
#    5. Which columns could tell a fast sync that something changed.
#
#  Mode=Read on the back end. The front end is COPIED to a temp folder
#  and only its saved query text is read through DAO; Access itself is
#  never started, so no form, macro or startup code can run.
#  Saves production-schedule-probe.txt beside itself. Order numbers and
#  counts, plus the first few rows of any install or truck table (those can
#  hold a customer name and town). No prices.
# =====================================================================
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $Versions = "\\SVR-GDDC\GIDC Database\Front End - Versions",
  [string] $CheckDay = "2026-10-26"
)
$ErrorActionPreference = "Stop"
$here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$outPath = Join-Path $here "production-schedule-probe.txt"
$out = New-Object System.Collections.Generic.List[string]
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c; $out.Add([string]$m) }
function Head($m) { $out.Add(""); Say ("==== " + $m + " ====") "Cyan" }
function Save { [System.IO.File]::WriteAllLines($outPath, $out) }

if (-not (Test-Path -LiteralPath $Database)) { Say "Cannot see $Database"; Save; exit 1 }
$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) {
  try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
}
if (-not $opened) { Say "Could not open the database read only."; Save; exit 1 }
Say ("Opened read only at {0:yyyy-MM-dd HH:mm}" -f (Get-Date)) "Green"

function Show($v) {
  if ($v -eq $null -or $v -is [System.DBNull]) { return "" }
  if ($v -is [datetime]) { return $v.ToString("yyyy-MM-dd HH:mm") }
  return ([string]$v -replace "[\r\n]+", " ")
}
function Rows($sql, $indent = "   ") {
  try {
    $rs = $cn.Execute($sql)
    $names = @(); for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $names += [string]$rs.Fields.Item($i).Name }
    Say ($indent + ($names -join " | "))
    $n = 0
    while (-not $rs.EOF -and $n -lt 400) {
      $vals = @(); for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $vals += Show $rs.Fields.Item($i).Value }
      Say ($indent + ($vals -join " | "))
      $rs.MoveNext(); $n++
    }
    $rs.Close()
    if ($n -eq 0) { Say ($indent + "(no rows)") }
  } catch { Say ($indent + "QUERY FAILED: " + $_.Exception.Message) }
}
function Columns($table) {
  try {
    $rs = $cn.Execute("select * from [$table] where 1=0")
    $c = @(); for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $f = $rs.Fields.Item($i); $c += ("{0} ({1})" -f $f.Name, $f.Type) }
    $rs.Close()
    Say ("   " + $table + ": " + ($c -join ", "))
  } catch { Say ("   " + $table + ": cannot read (" + $_.Exception.Message + ")") }
}

# ---- 1. the status lists ------------------------------------------------
Head "1. Door production statuses"
Rows "select * from def_DoorProductionStatus order by SortOrder"
Head "1b. Door order statuses"
Rows "select * from def_DoorOrderStatus"
Head "1c. Order statuses"
Rows "select * from def_OrderStatus"

# ---- the schedule date ids ---------------------------------------------
Head "Production date names (def_ProductTypeDetails)"
Rows "select ProductTypeDetailID, ProductTypeID, ProductTypeDetailName from def_ProductTypeDetails order by ProductTypeDetailID"
$names = @("Schedule Cut Date", "Scheduled Prime Date", "Scheduled Paint Date", "Packaging Date")
$ids = @{}
foreach ($nm in $names) {
  $ids[$nm] = @()
  $rs = $cn.Execute("select ProductTypeDetailID from def_ProductTypeDetails where ProductTypeDetailName = '$nm'")
  while (-not $rs.EOF) { $ids[$nm] += [int]$rs.Fields.Item(0).Value; $rs.MoveNext() }
  $rs.Close()
  Say ("   {0}: ids {1}" -f $nm, ($ids[$nm] -join ","))
}
$cutIds = ($ids["Schedule Cut Date"] -join ",")
# No VBA functions over OLEDB (no Date, Format, DateAdd), so every date is
# worked out here and written into the SQL as a literal.
function D($days) { return "#" + (Get-Date).Date.AddDays($days).ToString("yyyy-MM-dd") + "#" }
$checkNext = "#" + ([datetime]$CheckDay).AddDays(1).ToString("yyyy-MM-dd") + "#"
function Tally($sql, $keys, $indent = "      ") {
  # groups rows in PowerShell; $keys are a function of the row turning it into a label
  $t = @{}
  try {
    $rs = $cn.Execute($sql)
    while (-not $rs.EOF) { $k = & $keys $rs; if ($t.ContainsKey($k)) { $t[$k]++ } else { $t[$k] = 1 }; $rs.MoveNext() }
    $rs.Close()
    if (-not $t.Count) { Say ($indent + "(no rows)") }
    foreach ($k in ($t.Keys | Sort-Object)) { Say ("{0}{1}  ->  {2}" -f $indent, $k, $t[$k]) }
  } catch { Say ($indent + "QUERY FAILED: " + $_.Exception.Message) }
}
$allIds = (@($names | ForEach-Object { $ids[$_] }) | ForEach-Object { $_ }) -join ","

# ---- 2. columns ----------------------------------------------------------
Head "2. Columns (name and ADO type; 7 or 135 = date)"
foreach ($t in @("Orders", "DoorOrders", "DoorOrderPanels", "ProductsSelected", "ProductsSelectedDetails")) { Columns $t }

Head "2b. Any table or column about production, status history, cut, panel, modified"
$schema = $cn.OpenSchema(4)   # adSchemaColumns
$hits = @{}
while (-not $schema.EOF) {
  $t = [string]$schema.Fields.Item("TABLE_NAME").Value
  $c = [string]$schema.Fields.Item("COLUMN_NAME").Value
  if (-not $t.StartsWith("MSys") -and ($t + " " + $c) -match '(?i)produc|history|hist|log|cut|panel|modif|changed|updated|stamp|scan|station|install|truck|vehicle|van|crew|appoint|calendar|schedul') {
    if (-not $hits.ContainsKey($t)) { $hits[$t] = @() }
    $hits[$t] += $c
  }
  $schema.MoveNext()
}
$schema.Close()
foreach ($t in ($hits.Keys | Sort-Object)) { Say ("   {0}: {1}" -f $t, ($hits[$t] -join ", ")) }

# ---- 3. is the status used ---------------------------------------------
Head "3. Door lines by production status, orders with a cut date in the last 90 days or next 60"
$recent = "select ps.OrderID from ProductsSelected as ps inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
           where d.ProductTypeDetailID in ($cutIds) and d.ProductTypeDetailValue_DateTime >= $(D -90) and d.ProductTypeDetailValue_DateTime <= $(D 60)"
Rows "select DoorProductionStatusID, count(*) as DoorLines, sum(DoorQuantity) as Doors from DoorOrders where OrderID in ($recent) group by DoorProductionStatusID"
Head "3b. Same, by month of the cut date (is it kept up to date over time?)"
Tally "select d.ProductTypeDetailValue_DateTime as CutDay, o.DoorProductionStatusID as St
      from (DoorOrders as o inner join ProductsSelected as ps on ps.OrderID = o.OrderID)
           inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
      where d.ProductTypeDetailID in ($cutIds) and d.ProductTypeDetailValue_DateTime >= $(D -180)" {
  param($r) ("cut {0:yyyy-MM}  status {1}" -f [datetime]$r.Fields.Item("CutDay").Value, (Show $r.Fields.Item("St").Value)) }
Head "3c. Orders where door lines on ONE order sit at different statuses (shows per line use)"
Rows "select top 30 OrderID, count(*) as DoorLines, min(DoorProductionStatusID) as LowStatus, max(DoorProductionStatusID) as HighStatus
      from DoorOrders where OrderID in ($recent) group by OrderID having min(DoorProductionStatusID) <> max(DoorProductionStatusID) order by OrderID desc"

# ---- 4. panel count against the board -----------------------------------
Head "4. Cut schedule for $CheckDay, order by order (board says 63 panels total)"
Rows "select o.OrderNo, o.OrderID,
         (select sum(x.DoorQuantity) from DoorOrders as x where x.OrderID = o.OrderID) as SumDoorQuantity,
         (select count(*) from DoorOrders as x where x.OrderID = o.OrderID) as DoorLines,
         (select count(*) from DoorOrderPanels as p inner join DoorOrders as x on x.DoorOrderID = p.DoorOrderID where x.OrderID = o.OrderID) as PanelRows,
         (select count(*) from DoorOrders as x where x.OrderID = o.OrderID and x.DoorProductTypeID = 1) as InteriorLines
      from Orders as o
      where o.OrderID in (select ps.OrderID from ProductsSelected as ps inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
                          where d.ProductTypeDetailID in ($cutIds) and d.ProductTypeDetailValue_DateTime >= #$CheckDay# and d.ProductTypeDetailValue_DateTime < $checkNext)
      order by o.OrderNo"
Head "4b. One recent door line and its panel rows in full (what a panel row is)"
Rows "select top 3 * from DoorOrders where OrderID in ($recent) and DoorQuantity > 1 order by DoorOrderID desc"
Rows "select top 8 p.* from DoorOrderPanels as p where p.DoorOrderID in (select top 3 DoorOrderID from DoorOrders where OrderID in ($recent) and DoorQuantity > 1 order by DoorOrderID desc)"

# ---- 5. the next two weeks, every step ------------------------------------
Head "5. Next 14 days: orders, door lines and doors per step per day"
foreach ($nm in $names) {
  if (-not $ids[$nm].Count) { continue }
  Say ("   -- " + $nm)
  Tally ("select d.ProductTypeDetailValue_DateTime as Dy
         from ProductsSelected as ps inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
         where d.ProductTypeDetailID in (" + ($ids[$nm] -join ",") + ") and d.ProductTypeDetailValue_DateTime >= $(D -1) and d.ProductTypeDetailValue_DateTime <= $(D 14)") {
    param($r) ("{0:yyyy-MM-dd ddd} orders" -f [datetime]$r.Fields.Item("Dy").Value) }
}
Head "5b. Do the date rows carry a time or anyone who changed them?"
Rows "select top 5 d.* from ProductsSelectedDetails as d where d.ProductTypeDetailID in ($allIds) and d.ProductTypeDetailValue_DateTime >= $(D -3) order by d.ProductTypeDetailValue_DateTime desc"

# ---- 5c. installation by truck (Andrew 14 Dec: GMC 1, GMC 2, Ford, Muffin)
Head "5c. Anything naming the trucks"
$schema = $cn.OpenSchema(20)   # adSchemaTables
$tables = @()
while (-not $schema.EOF) {
  $tn = [string]$schema.Fields.Item("TABLE_NAME").Value
  if ([string]$schema.Fields.Item("TABLE_TYPE").Value -eq "TABLE" -and -not $tn.StartsWith("MSys")) { $tables += $tn }
  $schema.MoveNext()
}
$schema.Close()
foreach ($tn in $tables) {
  if ($tn -notmatch '(?i)install|truck|vehicle|van|crew|appoint|calendar|schedul|def_') { continue }
  try {
    $rs = $cn.Execute("select * from [$tn] where 1=0"); $txt = @()
    for ($i = 0; $i -lt $rs.Fields.Count; $i++) { if (@(8,129,130,200,201,202,203) -contains $rs.Fields.Item($i).Type) { $txt += $rs.Fields.Item($i).Name } }
    $rs.Close()
    foreach ($c in $txt) {
      $rs = $cn.Execute("select count(*) from [$tn] where [$c] like '%GMC%' or [$c] like '%Muffin%' or [$c] like '%Ford%'")
      $hit = $rs.Fields.Item(0).Value; $rs.Close()
      if ($hit -gt 0) { Say ("   {0}.{1}: {2} rows mention GMC, Ford or Muffin" -f $tn, $c, $hit); Rows ("select top 12 * from [$tn] where [$c] like '%GMC%' or [$c] like '%Muffin%' or [$c] like '%Ford%'") "      " }
    }
  } catch { }
}
Head "5d. Install tables in full (first rows of anything named install, truck, appointment or calendar)"
foreach ($tn in $tables) {
  if ($tn -notmatch '(?i)install|truck|vehicle|crew|appoint|calendar') { continue }
  Say ("   -- " + $tn); Columns $tn
  Rows ("select top 5 * from [$tn]") "      "
}

$cn.Close()

# ---- 6. the report queries in the front end --------------------------------
Head "6. Front end queries about the schedules (report record sources included)"
try {
  $pick = Get-ChildItem -LiteralPath $Versions -Recurse -File -Filter "*.accdb" -ErrorAction SilentlyContinue |
          Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $pick) { throw "no front end under $Versions" }
  Say ("   Front end: {0} (saved {1:yyyy-MM-dd})" -f $pick.FullName, $pick.LastWriteTime)
  $work = Join-Path $env:TEMP ("gidc-sched-probe-" + (Get-Date -Format "yyyyMMddHHmmss"))
  New-Item -ItemType Directory -Path $work -Force | Out-Null
  $copy = Join-Path $work "copy.accdb"
  Copy-Item -LiteralPath $pick.FullName -Destination $copy -Force
  $dbe = $null
  foreach ($p in @("DAO.DBEngine.120", "DAO.DBEngine.160")) { try { $dbe = New-Object -ComObject $p; break } catch { } }
  if (-not $dbe) { throw "DAO is not available in this PowerShell (try the 32 bit one)" }
  $db = $dbe.OpenDatabase($copy, $false, $true)
  $n = 0
  foreach ($qd in $db.QueryDefs) {
    $qn = [string]$qd.Name; $sql = [string]$qd.SQL
    if (($qn + " " + $sql) -match '(?i)sched|cut|prime|paint|packag|panel|production') {
      $out.Add(""); $out.Add("   ----- " + $qn); $out.Add($sql); $n++
    }
  }
  $reports = @()
  foreach ($d in $db.Containers.Item("Reports").Documents) { $reports += [string]$d.Name }
  Say ("   {0} matching queries written to the file. Reports: {1}" -f $n, ($reports -join ", "))
  $db.Close()
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
} catch { Say ("   Could not read the front end: " + $_.Exception.Message) }

Save
Say ""
Say "Saved $outPath" "Green"
