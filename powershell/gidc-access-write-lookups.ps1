# =====================================================================
#  GIDC  ·  Access lists the order writer looks names up in, READ ONLY
#           (Write To Access build, 19 Dec 2026)
#
#  Andrew approved the map on 19 Dec 2026. The writer turns every name on
#  a portal order (door type, style, paint colour, handle, frame colour,
#  insert) into Access's own number by looking it up in Access's own
#  lists at the moment of writing. This prints those lists, every column
#  and every row, so the writer can be built against the real names.
#
#  It also checks the two paths the writer uses: the share path it reads
#  and the local path it would write (exists, size, locked or not).
#
#  Opened with Mode=Read. Nothing is changed. Prints no customer names,
#  addresses, phone numbers or prices.
#
#      .\gidc-access-write-lookups.ps1
# =====================================================================
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $WriteDatabase = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",
  [int] $MaxRows = 400
)
$ErrorActionPreference = "Stop"
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }

Say ("GIDC Access write lookups, read only, {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm")) "Cyan"
foreach ($p in @($Database, $WriteDatabase)) {
  if (Test-Path -LiteralPath $p) {
    $f = Get-Item -LiteralPath $p
    $lock = [IO.Path]::ChangeExtension($p, ".laccdb")
    Say ("  {0}: {1:N0} bytes, changed {2:yyyy-MM-dd HH:mm}, lock file {3}" -f $p, $f.Length, $f.LastWriteTime, $(if (Test-Path -LiteralPath $lock) { "PRESENT (someone has it open)" } else { "none" }))
  } else { Say "  $p : NOT FOUND" "Yellow" }
}

$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) {
  try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
}
if (-not $opened) { Say "Could not open the database read only." "Red"; exit 1 }

$tables = @()
$rs = $cn.OpenSchema(20)
while (-not $rs.EOF) {
  if ([string]$rs.Fields.Item("TABLE_TYPE").Value -eq "TABLE") { $tables += [string]$rs.Fields.Item("TABLE_NAME").Value }
  $rs.MoveNext()
}
$rs.Close()
Say ""
Say "ALL def_ TABLES:" "Cyan"
Say ("  " + (($tables | Where-Object { $_ -like "def_*" } | Sort-Object) -join ", "))

# the door lists, printed whole
$want = $tables | Where-Object { $_ -like "def_*" -and $_ -match "Door|Paint|Colour|Color|Handle|Trim|Insert|Frame|Hinge|Glissade|Style|ProductType|Core|Thick" } | Sort-Object
foreach ($t in $want) {
  Say ""
  try {
    $r = $cn.Execute("select count(*) from [$t]"); $n = [int]$r.Fields.Item(0).Value; $r.Close()
    $r = $cn.Execute("select * from [$t]")
    $names = @(); for ($i = 0; $i -lt $r.Fields.Count; $i++) { $names += $r.Fields.Item($i).Name }
    Say ("== {0}  ({1} rows)  columns: {2}" -f $t, $n, ($names -join ", ")) "Cyan"
    $k = 0
    while (-not $r.EOF -and $k -lt $MaxRows) {
      $vals = @()
      for ($i = 0; $i -lt $r.Fields.Count; $i++) {
        $v = $r.Fields.Item($i).Value
        if ($null -eq $v -or $v -is [DBNull]) { $v = "" }
        elseif ($v -is [byte[]]) { $v = "(binary)" }
        $v = ([string]$v) -replace "[\r\n]+", " "
        if ($v.Length -gt 60) { $v = $v.Substring(0, 60) + "..." }
        $vals += $v
      }
      Say ("  " + ($vals -join " | "))
      $r.MoveNext(); $k++
    }
    $r.Close()
  } catch { Say "  could not read: $($_.Exception.Message)" "Yellow" }
}

# what the office has put on recent door lines for the things the writer fills
Say ""
Say "RECENT DOOR LINES (last 300), how often each field is filled:" "Cyan"
$cols = "DoorHingeQuantity, DoorHingeSize, DoorHingeRadius, DoorHandleTypeID, DoorHandleFinishID, DoorHandleStyleID, DoorHandleID, DoorTrimStyleID, DoorFrameColourID, DoorInsertTypeID, DoorInsertColourID, DoorPaintColourCode, DoorBumpStops, DoorBumpStopLength_L, DoorBumpStopLength_R, DoorValanceLength, DoorTrackNumber, DoorTrackLength, DoorFloorGuideNumber, DoorFingerPullNumber, DoorNote, DoorRouterStop, DoorWidthManual, DoorHeightManual"
$r = $cn.Execute("select top 300 DoorTypeID, $cols from DoorOrders order by DoorOrderID desc")
$fill = @{}; $ex = @{}; $tot = 0
while (-not $r.EOF) {
  $tot++
  for ($i = 1; $i -lt $r.Fields.Count; $i++) {
    $nm = $r.Fields.Item($i).Name; $v = $r.Fields.Item($i).Value
    $has = -not ($null -eq $v -or $v -is [DBNull] -or "$v" -eq "" -or "$v" -eq "0" -or "$v" -eq "False")
    if ($has) {
      $fill[$nm] = 1 + [int]$fill[$nm]
      if ($nm -ne "DoorNote" -and $nm -ne "DoorPaintColourCode") {
        if (-not $ex[$nm]) { $ex[$nm] = New-Object System.Collections.Generic.List[string] }
        $s = "type " + $r.Fields.Item(0).Value + ": " + $v
        if ($ex[$nm].Count -lt 6 -and -not $ex[$nm].Contains($s)) { $ex[$nm].Add($s) }
      }
    }
  }
  $r.MoveNext()
}
$r.Close()
foreach ($c in ($cols -split ",\s*")) {
  $e = if ($ex[$c]) { "  e.g. " + ($ex[$c] -join "; ") } else { "" }
  Say ("  {0,-24} {1,4} of {2}{3}" -f $c, [int]$fill[$c], $tot, $e)
}

# panel numbering: PreviousDoorCount and DoorNumber on recent multi door lines
Say ""
Say "PANEL ROWS ON THE LAST 40 LINES WITH 2 OR MORE DOORS (line, type, qty: number position active pin previous):" "Cyan"
$r = $cn.Execute("select top 40 DoorOrderID, OrderID, DoorOpeningNumber, DoorTypeID, DoorQuantity from DoorOrders where DoorQuantity > 1 order by DoorOrderID desc")
$lines = @(); while (-not $r.EOF) { $lines += ,@($r.Fields.Item(0).Value, $r.Fields.Item(1).Value, $r.Fields.Item(2).Value, $r.Fields.Item(3).Value, $r.Fields.Item(4).Value); $r.MoveNext() }; $r.Close()
foreach ($l in $lines) {
  $p = $cn.Execute("select DoorNumber, DoorPosition, DoorActive, DoorPin, PreviousDoorCount, DoorModel from DoorOrderPanels where DoorOrderID = $($l[0]) order by DoorOrderPanelID")
  $s = @(); while (-not $p.EOF) { $s += ("{0}{1}{2}{3} prev {4}{5}" -f $p.Fields.Item(0).Value, $p.Fields.Item(1).Value, $(if ($p.Fields.Item(2).Value) { "*" } else { "" }), $(if ($p.Fields.Item(3).Value) { " pin" } else { "" }), $p.Fields.Item(4).Value, $(if ("$($p.Fields.Item(5).Value)") { " model " + $p.Fields.Item(5).Value } else { "" }))); $p.MoveNext() }; $p.Close()
  Say ("  order {0} opening {1} type {2} qty {3}: {4}" -f $l[1], $l[2], $l[3], $l[4], ($s -join ", "))
}
$cn.Close()
Say ""
Say "Done. Nothing was changed." "Green"
