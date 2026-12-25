# Recipe: Vanta Prime + Vanta Desk + Vanta Guard

This recipe wires the full three-component local stack:

- **Vanta Prime** (`127.0.0.1:18789`): control plane, gateway, and Operator Console.
- **Vanta Desk** (`127.0.0.1:18790`): computer-use engine (`vanta.desk/v1`).
- **Vanta Guard** (`127.0.0.1:18791`): fail-closed human-in-the-loop approval overlay, global kill switch, and hash-chained SQLite audit log (`vanta.guard/v1`).

## Security invariants

- All three services bind **loopback only** (`127.0.0.1`). Vanta Prime refuses non-loopback `VANTA_GUARD_URL` values unconditionally.
- Per-user token files (`~/.config/vanta-desk/gateway.env`, `~/.config/vanta-guard/guard.env`, `~/.vanta-prime/gateway.token`) are created with mode `0600` on Unix or user-only ACLs on Windows and are never printed.
- **Fail closed:** if `VANTA_GUARD_URL` or `VANTA_GUARD_SOCKET` is configured and Vanta Guard is unreachable, returns an auth/transport error, or times out, Vanta Prime denies the elevated action rather than silently allowing it.

## Install and wire

### Linux (systemd --user)

```bash
./installers/linux-systemd/install-suite.sh --dry-run
./installers/linux-systemd/install-suite.sh
```

This installs `vanta-desk.service`, `vanta-guard.service`, and the `vanta-prime.service.d/vanta-desk.conf` and `vanta-prime.service.d/vanta-guard.conf` drop-ins.

### macOS (launchd LaunchAgents)

```bash
./installers/macos-launchd/install-suite.sh --dry-run
./installers/macos-launchd/install-suite.sh
```

This installs `com.smfworks.vanta-desk`, `com.smfworks.vanta-guard`, and `com.smfworks.vanta-prime`. The `run-vanta-prime.sh` wrapper automatically loads `~/.config/vanta-guard/guard.env` when present.

### Windows (PowerShell Scheduled Tasks)

```powershell
.\installers\windows-powershell\install-suite.ps1 -DryRun
.\installers\windows-powershell\install-suite.ps1
```

This registers per-user logon Scheduled Tasks `Vanta Desk`, `Vanta Guard`, and `Vanta Prime`, passing `VANTA_GUARD_URL` and `VANTA_GUARD_TOKEN` from `%USERPROFILE%\.config\vanta-guard\guard.env`.

## Verify

```bash
./addons/scripts/verify-stack.sh
```

Expected checks:
- `vanta-desk` `/healthz` and `desk.doctor` pass with zero token leakage.
- `vanta-guard` `/healthz`, `guard.doctor`, and `guard.audit.verify` pass with zero token leakage.
- `vanta-prime` `/api/desk/status`, `/api/desk/audit/verify`, and `/api/guard/status` all report healthy/reachable with zero token leakage.

## Global kill switch

```bash
# Engage the kill switch (persisted across daemon restarts)
vanta-guard halt --reason "operator pause"

# Inspect status (JSON, Waybar, or Polybar)
vanta-guard status --format waybar

# Resume approvals
vanta-guard resume
```

## Rollback

Every installer backs up replaced binaries, unit files, plists, and drop-ins to `~/rollback/vanta-*-<timestamp>/` before modifying them. To uninstall services cleanly:

- Linux: `./installers/linux-systemd/uninstall-suite.sh`
- macOS: `./installers/macos-launchd/uninstall-suite.sh`
- Windows: `.\installers\windows-powershell\uninstall-suite.ps1`
