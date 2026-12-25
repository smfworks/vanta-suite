<p align="center"><img src="docs/assets/vanta-suite-hero.jpg" alt="Vanta AI Agent Suite" width="100%"></p>

# Vanta AI Agent Suite

**Vanta AI Agent Suite** is the thin composition layer for the Vanta ecosystem. It pins the versions of Vanta components that have been verified to work together, and it ships the installers, service templates, wiring recipes, add-on starter packs, and cross-repo integration tests that connect them.

It does **not** contain core component source code. Each Vanta component stays standalone, with its own repository, releases, and versioned protocol.

## Components

| Component | Repository | Pinned version | Default address | Role |
| --- | --- | --- | --- | --- |
| Vanta Prime | [smfworks/vanta-prime](https://github.com/smfworks/vanta-prime) | release [`v0.1.2`](https://github.com/smfworks/vanta-prime/releases/tag/v0.1.2) @ `4fef116` | `127.0.0.1:18789` | Agent runtime, gateway, and Operator Console |
| Vanta Desk | [smfworks/vanta-desk](https://github.com/smfworks/vanta-desk) | signed release [`v0.1.1`](https://github.com/smfworks/vanta-desk/releases/tag/v0.1.1) @ `0786ad2` | `127.0.0.1:18790` | Cross-platform computer-use engine (`vanta.desk/v1`) |
| Vanta Guard | [smfworks/vanta-guard](https://github.com/smfworks/vanta-guard) | signed release [`v0.1.0`](https://github.com/smfworks/vanta-guard/releases/tag/v0.1.0) @ `36d6323` | `127.0.0.1:18791` | Human-in-the-loop approval overlay & audit log (`vanta.guard/v1`) |
| Future Vanta components | — | — | — | Added through [`recipes/adding-a-component.md`](recipes/adding-a-component.md) |

The exact pins, SHA-256 checksums for all six Vanta Desk release targets, ports, protocol versions, and required environment variables live in [`suite.manifest.json`](suite.manifest.json).

## Quickstart (Linux, systemd user services)

```bash
git clone https://github.com/smfworks/vanta-suite.git
cd vanta-suite

# See what the installer would do, without changing anything
./installers/linux-systemd/install-suite.sh --dry-run

# Install the pinned Vanta Desk release and wire Vanta Prime to it
./installers/linux-systemd/install-suite.sh

# Read-only health and interop check (never prints tokens)
./addons/scripts/verify-stack.sh
```

Then open the Vanta Prime Operator Console and go to **Desk** (`http://127.0.0.1:18789/#/activity/desk`).

Vanta Prime itself is installed from its own repository (see its `install.sh`). The suite installer wires an existing Vanta Prime user service to Vanta Desk; it does not replace the Vanta Prime install.

## Installers by platform

| Platform | Folder | Service manager | Installs |
| --- | --- | --- | --- |
| Linux | [`installers/linux-systemd/`](installers/linux-systemd/README.md) | `systemd --user` | Pinned Vanta Desk, plus a drop-in that wires an existing Vanta Prime user service to it |
| macOS | [`installers/macos-launchd/`](installers/macos-launchd/README.md) | `launchd` LaunchAgents | Pinned Vanta Desk and pinned Vanta Prime, wired together |
| Windows | [`installers/windows-powershell/`](installers/windows-powershell/README.md) | PowerShell, per-user Scheduled Tasks | Pinned Vanta Desk and pinned Vanta Prime, wired together |
| Containers | [`installers/docker-compose/`](installers/docker-compose/README.md) | Docker Compose | Vanta Prime container wired to host-native Vanta Desk |

macOS:

```bash
./installers/macos-launchd/install-suite.sh --dry-run
./installers/macos-launchd/install-suite.sh
```

Windows (Windows PowerShell 5.1 or PowerShell 7):

```powershell
.\installers\windows-powershell\install-suite.ps1 -DryRun
.\installers\windows-powershell\install-suite.ps1
```

Every installer supports a dry run, backs up files before replacing them, keeps an existing gateway token, and binds both components to loopback only.

## Architecture boundary

`vanta-suite` owns only:

- pinned compatibility manifests
- stack installers and service templates
- wiring recipes
- cross-component add-ons and starter packs
- cross-repo integration smoke tests

Core clients, protocols, gateways, and UI stay in the component repositories. See [ARCHITECTURE.md](ARCHITECTURE.md).

## Recipes

- [Vanta Prime + Vanta Desk](recipes/prime-plus-desk.md) & [Prime + Desk + Guard](recipes/prime-desk-guard.md): end-to-end wiring, the Desk panel, agent-loop tools, approval cards, and audit verification.
- [Vanta Desk MCP clients](recipes/desk-mcp-clients.md): `vanta-desk mcp serve` over stdio with scoped sessions and approval gates.
- [Adding a component](recipes/adding-a-component.md): checklist for wiring component #3 and beyond.

## Add-ons

- [`addons/mcp/vanta-desk.mcp.json`](addons/mcp/vanta-desk.mcp.json): MCP server config snippet.
- [`addons/skills/desk-safe-operator/SKILL.md`](addons/skills/desk-safe-operator/SKILL.md): starter skill for the observe, verify, approval-gated act, audit-verify workflow.
- [`addons/scripts/verify-stack.sh`](addons/scripts/verify-stack.sh): read-only stack check.

## Roadmap (Proposed Components)

Proposed future components are described as draft specs in [`docs/roadmap/`](docs/roadmap/README.md). They are not implemented yet and are not part of the pinned suite.

| Component | Description | Status |
| --- | --- | --- |
| [`vanta-guard`](docs/roadmap/vanta-guard.md) | Human-in-the-loop approval overlay and immutable audit log | **Shipped** (`v0.1.0`, [smfworks/vanta-guard](https://github.com/smfworks/vanta-guard)) |
| [`vanta-vault`](docs/roadmap/vanta-vault.md) | Scoped local memory and context engine | Repo initialized ([smfworks/vanta-vault](https://github.com/smfworks/vanta-vault)) |
| [`vanta-web`](docs/roadmap/vanta-web.md) | Sandboxed browser and DOM automation addon | Draft / Proposed |
| [`vanta-pulse`](docs/roadmap/vanta-pulse.md) | Linux-native event and trigger bus | Draft / Proposed |
| [`vanta-link`](docs/roadmap/vanta-link.md) | Ambient voice and encrypted remote interface | Draft / Proposed |

## Continuous integration

Every push and pull request runs:

1. `lint-and-validate` (Ubuntu): JSON validation, `shellcheck`, `bash -n`, Docker Compose validation, and Linux and macOS installer dry runs.
2. `macos-launchd` (macOS): `plutil -lint` on the LaunchAgent templates and macOS installer dry runs.
3. `windows-powershell` (Windows): PowerShell parser checks and installer dry runs under both Windows PowerShell 5.1 and PowerShell 7.
4. `cross-repo-integration-smoke`: downloads the pinned signed Vanta Desk release, verifies its SHA-256, builds the pinned Vanta Prime commit, starts both on loopback, and runs [`tests/integration-smoke.mjs`](tests/integration-smoke.mjs).

## Uninstall

```bash
./installers/linux-systemd/uninstall-suite.sh          # keeps the audit database and gateway token file
./installers/linux-systemd/uninstall-suite.sh --purge  # also removes the audit database and gateway token file
```

macOS and Windows:

```bash
./installers/macos-launchd/uninstall-suite.sh
```

```powershell
.\installers\windows-powershell\uninstall-suite.ps1
```

Backups made by the installer are kept in `~/rollback/vanta-suite-<timestamp>/`.

## License

MIT. Copyright (c) 2026 SMF Works. See [LICENSE](LICENSE).
