# =====================================================================
#  GIDC  ·  Access write probe, READ ONLY   (dealer order to Access, step 0)
#
#  Andrew, 11 Dec 2026: a button on the admin side of the dealer portal
#  that writes a dealer order (customer, address, phone) and its doors
#  straight into Access, in place of download the Excel, make the
#  customer by hand, upload the Excel.
#
#  Before a single row is written, this looks at exactly what the office
#  makes today, so the write can copy it field for field:
#
#    1. every table that hangs off an estimate, an order or a door line
#    2. every column of the tables a new order touches: type, size,
#       required or not, default, autonumber or not
#    3. the keys and relationships between them
#    4. the last few dealer orders and retail orders, column by column,
#       which columns the office and the Excel upload fill and with what
#    5. the highest numbers in use (EstimateID, OrderNo, OrderID)
#    6. where the Access front end files are, since the Excel upload
#       button lives in the front end, not in Grinyer_be.accdb
#
#  It opens the database with Mode=Read. It writes nothing and sends
#  nothing. Names, addresses, phone numbers, emails, notes and prices are
#  never printed: a text value on the customer tables shows only its
#  length, and money shows as "hidden".
#
#      powershell -ExecutionPolicy Bypass -File .\gidc-access-write-probe.ps1
#
#  It saves access-write-probe-result.txt beside itself.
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
  $OutFile = Join-Path $here "access-write-probe-result.txt"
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

Out2 ("GIDC Access write probe, read only  ·  {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm")) "Cyan"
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

# ---- 1. which tables hang off an estimate, an order or a door line ----
Out2 "1. TABLES THAT HANG OFF AN ESTIMATE, AN ORDER OR A DOOR LINE" "Cyan"
$linkCols = @("EstimateID", "OrderID", "DoorOrderID", "ProductSelectedID", "ClientID")
$related = @()
foreach ($t in $tables) {
  $names = @($colInfo[$t] | ForEach-Object { $_.name })
  $hits = @($linkCols | Where-Object { $names -contains $_ })
  if ($hits.Count) {
    $n = Scalar "select count(*) from [$t]"
    Out2 ("  {0,-38} {1,9} rows   has {2}" -f $t, $n, ($hits -join ", "))
    $related += $t
  }
}
Out2 ""

# ---- 2. the columns of the tables a new order touches ------------------
$core = @("Estimates", "Orders", "DoorOrders", "DoorOrderPanels", "ProductsSelected", "ProductsSelectedDetails", "Clients")
Out2 "2. EVERY COLUMN OF THE TABLES A NEW ORDER TOUCHES" "Cyan"
foreach ($t in $core) {
  if ($tables -notcontains $t) { Out2 ("  no table called {0}" -f $t) "Yellow"; continue }
  # autonumber, from the field properties of an empty read
  $auto = @{}
  try {
    $r = New-Object -ComObject ADODB.Recordset
    $r.Open("select * from [$t] where 1=0", $cn, 0, 1)
    for ($i = 0; $i -lt $r.Fields.Count; $i++) {
      $f = $r.Fields.Item($i)
      try { if ([bool]$f.Properties.Item("ISAUTOINCREMENT").Value) { $auto[[string]$f.Name] = $true } } catch { }
    }
    $r.Close()
  } catch { }
  Out2 ""
  Out2 ("  {0}  ({1} columns)" -f $t, @($colInfo[$t]).Count) "White"
  foreach ($c in (@($colInfo[$t]) | Sort-Object { $_.pos })) {
    $ty = if ($TYPES.ContainsKey($c.type)) { $TYPES[$c.type] } else { "type " + $c.type }
    if ($c.type -eq 130 -and $c.len -ne $null -and -not ($c.len -is [System.DBNull])) {
      $ty = if ([int64]$c.len -gt 255) { "Long Text" } else { "Text({0})" -f $c.len }
    }
    $flags = @()
    if ($auto.ContainsKey($c.name)) { $flags += "AUTONUMBER" }
    if (-not $c.null) { $flags += "required" }
    if ($c.def -ne "") { $flags += ("default " + $c.def) }
    Out2 ("    {0,-40} {1,-12} {2}" -f $c.name, $ty, ($flags -join ", "))
  }
}
Out2 ""

# ---- 3. keys and relationships ----------------------------------------
Out2 "3. PRIMARY KEYS AND RELATIONSHIPS" "Cyan"
try {
  $rs = $cn.OpenSchema(28)   # primary keys
  while (-not $rs.EOF) {
    $t = [string]$rs.Fields.Item("TABLE_NAME").Value
    if ($core -contains $t) { Out2 ("  key of {0}: {1}" -f $t, $rs.Fields.Item("COLUMN_NAME").Value) }
    $rs.MoveNext()
  }
  $rs.Close()
} catch { Out2 "  could not read primary keys" "Yellow" }
try {
  $rs = $cn.OpenSchema(27)   # foreign keys (relationships window)
  while (-not $rs.EOF) {
    $pt = [string]$rs.Fields.Item("PK_TABLE_NAME").Value
    $ft = [string]$rs.Fields.Item("FK_TABLE_NAME").Value
    if ($related -contains $pt -or $related -contains $ft -or $core -contains $pt -or $core -contains $ft) {
      Out2 ("  {0}.{1}  is used by  {2}.{3}" -f $pt, $rs.Fields.Item("PK_COLUMN_NAME").Value, $ft, $rs.Fields.Item("FK_COLUMN_NAME").Value)
    }
    $rs.MoveNext()
  }
  $rs.Close()
} catch { Out2 "  could not read relationships" "Yellow" }
Out2 ""

# ---- 4. the last few orders, column by column ---------------------------
function ShowOrder($label, $est) {
  Out2 ""
  Out2 ("  ===== {0} =====" -f $label) "White"
  $eid = $est["EstimateID"]; $oid = $est["OrderID"]
  Out2 "   Estimates row:" "Yellow"
  ShowRow "Estimates" $est "     "
  if ($oid -eq $null -or $oid -is [System.DBNull]) { Out2 "   (no order yet)"; return }
  foreach ($o in (Rows "select * from [Orders] where OrderID = $oid")) { Out2 "   Orders row:" "Yellow"; ShowRow "Orders" $o "     " }
  $doors = Rows "select * from [DoorOrders] where OrderID = $oid order by DoorOpeningNumber"
  Out2 ("   DoorOrders: {0} line(s). The first three:" -f $doors.Count) "Yellow"
  $k = 0
  foreach ($d in $doors) {
    if ($k -ge 3) { break }
    Out2 ("    door line {0}:" -f ($k + 1)); ShowRow "DoorOrders" $d "      "
    if ($tables -contains "DoorOrderPanels" -and $d.Contains("DoorOrderID")) {
      $p = Rows ("select * from [DoorOrderPanels] where DoorOrderID = " + $d["DoorOrderID"])
      Out2 ("      DoorOrderPanels for this line: {0} row(s)" -f $p.Count)
      foreach ($pp in $p) { ShowRow "DoorOrderPanels" $pp "        "; Out2 "        --" }
    }
    $k++
  }
  if ($tables -contains "ProductsSelected") {
    $ps = Rows "select * from [ProductsSelected] where OrderID = $oid"
    Out2 ("   ProductsSelected: {0} row(s)" -f $ps.Count) "Yellow"
    foreach ($p in $ps) {
      ShowRow "ProductsSelected" $p "     "
      if ($tables -contains "ProductsSelectedDetails" -and $p.Contains("ProductSelectedID")) {
        $n = Scalar ("select count(*) from [ProductsSelectedDetails] where ProductSelectedID = " + $p["ProductSelectedID"])
        $f = Scalar ("select count(*) from [ProductsSelectedDetails] where ProductSelectedID = " + $p["ProductSelectedID"] + " and ProductTypeDetailValue_DateTime is not null")
        Out2 ("     ProductsSelectedDetails: {0} row(s), {1} with a date" -f $n, $f)
      }
      Out2 "     --"
    }
  }
  # every other table that points at this estimate or order: how many rows
  foreach ($t in $related) {
    if (@("Estimates","Orders","DoorOrders","DoorOrderPanels","ProductsSelected","ProductsSelectedDetails") -contains $t) { continue }
    $names = @($colInfo[$t] | ForEach-Object { $_.name })
    $w = @()
    if ($names -contains "OrderID") { $w += "OrderID = $oid" }
    if ($names -contains "EstimateID" -and $eid -ne $null) { $w += "EstimateID = $eid" }
    if (-not $w.Count) { continue }
    $n = Scalar ("select count(*) from [$t] where " + ($w -join " or "))
    if ($n -gt 0) { Out2 ("   also {0}: {1} row(s) for this customer" -f $t, $n) }
  }
}

Out2 "4. THE LAST $Examples DEALER ORDERS (made by hand plus the Excel upload)" "Cyan"
$tagWhere = ($Tags | ForEach-Object { "e.LastName like '$_ %'" }) -join " or "
$dealer = Rows "select top $Examples e.* from Estimates as e where e.OrderID is not null and ($tagWhere) order by e.OrderID desc"
$i = 0
foreach ($e in $dealer) {
  $i++
  $tag = ([string]$e["LastName"] -split '\s+')[0]
  ShowOrder ("dealer order {0} of {1}, tag {2}" -f $i, $dealer.Count, $tag) $e
}
Out2 ""
Out2 "   AND THE LAST $Examples RETAIL ORDERS, FOR COMPARISON" "Cyan"
$notTag = ($Tags | ForEach-Object { "e.LastName not like '$_ %'" }) -join " and "
$retail = Rows "select top $Examples e.* from Estimates as e where e.OrderID is not null and ($notTag) order by e.OrderID desc"
$i = 0
foreach ($e in $retail) { $i++; ShowOrder ("retail order {0} of {1}" -f $i, $retail.Count) $e }
Out2 ""

# ---- 5. the numbers in use --------------------------------------------
Out2 "5. THE HIGHEST NUMBERS IN USE" "Cyan"
Out2 ("  Estimates.EstimateID  highest {0}" -f (Scalar "select max(EstimateID) from Estimates"))
Out2 ("  Orders.OrderID        highest {0}" -f (Scalar "select max(OrderID) from Orders"))
Out2 ("  Orders.OrderNo        highest {0}" -f (Scalar "select max(OrderNo) from Orders"))
Out2 ("  DoorOrders.DoorOrderID highest {0}" -f (Scalar "select max(DoorOrderID) from DoorOrders"))
Out2 ("  dealer orders whose Orders.DealerID is filled: {0} of {1}" -f `
  (Scalar "select count(*) from Estimates as e inner join Orders as o on o.OrderID = e.OrderID where o.DealerID is not null and ($tagWhere)"),
  (Scalar "select count(*) from Estimates as e inner join Orders as o on o.OrderID = e.OrderID where ($tagWhere)"))
foreach ($t in @("def_Dealers")) {
  if ($tables -contains $t) {
    Out2 ("  {0} (ids and short names only):" -f $t)
    foreach ($d in (Rows "select * from [$t]")) {
      $bits = @(); foreach ($k in $d.Keys) { if ($k -match 'ID$|short|code|tag|abbr') { $bits += ("{0}={1}" -f $k, $d[$k]) } }
      Out2 ("    " + ($bits -join "  "))
    }
  }
}
Out2 ""

# ---- 6. where the front end is ----------------------------------------
Out2 "6. ACCESS FILES NEAR THE DATABASE (the Excel upload button is in the front end)" "Cyan"
$dir = Split-Path -Parent $Database
foreach ($d in @($dir, (Split-Path -Parent $dir))) {
  if (-not $d -or -not (Test-Path -LiteralPath $d)) { continue }
  Get-ChildItem -LiteralPath $d -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -match '^\.(accdb|accde|mdb|mde|accdr)$' } |
    ForEach-Object { Out2 ("  {0}   {1:N0} KB   saved {2:yyyy-MM-dd}" -f $_.FullName, ($_.Length / 1KB), $_.LastWriteTime) }
}
$hasAccess = [type]::GetTypeFromProgID("Access.Application") -ne $null
Out2 ("  Microsoft Access program installed on this machine: {0}" -f $(if ($hasAccess) { "yes" } else { "no" }))

$cn.Close()
Out2 ""
Out2 "Done. Nothing in Access was changed, and no names, addresses, phones, emails, notes or prices are in this file." "Green"
Finish 0
