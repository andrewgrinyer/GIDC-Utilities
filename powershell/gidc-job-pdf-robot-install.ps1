# =====================================================================
#  GIDC  ·  Install the Job PDF Robot on SVR-GDDC   (25 Dec 2026;
#           install only with Andrew's yes)
#
#  Andrew 25 Dec: "This needs to be a fully automated process. No buttons."
#  The robot makes every job PDF itself (past and new) in a hidden browser
#  and hands them to the job-files edge function; "job files" then puts them
#  in the customer folders.
#
#  Run by the GitHub Action "Server" from the downloaded branch:
#     script: powershell/gidc-job-pdf-robot-install.ps1   args: (none) | -Off | -TryOnly
#
#   1. C:\GIDC\job-pdf-robot: Node.js (portable, from nodejs.org), robot.js,
#      playwright-core and its headless Chromium (into .\browsers).
#   2. A try run (-TryOnly stops here): one round, nothing saved.
#   3. Adds the job "job pdf robot" to C:\GIDC\jobs\jobs.json, edited in
#      place (copied first), runs all the time, and switches it on.
#  It never touches Access. -Off switches the job off. Safe to run twice.
# =====================================================================
param([switch] $Off, [switch] $TryOnly)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'
$jobsDir = 'C:\GIDC\jobs'
$name = 'job pdf robot'
$dir = 'C:\GIDC\job-pdf-robot'
if ($Off) { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To old; exit $LASTEXITCODE }
if (-not $env:GIDC_REPO) { $env:GIDC_REPO = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
$src = Join-Path $env:GIDC_REPO 'powershell\job-pdf-robot'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

# stop a running copy first (its files are about to change)
Get-CimInstance Win32_Process -Filter "Name = 'node.exe'" | Where-Object { $_.CommandLine -like '*job-pdf-robot*robot.js*' } |
  ForEach-Object { Write-Host "Stopping the running robot (pid $($_.ProcessId))."; Stop-Process -Id $_.ProcessId -Force }

# 1. Node.js, newest 22.x
$node = Join-Path $dir 'node\node.exe'
if (-not (Test-Path -LiteralPath $node)) {
  $rel = (Invoke-RestMethod 'https://nodejs.org/dist/index.json') | Where-Object { $_.version -like 'v22.*' } | Select-Object -First 1
  $v = $rel.version; $zip = Join-Path $env:TEMP "node-$v-win-x64.zip"
  Write-Host "Downloading Node.js $v"
  Invoke-WebRequest -UseBasicParsing -Uri "https://nodejs.org/dist/$v/node-$v-win-x64.zip" -OutFile $zip
  $tmp = Join-Path $env:TEMP ('node-' + [guid]::NewGuid().ToString('N'))
  Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
  $inner = Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1
  if (Test-Path -LiteralPath (Join-Path $dir 'node')) { Remove-Item -LiteralPath (Join-Path $dir 'node') -Recurse -Force }
  Move-Item -LiteralPath $inner.FullName -Destination (Join-Path $dir 'node')
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
}
Write-Host ("Node.js " + (& $node --version))

# the robot itself
Copy-Item -LiteralPath (Join-Path $src 'robot.js') -Destination $dir -Force
Copy-Item -LiteralPath (Join-Path $src 'package.json') -Destination $dir -Force

# playwright-core and Chromium (headless shell)
$env:PLAYWRIGHT_BROWSERS_PATH = Join-Path $dir 'browsers'
$env:Path = (Join-Path $dir 'node') + ';' + $env:Path
Push-Location $dir
try {
  & (Join-Path $dir 'node\npm.cmd') install --omit=dev --no-audit --no-fund 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -ne 0) { throw "npm install failed ($LASTEXITCODE)" }
  & $node 'node_modules\playwright-core\cli.js' install --only-shell chromium 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -ne 0) { throw "Chromium install failed ($LASTEXITCODE)" }

  # 2. a try run: one round, nothing saved
  Write-Host 'Try run (nothing saved):'
  $env:GIDC_JPR_LOG = 'C:\GIDC\logs\job-pdf-robot-try.log'
  & $node 'robot.js' --once --dry 2>&1 | Select-Object -Last 40 | ForEach-Object { "$_" }
  Remove-Item Env:\GIDC_JPR_LOG
} finally { Pop-Location }
if ($TryOnly) { Write-Host 'Try only: the job is not added.'; exit 0 }

# 3. the GIDC live job
$p = Join-Path $jobsDir 'jobs.json'
$o = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
$jobs = New-Object System.Collections.ArrayList
foreach ($j in $o.jobs) { [void]$jobs.Add($j) }   # PS 5.1: unroll, never @(x | ConvertFrom-Json)
$have = $jobs | Where-Object { $_.name -eq $name } | Select-Object -First 1
if ($have) { Write-Host "jobs.json already has '$name'." }
else {
  Copy-Item -LiteralPath $p -Destination ($p + '.before-job-pdf-robot-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
  [void]$jobs.Add([pscustomobject][ordered]@{
    name = $name; group = 'live'; execute = $node; arguments = '"' + (Join-Path $dir 'robot.js') + '"'
    workdir = $dir; checkFile = (Join-Path $dir 'robot.js')
    schedule = [pscustomobject]@{ always = $true }; timeoutMinutes = 60
  })
  $o.jobs = @($jobs)
  ConvertTo-Json -InputObject $o -Depth 6 | Set-Content -LiteralPath $p -Encoding UTF8
  Write-Host "jobs.json: added '$name'"
}
$switched = Join-Path $jobsDir 'switched.json'
$on = (Test-Path -LiteralPath $switched) -and ((Get-Content -LiteralPath $switched -Raw) -match [regex]::Escape('"' + $name + '"'))
if ($on) { Write-Host "'$name' is already switched on in GIDC live." } else { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To new }
Write-Host "Done. Log: C:\GIDC\logs\job-pdf-robot.log" -ForegroundColor Green
