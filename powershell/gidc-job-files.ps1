# =====================================================================
#  GIDC  ·  Job PDFs into the customer folders   (25 Dec 2026)
#
#  Andrew, 25 Dec 2026: the Initial Measurement and every estimate go into
#  the customer's Quotation folder; the signed contract, change orders, the
#  Final Measurement Report and signed closet designs go into the Sold
#  Orders folder. Only the newest copy stays in the main folder: the older
#  one moves into that folder's Archive. Jobs not linked to Access go into
#  Customer Quotations\<year>\<M Month>\Not Linked (month of the job date).
#
#  The apps make the PDFs and keep them in Supabase (sql/job-files.sql).
#  This asks the job-files edge function every $ReadSeconds for what is
#  waiting, finds the folder the way the office names them (the same rule
#  as the PRLD robot's Find-OrderFolder), saves the file, moves the older
#  copy to Archive and reports back.
#
#  Access is opened READ ONLY (Mode=Read) and never written. Nothing on
#  disk is ever deleted, and only files this program filed are ever moved.
#
#  Try it without saving anything:  .\gidc-job-files.ps1 -WhatIf -Once
#  (prints where each file would go; customer names stay out of the log).
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database   = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $Url        = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon       = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key        = $env:GIDC_KPI_KEY,
  [string] $QuotesRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Quotations",
  [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders",
  [string] $LogDir     = "C:\GIDC\logs",
  [int] $ReadSeconds   = 60,
  [int] $Batch         = 20,
  [switch] $Once
)
$ErrorActionPreference = "Stop"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("customer folders", "save")
if (-not $Key) { $Key = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine") }
$en = [Globalization.CultureInfo]::GetCultureInfo('en-US')

function Log($m) {
  Write-Host $m
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "job-files-detail.log"   # job-files.log is GIDC live's own
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Move-Item -LiteralPath $f -Destination ($f + '.old') -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Txt($v) { if (Blank $v) { return '' } else { return "$v".Trim() } }
function Norm([string] $s) { return (($s -replace '\s+', ' ').Trim()).ToLowerInvariant() }
function Safe([string] $s) { return (($s -replace '[\\/:*?"<>|]', ' ') -replace '\s+', ' ').Trim().TrimEnd('.') }

function Call-Api([hashtable] $body) {
  $h = @{ apikey = $Anon; Authorization = 'Bearer ' + $Anon; 'x-gidc-key' = $Key }
  $json = $body | ConvertTo-Json -Depth 6 -Compress
  return Invoke-RestMethod -Method POST -Uri ($Url + '/functions/v1/job-files') -Headers $h `
    -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 120
}

# ---- Access, read only ------------------------------------------------------
function Get-Estimate([int] $estimateId) {
  if (-not (Test-Path -LiteralPath $Database)) { throw "Cannot see the Access database at $Database" }
  $cn = New-Object -ComObject ADODB.Connection
  $opened = $false
  foreach ($ver in '16.0', '12.0') {
    try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
  }
  if (-not $opened) { throw "Could not open the Access database read only" }
  try {
    $rs = $cn.Execute("select o.OrderNo as qOrderNo, o.SalesDate as qSalesDate, e.* from Estimates as e left join Orders as o on o.OrderID = e.OrderID where e.EstimateID = $estimateId")
    if ($rs.EOF) { $rs.Close(); return $null }
    $f = @{}
    foreach ($fld in $rs.Fields) { $f[$fld.Name] = $fld.Value }
    $rs.Close()
  } finally { $cn.Close() }
  $pick = { param($names) foreach ($n in $names) { if ($f.ContainsKey($n) -and -not (Blank $f[$n])) { return (Txt $f[$n]) } }; return '' }
  $created = $null
  foreach ($n in 'DateTimeCreated', 'EstimateDate', 'DateCreated') { if ($f.ContainsKey($n) -and -not (Blank $f[$n])) { $created = [datetime]$f[$n]; break } }
  return [pscustomobject]@{
    EstimateID = $estimateId
    OrderNo    = (Txt $f['qOrderNo'])
    SalesDate  = $(if (Blank $f['qSalesDate']) { $null } else { [datetime]$f['qSalesDate'] })
    Created    = $created
    LastName   = (& $pick @('e.LastName', 'LastName'))
    FirstName  = (& $pick @('e.FirstName', 'FirstName'))
    Address    = (& $pick @('Address1', 'Address', 'StreetAddress', 'Street'))
    City       = (& $pick @('City', 'Town'))
    Province   = (& $pick @('Province', 'State', 'Prov'))
    Postal     = (& $pick @('PostalCode', 'Postal', 'ZipCode', 'Zip'))
  }
}

# ---- the folders ------------------------------------------------------------
# Customer Quotations\2026\12 December\  and  Customer Orders\2026\12 December\
# both hold "Lastname, First - 12 Main St, Cambridge, ON N1R 1A1". The office
# makes them by hand, so they are found by "Lastname, First": in the month
# first, then the months either side. One match is used; none: one is made
# in the month; more than one: stop and say so.
function Get-MonthFolder([string] $root, [datetime] $d) {
  return Join-Path (Join-Path $root $d.Year) ('{0} {1}' -f $d.Month, $d.ToString('MMMM', $en))
}
function Find-CustomerFolder([string] $root, $acc, [datetime] $when) {
  if (-not $acc.LastName) { throw "Access estimate $($acc.EstimateID) has no last name" }
  $key = Norm ('{0}, {1}' -f $acc.LastName, $acc.FirstName)
  $match = {
    param($dir)
    if (-not (Test-Path -LiteralPath $dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object {
      $n = Norm $_.Name
      $n -eq $key -or $n.StartsWith($key + ' -') -or $n.StartsWith($key + ' ')
    })
  }
  $home_ = Get-MonthFolder $root $when
  $hits = & $match $home_
  if ($hits.Count -eq 0) {
    $near = @()
    foreach ($m in -1, 1, -2, 2) { $near += & $match (Get-MonthFolder $root $when.AddMonths($m)) }
    $hits = @($near)
  }
  if ($hits.Count -gt 1) {
    throw ("More than one folder fits '{0}, {1}': {2}. Rename or merge them so there is one." -f $acc.LastName, $acc.FirstName, (($hits | ForEach-Object { $_.FullName }) -join ' | '))
  }
  if ($hits.Count -eq 1) { return $hits[0].FullName }
  $tail = (@($acc.Address, $acc.City) | Where-Object { $_ }) -join ', '
  if ($acc.Province) { $tail = ($tail + ', ' + $acc.Province).Trim(', ') }
  if ($acc.Postal) { $tail = ($tail + ' ' + $acc.Postal).Trim() }
  $name = '{0}, {1}' -f $acc.LastName, $acc.FirstName
  if ($tail) { $name += ' - ' + $tail }
  return (Join-Path $home_ (Safe $name))
}

function Get-JobDate($job, $fallback) {
  foreach ($v in @($job.date, $fallback)) {
    if (-not (Blank $v)) { try { return [datetime]::Parse("$v", [Globalization.CultureInfo]::InvariantCulture) } catch { } }
  }
  return (Get-Date)
}

# where one file goes: folder, and the start of its name
function Get-Target($f) {
  $job = $f.job
  if (-not $job) { throw "The job is gone from the Quotation Utility" }
  $acc = $null
  if (-not (Blank $job.estimate_id)) { $acc = Get-Estimate ([int]$job.estimate_id) }
  if (-not $acc) {
    # Andrew 25 Dec: not linked = one "Not Linked" folder in the month of the job date
    $d = Get-JobDate $job $f.doc_at
    $who = Safe ((@($job.customer, $job.address) | Where-Object { -not (Blank $_) }) -join ' ')
    if (-not $who) { $who = 'No Name ' + $f.job_id.Substring(0, [Math]::Min(6, $f.job_id.Length)) }
    return [pscustomobject]@{ Folder = (Join-Path (Get-MonthFolder $QuotesRoot $d) 'Not Linked'); Prefix = $who; Linked = $false }
  }
  if ((Blank $acc.LastName) -and -not (Blank $job.customer)) {
    # Access has no last name (estimate 10985, 25 Dec): the name on the job instead, "First Last"
    $parts = @(([string]$job.customer).Trim() -split '\s+')
    $acc.LastName = $parts[-1]
    if ((Blank $acc.FirstName) -and $parts.Count -gt 1) { $acc.FirstName = ($parts[0..($parts.Count - 2)] -join ' ') }
  }
  if ($f.folder -eq 'order') {
    if (-not $acc.SalesDate) { throw "Waiting: Access does not show estimate $($acc.EstimateID) as sold yet, so it has no Sold Orders folder" }
    $no = if ($acc.OrderNo) { $acc.OrderNo } else { [string]$acc.EstimateID }
    return [pscustomobject]@{ Folder = (Find-CustomerFolder $OrdersRoot $acc $acc.SalesDate); Prefix = (Safe ('{0} {1}' -f $no, $acc.LastName)); Linked = $true }
  }
  $when = if ($acc.Created) { $acc.Created } else { Get-JobDate $job $f.doc_at }
  return [pscustomobject]@{ Folder = (Find-CustomerFolder $QuotesRoot $acc $when); Prefix = (Safe ('{0} {1}' -f $acc.EstimateID, $acc.LastName)); Linked = $true }
}

function Same-Bytes([string] $path, [byte[]] $bytes) {
  if (-not (Test-Path -LiteralPath $path)) { return $false }
  $old = [IO.File]::ReadAllBytes($path)
  if ($old.Length -ne $bytes.Length) { return $false }
  for ($i = 0; $i -lt $old.Length; $i++) { if ($old[$i] -ne $bytes[$i]) { return $false } }
  return $true
}
function Free-Name([string] $folder, [string] $base) {
  $p = Join-Path $folder ($base + '.pdf')
  $n = 2
  while (Test-Path -LiteralPath $p) { $p = Join-Path $folder ('{0} ({1}).pdf' -f $base, $n); $n++ }
  return $p
}

# the older copy goes into the Archive folder beside it, with when it was replaced
function Move-ToArchive([string] $path, [string] $why) {
  if (-not (Test-Path -LiteralPath $path)) { return $null }     # moved or renamed by the office: leave it
  $dir = Split-Path -Parent $path
  if ((Split-Path -Leaf $dir) -eq 'Archive') { return $path }  # already there
  $arch = Join-Path $dir 'Archive'
  if (-not (Test-Path -LiteralPath $arch)) { New-Item -ItemType Directory -Path $arch -Force | Out-Null }
  $base = [IO.Path]::GetFileNameWithoutExtension($path)
  $stamp = (Get-Date).ToString('d MMM yyyy h.mm tt', $en)
  $to = Free-Name $arch (Safe ('{0} ({1} {2})' -f $base, $why, $stamp))
  Move-Item -LiteralPath $path -Destination $to
  return $to
}

function File-One($f) {
  if (-not $f.url) { throw $f.link_error }
  $t = Get-Target $f
  $base = Safe ('{0} {1}' -f $t.Prefix, $f.title)
  $want = Join-Path $t.Folder ($base + '.pdf')
  if ($dry) {
    Log ("TRY {0} ({1}) -> {2}folder, {3} older copies to Archive" -f $f.title, $f.kind, $(if ($t.Linked) { "customer's $($f.folder) " } else { 'Not Linked ' }), @($f.replaces).Count)
    return
  }
  $tmp = [IO.Path]::GetTempFileName()
  try {
    Invoke-WebRequest -Uri $f.url -OutFile $tmp -UseBasicParsing -TimeoutSec 120 | Out-Null
    $bytes = [IO.File]::ReadAllBytes($tmp)
  } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
  if ($bytes.Length -lt 5 -or [Text.Encoding]::ASCII.GetString($bytes, 0, 4) -ne '%PDF') { throw "The stored file is not a PDF" }
  if (-not (Test-Path -LiteralPath $t.Folder)) { New-Item -ItemType Directory -Path $t.Folder -Force | Out-Null; Log "Made a new customer folder for it" }

  # the copies this one replaces go to Archive first (only ones this program filed)
  $archived = @()
  $why = if ($f.grp -eq 'contract' -and $f.title -match '^Change Order') { 'Replaced By ' + $f.title } else { 'Replaced' }
  foreach ($r in @($f.replaces)) {
    if (-not $r -or (Blank $r.path)) { continue }
    if ($r.path -eq $want -and (Same-Bytes $want $bytes)) { continue }
    $moved = Move-ToArchive ([string]$r.path) $why
    if ($moved) { $archived += @{ id = $r.id; path = $moved } }
  }
  $path = $want
  if (Test-Path -LiteralPath $want) {
    if (Same-Bytes $want $bytes) { $path = $want }               # already there, the same file
    else { $path = Free-Name $t.Folder $base }                   # a file of the office's with that name stays
  }
  if (-not (Test-Path -LiteralPath $path)) {
    $part = $path + '.part'
    [IO.File]::WriteAllBytes($part, $bytes)
    Move-Item -LiteralPath $part -Destination $path
  }
  [void](Call-Api @{ action = 'done'; id = $f.id; filed_path = $path; archived = @($archived) })
  Log ("Filed {0} ({1}, {2} folder{3})" -f $f.title, $f.kind, $(if ($t.Linked) { $f.folder } else { 'Not Linked' }), $(if ($archived.Count) { ", $($archived.Count) older to Archive" } else { '' }))
}

if (-not $Key) { throw 'No GIDC_KPI_KEY on this machine' }
Log ("Job PDFs program started{0}" -f $(if ($dry) { ' (TRY, nothing saved)' } else { '' }))
while ($true) {
  try {
    $res = Call-Api @{ action = 'pending'; limit = $Batch }
    foreach ($f in @($res.files)) {
      if (-not $f) { continue }
      try { File-One $f }
      catch {
        $msg = $_.Exception.Message
        Log ("Not filed yet: {0} ({1}): {2}" -f $f.title, $f.kind, ($msg -replace [regex]::Escape([string]$f.job.customer), '<customer>'))
        if (-not $dry) { try { [void](Call-Api @{ action = 'failed'; id = $f.id; error = $msg }) } catch { } }
      }
    }
  } catch { Log ("Could not reach job-files: " + $_.Exception.Message) }
  if ($Once) { break }
  Start-Sleep -Seconds $ReadSeconds
}
