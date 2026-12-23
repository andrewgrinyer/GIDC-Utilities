# =====================================================================
#  GIDC  ·  Concept SGA (GDL): test the GDL Delivery Date writer on a COPY
#  (22 Dec 2026). Never touches the live file or the shared TEST file:
#  copies the TEST back end to C:\GIDC\supplier\test\, writes GDL moves into
#  that copy with gidc-supplier-sync.ps1 -TestDatabase -MoveFile, checks the
#  Delivery Date (detail 14 of the Grinyer Door Line product) and that
#  nothing else moved (the door dates 28 to 33, the other GDL details 12, 13,
#  15, 16), checks the refusals, then deletes the copy.
# =====================================================================
param(
  [string] $Source = "D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb",
  [string] $OrderNo = ""
)
$ErrorActionPreference = "Stop"
$dir = "C:\GIDC\supplier\test"; New-Item -ItemType Directory -Path $dir -Force | Out-Null
$copy = Join-Path $dir ("supplier-gdl-test-" + (Get-Date).ToString("yyyyMMdd-HHmmss") + ".accdb")
Copy-Item -LiteralPath $Source -Destination $copy
$sync = Join-Path $PSScriptRoot "gidc-supplier-sync.ps1"
$fails = 0
function Check($ok, $what) { if ($ok) { Write-Host "PASS $what" -ForegroundColor Green } else { Write-Host "FAIL $what" -ForegroundColor Red; $script:fails++ } }
function Open-Ro($path) { $cn = New-Object -ComObject ADODB.Connection; $cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$path;Mode=Read;"); return $cn }
function Dates($path, $no) {
  $cn = Open-Ro $path; $out = @{}
  $rs = $cn.Execute("select ps.ProductTypeID, d.ProductTypeDetailID, d.ProductTypeDetailValue_DateTime, d.ProductTypeDetailValue_Text, d.ProductTypeDetailValue_Checkbox from (ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID where o.OrderNo = $no and ((ps.ProductTypeID = 1 and d.ProductTypeDetailID between 28 and 33) or ps.ProductTypeID = 3)")
  while (-not $rs.EOF) { $v = $rs.Fields.Item(2).Value
    $out[("{0}:{1}" -f $rs.Fields.Item(0).Value, $rs.Fields.Item(1).Value)] = @{ v = $(if ($v -is [DBNull] -or $null -eq $v) { "" } else { ([datetime]$v).ToString("yyyy-MM-dd") }); t = [string]$rs.Fields.Item(3).Value; c = [string]$rs.Fields.Item(4).Value }; $rs.MoveNext() }
  $rs.Close(); $cn.Close(); return $out
}
function Show($h) { ($h.Keys | Sort-Object | ForEach-Object { "$_=" + $h[$_].v + " [" + $h[$_].t + "]" }) -join ", " }
try {
  if (-not $OrderNo) {
    # the newest order in the copy with one Grinyer Door Line product and a Delivery Date row
    $cn = Open-Ro $copy
    $rs = $cn.Execute("select top 1 o.OrderNo from (Orders o inner join ProductsSelected ps on ps.EstimateID = o.EstimateID) inner join ProductsSelectedDetails d on d.ProductSelectedID = ps.ProductSelectedID where ps.ProductTypeID = 3 and d.ProductTypeDetailID = 14 and o.OrderNo is not null order by o.OrderNo desc")
    if (-not $rs.EOF) { $OrderNo = [string]$rs.Fields.Item(0).Value }; $rs.Close()
    # the existing text form of a GDL Delivery Date, to compare with what the writer puts there
    $rs = $cn.Execute("select top 5 d.ProductTypeDetailValue_Text, d.ProductTypeDetailValue_DateTime from (ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) where ps.ProductTypeID = 3 and d.ProductTypeDetailID = 14 and d.ProductTypeDetailValue_DateTime is not null order by d.ProductSelectedDetailID desc")
    while (-not $rs.EOF) { Write-Host ("Existing GDL Delivery Date text: [" + $rs.Fields.Item(0).Value + "] date " + $rs.Fields.Item(1).Value); $rs.MoveNext() }; $rs.Close(); $cn.Close()
  }
  if (-not $OrderNo) { throw "No order with a GDL Delivery Date in the TEST copy" }
  Write-Host "Order $OrderNo"
  $before = Dates $copy $OrderNo
  Write-Host ("Before: " + (Show $before))
  Check ($before.ContainsKey("3:14")) "order $OrderNo has a GDL Delivery Date row in the copy"
  # 1. the GDL Delivery Date
  $mv = Join-Path $dir "gdl-moves-1.json"
  '[{"id":1,"kind":"gdl","order_no":"' + $OrderNo + '","dates":{"arrival":"2027-01-27"}}]' | Set-Content -LiteralPath $mv
  $o1 = & powershell -ExecutionPolicy Bypass -NoProfile -File $sync -TestDatabase $copy -MoveFile $mv -WorkDir $dir -LogDir $dir 2>&1 | Out-String
  Write-Host $o1
  $after = Dates $copy $OrderNo
  Write-Host ("After:  " + (Show $after))
  Check ($after["3:14"].v -eq "2027-01-27" -and $after["3:14"].t -eq "27-Jan-27") "GDL Delivery Date written (date and front end text)"
  $same = $true
  foreach ($k in $before.Keys) { if ($k -ne "3:14" -and ($after[$k].v -ne $before[$k].v -or $after[$k].t -ne $before[$k].t -or $after[$k].c -ne $before[$k].c)) { $same = $false; Write-Host "changed: $k" } }
  Check $same "the door dates and every other GDL detail are untouched"
  # 2. refusals: a cut date on a GDL move, an unknown order; nothing changes
  $mv2 = Join-Path $dir "gdl-moves-2.json"
  '[{"id":2,"kind":"gdl","order_no":"' + $OrderNo + '","dates":{"arrival":"2027-01-28","cut":"2027-01-29"}},{"id":3,"kind":"gdl","order_no":"999999","dates":{"arrival":"2027-01-27"}}]' | Set-Content -LiteralPath $mv2
  $o = & powershell -ExecutionPolicy Bypass -NoProfile -File $sync -TestDatabase $copy -MoveFile $mv2 -WorkDir $dir -LogDir $dir 2>&1 | Out-String
  Write-Host $o
  Check ($o -match "move 2: NOT WRITTEN" -and $o -match "move 3: NOT WRITTEN") "a GDL move with a cut date and an unknown order are refused"
  $after2 = Dates $copy $OrderNo
  Check ($after2["3:14"].v -eq "2027-01-27" -and $after2["1:30"].v -eq $before["1:30"].v) "a refused move changes nothing"
  # 3. read side on the copy, dry, with -Gdl
  $r = & powershell -ExecutionPolicy Bypass -NoProfile -File $sync -TestDatabase $copy -WorkDir $dir -LogDir $dir -WhatIf -Once -Gdl 2>&1 | Out-String
  Check ($r -match "Would send \d+ GDL orders") "reads the GDL orders from the copy"
} finally {
  Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue
  Get-ChildItem -LiteralPath $dir -Filter "gdl-moves-*.json" | Remove-Item -Force -ErrorAction SilentlyContinue
}
if ($fails) { Write-Host "$fails FAILED" -ForegroundColor Red; exit 1 } else { Write-Host "ALL PASSED" -ForegroundColor Green }
