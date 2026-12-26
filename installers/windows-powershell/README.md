# Windows installer (PowerShell)

Installs the pinned Vanta Desk, Vanta Guard, and Vanta Prime releases from [`../../suite.manifest.json`](../../suite.manifest.json) for the current user, all bound to loopback only, and starts them at logon with per-user Scheduled Tasks.

| Component | Scheduled Task | Address |
| --- | --- | --- |
| Vanta Desk | `Vanta Desk` | `127.0.0.1:18790` |
| Vanta Guard | `Vanta Guard` | `127.0.0.1:18791` |
| Vanta Prime | `Vanta Prime` | `127.0.0.1:18789` |

The scripts run on Windows PowerShell 5.1 and PowerShell 7 (`pwsh`). They do not need administrator rights.

## Requirements

- Windows 10, Windows 11, or Windows Server with the ScheduledTasks PowerShell module
- `git`
- For Vanta Prime: Node.js 22 or newer and pnpm 9 or newer. If `pnpm` is not on `PATH`, set `PNPM_BIN` to its location.

## Install the suite

```powershell
git clone https://github.com/smfworks/vanta-suite.git
cd vanta-suite

.\installers\windows-powershell\install-suite.ps1 -DryRun   # show planned actions, change nothing
.\installers\windows-powershell\install-suite.ps1 -WhatIf   # same, using PowerShell's built-in -WhatIf
.\installers\windows-powershell\install-suite.ps1           # Desk, Guard, then Prime
```

If script execution is disabled by policy, start them with `powershell -ExecutionPolicy Bypass -File .\installers\windows-powershell\install-suite.ps1 -DryRun`.

Install one component at a time:

```powershell
.\installers\windows-powershell\install-desk.ps1
.\installers\windows-powershell\install-prime.ps1
```

Common options: `-NoStart` (install and register tasks but do not start them), `-Manifest <path>`. `install-suite.ps1` also accepts `-SkipDesk`, `-SkipPrime`, `-SkipBuild`, and `-PrimeDir <path>`.

## What the installer does

1. Backs up any file it is about to replace to `%USERPROFILE%\rollback\vanta-suite-windows-<timestamp>\`.
2. **Vanta Desk** (`install-desk.ps1`). Picks `x86_64-pc-windows-msvc` or `aarch64-pc-windows-msvc`, downloads the pinned release zip, and checks its SHA-256 against the manifest. A mismatch stops the install. The binary is installed to `%USERPROFILE%\.local\bin\vanta-desk.exe`. A binary that already reports the pinned version is kept.
3. Creates `%USERPROFILE%\.config\vanta-desk\gateway.env` with a new random token only if the file is absent. An existing token is kept. The token is never printed.
4. Restricts the token file, its folder, and the Vanta Prime home and token to the current user (and SYSTEM) by removing inherited ACL entries.
5. Writes the wrapper `%USERPROFILE%\.config\vanta-desk\run-vanta-desk.ps1`, which loads the token file and runs `vanta-desk.exe serve --bind 127.0.0.1:18790`, and registers the logon task `Vanta Desk`.
6. **Vanta Guard.** Installs the pinned binary and registers the per-user login service on loopback port 18791 unless skipped.
7. **Vanta Prime** (`install-prime.ps1`). Clones [smfworks/vanta-prime](https://github.com/smfworks/vanta-prime) into `%USERPROFILE%\src\vanta-prime` (or updates an existing clean checkout), checks out the pinned commit after confirming the pinned tag points to it, and runs `pnpm install --frozen-lockfile` and `pnpm build` when needed. It runs `vanta init` only if `%USERPROFILE%\.vanta-prime` is not initialized yet.
8. Writes the wrapper `%USERPROFILE%\.config\vanta-prime\run-vanta-prime.ps1` and registers the logon task `Vanta Prime`, which runs `start --foreground --host 127.0.0.1 --port 18789`.
9. Starts all three tasks and checks `http://127.0.0.1:18790/healthz` and `http://127.0.0.1:18789/health`.

## How Vanta Prime reaches Guard and Desk

Guard installs before Prime and runs at login. Its installer preserves an existing `.config/vanta-guard/guard.env` under the user profile. Prime checks this file at every launch and refuses to start without a valid token. Use `-SkipGuard` with the suite installer to skip Guard installation and make its token optional, or with the Prime installer alone to make the token optional. The suite uninstaller leaves Guard running. Stop and remove its login entry separately before deleting Guard files.

The Vanta Prime wrapper loads `%USERPROFILE%\.config\vanta-desk\gateway.env` when that file exists and sets `VANTA_DESK_URL=http://127.0.0.1:18790`. The token is read at start time and is never stored in the Scheduled Task definition.

Then open `http://127.0.0.1:18789/#/activity/desk`. See [../../recipes/prime-plus-desk.md](../../recipes/prime-plus-desk.md).

## Files

| File | Purpose |
| --- | --- |
| [`install-suite.ps1`](install-suite.ps1) | Install Vanta Desk and Vanta Prime |
| [`install-desk.ps1`](install-desk.ps1) | Install only Vanta Desk |
| [`install-prime.ps1`](install-prime.ps1) | Install or update only Vanta Prime and wire it to Vanta Desk |
| [`uninstall-suite.ps1`](uninstall-suite.ps1) | Stop and remove the Scheduled Tasks and installed files |
| [`VantaSuite.Common.ps1`](VantaSuite.Common.ps1) | Shared helpers (manifest, paths, backups, ACLs, tasks) |

Logs are written to `%USERPROFILE%\.local\state\vanta-suite\vanta-desk.log` and `vanta-prime.log`.

## Status

```powershell
Get-ScheduledTask -TaskName 'Vanta Desk', 'Vanta Prime'
Invoke-WebRequest -UseBasicParsing http://127.0.0.1:18790/healthz
Invoke-WebRequest -UseBasicParsing http://127.0.0.1:18789/health
Get-NetTCPConnection -State Listen -LocalPort 18789, 18790, 18791 | Select-Object LocalAddress, LocalPort
```

## Uninstall

```powershell
.\installers\windows-powershell\uninstall-suite.ps1 -DryRun
.\installers\windows-powershell\uninstall-suite.ps1             # keeps data, tokens, Vanta Prime home and checkout
.\installers\windows-powershell\uninstall-suite.ps1 -KeepDesk   # remove only Vanta Prime
.\installers\windows-powershell\uninstall-suite.ps1 -Purge      # also remove data, tokens, Vanta Prime home and checkout
```

Removed files are copied to `%USERPROFILE%\rollback\vanta-suite-windows-uninstall-<timestamp>\` first.
