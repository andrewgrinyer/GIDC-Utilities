# =====================================================================
#  GIDC  ·  Cutting screen server program   (Tools 3.26, 18 Dec 2026)
#
#  Andrew, 18 Dec 2026: a Cutting screen in the shop shows each day's cut
#  schedule from Access, every door, valance and bump stop to cut, and the
#  door drawing from the job folder. Scanning a sticker marks it cut, and
#  that is what tells Access the door is cut.
#
#  This program runs all the time on SVR-GDDC and does three things:
#
#   1. READS Access (Mode=Read) every 30 seconds: every order with a
#      Schedule Cut Date from 2 weeks back to 4 weeks ahead, its door lines
#      and panels. Sends the lot to Supabase when anything changed.
#   2. COPIES each door drawing PDF (the Prodim / Factory Door Pro "1.pdf",
#      "2.pdf" in the job folder) up to Supabase Storage, once, and again
#      only when the file changes.
#   3. WRITES scans into Access, every 5 seconds. The way Andrew asked on
#      16 Dec: the scans are first downloaded in one move and saved to a
#      file on this server (C:\GIDC\cutting\incoming), and only then is
#      Access opened, by its LOCAL path on this server's own disk, and
#      written in one transaction. No internet connection is open while
#      Access is written. Before the first write of each day a copy of
#      Grinyer_be.accdb is kept (C:\GIDC\cutting\backups, last 5 days).
#      Every change is logged (C:\GIDC\cutting\access-writes.csv) with the
#      old value, so it can be put back.
#
#  20 Dec 2026: it also writes the door paint colour signed for at the
#  paint sign off (Final Measure, on site or by email), see Write-Paint.
#
#  WHAT IT WRITES, AND ONLY THIS
#    DoorOrders.DoorProductionStatusID of one door line becomes Cut, when
#    every door (panel) on that line has been scanned, and only if the line
#    is still before Cut (Order Pending, Ordered, Received, QC Failed,
#    Reordered). A line already further on is never moved back.
#    An undo on the screen puts the line back to what it was, if it is
#    still at Cut. Valance and bump stops have no field in Access, so their
#    scans are kept on the screen only.
#
#  START HERE. See what it would send and write, without doing either:
#      .\gidc-cutting-sync.ps1 -WhatIf -Once
#  Send to Supabase but never write Access:
#      .\gidc-cutting-sync.ps1 -NoWrite
#  Run for ever (the server task):
#      .\gidc-cutting-sync.ps1
#
#  Needs the same GIDC_KPI_KEY as the other syncs, sql/cutting.sql and the
#  cutting-sync edge function.
# =====================================================================

[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database      = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",        # read
  [string] $WriteDatabase = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",   # write, local disk only
  [string] $OrdersRoot    = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders",
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $WorkDir = "C:\GIDC\cutting",
  [string] $LogDir  = "C:\GIDC\logs",
  [int] $WeeksBack = 12,   # Andrew 18 Dec: search older orders (was 2)
  [int] $WeeksAhead = 4,
  [int] $ReadSeconds = 30,
  [int] $ScanSeconds = 5,
  [int] $StatusSeconds = 15,
  [int] $KeepBackups = 24,          # one copy per hour that has a write
  [string] $TestDatabase = "",       # write (and read) this COPY of Access instead
  [string] $ScanFile = "",
  [string] $StatusFile = "",         # test: write the Finishing/Packing targets in this file, report nothing
  [string] $PaintFile = "",          # test: write the paint colours in this file, report nothing
  [int] $TestPauseSeconds = 0,       # test only: wait inside the transaction (to kill the program there)           # test: write the scans in this file, report nothing to Supabase
  [int] $FolderMinutes = 10,
  [switch] $Once,
  [switch] $NoWrite,
  [switch] $NoRun
)

$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
if ($TestDatabase) { $WriteDatabase = $TestDatabase; $Database = $TestDatabase }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("Supabase and Access", "send and write")

# Door production statuses (names, product type 1). A line in one of the
# BEFORE ones may become Cut; anything else is left alone.
$CutName = "Cut"
$Before  = @("Order Pending", "Ordered", "Received", "QC Failed", "Reordered")

function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "cutting-sync.log"
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Num($v) { if (Blank $v) { return $null }; try { return [double]$v } catch { return $null } }
function Bool($v) { if (Blank $v) { return $false }; return [bool]$v }
function Day($v) { if (Blank $v) { return $null }; try { return ([datetime]$v).ToString("yyyy-MM-dd") } catch { return $null } }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }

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
function InChunks($ids, [scriptblock] $each) {
  $ids = @($ids)
  for ($i = 0; $i -lt $ids.Count; $i += 200) { & $each (($ids[$i..([Math]::Min($i + 199, $ids.Count - 1))]) -join ",") }
}

# ---- Supabase ----------------------------------------------------------------
function Api([hashtable] $body, [int] $timeout = 60) {
  $json = $body | ConvertTo-Json -Depth 12 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $h = @{ apikey = $Anon; Authorization = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/cutting-sync" -Headers $h -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec $timeout
}

# ---- the window --------------------------------------------------------------
function Window {
  $today = (Get-Date).Date
  $monday = $today.AddDays(-(([int]$today.DayOfWeek + 6) % 7))
  return @{ from = $monday.AddDays(-7 * $WeeksBack); to = $monday.AddDays(7 * ($WeeksAhead + 1) - 1) }
}

# ---- the job folder ----------------------------------------------------------
# D:\...\Customer Orders\<year>\<month number> <Month>\<Lastname, First - address>\
#   <project>\1.pdf   (Factory Door Pro export: one PDF per opening; a double
#   holds both doors). Found by "Lastname, First" in the sale month, then the
#   months either side, as the PRLD robot does. Never made, never changed.
function Find-Folder($last, $first, $sold) {
  if (-not $last -or -not $sold) { return $null }
  $key = (('{0}, {1}' -f $last, $first) -replace '\s+', ' ').Trim().ToLowerInvariant()
  foreach ($m in 0, -1, 1, -2, 2) {
    $d = ([datetime]$sold).AddMonths($m)
    $dir = Join-Path (Join-Path $OrdersRoot $d.Year) ('{0} {1}' -f $d.Month, $d.ToString('MMMM', [Globalization.CultureInfo]::GetCultureInfo('en-US')))
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    $hits = @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object {
      $n = ($_.Name -replace '\s+', ' ').Trim().ToLowerInvariant(); $n -eq $key -or $n.StartsWith($key + ' ') })
    if ($hits.Count -eq 1) { return $hits[0].FullName }
    if ($hits.Count -gt 1) { return $null }       # two folders fit: show none rather than the wrong one
  }
  return $null
}
function Find-Drawings($folder) {
  if (-not $folder) { return @() }
  $out = @{}
  $dirs = @($folder) + @(Get-ChildItem -LiteralPath $folder -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
  foreach ($d in $dirs) {
    foreach ($f in @(Get-ChildItem -LiteralPath $d -File -Filter *.pdf -ErrorAction SilentlyContinue)) {
      if ($f.Name -notmatch '^\d{1,4}[A-Za-z]?\.pdf$') { continue }
      $k = $f.Name.ToUpperInvariant()
      if (-not $out.ContainsKey($k) -or $f.LastWriteTime -gt $out[$k].LastWriteTime) { $out[$k] = $f }   # newest wins
    }
  }
  return @($out.Values)
}

# ---- one read of Access --------------------------------------------------------
$script:folderCache = @{}
# The rest of a door line the build sheet shows (Andrew 21 Dec: only what
# applies to the order). Any column the line does not have is left out.
function Sheet($l, $look) {
  function Has($k) { return $l.ContainsKey($k) -and -not (Blank $l[$k]) }
  function Id($k, $list) { if (Has $k) { try { return $look[$list][[int]$l[$k]] } catch { } }; return "" }
  $o = [ordered]@{}
  foreach ($k in @("DoorFloorGuideNumber", "DoorFingerPullNumber", "DoorRollerSetNumber", "DoorHingeQuantity", "DoorHingeSize", "DoorHingeRadius", "DoorTrackLength", "DoorTrackNumber")) {
    if (Has $k) { $o[$k] = Str $l[$k] } }
  foreach ($k in @("DoorAddPine", "DoorBarnTrack")) { if (Has $k) { $o[$k] = Bool $l[$k] } }
  $o.product = Id "DoorProductTypeID" "prod"
  $o.frame = Id "DoorFrameColourID" "col"; $o.insert_type = Id "DoorInsertTypeID" "col"; $o.insert = Id "DoorInsertColourID" "col"
  $o.handle = Id "DoorHandleID" "hdl"; $o.handle_finish = Id "DoorHandleFinishID" "hfin"; $o.handle_style = Id "DoorHandleStyleID" "hsty"
  $o.trim_style = Id "DoorTrimStyleID" "trim"
  return $o
}

function Read-Snapshot {
  $w = Window
  $cn = Open-Db $Database
  try {
    $lo = Lit $w.from; $hi = Lit $w.to.AddDays(1)
    $cutIds = @(); foreach ($r in (Rows $cn "select ProductTypeDetailID from def_ProductTypeDetails where ProductTypeDetailName = 'Schedule Cut Date'")) { $cutIds += [int]$r["ProductTypeDetailID"] }
    if (-not $cutIds.Count) { throw "No Schedule Cut Date in def_ProductTypeDetails" }
    $cut = @{}
    foreach ($r in (Rows $cn "select ps.OrderID, d.ProductTypeDetailValue_DateTime as Dt from ProductsSelected as ps
                              inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
                              where ps.ProductTypeID = 1 and d.ProductTypeDetailID in ($($cutIds -join ','))
                                and d.ProductTypeDetailValue_Text <> '' and d.ProductTypeDetailValue_DateTime >= $lo and d.ProductTypeDetailValue_DateTime < $hi")) {
      if (Blank $r["OrderID"]) { continue }
      $cut[[int]$r["OrderID"]] = Day $r["Dt"]
    }
    $types = @{};  foreach ($r in (Rows $cn "select DoorTypeID, DoorType from def_DoorTypes")) { $types[[int]$r["DoorTypeID"]] = Str $r["DoorType"] }
    # Some styles have no marketing name (45 = Lynden Bonneville, CIN Byers, 18 Dec): fall back to the maker's name.
    $styles = @{}; foreach ($r in (Rows $cn "select DoorStyleID, DoorStyleMktgName, DoorStyleMfgName, DoorMfgDoorName from def_DoorStyles")) {
      $nm = Str $r["DoorStyleMktgName"]; if (-not $nm) { $nm = Str $r["DoorStyleMfgName"] }; if (-not $nm) { $nm = Str $r["DoorMfgDoorName"] }
      $styles[[int]$r["DoorStyleID"]] = $nm }
    $handles = @{}; foreach ($r in (Rows $cn "select DoorHandleTypeID, DoorHandleType from def_DoorHandleTypes")) { $handles[[int]$r["DoorHandleTypeID"]] = Str $r["DoorHandleType"] }
    # Build sheet names (Andrew 21 Dec). A list that will not read is left
    # empty: the build sheet then just leaves that field off.
    $look = @{}
    foreach ($q in @(@("hfin", "select DoorHandleFinishID as I, DoorHandleFinish as N from def_DoorHandleFinishes"),
                     @("hsty", "select DoorHandleStyleID as I, DoorHandleStyle as N from def_DoorHandleStyles"),
                     @("hdl",  "select DoorHandleID as I, DoorHandle as N from def_DoorHandles"),
                     @("trim", "select DoorTrimStyleID as I, DoorTrimStyle as N from def_DoorTrimStyles"),
                     @("col",  "select DoorColourID as I, DoorColourName as N from def_DoorColours"),
                     @("prod", "select DoorProductTypeID as I, DoorProductType as N from def_DoorProductTypes"))) {
      $m = @{}; try { foreach ($r in (Rows $cn $q[1])) { if (-not (Blank $r["I"])) { $m[[int]$r["I"]] = Str $r["N"] } } } catch { Log "build sheet list $($q[0]) did not read: $($_.Exception.Message)" }
      $look[$q[0]] = $m
    }
    $dstat = @{};  foreach ($r in (Rows $cn "select DoorProductionStatusID, DoorProductionStatusName from def_DoorProductionStatus")) { $dstat[[int]$r["DoorProductionStatusID"]] = Str $r["DoorProductionStatusName"] }
    $ostat = @{};  foreach ($r in (Rows $cn "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $ostat[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }

    $orders = @{}; $lines = @{}; $panels = @{}; $contact = @{}
    InChunks ($cut.Keys | Sort-Object) {
      param($chunk)
      foreach ($r in (Rows $cn "select o.OrderID, o.OrderNo, o.SalesDate, o.OrderStatusID, e.LastName, e.FirstName
                                from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID where o.OrderID in ($chunk)")) {
        $orders[[int]$r["OrderID"]] = $r
      }
      # phone and address for the build sheet header; never stops the read
      try {
        foreach ($r in (Rows $cn "select o.OrderID, e.PhoneNumbers, e.Address1, e.City, e.Province from Orders as o inner join Estimates as e on e.EstimateID = o.EstimateID where o.OrderID in ($chunk)")) {
          $contact[[int]$r["OrderID"]] = $r
        }
      } catch { Log "build sheet contact did not read: $($_.Exception.Message)" }
      # Andrew 20 Dec: GDL doors (product type 3) are not cut here, but their bump stops are
      foreach ($r in (Rows $cn "select * from DoorOrders where (DoorProductTypeID = 1 or (DoorProductTypeID = 3 and (DoorBumpStops or DoorBumpStopLength_L > 0 or DoorBumpStopLength_R > 0))) and OrderID in ($chunk)")) {
        $oid = [int]$r["OrderID"]; if (-not $lines.ContainsKey($oid)) { $lines[$oid] = New-Object System.Collections.Generic.List[object] }
        $lines[$oid].Add($r)
      }
      foreach ($r in (Rows $cn "select p.* from DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID
                                where d.DoorProductTypeID = 1 and d.OrderID in ($chunk)")) {
        $lid = [int]$r["DoorOrderID"]; if (-not $panels.ContainsKey($lid)) { $panels[$lid] = New-Object System.Collections.Generic.List[object] }
        $panels[$lid].Add($r)
      }
    }
  } finally { $cn.Close() }

  $out = New-Object System.Collections.ArrayList
  $files = @{}
  $soonFrom = (Get-Date).Date.AddDays(-7).ToString("yyyy-MM-dd"); $soonTo = (Get-Date).Date.AddDays(14).ToString("yyyy-MM-dd")
  foreach ($oid in ($cut.Keys | Sort-Object)) {
    $o = $orders[$oid]; if (-not $o) { continue }
    $last = Str $o["LastName"]; $first = Str $o["FirstName"]
    $folder = $null
    # Looking through the job folders is the slow part of a read (about a
    # minute and a half for 78 orders on the first dry run, 18 Dec), so each
    # order's folder and drawings are looked up again only every
    # $FolderMinutes minutes.
    $ck = "$oid|$last|$first|$($o['SalesDate'])"
    $c = $script:folderCache[$ck]
    if ($c -and ((Get-Date) - $c.at).TotalMinutes -lt $FolderMinutes) {
      $folder = $c.folder; $pdfs = $c.pdfs
      # Andrew 21 Dec: the screen must have the newest PDFs. Finding the job
      # folder is the slow part; once it is known, the PDFs in it are listed
      # again on every read for orders cut from a week ago to two weeks ahead,
      # so a replaced drawing goes up on the next read, not in ten minutes.
      if ($folder -and $cut[$oid] -ge $soonFrom -and $cut[$oid] -le $soonTo) {
        $tf = Get-Date
        $pdfs = Find-Drawings $folder; $c.pdfs = $pdfs
        $script:folderSeconds += ((Get-Date) - $tf).TotalSeconds
      }
    }
    else {
      $tf = Get-Date
      try { $folder = Find-Folder $last $first $o["SalesDate"] } catch { }
      $pdfs = Find-Drawings $folder
      $script:folderCache[$ck] = @{ at = Get-Date; folder = $folder; pdfs = $pdfs }
      $script:folderSeconds += ((Get-Date) - $tf).TotalSeconds
    }
    $files[$oid] = $pdfs
    $ls = New-Object System.Collections.ArrayList
    foreach ($l in @($lines[$oid] | Sort-Object { [int]$_["DoorOpeningNumber"] })) {
      $lid = [int]$l["DoorOrderID"]
      $ps = @($panels[$lid] | Sort-Object { [int](Num $_["DoorNumber"]) }, { Str $_["DoorPosition"] } | ForEach-Object {
        [ordered]@{ id = [int]$_["DoorOrderPanelID"]; number = Num $_["DoorNumber"]; position = Str $_["DoorPosition"]
                    active = Bool $_["DoorActive"]; pin = Bool $_["DoorPin"]; style = $(if (Blank $_["DoorStyleID"]) { "" } else { $styles[[int]$_["DoorStyleID"]] })
                    model = Str $_["DoorModel"] } })
      $tid = if (Blank $l["DoorTypeID"]) { 0 } else { [int]$l["DoorTypeID"] }
      $hid = if (Blank $l["DoorHandleTypeID"]) { 0 } else { [int]$l["DoorHandleTypeID"] }
      $sid = if (Blank $l["DoorProductionStatusID"]) { 0 } else { [int]$l["DoorProductionStatusID"] }
      $gdl = (-not (Blank $l["DoorProductTypeID"])) -and [int]$l["DoorProductTypeID"] -eq 3
      if ($gdl) { $ps = @() }   # no doors to cut on a GDL line
      [void]$ls.Add([ordered]@{
        id = $lid; opening = Str $l["DoorOpeningNumber"]; location = Str $l["DoorLocation"]
        type_id = $tid; type = $types[$tid]; qty = Num $l["DoorQuantity"]
        core = Str $l["DoorCore"]; thick = Str $l["DoorOrderThickness"]; style_list = Str $l["DoorStyleModelList"]
        colour = Str $l["DoorPaintColourName"]
        open_w = Num $l["DoorOpeningWidth"]; open_h = Num $l["DoorOpeningHeight"]
        order_w = Num $l["DoorOrderWidth"]; order_h = Num $l["DoorOrderHeight"]
        resized_w = Num $l["DoorResizedWidth"]; resized_h = Num $l["DoorResizedHeight"]
        manual_w = Num $l["DoorWidthManual"]; manual_h = Num $l["DoorHeightManual"]
        cut_w = Num $l["DoorPanelCutWidth"]; cut_h = Num $l["DoorPanelCutHeight"]
        overlap = Num $l["DoorOrderOverlap"]
        restile = Bool $l["DoorReStile"]; rerail = Bool $l["DoorReRail"]
        astragal = Bool $l["DoorAstragal"]; flush_bolt = Bool $l["DoorFlushBolt"]; mag_catch = Bool $l["DoorMagCatch"]
        gdl = $gdl
        bump_stops = (Bool $l["DoorBumpStops"]) -or ($gdl -and ((Num $l["DoorBumpStopLength_L"]) -gt 0 -or (Num $l["DoorBumpStopLength_R"]) -gt 0)); bump_l = Num $l["DoorBumpStopLength_L"]; bump_r = Num $l["DoorBumpStopLength_R"]
        valance = $(if ($gdl) { $null } else { Num $l["DoorValanceLength"] })
        floor_strip = $(if ($l.ContainsKey("DoorAddFloorStrip")) { Bool $l["DoorAddFloorStrip"] } else { $false })   # Andrew 20 Dec: drawn under bypass doors
        handle_type_id = $hid; handle_type = $handles[$hid]; bore = Bool $l["DoorBoreHandleHole"]
        router = Bool $l["DoorCutOnRouter"]; router_stop = Bool $l["DoorRouterStop"]
        jamb = Bool $l["DoorJamb"]; jamb_thick = Str $l["DoorJambThickness"]
        note = Str $l["DoorNote"]; status_id = $sid; status = $dstat[$sid]
        sheet = (Sheet $l $look)
        panels = @($ps)
      })
    }
    [void]$out.Add([ordered]@{
      order_id = $oid; order_no = Str $o["OrderNo"]
      client = if ($last -and $first) { "$last, $first" } elseif ($last) { $last } else { $first }
      info = [ordered]@{ sold = $(Day $o["SalesDate"]); street = $(if ($contact[$oid]) { Str $contact[$oid]["Address1"] } else { "" }); phone = $(if ($contact[$oid]) { Str $contact[$oid]["PhoneNumbers"] } else { "" })
      address = $(if ($contact[$oid]) { (@((Str $contact[$oid]["Address1"]), (Str $contact[$oid]["City"]), (Str $contact[$oid]["Province"])) | Where-Object { $_ }) -join ", " } else { "" }) }
      cut_date = $cut[$oid]; order_status = $(if (Blank $o["OrderStatusID"]) { "" } else { $ostat[[int]$o["OrderStatusID"]] })
      folder_found = [bool]$folder
      drawings = @($pdfs | ForEach-Object { $_.Name })
      lines = @($ls)
    })
  }
  return @{ from = $w.from.ToString("yyyy-MM-dd"); to = $w.to.ToString("yyyy-MM-dd"); orders = @($out); files = $files }
}

# ---- drawings up to Storage ------------------------------------------------------
$script:known = $null
$script:shaCache = @{}
function Send-Drawings($files) {
  if ($null -eq $script:known) {
    $script:known = @{}
    foreach ($f in @((Api @{ action = "files" }).files)) { $script:known[$f.path] = $f.sha }
  }
  $sent = 0
  foreach ($oid in $files.Keys) {
    foreach ($f in $files[$oid]) {
      $path = "$oid/$($f.Name)"
      $hk = "$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"   # read the file again only when it changed
      if ($script:shaCache.ContainsKey($hk)) { $sha = $script:shaCache[$hk] }
      else { $sha = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant(); $script:shaCache[$hk] = $sha }
      if ($script:known[$path] -eq $sha) { continue }
      if ($sent -ge 25) { return $sent }        # the rest next time round, so scans are never kept waiting
      $data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($f.FullName))
      [void](Api @{ action = "file"; order_id = $oid; name = $f.Name; sha = $sha; data = $data } 120)
      $script:known[$path] = $sha; $sent++
      Log "drawing sent: order $oid $($f.Name)"
    }
  }
  return $sent
}

# ---- scans into Access ---------------------------------------------------------------
function Backup-Today {
  $dir = Join-Path $WorkDir "backups"
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $name = "Grinyer_be-" + (Get-Date).ToString("yyyy-MM-dd-HH") + ".accdb"
  $to = Join-Path $dir $name
  if (Test-Path -LiteralPath $to) { return }
  $t0 = Get-Date
  Copy-Item -LiteralPath $WriteDatabase -Destination $to
  Log ("backup copy: {0} ({1} MB in {2:0.0} s)" -f $to, [int]((Get-Item -LiteralPath $to).Length / 1MB), ((Get-Date) - $t0).TotalSeconds)
  Get-ChildItem -LiteralPath $dir -Filter "Grinyer_be-*.accdb" | Sort-Object Name -Descending | Select-Object -Skip $KeepBackups |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
}
function Write-Scans($scans) {
  # 1. the move: everything to a file on this server first
  $in = Join-Path $WorkDir "incoming"
  if (-not (Test-Path -LiteralPath $in)) { New-Item -ItemType Directory -Path $in -Force | Out-Null }
  $file = Join-Path $in ("scans-" + (Get-Date).ToString("yyyyMMdd-HHmmss-fff") + ".json")
  $text = ConvertTo-Json -InputObject @($scans) -Depth 6
  $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($text)
  [IO.File]::WriteAllBytes($file, $bytes)
  $sha = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($bytes))
  $back = [IO.File]::ReadAllBytes($file)
  if ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($back)) -ne $sha) { throw "The scans file did not read back whole: $file" }
  $scans = @([Text.Encoding]::UTF8.GetString($back) | ConvertFrom-Json | ForEach-Object { $_ })   # work from the file, not the download

  # trim scans and doors on a line not yet complete need no write at all
  $results = New-Object System.Collections.ArrayList
  $needDb = @($scans | Where-Object { $_.kind -eq "door" -and ($_.state -eq "undo" -or [int]$_.line_cut -ge [int]$_.line_panels) })
  foreach ($s in $scans) {
    if ($needDb -contains $s) { continue }
    if ($s.state -eq "undo") { [void]$results.Add(@{ id = $s.id; state = "undone"; note = "Taken back" }); continue }
    if ($s.kind -eq "trim") { [void]$results.Add(@{ id = $s.id; state = "nothing"; note = "Valance and bump stops have no field in Access" }); continue }
    [void]$results.Add(@{ id = $s.id; state = "nothing"; note = ("{0} of {1} doors on this line cut; Access changes when all are cut" -f $s.line_cut, $s.line_panels) })
  }
  if ($needDb.Count -and $NoWrite) {
    foreach ($s in $needDb) { [void]$results.Add(@{ id = $s.id; state = "nothing"; note = "Not written: the server program runs with -NoWrite" }) }
    $needDb = @()
  }

  if ($needDb.Count) {
    # 2. the write: the local file, Access by its local path, one transaction
    if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }
    Backup-Today
    $cn = Open-Db $WriteDatabase -Write
    $csv = Join-Path $WorkDir "access-writes.csv"
    $logRows = @()
    try {
      $ids = @{}; foreach ($r in (Rows $cn "select DoorProductionStatusID as I, DoorProductionStatusName as N, ProductTypeID as P from def_DoorProductionStatus")) { if ([int]$r["P"] -eq 1) { $ids[(Str $r["N"])] = [int]$r["I"] } }
      $cutId = $ids[$CutName]; if (-not $cutId) { throw "No door production status called $CutName" }
      $beforeIds = @($Before | ForEach-Object { $ids[$_] } | Where-Object { $_ })
      $cn.BeginTrans() | Out-Null
      try {
        foreach ($s in $needDb) {
          $lid = [int]$s.line
          $cur = Rows $cn "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid"
          if (-not $cur.Count) { [void]$results.Add(@{ id = $s.id; state = "error"; note = "Door line $lid is not in Access" }); continue }
          $now = if (Blank $cur[0]["S"]) { 0 } else { [int]$cur[0]["S"] }
          if ($s.state -eq "undo") {
            $back = $s.line_old_status
            if ($null -ne $back -and "$back" -ne "" -and $now -eq $cutId) {
              [void]$cn.Execute("update DoorOrders set DoorProductionStatusID = $([int]$back) where DoorOrderID = $lid and DoorProductionStatusID = $cutId")
              $chk = Rows $cn "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid"
              if (-not $chk.Count -or [int]$chk[0]["S"] -ne [int]$back) { throw "Read back failed on door line ${lid}: not put back" }
              $logRows += ('{0},{1},{2},{3},{4},undo' -f (Get-Date).ToString("s"), $s.id, $lid, $now, [int]$back)
              [void]$results.Add(@{ id = $s.id; state = "undone"; note = "Access put back to what it was" })
            } else {
              [void]$results.Add(@{ id = $s.id; state = "undone"; note = "Taken back; nothing to put back in Access" })
            }
            continue
          }
          if ($now -eq 0 -or $beforeIds -contains $now) {
            [void]$cn.Execute("update DoorOrders set DoorProductionStatusID = $cutId where DoorOrderID = $lid")
            $chk = Rows $cn "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid"
            if (-not $chk.Count -or [int]$chk[0]["S"] -ne $cutId) { throw "Read back failed on door line ${lid}: not Cut after the write" }
            $logRows += ('{0},{1},{2},{3},{4},cut' -f (Get-Date).ToString("s"), $s.id, $lid, $now, $cutId)
            [void]$results.Add(@{ id = $s.id; state = "written"; note = "Access: door line set to Cut"; old_status = $(if ($now) { $now } else { $null }) })
          } else {
            [void]$results.Add(@{ id = $s.id; state = "nothing"; note = "Access already shows this line past Cut" })
          }
        }
        if ($TestPauseSeconds -gt 0 -and $TestDatabase) { Say "TEST: waiting $TestPauseSeconds s inside the transaction" "Yellow"; Start-Sleep -Seconds $TestPauseSeconds }
        $cn.CommitTrans() | Out-Null
      } catch {
        try { $cn.RollbackTrans() | Out-Null } catch { }
        throw
      }
    } finally { $cn.Close() }
    # 3. check again with Access opened fresh, read only, before reporting Written
    $want = @{}
    foreach ($r in $results) { if ($r.state -eq "written" -or ($r.state -eq "undone" -and $r.note -like "Access put back*")) { $sc = $needDb | Where-Object { $_.id -eq $r.id } | Select-Object -First 1; if ($sc) { $want[[int]$sc.line] = $r } } }
    if ($want.Count) {
      $ro = Open-Db $WriteDatabase
      try {
        foreach ($lid in @($want.Keys)) {
          $r = $want[$lid]; $sc = $needDb | Where-Object { $_.id -eq $r.id } | Select-Object -First 1
          $got = Rows $ro "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid"
          $should = if ($r.state -eq "written") { $cutId } else { [int]$sc.line_old_status }
          if (-not $got.Count -or [int]$got[0]["S"] -ne $should) { $r.state = "error"; $r.note = "Written, but Access did not show it when checked again. Look at door line $lid" }
        }
      } finally { $ro.Close() }
    }
    if ($logRows.Count) {
      if (-not (Test-Path -LiteralPath $csv)) { Set-Content -LiteralPath $csv -Value "time,scan,DoorOrderID,old_status,new_status,what" }
      Add-Content -LiteralPath $csv -Value $logRows
    }
  }
  if ($ScanFile) { foreach ($r in $results) { Say ("  scan {0}: {1}, {2}" -f $r.id, $r.state, $r.note) "Green" } }
  else { [void](Api @{ action = "report"; results = @($results) }) }
  Move-Item -LiteralPath $file -Destination ($file -replace '\.json$', '.done.json') -Force
  return $results.Count
}

# ---- Finishing and Packing door statuses (Andrew 19 Dec, sql/door-status.sql) -------------
#  The database says what each touched line SHOULD be. Here: download to a file,
#  check it, then compare with Access and write locally in one transaction.
#  Forward only; back only when Access still shows what this program wrote
#  (Undo), so a line the office moved by hand is never pulled back.
function Write-Statuses($lines) {
  $in = Join-Path $WorkDir "incoming"
  if (-not (Test-Path -LiteralPath $in)) { New-Item -ItemType Directory -Path $in -Force | Out-Null }
  $file = Join-Path $in ("status-" + (Get-Date).ToString("yyyyMMdd-HHmmss-fff") + ".json")
  $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes((ConvertTo-Json -InputObject @($lines) -Depth 6))
  [IO.File]::WriteAllBytes($file, $bytes)
  $sha = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($bytes))
  $back = [IO.File]::ReadAllBytes($file)
  if ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($back)) -ne $sha) { throw "The status file did not read back whole: $file" }
  $lines = @([Text.Encoding]::UTF8.GetString($back) | ConvertFrom-Json | ForEach-Object { $_ })

  $results = New-Object System.Collections.ArrayList
  if ($NoWrite) {
    foreach ($l in $lines) { if (@($l.marks).Count) { [void]$results.Add(@{ line = [int]$l.line; order_id = [int]$l.order_id; state = "nothing"; note = "Not written: the server program runs with -NoWrite"; marks = @($l.marks) }) } }
  } else {
    if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }
    $cn = Open-Db $WriteDatabase -Write
    $ids = @{}; $rank = @{}; $name = @{}
    foreach ($r in (Rows $cn "select DoorProductionStatusID as I, DoorProductionStatusName as N, ProductTypeID as P, SortOrder as S from def_DoorProductionStatus")) {
      if ([int]$r["P"] -ne 1) { continue }
      $ids[(Str $r["N"])] = [int]$r["I"]; $rank[[int]$r["I"]] = [int]$r["S"]; $name[[int]$r["I"]] = Str $r["N"] }
    $sideways = @($ids["Quality Hold"], $ids["Repaint (Doors Rejected)"])
    $todo = New-Object System.Collections.ArrayList
    try {
      foreach ($l in $lines) {
        $lid = [int]$l.line
        $cur = Rows $cn "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid"
        if (-not $cur.Count) { [void]$results.Add(@{ line = $lid; order_id = [int]$l.order_id; state = "error"; note = "Door line $lid is not in Access"; marks = @($l.marks) }); continue }
        $now = if (Blank $cur[0]["S"]) { 0 } else { [int]$cur[0]["S"] }
        $mine = ($null -ne $l.last_written -and "$($l.last_written)" -ne "" -and [int]$l.last_written -eq $now)
        if (-not $l.target) {
          # every Finishing mark on the line was taken back: put Access back if it still shows what this wrote
          if ($mine -and $null -ne $l.old_status -and "$($l.old_status)" -ne "") { [void]$todo.Add(@{ l = $l; from = $now; to = [int]$l.old_status; state = "reverted" }) }
          else { [void]$results.Add(@{ line = $lid; order_id = [int]$l.order_id; state = "reverted"; note = "Nothing to put back"; marks = @($l.marks) }) }
          continue
        }
        $want = $ids["$($l.target)"]
        if (-not $want) { [void]$results.Add(@{ line = $lid; order_id = [int]$l.order_id; state = "error"; note = "Access has no status called $($l.target)"; marks = @($l.marks) }); continue }
        if ($now -eq $want) { [void]$results.Add(@{ line = $lid; order_id = [int]$l.order_id; state = "nothing"; note = "Access already shows $($l.target)"; marks = @($l.marks) }); continue }
        $rNow = if ($rank.ContainsKey($now)) { $rank[$now] } else { 0 }
        $ok = ($rank[$want] -gt $rNow) -or ($sideways -contains $want -and $now -ne $ids["Hardware Installed"] -and $now -ne $ids["Ready for Install"]) -or $mine
        if (-not $ok) { [void]$results.Add(@{ line = $lid; order_id = [int]$l.order_id; state = "nothing"; note = ("Access shows {0}; left as it is" -f $name[$now]); marks = @($l.marks) }); continue }
        [void]$todo.Add(@{ l = $l; from = $now; to = $want; state = "written" })
      }
      if ($todo.Count) {
        Backup-Today
        $cn.BeginTrans() | Out-Null
        try {
          foreach ($t in $todo) {
            $lid = [int]$t.l.line
            [void]$cn.Execute("update DoorOrders set DoorProductionStatusID = $([int]$t.to) where DoorOrderID = $lid and DoorProductionStatusID = $([int]$t.from)")
            $chk = Rows $cn "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid"
            if (-not $chk.Count -or [int]$chk[0]["S"] -ne [int]$t.to) { throw "Read back failed on door line ${lid}: not $($name[[int]$t.to]) after the write" }
          }
          if ($TestPauseSeconds -gt 0 -and $TestDatabase) { Say "TEST: waiting $TestPauseSeconds s inside the transaction" "Yellow"; Start-Sleep -Seconds $TestPauseSeconds }
          $cn.CommitTrans() | Out-Null
        } catch { try { $cn.RollbackTrans() | Out-Null } catch { }; throw }
      }
    } finally { $cn.Close() }
    if ($todo.Count) {
      $ro = Open-Db $WriteDatabase
      $logRows = @()
      try {
        foreach ($t in $todo) {
          $lid = [int]$t.l.line
          $got = Rows $ro "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid"
          $good = $got.Count -and [int]$got[0]["S"] -eq [int]$t.to
          $old = if ($null -ne $t.l.old_status -and "$($t.l.old_status)" -ne "") { [int]$t.l.old_status } else { [int]$t.from }
          [void]$results.Add(@{ line = $lid; order_id = [int]$t.l.order_id; marks = @($t.l.marks); source = "$($t.l.source)"; status_id = [int]$t.to; old_status = $old;
            state = $(if ($good) { $t.state } else { "error" });
            note = $(if ($good) { "Access: {0} to {1}" -f $name[[int]$t.from], $name[[int]$t.to] } else { "Written, but Access did not show it when checked again. Look at door line $lid" }) })
          $logRows += ('{0},status,{1},{2},{3},{4}' -f (Get-Date).ToString("s"), $lid, $t.from, $t.to, $t.l.source)
        }
      } finally { $ro.Close() }
      $csv = Join-Path $WorkDir "access-writes.csv"
      if (-not (Test-Path -LiteralPath $csv)) { Set-Content -LiteralPath $csv -Value "time,scan,DoorOrderID,old_status,new_status,what" }
      Add-Content -LiteralPath $csv -Value $logRows
    }
  }
  # only lines that changed something or carry marks are reported
  $send = @($results | Where-Object { $_.state -ne "nothing" -or @($_.marks).Count })
  if ($StatusFile) { foreach ($r in $results) { Say ("  line {0}: {1}, {2}" -f $r.line, $r.state, $r.note) "Green" } }
  elseif ($send.Count) { [void](Api @{ action = "status_report"; results = $send }) }
  Move-Item -LiteralPath $file -Destination ($file -replace '\.json$', '.done.json') -Force
  return $send.Count
}

# ---- 20 Dec: door paint colours from the paint sign off --------------------
# Andrew, 20 Dec 2026: the paint colour signed for, at the house or by email
# (sql/paint-signoff.sql), goes into Access by itself. Written the way the
# door statuses are: downloaded to a file here first, then Access opened by
# its LOCAL path and written in one transaction, with the hourly backup
# copy and the change log. Only DoorOrders.DoorPaintColourID,
# DoorPaintColourName (and DoorPaintColourCode where Access has it) of the
# order's interior door lines, matched by door number, are written. A door
# number Access cannot hold (12A) or a job not in Access yet is reported and
# left: the colour then travels with the order when it is entered.
$PaintCodes = @{ "extrawhite" = "SW 7006"; "purewhite" = "SW 7005"; "alabaster" = "SW 7008"; "pearlywhite" = "SW 7009"; "chantillylace" = "OC-65" }
$PaintAlias = @{ "pearlywhite" = "pearly"; "chantillylace" = "chantilly" }
function LooseP($v) { return ((Str $v).ToLowerInvariant() -replace '[^a-z0-9]', '') }
function Write-Paint($writes) {
  $in = Join-Path $WorkDir "incoming"
  if (-not (Test-Path -LiteralPath $in)) { New-Item -ItemType Directory -Path $in -Force | Out-Null }
  $file = Join-Path $in ("paint-" + (Get-Date).ToString("yyyyMMdd-HHmmss-fff") + ".json")
  $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes((ConvertTo-Json -InputObject @($writes) -Depth 8))
  [IO.File]::WriteAllBytes($file, $bytes)
  $sha = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($bytes))
  $back = [IO.File]::ReadAllBytes($file)
  if ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($back)) -ne $sha) { throw "The paint file did not read back whole: $file" }
  $writes = @([Text.Encoding]::UTF8.GetString($back) | ConvertFrom-Json | ForEach-Object { $_ })
  if ($NoWrite) { Say "Paint colours waiting ($($writes.Count) orders), not written: -NoWrite" "Yellow"; return 0 }
  if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }

  $results = New-Object System.Collections.ArrayList
  $logRows = @()
  $cn = Open-Db $WriteDatabase -Write
  try {
    # the colour list: by name, interior doors (product type 1) where the list says
    $colours = Rows $cn "select * from def_DoorColours"
    $byName = @{}; $custom = 0
    foreach ($c in $colours) {
      $pt = if ($c.ContainsKey("DoorProductTypeID") -and -not (Blank $c["DoorProductTypeID"])) { [int]$c["DoorProductTypeID"] } else { 1 }
      if ($pt -ne 1) { continue }
      $k = LooseP $c["DoorColourName"]; if ($k -and -not $byName.ContainsKey($k)) { $byName[$k] = $c }
      if ($k -eq "customcolour" -or $k -eq "customcolor") { $custom = [int]$c["DoorColourID"] }
    }
    $hasCode = $null
    foreach ($w in $writes) {
      $res = @{ id = [long]$w.id; state = "done"; note = ""; lines = @() }
      $no = Str $w.order_no
      if ($no -notmatch '^\d+$') { $res.state = "error"; $res.note = "Access job number '$no' is not a number"; [void]$results.Add($res); continue }
      $ord = Rows $cn "select OrderID from Orders where OrderNo = $no"
      if (-not $ord.Count) { $res.note = "Job $no is not in Access yet: the colour goes in with the order"; [void]$results.Add($res); continue }
      $oid = [int]$ord[0]["OrderID"]
      $have = Rows $cn "select * from DoorOrders where OrderID = $oid"
      if ($null -eq $hasCode) { $hasCode = ($have.Count -and $have[0].ContainsKey("DoorPaintColourCode")) }
      $todo = @()
      $lines = @()
      foreach ($l in @($w.lines)) {
        $op = Str $l.opening
        $want = Str $l.colour
        if ($op -notmatch '^\d+$') { $lines += @{ opening = $op; state = "skipped"; note = "Access door numbers are whole numbers" }; continue }
        $hits = @($have | Where-Object { -not (Blank $_["DoorOpeningNumber"]) -and [int]$_["DoorOpeningNumber"] -eq [int]$op -and
                                          ((Blank $_["DoorProductTypeID"]) -or [int]$_["DoorProductTypeID"] -eq 1) })
        if (-not $hits.Count) { $lines += @{ opening = $op; state = "skipped"; note = "no interior door $op on job $no" }; continue }
        $k = LooseP $want
        if ($k -eq "stdwhite") { $id = 0; $name = $null; $code = $null }   # Andrew 19 Dec: STD White = not chosen, blank
        else {
          $hit = $byName[$k]; if (-not $hit -and $PaintAlias.ContainsKey($k)) { $hit = $byName[$PaintAlias[$k]] }
          if ($hit) { $id = [int]$hit["DoorColourID"]; $name = Str $hit["DoorColourName"]; $code = $null }
          else { $id = $custom; $name = $want; $code = $(if ($PaintCodes.ContainsKey($k)) { $PaintCodes[$k] } else { $null }) }
        }
        foreach ($h in $hits) {
          $same = ([int](Num $h["DoorPaintColourID"]) -eq $id) -and ((Str $h["DoorPaintColourName"]) -eq (Str $name))
          if ($same) { $lines += @{ opening = $op; line = [int]$h["DoorOrderID"]; state = "nothing"; note = "already $want" }; continue }
          $todo += @{ line = [int]$h["DoorOrderID"]; opening = $op; id = $id; name = $name; code = $code; was = (Str $h["DoorPaintColourName"]); want = $want }
        }
      }
      if ($todo.Count) {
        Backup-Today
        $cn.BeginTrans() | Out-Null
        try {
          foreach ($t in $todo) {
            $nm = if ($null -eq $t.name) { "Null" } else { "'" + ($t.name -replace "'", "''") + "'" }
            $cd = if ($null -eq $t.code) { "Null" } else { "'" + ($t.code -replace "'", "''") + "'" }
            $set = "DoorPaintColourID = $([int]$t.id), DoorPaintColourName = $nm" + $(if ($hasCode) { ", DoorPaintColourCode = $cd" } else { "" })
            [void]$cn.Execute("update DoorOrders set $set where DoorOrderID = $($t.line) and OrderID = $oid")
            $chk = Rows $cn "select DoorPaintColourID as I, DoorPaintColourName as N from DoorOrders where DoorOrderID = $($t.line)"
            if (-not $chk.Count -or [int](Num $chk[0]["I"]) -ne [int]$t.id -or (Str $chk[0]["N"]) -ne (Str $t.name)) { throw "Read back failed on door line $($t.line)" }
          }
          $cn.CommitTrans() | Out-Null
        } catch { try { $cn.RollbackTrans() | Out-Null } catch { }; $res.state = "error"; $res.note = "Nothing written on job ${no}: $($_.Exception.Message)"; $todo = @() }
        foreach ($t in $todo) {
          $lines += @{ opening = $t.opening; line = $t.line; state = "written"; note = "$($t.was) to $($t.want)" }
          $logRows += ('{0},paint,{1},"{2}","{3}",job {4}' -f (Get-Date).ToString("s"), $t.line, ($t.was -replace '"', "'"), ($t.want -replace '"', "'"), $no)
        }
      }
      $res.lines = $lines
      if (-not $res.note) {
        $wr = @($lines | Where-Object { $_.state -eq "written" })
        $res.note = $(if ($wr.Count) { "Access job ${no}: " + (($wr | ForEach-Object { "door $($_.opening) $($_.note)" }) -join "; ") } else { "Access job $no already shows these colours" })
        $sk = @($lines | Where-Object { $_.state -eq "skipped" }); if ($sk.Count) { $res.note += "; not written: " + (($sk | ForEach-Object { "door $($_.opening) ($($_.note))" }) -join "; ") }
      }
      [void]$results.Add($res)
    }
  } finally { $cn.Close() }
  if ($logRows.Count) {
    $csv = Join-Path $WorkDir "access-writes.csv"
    if (-not (Test-Path -LiteralPath $csv)) { Set-Content -LiteralPath $csv -Value "time,scan,DoorOrderID,old_status,new_status,what" }
    Add-Content -LiteralPath $csv -Value $logRows
  }
  if ($PaintFile) { foreach ($r in $results) { Say ("  write {0}: {1}, {2}" -f $r.id, $r.state, $r.note) "Green" } }
  else { [void](Api @{ action = "paint_report"; results = @($results) }) }
  Move-Item -LiteralPath $file -Destination ($file -replace '\.json$', '.done.json') -Force
  return $results.Count
}

# ---- the loop ----------------------------------------------------------------------------
function Run {
  if (-not $Key -and -not $dry) { throw "No GIDC_KPI_KEY on this machine." }
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
  $lastHash = ""; $lastRead = [datetime]::MinValue; $lastBeat = Get-Date; $lastStatus = [datetime]::MinValue
  Say "Cutting sync started. Reads Access every $ReadSeconds s, scans every $ScanSeconds s. $(if ($NoWrite) { 'NOT writing Access (-NoWrite).' })" "Cyan"
  Log "started (NoWrite=$NoWrite, dry=$dry)"
  while ($true) {
    try {
      if (((Get-Date) - $lastRead).TotalSeconds -ge $ReadSeconds) {
        $lastRead = Get-Date
        $t0 = Get-Date; $script:folderSeconds = 0
        $snap = Read-Snapshot
        $readSecs = [int]((Get-Date) - $t0).TotalSeconds
        if ($readSecs -ge 20) { Log "slow read: $readSecs s, of which job folders $([int]$script:folderSeconds) s" }
        $json = ($snap.orders | ConvertTo-Json -Depth 12 -Compress)
        $hash = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash([Text.Encoding]::UTF8.GetBytes("$json"))) -replace '-', ''
        if ($dry) {
          Say ("{0} orders on the cut schedule {1} to {2}, read in {3} s (job folders {4} s)" -f $snap.orders.Count, $snap.from, $snap.to, $readSecs, [int]$script:folderSeconds) "Green"
          foreach ($o in $snap.orders) {
            $d = @($o.lines | ForEach-Object { $_.panels.Count } | Measure-Object -Sum).Sum
            Say ("  {0}  job {1,-6} {2,3} lines {3,3} doors  folder {4}  drawings: {5}" -f $o.cut_date, $o.order_no, $o.lines.Count, $d, $(if ($o.folder_found) { "found" } else { "NOT found" }), ($o.drawings -join " "))
          }
        } elseif ($hash -ne $lastHash) {
          $r = Api @{ action = "load"; from = $snap.from; to = $snap.to; orders = @($snap.orders) } 120
          $lastHash = $hash; $lastBeat = Get-Date
          Log "sent $($snap.orders.Count) orders $(if ($r.dropped) { 'dropped: ' + ($r.dropped -join '; ') })"
          $n = Send-Drawings $snap.files
          if ($n) { Say "$n drawings sent" }
        } else {
          $n = Send-Drawings $snap.files
        }
      }
      if (-not $dry) {
        $p = Api @{ action = "pending" }
        $scans = @($p.scans | Where-Object { $_ })
        if ($scans.Count) { $n = Write-Scans $scans; Log "scans dealt with: $n" }
        if (((Get-Date) - $lastStatus).TotalSeconds -ge $StatusSeconds) {
          $lastStatus = Get-Date
          $sp = Api @{ action = "status_pending" }
          $todoLines = @($sp.lines | Where-Object { $_ })
          if ($todoLines.Count) { $n = Write-Statuses $todoLines; if ($n) { Log "door statuses dealt with: $n" } }
          # 20 Dec: paint colours from the paint sign off
          $pp = Api @{ action = "paint_pending" }
          $pw = @($pp.writes | Where-Object { $_ })
          if ($pw.Count) { $n = Write-Paint $pw; if ($n) { Log "paint colours dealt with: $n" } }
        }
        if (((Get-Date) - $lastBeat).TotalMinutes -ge 3) { [void](Api @{ action = "heartbeat" }); $lastBeat = Get-Date }
      }
    } catch {
      Say "Problem: $($_.Exception.Message)" "Red"; Log "problem: $($_.Exception.Message)"
      if ($Once) { throw }
      Start-Sleep -Seconds 20
    }
    if ($Once) { break }
    Start-Sleep -Seconds $ScanSeconds
  }
}

if ($PaintFile) {
  if (-not $TestDatabase) { throw "-PaintFile only with -TestDatabase (a copy of Access)" }
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
  $n = Write-Paint @(Get-Content -LiteralPath $PaintFile -Raw | ConvertFrom-Json | ForEach-Object { $_ })
  Say "$n orders dealt with on the copy" "Cyan"
} elseif ($StatusFile) {
  if (-not $TestDatabase) { throw "-StatusFile only with -TestDatabase (a copy of Access)" }
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
  $n = Write-Statuses @(Get-Content -LiteralPath $StatusFile -Raw | ConvertFrom-Json | ForEach-Object { $_ })
  Say "$n lines dealt with on the copy" "Cyan"
} elseif ($ScanFile) {
  # test on a copy: .\gidc-cutting-sync.ps1 -TestDatabase <copy.accdb> -ScanFile scans.json
  if (-not $TestDatabase) { throw "-ScanFile only with -TestDatabase (a copy of Access)" }
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
  $n = Write-Scans @(Get-Content -LiteralPath $ScanFile -Raw | ConvertFrom-Json | ForEach-Object { $_ })
  Say "$n scans dealt with on the copy" "Cyan"
} elseif (-not $NoRun) { Run }
