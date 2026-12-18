# =====================================================================
#  GIDC  ·  cutting screen probe   (READ ONLY, 18 Dec 2026)
#
#  Andrew, 18 Dec: a Cutting screen on the tools site that lists the day's
#  cut schedule, shows every door, valance and bump stop to cut, largest to
#  smallest, shows the Prodim door drawing PDF from the job folder, and
#  marks a door Cut in Access when its barcode is scanned.
#
#  Before anything is built this finds out, from the live data:
#    1. every column of DoorOrders and DoorOrderPanels
#    2. any column anywhere whose name looks like a barcode, astragal, core,
#       weight, finger pull, handle hole, restile, valance or bump stop
#    3. the small door lookup lists (door types, cores, statuses and so on)
#    4. how the barcode looks (length, digits only, unique per what)
#    5. one sample order (NEWman, the PDF Andrew sent) line by line
#    6. the next three weeks of cut dates: doors per type, and whether the
#       job folder and its door PDFs can be found
#
#  READ ONLY: Access is opened with Mode=Read (the board sync's own
#  Open-Access) and nothing is sent anywhere. Prints no names, addresses,
#  phone numbers, emails or prices. Folder names are not printed (they hold
#  addresses), only whether they were found and the PDF file names.
# =====================================================================
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders",
  [string] $SampleLastName = "NEWman"
)
. "$PSScriptRoot\gidc-production-board-sync.ps1" -NoRun -Database $Database

$HIDE = '(?i)price|cost|phone|email|address|street|postal|city|name$|lastname|firstname|contact|client|password|commission'
$LOOK = '(?i)bar|astrag|core|weight|finger|pull|bore|handle|restile|rerail|valance|bump|stop|thick|style|type|position|active|pin|cut|panel|width|height|note|model'

function Fields($table) {
  $rs = $script:cn.Execute("select top 1 * from [$table]")
  $out = @()
  for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $f = $rs.Fields.Item($i); $out += ,@($f.Name, $f.Type, $f.DefinedSize) }
  $rs.Close()
  return $out
}
function Show($v) { if (Blank $v) { return "" }; $s = Str $v; if ($s.Length -gt 60) { $s = $s.Substring(0, 60) + "..." }; return $s }

Open-Access
try {
  Say "== 1. Columns ==" "Cyan"
  foreach ($t in "DoorOrders", "DoorOrderPanels") {
    Say "-- $t"
    foreach ($f in (Fields $t)) { Say ("   {0,-40} type {1,-4} size {2}" -f $f[0], $f[1], $f[2]) }
  }

  Say ""; Say "== 2. Interesting columns in every table ==" "Cyan"
  $tables = @()
  $rs = $script:cn.OpenSchema(20)
  while (-not $rs.EOF) { if ((Str $rs.Fields.Item("TABLE_TYPE").Value) -eq "TABLE") { $tables += (Str $rs.Fields.Item("TABLE_NAME").Value) }; $rs.MoveNext() }
  $rs.Close()
  $rs = $script:cn.OpenSchema(4)
  while (-not $rs.EOF) {
    $tn = Str $rs.Fields.Item("TABLE_NAME").Value; $cnm = Str $rs.Fields.Item("COLUMN_NAME").Value
    if ($tables -contains $tn -and $cnm -match '(?i)bar.?code|barcode|astrag|core|weight|finger|pull|bore|restile|valance|bump|sticker|label|scan') {
      Say ("   {0}.{1}  type {2}" -f $tn, $cnm, $rs.Fields.Item("DATA_TYPE").Value)
    }
    $rs.MoveNext()
  }
  $rs.Close()

  Say ""; Say "== 3. Door lookup lists ==" "Cyan"
  foreach ($t in ($tables | Where-Object { $_ -match '^def_' -and $_ -match '(?i)door|core|astrag|handle|finger|thick|weight|prod' } | Sort-Object)) {
    try {
      $rows = Rows "select * from [$t]"
      if ($rows.Count -gt 120) { Say "-- $t ($($rows.Count) rows, too many, first 5)"; $rows = $rows[0..4] } else { Say "-- $t ($($rows.Count) rows)" }
      foreach ($r in $rows) {
        $bits = @(); foreach ($k in ($r.Keys | Sort-Object)) { if ($k -notmatch '(?i)price|cost') { $bits += ("{0}={1}" -f $k, (Show $r[$k])) } }
        Say ("   " + ($bits -join " | "))
      }
    } catch { Say "-- $t could not be read: $($_.Exception.Message)" "Yellow" }
  }

  Say ""; Say "== 4. Barcode like columns: what the values look like ==" "Cyan"
  foreach ($t in "DoorOrders", "DoorOrderPanels") {
    foreach ($f in (Fields $t)) {
      if ($f[0] -notmatch '(?i)bar|code|scan|label|sticker|serial') { continue }
      $vals = @(Rows "select top 3000 [$($f[0])] as V from [$t] order by [$($f[0])] desc" | ForEach-Object { Str $_["V"] } | Where-Object { $_ })
      if (-not $vals.Count) { Say "   $t.$($f[0]): all empty in the newest 3000"; continue }
      $lens = ($vals | Group-Object Length | Sort-Object Count -Descending | Select-Object -First 4 | ForEach-Object { "$($_.Name) chars x$($_.Count)" }) -join ", "
      $digits = @($vals | Where-Object { $_ -match '^\d+$' }).Count
      $uniq = @($vals | Sort-Object -Unique).Count
      Say ("   {0}.{1}: {2} filled, {3} different, {4} digits only, lengths {5}, e.g. {6}" -f $t, $f[0], $vals.Count, $uniq, $digits, $lens, (($vals | Select-Object -First 3) -join " / "))
    }
  }

  Say ""; Say "== 5. Sample order ($SampleLastName) ==" "Cyan"
  $nm = $SampleLastName -replace "'", "''"
  $ords = Rows "select o.OrderID, o.OrderNo, o.SalesDate from Orders as o inner join Estimates as e on e.EstimateID = o.EstimateID where e.LastName like '%$nm%' or e.FirstName like '%$nm%'"
  Say "   orders found: $($ords.Count)"
  foreach ($o in ($ords | Select-Object -Last 2)) {
    $oid = [int]$o["OrderID"]
    Say ("   ORDER id {0} no {1} sold {2}" -f $oid, (Str $o["OrderNo"]), (Day $o["SalesDate"])) "Green"
    foreach ($l in (Rows "select * from DoorOrders where OrderID = $oid order by DoorOrderID")) {
      $bits = @(); foreach ($k in ($l.Keys | Sort-Object)) { if ($k -notmatch $HIDE -and -not (Blank $l[$k])) { $bits += ("{0}={1}" -f $k, (Show $l[$k])) } }
      Say ("   LINE " + ($bits -join " | "))
      foreach ($p in (Rows "select * from DoorOrderPanels where DoorOrderID = $([int]$l['DoorOrderID']) ")) {
        $pb = @(); foreach ($k in ($p.Keys | Sort-Object)) { if ($k -notmatch $HIDE -and -not (Blank $p[$k])) { $pb += ("{0}={1}" -f $k, (Show $p[$k])) } }
        Say ("      PANEL " + ($pb -join " | "))
      }
    }
  }

  Say ""; Say "== 6. Cut dates, this week and the next two ==" "Cyan"
  $cutIds = @(Rows "select ProductTypeDetailID from def_ProductTypeDetails where ProductTypeDetailName = 'Schedule Cut Date'" | ForEach-Object { [int]$_["ProductTypeDetailID"] })
  $today = (Get-Date).Date; $mon = $today.AddDays(-(([int]$today.DayOfWeek + 6) % 7))
  $lo = Lit $mon.AddDays(-7); $hi = Lit $mon.AddDays(21)
  $typeName = @{}
  try { foreach ($r in (Rows "select * from def_DoorTypes")) { $nmk = @($r.Keys | Where-Object { $_ -match '(?i)name' })[0]; $typeName[[int]$r["DoorTypeID"]] = Str $r[$nmk] } } catch { Say "   def_DoorTypes: $($_.Exception.Message)" "Yellow" }
  $cuts = Rows "select ps.OrderID, d.ProductTypeDetailValue_DateTime as Dt from ProductsSelected as ps inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
                 where ps.ProductTypeID = 1 and d.ProductTypeDetailID in ($($cutIds -join ',')) and d.ProductTypeDetailValue_Text <> ''
                   and d.ProductTypeDetailValue_DateTime >= $lo and d.ProductTypeDetailValue_DateTime < $hi order by d.ProductTypeDetailValue_DateTime"
  Say "   cut entries: $($cuts.Count)"
  $found = 0; $withPdf = 0
  foreach ($c in $cuts) {
    $oid = [int]$c["OrderID"]
    $o = Rows "select o.OrderNo, o.SalesDate, e.LastName, e.FirstName from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID where o.OrderID = $oid"
    if (-not $o.Count) { continue }
    $types = @{}
    foreach ($l in (Rows "select DoorTypeID, DoorQuantity from DoorOrders where OrderID = $oid")) {
      $tn = if (Blank $l["DoorTypeID"]) { "(none)" } else { $typeName[[int]$l["DoorTypeID"]] }
      $types[$tn] = [double]$types[$tn] + $(if (Blank $l["DoorQuantity"]) { 0 } else { [double]$l["DoorQuantity"] })
    }
    $folderNote = "no sales date"
    if (-not (Blank $o[0]["SalesDate"])) {
      $acc = [pscustomobject]@{ LastName = (Str $o[0]["LastName"]); FirstName = (Str $o[0]["FirstName"]); SalesDate = [datetime]$o[0]["SalesDate"]; OrderID = $oid }
      $key = (('{0}, {1}' -f $acc.LastName, $acc.FirstName) -replace '\s+', ' ').Trim().ToLowerInvariant()
      $hits = @()
      foreach ($m in 0, -1, 1, -2, 2) {
        $d = $acc.SalesDate.AddMonths($m)
        $dir = Join-Path (Join-Path $OrdersRoot $d.Year) ('{0} {1}' -f $d.Month, $d.ToString('MMMM', [Globalization.CultureInfo]::GetCultureInfo('en-US')))
        if (Test-Path -LiteralPath $dir) {
          $hits += @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object { $n = ($_.Name -replace '\s+', ' ').Trim().ToLowerInvariant(); $n -eq $key -or $n.StartsWith($key + ' ') })
        }
        if ($hits.Count) { break }
      }
      if (-not $hits.Count) { $folderNote = "folder NOT found" }
      elseif ($hits.Count -gt 1) { $folderNote = "$($hits.Count) folders match" }
      else {
        $found++
        $pdfs = @(Get-ChildItem -LiteralPath $hits[0].FullName -Recurse -Filter *.pdf -ErrorAction SilentlyContinue)
        $num = @($pdfs | Where-Object { $_.BaseName -match '^\d+[A-Za-z]?$' })
        $subs = @(Get-ChildItem -LiteralPath $hits[0].FullName -Directory -ErrorAction SilentlyContinue).Count
        if ($num.Count) { $withPdf++ }
        $folderNote = "folder found, $subs subfolders, door PDFs: " + (($num | ForEach-Object { $_.Name } | Sort-Object { [int]($_ -replace '\D', '') }) -join " ") + "; other PDFs $($pdfs.Count - $num.Count)"
      }
    }
    Say ("   {0:ddd yyyy-MM-dd}  order {1,-6} {2}  |  {3}" -f [datetime]$c["Dt"], (Str $o[0]["OrderNo"]), (($types.Keys | ForEach-Object { "$_ x$($types[$_])" }) -join ", "), $folderNote)
  }
  Say "   folders found: $found, with numbered door PDFs: $withPdf"
} finally { Close-Access }
Say ""
Say "Read only. Nothing was changed or sent." "Cyan"
