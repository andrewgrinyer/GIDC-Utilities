# =====================================================================
#  GIDC  ·  Supplier Door Orders: test the Access date writer on a COPY
#  (22 Dec 2026). Never touches the live file or the shared TEST file:
#  copies the TEST back end to C:\GIDC\supplier\test\, writes approved
#  moves into that copy with gidc-supplier-sync.ps1 -TestDatabase
#  -MoveFile, checks every date (and that nothing else moved), checks the
#  refusals, then deletes the copy.
# =====================================================================
param(
  [string] $Source = "D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb",
  [string] $OrderNo = "5288"
)
$ErrorActionPreference = "Stop"
$dir = "C:\GIDC\supplier\test"; New-Item -ItemType Directory -Path $dir -Force | Out-Null
$copy = Join-Path $dir ("supplier-test-" + (Get-Date).ToString("yyyyMMdd-HHmmss") + ".accdb")
Copy-Item -LiteralPath $Source -Destination $copy
$sync = Join-Path $PSScriptRoot "gidc-supplier-sync.ps1"
$fails = 0
function Check($ok, $what) { if ($ok) { Write-Host "PASS $what" -ForegroundColor Green } else { Write-Host "FAIL $what" -ForegroundColor Red; $script:fails++ } }
function Dates($path, $no) {
  $cn = New-Object -ComObject ADODB.Connection; $cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$path;Mode=Read;")
  $out = @{}
  $rs = $cn.Execute("select d.ProductTypeDetailID, d.ProductTypeDetailValue_DateTime, d.ProductTypeDetailValue_Text from (ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) inner join Orders o on o.EstimateID = ps.EstimateID where ps.ProductTypeID = 1 and o.OrderNo = $no and d.ProductTypeDetailID between 28 and 33")
  while (-not $rs.EOF) { $v = $rs.Fields.Item(1).Value; $out[[int]$rs.Fields.Item(0).Value] = @{ v = $(if ($v -is [DBNull] -or $null -eq $v) { "" } else { ([datetime]$v).ToString("yyyy-MM-dd") }); t = [string]$rs.Fields.Item(2).Value }; $rs.MoveNext() }
  $rs.Close(); $cn.Close(); return $out
}
try {
  $before = Dates $copy $OrderNo
  Write-Host ("Before: " + (($before.Keys | Sort-Object | ForEach-Object { "$_=" + $before[$_].v + " [" + $before[$_].t + "]" }) -join ", "))
  Check ($before.Count -eq 6) "order $OrderNo has its six date rows in the copy"
  # 1. arrival + cut + pack, prime and paint left alone
  $mv = Join-Path $dir "moves-1.json"
  '[{"id":1,"order_no":"' + $OrderNo + '","dates":{"arrival":"2027-01-27","cut":"2027-01-29","pack":"2027-02-02"}}]' | Set-Content -LiteralPath $mv
  & powershell -ExecutionPolicy Bypass -NoProfile -File $sync -TestDatabase $copy -MoveFile $mv -WorkDir $dir -LogDir $dir
  $after = Dates $copy $OrderNo
  Write-Host ("After:  " + (($after.Keys | Sort-Object | ForEach-Object { "$_=" + $after[$_].v + " [" + $after[$_].t + "]" }) -join ", "))
  Check ($after[29].v -eq "2027-01-27" -and $after[29].t -eq "27-Jan-27") "arrival written (date and front end text)"
  Check ($after[30].v -eq "2027-01-29" -and $after[30].t -eq "29-Jan-27") "cut written"
  Check ($after[33].v -eq "2027-02-02" -and $after[33].t -eq "02-Feb-27") "packaging written"
  Check ($after[31].v -eq $before[31].v -and $after[32].v -eq $before[32].v -and $after[28].v -eq $before[28].v) "unticked prime, paint and Door ETA untouched"
  # 2. refusals: unknown order, silly date; nothing changes
  $mv2 = Join-Path $dir "moves-2.json"
  '[{"id":2,"order_no":"999999","dates":{"arrival":"2027-01-27"}},{"id":3,"order_no":"' + $OrderNo + '","dates":{"arrival":"2027-01-28","cut":"2031-01-01"}}]' | Set-Content -LiteralPath $mv2
  $o = & powershell -ExecutionPolicy Bypass -NoProfile -File $sync -TestDatabase $copy -MoveFile $mv2 -WorkDir $dir -LogDir $dir 2>&1 | Out-String
  Write-Host $o
  Check ($o -match "move 2: NOT WRITTEN" -and $o -match "move 3: NOT WRITTEN") "unknown order and a date years away are refused"
  $after2 = Dates $copy $OrderNo
  Check ($after2[29].v -eq "2027-01-27" -and $after2[30].v -eq "2027-01-29") "a refused move changes nothing (all or none)"
  # 2b. a Schedule Viewer drag (Tools 3.139): cut, prime, paint and packaging in one move, arrival untouched
  $mv4 = Join-Path $dir "moves-4.json"
  '[{"id":4,"order_no":"' + $OrderNo + '","dates":{"cut":"2027-02-08","prime":"2027-02-09","paint":"2027-02-10","pack":"2027-02-11"}}]' | Set-Content -LiteralPath $mv4
  & powershell -ExecutionPolicy Bypass -NoProfile -File $sync -TestDatabase $copy -MoveFile $mv4 -WorkDir $dir -LogDir $dir
  $after4 = Dates $copy $OrderNo
  Write-Host ("After schedule move: " + (($after4.Keys | Sort-Object | ForEach-Object { "$_=" + $after4[$_].v + " [" + $after4[$_].t + "]" }) -join ", "))
  Check ($after4[30].v -eq "2027-02-08" -and $after4[30].t -eq "08-Feb-27") "schedule move: cut written"
  Check ($after4[31].v -eq "2027-02-09" -and $after4[31].t -eq "09-Feb-27") "schedule move: prime written"
  Check ($after4[32].v -eq "2027-02-10" -and $after4[32].t -eq "10-Feb-27") "schedule move: paint written"
  Check ($after4[33].v -eq "2027-02-11" -and $after4[33].t -eq "11-Feb-27") "schedule move: packaging written"
  Check ($after4[29].v -eq "2027-01-27" -and $after4[28].v -eq $before[28].v) "schedule move: arrival and Door ETA untouched"
  # 3. read side on the copy, dry
  $r = & powershell -ExecutionPolicy Bypass -NoProfile -File $sync -TestDatabase $copy -WorkDir $dir -LogDir $dir -WhatIf -Once 2>&1 | Out-String
  Write-Host ($r.Substring(0, [Math]::Min(1500, $r.Length)))
  Check ($r -match "Would send \d+ orders") "reads the door orders"
} finally {
  Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue
  Get-ChildItem -LiteralPath $dir -Filter "moves-*.json" | Remove-Item -Force -ErrorAction SilentlyContinue
}
if ($fails) { Write-Host "$fails FAILED" -ForegroundColor Red; exit 1 } else { Write-Host "ALL PASSED" -ForegroundColor Green }
