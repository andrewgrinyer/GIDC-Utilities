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
  [string] $LogDir  = "C:\GIDC\logs",
  [int] $PollSeconds = 5,
  [int] $DealerMinutes = 10,
  [int] $KeepBackups = 20,
  [switch] $Once,
  [switch] $NoWrite,
  [switch] $NoRun,
  # test only, refused unless -TestDatabase: stop part way inside the transaction
  [int] $FailAfterLines = -1,    # throw, as a dropped connection or error would
  [int] $PauseAfterLines = -1    # wait inside the transaction so the test can kill the program
)

$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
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
  $t = Find-Table $all @("def_DoorOrderStatus"); if ($t) { $Lk.doorOrderStatus = IdByName $cn $t "DoorOrderStatusID" "DoorOrderStatusName" "Ready to Order" }
  $t = Find-Table $all @("def_DoorProductionStatus"); if ($t) { $Lk.doorProdStatus = IdByName $cn $t "DoorProductionStatusID" "DoorProductionStatusName" "Order Pending" "where ProductTypeID = 1" }
  $Lk.typeTable  = Find-Table $all @("def_DoorTypes", "def_DoorType")
  $Lk.styleTable = Find-Table $all @("def_DoorStyles", "def_DoorStyle")
  $Lk.colourTable = Find-Table $all @("def_DoorColours", "def_DoorColors", "def_PaintColours")
  foreach ($k in @("estimateStatus", "orderStatus", "saleType", "leadSource", "location", "andrew", "ashley", "productDoors", "doorOrderStatus", "doorProdStatus", "typeTable", "styleTable", "colourTable")) {
    if (-not $Lk[$k]) { throw "Access has no '$k' where this program expects it; nothing written." }
  }
  # the lists themselves, keyed by id, with their columns as they are
  $Lk.types = @{};  foreach ($r in (Rows $cn "select * from [$($Lk.typeTable)]"))  { $Lk.types[[int]$r[(@($r.Keys) | Where-Object { $_ -match '^DoorTypeID$' })[0]]] = $r }
  $Lk.styles = @{}; foreach ($r in (Rows $cn "select * from [$($Lk.styleTable)]")) { $Lk.styles[[int]$r["DoorStyleID"]] = $r }
  $Lk.colours = @{}; foreach ($r in (Rows $cn "select * from [$($Lk.colourTable)]")) { $idk = (@($r.Keys) | Where-Object { $_ -match 'ColourID$|ColorID$' })[0]; if ($idk) { $Lk.colours[[int]$r[$idk]] = $r } }
  return $Lk
}
function StyleName($row) {
  foreach ($k in @("DoorStyleMarketingName", "DoorStyleName", "DoorStyleMfgName")) { if ($row.ContainsKey($k) -and -not (Blank $row[$k])) { return Str $row[$k] } }
  return ""
}
function ColourName($row) {
  foreach ($k in @($row.Keys)) { if ($k -match 'Colou?rName$' -and -not (Blank $row[$k])) { return Str $row[$k] } }
  return ""
}
function Resolve-Style($Lk, $line) {
  $hint = [int]$line.styleIdHint
  if ($hint -gt 0 -and $Lk.styles.ContainsKey($hint)) { return $hint }
  $w = Loose $line.style
  foreach ($id in $Lk.styles.Keys) {
    $r = $Lk.styles[$id]
    foreach ($k in @("DoorStyleMarketingName", "DoorStyleName", "DoorStyleMfgName")) { if ($r.ContainsKey($k) -and (Loose $r[$k]) -eq $w -and $w) { return [int]$id } }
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
function N($v) { if (Blank $v) { return $null }; return [double]$v }
function B($v) { return [bool]($v -eq $true -or "$v" -eq "True") }

# ---- one plan into Access ---------------------------------------------------------
function Write-Plan($plan, [int] $jobId, [string] $who) {
  if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }
  if ([int]$plan.v -ne 1) { throw "This program reads plan version 1; the portal sent $($plan.v)." }
  if (@($plan.problems).Count) { throw "The plan still has things to fix." }
  $lines = @($plan.lines)
  if (-not $lines.Count) { throw "The plan has no doors." }
  $kind = [string]$plan.kind
  $backup = Backup $jobId
  Log "job ${jobId}: backup $backup"
  $cn = Open-Db $WriteDatabase -Write
  $made = [ordered]@{ backup = $backup; door_order_ids = @(); panel_ids = @() }
  $logRows = New-Object System.Collections.Generic.List[string]
  try {
    $Lk = Lookups $cn
    $now = Get-Date
    $createdBy = $Lk.ashley
    $reviewer = $Lk.employees[(Loose ((Str $plan.reviewedBy) -split '\s+')[0])]
    if (-not $reviewer) { $reviewer = $createdBy }
    # every line checked against Access's lists before anything is written
    $resolved = @()
    $bad = @()
    foreach ($l in $lines) {
      $sid = Resolve-Style $Lk $l
      $tid = [int]$l.typeId
      if (-not $Lk.types.ContainsKey($tid)) { $bad += "Door $($l.openingText): door type $tid is not in Access" }
      if (-not $sid) { $bad += "Door $($l.openingText): style '$($l.style)' is not in Access" }
      $cid = Resolve-Colour $Lk $l
      $custom = (Str $l.paint) -match '^custom'
      if (-not $cid -and -not $custom -and (Str $l.paint)) { $bad += "Door $($l.openingText): paint '$($l.paint)' is not in Access" }
      if ($null -eq $l.opening -or "$($l.opening)" -notmatch '^\d+$') { $bad += "Door $($l.openingText): door number is not a whole number" }
      $resolved += @{ line = $l; styleId = $sid; colourId = $cid }
    }
    if ($bad.Count) { return @{ status = "refused"; message = ($bad -join "; ") } }

    $cn.BeginTrans() | Out-Null
    try {
      if ($kind -eq "new") {
        $c = $plan.client
        # never twice: the same customer name on a Deal Doors estimate already
        $dup = One $cn ("select EstimateNo from Estimates where SaleTypeID = $($Lk.saleType) and FirstName = '" + ((Str $c.firstName) -replace "'", "''") + "' and LastName = '" + ((Str $c.lastName) -replace "'", "''") + "'")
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
            ProductTypeDetailValue_Checkbox = $(if (Blank $d["C"]) { $null } else { [int]$d["C"] }); DateTimeCreated = $now; CreatedBy = $createdBy })); $nDet++
        }
        $made.client_id = $clientId; $made.contact_id = $contactId; $made.address_id = $addressId
        $made.estimate_id = $estimateId; $made.estimate_no = $estNo; $made.order_id = $orderId; $made.order_no = $ordNo
        $made.product_selected_id = $psId; $made.product_details = $nDet
        $logRows.Add("Clients,$clientId"); $logRows.Add("Contacts,$contactId"); $logRows.Add("Addresses,$addressId")
        $logRows.Add("Estimates,$estimateId"); $logRows.Add("Orders,$orderId"); $logRows.Add("ProductsSelectedList,$estimateId"); $logRows.Add("ProductsSelected,$psId")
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
          DoorOrderWidth = N $l.orderW; DoorOrderHeight = N $l.orderH; DoorOrderThickness = Str $l.thickness
          DoorOrderOverlap = N $l.overlap; DoorNote = $(if (Str $l.note) { Str $l.note } else { $null })
          DoorStyleModelList = StyleName $st
          DoorResizedWidth = N $l.resizedW; DoorResizedHeight = N $l.resizedH
          DoorCutOnRouter = B $l.cutOnRouter; DoorBoreHandleHole = B $l.bore
          DoorPaintColourID = $(if ($x.colourId) { [int]$x.colourId } else { 0 }); DoorPaintColourName = $(if ($paintName) { $paintName } else { $null })
          DoorHingeQuantity = $(if (Blank $l.hingeQty) { $null } else { [int]$l.hingeQty }); DoorHingeSize = N $l.hingeSize; DoorHingeRadius = N $l.hingeRadius
          DoorMagCatch = B $l.magCatch; DoorAstragal = B $l.astragal; DoorFlushBolt = B $l.flushBolt
          DoorPanelCutWidth = N $l.cutW; DoorPanelCutHeight = N $l.cutH
          DoorAddPine = $false; DoorAddFloorStrip = $false
          DoorValanceLength = N $l.valance; DoorRollerSetNumber = $(if (Blank $l.rollers) { 0 } else { [int]$l.rollers })
          DoorBumpStops = B $l.bumpStops; DoorBumpStopLength_L = N $l.bumpL; DoorBumpStopLength_R = N $l.bumpR
          DoorHandleTypeID = 0; DoorHandleFinishID = 0; DoorHandleStyleID = 0; DoorHandleID = 0; DoorTrimStyleID = 0
          DoorBarnTrack = B $l.barnTrack
          DoorOrderStatusID = $Lk.doorOrderStatus; DoorProductionStatusID = $Lk.doorProdStatus
          DoorReviewed = $true; DateTimeReviewedBy = $now; DoorReviewedBy = $reviewer
          DateTimeCreated = $now; CreatedBy = $createdBy
          DoorJamb = B $l.jamb; DoorJambThickness = $(if (Str $l.jambThickness) { Str $l.jambThickness } else { "0" })
          DoorRouterStop = B $l.routerStop; DoorReRail = B $l.reRail; DoorReStile = B $l.reStile
        }
        $doId = Insert $cn "DoorOrders" $v
        $made.door_order_ids += $doId; $logRows.Add("DoorOrders,$doId")
        foreach ($p in @($l.panels)) {
          $pid = Insert $cn "DoorOrderPanels" ([ordered]@{ DoorOrderID = $doId; DoorStyleID = [int]$x.styleId
            DoorModel = $(if (Str $p.model) { Str $p.model } else { $null }); DoorNumber = [int]$p.number; DoorPosition = Str $p.position
            DoorActive = B $p.active; DoorPin = B $p.pin })
          $made.panel_ids += $pid; $logRows.Add("DoorOrderPanels,$pid")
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
  $msg = $(if ($kind -eq "new") { "Estimate $($made.estimate_no), job $($made.order_no), $($lines.Count) door lines" } else { "$($lines.Count) door lines into job $($made.order_no)" })
  return @{ status = "written"; message = $msg; result = $made }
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
  try {
    $r = Write-Plan $saved.plan ([int]$saved.id) ""
  } catch {
    $r = @{ status = "failed"; message = "Nothing written (the transaction was rolled back): " + $_.Exception.Message }
  }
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
        $t = Api @{ action = "take" }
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

if (-not $NoRun) { Run }
