# Recipe: Vanta Prime + Vanta Desk

This guide wires the pinned Vanta Prime and Vanta Desk versions from [`suite.manifest.json`](../suite.manifest.json) on one machine, over loopback.

## What gets connected

```
Browser ──> Vanta Prime Operator Console (127.0.0.1:18789)
                 │  /api/desk/*  (Vanta Prime gateway token)
                 ▼
            Vanta Prime backend proxy ──> Vanta Desk gateway (127.0.0.1:18790, vanta.desk/v1)
                                              │
                                              └── screen, accessibility, input, approvals, audit log
```

The browser never receives the Vanta Desk gateway token. Vanta Prime keeps it on the backend and proxies Desk requests.

## Prerequisites

- Linux with `systemd --user`. The steps below are for Linux. For macOS and Windows, see [macOS and Windows](#macos-and-windows).
- Node.js 22 or newer and pnpm 9 or newer, for Vanta Prime
- `curl`, `python3`, `tar`, and `sha256sum`

## 1. Install Vanta Prime

Follow the Vanta Prime README to install it from [smfworks/vanta-prime](https://github.com/smfworks/vanta-prime) at release tag `v0.1.1` (commit `f1f34bd65e6939dbc1e14666a8aba0abad37faa7`), including its `systemd --user` unit if you use one.

```bash
git clone https://github.com/smfworks/vanta-prime.git
cd vanta-prime
git checkout v0.1.1
./install.sh --install-systemd
vanta init
```

## 2. Install Vanta Desk and the wiring

From this repository:

```bash
./installers/linux-systemd/install-suite.sh --dry-run
./installers/linux-systemd/install-suite.sh
```

The installer:

1. Backs up any existing `~/.local/bin/vanta-desk`, unit file, drop-in, and token file to `~/rollback/vanta-suite-<timestamp>/`.
2. Downloads the pinned `v0.1.1` archive for this architecture and checks its SHA-256 against the manifest. A mismatch stops the install.
3. Installs `~/.local/bin/vanta-desk`.
4. Creates `~/.config/vanta-desk/gateway.env` (mode `0600`) with a new random token if the file does not exist. An existing token is kept. The token is never printed.
5. Installs `~/.config/systemd/user/vanta-desk.service`, bound to `127.0.0.1:18790`, with the audit database at `~/.local/share/vanta-desk/audit.db`.
6. Installs `~/.config/systemd/user/vanta-prime.service.d/vanta-desk.conf`, which sets `VANTA_DESK_URL=http://127.0.0.1:18790` and loads the token from `gateway.env`.
7. Reloads systemd, enables and starts `vanta-desk.service`, and checks `/healthz` and `desk.doctor`.

Then restart Vanta Prime so it picks up the drop-in:

```bash
systemctl --user restart vanta-prime.service
```

To run Vanta Prime in the foreground instead of as a service:

```bash
set -a; . ~/.config/vanta-desk/gateway.env; set +a
VANTA_DESK_URL=http://127.0.0.1:18790 vanta start --foreground --host 127.0.0.1 --port 18789
```

## 3. Verify

```bash
./addons/scripts/verify-stack.sh
```

This read-only check confirms:

- Vanta Desk `/healthz` reports `status: ok` on `vanta.desk/v1`
- `desk.doctor` responds
- Vanta Prime `GET /api/desk/status` reports `configured: true` and `healthy: true`
- Vanta Prime `GET /api/desk/sessions` returns a session list
- Vanta Prime `GET /api/desk/audit/verify` reports `valid: true`
- none of those responses contain a token

## macOS and Windows

On macOS and Windows the suite installer installs both pinned components and wires them together.

macOS (`launchd` LaunchAgents `com.smfworks.vanta-desk` and `com.smfworks.vanta-prime`):

```bash
./installers/macos-launchd/install-suite.sh --dry-run
./installers/macos-launchd/install-suite.sh
```

If Vanta Desk is already installed and running as a LaunchAgent, install only Vanta Prime. The existing Desk token, files, and running service are kept:

```bash
./installers/macos-launchd/install-prime.sh --dry-run
./installers/macos-launchd/install-prime.sh
```

Windows (per-user Scheduled Tasks `Vanta Desk` and `Vanta Prime`):

```powershell
.\installers\windows-powershell\install-suite.ps1 -DryRun
.\installers\windows-powershell\install-suite.ps1
```

On both platforms the Vanta Prime service wrapper loads the Vanta Desk token file at start time and sets `VANTA_DESK_URL=http://127.0.0.1:18790`, so the token is never stored in a plist or task definition. Details: [`../installers/macos-launchd/README.md`](../installers/macos-launchd/README.md) and [`../installers/windows-powershell/README.md`](../installers/windows-powershell/README.md).

## 4. Operator Console: Desk panel

Open the Vanta Prime Operator Console and go to `#/activity/desk` (for example `http://127.0.0.1:18789/#/activity/desk`). The Desk panel shows Desk status and version, active sessions, a live observation of the desktop, pending approval cards, and audit verification.

## 5. Agent-loop tools

Vanta Prime exposes these Vanta Desk tools to its agent loop:

| Tool | Purpose |
| --- | --- |
| `desk_doctor` | Readiness, adapter, version, active sessions |
| `desk_session_create` | Create a revocable, scoped session (deny-by-default) |
| `desk_session_list` | List live sessions |
| `desk_session_revoke` | Revoke a session |
| `desk_observe` | Capture an observation bound to a session |
| `desk_act` | Propose an action tied to an observation; approval-gated when the scope is `ask` |
| `desk_approvals_list` | List pending approval cards |
| `desk_approval_decide` | Record an operator approve or deny decision |
| `desk_audit_verify` | Verify the hash-chained audit log |

The starter skill [`../addons/skills/desk-safe-operator/SKILL.md`](../addons/skills/desk-safe-operator/SKILL.md) describes the recommended order.

## 6. Approval cards

Input scopes set to `ask` make actions wait for an operator decision. Pending cards appear in the Desk panel and in the Vanta Desk console at `http://127.0.0.1:18790/`. An approval is bound to the exact arguments of the proposed action, so a changed action needs a new decision. Agents must not approve their own actions.

## 7. Audit chain verification

Vanta Desk appends every decision and execution to a SHA-256 hash-chained audit log. Verify it:

- from Vanta Prime: `GET /api/desk/audit/verify` or the `desk_audit_verify` tool
- from the command line: `vanta-desk audit verify --audit-db ~/.local/share/vanta-desk/audit.db` (see `vanta-desk audit --help`)

A `valid: false` result means the chain was modified or broken. Stop and investigate before continuing.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| `/api/desk/status` returns `configured: false` | Vanta Prime does not see `VANTA_DESK_URL`. Restart the service after installing the drop-in. |
| `configured: true`, `healthy: false` | `systemctl --user status vanta-desk.service`; confirm both sides use the same token file. |
| `401` from `/api/desk/*` | The request needs the Vanta Prime gateway token (`~/.vanta-prime/gateway.token`). |
| Observation shows only a bare desktop frame | The accessibility service (AT-SPI2 on Linux) may be disabled. Screen capture can still work. |

## Rollback

```bash
./installers/linux-systemd/uninstall-suite.sh            # keeps audit database and token file
./installers/linux-systemd/uninstall-suite.sh --restore  # also restores the newest install backup
```
