# GIDC · send a how to email to office staff through Resend (24 Dec 2026).
# Key and sending domain from the nightly backup setup (C:\GIDC\backup), as gidc-alerts.ps1.
# Sends ONE email, only the files named. Use only with the person's go ahead.
param(
  [Parameter(Mandatory = $true)] [string] $Html,
  [Parameter(Mandatory = $true)] [string] $Subject,
  [Parameter(Mandatory = $true)] [string[]] $To,
  [string[]] $Attach = @(),
  [string] $ReplyTo = "info@grinyer.ca"
)
$ErrorActionPreference = 'Stop'
. 'C:\GIDC\backup\gidc-backup-common.ps1'
$ErrorActionPreference = 'Stop'
$keys = Load-Keys; $settings = Load-Settings
if (-not $keys['ResendKey']) { throw 'No Resend key on this server' }
$h = @{ Authorization = 'Bearer ' + $keys['ResendKey'] }
$dom = [string]$settings['AlertFromDomain']
if (-not $dom) { $d = Invoke-RestMethod -Uri 'https://api.resend.com/domains' -Headers $h -TimeoutSec 60; $dom = [string](@($d.data | Where-Object { $_.status -eq 'verified' })[0].name) }
if (-not $dom) { throw 'Resend has no verified domain' }
$base = Split-Path -Parent $MyInvocation.MyCommand.Path
$att = @(); foreach ($a in $Attach) { $p = Join-Path $base $a; $att += @{ filename = (Split-Path -Leaf $p); content = [Convert]::ToBase64String([IO.File]::ReadAllBytes($p)) } }
$body = @{ from = "Grinyer Tools <tools@$dom>"; to = @($To); reply_to = $ReplyTo; subject = $Subject; html = [IO.File]::ReadAllText((Join-Path $base $Html)); attachments = $att } | ConvertTo-Json -Depth 5
$r = Invoke-RestMethod -Method POST -Uri 'https://api.resend.com/emails' -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 60
Write-Output ("SENT id " + $r.id + " from tools@" + $dom + " to " + ($To -join ', '))
exit 0
