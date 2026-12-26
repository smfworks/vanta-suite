# macOS installer (launchd LaunchAgents)

Installs the pinned Vanta Desk, Vanta Guard, and Vanta Prime releases from [`../../suite.manifest.json`](../../suite.manifest.json) as per-user LaunchAgents, all bound to loopback only:

| Component | LaunchAgent | Address |
| --- | --- | --- |
| Vanta Desk | `com.smfworks.vanta-desk` | `127.0.0.1:18790` |
| Vanta Guard | `com.smfworks.vanta-guard` | `127.0.0.1:18791` |
| Vanta Prime | `com.smfworks.vanta-prime` | `127.0.0.1:18789` |

## Requirements

- macOS on Apple silicon or Intel
- `git`, `curl`, `tar`, `python3`, and `shasum` (included with macOS and the Xcode Command Line Tools)
- For Vanta Prime: Node.js 22 or newer and pnpm 9 or newer. If `pnpm` is not on `PATH`, set `PNPM_BIN` to its location.

## Install the suite

```bash
git clone https://github.com/smfworks/vanta-suite.git
cd vanta-suite

./installers/macos-launchd/install-suite.sh --dry-run   # show planned actions, change nothing
./installers/macos-launchd/install-suite.sh             # Desk, Guard, then Prime
```

`install-suite.sh` options: `--no-start` (write files but do not load the LaunchAgents), `--skip-desk`, `--skip-prime`, `--skip-build`, `--restart`, `--prime-dir <path>`, and `--manifest <path>`.

To install or update only Vanta Prime, for example when Vanta Desk is already installed:

```bash
./installers/macos-launchd/install-prime.sh --dry-run
./installers/macos-launchd/install-prime.sh
```

## What the installer does

1. Backs up any file it is about to replace to `~/rollback/vanta-suite-macos-<timestamp>/`.
2. **Vanta Desk.** If `~/.local/bin/vanta-desk` already reports the pinned version, it is kept. Otherwise the pinned archive for this Mac is downloaded, its SHA-256 is checked against the manifest (a mismatch stops the install), and the binary is installed.
3. Creates `~/.config/vanta-desk/gateway.env` (mode `0600`) with a new random token only if the file is absent. An existing token is kept. The token is never printed.
4. Installs the wrapper `~/.config/vanta-desk/run-vanta-desk.sh` and `~/Library/LaunchAgents/com.smfworks.vanta-desk.plist` when they differ from the templates.
5. Loads `com.smfworks.vanta-desk`. If it is already loaded and none of its files changed, it is left running.
6. **Vanta Guard.** Installs the pinned binary and registers the per-user login service on loopback port 18791 unless skipped.
7. **Vanta Prime.** Clones [smfworks/vanta-prime](https://github.com/smfworks/vanta-prime) into `~/src/vanta-prime` (or updates an existing clean checkout), checks out the pinned commit after confirming the pinned tag points to it, and runs `pnpm install --frozen-lockfile` and `pnpm build` when the source changed or no build exists. A checkout with uncommitted changes to tracked files is refused.
8. Runs `vanta init` for `~/.vanta-prime` only if it is not initialized yet.
9. Installs the wrapper `~/.config/vanta-prime/run-vanta-prime.sh` (mode `0700`) and `~/Library/LaunchAgents/com.smfworks.vanta-prime.plist`, loads `com.smfworks.vanta-prime`, and checks `http://127.0.0.1:18789/health`.

## How Vanta Prime reaches Guard and Desk

Guard installs before Prime and runs at login. Its installer preserves an existing `.config/vanta-guard/guard.env` under the user profile. Prime checks this file at every launch and refuses to start without a valid token. Use `--skip-guard` with the suite installer to skip Guard installation and make its token optional, or with the Prime installer alone to make the token optional. The suite uninstaller leaves Guard running. Stop and remove its login entry separately before deleting Guard files.

The Vanta Prime wrapper loads `~/.config/vanta-desk/gateway.env` when that file exists and sets `VANTA_DESK_URL=http://127.0.0.1:18790`. The token is read at start time, so it is never stored in the LaunchAgent plist and never appears in process arguments. Vanta Prime accepts `VANTA_DESK_GATEWAY_TOKEN` and, as a fallback, `VANTA_DESK_TOKEN`.

Then open `http://127.0.0.1:18789/#/activity/desk`. See [../../recipes/prime-plus-desk.md](../../recipes/prime-plus-desk.md).

## Files

| File | Purpose |
| --- | --- |
| [`install-suite.sh`](install-suite.sh) | Install Vanta Desk and Vanta Prime |
| [`install-prime.sh`](install-prime.sh) | Install or update only Vanta Prime and wire it to Vanta Desk |
| [`uninstall-suite.sh`](uninstall-suite.sh) | Unload and remove the LaunchAgents |
| [`com.smfworks.vanta-desk.plist`](com.smfworks.vanta-desk.plist) | Vanta Desk LaunchAgent template |
| [`run-vanta-desk.sh`](run-vanta-desk.sh) | Vanta Desk wrapper |
| [`com.smfworks.vanta-prime.plist`](com.smfworks.vanta-prime.plist) | Vanta Prime LaunchAgent template |
| [`run-vanta-prime.sh`](run-vanta-prime.sh) | Vanta Prime wrapper template |

## Status and logs

```bash
launchctl print "gui/$(id -u)/com.smfworks.vanta-prime"
launchctl print "gui/$(id -u)/com.smfworks.vanta-desk"
curl -fsS http://127.0.0.1:18789/health
curl -fsS http://127.0.0.1:18790/healthz
tail -n 50 ~/Library/Logs/vanta-prime.log ~/Library/Logs/vanta-desk.log
```

## Uninstall

```bash
./installers/macos-launchd/uninstall-suite.sh               # keeps data, tokens, Vanta Prime home and checkout
./installers/macos-launchd/uninstall-suite.sh --keep-desk   # remove only Vanta Prime
./installers/macos-launchd/uninstall-suite.sh --purge       # also remove data, tokens, Vanta Prime home and checkout
```

Removed files are copied to `~/rollback/vanta-suite-macos-uninstall-<timestamp>/` first.

## macOS privacy permissions (TCC)

Vanta Desk uses native macOS APIs that are protected by Transparency, Consent, and Control (TCC):

- **Screen Recording** is required to capture the screen for `desk.observe`.
- **Accessibility** is required to read the accessibility tree and to synthesize pointer and keyboard input.

Grant these in **System Settings > Privacy & Security** to the app that launches Vanta Desk. For a LaunchAgent, macOS attributes the permission to the responsible process, which is usually the `vanta-desk` binary itself or the terminal used to start it. If observation fails closed with a permission error, add `~/.local/bin/vanta-desk` to both lists, then restart the LaunchAgent:

```bash
launchctl kickstart -k "gui/$(id -u)/com.smfworks.vanta-desk"
```

Vanta Desk does not bypass TCC. Without these permissions it reports that the Computer plane is not ready rather than capturing or acting.
