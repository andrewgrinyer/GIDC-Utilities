# =====================================================================
#  GIDC  ·  One time fix, LIVE Access: Doors panel "Ordered" back to No
#  (Andrew 20 Dec 2026: CIN Blaske, job 5308, came in from Accept the Order
#  with Ordered = Yes because the writer copied the office's last estimate).
#  Values: 1 Yes, 2 No, 3 N/A. Changes ONLY the Ordered row of the given
#  jobs, only while it still says Yes. Local disk, one transaction, backup
#  of Grinyer_be.accdb first, read back after. -WhatIf shows, changes nothing.
# =====================================================================
param([int[]] $OrderNos = @(5308), [switch] $WhatIf)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "gidc-access-write.ps1") -NoRun
if ($TestDatabase) { throw "Live fix only." }
$ids = New-Object System.Collections.Generic.List[int]
$cn = Open-Db $WriteDatabase
try {
  foreach ($no in $OrderNos) {
    foreach ($r in (Rows $cn ("select d.ProductSelectedDetailID as I, d.ProductTypeDetailValue_Checkbox as V from (ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) " +
                              "inner join Orders o on o.EstimateID = p.EstimateID where o.OrderNo = $no and p.ProductTypeID = 1 and d.ProductTypeDetailID = 2")).ToArray()) {
      "job $no : Ordered row $($r['I']) now $($r['V'])"
      if ([int]$r["V"] -eq 1) { $ids.Add([int]$r["I"]) }
    }
  }
} finally { $cn.Close() }
if (-not $ids.Count) { "Nothing to change."; return }
if ($WhatIf) { "WhatIf: would set $($ids.Count) row(s) to 2 (No)."; return }
$b = Backup "ordered-fix"
"Backup: $b"
$cn = Open-Db $WriteDatabase -Write
try {
  $cn.BeginTrans() | Out-Null
  try {
    foreach ($i in $ids) { [void]$cn.Execute("update ProductsSelectedDetails set ProductTypeDetailValue_Checkbox = 2 where ProductSelectedDetailID = $i and ProductTypeDetailID = 2 and ProductTypeDetailValue_Checkbox = 1") }
    $cn.CommitTrans() | Out-Null
  } catch { $cn.RollbackTrans() | Out-Null; throw }
} finally { $cn.Close() }
$cn = Open-Db $WriteDatabase
try { foreach ($i in $ids) { "row $i now " + (One $cn "select ProductTypeDetailValue_Checkbox as V from ProductsSelectedDetails where ProductSelectedDetailID = $i")["V"] } } finally { $cn.Close() }
