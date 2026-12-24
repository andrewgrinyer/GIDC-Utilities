# =====================================================================
#  GIDC  ·  Write To Access server program   (dealer portal 2.33, 19 Dec 2026)
#
#  Andrew, 11 Dec 2026, map approved 19 Dec: an admin button on a dealer
#  portal order writes it straight into Access (docs/dealer-order-to-access-map.md).
#  The portal works out every value and puts the plan in a queue. This
#  program runs all the time on SVR-GDDC and is the only thing that writes.
#
#  HOW IT WRITES (Andrew, 16 Dec: "super careful about data corruption ...
#  moved from supabase to the server in one move and then written into that
#  database. Not written into the database over an internet connection.")
#
#   1. Takes ONE queued plan from Supabase and saves it to a file on this
#      server (C:\GIDC\access-write\incoming), checks the file reads back
#      whole (same SHA-256), and works only from the file from then on.
#      No internet connection is open while Access is written.
#   2. Copies Grinyer_be.accdb (C:\GIDC\access-write\backups, last 20).
#   3. Opens Access by its LOCAL path on this server's own disk, never the
#      share, and writes the whole order in ONE transaction: everything
#      goes in, or nothing does.
#   4. Reads every row back inside the transaction and compares it with the
#      plan before committing; then opens Access again read only and counts
#      the rows once more. Only then does it report Written.
#   5. Logs every row it made (C:\GIDC\access-write\writes.csv), so an order
#      can be taken back out.
#
#  WHAT IT WRITES
#   New dealer order: Clients, Contacts, Addresses, Estimates (Sold),
#   ProductsSelectedList "Doors", ProductsSelected + its detail rows (the
#   same ids and ticks the office's last dealer estimate has), Orders
#   (To Be Ordered), then the doors.
#   Grinyer order: only the doors, into the job it is linked to, and only
#   if that job has no doors yet.
#   Doors: DoorOrders (one per line) and DoorOrderPanels (one per door).
#   Door type, style and paint numbers are checked against Access's own
#   lists; a line that cannot be matched stops the whole order (nothing is
#   written) with a message that says which door and why.
#
#  FOLDERS AND ORDER FORM (portal 2.41, Andrew 20 Dec 2026)
#   The Access front end used to make the customer's folders when an order
#   went to Sold; orders written here skip it. So for a DEALER order written
#   into LIVE Access this program makes both folders, the way the office's
#   own are named, and copies in the order form as it stood when accepted:
#     estimate folder  Customer Quotations\<year>\<M Month>\<Last Name, First Name - address>
#     sold folder      Customer Orders\<year>\<M Month>\<same name>   (order form goes here,
#                      with the dealer's own Proliner .prld and .xml from the portal order)
#   Grinyer orders already have their folders: nothing is made or copied.
#   A folder that already exists is used (found the way the PRLD robot finds
#   it, its finder in gidc-prld-common.ps1 copied beside this program). The form is downloaded to this server's disk first
#   (C:\GIDC\access-write\orderforms), before Access is opened. A form that
#   cannot be fetched or saved never changes what was written into Access:
#   the result just says why. The TEST copy never touches the real folders.
#
#  It also reads each dealer's street, city, province and phone off their
#  last Deal Doors estimate (read only, every 10 minutes) for the portal's
#  preview.
#
#  START HERE
#    See what it would do with one plan file, writing a COPY of Access:
#      .\gidc-access-write.ps1 -PlanFile plan.json -TestDatabase C:\GIDC\access-write\test\Grinyer_be-copy.accdb
#    Read dealer details only, never take a job:
#      .\gidc-access-write.ps1 -NoWrite -Once
#    Run for ever (the server job):
#      .\gidc-access-write.ps1
#
#  Needs the same GIDC_KPI_KEY as the other syncs, sql/access-write.sql and
#  the access-write-sync edge function.
# =====================================================================

[CmdletBinding()]
param(
  [string] $Database      = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",        # read only
  [string] $WriteDatabase = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",   # write, local disk only
  [string] $TestDatabase  = "",          # write this copy instead (and read it too)
  [string] $PlanFile      = "",          # write one plan from a file, no Supabase
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $WorkDir = "C:\GIDC\access-write",
  [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders",   # portal 2.41: order form into the order folder
  [string] $QuotesRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Quotations", # portal 2.41: the estimate folder
  [string] $LogDir  = "C:\GIDC\logs",
  [int] $PollSeconds = 5,
  [int] $DealerMinutes = 10,
  [int] $KeepBackups = 20,
  [switch] $Once,
  [switch] $NoWrite,
  [switch] $NoRun,
  [switch] $FoldersBackfill,     # portal 2.41: order form into the folder for live writes made before it
  [string[]] $BackfillOrderNos = @(),   # only these Access job numbers (Andrew 20 Dec: just CIN Blaske 5308)
  # test only, refused unless -TestDatabase: stop part way inside the transaction
  [int] $FailAfterLines = -1,    # throw, as a dropped connection or error would
  [int] $PauseAfterLines = -1    # wait inside the transaction so the test can kill the program
)

$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
# the PRLD robot's order folder finder (Find-OrderFolder): beside this program, or in the repo
$script:FolderFinder = $null
foreach ($f in @((Join-Path $PSScriptRoot 'gidc-prld-common.ps1'), (Join-Path $PSScriptRoot 'prld-to-xml\gidc-prld-common.ps1'))) {
  if (Test-Path -LiteralPath $f) { . $f; $script:FolderFinder = $f; break }
}
$LiveRead = $Database   # TEST mode still READS live (read only) to find a job made there after the copy
if ($TestDatabase) { $WriteDatabase = $TestDatabase; $Database = $TestDatabase }

function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    Add-Content -LiteralPath (Join-Path $LogDir "access-write.log") -Value ((Get-Date).ToString("s") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Loose($v) { return ((Str $v).ToLowerInvariant() -replace '[^a-z0-9]', '') }

# ---- Access ------------------------------------------------------------------
function Open-Db([string] $path, [switch] $Write) {
  if (-not (Test-Path -LiteralPath $path)) { throw "Cannot see the database at $path" }
  $c = New-Object -ComObject ADODB.Connection
  $mode = if ($Write) { "" } else { ";Mode=Read" }
  foreach ($ver in @("16.0", "12.0")) {
    try { $c.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$path$mode"); return $c } catch { $last = $_ }
  }
  throw "Could not open $path ($($last.Exception.Message))"
}
function Rows($cn, $sql) {
  $out = New-Object System.Collections.Generic.List[object]
  $rs = $cn.Execute($sql)
  while (-not $rs.EOF) {
    $h = @{}
    for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }
    $out.Add($h); $rs.MoveNext()
  }
  $rs.Close()
  return , $out
}
function One($cn, $sql) { $r = Rows $cn $sql; if ($r.Count) { return $r[0] } else { return $null } }
# TEST mode only (Andrew 20 Dec, "TST TEST5201"): the TEST copy is a snapshot of live, and
# the jobs written into it since reuse the OrderIDs live has handed out since. So a plan's
# job is checked against live (opened read only): when TEST does not hold the same job
# (same OrderNo and Last Name), live's job and estimate rows are returned so the customer
# can be copied into TEST. $null = TEST holds the same job (or not in TEST mode).
function LiveJob($cn, [int] $id) {
  if (-not $TestDatabase -or $LiveRead -eq $TestDatabase -or -not (Test-Path -LiteralPath $LiveRead)) { return $null }
  $lv = Open-Db $LiveRead
  try {
    $lo = One $lv "select * from Orders where OrderID = $id"
    if (-not $lo) { return $null }
    $le = One $lv "select * from Estimates where EstimateID = $([int]$lo['EstimateID'])"
    if (-not $le) { return $null }
  } finally { $lv.Close() }
  $to = One $cn "select * from Orders where OrderID = $id"
  $te = $(if ($to) { One $cn "select * from Estimates where EstimateID = $([int]$to['EstimateID'])" } else { $null })
  if ($to -and $te -and (Str $to['OrderNo']) -eq (Str $lo['OrderNo']) -and (Str $te['LastName']) -eq (Str $le['LastName'])) { return $null }
  return @{ o = $lo; e = $le }
}
function Tables($cn) {
  $t = @(); $rs = $cn.OpenSchema(20)
  while (-not $rs.EOF) { if ([string]$rs.Fields.Item("TABLE_TYPE").Value -eq "TABLE") { $t += [string]$rs.Fields.Item("TABLE_NAME").Value }; $rs.MoveNext() }
  $rs.Close(); return $t
}
function Columns($cn, $table) {
  $rs = $cn.Execute("select top 1 * from [$table]"); $c = @()
  for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $c += $rs.Fields.Item($i).Name }
  $rs.Close(); return $c
}
# one insert with typed parameters; values that are $null are left out so
# Access fills its own default. Returns the new autonumber.
function Insert($cn, [string] $table, $values) {
  $cols = @(); $vals = @()
  foreach ($k in $values.Keys) { if ($null -ne $values[$k]) { $cols += $k; $vals += , $values[$k] } }
  $cmd = New-Object -ComObject ADODB.Command
  $cmd.ActiveConnection = $cn
  $cmd.CommandText = "insert into [$table] (" + (($cols | ForEach-Object { "[$_]" }) -join ", ") + ") values (" + (($cols | ForEach-Object { "?" }) -join ", ") + ")"
  for ($i = 0; $i -lt $cols.Count; $i++) {
    $v = $vals[$i]
    if ($v -is [bool])          { $p = $cmd.CreateParameter("p$i", 11, 1, 0, $v) }               # adBoolean
    elseif ($v -is [datetime])  { $p = $cmd.CreateParameter("p$i", 7, 1, 0, $v) }                # adDate
    elseif ($v -is [decimal])   { $p = $cmd.CreateParameter("p$i", 6, 1, 0, $v) }                # adCurrency
    elseif ($v -is [int] -or $v -is [long]) { $p = $cmd.CreateParameter("p$i", 3, 1, 0, [int]$v) } # adInteger
    elseif ($v -is [double] -or $v -is [single]) { $p = $cmd.CreateParameter("p$i", 5, 1, 0, [double]$v) } # adDouble
    else { $s = [string]$v; $p = $cmd.CreateParameter("p$i", 202, 1, [Math]::Max(1, $s.Length), $s) } # adVarWChar
    $cmd.Parameters.Append($p)
  }
  [void]$cmd.Execute()
  $id = One $cn "select @@IDENTITY as I"
  return [int]$id["I"]
}

# ---- Supabase ----------------------------------------------------------------
function Api([hashtable] $body, [int] $timeout = 60) {
  $json = $body | ConvertTo-Json -Depth 20 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $h = @{ apikey = $Anon; Authorization = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/access-write-sync" -Headers $h -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec $timeout
}
function Sha([string] $path) {
  $s = [IO.File]::OpenRead($path)
  try { return ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($s)) -replace '-', '').ToLowerInvariant() } finally { $s.Close() }
}

# ---- dealer details (read only) ---------------------------------------------
function Read-Dealers {
  $cn = Open-Db $Database
  try {
    $since = "#" + (Get-Date).AddYears(-2).ToString("MM/dd/yyyy", $inv) + "#"
    $best = @{}
    foreach ($r in (Rows $cn "select EstimateNo, LastName, Address1, City, Province, PhoneNumbers from Estimates where SaleTypeID = 4 and DateTimeCreated >= $since order by EstimateNo")) {
      $code = ((Str $r["LastName"]) -split '\s+')[0]
      if ($code -cnotmatch '^[A-Z]{2,5}$') { continue }
      if (Blank $r["Address1"]) { continue }
      $best[$code] = $r                       # newest wins (ordered by EstimateNo)
    }
    $out = @()
    foreach ($k in $best.Keys) {
      $r = $best[$k]
      $out += @{ dealer_code = $k; street = ((Str $r["Address1"]) -replace '^\s*\d+[A-Za-z]?\s*[-,]?\s*', '').Trim()
                 city = Str $r["City"]; province = Str $r["Province"]; phone = Str $r["PhoneNumbers"]
                 from_estimate_no = $(if (Blank $r["EstimateNo"]) { $null } else { [long]$r["EstimateNo"] }) }
    }
    return , $out
  } finally { $cn.Close() }
}

# ---- backups ---------------------------------------------------------------
function Backup($jobId) {
  $dir = Join-Path $WorkDir "backups"
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $to = Join-Path $dir ("Grinyer_be-" + (Get-Date).ToString("yyyyMMdd-HHmmss") + "-job$jobId.accdb")
  Copy-Item -LiteralPath $WriteDatabase -Destination $to
  if ((Get-Item -LiteralPath $to).Length -ne (Get-Item -LiteralPath $WriteDatabase).Length) { throw "The backup copy is not the same size as Access; nothing written." }
  Get-ChildItem -LiteralPath $dir -Filter "Grinyer_be-*.accdb" | Sort-Object Name -Descending | Select-Object -Skip $KeepBackups |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
  return $to
}

# ---- Access's own lists --------------------------------------------------------
# Names of the lists are found by looking (the door style and colour lists
# are named in the template's own sheets "Door Styles" and "def_DoorColours").
function Find-Table($all, [string[]] $names) { foreach ($n in $names) { if ($all -contains $n) { return $n } }; return $null }
function IdByName($cn, $table, $idCol, $nameCol, [string] $want, [string] $extra = "") {
  $w = Loose $want
  foreach ($r in (Rows $cn "select [$idCol] as I, [$nameCol] as N from [$table] $extra")) { if ((Loose $r["N"]) -eq $w) { return [int]$r["I"] } }
  return $null
}
function Lookups($cn) {
  $all = Tables $cn
  $Lk = @{}
  $Lk.estimateStatus = IdByName $cn "def_EstimateStatus" "EstimateStatusID" "EstimateStatusName" "Sold"
  $Lk.orderStatus    = IdByName $cn "def_OrderStatus" "OrderStatusID" "OrderStatusName" "To Be Ordered"
  $Lk.saleType       = IdByName $cn "def_SaleTypes" "SaleTypeID" "SaleTypeName" "Deal Doors"
  $Lk.leadSource     = IdByName $cn "def_LeadSources" "LeadSourceID" "LeadSourceName" "Whole Sale Dealer"
  $Lk.location       = IdByName $cn "def_Locations" "LocationID" "LocationName" "Mississauga"
  $Lk.andrew         = IdByName $cn "def_Employees" "EmployeeID" "EmployeeFirstName" "Andrew"
  $Lk.ashley         = IdByName $cn "def_Employees" "EmployeeID" "EmployeeFirstName" "Ashley"
  $Lk.productDoors   = IdByName $cn "def_ProductTypes" "ProductTypeID" "ProductTypeName" "Doors"
  $Lk.employees = @{}; foreach ($r in (Rows $cn "select EmployeeID as I, EmployeeFirstName as N from def_Employees")) { $Lk.employees[(Loose $r["N"])] = [int]$r["I"] }
  $t = Find-Table $all @("def_DoorOrderStatus"); if ($t) { $Lk.doorOrderStatus = IdByName $cn $t "DoorOrderStatusID" "DoorOrderStatusName" "Ready to Order" }   # Andrew 19 Dec (the Excel upload gave Incomplete)
  $t = Find-Table $all @("def_DoorProductionStatus"); if ($t) { $Lk.doorProdStatus = IdByName $cn $t "DoorProductionStatusID" "DoorProductionStatusName" "Order Pending" "where ProductTypeID = 1" }
  $Lk.typeTable  = Find-Table $all @("def_DoorTypes", "def_DoorType")
  $Lk.styleTable = Find-Table $all @("def_DoorStyles", "def_DoorStyle")
  $Lk.colourTable = Find-Table $all @("def_DoorColours", "def_DoorColors", "def_PaintColours")
  foreach ($k in @("estimateStatus", "orderStatus", "saleType", "leadSource", "location", "andrew", "ashley", "productDoors", "doorOrderStatus", "doorProdStatus", "typeTable", "styleTable", "colourTable")) {
    if (-not $Lk[$k]) { throw "Access has no '$k' where this program expects it; nothing written." }
  }
  # the lists themselves, keyed by id, with their columns as they are
  $Lk.types = @{};  foreach ($r in (Rows $cn "select * from [$($Lk.typeTable)]"))  { $Lk.types[[int]$r["DoorTypeID"]] = $r }
  $Lk.styles = @{}; foreach ($r in (Rows $cn "select * from [$($Lk.styleTable)]")) { $Lk.styles[[int]$r["DoorStyleID"]] = $r }
  $Lk.colours = @{}; foreach ($r in (Rows $cn "select * from [$($Lk.colourTable)]")) { $Lk.colours[[int]$r["DoorColourID"]] = $r }
  # handles (Andrew 19 Dec): name -> id, from Access's own lists
  $Lk.handleTypes = @{}; foreach ($r in (Rows $cn "select DoorHandleTypeID as I, DoorHandleType as N from def_DoorHandleTypes")) { $Lk.handleTypes[(Loose $r["N"])] = [int]$r["I"] }
  $Lk.handleGroups = @{}; foreach ($r in (Rows $cn "select DoorHandleStyleID as I, DoorHandleStyle as N from def_DoorHandleStyles")) { $Lk.handleGroups[(Loose $r["N"])] = [int]$r["I"] }
  $Lk.handles = @{}; foreach ($r in (Rows $cn "select DoorHandleID as I, DoorHandle as N from def_DoorHandles")) { $Lk.handles[(Loose $r["N"])] = [int]$r["I"] }
  $Lk.trims = @{}; foreach ($r in (Rows $cn "select DoorTrimStyleID as I, DoorTrimStyle as N from def_DoorTrimStyles")) { $Lk.trims[(Loose $r["N"])] = [int]$r["I"] }
  $Lk.finishes = @{}; foreach ($r in (Rows $cn "select DoorHandleFinishID as I, DoorHandleFinish as N from def_DoorHandleFinishes")) { $Lk.finishes[(Loose $r["N"])] = [int]$r["I"] }
  $Lk.customColour = IdByName $cn "def_DoorColours" "DoorColourID" "DoorColourName" "Custom Colour"
  return $Lk
}
# a name off a list -> its id; "" -> 0; a name Access does not have -> $null
function ById($map, $name) { $n = Loose $name; if (-not $n) { return 0 }; if ($map.ContainsKey($n)) { return $map[$n] }; return $null }
# a Glissade colour of one kind (DoorFrameColour, DoorInsertType, DoorInsertColour) for one product type
function GdlColour($Lk, [int] $prod, [string] $flag, [string] $name) {
  $n = Loose $name; if (-not $n) { return 0 }
  foreach ($id in $Lk.colours.Keys) {
    $r = $Lk.colours[$id]
    if ([int]$r["DoorProductTypeID"] -eq $prod -and (B $r[$flag]) -and (Loose $r["DoorColourName"]) -eq $n) { return [int]$id }
  }
  return $null
}
function StyleName($row) {
  foreach ($k in @("DoorStyleMktgName")) { if ($row.ContainsKey($k) -and -not (Blank $row[$k])) { return Str $row[$k] } }
  return ""
}
function ColourName($row) {
  return Str $row["DoorColourName"]
}
function Resolve-Style($Lk, $line) {
  $hint = [int]$line.styleIdHint
  if ($hint -gt 0 -and $Lk.styles.ContainsKey($hint)) { return $hint }
  $w = Loose $line.style
  foreach ($id in $Lk.styles.Keys) {
    $r = $Lk.styles[$id]
    foreach ($k in @("DoorStyleMktgName", "DoorStyleMfgName")) { if ($r.ContainsKey($k) -and (Loose $r[$k]) -eq $w -and $w) { return [int]$id } }
  }
  return $null
}
function Resolve-Colour($Lk, $line) {
  $hint = [int]$line.paintIdHint
  if ($hint -gt 0 -and $Lk.colours.ContainsKey($hint)) { return $hint }
  $w = Loose $line.paint
  foreach ($id in $Lk.colours.Keys) { if ($w -and (Loose (ColourName $Lk.colours[$id])) -eq $w) { return [int]$id } }
  return $null
}
# a Doors panel row copied from the template estimate. Ordered (detail 2) is always No
# on a new order (Andrew 20 Dec, CIN Blaske came in Ordered Yes): 1 Yes, 2 No, 3 N/A
function DetailValue($d) {
  if ([int]$d["D"] -eq 2) { return 2 }
  if (Blank $d["C"]) { return $null }
  return [int]$d["C"]
}
function N($v) { if (Blank $v) { return $null }; return [double]$v }
function B($v) { return [bool]($v -eq $true -or "$v" -eq "True") }

# ---- one plan into Access ---------------------------------------------------------
# ---- Accept the Changes (Andrew 20 Dec) -----------------------------------------
# Why a job's doors cannot be rewritten: any door ordered, cut or further along.
# Read only; returns one sentence per reason.
function Busy-Lines($cn, $Lk, $o, $old) {
  $out = @()
  $okProd = @("", "orderpending", "pending", "incomplete")
  $okOrder = @("", "incomplete", "readytoorder", "tobeordered", "pending")
  $prodNames = @{}; foreach ($r in (Rows $cn "select DoorProductionStatusID as I, DoorProductionStatusName as N from def_DoorProductionStatus")) { $prodNames[[int]$r["I"]] = Str $r["N"] }
  $ordNames = @{}; foreach ($r in (Rows $cn "select DoorOrderStatusID as I, DoorOrderStatusName as N from def_DoorOrderStatus")) { $ordNames[[int]$r["I"]] = Str $r["N"] }
  foreach ($l in $old) {
    $pn = $(if (Blank $l["DoorProductionStatusID"]) { "" } else { $prodNames[[int]$l["DoorProductionStatusID"]] })
    $on = $(if (Blank $l["DoorOrderStatusID"]) { "" } else { $ordNames[[int]$l["DoorOrderStatusID"]] })
    if ($okProd -notcontains (Loose $pn)) { $out += "Door $(Str $l['DoorOpeningNumber']) is already $pn in Access" }
    elseif ($okOrder -notcontains (Loose $on)) { $out += "Door $(Str $l['DoorOpeningNumber']) is already $on in Access" }
  }
  $ordered = One $cn ("select d.ProductTypeDetailValue_Checkbox as V from ProductsSelectedDetails as d inner join ProductsSelected as ps on ps.ProductSelectedID = d.ProductSelectedID " +
                      "where ps.EstimateID = $([int]$o['EstimateID']) and ps.ProductTypeID = $($Lk.productDoors) and d.ProductTypeDetailID = 2")
  if ($ordered -and -not (Blank $ordered["V"]) -and [int]$ordered["V"] -eq 1) { $out += "the job's Doors are ticked Ordered (Yes) in Access" }
  if ($o.ContainsKey("SupplierOrderDoors") -and (B $o["SupplierOrderDoors"])) { $out += "the job's door supplier order has been made in Access" }
  return $out
}
# What changed, door by door, between the job's old lines and the new ones. Each item:
# opening, change (added, removed, changed), location, fields (label, was, now), text.
function Diff-Lines($cn, $Lk, $old, $oldPanels, $new, $newPanels) {
  $nm = @{}
  $nm.type = @{};   foreach ($k in $Lk.types.Keys) { $nm.type[[int]$k] = Str $Lk.types[$k]["DoorType"] }
  $nm.colour = @{}; foreach ($k in $Lk.colours.Keys) { $nm.colour[[int]$k] = Str $Lk.colours[$k]["DoorColourName"] }
  $nm.style = @{};  foreach ($k in $Lk.styles.Keys) { $nm.style[[int]$k] = $(if (StyleName $Lk.styles[$k]) { StyleName $Lk.styles[$k] } else { Str $Lk.styles[$k]["DoorStyleMfgName"] }) }
  foreach ($t in @(@("htype", "def_DoorHandleTypes", "DoorHandleTypeID", "DoorHandleType"), @("hstyle", "def_DoorHandleStyles", "DoorHandleStyleID", "DoorHandleStyle"),
                   @("handle", "def_DoorHandles", "DoorHandleID", "DoorHandle"), @("trim", "def_DoorTrimStyles", "DoorTrimStyleID", "DoorTrimStyle"),
                   @("finish", "def_DoorHandleFinishes", "DoorHandleFinishID", "DoorHandleFinish"))) {
    $m = @{}; foreach ($r in (Rows $cn "select [$($t[2])] as I, [$($t[3])] as N from [$($t[1])]")) { $m[[int]$r["I"]] = Str $r["N"] }; $nm[$t[0]] = $m
  }
  $fields = @(
    @("Location", "DoorLocation", "s"), @("Door Type", "DoorTypeID", "type"), @("Door Core", "DoorCore", "s"), @("Order Slab Thickness", "DoorOrderThickness", "s"),
    @("Quantity of Doors", "DoorQuantity", "n"), @("Opening Width", "DoorOpeningWidth", "n"), @("Opening Height", "DoorOpeningHeight", "n"),
    @("Manual Door Width", "DoorWidthManual", "n"), @("Manual Door Height", "DoorHeightManual", "n"),
    @("Order Slab Width", "DoorOrderWidth", "n"), @("Order Slab Height", "DoorOrderHeight", "n"),
    @("Blank Width", "DoorResizedWidth", "n"), @("Blank Height", "DoorResizedHeight", "n"),
    @("Panel Cut Width", "DoorPanelCutWidth", "n"), @("Panel Cut Height", "DoorPanelCutHeight", "n"), @("Overlap", "DoorOrderOverlap", "n"),
    @("Style", "DoorStyleModelList", "s"), @("Paint Colour", "DoorPaintColourName", "s"),
    @("Frame Colour", "DoorFrameColourID", "colour"), @("Insert", "DoorInsertTypeID", "colour"), @("Insert Colour", "DoorInsertColourID", "colour"),
    @("Handle Type", "DoorHandleTypeID", "htype"), @("Handle Style", "DoorHandleStyleID", "hstyle"), @("Handle", "DoorHandleID", "handle"),
    @("Trim Style", "DoorTrimStyleID", "trim"), @("Handle Finish", "DoorHandleFinishID", "finish"),
    @("Hinge Quantity", "DoorHingeQuantity", "n"), @("Hinge Size", "DoorHingeSize", "n"), @("Hinge Radius", "DoorHingeRadius", "n"),
    @("Jamb", "DoorJamb", "b"), @("Jamb Thickness", "DoorJambThickness", "s0"), @("Router and Stop", "DoorRouterStop", "b"), @("ReRail", "DoorReRail", "b"), @("ReStile", "DoorReStile", "b"),
    @("Cut on Router", "DoorCutOnRouter", "b"), @("Bore Handle Hole", "DoorBoreHandleHole", "b"), @("Mag Catch", "DoorMagCatch", "b"),
    @("Astragal", "DoorAstragal", "b"), @("Flush Bolt", "DoorFlushBolt", "b"), @("Barn Track", "DoorBarnTrack", "b"),
    @("Add Pine", "DoorAddPine", "b"), @("Add Floor Strip", "DoorAddFloorStrip", "b"), @("Bump Stops", "DoorBumpStops", "b"),
    @("Bump Stop Left", "DoorBumpStopLength_L", "n"), @("Bump Stop Right", "DoorBumpStopLength_R", "n"), @("Valance Length", "DoorValanceLength", "n"),
    @("# of Tracks", "DoorTrackNumber", "n"), @("# of Floor Guides", "DoorFloorGuideNumber", "n"), @("# of Finger Pulls", "DoorFingerPullNumber", "n"),
    @("Roller Sets", "DoorRollerSetNumber", "n"), @("Custom Note", "DoorNote", "s"))
  $fmt = {
    param($row, $col, $how)
    if (-not $row.ContainsKey($col)) { return "" }
    $v = $row[$col]
    switch ($how) {
      "b" { if (B $v) { return "Yes" } else { return "No" } }
      "n" { if ((Blank $v) -or [double]$v -eq 0) { return "" }; return ([Math]::Round([double]$v, 4)).ToString($inv) }
      "s0" { $t = Str $v; if ($t -eq "0") { return "" }; return $t }
      "s" { return (Str $v) }
      default { if ((Blank $v) -or [int]$v -eq 0) { return "" }; $id = [int]$v; if ($nm[$how].ContainsKey($id)) { return $nm[$how][$id] }; return "#$id" }
    }
  }
  $doors = {
    param($panels)
    $bits = New-Object System.Collections.Generic.List[string]
    foreach ($q in $(if ($null -eq $panels) { ,@() } else { $panels })) {
      if ($null -eq $q) { continue }
      $t = (Str $q["DoorNumber"]) + (Str $q["DoorPosition"])
      if (B $q["DoorActive"]) { $t += " Active" }
      if (B $q["DoorPin"]) { $t += " Pin" }
      if (-not (Blank $q["DoorStyleID"])) { $sk = [int]$q["DoorStyleID"]; if ($nm.style.ContainsKey($sk)) { $t += " " + $nm.style[$sk] } }
      $bits.Add($t)
    }
    return ($bits.ToArray() -join ", ")
  }
  $keyed = {
    param($rows)
    $h = [ordered]@{}; $seen = @{}
    foreach ($r in $rows) {
      $n = Str $r["DoorOpeningNumber"]; $seen[$n] = 1 + [int]$seen[$n]
      $h[$(if ($seen[$n] -gt 1) { "$n#$($seen[$n])" } else { $n })] = $r
    }
    return $h
  }
  $ko = & $keyed $old; $kn = & $keyed $new
  $keys = @(@($ko.Keys) + @($kn.Keys) | Select-Object -Unique | Sort-Object { [double](($_ -split '#')[0]) }, { $_ })
  $out = @()
  foreach ($k in $keys) {
    $a = $ko[$k]; $b = $kn[$k]
    $door = ($k -split '#')[0]
    if ($a -and -not $b) {
      $out += [ordered]@{ opening = $door; change = "removed"; location = Str $a["DoorLocation"]; fields = @(); text = "Door $door ($(Str $a['DoorLocation'])) removed" }
      continue
    }
    if ($b -and -not $a) {
      $out += [ordered]@{ opening = $door; change = "added"; location = Str $b["DoorLocation"]; fields = @(); text = "Door $door ($(Str $b['DoorLocation'])) added: $(& $fmt $b 'DoorTypeID' 'type'), $(Str $b['DoorStyleModelList']), $(& $fmt $b 'DoorOrderWidth' 'n') x $(& $fmt $b 'DoorOrderHeight' 'n')" }
      continue
    }
    $ch = @()
    foreach ($f in $fields) {
      $was = & $fmt $a $f[1] $f[2]; $now = & $fmt $b $f[1] $f[2]
      if ($was -ne $now) { $ch += [ordered]@{ label = $f[0]; was = $was; now = $now } }
    }
    $pw = & $doors $oldPanels[[int]$a["DoorOrderID"]]; $pn = & $doors $newPanels[[int]$b["DoorOrderID"]]
    if ($pw -ne $pn) { $ch += [ordered]@{ label = "Door # and Position"; was = $pw; now = $pn } }
    if ($ch.Count) {
      $out += [ordered]@{ opening = $door; change = "changed"; location = Str $b["DoorLocation"]; fields = $ch
        text = "Door $door " + (($ch | ForEach-Object { "$($_.label) " + $(if ($_.was) { $_.was } else { "blank" }) + " to " + $(if ($_.now) { $_.now } else { "blank" }) }) -join ", ") }
    }
  }
  return $out
}

function Write-Plan($plan, [int] $jobId, [string] $who) {
  if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }
  if ([int]$plan.v -ne 1) { throw "This program reads plan version 1; the portal sent $($plan.v)." }
  if (@($plan.problems).Count) { throw "The plan still has things to fix." }
  $lines = @($plan.lines)
  if (-not $lines.Count) { throw "The plan has no doors." }
  $kind = [string]$plan.kind
  # Accept the Changes (Andrew 20 Dec): a preview writes nothing (rolled back), so no backup
  $preview = ($kind -eq "replace") -and (B $plan.preview)
  $backup = $(if ($preview) { "" } else { Backup $jobId })
  if (-not $preview) { Log "job ${jobId}: backup $backup" }
  $cn = Open-Db $WriteDatabase -Write
  $made = [ordered]@{ target = $(if ($TestDatabase) { "test" } else { "live" }); database = $WriteDatabase; backup = $backup; door_order_ids = @(); panel_ids = @() }
  $logRows = New-Object System.Collections.Generic.List[string]
  try {
    $Lk = Lookups $cn
    $now = Get-Date
    $createdBy = $Lk.ashley
    $reviewer = $Lk.employees[(Loose ((Str $plan.reviewedBy) -split '\s+')[0])]
    if (-not $reviewer) { $reviewer = $createdBy }
    # every line checked against Access's lists before anything is written
    $resolved = @()
    $dealer = ($kind -eq "new") -or (($kind -eq "split" -or $kind -eq "replace") -and -not (B $plan.house))
    $bad = @()
    foreach ($l in $lines) {
      $sid = Resolve-Style $Lk $l
      $tid = [int]$l.typeId
      if (-not $Lk.types.ContainsKey($tid)) { $bad += "Door $($l.openingText): door type $tid is not in Access" }
      if (-not $sid) { $bad += "Door $($l.openingText): style '$($l.style)' is not in Access" }
      $cid = Resolve-Colour $Lk $l
      # a colour Access does not list goes in as Custom Colour with its name, as the office does it
      if (-not $cid -and (Str $l.paint)) { $cid = $Lk.customColour }
      if ($null -eq $l.opening -or "$($l.opening)" -notmatch '^\d+$') { $bad += "Door $($l.openingText): door number is not a whole number" }
      $x = @{ line = $l; styleId = $sid; colourId = $cid; panelStyles = @() }
      # handles
      $x.hType = ById $Lk.handleTypes $l.handleType;    if ($null -eq $x.hType) { $bad += "Door $($l.openingText): handle type '$($l.handleType)' is not in Access" }
      $x.hGroup = ById $Lk.handleGroups $l.handleGroup; if ($null -eq $x.hGroup) { $bad += "Door $($l.openingText): handle style '$($l.handleGroup)' is not in Access" }
      $x.hId = ById $Lk.handles $l.handle;              if ($null -eq $x.hId) { $bad += "Door $($l.openingText): handle '$($l.handle)' is not in Access" }
      $x.hTrim = ById $Lk.trims $l.trim;                if ($null -eq $x.hTrim) { $bad += "Door $($l.openingText): trim style '$($l.trim)' is not in Access" }
      $x.hFinish = ById $Lk.finishes $l.handleFinish;   if ($null -eq $x.hFinish) { $bad += "Door $($l.openingText): handle finish '$($l.handleFinish)' is not in Access" }
      # Glissade frame and insert, from the style's own product type
      $prod = $(if ($sid -and -not (Blank $Lk.styles[[int]$sid]["DoorProductTypeID"])) { [int]$Lk.styles[[int]$sid]["DoorProductTypeID"] } else { [int]$l.productTypeId })
      $x.frame = GdlColour $Lk $prod "DoorFrameColour" $l.frameColour;     if ($null -eq $x.frame) { $bad += "Door $($l.openingText): frame colour '$($l.frameColour)' is not in Access for this Glissade" }
      $x.insType = GdlColour $Lk $prod "DoorInsertType" $l.insertType;     if ($null -eq $x.insType) { $bad += "Door $($l.openingText): insert '$($l.insertType)' is not in Access for this Glissade" }
      $x.insColour = GdlColour $Lk $prod "DoorInsertColour" $l.insertColour; if ($null -eq $x.insColour) { $bad += "Door $($l.openingText): insert colour '$($l.insertColour)' is not in Access for this Glissade" }
      # a style per door (mixed door types)
      foreach ($pn in @($l.panels)) {
        $ps = $sid
        if ((Str $pn.style) -and (Str $pn.style) -ne (Str $l.style)) {
          $ps = Resolve-Style $Lk ([pscustomobject]@{ style = $pn.style; styleIdHint = $pn.styleIdHint })
          if (-not $ps) { $bad += "Door $($l.openingText) $($pn.number)$($pn.position): style '$($pn.style)' is not in Access" }
        }
        $x.panelStyles += $ps
      }
      # Andrew 19 Dec: dealer orders carry no hardware (barn track, hinges, handles,
      # mag catch, flush bolts, bump stops, valance); the portal leaves them off too
      if ($dealer) { $x.hType = 0; $x.hGroup = 0; $x.hId = 0; $x.hTrim = 0; $x.hFinish = 0 }
      $resolved += $x
    }
    if ($bad.Count) { return @{ status = "refused"; message = ($bad -join "; ") } }
    # an order already linked to a live Access job may go to the TEST copy only
    if ($plan.testOnly -and -not $TestDatabase) { return @{ status = "refused"; message = "This order is already linked to an Access job, so it only goes into the TEST copy. Nothing written." } }

    $cn.BeginTrans() | Out-Null
    try {
      # TEST copy only (Andrew 19 Dec): a Grinyer job that already has its doors
      # (entered the old way) gets this order as a new job beside it, under the
      # same customer with TST in front of the Last Name, so the two can be compared
      $testCopy = $false
      $fromLive = $null
      if ($TestDatabase -and -not $plan.testJobs -and ($kind -eq "doors" -or $kind -eq "split")) {
        $fromLive = LiveJob $cn $(if ($kind -eq "doors") { [int]$plan.accessOrderId } else { [int]$plan.parentAccessOrderId })
        if ($fromLive) { $testCopy = $true; $kind = "split"; $made.from_live_order_no = Str $fromLive.o['OrderNo'] }
      }
      if (-not $fromLive -and $TestDatabase -and $kind -eq "doors") {
        $haveNow = [int](One $cn "select count(*) as N from DoorOrders where OrderID = $([int]$plan.accessOrderId)")["N"]
        if ($haveNow -gt 0) { $testCopy = $true; $kind = "split"; $made.compare_with_job_lines = $haveNow }
      }
      if ($kind -eq "new") {
        $c = $plan.client
        # never twice: the same customer name on a Deal Doors estimate already
        $dup = One $cn ("select EstimateNo from Estimates where SaleTypeID = $($Lk.saleType) and FirstName = '" + ((Str $c.firstName) -replace "'", "''") + "' and LastName = '" + ((Str $c.lastName) -replace "'", "''") + "'")
        # an order already linked to an Access job (entered the old way) always gets TST in TEST
        if (($dup -or $plan.testOnly) -and $TestDatabase) {
          # TEST copy only (Andrew 19 Dec): an order already in Access is written again
          # beside it as "TST <last name>", so the two can be compared; live still refuses
          # accepted again after a change: TST2, TST3 and so on, so every try can be compared
          $c = $c | Select-Object *
          $tstBase = Str $c.lastName
          $made.compare_with_estimate = $(if ($dup) { "estimate " + $dup["EstimateNo"] } else { "job " + (Str $plan.linkedOrderNo) })
          for ($tn = 1; $tn -le 50 -and ($tn -eq 1 -or $dup); $tn++) {
            $c.lastName = $(if ($tn -eq 1) { "TST " } else { "TST$tn " }) + $tstBase
            $c.clientName = ((Str $c.firstName) + " " + $c.lastName).Trim()
            $dup = One $cn ("select EstimateNo from Estimates where SaleTypeID = $($Lk.saleType) and FirstName = '" + ((Str $c.firstName) -replace "'", "''") + "' and LastName = '" + ($c.lastName -replace "'", "''") + "'")
          }
        }
        if ($dup) { $cn.RollbackTrans() | Out-Null; return @{ status = "refused"; message = "Access already has $($c.clientName) as estimate $($dup['EstimateNo']). Nothing written." } }
        $estNo = [int](One $cn "select max(EstimateNo) as M from Estimates")["M"] + 1
        $ordNo = [int](One $cn "select max(OrderNo) as M from Orders")["M"] + 1
        $clientId = Insert $cn "Clients" ([ordered]@{ ClientName = Str $c.clientName; DateTimeCreated = $now; CreatedBy = $createdBy })
        $contactId = Insert $cn "Contacts" ([ordered]@{ ClientID = $clientId; ContactFirstName = Str $c.firstName; ContactLastName = Str $c.lastName
          ContactPhone = $(if (Str $c.phone) { Str $c.phone } else { $null }); ContactPrimary = $true; Active = $true; DateTimeCreated = $now; CreatedBy = $createdBy })
        $addressId = Insert $cn "Addresses" ([ordered]@{ ClientID = $clientId; Address1 = Str $c.address1; City = Str $c.city; Province = Str $c.province
          BillingAddress = $true; Active = $true; DateTimeCreated = $now; CreatedBy = $createdBy })
        $estimateId = Insert $cn "Estimates" ([ordered]@{ EstimateNo = $estNo; ClientID = $clientId; ContactID = $contactId
          FirstName = Str $c.firstName; LastName = Str $c.lastName; PhoneNumbers = $(if (Str $c.phone) { Str $c.phone } else { $null })
          AddressID = $addressId; Address1 = Str $c.address1; City = Str $c.city; Province = Str $c.province
          SalesAssociateID = $Lk.andrew; EstimateStatusID = $Lk.estimateStatus; LeadSourceID = $Lk.leadSource
          Price = [decimal]$plan.fixed.price; DateTimeCreated = $now; CreatedBy = $createdBy; LocationID = $Lk.location; SaleTypeID = $Lk.saleType })
        $orderId = Insert $cn "Orders" ([ordered]@{ OrderNo = $ordNo; EstimateID = $estimateId; SalesDate = $now.Date; DepositTaken = $false
          InstallTime = 0; OrderStatusID = $Lk.orderStatus; ClientID = $clientId; ContactID = $contactId; AddressID = $addressId
          MaterialsOrdered = $false; PreInstallMeetingRequired = $false; DateTimeCreated = $now; CreatedBy = $createdBy
          SalesAssociateSoldID = $Lk.andrew; SupplierOrderDoors = $false; SupplierOrderSGA = $false; SupplierOrderHardware = $false; DealerID = 0 })
        [void]$cn.Execute("update Estimates set OrderID = $orderId where EstimateID = $estimateId")
        [void](Insert $cn "ProductsSelectedList" ([ordered]@{ EstimateID = $estimateId; ProductsList = "Doors" }))
        # the product rows copied from the office's own last Deal Doors estimate
        $tpl = One $cn ("select top 1 ps.ProductSelectedID as P, ps.OrderID as O from ProductsSelected as ps inner join Estimates as e on e.EstimateID = ps.EstimateID " +
                        "where e.SaleTypeID = $($Lk.saleType) and ps.ProductTypeID = $($Lk.productDoors) and e.EstimateID <> $estimateId order by ps.ProductSelectedID desc")
        if (-not $tpl) { throw "No earlier Deal Doors estimate to copy the product rows from." }
        $psId = Insert $cn "ProductsSelected" ([ordered]@{ ProductTypeID = $Lk.productDoors; EstimateID = $estimateId
          OrderID = $(if (Blank $tpl["O"]) { $null } else { $orderId }); Selected = $true; DateTimeCreated = $now; CreatedBy = $createdBy })
        $nDet = 0
        foreach ($d in (Rows $cn "select ProductTypeDetailID as D, ProductTypeDetailValue_Checkbox as C from ProductsSelectedDetails where ProductSelectedID = $([int]$tpl['P']) order by ProductTypeDetailID")) {
          [void](Insert $cn "ProductsSelectedDetails" ([ordered]@{ ProductSelectedID = $psId; ProductTypeDetailID = [int]$d["D"]
            ProductTypeDetailValue_Checkbox = $(DetailValue $d); DateTimeCreated = $now; CreatedBy = $createdBy })); $nDet++
        }
        $made.client_id = $clientId; $made.contact_id = $contactId; $made.address_id = $addressId
        $made.estimate_id = $estimateId; $made.estimate_no = $estNo; $made.order_id = $orderId; $made.order_no = $ordNo
        $made.product_selected_id = $psId; $made.product_details = $nDet
        $logRows.Add("Clients,$clientId"); $logRows.Add("Contacts,$contactId"); $logRows.Add("Addresses,$addressId")
        $logRows.Add("Estimates,$estimateId"); $logRows.Add("Orders,$orderId"); $logRows.Add("ProductsSelectedList,$estimateId"); $logRows.Add("ProductsSelected,$psId")
      } elseif ($kind -eq "split") {
        # Part 2 of a split (Andrew 11 Dec): its own new estimate and job under the
        # first part's customer; its doors are then deleted from the first part's job
        $parentId = $(if ($testCopy -and $plan.kind -eq "doors") { [int]$plan.accessOrderId } else { [int]$plan.parentAccessOrderId })
        if ($fromLive) {
          # the customer copied from live into TEST (new rows, new ids), with TST in front
          $le = $fromLive.e; $lo = $fromLive.o
          $fn = Str $le["FirstName"]; $ln = "TST " + (Str $le["LastName"])
          $tc = Insert $cn "Clients" ([ordered]@{ ClientName = ("$fn $ln").Trim(); DateTimeCreated = $now; CreatedBy = $createdBy })
          $tk = Insert $cn "Contacts" ([ordered]@{ ClientID = $tc; ContactFirstName = $fn; ContactLastName = $ln
            ContactPhone = $(if (Str $le["PhoneNumbers"]) { Str $le["PhoneNumbers"] } else { $null }); ContactPrimary = $true; Active = $true; DateTimeCreated = $now; CreatedBy = $createdBy })
          $ta = Insert $cn "Addresses" ([ordered]@{ ClientID = $tc; Address1 = Str $le["Address1"]; City = Str $le["City"]; Province = Str $le["Province"]
            BillingAddress = $true; Active = $true; DateTimeCreated = $now; CreatedBy = $createdBy })
          $logRows.Add("Clients,$tc"); $logRows.Add("Contacts,$tk"); $logRows.Add("Addresses,$ta")
          $pe = @{}; foreach ($k in $le.Keys) { $pe[$k] = $le[$k] }
          $po = @{}; foreach ($k in $lo.Keys) { $po[$k] = $lo[$k] }
          $pe["ClientID"] = $tc; $pe["ContactID"] = $tk; $pe["AddressID"] = $ta; $pe["EstimateID"] = 0
          $po["ClientID"] = $tc; $po["ContactID"] = $tk; $po["AddressID"] = $ta
          $made.client_id = $tc; $made.contact_id = $tk; $made.address_id = $ta
        } else {
        $po = One $cn "select * from Orders where OrderID = $parentId"
        if (-not $po) { $cn.RollbackTrans() | Out-Null; return @{ status = "refused"; message = "Access has no job with OrderID $parentId (the first part). Nothing written." } }
        $pe = One $cn "select * from Estimates where EstimateID = $([int]$po['EstimateID'])"
        }
        if (-not $pe) { $cn.RollbackTrans() | Out-Null; return @{ status = "refused"; message = "The first part's job has no estimate in Access. Nothing written." } }
        $estNo = [int](One $cn "select max(EstimateNo) as M from Estimates")["M"] + 1
        $ordNo = [int](One $cn "select max(OrderNo) as M from Orders")["M"] + 1
        $keep = { param($row, $k) if ($row.ContainsKey($k) -and -not (Blank $row[$k])) { $row[$k] } else { $null } }
        $estimateId = Insert $cn "Estimates" ([ordered]@{ EstimateNo = $estNo; ClientID = (& $keep $pe "ClientID"); ContactID = (& $keep $pe "ContactID")
          FirstName = (& $keep $pe "FirstName"); LastName = $(if ($testCopy) { "TST " + (Str $pe["LastName"]) } else { (& $keep $pe "LastName") }); PhoneNumbers = (& $keep $pe "PhoneNumbers")
          AddressID = (& $keep $pe "AddressID"); Address1 = (& $keep $pe "Address1"); City = (& $keep $pe "City"); Province = (& $keep $pe "Province")
          SalesAssociateID = (& $keep $pe "SalesAssociateID"); EstimateStatusID = $Lk.estimateStatus; LeadSourceID = (& $keep $pe "LeadSourceID")
          Price = $(if ($plan.house) { [decimal]0 } else { [decimal]$plan.fixed.price }); DateTimeCreated = $now; CreatedBy = $createdBy
          LocationID = (& $keep $pe "LocationID"); SaleTypeID = (& $keep $pe "SaleTypeID") })
        $orderId = Insert $cn "Orders" ([ordered]@{ OrderNo = $ordNo; EstimateID = $estimateId; SalesDate = $now.Date; DepositTaken = $false
          InstallTime = 0; OrderStatusID = $Lk.orderStatus; ClientID = (& $keep $po "ClientID"); ContactID = (& $keep $po "ContactID"); AddressID = (& $keep $po "AddressID")
          MaterialsOrdered = $false; PreInstallMeetingRequired = $false; DateTimeCreated = $now; CreatedBy = $createdBy
          SalesAssociateSoldID = (& $keep $po "SalesAssociateSoldID"); SupplierOrderDoors = $false; SupplierOrderSGA = $false; SupplierOrderHardware = $false
          DealerID = $(if ($po.ContainsKey("DealerID") -and -not (Blank $po["DealerID"])) { [int]$po["DealerID"] } else { 0 }) })
        [void]$cn.Execute("update Estimates set OrderID = $orderId where EstimateID = $estimateId")
        [void](Insert $cn "ProductsSelectedList" ([ordered]@{ EstimateID = $estimateId; ProductsList = "Doors" }))
        $tpl = One $cn ("select top 1 ps.ProductSelectedID as P, ps.OrderID as O from ProductsSelected as ps where ps.EstimateID = $([int]$pe['EstimateID']) and ps.ProductTypeID = $($Lk.productDoors) order by ps.ProductSelectedID desc")
        if (-not $tpl) {
          $tpl = One $cn ("select top 1 ps.ProductSelectedID as P, ps.OrderID as O from ProductsSelected as ps inner join Estimates as e on e.EstimateID = ps.EstimateID " +
                          "where e.SaleTypeID = $($Lk.saleType) and ps.ProductTypeID = $($Lk.productDoors) order by ps.ProductSelectedID desc")
        }
        if (-not $tpl) { throw "No Doors product rows to copy." }
        $psId = Insert $cn "ProductsSelected" ([ordered]@{ ProductTypeID = $Lk.productDoors; EstimateID = $estimateId
          OrderID = $(if (Blank $tpl["O"]) { $null } else { $orderId }); Selected = $true; DateTimeCreated = $now; CreatedBy = $createdBy })
        $nDet = 0
        foreach ($d in (Rows $cn "select ProductTypeDetailID as D, ProductTypeDetailValue_Checkbox as C from ProductsSelectedDetails where ProductSelectedID = $([int]$tpl['P']) order by ProductTypeDetailID")) {
          [void](Insert $cn "ProductsSelectedDetails" ([ordered]@{ ProductSelectedID = $psId; ProductTypeDetailID = [int]$d["D"]
            ProductTypeDetailValue_Checkbox = $(DetailValue $d); DateTimeCreated = $now; CreatedBy = $createdBy })); $nDet++
        }
        # the moved doors come off the first part's job; a full copy of each row is kept
        $deleted = New-Object System.Collections.Generic.List[object]
        $deletedPanels = New-Object System.Collections.Generic.List[object]
        foreach ($n in $(if ($testCopy) { @() } else { @($plan.moveOpenings) })) {
          foreach ($dl in (Rows $cn "select * from DoorOrders where OrderID = $parentId and DoorOpeningNumber = $([int]$n)")) {
            $pp = Rows $cn "select * from DoorOrderPanels where DoorOrderID = $([int]$dl['DoorOrderID'])"
            $deleted.Add($dl); foreach ($pr in $pp) { $deletedPanels.Add($pr) }
            [void]$cn.Execute("delete from DoorOrderPanels where DoorOrderID = $([int]$dl['DoorOrderID'])")
            [void]$cn.Execute("delete from DoorOrders where DoorOrderID = $([int]$dl['DoorOrderID'])")
            $logRows.Add("DELETED DoorOrders,$([int]$dl['DoorOrderID'])")
          }
        }
        $left = $(if ($testCopy) { 0 } else { [int](One $cn ("select count(*) as N from DoorOrders where OrderID = $parentId and DoorOpeningNumber in (" + ((@($plan.moveOpenings) | ForEach-Object { [int]$_ }) -join ",") + ")"))["N"] })
        if ($left -gt 0) { throw "The moved doors are still on the first part's job after deleting them." }
        $delDir = Join-Path $WorkDir "deleted"
        if (-not (Test-Path -LiteralPath $delDir)) { New-Item -ItemType Directory -Path $delDir -Force | Out-Null }
        $delFile = Join-Path $delDir ("job{0}-order{1}-{2}.json" -f $jobId, $parentId, (Get-Date).ToString("yyyyMMdd-HHmmss"))
        [IO.File]::WriteAllText($delFile, (ConvertTo-Json -InputObject (New-Object psobject -Property @{ lines = $deleted.ToArray(); panels = $deletedPanels.ToArray() }) -Depth 6), (New-Object Text.UTF8Encoding($false)))
        $made.estimate_id = $estimateId; $made.estimate_no = $estNo; $made.order_id = $orderId; $made.order_no = $ordNo
        $made.product_selected_id = $psId; $made.product_details = $nDet
        $made.parent_order_id = $parentId; $made.parent_order_no = $po["OrderNo"]; $made.deleted_lines = $deleted.Count; $made.deleted_copy = $delFile
        $logRows.Add("Estimates,$estimateId"); $logRows.Add("Orders,$orderId"); $logRows.Add("ProductsSelectedList,$estimateId"); $logRows.Add("ProductsSelected,$psId")
      } elseif ($kind -eq "replace") {
        # Accept the Changes (Andrew 20 Dec): the order is already in Access. Only this
        # job's door lines are rewritten; the customer, estimate and job stay as they are,
        # door numbers come from the order as always. Refused when any door has been
        # ordered or cut: then the changes are listed for the office to make by hand.
        $orderId = [int]$plan.accessOrderId
        if ($TestDatabase -and -not $plan.testJobs -and (LiveJob $cn $orderId)) {
          $cn.RollbackTrans() | Out-Null
          return @{ status = "refused"; message = "The TEST copy does not hold this order's Access job (it was made in live Access after the TEST copy). Nothing written." }
        }
        $o = One $cn "select * from Orders where OrderID = $orderId"
        if (-not $o) { $cn.RollbackTrans() | Out-Null; return @{ status = "refused"; message = "Access has no job with OrderID $orderId. Nothing written." } }
        $made.order_id = $orderId; $made.order_no = Str $o["OrderNo"]
        $old = Rows $cn "select * from DoorOrders where OrderID = $orderId order by DoorOpeningNumber, DoorOrderID"
        $oldPanels = @{}
        foreach ($ol in $old) { $oldPanels[[int]$ol["DoorOrderID"]] = Rows $cn "select * from DoorOrderPanels where DoorOrderID = $([int]$ol['DoorOrderID']) order by DoorNumber, DoorPosition" }
        $busy = @(Busy-Lines $cn $Lk $o $old)
        foreach ($ol in $old) {
          [void]$cn.Execute("delete from DoorOrderPanels where DoorOrderID = $([int]$ol['DoorOrderID'])")
          [void]$cn.Execute("delete from DoorOrders where DoorOrderID = $([int]$ol['DoorOrderID'])")
          $logRows.Add("DELETED DoorOrders,$([int]$ol['DoorOrderID'])")
        }
        $made.old_lines = $old.Count
      } else {
        $orderId = [int]$plan.accessOrderId
        $o = One $cn "select OrderID, OrderNo from Orders where OrderID = $orderId"
        if (-not $o) { $cn.RollbackTrans() | Out-Null; return @{ status = "refused"; message = "Access has no job with OrderID $orderId. Nothing written." } }
        $have = [int](One $cn "select count(*) as N from DoorOrders where OrderID = $orderId")["N"]
        if ($have -gt 0) { $cn.RollbackTrans() | Out-Null; return @{ status = "refused"; message = "That Access job already has $have door lines. Nothing written." } }
        $made.order_id = $orderId; $made.order_no = Str $o["OrderNo"]
      }

      # the doors
      foreach ($x in $resolved) {
        $l = $x.line
        $st = $Lk.styles[[int]$x.styleId]
        $prodId = $(if ($st.ContainsKey("DoorProductTypeID") -and -not (Blank $st["DoorProductTypeID"])) { [int]$st["DoorProductTypeID"] } else { [int]$l.productTypeId })
        $paintName = $(if ($x.colourId) { ColourName $Lk.colours[[int]$x.colourId] } else { Str $l.paint })
        $v = [ordered]@{
          OrderID = $orderId; DoorOpeningNumber = [int]$l.opening; DoorLocation = Str $l.location
          DoorProductTypeID = $prodId; DoorTypeID = [int]$l.typeId; DoorCore = Str $l.core; DoorQuantity = [int]$l.qty
          DoorOpeningWidth = N $l.openW; DoorOpeningHeight = N $l.openH
          DoorWidthManual = N $l.manualW; DoorHeightManual = N $l.manualH
          DoorOrderWidth = N $l.orderW; DoorOrderHeight = N $l.orderH; DoorOrderThickness = Str $l.thickness
          DoorOrderOverlap = N $l.overlap; DoorNote = $(if (Str $l.note) { Str $l.note } else { $null })
          DoorStyleModelList = $(if ((Str $l.model) -and $prodId -ne 1) { ((StyleName $st) + " " + (Str $l.model)).Trim() } else { StyleName $st })   # Glissade: "Glassade Square 9"
          DoorResizedWidth = N $l.resizedW; DoorResizedHeight = N $l.resizedH
          DoorCutOnRouter = B $l.cutOnRouter; DoorBoreHandleHole = B $l.bore
          DoorPaintColourID = $(if ($x.colourId) { [int]$x.colourId } else { 0 }); DoorPaintColourName = $(if ($paintName) { $paintName } else { $null })
          DoorHingeQuantity = $(if ($dealer -or (Blank $l.hingeQty)) { $null } else { [int]$l.hingeQty }); DoorHingeSize = $(if ($dealer) { $null } else { N $l.hingeSize }); DoorHingeRadius = $(if ($dealer) { $null } else { N $l.hingeRadius })
          DoorMagCatch = (-not $dealer) -and (B $l.magCatch); DoorAstragal = B $l.astragal; DoorFlushBolt = (-not $dealer) -and (B $l.flushBolt)
          DoorPanelCutWidth = N $l.cutW; DoorPanelCutHeight = N $l.cutH
          DoorAddPine = (-not $dealer) -and (($prodId -eq 1 -and [int]$l.typeId -eq 4) -or (B $l.addPine))   # Andrew 19 Dec: on by default for an interior bypass; 21 Dec: never on dealer orders
          DoorAddFloorStrip = B $l.floorStrip
          # bypass hardware counts (Andrew 19 Dec); left to Access's default when the plan has none
          DoorTrackNumber = $(if ($dealer -or (Blank $l.tracks)) { $null } else { [int]$l.tracks })
          DoorFloorGuideNumber = $(if ($dealer -or (Blank $l.floorGuides)) { $null } else { [int]$l.floorGuides })
          DoorFingerPullNumber = $(if ($dealer -or (Blank $l.fingerPulls)) { $null } else { [int]$l.fingerPulls })
          DoorValanceLength = $(if ($dealer) { $null } else { N $l.valance }); DoorRollerSetNumber = $(if (Blank $l.rollers) { 0 } else { [int]$l.rollers })
          DoorBumpStops = (-not $dealer) -and (B $l.bumpStops); DoorBumpStopLength_L = $(if ($dealer) { $null } else { N $l.bumpL }); DoorBumpStopLength_R = $(if ($dealer) { $null } else { N $l.bumpR })
          DoorHandleTypeID = [int]$x.hType; DoorHandleFinishID = [int]$x.hFinish; DoorHandleStyleID = [int]$x.hGroup; DoorHandleID = [int]$x.hId; DoorTrimStyleID = [int]$x.hTrim
          DoorFrameColourID = $(if ($x.frame) { [int]$x.frame } else { $null }); DoorInsertTypeID = $(if ($x.insType) { [int]$x.insType } else { $null }); DoorInsertColourID = $(if ($x.insColour) { [int]$x.insColour } else { $null })
          DoorBarnTrack = (-not $dealer) -and (B $l.barnTrack)
          DoorOrderStatusID = $Lk.doorOrderStatus; DoorProductionStatusID = $Lk.doorProdStatus
          DoorReviewed = $true; DateTimeReviewedBy = $now; DoorReviewedBy = $reviewer
          DateTimeCreated = $now; CreatedBy = $createdBy
          DoorJamb = B $l.jamb; DoorJambThickness = $(if (Str $l.jambThickness) { Str $l.jambThickness } else { "0" })
          DoorRouterStop = B $l.routerStop; DoorReRail = B $l.reRail; DoorReStile = B $l.reStile
        }
        $doId = Insert $cn "DoorOrders" $v
        $made.door_order_ids += $doId; $logRows.Add("DoorOrders,$doId")
        $pk = 0
        foreach ($p in @($l.panels)) {
          $panelStyle = $(if (@($x.panelStyles).Count -gt $pk -and $x.panelStyles[$pk]) { [int]$x.panelStyles[$pk] } else { [int]$x.styleId }); $pk++
          $panelId = Insert $cn "DoorOrderPanels" ([ordered]@{ DoorOrderID = $doId; DoorStyleID = $panelStyle
            DoorModel = $(if (Str $p.model) { Str $p.model } else { $null }); DoorNumber = [int]$p.number; DoorPosition = Str $p.position
            DoorActive = B $p.active; DoorPin = B $p.pin })
          $made.panel_ids += $panelId; $logRows.Add("DoorOrderPanels,$panelId")
        }
        if ($FailAfterLines -ge 0 -or $PauseAfterLines -ge 0) {
          if (-not $TestDatabase) { throw "The stop part way switches only work on a test copy." }
          $done = @($made.door_order_ids).Count
          if ($done -eq $PauseAfterLines) {
            Set-Content -LiteralPath (Join-Path $WorkDir "inside-transaction.flag") -Value $done
            Start-Sleep -Seconds 600
          }
          if ($done -eq $FailAfterLines) { throw "Test: the connection dropped after $done door lines." }
        }
        # read the line back and compare before going on
        $back = One $cn "select DoorOpeningNumber, DoorTypeID, DoorQuantity, DoorOrderWidth, DoorOrderHeight, DoorPanelCutWidth, DoorReviewed from DoorOrders where DoorOrderID = $doId"
        $np = [int](One $cn "select count(*) as N from DoorOrderPanels where DoorOrderID = $doId")["N"]
        if (-not $back -or [int]$back["DoorOpeningNumber"] -ne [int]$l.opening -or [int]$back["DoorQuantity"] -ne [int]$l.qty -or
            [int]$back["DoorTypeID"] -ne [int]$l.typeId -or $np -ne @($l.panels).Count -or
            ((N $l.orderW) -ne $null -and [Math]::Abs([double]$back["DoorOrderWidth"] - (N $l.orderW)) -gt 0.001)) {
          throw "Door $($l.openingText) did not read back as written."
        }
      }
      $nLines = [int](One $cn "select count(*) as N from DoorOrders where OrderID = $orderId")["N"]
      if ($nLines -ne $lines.Count) { throw "Access shows $nLines door lines on the job, the plan has $($lines.Count)." }
      if ($kind -eq "replace") {
        $new = Rows $cn "select * from DoorOrders where OrderID = $orderId order by DoorOpeningNumber, DoorOrderID"
        $newPanels = @{}
        foreach ($nl in $new) { $newPanels[[int]$nl["DoorOrderID"]] = Rows $cn "select * from DoorOrderPanels where DoorOrderID = $([int]$nl['DoorOrderID']) order by DoorNumber, DoorPosition" }
        $diff = @(Diff-Lines $cn $Lk $old $oldPanels $new $newPanels)
        $made.diff = $diff; $made.busy = $busy; $made.changed = $diff.Count
        $made.door_order_ids = @(); $made.panel_ids = @()
        if ($preview -or $busy.Count -or -not $diff.Count) {
          $cn.RollbackTrans() | Out-Null
          $made.backup = $null
          if ($preview) { return @{ status = "previewed"; message = $(if (-not $diff.Count) { "Access already matches the order" } elseif ($busy.Count) { "$($diff.Count) doors changed, but " + ($busy -join "; ") + ", so they must be changed by hand" } else { "$($diff.Count) doors changed. Nothing written yet" }); result = $made } }
          if (-not $diff.Count) { return @{ status = "refused"; message = "Access already matches the order. Nothing written."; result = $made } }
          return @{ status = "refused"; message = (($busy -join "; ") + ". Nothing was changed in Access. Make these changes by hand: " + (($diff | ForEach-Object { $_.text }) -join "; ")); result = $made }
        }
        # the old lines are kept in full, so they can be put back
        $delDir = Join-Path $WorkDir "deleted"
        if (-not (Test-Path -LiteralPath $delDir)) { New-Item -ItemType Directory -Path $delDir -Force | Out-Null }
        $delFile = Join-Path $delDir ("job{0}-order{1}-changes-{2}.json" -f $jobId, $orderId, (Get-Date).ToString("yyyyMMdd-HHmmss"))
        $allOldPanels = @(); foreach ($k in $oldPanels.Keys) { $allOldPanels += @($oldPanels[$k].ToArray()) }
        [IO.File]::WriteAllText($delFile, (ConvertTo-Json -InputObject (New-Object psobject -Property @{ lines = $old.ToArray(); panels = $allOldPanels }) -Depth 6), (New-Object Text.UTF8Encoding($false)))
        $made.deleted_copy = $delFile
        foreach ($nl in $new) { $made.door_order_ids += [int]$nl["DoorOrderID"]; foreach ($pr in $newPanels[[int]$nl["DoorOrderID"]]) { $made.panel_ids += [int]$pr["DoorOrderPanelID"] } }
      }
      $cn.CommitTrans() | Out-Null
    } catch {
      try { $cn.RollbackTrans() | Out-Null } catch { }
      throw
    }
  } finally { $cn.Close() }

  # after the commit: open again, read only, and count
  $chk = Open-Db $WriteDatabase
  try {
    $n = [int](One $chk "select count(*) as N from DoorOrders where OrderID = $($made.order_id)")["N"]
    if ($n -ne $lines.Count) { throw "After writing, Access shows $n door lines, the plan has $($lines.Count)." }
  } finally { $chk.Close() }

  $csv = Join-Path $WorkDir "writes.csv"
  if (-not (Test-Path -LiteralPath $csv)) { Set-Content -LiteralPath $csv -Value "time,job,order,table,id" }
  Add-Content -LiteralPath $csv -Value ($logRows | ForEach-Object { "{0},{1},{2},{3}" -f (Get-Date).ToString("s"), $jobId, $made.order_id, $_ })
  $msg = $(if ($kind -eq "new") { "Estimate $($made.estimate_no), job $($made.order_no), $($lines.Count) door lines" + $(if ($made.compare_with_estimate) { " (already in Access as $($made.compare_with_estimate), so written beside it as $($c.lastName))" } else { "" }) } elseif ($fromLive) { "The TEST copy does not have job $($made.from_live_order_no) (it was made in live Access after the TEST copy), so the customer was copied from live and this order written as estimate $($made.estimate_no), job $($made.order_no), $($lines.Count) door lines, with TST in front of the Last Name" } elseif ($testCopy) { "That job already has $($made.compare_with_job_lines) door lines (entered the old way), so this order was written beside it as estimate $($made.estimate_no), job $($made.order_no), $($lines.Count) door lines, with TST in front of the Last Name" } elseif ($kind -eq "replace") { "$($made.changed) doors changed: job $($made.order_no) now has $($lines.Count) door lines (the $($made.old_lines) old lines are kept in a copy)" } elseif ($kind -eq "split") { "Part 2: estimate $($made.estimate_no), job $($made.order_no), $($lines.Count) door lines; $($made.deleted_lines) lines removed from job $($made.parent_order_no)" } else { "$($lines.Count) door lines into job $($made.order_no)" })
  return @{ status = "written"; message = $msg; result = $made }
}

# ---- the order form and the dealer's Proliner files, for the order folder --------
# (portal 2.41; Andrew 20 Dec: the dealer's .prld and .xml go in the sold folder too)
# Fetched to this server's disk BEFORE Access is opened, so nothing is downloaded
# while Access is being written. Returns the local order form (or why there is
# none) and the local Proliner files (.files, each @{ path; name }).
function Safe-Name([string] $n) { return (($n -replace '[\\/:*?"<>|]+', ' ') -replace '\s+', ' ').Trim() }
function Get-OrderForm([int] $jobId) {
  $r = Api @{ action = "orderform"; id = $jobId }
  $dir = Join-Path (Join-Path $WorkDir "orderforms") ("job-$jobId")
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $out = @{ files = @() }
  foreach ($f in @($r.files)) {
    if (-not $f -or -not $f.url) { continue }
    $n = Safe-Name ([string]$f.name)
    $ext = $(if ([string]$f.kind -eq "prld") { ".prld" } else { ".xml" })
    if (-not $n) { $n = "Proliner$ext" }
    if ($n -notmatch [regex]::Escape($ext) + '$') { $n += $ext }
    $to = Join-Path $dir $n
    try {
      Invoke-WebRequest -Uri ([string]$f.url) -OutFile $to -UseBasicParsing -TimeoutSec 120
      if ((Get-Item -LiteralPath $to).Length -gt 0) { $out.files += @{ path = $to; name = $n } }
    } catch { $out.filesWhy = "the dealer's $n could not be fetched: " + $_.Exception.Message }
  }
  if (-not $r.form) { $out.why = $(if ($r.error) { [string]$r.error } else { "the portal has no order form kept for this order" }); return $out }
  $name = Safe-Name ([string]$r.form.name)
  if (-not $name) { $name = "Order Form.xlsx" }
  if ($name -notmatch '\.xlsx$') { $name += ".xlsx" }
  $to = Join-Path $dir $name
  Invoke-WebRequest -Uri ([string]$r.form.url) -OutFile $to -UseBasicParsing -TimeoutSec 120
  $len = (Get-Item -LiteralPath $to).Length
  # an .xlsx is a zip: it starts PK
  $head = New-Object byte[] 2
  $fs = [IO.File]::OpenRead($to); try { [void]$fs.Read($head, 0, 2) } finally { $fs.Close() }
  if ($len -lt 1000 -or $head[0] -ne 0x50 -or $head[1] -ne 0x4B) { Remove-Item -LiteralPath $to -Force; $out.why = "the order form that came down is not a whole spreadsheet"; return $out }
  $out.path = $to; $out.name = $name; $out.from = [string]$r.form.from
  return $out
}

# One file into a folder. The same file already there is left alone; a different
# one with the same name is kept, renamed "<name> replaced <date><ext>".
function Put-InFolder([string] $folder, [string] $from, [string] $name) {
  $to = Join-Path $folder $name
  if (Test-Path -LiteralPath $to) {
    $old = [IO.File]::ReadAllBytes($to); $new = [IO.File]::ReadAllBytes($from)
    if ($old.Length -eq $new.Length -and -not (Compare-Object $old $new -SyncWindow 0)) { return $to }
    $keep = Join-Path $folder ('{0} replaced {1}{2}' -f [IO.Path]::GetFileNameWithoutExtension($name), (Get-Date).ToString('yyyy-MM-dd HHmm'), [IO.Path]::GetExtension($name))
    Move-Item -LiteralPath $to -Destination $keep
  }
  Copy-Item -LiteralPath $from -Destination $to
  if ((Get-Item -LiteralPath $to).Length -ne (Get-Item -LiteralPath $from).Length) { throw "the copy of $name in the folder is not the same size" }
  return $to
}

# After a LIVE write: find (or make) the estimate and sold folders from the job
# just written, read back from Access read only, and copy the order form and the
# dealer's Proliner files into the sold folder.
function Save-OrderForm($form, $orderId) {
  if (-not $script:FolderFinder) { throw "the order folder finder (gidc-prld-common.ps1) is not installed beside this program" }
  if (-not (Test-Path -LiteralPath $OrdersRoot)) { throw "cannot see $OrdersRoot" }
  $cn = Open-Db $Database
  try { $row = One $cn "select o.OrderID, o.OrderNo, o.SalesDate, e.* from Estimates as e inner join Orders as o on o.OrderID = e.OrderID where o.OrderID = $([int]$orderId)" }
  finally { $cn.Close() }
  if (-not $row) { throw "Access has no job with OrderID $orderId" }
  if (Blank $row["SalesDate"]) { throw "Access job $($row['OrderNo']) has no Sales Date, so the year and month folder is not known" }
  $pick = { param($names) foreach ($n in $names) { if ($row.ContainsKey($n) -and -not (Blank $row[$n])) { return (Str $row[$n]) } }; return '' }
  $acc = [pscustomobject]@{
    OrderID = [int]$orderId; OrderNo = (Str $row["OrderNo"]); SalesDate = [datetime]$row["SalesDate"]
    LastName = (& $pick @('e.LastName', 'LastName')); FirstName = (& $pick @('e.FirstName', 'FirstName'))
    Address = (& $pick @('Address1', 'Address')); City = (& $pick @('City'))
    Province = (& $pick @('Province', 'State')); Postal = (& $pick @('PostalCode', 'Postal', 'ZipCode', 'Zip'))
  }
  # the estimate folder, by the estimate's own date (the same day for a new dealer order)
  $quote = $null
  if (Test-Path -LiteralPath $QuotesRoot) {
    $qacc = $acc.PSObject.Copy()
    foreach ($n in 'DateTimeCreated', 'EstimateDate', 'DateCreated') {
      if ($row.ContainsKey($n) -and -not (Blank $row[$n])) { try { $qacc.SalesDate = [datetime]$row[$n] } catch { }; break }
    }
    $quote = Find-OrderFolder $QuotesRoot $qacc
  }
  $fold = Find-OrderFolder $OrdersRoot $acc
  $saved = @()
  foreach ($f in @($form.files)) { if ($f -and $f.path) { $saved += Put-InFolder $fold.Path $f.path $f.name } }
  $path = $null
  if ($form.path) { $path = Put-InFolder $fold.Path $form.path $form.name }
  return @{ path = $path; folder = $fold.Path; made = $fold.Made; quote = $quote; files = $saved }
}

# the words for the order's result, after Save-OrderForm
function Folder-Words($sv, $form) {
  $w = "Folder " + $sv.folder + $(if ($sv.made) { " (made)" } else { "" }) +
    $(if ($sv.quote) { "; estimate folder " + $sv.quote.Path + $(if ($sv.quote.Made) { " (made)" } else { "" }) } else { "; estimate folder NOT made (cannot see $QuotesRoot)" })
  $w += $(if ($sv.path) { "; order form saved" + $(if ($form.from -eq "submitted") { " (the one the dealer submitted)" } else { "" }) } else { "; order form NOT saved: " + $form.why })
  $w += $(if (@($sv.files).Count) { "; dealer files saved: " + ((@($sv.files) | ForEach-Object { Split-Path -Leaf $_ }) -join ", ") } else { "; no dealer .prld or .xml on the order" })
  if ($form.filesWhy) { $w += "; " + $form.filesWhy }
  return $w
}

# ---- one job, from the queue to Access -------------------------------------------
function Do-Job($job) {
  $in = Join-Path $WorkDir "incoming"
  if (-not (Test-Path -LiteralPath $in)) { New-Item -ItemType Directory -Path $in -Force | Out-Null }
  $file = Join-Path $in ("job-{0}-{1}.json" -f $job.id, (Get-Date).ToString("yyyyMMdd-HHmmss"))
  $text = ($job | ConvertTo-Json -Depth 30)
  [IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding($false)))
  $want = ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash((New-Object Text.UTF8Encoding($false)).GetBytes($text))) -replace '-', '').ToLowerInvariant()
  if ((Sha $file) -ne $want) { throw "The saved file does not match what was downloaded." }
  $saved = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json        # from here on, the file only
  if ([int]$saved.id -ne [int]$job.id -or [string]$saved.plan.order -ne [string]$saved.order_id) { throw "The saved plan is not for this job." }
  Log "job $($saved.id): saved $file ($want)"
  # the order form comes down now, before Access is opened (live only)
  $form = $null
  # dealer orders only: Grinyer orders (doors into a sold QU job, or a Grinyer split) already have folders
  $isDealer = ([string]$saved.plan.kind -eq "new") -or ([string]$saved.plan.kind -eq "split" -and -not (B $saved.plan.house))
  if (-not $TestDatabase -and $isDealer) {
    try { $form = Get-OrderForm ([int]$saved.id) } catch { $form = @{ why = "it could not be fetched: " + $_.Exception.Message } }
    Log "job $($saved.id): order form $(if ($form.path) { $form.path + ' (' + $form.from + ')' } else { 'none, ' + $form.why })"
  }
  try {
    $r = Write-Plan $saved.plan ([int]$saved.id) ""
  } catch {
    $r = @{ status = "failed"; message = "Nothing written (the transaction was rolled back): " + $_.Exception.Message }
  }
  # Access is written and closed: now the copy into the order folder, which never changes the result
  if ($form -and $r.status -eq "written" -and $r.result -and $r.result.order_id) {
    try {
      $sv = Save-OrderForm $form $r.result.order_id
      if ($sv.path) { $r.result.order_form = $sv.path }
      $r.result.order_folder = $sv.folder
      $r.message += ". " + (Folder-Words $sv $form)
    } catch { $r.message += ". Folders and order form NOT saved: " + $_.Exception.Message }
  }
  if ($TestDatabase) { $r.message = "TEST copy: " + $r.message }
  Log "job $($saved.id): $($r.status) $($r.message)"
  Say ("job {0}: {1} {2}" -f $saved.id, $r.status, $r.message) $(if ($r.status -eq "written") { "Green" } else { "Yellow" })
  $res = if ($r.result) { $r.result } else { $null }
  $out = $file -replace '\.json$', ".$($r.status).json"
  Move-Item -LiteralPath $file -Destination $out -Force
  # the result is kept on disk first, so a dropped connection never loses it
  $rep = [ordered]@{ id = [int]$saved.id; status = $r.status; message = $r.message; result = $res }
  $repFile = $out -replace '\.json$', '.unreported.json'
  [IO.File]::WriteAllText($repFile, ($rep | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding($false)))
  [void](Send-Reports)
}

# results not yet told to the portal: sent again, oldest first, before any new job
function Send-Reports {
  $in = Join-Path $WorkDir "incoming"
  if (-not (Test-Path -LiteralPath $in)) { return $true }
  foreach ($f in (Get-ChildItem -LiteralPath $in -Filter "*.unreported.json" | Sort-Object Name)) {
    $rep = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    $ok = $false
    for ($i = 1; $i -le 5; $i++) {
      try { [void](Api @{ action = "done"; id = [int]$rep.id; status = $rep.status; message = $rep.message; result = $rep.result }); $ok = $true; break }
      catch {
        $m = $_.Exception.Message
        Log "report job $($rep.id) try ${i}: $m"
        if ($m -match 'not waiting for a report') { $ok = $true; Log "job $($rep.id): the portal no longer waits for this report (cancelled by a person)"; break }
        Start-Sleep -Seconds (5 * $i)
      }
    }
    if (-not $ok) { return $false }
    Rename-Item -LiteralPath $f.FullName -NewName ($f.Name -replace '\.unreported\.json$', '.reported.json')
  }
  return $true
}

function Run {
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
  if ($PlanFile) {
    if (-not $TestDatabase) { throw "-PlanFile only writes a copy: give -TestDatabase too." }
    $p = Get-Content -LiteralPath $PlanFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($p.plan) { $p = $p.plan }
    $r = Write-Plan $p 0 ""
    Say ("{0}: {1}" -f $r.status, $r.message) $(if ($r.status -eq "written") { "Green" } else { "Yellow" })
    if ($r.result) { Say ($r.result | ConvertTo-Json -Depth 5) }
    return
  }
  if (-not $Key) { throw "No GIDC_KPI_KEY on this machine." }
  Say "Access write started. Takes a job every $PollSeconds s. $(if ($NoWrite) { 'NOT taking jobs (-NoWrite): dealer details only.' })" "Cyan"
  Log "started (NoWrite=$NoWrite, write=$WriteDatabase)"
  $lastDealers = [datetime]::MinValue
  while ($true) {
    try {
      if (((Get-Date) - $lastDealers).TotalMinutes -ge $DealerMinutes) {
        $lastDealers = Get-Date
        $d = Read-Dealers
        $r = Api @{ action = "dealers"; rows = @($d) }
        Log "dealer details sent: $($r.saved)"
      }
      if (-not $NoWrite -and (Send-Reports)) {
        $t = Api @{ action = "take"; target = $(if ($NoWrite) { "nowrite" } elseif ($TestDatabase) { "test" } else { "live" }) }
        if ($t.job) { Do-Job $t.job }
      }
    } catch {
      Say "Problem: $($_.Exception.Message)" "Red"; Log "problem: $($_.Exception.Message)"
      if ($Once) { throw }
      Start-Sleep -Seconds 20
    }
    if ($Once) { break }
    Start-Sleep -Seconds $PollSeconds
  }
}

# Live orders written before portal 2.41 got no order folder: once, for each
# live write on file here without an order form copy, fetch its form and save
# it into its folder (made when missing). Access is only read.
function Backfill-Folders {
  $in = Join-Path $WorkDir "incoming"
  $done = Join-Path $WorkDir "orderforms\backfilled.txt"
  $seen = @{}
  if (Test-Path -LiteralPath $done) { Get-Content -LiteralPath $done | ForEach-Object { $seen[$_.Trim()] = $true } }
  foreach ($f in (Get-ChildItem -LiteralPath $in -Filter "*.written.reported.json" | Sort-Object Name)) {
    $rep = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $rep.result -or [string]$rep.result.target -ne "live" -or -not $rep.result.order_id -or $rep.result.order_form) { continue }
    $id = [string]$rep.id
    if ($seen[$id] -and -not $BackfillOrderNos.Count) { continue }   # named jobs: again (same files are left alone)
    if ($BackfillOrderNos.Count -and $BackfillOrderNos -notcontains [string]$rep.result.order_no) { continue }
    $planFile = $f.FullName -replace '\.reported\.json$', '.json'
    if (Test-Path -LiteralPath $planFile) {
      $pl = (Get-Content -LiteralPath $planFile -Raw -Encoding UTF8 | ConvertFrom-Json).plan
      if (-not (([string]$pl.kind -eq "new") -or ([string]$pl.kind -eq "split" -and -not (B $pl.house)))) { Say "job ${id}: Grinyer order, folders already made by the office" "Gray"; continue }
    } else { Say "job ${id}: no plan file, skipped" "Yellow"; continue }
    try {
      $form = Get-OrderForm ([int]$id)
      $sv = Save-OrderForm $form $rep.result.order_id
      $w = Folder-Words $sv $form
      Say "job ${id}: $w" "Green"
      Log "backfill job ${id}: $w"
      if (-not (Test-Path -LiteralPath (Split-Path -Parent $done))) { New-Item -ItemType Directory -Path (Split-Path -Parent $done) -Force | Out-Null }
      Add-Content -LiteralPath $done -Value $id
    } catch { Say "job ${id}: NOT saved: $($_.Exception.Message)" "Red"; Log "backfill job ${id}: $($_.Exception.Message)" }
  }
}

if ($FoldersBackfill) { if (-not $Key) { throw "No GIDC_KPI_KEY on this machine." }; Backfill-Folders }
elseif (-not $NoRun) { Run }
