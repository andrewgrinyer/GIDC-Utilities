# =====================================================================
#  GIDC  ·  QuickBooks invoice PDFs into the customer's order folder
#           (Andrew 24 Dec 2026)
#
#  Andrew: "build the auto invoice saving into the qb now. Need a naming
#  process so you can find that invoice when you need it in the installer
#  app."
#
#  Every run (GIDC live, every 10 minutes):
#   1. Asks the qbocallback edge function (action pdf_sync, GIDC_KPI_KEY) to
#      read QuickBooks for GIDC invoices that are new or changed since last
#      time (and, early on the install morning, that day's installs). The
#      function matches each to its Access order, keeps the PDF in Supabase
#      and hands back the ones still to file, each with a short download link.
#   2. Puts each PDF in the order folder
#        D:\...\Customer Orders\<year>\<month number> <Month>\<Lastname, First ...>\
#      named "Invoice <QuickBooks number> - <Access order number> <Last>.pdf".
#      The folder is found the same way the Cutting and PRLD programs find it
#      (the sale month, then the months either side). A folder is never made:
#      no folder, or two that fit, is reported and nothing is written.
#      The same name is written over when the invoice changes.
#   3. Tells the function what was filed (action pdf_filed).
#
#  Never touches Access. Only ever writes "Invoice ... .pdf" files.
#  See what it would do without writing:  .\gidc-invoice-files.ps1 -WhatIf
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders",
  [string] $LogDir = "C:\GIDC\logs"
)
$ErrorActionPreference = "Stop"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("order folders", "write invoice PDFs")
if (-not $Key) { $Key = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine") }
if (-not $Key) { throw "No GIDC_KPI_KEY on this machine." }

function Log($m) {
  Write-Host $m
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "invoice-files.log"
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Fn($body) {
  $h = @{ apikey = $Anon; Authorization = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/qbocallback" -Headers $h -ContentType "application/json" `
    -Body ($body | ConvertTo-Json -Depth 6 -Compress) -TimeoutSec 280
}

# the same search as gidc-cutting-sync.ps1 Find-Folder: "Lastname, First" in
# the sale month, then the months either side; two that fit = none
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
    if ($hits.Count -gt 1) { return "TWO" }
  }
  return $null
}

$r = Fn @{ action = "pdf_sync" }
$saved = @($r.saved).Count; $failed = @($r.failed)
if ($saved -or $failed.Count) { Log ("QuickBooks: {0} invoice(s) saved, {1} failed {2}" -f $saved, $failed.Count, (($failed | ForEach-Object { "$($_.doc) $($_.why)" }) -join '; ')) }
$results = New-Object System.Collections.ArrayList
foreach ($t in @($r.to_file)) {
  if (-not $t -or -not $t.qbo_id) { continue }
  $tmp = $null
  $folder = Find-Folder $t.last_name $t.first_name $t.sold_on
  if (-not $folder -or $folder -eq "TWO") {
    $why = if ($folder -eq "TWO") { "two order folders fit $($t.last_name), $($t.first_name)" } else { "no order folder for $($t.last_name), $($t.first_name) near $($t.sold_on)" }
    Log "  $($t.file_name): $why"
    [void]$results.Add(@{ qbo_id = $t.qbo_id; problem = $why }); continue
  }
  $name = [string]$t.file_name
  if ($name -notmatch '^Invoice [^\\/:*?"<>|]+\.pdf$' -or -not $t.url) { [void]$results.Add(@{ qbo_id = $t.qbo_id; problem = "bad file name or link" }); continue }
  $dest = Join-Path $folder $name
  if ($dry) { Log "  would write $dest"; continue }
  try {
    $tmp = Join-Path $env:TEMP ("gidc-invoice-" + [guid]::NewGuid().ToString("N") + ".pdf")
    Invoke-WebRequest -Uri $t.url -OutFile $tmp -UseBasicParsing -TimeoutSec 120
    $head = [IO.File]::ReadAllBytes($tmp) | Select-Object -First 4
    if (($head -join ',') -ne '37,80,68,70') { throw "the download is not a PDF" }   # %PDF
    Move-Item -LiteralPath $tmp -Destination $dest -Force
    Log "  filed $dest"
    [void]$results.Add(@{ qbo_id = $t.qbo_id; folder_path = $folder })
  } catch {
    if ($tmp -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    Log "  $name not filed: $($_.Exception.Message)"
    [void]$results.Add(@{ qbo_id = $t.qbo_id; problem = "not written: $($_.Exception.Message)" })
  }
}
if ($results.Count -and -not $dry) { $null = Fn @{ action = "pdf_filed"; results = @($results) } }
