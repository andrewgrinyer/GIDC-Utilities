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
  [string] $RobotDir = 'C:\GIDC\prld-robot'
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
    FirstRowOffset = 45
  } | ConvertTo-Json | Set-Content -LiteralPath $setFile -Encoding UTF8
}
$cfg = Get-Content -LiteralPath $setFile -Raw | ConvertFrom-Json
$key = $env:GIDC_KPI_KEY
if (-not $key) { $key = [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine') }
$cfg | Add-Member -NotePropertyName Key -NotePropertyValue $key -Force
$script:MatchLimit = [double]$cfg.MatchLimit
$script:FirstRowOffset = [int]$cfg.FirstRowOffset

function Set-Status([string] $text) {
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
  Write-Host 'Teach mode: changes nothing. Starting Factory Door Pro on this screen.'
  [void](Start-Fdp $cfg)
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

# one robot at a time
$mutex = New-Object Threading.Mutex($false, 'Global\GidcPrldRobot')
if (-not $mutex.WaitOne(0)) { Write-Host 'Another PRLD robot is already running.'; exit 0 }

function Do-Job($job) {
  $tag = '{0} stage {1}' -f $job.order_ref, $job.stage
  $res = @{ action = 'report'; order_id = $job.order_id; stage = [int]$job.stage; prld_path = $job.prld_path; tries = [int]$job.tries; order_ref = $job.order_ref; ok = $false }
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
    $xmlPath = Join-Path $fold.Path ($safe + '.xml')
    if ($Preview) {
      Log ("PREVIEW: would save {0}.prld, import it in Factory Door Pro, save {1}{2}" -f $safe, $xmlPath,
        $(if ([int]$job.stage -eq 2) { " and $($prld.Openings.Count) door PDFs in $(Join-Path $fold.Path $safe)" } else { ' and attach it to the order' }))
      return
    }
    $prldPath = Save-PrldInFolder $fold.Path $prld.Project $bytes
    Log "Saved $prldPath"
    [void](Start-Fdp $cfg)
    Invoke-FdpImport $prldPath
    if ([int]$job.stage -eq 2) {
      Select-FdpProject $prld.Project
      $res.pdfs = Invoke-FdpExportPdfs $prld.Project $fold.Path $prld.Openings.Count
      Log "Made $($res.pdfs) door PDFs"
      [void](Start-Fdp $cfg)                     # back to the Project List
    }
    Select-FdpProject $prld.Project
    Invoke-FdpExportXml $prld.Project $xmlPath
    $n = Test-FdpXml $xmlPath $prld
    Log "XML checked: $n openings, project $($prld.Project)"
    Stop-Fdp
    if ([int]$job.stage -eq 1) {
      $res.xml = [Convert]::ToBase64String([IO.File]::ReadAllBytes($xmlPath))
      $res.xml_name = $safe + '.xml'
    }
    $res.ok = $true
    $res.message = if ([int]$job.stage -eq 1) { "XML made and attached ($n openings)" } else { "$($res.pdfs) door PDFs and the final XML saved" }
  } catch {
    $res.message = $_.Exception.Message
    $shot = Save-Shot 'failed'
    if ($shot -and $res.message -notmatch 'Picture:') { $res.message += " (picture on the server: $shot)" }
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
    if (Test-Path -LiteralPath (Join-Path $RobotDir 'PAUSE')) { Set-Status 'Paused (C:\GIDC\prld-robot\PAUSE)' }
    else {
      $q = Invoke-RobotApi $cfg @{ action = 'queue'; from = [string]$cfg.From }
      $jobs = @($q.jobs | ForEach-Object { $_ })
      if ($jobs.Count) { Log "$($jobs.Count) job(s) waiting" }
      # ONE DONGLE, ONE COPY. Factory Door Pro runs in one session at a time
      # (Andrew 16 Dec). Andrew 19 Dec: "The robot should have the authority to
      # kick anyone else out." So when work is waiting, a copy open in anybody
      # else's session is closed (anything unsaved in it is lost), and who it
      # was is logged. That needs the robot account in Administrators; without
      # it the robot waits and the status says why.
      $other = @(Get-Process -Name 'Prodim Factory Door Pro' -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -ne (Get-MySession) })
      if ($jobs.Count -and $other.Count -and -not $Preview) {
        $who = ($other | ForEach-Object { 'session ' + $_.SessionId }) -join ', '
        try { $who = (@(Get-Process -Id ($other | ForEach-Object { $_.Id }) -IncludeUserName -ErrorAction Stop) | ForEach-Object { $_.UserName }) -join ', ' } catch { }
        try {
          $other | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction Stop }
          Start-Sleep -Seconds 3
          Log "Closed Factory Door Pro for $who so the robot can use the dongle"
          $other = @()
        } catch { Log "Could not close Factory Door Pro for ${who}: $($_.Exception.Message)" }
      }
      if ($jobs.Count -and $other.Count -and -not $Preview) {
        if (-not $script:busySince) { $script:busySince = Get-Date; Log "Waiting: Factory Door Pro is open for $who and the robot may not close it (needs Administrators)" }
        Set-Status ("Waiting since {0}: Factory Door Pro is open for {1}; {2} job(s) waiting" -f $script:busySince.ToString('HH:mm'), $who, $jobs.Count)
      } else {
        $script:busySince = $null
        foreach ($j in $jobs) { Do-Job $j }
        Set-Status ("OK, last look {0}, {1} job(s)" -f (Get-Date).ToString('HH:mm'), $jobs.Count)
      }
    }
  } catch {
    Log "Could not ask the portal: $($_.Exception.Message)"
    Set-Status ("Problem: " + $_.Exception.Message)
  }
  if ($Once -or $Preview) { break }
  Start-Sleep -Seconds ([int]$cfg.Seconds)
  $script:LogFile = Join-Path $script:LogDir ((Get-Date).ToString('yyyy-MM-dd') + '.log')
} while ($true)
$mutex.ReleaseMutex()
