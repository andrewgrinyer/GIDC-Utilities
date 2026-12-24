# =====================================================================
#  GIDC PRLD robot  (Andrew, 16 Dec 2026)
#
#  Runs on SVR-GDDC inside the signed in GIDC Robot desktop, started at
#  sign in by the task "GIDC PRLD robot". Every minute it asks the portal
#  (edge function prld-robot) what needs doing:
#
#   Stage 1, Grinyer orders: a PRLD sent from Final Measure.
#     1. finds the order in Access (OrderID on the portal order): sale date,
#        last name, first name
#     2. finds the customer's folder: Customer Orders\<year>\<M Month>\
#        "Lastname, First - address" (makes it if there is none)
#     3. saves the PRLD there as "<project>.prld"
#     4. Factory Door Pro: Import Project, pick it, Export XML into the folder
#     5. checks the XML (right project, every opening) and sends it to the
#        portal order as its Proliner file
#   Stage 2, any order that reaches Doors Ordered: steps 1 to 4 again, plus
#     Export PDF (all openings) into the folder, and the XML saved there,
#     ready for the cut files. Nothing is attached to the order.
#
#  A failure is reported to the portal (Final Measure shows it), retried up
#  to 3 times on the next minutes, then Andrew gets one email.
#
#  MODES
#    .\gidc-prld-robot.ps1 -Preview   what it would do, touches nothing:
#                                     no folder, no file, no Factory Door Pro,
#                                     nothing sent to the portal
#    .\gidc-prld-robot.ps1 -Once      one pass, then stop
#    .\gidc-prld-robot.ps1 -Teach     with somebody watching: takes the
#                                     pictures of Factory Door Pro the robot
#                                     finds its buttons with
#    .\gidc-prld-robot.ps1            the loop (what the task runs)
#
#  SETTINGS  C:\GIDC\prld-robot\settings.json (made on first run)
#    From         first day a PRLD counts (older uploads are left alone)
#    OrdersRoot   D:\ServerFolders\Customer Quotations and Designs\Customer Orders
#    Database     \\SVR-GDDC\GIDC Database\Grinyer_be.accdb
#    FdpExe       C:\Program Files\Prodim\Prodim Factory Door Pro\Prodim Factory Door Pro.exe
#  The key is GIDC_KPI_KEY, the one every server job already uses.
#  To pause it: make the file C:\GIDC\prld-robot\PAUSE (any content).
# =====================================================================
[CmdletBinding()]
param(
  [switch] $Preview,
  [switch] $Once,
  [switch] $Teach,
  [string] $RobotDir = 'C:\GIDC\prld-robot',
  [string] $From = ''          # Preview only: look further back than settings From
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'gidc-prld-common.ps1')
. (Join-Path $PSScriptRoot 'gidc-fdp-driver.ps1')

$script:RobotDir = $RobotDir
$script:ButtonDir = Join-Path $RobotDir 'buttons'
if (-not (Test-Path -LiteralPath $script:ButtonDir)) { $script:ButtonDir = Join-Path $PSScriptRoot 'buttons' }
New-Item -ItemType Directory -Force -Path $RobotDir | Out-Null
$script:LogDir = 'C:\GIDC\logs\prld-robot'
try { New-Item -ItemType Directory -Force -Path $script:LogDir, 'C:\GIDC\status' -ErrorAction Stop | Out-Null; [IO.File]::AppendAllText((Join-Path $script:LogDir 'write-test.txt'), '') }
catch { $script:LogDir = Join-Path $RobotDir 'logs'; New-Item -ItemType Directory -Force -Path $script:LogDir | Out-Null }
$script:LogFile = Join-Path $script:LogDir ((Get-Date).ToString('yyyy-MM-dd') + '.log')

# ---- settings ------------------------------------------------------------
$setFile = Join-Path $RobotDir 'settings.json'
if (-not (Test-Path -LiteralPath $setFile)) {
  [ordered]@{
    From       = (Get-Date).ToString('yyyy-MM-dd')
    OrdersRoot = 'D:\ServerFolders\Customer Quotations and Designs\Customer Orders'
    Database   = '\\SVR-GDDC\GIDC Database\Grinyer_be.accdb'
    FdpExe     = 'C:\Program Files\Prodim\Prodim Factory Door Pro\Prodim Factory Door Pro.exe'
    Url        = 'https://baakegbtuygtldksmant.supabase.co'
    Anon       = 'sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj'
    Seconds    = 60
    MatchLimit = 14
    RowGap     = 16
  } | ConvertTo-Json | Set-Content -LiteralPath $setFile -Encoding UTF8
}
$cfg = Get-Content -LiteralPath $setFile -Raw | ConvertFrom-Json
$key = $env:GIDC_KPI_KEY
if (-not $key) { $key = [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine') }
$cfg | Add-Member -NotePropertyName Key -NotePropertyValue $key -Force
if ($From) {
  if (-not $Preview) { throw '-From is for -Preview only; the robot itself uses From in settings.json' }
  $cfg.From = $From
}
$script:MatchLimit = [double]$cfg.MatchLimit
$script:RowGap = if ($cfg.PSObject.Properties['RowGap']) { [int]$cfg.RowGap } else { 16 }

function Set-Status([string] $text) {
  if ($Preview) { return }
  Set-Content -ErrorAction SilentlyContinue -LiteralPath 'C:\GIDC\status\prld-robot.txt' -Value ('{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $text)
}

# ---- teach: the pictures of the buttons ------------------------------------
if ($Teach) {
  $dir = Join-Path $RobotDir 'teach'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $shot = {
    param($name)
    $h = Get-FdpHandle; $b = [GidcFdp]::Capture($h); $f = Join-Path $dir $name; $b.Save($f, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    $r = [GidcFdp]::Rect($h); Write-Host "  saved $f (window $($r -join ','))"
  }
  Write-Host 'Teach mode: changes nothing in any order. Starting Factory Door Pro on this screen.'
  Write-Host 'Factory Door Pro should be OPEN on your own screen first, so its take over popup shows here.'
  $script:TeachDir = $dir
  [void](Start-Fdp $cfg -Teach)
  & $shot '1-project-list.png'
  Read-Host 'Now double click any project in Factory Door Pro so its door list shows, then come back here and press Enter'
  & $shot '2-door-list.png'
  Write-Host ("Screen: " + [System.Windows.Forms.Screen]::PrimaryScreen.Bounds + ", session " + (Get-MySession) + ", user " + $env:USERNAME)
  Stop-Fdp
  Read-Host 'Done. Tell Claude teach mode has run. Press Enter to close'
  exit 0
}

if (-not $cfg.Key -and -not $Preview) { throw 'No GIDC_KPI_KEY on this machine' }
if (-not $cfg.Key) { throw 'No GIDC_KPI_KEY on this machine, even a preview needs it to ask the portal' }

# the robot's own window out of the way, so it never sits over Factory Door Pro
if (-not $Preview) { [GidcFdp]::HideConsole() }

# one robot at a time
# (a Preview touches nothing, so it may run beside the robot, even a paused one)
$mutex = New-Object Threading.Mutex($false, 'Global\GidcPrldRobot')
if (-not $Preview -and -not $mutex.WaitOne(0)) { Write-Host 'Another PRLD robot is already running.'; exit 0 }

# Factory Door Pro, start to finish: import the PRLD, (door PDFs), the XML.
function Invoke-Fdp([string] $prldPath, $prld, [string] $folder, [string] $xmlPath, [bool] $pdfs, [string] $name) {
  if (-not $name) { $name = $prld.Project }   # Factory Door Pro names the project after the PRLD file
  $out = @{ Pdfs = $null; Openings = 0 }
  [void](Start-Fdp $cfg)
  Invoke-FdpImport $prldPath
  # 19 Dec: the XML first, because its Save box proves the right project is
  # picked (the name it suggests); the PDFs then open that same picked row.
  # 19 Dec: right after an import Factory Door Pro scrolls to the project and
  # picks it, so the first try uses that pick (no typing; typing needs the
  # robot's screen in front). The Save box name proves it; then it picks by typing.
  Invoke-FdpExportXml $name $xmlPath
  $out.Openings = Test-FdpXml $xmlPath $prld $name
  Log "XML checked: $($out.Openings) openings, project $name"
  if ($pdfs) {
    $out.Pdfs = Invoke-FdpExportPdfs $name $folder $prld.Openings.Count
    Log "Made $($out.Pdfs) door PDFs"
  }
  Stop-Fdp
  return $out
}
# Andrew 24 Dec 2026: the drafts of an order (the drawings made from the
# Final Measure PRLD) move to the order folder's Archive folder when the
# final drawings are made, and when newer drafts replace them. Moved, never
# deleted. Only the robot's own "<name> GIDCRB DRAFT" folders are touched.
function Move-DraftsToArchive([string] $folder, [string] $why) {
  $drafts = @(Get-ChildItem -LiteralPath $folder -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '* GIDCRB DRAFT' })
  if (-not $drafts.Count) { return }
  $arch = Join-Path $folder 'Archive'
  New-Item -ItemType Directory -Force -Path $arch | Out-Null
  foreach ($d in $drafts) {
    $to = Join-Path $arch ('{0} {1}' -f $d.Name, $d.LastWriteTime.ToString('yyyy-MM-dd HHmm'))
    $n = 2; $base = $to; while (Test-Path -LiteralPath $to) { $to = "$base ($n)"; $n++ }
    Move-Item -LiteralPath $d.FullName -Destination $to
    Log "Drafts moved to the archive ($why): $to"
  }
}
function Add-Picture($res) {
  $shot = $script:LastShot
  if (-not $shot) { $shot = Save-Shot 'failed' }
  if ($shot -and $res.message -notmatch 'Picture:') { $res.message += " (picture on the server: $shot)" }
  # the picture goes with the report, so the email after the last try shows it
  try { if ($shot -and (Get-Item -LiteralPath $shot).Length -lt 3MB) { $res.picture = [Convert]::ToBase64String([IO.File]::ReadAllBytes($shot)) } } catch { }
}

# Andrew 19 Dec: the robot's files are named after the CUSTOMER (the Access
# last name, which is what the dealer typed, with the dealer code taken off
# the front: "CIN Hoskins" -> "Hoskins"), with GIDCRB on the end. The PRLD is
# saved under that name too, so Factory Door Pro's project (named after the
# file) and its PDF folder carry it: "Hoskins GIDCRB.xml", "Hoskins GIDCRB\3.pdf".
# The PDFs keep their opening numbers (the Cutting screen reads "3.pdf").
function Get-OutName([string] $project, $acc) {
  $last = (([string]$acc.LastName) -replace '[\\/:*?"<>|]', ' ').Trim()
  $parts = @($last -split '\s+' | Where-Object { $_ })
  if ($parts.Count -gt 1 -and $parts[0] -cmatch '^[A-Z]{2,5}$') { $parts = $parts[1..($parts.Count - 1)] }
  $name = ($parts -join ' ').Trim(' ', '-', '_', ',')
  if (-not $name) { $name = ($project -replace '[\\/:*?"<>|]', ' ').Trim() }
  return ($name + ' GIDCRB')
}
function Do-Job($job) {
  $tag = '{0} stage {1}' -f $job.order_ref, $job.stage
  $res = @{ action = 'report'; order_id = $job.order_id; stage = [int]$job.stage; prld_path = $job.prld_path; tries = [int]$job.tries; order_ref = $job.order_ref; ok = $false }
  $script:LastShot = $null
  try {
    Log "== ${tag}: $($job.prld_name)"
    $tmp = Join-Path $env:TEMP ('gidc-prld-' + [guid]::NewGuid().ToString('N') + '.prld')
    Invoke-WebRequest -Uri $job.prld_url -UseBasicParsing -TimeoutSec 120 -OutFile $tmp
    $bytes = [IO.File]::ReadAllBytes($tmp); Remove-Item -LiteralPath $tmp -Force
    $prld = Read-Prld $bytes
    $res.project = $prld.Project
    Log ("PRLD project '{0}', openings {1}" -f $prld.Project, ($prld.Openings -join ' '))
    $acc = Get-AccessOrder $cfg.Database $job.access_order_id
    Log ("Access order {0} (job {1}), sold {2:yyyy-MM-dd}, {3}, {4}" -f $acc.OrderID, $acc.OrderNo, $acc.SalesDate, $acc.LastName, $acc.FirstName)
    $fold = Find-OrderFolder $cfg.OrdersRoot $acc -NoCreate:$Preview
    $res.folder = $fold.Path
    Log ("Folder {0}{1}" -f $fold.Path, $(if ($fold.Made) { ' (new, made by the robot)' } else { '' }))
    $safe = ($prld.Project -replace '[\\/:*?"<>|]', ' ').Trim()
    $outName = Get-OutName $prld.Project $acc
    $xmlPath = Join-Path $fold.Path ($outName + '.xml')
    if ($Preview) {
      Log ("PREVIEW: would save {0}.prld, import it in Factory Door Pro, {1}" -f $outName,
        $(if ([int]$job.stage -eq 2) { "save $xmlPath and $($prld.Openings.Count) door PDFs in $(Join-Path $fold.Path $outName)" } else { "make $($prld.Openings.Count) DRAFT drawings in $(Join-Path $fold.Path ($outName + ' DRAFT'))" }))
      return
    }
    $prldPath = Save-PrldInFolder $fold.Path $outName $bytes
    Log "Saved $prldPath"
    if ([int]$job.stage -eq 1) {
      # Andrew 24 Dec: the Final Measure PRLD makes DRAFT drawings only, no
      # XML in the order folder. Factory Door Pro works in the robot's own
      # work folder; only the stamped drafts reach the order folder.
      $work = Join-Path $script:RobotDir ('work\' + [guid]::NewGuid().ToString('N'))
      New-Item -ItemType Directory -Force -Path $work | Out-Null
      $res.work = $work
      $done = Invoke-Fdp $prldPath $prld $work (Join-Path $work ($outName + '.xml')) $true $outName
      $pdfDir = Join-Path $work (($outName -replace '[\\/:*?"<>|]', ' ').Trim())
      $res.drafts = @(Get-ChildItem -LiteralPath $pdfDir -Filter *.pdf -File | Sort-Object { [int]($_.BaseName -replace '\D', '') } | ForEach-Object {
        @{ door = $_.BaseName; data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($_.FullName)) } })
      $res.pdfs = $res.drafts.Count
      $res.draftDir = Join-Path $fold.Path ($outName + ' DRAFT')
      $res.ok = $true
      $res.message = "$($res.pdfs) draft drawings made (no XML)"
    } else {
      $done = Invoke-Fdp $prldPath $prld $fold.Path $xmlPath $true $outName
      $res.pdfs = $done.Pdfs
      if ($job.grinyer) {     # the final XML of a Grinyer order goes on the portal order
        $res.xml = [Convert]::ToBase64String([IO.File]::ReadAllBytes($xmlPath))
        $res.xml_name = $outName + '.xml'
      }
      $res.ok = $true
      $res.message = "$($res.pdfs) door PDFs and the final XML saved"
      Move-DraftsToArchive $fold.Path 'final drawings made'
    }
  } catch {
    $res.message = $_.Exception.Message
    Add-Picture $res
    Log "FAILED ${tag}: $($res.message)"
    try { Stop-Fdp } catch { }
  }
  if (-not $Preview) {
    $draftDir = $res.draftDir; $work = $res.work
    $res.Remove('draftDir'); $res.Remove('work')
    try {
      $a = Invoke-RobotApi $cfg $res
      Log ("Reported {0}{1}" -f $(if ($res.ok) { 'done' } else { 'failure' }), $(if ($a.emailed) { ', Andrew emailed' } else { '' }))
      if ($res.ok -and $draftDir) {
        # the stamped drafts come back: they replace the order's earlier drafts (those go to the archive)
        $folder = Split-Path -Parent $draftDir
        Move-DraftsToArchive $folder 'newer drafts'
        New-Item -ItemType Directory -Force -Path $draftDir | Out-Null
        foreach ($d in @($a.drafts)) { if ($d) { [IO.File]::WriteAllBytes((Join-Path $draftDir $d.name), [Convert]::FromBase64String($d.data)) } }
        Log ("{0} DRAFT drawings saved in {1}" -f @($a.drafts).Count, $draftDir)
      }
    } catch {
      Log "Could not report to the portal: $($_.Exception.Message)"
      if ($res.ok -and $draftDir) {   # count it as a failed try, so it is not redone every minute without end
        try { $res.ok = $false; $res.Remove('drafts'); $res.message = "The drafts could not be marked DRAFT and kept: $($_.Exception.Message)"
              [void](Invoke-RobotApi $cfg $res) } catch { }
      }
    }
    if ($work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

# A catch up asked for from the Cutting screen (Andrew 19 Dec): an older
# order that never had its door PDFs and final XML made. Same as stage 2.
# The PRLD comes from the portal order, else from the order folder.
function Do-Request($q) {
  $tag = 'job {0} {1} (Cutting screen)' -f $q.order_no, $q.client
  $res = @{ action = 'request_done'; request_id = [int64]$q.request_id; ok = $false }
  $script:LastShot = $null
  try {
    Log "== ${tag}"
    $acc = Get-AccessOrder $cfg.Database $q.access_order_id
    Log ("Access order {0} (job {1}), sold {2:yyyy-MM-dd}, {3}, {4}" -f $acc.OrderID, $acc.OrderNo, $acc.SalesDate, $acc.LastName, $acc.FirstName)
    $fold = Find-OrderFolder $cfg.OrdersRoot $acc -NoCreate
    $res.folder = $fold.Path
    if ($q.prld_url) {
      $tmp = Join-Path $env:TEMP ('gidc-prld-' + [guid]::NewGuid().ToString('N') + '.prld')
      Invoke-WebRequest -Uri $q.prld_url -UseBasicParsing -TimeoutSec 120 -OutFile $tmp
      $bytes = [IO.File]::ReadAllBytes($tmp); Remove-Item -LiteralPath $tmp -Force
      $prld = Read-Prld $bytes
      Log "PRLD from the portal: $($q.prld_name)"
      $srcBytes = $bytes
    } else {
      # newest .prld in the folder (or one folder down), not the robot's own "replaced" copies
      $f = @(Get-ChildItem -LiteralPath $fold.Path -Filter *.prld -File -Recurse -Depth 1 -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch ' replaced \d' } | Sort-Object LastWriteTime -Descending) | Select-Object -First 1
      if (-not $f) { throw "No PRLD for this order, neither on the portal nor in $($fold.Path)" }
      $prldPath = $f.FullName
      $srcBytes = [IO.File]::ReadAllBytes($prldPath)
      $prld = Read-Prld $srcBytes
      Log "PRLD from the order folder: $prldPath"
    }
    Log ("PRLD project '{0}', openings {1}" -f $prld.Project, ($prld.Openings -join ' '))
    $safe = ($prld.Project -replace '[\\/:*?"<>|]', ' ').Trim()
    $outName = Get-OutName $prld.Project $acc
    $xmlPath = Join-Path $fold.Path ($outName + '.xml')
    # the robot's own copy of the PRLD under the customer name (the dealer's file stays as it is)
    if (-not $Preview) { $prldPath = Save-PrldInFolder $fold.Path $outName $srcBytes; Log "Saved $prldPath" }
    if ($Preview) { Log "PREVIEW: would make $($prld.Openings.Count) door PDFs in $(Join-Path $fold.Path $safe) and save $xmlPath"; return }
    $done = Invoke-Fdp $prldPath $prld $fold.Path $xmlPath $true $outName
    $res.pdfs = $done.Pdfs
    $res.ok = $true
    $res.message = "$($done.Pdfs) door PDFs and the final XML saved"
    Move-DraftsToArchive $fold.Path 'final drawings made'
  } catch {
    $res.message = $_.Exception.Message
    Add-Picture $res
    Log "FAILED ${tag}: $($res.message)"
    try { Stop-Fdp } catch { }
  }
  if (-not $Preview) {
    try { $a = Invoke-RobotApi $cfg $res; Log ("Reported {0}{1}" -f $(if ($res.ok) { 'done' } else { 'failure' }), $(if ($a.emailed) { ', Andrew emailed' } else { '' })) }
    catch { Log "Could not report to the portal: $($_.Exception.Message)" }
  }
}

do {
  try {
    if (-not $Preview -and (Test-Path -LiteralPath (Join-Path $RobotDir 'PAUSE'))) { Set-Status 'Paused (C:\GIDC\prld-robot\PAUSE)' }
    else {
      $q = Invoke-RobotApi $cfg @{ action = 'queue'; from = [string]$cfg.From }
      $jobs = @($q.jobs | ForEach-Object { $_ })
      # settings "Only": a list of Access job numbers or portal order refs. While it
      # has anything in it, the robot works on those orders only (first tries with Andrew watching).
      $only = @($cfg.PSObject.Properties['Only'] | ForEach-Object { $_.Value } | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { "$_".Trim().ToLower() })
      if ($only.Count) {
        $jobs = @($jobs | Where-Object { $only -contains "$($_.access_order_no)".ToLower() -or $only -contains "$($_.order_ref)".Trim().ToLower() })
        $q.requests = @($q.requests | Where-Object { $_ -and $only -contains "$($_.order_no)".ToLower() })
      }
      if ($jobs.Count) { Log "$($jobs.Count) job(s) waiting" }
      # ONE DONGLE, ONE COPY. Factory Door Pro runs in one session at a time
      # (Andrew 16 Dec). Andrew 19 Dec: the robot takes it over, as a normal
      # user, through the popup Factory Door Pro shows when it starts while
      # somebody else has it (Start-Fdp answers it). Nobody is made admin.
      foreach ($j in $jobs) { Do-Job $j }
      $reqs = @($q.requests | Where-Object { $_ })
      if ($reqs.Count) { Log "$($reqs.Count) catch up(s) asked for from the Cutting screen" }
      foreach ($r in $reqs) { Do-Request $r }
      Set-Status ("OK, last look {0}, {1} job(s), {2} catch up(s)" -f (Get-Date).ToString('HH:mm'), $jobs.Count, $reqs.Count)
    }
  } catch {
    Log "Could not ask the portal: $($_.Exception.Message)"
    Set-Status ("Problem: " + $_.Exception.Message)
  }
  if ($Once -or $Preview) { break }
  Start-Sleep -Seconds ([int]$cfg.Seconds)
  $script:LogFile = Join-Path $script:LogDir ((Get-Date).ToString('yyyy-MM-dd') + '.log')
} while ($true)
if (-not $Preview) { $mutex.ReleaseMutex() }
