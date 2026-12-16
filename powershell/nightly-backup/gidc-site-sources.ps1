# =====================================================================
#  GIDC nightly backup  :  the exact files of each live Cloudflare site
#
#  15 December 2026. Cloudflare has no way to download a site, and copying
#  a site through the web only finds the files its pages link to. But every
#  site is now installed from GitHub, and the install records which commit
#  went live. So this asks Cloudflare which commit each site runs, and
#  copies that site's folder at that commit from GitHub into
#    C:\GIDC\backups\site-sources\<site>\<date> <commit>\
#  Only when the live commit changed; the last 10 are kept per site.
#
#  Run by GitHub (the "Server" Action with site_sources ticked, or the
#  nightly "Back up site sources" Action), which passes:
#    GH_TOKEN, REPO              to read the repo
#    CLOUDFLARE_API_TOKEN        to ask Cloudflare which commit is live
# =====================================================================
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = 'C:\GIDC\backups\site-sources'
New-Item -ItemType Directory -Path $root -Force | Out-Null
$gh = @{ Authorization = "Bearer $env:GH_TOKEN"; 'User-Agent' = 'gidc-server' }
$cf = @{ Authorization = "Bearer $env:CLOUDFLARE_API_TOKEN" }
$api = 'https://api.cloudflare.com/client/v4'
$sites = @(
  @{ host = 'measurement.gidc.ca';  folder = 'measurement-app' },
  @{ host = 'dealers.gidc.ca';      folder = 'dealer-portal' },
  @{ host = 'tools.gidc.ca';        folder = 'tools-site' },
  @{ host = 'finalmeasure.gidc.ca'; folder = 'final-measure' }
)

function Cf($path) { Invoke-RestMethod -Uri ($api + $path) -Headers $cf -TimeoutSec 60 }

# Which commit is live, per host
$live = @{}
$accounts = @((Cf '/accounts').result)
foreach ($a in $accounts) {
  $acc = $a.id
  try {
    foreach ($d in @((Cf "/accounts/$acc/workers/domains").result)) {
      $name = $d.service
      try {
        $dep = (Cf "/accounts/$acc/workers/scripts/$name/deployments").result.deployments[0]
        $vid = $dep.versions[0].version_id
        $v = (Cf "/accounts/$acc/workers/scripts/$name/versions/$vid").result
        $tag = [string]$v.metadata.annotations.'workers/tag'
        if ($tag) { $live[[string]$d.hostname] = $tag }
      } catch { Write-Host "  could not read Worker $name : $($_.Exception.Message)" }
    }
  } catch { }
  $page = 1
  while ($page -le 20) {
    try { $pp = Cf "/accounts/$acc/pages/projects?page=$page" } catch { break }
    foreach ($p in @($pp.result)) {
      try {
        $dd = @((Cf "/accounts/$acc/pages/projects/$($p.name)/deployments?env=production").result)[0]
        $hash = [string]$dd.deployment_trigger.metadata.commit_hash
        if ($hash) { foreach ($h in @($p.domains)) { $live[[string]$h] = $hash } }
      } catch { }
    }
    if (@($pp.result).Count -eq 0 -or $page -ge [int]$pp.result_info.total_pages) { break }
    $page++
  }
}

$bad = 0
foreach ($s in $sites) {
  $commit = $live[$s.host]
  if (-not $commit) { Write-Host ("{0}: Cloudflare does not say which commit is live (installed by hand?). Not copied." -f $s.host) -ForegroundColor Yellow; $bad++; continue }
  $short = $commit.Substring(0, [Math]::Min(7, $commit.Length))
  $siteDir = Join-Path $root $s.host
  New-Item -ItemType Directory -Path $siteDir -Force | Out-Null
  $have = Get-ChildItem -LiteralPath $siteDir -Directory | Where-Object { $_.Name.EndsWith(" $short") }
  if ($have) { Write-Host ("{0}: live commit {1} already copied ({2})." -f $s.host, $short, $have[0].Name); continue }
  try {
    $tree = Invoke-RestMethod -Uri "https://api.github.com/repos/$env:REPO/git/trees/$commit`?recursive=1" -Headers $gh -TimeoutSec 120
    $want = $s.folder + '/'
    $files = @($tree.tree | Where-Object { $_.type -eq 'blob' -and $_.path.StartsWith($want) })
    if (-not $files) { throw "commit $short has no folder $($s.folder)" }
    $tmp = Join-Path $siteDir ('_incoming ' + $short)
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    $hr = $gh.Clone(); $hr['Accept'] = 'application/vnd.github.raw'
    foreach ($f in $files) {
      $rel = $f.path.Substring($want.Length)
      $out = Join-Path $tmp ($rel -replace '/', '\')
      New-Item -ItemType Directory -Path (Split-Path $out) -Force | Out-Null
      $p = ($f.path -split '/' | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
      Invoke-WebRequest -Uri "https://api.github.com/repos/$env:REPO/contents/$p`?ref=$commit" -Headers $hr -OutFile $out -UseBasicParsing -TimeoutSec 300
    }
    Set-Content -LiteralPath (Join-Path $tmp '_GIDC-LIVE-COMMIT.txt') -Value ("{0} was installed from github.com/{1} commit {2}, folder {3}. Copied {4}." -f $s.host, $env:REPO, $commit, $s.folder, (Get-Date).ToString('yyyy-MM-dd HH:mm'))
    $final = Join-Path $siteDir ((Get-Date).ToString('yyyy-MM-dd') + " $short")
    Rename-Item -LiteralPath $tmp -NewName (Split-Path $final -Leaf)
    Write-Host ("{0}: copied {1} files of commit {2}." -f $s.host, $files.Count, $short) -ForegroundColor Green
  } catch { Write-Host ("{0}: FAILED: {1}" -f $s.host, $_.Exception.Message) -ForegroundColor Red; $bad++; continue }
  # keep the newest 10
  Get-ChildItem -LiteralPath $siteDir -Directory | Where-Object { -not $_.Name.StartsWith('_') } | Sort-Object Name -Descending |
    Select-Object -Skip 10 | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force }
}
if ($bad) { exit 1 } else { exit 0 }
