# =====================================================================
#  GIDC · Prove the Finishing and Packing status writes on a COPY of Access
#  (19 Dec 2026). Never writes the live database. Copies Grinyer_be.accdb to
#  C:\GIDC\cutting\status-test, takes one real door line, puts it at Cut on
#  the copy, then walks it through what the screens would send, checking
#  Access after every step; kills the program mid write; checks live is
#  untouched; deletes the copy.
# =====================================================================
param(
  [string] $LiveDb = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",
  [string] $TestDir = "C:\GIDC\cutting\status-test"
)
$ErrorActionPreference = "Stop"
trap { "FAILED: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"; if (Test-Path -LiteralPath $TestDir) { Remove-Item -LiteralPath $TestDir -Recurse -Force -ErrorAction SilentlyContinue }; exit 1 }
$sync = Join-Path $PSScriptRoot "gidc-cutting-sync.ps1"
New-Item -ItemType Directory -Path $TestDir -Force | Out-Null
$copy = Join-Path $TestDir "Grinyer_be-copy.accdb"
Copy-Item -LiteralPath $LiveDb -Destination $copy -Force
"Copied live Access to $copy"
function Q($path, $sql) {
  $c = New-Object -ComObject ADODB.Connection
  $c.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$path;Mode=Read;")
  $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $c, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }
  $rs.Close(); $c.Close(); return ,$out
}
function SetOnCopy($sql) { $c = New-Object -ComObject ADODB.Connection; $c.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$copy;"); [void]$c.Execute($sql); $c.Close() }
$st = @{}; $id = @{}
foreach ($r in (Q $copy "select DoorProductionStatusID as I, DoorProductionStatusName as N from def_DoorProductionStatus where ProductTypeID = 1")) { $st[[int]$r.I] = "$($r.N)"; $id["$($r.N)"] = [int]$r.I }
$line = Q $copy "select top 1 d.DoorOrderID as L, d.OrderID as O, d.DoorProductionStatusID as S from DoorOrders d where d.DoorProductionStatusID = $($id['Order Pending']) and exists (select 1 from DoorOrderPanels p where p.DoorOrderID = d.DoorOrderID) order by d.DoorOrderID desc"
$lid = [int]$line[0].L; $oid = [int]$line[0].O; $liveBefore = [int]$line[0].S
SetOnCopy "update DoorOrders set DoorProductionStatusID = $($id['Cut']) where DoorOrderID = $lid"
"Test door line $lid (order $oid), set to Cut on the copy"
$file = Join-Path $TestDir "status.json"
function Step($label, $target, $last, $old, $expect, $source = "finishing", $pause = 0) {
  $o = [ordered]@{ order_id = $oid; line = $lid; target = $target; source = $source; marks = @(); last_written = $last; old_status = $old }
  Set-Content -LiteralPath $file -Value (ConvertTo-Json -InputObject @($o) -Depth 4)
  if ($pause) {
    $ps = Start-Process -FilePath "powershell.exe" -PassThru -WindowStyle Hidden -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$sync`"", "-TestDatabase", "`"$copy`"", "-StatusFile", "`"$file`"", "-WorkDir", "`"$TestDir`"", "-LogDir", "`"$TestDir`"", "-TestPauseSeconds", "60")
    Start-Sleep -Seconds 25; Stop-Process -Id $ps.Id -Force; Start-Sleep -Seconds 3
  } else {
    & $sync -TestDatabase $copy -StatusFile $file -WorkDir $TestDir -LogDir $TestDir
  }
  $now = [int](Q $copy "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid")[0].S
  "{0}: copy shows {1}  -> {2}" -f $label, $st[$now], $(if ($now -eq $id[$expect]) { "PASS" } else { "FAIL (wanted $expect)" })
}
Step "1 every door sanded"          "Initial Sanded" $null $null "Initial Sanded"
Step "2 every door primed"          "Primed" $id["Initial Sanded"] $id["Cut"] "Primed"
Step "3 painted"                    "Painted" $id["Primed"] $id["Cut"] "Painted"
Step "4 QC hold on one door"        "Quality Hold" $id["Painted"] $id["Cut"] "Quality Hold"
Step "5 hold taken back (Undo)"     "Painted" $id["Quality Hold"] $id["Cut"] "Painted"
Step "6 killed in the middle"       "Final QC Completed" $id["Painted"] $id["Cut"] "Painted" "finishing" 1
Step "7 QC passed"                  "Final QC Completed" $id["Painted"] $id["Cut"] "Final QC Completed"
Step "8 pallet packed"              "Ready for Install" $id["Final QC Completed"] $id["Cut"] "Ready for Install" "packing"
SetOnCopy "update DoorOrders set DoorProductionStatusID = $($id['Hardware Installed']) where DoorOrderID = $lid"
Step "9 office moved it by hand, an old Primed comes in" "Primed" $id["Ready for Install"] $id["Cut"] "Hardware Installed"
SetOnCopy "update DoorOrders set DoorProductionStatusID = $($id['Primed']) where DoorOrderID = $lid"
Step "10 every mark taken back"     $null $id["Primed"] $id["Cut"] "Cut"
$cnt = (Q $copy "select count(*) as N from DoorOrders")[0].N
"The copy opens and reads cleanly: $cnt door lines  -> PASS"
$live = [int](Q $LiveDb "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $lid")[0].S
"Live Access still shows: $($st[$live])  -> $(if ($live -eq $liveBefore) { 'PASS (live untouched)' } else { 'CHANGED?' })"
"Write log on the copy:"; Get-Content (Join-Path $TestDir "access-writes.csv")
"Backup timing:"; Get-Content (Join-Path $TestDir "cutting-sync.log") | Where-Object { $_ -like "*backup copy*" }
Remove-Item -LiteralPath $TestDir -Recurse -Force
"Test folder removed."
