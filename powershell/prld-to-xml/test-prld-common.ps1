# READ ONLY. Safe to run twice. Changes nothing (no folder, no file, no portal).
# Tests the PRLD robot's non clicking parts on the real server data:
#  1. every .prld in the 2026 order folders is read, and its project name
#     and openings are compared to the .xml Factory Door Pro saved beside it
#  2. for order folders of the last two months, the customer is looked up
#     in Access by the folder's "Lastname, First", and the robot's folder
#     finder must land back on that same folder
param(
  [string] $Root = 'D:\ServerFolders\Customer Quotations and Designs\Customer Orders',
  [string] $Database = '\\SVR-GDDC\GIDC Database\Grinyer_be.accdb'
)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'gidc-prld-common.ps1')
$pass = 0; $fail = 0
function Check-It($ok, $msg) { if ($ok) { $script:pass++; Write-Host "PASS $msg" } else { $script:fail++; Write-Host "FAIL $msg" } }

Write-Host '== 1. PRLD files against their XML'
foreach ($f in Get-ChildItem (Join-Path $Root '2026') -Recurse -Filter *.prld -ErrorAction SilentlyContinue) {
  try {
    $p = Read-Prld ([IO.File]::ReadAllBytes($f.FullName))
    $xmlF = Join-Path $f.DirectoryName ($f.BaseName + '.xml')
    if (Test-Path -LiteralPath $xmlF) {
      try { $n = Test-FdpXml $xmlF $p; Check-It $true ("{0}: '{1}' {2} openings match its XML" -f $f.Name, $p.Project, $n) }
      catch { Check-It $false ("{0}: '{1}' [{2}] vs XML: {3}" -f $f.Name, $p.Project, ($p.Openings -join ' '), $_.Exception.Message) }
    } else { Write-Host ("INFO {0}: '{1}' openings {2} (no XML beside it)" -f $f.Name, $p.Project, ($p.Openings -join ' ')) }
  } catch { Check-It $false ("{0}: {1}" -f $f.FullName, $_.Exception.Message) }
}

Write-Host '== 2. Access lookup and folder finder'
$cn = Open-Access $Database
$months = @((Get-Date), (Get-Date).AddMonths(-1))
foreach ($m in $months) {
  $dir = Get-MonthFolder $Root $m
  foreach ($d in Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Select-Object -First 40) {
    $front = ($d.Name -split ' - ', 2)[0]
    $parts = $front -split ',', 2
    if ($parts.Count -lt 2) { Write-Host "SKIP $($d.Name) (no 'Last, First')"; continue }
    $last = $parts[0].Trim(); $first = $parts[1].Trim()
    $sql = "select top 3 o.OrderID from Estimates as e inner join Orders as o on o.OrderID = e.OrderID where e.LastName = '" + ($last -replace "'", "''") + "' and e.FirstName = '" + ($first -replace "'", "''") + "' order by o.SalesDate desc"
    try { $rs = $cn.Execute($sql) } catch { Check-It $false "$($d.Name): Access query failed $($_.Exception.Message)"; continue }
    if ($rs.EOF) { Write-Host "SKIP $($d.Name) (no Access order for '$last, $first')"; $rs.Close(); continue }
    $id = $rs.Fields.Item(0).Value; $rs.Close()
    try {
      $acc = Get-AccessOrder $Database $id
      $got = Find-OrderFolder $Root $acc -NoCreate
      Check-It ($got.Path -eq $d.FullName -and -not $got.Made) ("{0} -> order {1} sold {2:yyyy-MM-dd} -> {3}{4}" -f $d.Name, $id, $acc.SalesDate, $got.Path.Substring($Root.Length), $(if ($got.Made) { ' (WOULD MAKE NEW)' } else { '' }))
    } catch { Check-It $false ("{0} -> order {1}: {2}" -f $d.Name, $id, $_.Exception.Message) }
  }
}
$cn.Close()
Write-Host ''
Write-Host "Passed $pass, failed $fail. Nothing was changed."
Write-Host ("GIDC_KPI_KEY on this machine: " + $(if ([Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine')) { 'yes (machine)' } elseif ($env:GIDC_KPI_KEY) { 'yes (this account only)' } else { 'no' }))
