# Recipe: adding a Vanta component

Use this checklist when a new Vanta component (component #3 and later) should join the suite.

## Boundary

The new component keeps its own repository, releases, and protocol. The suite only records how it fits with the others and how to install, wire, and test it. Do not copy component source code into this repository.

## Checklist

- [ ] **Manifest entry.** Add the component under `components` in [`../suite.manifest.json`](../suite.manifest.json):
  - `repository`
  - pinned `commit` and/or signed release `tag`, with the commit the tag points to
  - `assets` with the SHA-256 of every release archive, copied from the release checksum file
  - default loopback `bind` address
  - `protocol` name and version
  - `required_env` and `optional_env`
- [ ] **Protocol contract.** Document the loopback protocol: transport, authentication, version negotiation, and which existing component calls it. Default to loopback only and bearer authentication.
- [ ] **Compatibility.** Record which versions of the other components were tested with it, and update pins only after the integration test passes.
- [ ] **Service wiring.** Add a service template or drop-in for each supported platform (`installers/linux-systemd/`, `installers/macos-launchd/`, `installers/docker-compose/`) that passes the new component's URL and token through environment files, never through command-line arguments or committed files.
- [ ] **Installer.** Extend `install-suite.sh` and `uninstall-suite.sh` or add a component-specific installer that backs up before changing, verifies checksums and fails closed, creates secrets with a CSPRNG if absent, never prints secrets, and supports `--dry-run`.
- [ ] **Recipe.** Add `recipes/<components>.md` with an end-to-end wiring guide, verification steps, and rollback.
- [ ] **Add-on pack.** Add optional starter skills, MCP configuration, or scripts under `addons/` if useful.
- [ ] **Verification script.** Extend `addons/scripts/verify-stack.sh` with read-only checks for the new component, including a check that responses do not leak tokens.
- [ ] **CI smoke test.** Extend `.github/workflows/ci.yml` and `tests/integration-smoke.mjs` so CI downloads or checks out the pinned version, starts it with the rest of the stack, and verifies interoperation.
- [ ] **Docs.** Add the component to the table in [`../README.md`](../README.md).
- [ ] **Privacy.** Confirm the change contains no personal information, private hostnames, or secrets.

## Manifest entry template

```json
"vanta-<component>": {
  "repository": "smfworks/vanta-<component>",
  "role": "<short description>",
  "release": {
    "tag": "v0.1.0",
    "version": "0.1.0",
    "commit": "<40-character commit SHA>",
    "signed": true,
    "base_url": "https://github.com/smfworks/vanta-<component>/releases/download/v0.1.0",
    "checksums_file": "SHA256SUMS.txt"
  },
  "protocol": "vanta.<component>/v1",
  "bind": "127.0.0.1:<port>",
  "url": "http://127.0.0.1:<port>",
  "required_env": [],
  "assets": {}
}
```

Also add a `wiring` entry describing which component connects to it and through which environment variables.
