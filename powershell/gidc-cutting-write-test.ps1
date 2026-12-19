# =====================================================================
#  GIDC · Prove the Cutting status write on a COPY of Access (19 Dec 2026)
#
#  Never writes the live database. Copies Grinyer_be.accdb to
#  C:\GIDC\cutting\test, picks one real door line that is before Cut,
#  has gidc-cutting-sync.ps1 mark it Cut on the COPY (the same code the
#  server job uses), checks it, takes it back, checks again, and checks the
#  live database did not change. Deletes the copy at the end.
# =====================================================================
param(
  [string] $Live = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",
  [string] $TestDir = "C:\GIDC\cutting\test"
)
$ErrorActionPreference = "Stop"
trap { "FAILED: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"; if (Test-Path -LiteralPath $TestDir) { Remove-Item -LiteralPath $TestDir -Recurse -Force -ErrorAction SilentlyContinue }; exit 1 }
$sync = Join-Path $PSScriptRoot "gidc-cutting-sync.ps1"
New-Item -ItemType Directory -Path $TestDir -Force | Out-Null
$copy = Join-Path $TestDir "Grinyer_be-copy.accdb"
Copy-Item -LiteralPath $Live -Destination $copy -Force
"Copied live Access to $copy ($([int]((Get-Item $copy).Length / 1MB)) MB)"

function Q($path, $sql) {
  $c = New-Object -ComObject ADODB.Connection
  $c.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$path;Mode=Read;")
  $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $c, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }
  $rs.Close(); $c.Close(); return ,$out
}
$st = @{}; foreach ($r in (Q $copy "select DoorProductionStatusID as I, DoorProductionStatusName as N from def_DoorProductionStatus where ProductTypeID = 1")) { $st[[int]$r.I] = "$($r.N)" }
$pending = ($st.GetEnumerator() | Where-Object { $_.Value -eq "Order Pending" }).Key
$cut = ($st.GetEnumerator() | Where-Object { $_.Value -eq "Cut" }).Key
$line = Q $copy "select top 1 d.DoorOrderID as L, d.OrderID as O, (select count(*) from DoorOrderPanels p where p.DoorOrderID = d.DoorOrderID) as N from DoorOrders d where d.DoorProductionStatusID = $pending and exists (select 1 from DoorOrderPanels p where p.DoorOrderID = d.DoorOrderID) order by d.DoorOrderID desc"
if (-not $line) { throw "No door line at Order Pending on the copy" }
$lid = [int]$line[0].L; $n = [int]$line[0].N
"Test door line $lid (order $($line[0].O), $n doors), now: $($st[$pending])"

$scans = Join-Path $TestDir "scans.json"
Set-Content -LiteralPath $scans -Value ('[{"id":-1,"kind":"door","state":"new","line":' + $lid + ',"line_cut":' + $n + ',"line_panels":' + $n + '}]')
& $sync -TestDatabase $copy -ScanFile $scans -WorkDir $TestDir
$now = [int](Q $copy "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid")[0].S
"After the scan, the copy shows: $($st[$now])  -> $(if ($now -eq $cut) { 'PASS' } else { 'FAIL' })"

Set-Content -LiteralPath $scans -Value ('[{"id":-2,"kind":"door","state":"undo","line":' + $lid + ',"line_old_status":' + $pending + '}]')
& $sync -TestDatabase $copy -ScanFile $scans -WorkDir $TestDir
$now = [int](Q $copy "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid")[0].S
"After taking it back, the copy shows: $($st[$now])  -> $(if ($now -eq $pending) { 'PASS' } else { 'FAIL' })"

# 3. the program is killed in the middle of a write: Access must be untouched
Set-Content -LiteralPath $scans -Value ('[{"id":-3,"kind":"door","state":"new","line":' + $lid + ',"line_cut":' + $n + ',"line_panels":' + $n + '}]')
$ps = Start-Process -FilePath "powershell.exe" -PassThru -WindowStyle Hidden -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$sync`"", "-TestDatabase", "`"$copy`"", "-ScanFile", "`"$scans`"", "-WorkDir", "`"$TestDir`"", "-TestPauseSeconds", "60")
Start-Sleep -Seconds 25
Stop-Process -Id $ps.Id -Force
"Killed the program in the middle of its write (process $($ps.Id))."
Start-Sleep -Seconds 3
$now = [int](Q $copy "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid")[0].S
"After the kill, the copy shows: $($st[$now])  -> $(if ($now -eq $pending) { 'PASS (nothing half written)' } else { 'FAIL' })"
$cnt = (Q $copy "select count(*) as N from DoorOrders")[0].N
"The copy still opens and reads cleanly: $cnt door lines  -> PASS"

$live = [int](Q $Live "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid")[0].S
"Live Access still shows: $($st[$live])  -> $(if ($live -eq $pending) { 'PASS (live untouched)' } else { 'CHANGED?' })"
"Write log on the copy:"; Get-Content (Join-Path $TestDir "access-writes.csv")
"Backups made of the copy:"; Get-ChildItem (Join-Path $TestDir "backups") | ForEach-Object { "  $($_.Name)" }
Remove-Item -LiteralPath $TestDir -Recurse -Force
"Test folder removed."
