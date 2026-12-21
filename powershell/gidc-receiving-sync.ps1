# =====================================================================
#  GIDC  ·  Receiving server program   (Tools 3.38, 20 Dec 2026)
#
#  Andrew, 20 Dec 2026: shop staff photograph the supplier's packing slip on
#  a phone (tools.gidc.ca/receiving/). Received doors go to Received in
#  Access and the order goes from Ordered to In Production. Back ordered
#  doors stay Ordered. A door line with 2 doors moves only once both have
#  arrived (Andrew yes).
#
#  This program runs all the time on SVR-GDDC and does two things:
#
#   1. READS Access (Mode=Read) every 60 seconds: every order sold in the
#      last $MonthsBack months that still has a door line (Interior Doors)
#      waiting for its doors (Order Pending, Ordered, Reordered), with its
#      door lines and doors. Sends the lot to Supabase when anything changed.
#   2. WRITES receipts into Access, every 10 seconds. The way Andrew asked on
#      16 Dec: the receipts are first downloaded in one move and saved to a
#      file on this server (C:\GIDC\receiving\incoming), checked, and only
#      then is Access opened by its LOCAL path on this server's own disk and
#      written in one transaction, read back, and reported. No internet
#      connection is open while Access is written. A copy of
#      Grinyer_be.accdb is kept before the first write of each hour
#      (C:\GIDC\receiving\backups, last 24) and every change is logged
#      (C:\GIDC\receiving\access-writes.csv) with the old value.
#
#  WHAT IT WRITES, AND ONLY THIS
#    DoorOrders.DoorProductionStatusID of a door line becomes Received when
#      every door on it has been received, and only if the line is still
#      before Received. A line further on is never moved back.
#    Orders.OrderStatusID becomes In Production, only if the order is at
#      Order Sent (Access's name for ordered) or To Be Ordered.
#
#  START HERE. See what it would send, without sending or writing:
#      .\gidc-receiving-sync.ps1 -WhatIf -Once
#  Send to Supabase but never write Access:
#      .\gidc-receiving-sync.ps1 -NoWrite
#  Write a TEST copy of Access instead of the live one:
#      .\gidc-receiving-sync.ps1 -TestDatabase "D:\ServerFolders\GIDC Database\TEST\Grinyer_be.accdb"
#  Test on a copy with a file of slips, nothing sent to Supabase:
#      .\gidc-receiving-sync.ps1 -TestDatabase <copy.accdb> -SlipFile slips.json
#
#  Needs GIDC_KPI_KEY like the other syncs, sql/receiving.sql and the
#  receiving edge function.
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database      = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",        # read
  [string] $WriteDatabase = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",   # write, local disk only
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $WorkDir = "C:\GIDC\receiving",
  [string] $LogDir  = "C:\GIDC\logs",
  [int] $MonthsBack = 9,
  [int] $ReadSeconds = 60,
  [int] $WriteSeconds = 10,
  [int] $KeepBackups = 24,
  [string] $TestDatabase = "",
  [string] $SlipFile = "",
  [switch] $Once,
  [switch] $NoWrite,
  [switch] $NoRun
)

$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
if ($TestDatabase) { $WriteDatabase = $TestDatabase; $Database = $TestDatabase }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("Supabase and Access", "send and write")

# door lines waiting for their doors (status names; each product type has its own ids:
# Interior Doors 1 = Order Pending 1, Ordered 2, Received 3; Grinyer Door Line 3 = 15, 16, 17)
# GDL (Andrew 20 Dec 2026): Concept SGA packing slips mark GDL door lines Received too.
$Products = @(1, 3)
$Waiting  = @("Order Pending", "Ordered", "Reordered", "QC Failed")
# a door that arrived damaged puts its line at QC Failed (Andrew 20 Dec); the
# replacement, received later, may move the line from these back to Received
$Damaged  = "QC Failed"
$Replaced = @("QC Failed", "Reordered")
$Received = "Received"
# orders that may move to In Production
$OrderFrom = @("Order Sent", "To Be Ordered")   # Access has no order status "Ordered": Order Sent is it (def_OrderStatus 5, 20 Dec)
# orders never on the list: finished with. Old finished jobs still show lines at
# Order Pending (the shop rarely moved door statuses before Dec 2026): 451 orders on 20 Dec, most Completed.
$OrderSkip = 'complet|cancel|closed|lost|void'

function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "receiving-sync.log"
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Num($v) { if (Blank $v) { return $null }; try { return [double]$v } catch { return $null } }
function Day($v) { if (Blank $v) { return $null }; try { return ([datetime]$v).ToString("yyyy-MM-dd") } catch { return $null } }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }
function Squash($s) { return ("$s" -replace '[^A-Za-z]', '').ToLowerInvariant() }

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
function Api([hashtable] $body, [int] $timeout = 60) {
  $json = $body | ConvertTo-Json -Depth 12 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $h = @{ apikey = $Anon; Authorization = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/receiving" -Headers $h -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec $timeout
}

# ---- statuses, by name ----------------------------------------------------------
# per product type: $ds[1].id["Received"] = 3, $ds[3].id["Received"] = 17. Ranks are SortOrder within the type.
function Door-Statuses($cn) {
  $all = @{}
  foreach ($r in (Rows $cn "select DoorProductionStatusID as I, DoorProductionStatusName as N, ProductTypeID as P, SortOrder as S from def_DoorProductionStatus")) {
    if (Blank $r["P"]) { continue }
    $pt = [int]$r["P"]; if (-not $all.ContainsKey($pt)) { $all[$pt] = @{ id = @{}; rank = @{}; name = @{} } }
    $s = $all[$pt]
    $s.id[(Str $r["N"])] = [int]$r["I"]; $s.rank[[int]$r["I"]] = $(if (Blank $r["S"]) { [int]$r["I"] } else { [int]$r["S"] }); $s.name[[int]$r["I"]] = Str $r["N"]
  }
  return $all
}
function Status-Name($ds, $id) { foreach ($pt in $ds.Keys) { if ($ds[$pt].name.ContainsKey($id)) { return $ds[$pt].name[$id] } }; return "" }
function Order-Statuses($cn) {
  $s = @{ id = @{}; name = @{}; squash = @{} }
  foreach ($r in (Rows $cn "select OrderStatusID as I, OrderStatusName as N from def_OrderStatus")) {
    $s.id[(Str $r["N"])] = [int]$r["I"]; $s.name[[int]$r["I"]] = Str $r["N"]; $s.squash[(Squash $r["N"])] = [int]$r["I"]
  }
  return $s
}

# ---- 1. the open orders --------------------------------------------------------------
function Read-Snapshot {
  $cn = Open-Db $Database
  try {
    $ds = Door-Statuses $cn; $os = Order-Statuses $cn
    $wait = @(foreach ($pt in $Products) { if ($ds.ContainsKey($pt)) { $Waiting | ForEach-Object { $ds[$pt].id[$_] } | Where-Object { $_ } } })
    if (-not $wait.Count) { throw "None of $($Waiting -join ', ') is in def_DoorProductionStatus" }
    $pts = $Products -join ","
    $since = Lit ((Get-Date).Date.AddMonths(-$MonthsBack))
    $oids = @{}
    foreach ($r in (Rows $cn "select distinct d.OrderID from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID
                              where d.DoorProductTypeID in ($pts) and (d.DoorProductionStatusID in ($($wait -join ',')) or d.DoorProductionStatusID is null)
                                and o.SalesDate >= $since")) {
      if (-not (Blank $r["OrderID"])) { $oids[[int]$r["OrderID"]] = $true }
    }
    $types = @{};  foreach ($r in (Rows $cn "select DoorTypeID, DoorType from def_DoorTypes")) { $types[[int]$r["DoorTypeID"]] = Str $r["DoorType"] }
    $styles = @{}; foreach ($r in (Rows $cn "select DoorStyleID, DoorStyleMktgName, DoorStyleMfgName, DoorMfgDoorName from def_DoorStyles")) {
      $nm = Str $r["DoorStyleMktgName"]; if (-not $nm) { $nm = Str $r["DoorStyleMfgName"] }; if (-not $nm) { $nm = Str $r["DoorMfgDoorName"] }
      $mf = (@((Str $r["DoorStyleMfgName"]), (Str $r["DoorMfgDoorName"])) | Where-Object { $_ }) -join " "
      $styles[[int]$r["DoorStyleID"]] = @{ name = $nm; mfg = $mf } }
    $orders = @{}; $lines = @{}; $panels = @{}
    InChunks ($oids.Keys | Sort-Object) {
      param($chunk)
      foreach ($r in (Rows $cn "select o.OrderID, o.OrderNo, o.SalesDate, o.OrderStatusID, e.LastName, e.FirstName, e.Address1
                                from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID where o.OrderID in ($chunk)")) {
        $orders[[int]$r["OrderID"]] = $r
      }
      foreach ($r in (Rows $cn "select * from DoorOrders where DoorProductTypeID in ($pts) and OrderID in ($chunk)")) {
        $oid = [int]$r["OrderID"]; if (-not $lines.ContainsKey($oid)) { $lines[$oid] = New-Object System.Collections.Generic.List[object] }
        $lines[$oid].Add($r)
      }
      foreach ($r in (Rows $cn "select p.* from DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID
                                where d.DoorProductTypeID in ($pts) and d.OrderID in ($chunk)")) {
        $lid = [int]$r["DoorOrderID"]; if (-not $panels.ContainsKey($lid)) { $panels[$lid] = New-Object System.Collections.Generic.List[object] }
        $panels[$lid].Add($r)
      }
    }
  } finally { $cn.Close() }

  $out = New-Object System.Collections.ArrayList
  $script:skipped = @{}
  foreach ($oid in ($oids.Keys | Sort-Object)) {
    $o = $orders[$oid]; if (-not $o) { continue }
    $osn = if (Blank $o["OrderStatusID"]) { "" } else { $os.name[[int]$o["OrderStatusID"]] }
    if ($osn -match $OrderSkip) { $script:skipped[$osn] = 1 + [int]$script:skipped[$osn]; continue }
    $last = Str $o["LastName"]; $first = Str $o["FirstName"]
    $ls = New-Object System.Collections.ArrayList
    foreach ($l in @($lines[$oid] | Sort-Object { [int](Num $_["DoorOpeningNumber"]) })) {
      $lid = [int]$l["DoorOrderID"]
      $ps = @($panels[$lid] | Sort-Object { [int](Num $_["DoorNumber"]) }, { Str $_["DoorPosition"] } | ForEach-Object {
        $st = if (Blank $_["DoorStyleID"]) { $null } else { $styles[[int]$_["DoorStyleID"]] }
        [ordered]@{ id = [int]$_["DoorOrderPanelID"]; number = Num $_["DoorNumber"]; position = Str $_["DoorPosition"]
                    style = $(if ($st) { ($st.name + " " + $st.mfg).Trim() } else { "" }) } })
      $tid = if (Blank $l["DoorTypeID"]) { 0 } else { [int]$l["DoorTypeID"] }
      $sid = if (Blank $l["DoorProductionStatusID"]) { 0 } else { [int]$l["DoorProductionStatusID"] }
      [void]$ls.Add([ordered]@{
        id = $lid; opening = Str $l["DoorOpeningNumber"]; type_id = $tid; type = $types[$tid]; qty = Num $l["DoorQuantity"]
        product = $(if (Blank $l["DoorProductTypeID"]) { 1 } else { [int]$l["DoorProductTypeID"] })
        open_w = Num $l["DoorOpeningWidth"]; open_h = Num $l["DoorOpeningHeight"]
        core = Str $l["DoorCore"]; thick = Str $l["DoorOrderThickness"]; style_list = Str $l["DoorStyleModelList"]
        order_w = Num $l["DoorOrderWidth"]; order_h = Num $l["DoorOrderHeight"]
        resized_w = Num $l["DoorResizedWidth"]; resized_h = Num $l["DoorResizedHeight"]
        cut_w = Num $l["DoorPanelCutWidth"]; cut_h = Num $l["DoorPanelCutHeight"]
        status_id = $sid; status = $(if ($sid) { Status-Name $ds $sid } else { "" })
        panels = @($ps)
      })
    }
    [void]$out.Add([ordered]@{
      order_id = $oid; order_no = Str $o["OrderNo"]; last_name = $last; first_name = $first; address1 = Str $o["Address1"]
      client = if ($last -and $first) { "$last, $first" } elseif ($last) { $last } else { $first }
      order_status = $(if (Blank $o["OrderStatusID"]) { "" } else { $os.name[[int]$o["OrderStatusID"]] })
      sales_date = Day $o["SalesDate"]
      lines = @($ls)
    })
  }
  return , $out
}

# ---- 2. receipts into Access ------------------------------------------------------------
function Backup-Hour {
  $dir = Join-Path $WorkDir "backups"
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $to = Join-Path $dir ("Grinyer_be-" + (Get-Date).ToString("yyyy-MM-dd-HH") + ".accdb")
  if (Test-Path -LiteralPath $to) { return }
  Copy-Item -LiteralPath $WriteDatabase -Destination $to
  Log "backup copy: $to"
  Get-ChildItem -LiteralPath $dir -Filter "Grinyer_be-*.accdb" | Sort-Object Name -Descending | Select-Object -Skip $KeepBackups |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
}

function Write-Slips($slips) {
  # the move: everything to a file on this server first, checked
  $in = Join-Path $WorkDir "incoming"
  if (-not (Test-Path -LiteralPath $in)) { New-Item -ItemType Directory -Path $in -Force | Out-Null }
  $file = Join-Path $in ("slips-" + (Get-Date).ToString("yyyyMMdd-HHmmss-fff") + ".json")
  $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes((ConvertTo-Json -InputObject @($slips) -Depth 8))
  [IO.File]::WriteAllBytes($file, $bytes)
  $sha = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($bytes))
  $back = [IO.File]::ReadAllBytes($file)
  if ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($back)) -ne $sha) { throw "The slip file did not read back whole: $file" }
  $slips = @([Text.Encoding]::UTF8.GetString($back) | ConvertFrom-Json | ForEach-Object { $_ })
  foreach ($s in $slips) { if (-not $s.slip -or -not $s.order_id) { throw "The slip file is not complete: $file" } }

  $results = New-Object System.Collections.ArrayList
  if ($NoWrite) {
    foreach ($s in $slips) { [void]$results.Add(@{ slip = [int64]$s.slip; order_id = [int]$s.order_id; state = "error"; note = "Not written: the server program runs with -NoWrite" }) }
  } else {
    if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }
    $cn = Open-Db $WriteDatabase -Write
    $log = New-Object System.Collections.ArrayList
    try {
      $ds = Door-Statuses $cn; $os = Order-Statuses $cn
      foreach ($pt in $Products) { foreach ($nm in @($Received, $Damaged)) { if (-not $ds.ContainsKey($pt) -or -not $ds[$pt].id[$nm]) { throw "Access has no door status called $nm for product type $pt" } } }
      $inProd = $os.squash["inproduction"]; if (-not $inProd) { throw "Access has no order status called In Production" }
      $from = @($OrderFrom | ForEach-Object { $os.squash[(Squash $_)] } | Where-Object { $_ })
      # work out every change first, then write them all in one go
      $plan = New-Object System.Collections.ArrayList
      foreach ($s in $slips) {
        $p = @{ s = $s; lines = New-Object System.Collections.ArrayList; order = $null; notes = New-Object System.Collections.ArrayList }
        foreach ($l in @($s.lines)) {
          $lid = [int]$l.line
          $cur = Rows $cn "select DoorProductionStatusID as S, OrderID as O, DoorProductTypeID as P from DoorOrders where DoorOrderID = $lid"
          if (-not $cur.Count) { [void]$p.notes.Add("door line $lid is not in Access"); continue }
          if ([int]$cur[0]["O"] -ne [int]$s.order_id) { [void]$p.notes.Add("door line $lid is on another order"); continue }
          $pt = if (Blank $cur[0]["P"]) { 1 } else { [int]$cur[0]["P"] }
          if ($Products -notcontains $pt) { [void]$p.notes.Add("door line $lid is product type $pt, not received here"); continue }
          $st = $ds[$pt]
          $want = if ((Str $l.target) -eq $Damaged) { $Damaged } else { $Received }
          $rec = $st.id[$want]
          $now = if (Blank $cur[0]["S"]) { 0 } else { [int]$cur[0]["S"] }
          if ($now -and -not $st.rank.ContainsKey($now)) { [void]$p.notes.Add("door line $lid has a status of another product type"); continue }
          $rNow = if ($st.rank.ContainsKey($now)) { $st.rank[$now] } else { 0 }
          $back = @($Replaced | ForEach-Object { $st.id[$_] }) -contains $now   # the replacement for a damaged door
          if ($now -eq $rec) { continue }
          if ($want -eq $Received -and $back) { }                               # QC Failed / Reordered -> Received: allowed
          elseif ($rNow -ge $st.rank[$rec]) {                                    # already there or further on: left alone
            if ($want -eq $Damaged) { [void]$p.notes.Add("door line $lid is past QC Failed already, left alone") }
            continue
          }
          [void]$p.lines.Add(@{ line = $lid; from = $now; to = $rec; dmg = ($want -eq $Damaged) })
        }
        $oc = Rows $cn "select OrderStatusID as S from Orders where OrderID = $([int]$s.order_id)"
        if (-not $oc.Count) { [void]$p.notes.Add("order $($s.order_no) is not in Access") }
        else {
          $onow = if (Blank $oc[0]["S"]) { 0 } else { [int]$oc[0]["S"] }
          if ($from -contains $onow) { $p.order = @{ from = $onow; to = $inProd } }
          elseif ($onow -ne $inProd) { [void]$p.notes.Add("order left at " + $(if ($onow) { $os.name[$onow] } else { "no status" })) }
        }
        if (@($s.waiting).Count) { [void]$p.notes.Add("$(@($s.waiting).Count) door line(s) wait for their other door") }
        [void]$plan.Add($p)
      }
      $any = @($plan | Where-Object { $_.lines.Count -or $_.order }).Count
      if ($any) {
        Backup-Hour
        $cn.BeginTrans() | Out-Null
        try {
          foreach ($p in $plan) {
            foreach ($c in $p.lines) {
              $w = if ($c.from) { "= $($c.from)" } else { "is null" }
              [void]$cn.Execute("update DoorOrders set DoorProductionStatusID = $($c.to) where DoorOrderID = $($c.line) and DoorProductionStatusID $w")
              $chk = Rows $cn "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($c.line)"
              if (-not $chk.Count -or [int]$chk[0]["S"] -ne $c.to) { throw "Read back failed on door line $($c.line)" }
            }
            if ($p.order) {
              $oid = [int]$p.s.order_id
              [void]$cn.Execute("update Orders set OrderStatusID = $($p.order.to) where OrderID = $oid and OrderStatusID = $($p.order.from)")
              $chk = Rows $cn "select OrderStatusID as S from Orders where OrderID = $oid"
              if (-not $chk.Count -or [int]$chk[0]["S"] -ne $p.order.to) { throw "Read back failed on order $oid" }
            }
          }
          $cn.CommitTrans() | Out-Null
        } catch { try { $cn.RollbackTrans() | Out-Null } catch { }; throw }
      }
    } finally { $cn.Close() }

    # read back again on a fresh connection before saying it was written
    $ro = Open-Db $WriteDatabase
    try {
      foreach ($p in $plan) {
        $s = $p.s; $lines = @(); $good = $true
        foreach ($c in $p.lines) {
          $g = Rows $ro "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($c.line)"
          if ($g.Count -and [int]$g[0]["S"] -eq $c.to) { $lines += @{ line = $c.line; status_id = $c.to; old_status = $c.from } } else { $good = $false }
          [void]$log.Add(('{0},{1},line,{2},{3},{4}' -f (Get-Date).ToString("s"), $s.slip, $c.line, $c.from, $c.to))
        }
        $ord = $null
        if ($p.order) {
          $g = Rows $ro "select OrderStatusID as S from Orders where OrderID = $([int]$s.order_id)"
          if ($g.Count -and [int]$g[0]["S"] -eq $p.order.to) { $ord = @{ status_id = $p.order.to; old_status = $p.order.from } } else { $good = $false }
          [void]$log.Add(('{0},{1},order,{2},{3},{4}' -f (Get-Date).ToString("s"), $s.slip, $s.order_id, $p.order.from, $p.order.to))
        }
        $bits = @()
        $nd = @($p.lines | Where-Object { $_.dmg }).Count
        if ($p.lines.Count - $nd) { $bits += "$($p.lines.Count - $nd) door line(s) to Received" }
        if ($nd) { $bits += "$nd damaged door line(s) to QC Failed" }
        if ($p.order) { $bits += "order to In Production" }
        $bits += @($p.notes)
        $r = @{ slip = [int64]$s.slip; order_id = [int]$s.order_id; lines = @($lines)
                state = $(if (-not $good) { "error" } elseif ($p.lines.Count -or $p.order) { "written" } else { "nothing" })
                note = $(if (-not $good) { "Written, but Access did not show it when checked again" } elseif ($bits.Count) { "Access: " + ($bits -join "; ") } else { "Access already shows it" }) }
        if ($ord) { $r.order = $ord }
        [void]$results.Add($r)
      }
    } finally { $ro.Close() }
    if ($log.Count) {
      $csv = Join-Path $WorkDir "access-writes.csv"
      if (-not (Test-Path -LiteralPath $csv)) { Set-Content -LiteralPath $csv -Value "time,slip,what,id,old_status,new_status" }
      Add-Content -LiteralPath $csv -Value @($log)
    }
  }
  if ($SlipFile) { foreach ($r in $results) { Say ("  slip {0}: {1}, {2}" -f $r.slip, $r.state, $r.note) "Green" } }
  elseif ($results.Count) { [void](Api @{ action = "report"; results = @($results) }) }
  Move-Item -LiteralPath $file -Destination ($file -replace '\.json$', '.done.json') -Force
  return $results.Count
}

# ---- the loop ----------------------------------------------------------------------------
function Run {
  if (-not $Key -and -not $dry) { throw "No GIDC_KPI_KEY on this machine." }
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
  $lastHash = ""; $lastRead = [datetime]::MinValue; $lastBeat = Get-Date
  Say "Receiving sync started. Reads Access every $ReadSeconds s, receipts every $WriteSeconds s. $(if ($NoWrite) { 'NOT writing Access (-NoWrite).' }) $(if ($TestDatabase) { 'TEST copy: ' + $TestDatabase })" "Cyan"
  Log "started (NoWrite=$NoWrite, dry=$dry, test=$TestDatabase)"
  while ($true) {
    try {
      if (((Get-Date) - $lastRead).TotalSeconds -ge $ReadSeconds) {
        $lastRead = Get-Date
        $t0 = Get-Date
        $orders = Read-Snapshot
        $json = ConvertTo-Json -InputObject @($orders) -Depth 10 -Compress
        $hash = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash([Text.Encoding]::UTF8.GetBytes("$json"))) -replace '-', ''
        if ($dry) {
          Say ("{0} open orders waiting for doors, read in {1:0.0} s" -f $orders.Count, ((Get-Date) - $t0).TotalSeconds) "Green"
          Say ("  left out: " + (($script:skipped.Keys | ForEach-Object { "$_ $($script:skipped[$_])" }) -join ", "))
          $orders | Group-Object { $_.order_status } | ForEach-Object { Say ("  status {0}: {1}" -f $_.Name, $_.Count) }
          foreach ($o in $orders | Select-Object -First 40) {
            $d = @($o.lines | ForEach-Object { @($_.panels).Count } | Measure-Object -Sum).Sum
            Say ("  job {0,-6} {1,-34} {2,-16} {3,3} lines {4,3} doors" -f $o.order_no, $o.client, $o.order_status, @($o.lines).Count, $d)
          }
        } elseif ($hash -ne $lastHash) {
          $r = Api @{ action = "load"; orders = @($orders) } 120
          $lastHash = $hash; $lastBeat = Get-Date
          Log "sent $($orders.Count) orders"
        }
      }
      if (-not $dry) {
        $p = Api @{ action = "pending" }
        $slips = @($p.slips | Where-Object { $_ })
        if ($slips.Count) { $n = Write-Slips $slips; Log "slips dealt with: $n"; $lastRead = [datetime]::MinValue }
        if (((Get-Date) - $lastBeat).TotalMinutes -ge 3) { [void](Api @{ action = "heartbeat" }); $lastBeat = Get-Date }
      }
    } catch {
      Say "Problem: $($_.Exception.Message)" "Red"; Log "problem: $($_.Exception.Message)"
      if ($Once) { throw }
      Start-Sleep -Seconds 20
    }
    if ($Once) { break }
    Start-Sleep -Seconds $WriteSeconds
  }
}

if ($SlipFile) {
  if (-not $TestDatabase) { throw "-SlipFile only with -TestDatabase (a copy of Access)" }
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
  $n = Write-Slips @(Get-Content -LiteralPath $SlipFile -Raw | ConvertFrom-Json | ForEach-Object { $_ })
  Say "$n slips dealt with on the copy" "Cyan"
} elseif (-not $NoRun) { Run }
