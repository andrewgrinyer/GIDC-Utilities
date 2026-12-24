# Server helper (SVR-GDDC)

Set up once with `setup/1-INSTALL-SERVER-HELPER.bat` (undo: `setup/3-UNDO-SERVER-HELPER.bat`).
It installs the GitHub runner (label `svr-gddc`, started by the task GIDC GitHub runner, never a Windows service: config.cmd is a batch file and splits passwords with special characters) and two tasks, GIDC live and GIDC nightly.

## Running things on the server

GitHub Action **Server** (`.github/workflows/server.yml`), started from the Actions tab or the API:

* `script: powershell/server-helper/inventory.ps1` lists every task, what it runs, when, as whom, last result, and missing scripts. Read only.
* `script: powershell/server-helper/install-files.ps1`, `args: -From <repo folder> -To <server folder> [-Files a.ps1,b.ps1]` copies files, backing up every replaced file to `C:\GIDC\install-backups\<time>\`. Only under `C:\GIDC` or `D:\ServerFolders\Software\PowerShell Utilities`.
* `script: powershell/server-helper/gidc-job-switch.ps1`, `args: -Name "<job>" -To new|old` moves one job from its old task into GIDC live / nightly, or back. The old task is switched off, never deleted.
* `command:` any one PowerShell line, e.g. `Get-Content C:\GIDC\status\STATUS.txt`.

## GIDC live and GIDC nightly

`C:\GIDC\jobs\jobs.json` (from this folder, replaced on install) lists the jobs:

```json
{ "jobs": [
  { "name": "dealer sync", "group": "live",
    "execute": "powershell.exe", "arguments": "-NoProfile -ExecutionPolicy Bypass -File \"C:\\GIDC\\gidc-dealer-sync.ps1\"",
    "workdir": "C:\\GIDC", "checkFile": "C:\\GIDC\\gidc-dealer-sync.ps1",
    "schedule": { "everyMinutes": 60, "atMinute": 37 }, "timeoutMinutes": 30,
    "oldTask": "GIDC dealer sync" }
] }
```

* `group` live (frequent, scheduled by `schedule`: `everySeconds`, `everyMinutes`, `atMinute`, or `always` for a program that runs all the time and is restarted if it stops) or nightly (run once a night at 3:30 AM in list order).
* Copy `execute`, `arguments` and `workdir` exactly from the old task (see the inventory).
* A job only runs once its name is in `C:\GIDC\jobs\switched.json`, which only `gidc-job-switch.ps1` writes. So installing jobs.json never starts anything twice.
* Each job has its own log `C:\GIDC\logs\jobs\<name>.log` and a timeout. One failure never stops the rest.
* Status: `C:\GIDC\status\STATUS.txt` (and status-live.json, status-nightly.json). `!!` marks a job that needs a look.

## Alerts (15 Dec 2026)
`gidc-alerts.ps1` runs as the GIDC live job "alerts" every 10 minutes and as "alerts nightly check" in GIDC nightly (which also checks GIDC live is still writing its status). It emails andrew@grinyer.ca (or the alert email saved by the nightly backup setup) through Resend when a moved job or a switched on "GIDC ..." task fails twice in a row or stops running, and once more when it works again. Never one email per run. The Resend key comes from `C:\GIDC\backup\keys.dat` (nightly backup setup); without it, nothing is sent and the news waits. State: `C:\GIDC\status\alerts.json`. Test: `gidc-alerts.ps1 -Test`.

## Every minute syncs, changes only (15 Dec 2026)
Two live jobs, each every minute, beside the hourly ones (which stay exactly as they were until these are proven):

* `measurement sync changes` runs `gidc-measurement-sync.ps1 -Changes`. It reads Access read only, compares each customer with what it sent last time (`C:\GIDC\state\measurement-sync-sent.txt`, one fingerprint per estimate, no names) and sends only new, changed and removed customers. Once an hour it sends the whole list through the same merge, so it cannot drift, and the list on Supabase is never empty part way. Needs `sql/measurement-sync-changes.sql` and the new `measurement-sync` function. Nothing changed means nothing is sent.
* `dealer sync changes` runs `gidc-dealer-sync.ps1 -OnlyIfChanged`. Same dealer list as the hourly run, sent only when it differs from the last send (`C:\GIDC\state\dealer-sync-sent.txt`) or an hour has passed. No Supabase change needed.

To stop either: `gidc-job-switch.ps1 -Name "measurement sync changes" -To old` (or "dealer sync changes"). The hourly jobs keep running regardless. Delete the state file to force a whole send on the next run.

## Access syncs that crash on close (24 Dec 2026)
Since 6 Dec the Access engine often crashes PowerShell as a sync shuts down, after its data is sent (MSVCP140.dll / mso98win32client.dll, exit code -1073741819, task code 3221225477). `gidc-safe-exit.ps1` runs a sync in process, keeps its exit code and ends the process at once, skipping that shut down. Used by web leads sync, sales map sync, KPI import (GIDC live jobs, set by `gidc-safe-exit-install.ps1`, which edits the server's jobs.json in place) and by `gidc-materials-sync.ps1` for its paint and supplies parts. A real failure (exit 1 or an error) still shows as failed.
