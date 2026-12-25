# Vanta Prime in Docker Compose, wired to host Vanta Desk

This setup runs **Vanta Prime** in a container and connects it to **Vanta Desk** running natively on the host.

## Why Vanta Desk runs on the host

Vanta Desk observes and controls the real desktop. It captures the screen, reads the accessibility tree, and sends pointer and keyboard input through host operating system services:

- Linux: the XDG desktop portal, PipeWire, libei/EIS, Hyprland IPC, X11, and AT-SPI2
- macOS: ScreenCaptureKit/CoreGraphics, the Accessibility API, and CGEvent, all gated by TCC
- Windows: Windows Graphics Capture, UI Automation, and SendInput

A container is isolated from those desktop services, and giving a container that access would weaken the isolation containers are meant to provide. So Vanta Desk stays a native host process (systemd user service or launchd LaunchAgent), and only Vanta Prime is containerized.

## Loopback wiring

Both services listen on loopback only. With the default bridge network, `127.0.0.1` inside the container is the container itself, not the host. This compose file therefore uses `network_mode: host`, so the container shares the host network and can reach `http://127.0.0.1:18790` while Vanta Prime still binds `127.0.0.1:18789`.

Host networking is supported by Docker Engine on Linux. Docker Desktop on macOS and Windows handles host networking differently; on those platforms run Vanta Prime natively.

Do not set `VANTA_DESK_ALLOW_REMOTE=1` to work around networking. That option lets Vanta Prime talk to a non-loopback Desk URL and is not needed here.

## Steps

1. Install and start Vanta Desk on the host, for example with [`../linux-systemd/install-suite.sh`](../linux-systemd/install-suite.sh).
2. Check out Vanta Prime at the commit pinned in [`../../suite.manifest.json`](../../suite.manifest.json).
3. Configure and start:

```bash
cd installers/docker-compose
cp .env.example .env
# Edit .env: set VANTA_PRIME_DIR, and set VANTA_DESK_GATEWAY_TOKEN to the value
# in ~/.config/vanta-desk/gateway.env (do not print it in shared logs).
chmod 600 .env
docker compose up -d
docker compose logs -f vanta-prime
```

4. Open `http://127.0.0.1:18789/#/activity/desk`. The Vanta Prime gateway token is in the `vanta-prime-home` volume at `/var/lib/vanta-prime/gateway.token`.

Stop with `docker compose down`. Add `-v` only if you also want to delete the Vanta Prime home volume.
