# =====================================================================
#  GIDC  ·  Access write probe 2, READ ONLY   (dealer order to Access)
#
#  The first probe (11 Dec 2026) showed that making a dealer customer by
#  hand writes more than Estimates and Orders: Clients, Contacts and
#  Addresses rows, a ProductsSelected row with 12 detail rows, and a
#  ProductsSelectedList row. And that the Excel upload fills more door
#  columns than the Excel sends. This one looks at those:
#
#    1. the columns of Contacts, Addresses, ProductsSelectedList
#    2. those rows on the last 3 dealer orders, plus the 12 detail rows
#    3. the lookup values a dealer order uses (status 7, lead source 46,
#       sale type 4, order status 4, staff 1, 2 and 3)
#    4. door lines that are NOT a plain single swing (doubles, bifolds,
#       bypass, barn, pocket), with their panel rows, so the writer
#       copies how the upload handles leaves and track
#    5. how EstimateNo and OrderNo are numbered
#    6. the shape of what the office types for a dealer customer (is the
#       first name a street number, is the phone the dealer's own),
#       counts only, never the values
#    7. where the Access front end file is
#
#  Opens the database with Mode=Read. Writes nothing, sends nothing.
#  No customer name, address, phone, email, note or price is printed.
#
#  It saves access-write-probe-2-result.txt beside itself.
# =====================================================================
[CmdletBinding()]
param(
  [string]   $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string[]] $Tags = @("SFD", "CIN", "CDC", "PIT"),
  [int]      $Examples = 3,
  [string]   $OutFile
)

if (-not $OutFile) {
  $here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
  $OutFile = Join-Path $here "access-write-probe-2-result.txt"
}
$script:ProbeOutLines = New-Object System.Collections.Generic.List[string]
function Out2($text = "", $colour = "Gray") {
  Write-Host $text -ForegroundColor $colour
  $script:ProbeOutLines.Add([string]$text)
}
function Finish($code) {
  try {
    [System.IO.File]::WriteAllLines($OutFile, $script:ProbeOutLines)
    Write-Host ""; Write-Host ("Saved to {0}" -f $OutFile) -ForegroundColor Cyan
  } catch { Write-Host ("Could not save: {0}" -f $_.Exception.Message) -ForegroundColor Red }
  exit $code
}

# Column names whose values are never printed.
$HIDE  = 'name|addr|street|city|town|prov|postal|zip|phone|cell|mobile|fax|email|e_mail|note|comment|contact|memo|instruct|password|pwd|lot|unit|suite|buzz|direction'
$MONEY = 'price|cost|amount|total|profit|commission|paid|deposit|balance|tax|discount|charge|payment|invoice|msrp|value_currency'
# Tables whose free text is about the customer, so every text value there is hidden.
$CUSTOMER_TABLES = @("Estimates", "Orders", "Clients")

Out2 ("GIDC Access write probe 2, read only  ·  {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm")) "Cyan"
if (-not (Test-Path -LiteralPath $Database)) { Out2 ("Cannot see {0}" -f $Database) "Red"; Finish 1 }
$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) {
  try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
}
if (-not $opened) {
  $bits = if ([Environment]::Is64BitProcess) { "64 bit" } else { "32 bit" }
  Out2 ("Could not open the database read only. This is {0} PowerShell and needs a {0} Access engine." -f $bits) "Red"
  Finish 1
}
Out2 "Opened read only. Nothing in Access is changed by this." "Green"
Out2 ""

function Rows($sql) {
  $out = @()
  try { $r = $cn.Execute($sql) } catch { Out2 ("  could not read: {0}" -f $_.Exception.Message) "Yellow"; return ,@() }
  while (-not $r.EOF) {
    $h = [ordered]@{}
    for ($i = 0; $i -lt $r.Fields.Count; $i++) { $h[[string]$r.Fields.Item($i).Name] = $r.Fields.Item($i).Value }
    $out += ,$h
    $r.MoveNext()
  }
  $r.Close()
  return ,$out
}
function Scalar($sql) {
  try { $r = $cn.Execute($sql); $v = $r.Fields.Item(0).Value; $r.Close(); return $v } catch { return $null }
}
function Shown($table, $col, $v) {
  if ($v -eq $null -or $v -is [System.DBNull]) { return $null }
  if ($col -match $MONEY) { return "(money, hidden)" }
  if ($v -is [string]) {
    if ($v.Trim() -eq "") { return $null }
    if ($col -match $HIDE -or $CUSTOMER_TABLES -contains $table) { return ("(text, {0} characters)" -f $v.Length) }
    $s = $v -replace "[\r\n]+", " "
    if ($s.Length -gt 60) { $s = $s.Substring(0, 60) + "..." }
    return '"' + $s + '"'
  }
  if ($v -is [datetime]) { return $v.ToString("yyyy-MM-dd HH:mm") }
  if ($v -is [byte[]]) { return "(binary)" }
  return [string]$v
}
function ShowRow($table, $row, $indent) {
  $empty = @()
  foreach ($k in $row.Keys) {
    $s = Shown $table $k $row[$k]
    if ($s -eq $null) { $empty += $k } else { Out2 ("{0}{1} = {2}" -f $indent, $k, $s) }
  }
  if ($empty.Count) { Out2 ("{0}left empty: {1}" -f $indent, ($empty -join ", ")) "DarkGray" }
}

# ---- every table ------------------------------------------------------
$tables = @()
$rs = $cn.OpenSchema(20)
while (-not $rs.EOF) {
  $t = [string]$rs.Fields.Item("TABLE_NAME").Value
  if ([string]$rs.Fields.Item("TABLE_TYPE").Value -eq "TABLE" -and $t -notlike "MSys*") { $tables += $t }
  $rs.MoveNext()
}
$rs.Close()
$tables = @($tables | Sort-Object)

# every column of every table, from the schema (adSchemaColumns = 4)
$colInfo = @{}
$rs = $cn.OpenSchema(4)
while (-not $rs.EOF) {
  $t = [string]$rs.Fields.Item("TABLE_NAME").Value
  if ($tables -contains $t) {
    if (-not $colInfo.ContainsKey($t)) { $colInfo[$t] = @() }
    $def = $rs.Fields.Item("COLUMN_DEFAULT").Value
    $colInfo[$t] += ,([ordered]@{
      name = [string]$rs.Fields.Item("COLUMN_NAME").Value
      pos  = [int]$rs.Fields.Item("ORDINAL_POSITION").Value
      type = [int]$rs.Fields.Item("DATA_TYPE").Value
      null = [bool]$rs.Fields.Item("IS_NULLABLE").Value
      len  = $rs.Fields.Item("CHARACTER_MAXIMUM_LENGTH").Value
      def  = if ($def -eq $null -or $def -is [System.DBNull]) { "" } else { [string]$def }
    })
  }
  $rs.MoveNext()
}
$rs.Close()
$TYPES = @{ 2="Integer"; 3="Long"; 4="Single"; 5="Double"; 6="Currency"; 7="Date"; 11="Yes/No";
            17="Byte"; 72="GUID"; 128="Binary"; 130="Text"; 131="Decimal"; 205="OLE/Attachment" }
$tagWhere = ($Tags | ForEach-Object { "e.LastName like '$_ %'" }) -join " or "
function ColsOf($t) {
  if (-not $colInfo.ContainsKey($t)) { return @() }
  return @(@($colInfo[$t]) | Sort-Object { $_.pos } | ForEach-Object { $_.name })
}
function ListCols($t) {
  if ($tables -notcontains $t) { Out2 ("  no table called {0}" -f $t) "Yellow"; return }
  Out2 ""
  Out2 ("  {0}" -f $t) "White"
  foreach ($c in (@($colInfo[$t]) | Sort-Object { $_.pos })) {
    $ty = if ($TYPES.ContainsKey($c.type)) { $TYPES[$c.type] } else { "type " + $c.type }
    $flags = @()
    if (-not $c.null) { $flags += "required" }
    if ($c.def -ne "") { $flags += ("default " + $c.def) }
    Out2 ("    {0,-40} {1,-12} {2}" -f $c.name, $ty, ($flags -join ", "))
  }
}

# ---- 1. columns --------------------------------------------------------
Out2 "1. COLUMNS OF THE OTHER TABLES A NEW CUSTOMER GETS" "Cyan"
foreach ($t in @("Contacts", "Addresses", "ProductsSelectedList")) { ListCols $t }
Out2 ""

# ---- 2. those rows on the last 3 dealer orders ---------------------------
Out2 "2. THOSE ROWS ON THE LAST 3 DEALER ORDERS" "Cyan"
$dealer = Rows "select top 3 e.EstimateID, e.OrderID, e.ClientID, e.ContactID, e.AddressID from Estimates as e where e.OrderID is not null and ($tagWhere) order by e.OrderID desc"
$n = 0
foreach ($e in $dealer) {
  $n++
  Out2 ""
  Out2 ("  ===== dealer order {0}, EstimateID {1} =====" -f $n, $e["EstimateID"]) "White"
  foreach ($pair in @(@("Clients","ClientID",$e["ClientID"]), @("Contacts","ContactID",$e["ContactID"]), @("Addresses","AddressID",$e["AddressID"]))) {
    $t = $pair[0]; $k = $pair[1]; $v = $pair[2]
    if ($tables -notcontains $t -or $v -eq $null -or $v -is [System.DBNull]) { continue }
    $rows = Rows "select * from [$t] where [$k] = $v"
    Out2 ("   {0} row(s) in {1} with {2} {3}:" -f $rows.Count, $t, $k, $v) "Yellow"
    foreach ($r in $rows) { ShowRow "Clients" $r "     " }
    # how many rows of this table point at this client (more than one contact or address?)
    if ($k -ne "ClientID" -and (ColsOf $t) -contains "ClientID") {
      $c = Scalar ("select count(*) from [$t] where ClientID = " + $e["ClientID"])
      Out2 ("     {0} row(s) in {1} for this client" -f $c, $t)
    }
  }
  foreach ($r in (Rows ("select * from [ProductsSelectedList] where EstimateID = " + $e["EstimateID"]))) {
    Out2 "   ProductsSelectedList row:" "Yellow"; ShowRow "ProductsSelectedList" $r "     "
  }
  $ps = Rows ("select ProductSelectedID, ProductTypeID from [ProductsSelected] where OrderID = " + $e["OrderID"])
  foreach ($p in $ps) {
    Out2 ("   ProductsSelected {0}, product type {1}, its detail rows:" -f $p["ProductSelectedID"], $p["ProductTypeID"]) "Yellow"
    $det = Rows ("select d.ProductTypeDetailID, t.ProductTypeDetailName, d.ProductTypeDetailValue_Checkbox, d.ProductTypeDetailValue_Number, d.ProductTypeDetailValue_Text, d.ProductTypeDetailValue_DateTime, d.DateTimeCreated, d.CreatedBy from ProductsSelectedDetails as d left join def_ProductTypeDetails as t on t.ProductTypeDetailID = d.ProductTypeDetailID where d.ProductSelectedID = " + $p["ProductSelectedID"] + " order by d.ProductTypeDetailID")
    foreach ($d in $det) {
      $vals = @()
      foreach ($c in @("ProductTypeDetailValue_Checkbox", "ProductTypeDetailValue_Number", "ProductTypeDetailValue_Text", "ProductTypeDetailValue_DateTime")) {
        $s = Shown "ProductsSelectedDetails" $c $d[$c]
        if ($s -ne $null) { $vals += ("{0}={1}" -f ($c -replace 'ProductTypeDetailValue_', ''), $s) }
      }
      if (-not $vals.Count) { $vals = @("all empty") }
      Out2 ("     detail {0,4}  {1,-34} {2}   created {3} by {4}" -f $d["ProductTypeDetailID"], $d["ProductTypeDetailName"], ($vals -join "  "), (Shown "x" "DateTimeCreated" $d["DateTimeCreated"]), $d["CreatedBy"])
    }
  }
}
Out2 ""

# ---- 3. lookups -----------------------------------------------------------
Out2 "3. THE LOOKUP VALUES A DEALER ORDER USES" "Cyan"
function Look($t, $idCol, $ids) {
  if ($tables -notcontains $t) { Out2 ("  no table called {0}" -f $t) "Yellow"; return }
  $w = if ($ids) { " where [$idCol] in (" + ($ids -join ",") + ")" } else { "" }
  foreach ($r in (Rows "select * from [$t]$w order by [$idCol]")) {
    $bits = @()
    foreach ($k in $r.Keys) {
      if ($k -match 'pass|pwd|pin|sin|birth|wage|rate|salary|phone|email|addr') { continue }
      $v = $r[$k]
      if ($v -eq $null -or $v -is [System.DBNull] -or [string]$v -eq "") { continue }
      if ($v -is [byte[]]) { continue }
      $bits += ("{0}={1}" -f $k, $v)
    }
    Out2 ("  {0}: {1}" -f $t, ($bits -join "  "))
  }
}
Look "def_EstimateStatus" "EstimateStatusID" $null
Look "def_OrderStatus" "OrderStatusID" $null
Look "def_SaleTypes" "SaleTypeID" $null
Look "def_LeadSources" "LeadSourceID" @(46)
Look "def_Locations" "LocationID" $null
Look "def_ProductTypes" "ProductTypeID" @(1)
# staff 1, 2, 3: first name and title only, never a password
if ($tables -contains "def_Employees") {
  $ec = ColsOf "def_Employees"
  $want = @($ec | Where-Object { $_ -match '^EmployeeID$|first|title|position|role|active|department' -and $_ -notmatch 'pass|pwd' })
  foreach ($r in (Rows ("select " + (($want | ForEach-Object { "[$_]" }) -join ", ") + " from def_Employees where EmployeeID in (1,2,3)"))) {
    Out2 ("  def_Employees: " + (($r.Keys | ForEach-Object { "{0}={1}" -f $_, $r[$_] }) -join "  "))
  }
}
Out2 ""

# ---- 4. door lines that are not a plain single swing ----------------------
Out2 "4. DEALER DOOR LINES THAT ARE NOT A PLAIN SINGLE SWING (newest first, 4 of each door type)" "Cyan"
$show = @("DoorOpeningNumber","DoorTypeID","DoorProductTypeID","DoorQuantity","DoorOpeningWidth","DoorOpeningHeight","DoorWidthManual","DoorHeightManual","DoorOrderWidth","DoorOrderHeight","DoorResizedWidth","DoorResizedHeight","DoorOrderOverlap","DoorPanelCutWidth","DoorPanelCutHeight","DoorHingeQuantity","DoorHingeSize","DoorTrackNumber","DoorTrackLength","DoorValanceLength","DoorFloorGuideNumber","DoorFingerPullNumber","DoorRollerSetNumber","DoorBumpStops","DoorMagCatch","DoorAstragal","DoorFlushBolt","DoorBarnTrack","DoorCutOnRouter","DoorBoreHandleHole","DoorJamb","DoorJambThickness","DoorReRail","DoorReStile","DoorStyleModelList","DoorProductionStatusID","DoorReviewed","CreatedBy")
$types = Rows ("select distinct d.DoorTypeID from (DoorOrders as d inner join Estimates as e on e.OrderID = d.OrderID) where ($tagWhere)")
foreach ($ty in $types) {
  $tid = $ty["DoorTypeID"]
  if ($tid -eq $null -or $tid -is [System.DBNull]) { continue }
  $doorLines = Rows ("select top 4 d.* from (DoorOrders as d inner join Estimates as e on e.OrderID = d.OrderID) where ($tagWhere) and d.DoorTypeID = $tid and (d.DoorTypeID <> 1 or d.DoorQuantity > 1) order by d.DoorOrderID desc")
  if (-not $doorLines.Count) { continue }
  Out2 ""
  Out2 ("  ===== door type {0} =====" -f $tid) "White"
  foreach ($d in $doorLines) {
    $bits = @()
    foreach ($c in $show) {
      if (-not $d.Contains($c)) { continue }
      $s = Shown "DoorOrders" $c $d[$c]
      if ($s -ne $null -and $s -ne "0" -and $s -ne "False") { $bits += ("{0}={1}" -f ($c -replace '^Door', ''), $s) }
    }
    Out2 ("    line: " + ($bits -join "  "))
    foreach ($p in (Rows ("select DoorStyleID, DoorModel, DoorNumber, DoorPosition, PreviousDoorCount, DoorActive, DoorPin from DoorOrderPanels where DoorOrderID = " + $d["DoorOrderID"] + " order by DoorOrderPanelID"))) {
      $pb = @(); foreach ($k in $p.Keys) { $s = Shown "DoorOrderPanels" $k $p[$k]; if ($s -ne $null) { $pb += ("{0}={1}" -f $k, $s) } }
      Out2 ("      panel: " + ($pb -join "  "))
    }
  }
}
Out2 ""

# ---- 5. numbering ---------------------------------------------------------
Out2 "5. HOW ESTIMATENO AND ORDERNO ARE NUMBERED (last 8 of each)" "Cyan"
foreach ($r in (Rows "select top 8 EstimateID, EstimateNo, DateTimeCreated from Estimates order by EstimateID desc")) {
  Out2 ("  EstimateID {0}  EstimateNo {1}  made {2}" -f $r["EstimateID"], $r["EstimateNo"], (Shown "x" "d" $r["DateTimeCreated"]))
}
Out2 ("  highest EstimateNo {0}, estimates with no EstimateNo {1}, EstimateNo used twice {2}" -f `
  (Scalar "select max(EstimateNo) from Estimates"),
  (Scalar "select count(*) from Estimates where EstimateNo is null"),
  (Scalar "select count(*) from (select EstimateNo from Estimates where EstimateNo is not null group by EstimateNo having count(*) > 1)"))
foreach ($r in (Rows "select top 8 OrderID, OrderNo, EstimateID, DateTimeCreated from Orders order by OrderID desc")) {
  Out2 ("  OrderID {0}  OrderNo {1}  EstimateID {2}  made {3}" -f $r["OrderID"], $r["OrderNo"], $r["EstimateID"], (Shown "x" "d" $r["DateTimeCreated"]))
}
Out2 ("  OrderNo used twice: {0}" -f (Scalar "select count(*) from (select OrderNo from Orders where OrderNo is not null group by OrderNo having count(*) > 1)"))
Out2 ""

# ---- 6. the shape of a dealer customer ------------------------------------
Out2 "6. WHAT THE OFFICE TYPES FOR A DEALER CUSTOMER (counts only, last 20 per tag)" "Cyan"
foreach ($tag in $Tags) {
  $rows = Rows "select top 20 e.FirstName, e.PhoneNumbers, e.Address1, e.City, e.Province, e.PostalCode, e.EmailAddresses from Estimates as e where e.OrderID is not null and e.LastName like '$tag %' order by e.OrderID desc"
  if (-not $rows.Count) { continue }
  $digits = @($rows | Where-Object { [string]$_["FirstName"] -match '^\s*\d+\s*$' }).Count
  $emptyF = @($rows | Where-Object { [string]$_["FirstName"] -eq "" -or $_["FirstName"] -is [System.DBNull] }).Count
  $phones = @($rows | ForEach-Object { ([string]$_["PhoneNumbers"]) -replace '\D', '' } | Where-Object { $_ -ne "" })
  $topPhone = @($phones | Group-Object | Sort-Object Count -Descending | Select-Object -First 1)
  $same = if ($topPhone.Count) { $topPhone[0].Count } else { 0 }
  $addrStartsNum = @($rows | Where-Object { [string]$_["Address1"] -match '^\s*\d' }).Count
  $firstIsAddrNum = @($rows | Where-Object { $f = ([string]$_["FirstName"]).Trim(); $f -ne "" -and ([string]$_["Address1"]).Trim().StartsWith($f + " ") }).Count
  $cities = @($rows | ForEach-Object { ([string]$_["City"]).Trim().ToUpper() } | Where-Object { $_ -ne "" } | Select-Object -Unique).Count
  $provs = (@($rows | ForEach-Object { ([string]$_["Province"]).Trim().ToUpper() } | Where-Object { $_ -ne "" } | Select-Object -Unique) -join ",")
  $postal = @($rows | Where-Object { [string]$_["PostalCode"] -ne "" -and -not ($_["PostalCode"] -is [System.DBNull]) }).Count
  Out2 ("  {0}: {1} orders. First name is only digits on {2}, empty on {3}, equals the start of the address on {4}. Phone filled on {5}, the most common phone is on {6} of them. Address starts with a number on {7}. {8} different cities. Province {9}. Postal code on {10}." -f `
    $tag, $rows.Count, $digits, $emptyF, $firstIsAddrNum, $phones.Count, $same, $addrStartsNum, $cities, $provs, $postal)
}
Out2 ""

# ---- 7. where the front end is --------------------------------------------
Out2 "7. ACCESS FRONT END FILES ON THIS SERVER (names, sizes, dates)" "Cyan"
$roots = @((Split-Path -Parent $Database), "C:\GIDC", "D:\ServerFolders", "C:\Users\Public\Desktop", ([Environment]::GetFolderPath("Desktop")))
$seen = @{}
foreach ($root in $roots) {
  if (-not $root -or -not (Test-Path -LiteralPath $root)) { continue }
  $found = @()
  try {
    $found = @(Get-ChildItem -LiteralPath $root -Recurse -Depth 3 -File -ErrorAction SilentlyContinue |
      Where-Object { $_.Extension -match '^\.(accdb|accde|accdr|mdb|mde|lnk)$' })
  } catch { }
  foreach ($f in $found) {
    if ($f.Extension -eq ".lnk") {
      try {
        $t = (New-Object -ComObject WScript.Shell).CreateShortcut($f.FullName).TargetPath
        if ($t -match '\.(accdb|accde|accdr|mdb|mde)$') { Out2 ("  shortcut {0}  points to  {1}" -f $f.FullName, $t) }
      } catch { }
      continue
    }
    if ($seen.ContainsKey($f.FullName)) { continue }
    $seen[$f.FullName] = 1
    Out2 ("  {0}   {1:N0} KB   saved {2:yyyy-MM-dd}" -f $f.FullName, ($f.Length / 1KB), $f.LastWriteTime)
  }
}

$cn.Close()
Out2 ""
Out2 "Done. Nothing in Access was changed, and no customer names, addresses, phones, emails, notes or prices are in this file." "Green"
Finish 0
