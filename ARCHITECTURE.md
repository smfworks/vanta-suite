# Architecture

## The thin-suite rule

The Vanta AI Agent Suite is a composition layer. It connects Vanta components; it does not reimplement them.

1. **Each component stays standalone.** Vanta Prime and Vanta Desk each have their own repository, versioning, releases, and tests. Either one can be used without the suite and without the other.
2. **Components talk over versioned protocols.** Vanta Prime reaches Vanta Desk through `vanta.desk/v1` on loopback HTTP. The protocol contract belongs to the component that defines it.
3. **The suite pins what was verified together.** `suite.manifest.json` records the exact Vanta Prime commit, the exact signed Vanta Desk release and commit, and the SHA-256 checksum of every release archive.
4. **The suite ships the glue.** Installers, service templates, wiring recipes, and optional add-on starter packs live here.
5. **The suite proves the glue.** Cross-repo CI downloads the pinned releases, starts them together, and checks that they interoperate.

## What must not live here

- Copies of core source from `vanta-prime` or `vanta-desk` (for example, the Vanta Desk client inside Vanta Prime). Duplicating client code here would create version skew between the suite and the component that owns the protocol.
- Component-specific policy engines, protocol implementations, or UI.

If a piece of glue needs a code change inside a component, that change belongs in the component repository, and the suite then updates its pin.

## Layout

```
suite.manifest.json          Pinned compatibility manifest
installers/
  linux-systemd/             install-suite.sh, uninstall-suite.sh, unit and drop-in templates
  macos-launchd/             install-suite.sh, install-prime.sh, uninstall-suite.sh, LaunchAgent templates, TCC notes
  windows-powershell/        install-suite.ps1, install-desk.ps1, install-prime.ps1, uninstall-suite.ps1
  docker-compose/            Vanta Prime container wired to host-native Vanta Desk
recipes/                     Wiring guides and the checklist for new components
addons/
  mcp/                       MCP client configuration
  skills/                    Starter skills
  scripts/                   Read-only verification
tests/                       Manifest validation and cross-repo integration smoke test
.github/workflows/ci.yml     lint-and-validate + macos-launchd + windows-powershell + cross-repo-integration-smoke
```

## Trust and safety defaults

- **Loopback only.** Vanta Prime listens on `127.0.0.1:18789` and Vanta Desk on `127.0.0.1:18790`. Vanta Prime refuses a non-loopback `VANTA_DESK_URL` unless `VANTA_DESK_ALLOW_REMOTE=1` is set explicitly.
- **Verified downloads.** The installer and CI check the Vanta Desk archive SHA-256 against `suite.manifest.json` and fail closed on a mismatch.
- **Tokens stay in files.** The shared gateway token lives in `~/.config/vanta-desk/gateway.env` with mode `0600` (on Windows, `%USERPROFILE%\.config\vanta-desk\gateway.env`, ACL-restricted to the current user). Service wrappers load it at start time, so it is never stored in a LaunchAgent plist or a Scheduled Task definition. Scripts never print it. The browser talks to Vanta Prime, and Vanta Prime proxies to Vanta Desk, so the Desk token is never sent to the browser.
- **Back up before changing.** The installer copies any existing binary, unit file, drop-in, and token file into `~/rollback/vanta-suite-<timestamp>/` before replacing anything.
- **Deny by default.** Vanta Desk sessions start with every scope off unless a scope is granted explicitly, and actions that need approval wait for an operator decision.

## Version pinning model

| Field | Meaning |
| --- | --- |
| `components.vanta-prime.source.tag` | Vanta Prime release tag verified with the pinned Vanta Desk release |
| `components.vanta-prime.source.commit` | Exact Vanta Prime commit the release tag points to |
| `components.vanta-desk.release.tag` | Signed Vanta Desk release |
| `components.vanta-desk.release.commit` | Commit the signed tag points to |
| `components.vanta-desk.assets.*.sha256` | Expected SHA-256 of each release archive, taken from the release `SHA256SUMS.txt` |
| `components.*.bind` | Default loopback address |
| `components.vanta-desk.protocol` | Protocol version spoken between the components |

When a component releases a new version, update the pin in a pull request and let the cross-repo smoke test confirm the combination before merging.

## Vanta Guard (`vanta.guard/v1`, `127.0.0.1:18791`)

Vanta Guard runs as a loopback-only approval daemon (`127.0.0.1:18791` with bearer token `VANTA_GUARD_TOKEN`, or an optional `0600` Unix domain socket via `VANTA_GUARD_SOCKET`). When configured in Vanta Prime (`v0.1.2+`), elevated and approval-required actions synchronously call `guard.approve` and fail closed (`DENY`) on misconfiguration, transport errors, auth failures, or timeouts. Every decision and tool outcome is recorded in a SHA-256 hash-chained SQLite WAL audit log.
