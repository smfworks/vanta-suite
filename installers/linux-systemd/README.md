# Linux installer (systemd --user)

See [../../recipes/prime-plus-desk.md](../../recipes/prime-plus-desk.md) for the full guide.

```bash
./install-suite.sh --dry-run   # show planned actions, change nothing
./install-suite.sh             # install pinned Vanta Desk, token file, unit, and Vanta Prime drop-in
./uninstall-suite.sh           # remove service, drop-in, and binary; keep audit database and token file
./uninstall-suite.sh --purge   # also remove audit database and token file (backed up first)
```

| File | Installed to |
| --- | --- |
| pinned `vanta-desk` release binary | `~/.local/bin/vanta-desk` |
| generated gateway token (only if absent, mode `0600`) | `~/.config/vanta-desk/gateway.env` |
| [`vanta-desk.service`](vanta-desk.service) | `~/.config/systemd/user/vanta-desk.service` |
| [`vanta-prime-desk.dropin.conf`](vanta-prime-desk.dropin.conf) | `~/.config/systemd/user/vanta-prime.service.d/vanta-desk.conf` |

Backups are written to `~/rollback/vanta-suite-<timestamp>/` by the installer and `~/rollback/vanta-suite-uninstall-<timestamp>/` by the uninstaller.
