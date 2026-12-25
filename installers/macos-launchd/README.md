# Vanta Desk on macOS (launchd LaunchAgent)

This folder wires the pinned Vanta Desk release as a per-user LaunchAgent bound to `127.0.0.1:18790`, and pairs it with Vanta Prime.

## 1. Install the pinned binary

Pick the target for the Mac: `aarch64-apple-darwin` (Apple silicon) or `x86_64-apple-darwin` (Intel). The file name and SHA-256 are in [`../../suite.manifest.json`](../../suite.manifest.json).

```bash
TARGET=aarch64-apple-darwin   # or x86_64-apple-darwin
FILE="$(python3 -c 'import json,sys; print(json.load(open("suite.manifest.json"))["components"]["vanta-desk"]["assets"][sys.argv[1]]["file"])' "$TARGET")"
SHA="$(python3 -c 'import json,sys; print(json.load(open("suite.manifest.json"))["components"]["vanta-desk"]["assets"][sys.argv[1]]["sha256"])' "$TARGET")"
BASE="$(python3 -c 'import json; print(json.load(open("suite.manifest.json"))["components"]["vanta-desk"]["release"]["base_url"])')"
curl -fsSL -o "/tmp/$FILE" "$BASE/$FILE"
echo "$SHA  /tmp/$FILE" | shasum -a 256 -c -    # stop here if this fails
tar -xzf "/tmp/$FILE" -C /tmp
mkdir -p ~/.local/bin
install -m 0755 "/tmp/${FILE%.tar.gz}/vanta-desk" ~/.local/bin/vanta-desk
```

## 2. Create the gateway token file (only if absent)

```bash
mkdir -p ~/.config/vanta-desk && chmod 700 ~/.config/vanta-desk
if [ ! -s ~/.config/vanta-desk/gateway.env ]; then
  ( umask 077 && printf 'VANTA_DESK_GATEWAY_TOKEN=%s\n' "$(openssl rand -hex 32)" > ~/.config/vanta-desk/gateway.env )
fi
chmod 600 ~/.config/vanta-desk/gateway.env
```

## 3. Install the LaunchAgent

```bash
install -m 0700 installers/macos-launchd/run-vanta-desk.sh ~/.config/vanta-desk/run-vanta-desk.sh
sed "s|__HOME__|$HOME|g" installers/macos-launchd/com.smfworks.vanta-desk.plist \
  > ~/Library/LaunchAgents/com.smfworks.vanta-desk.plist
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.smfworks.vanta-desk.plist
curl -fsS http://127.0.0.1:18790/healthz
```

To stop and remove it:

```bash
launchctl bootout "gui/$(id -u)" ~/Library/LaunchAgents/com.smfworks.vanta-desk.plist
rm ~/Library/LaunchAgents/com.smfworks.vanta-desk.plist
```

## macOS privacy permissions (TCC)

Vanta Desk uses native macOS APIs that are protected by Transparency, Consent, and Control (TCC):

- **Screen Recording** is required to capture the screen for `desk.observe`.
- **Accessibility** is required to read the accessibility tree and to synthesize pointer and keyboard input.

Grant these in **System Settings > Privacy & Security** to the app that launches Vanta Desk. For a LaunchAgent, macOS attributes the permission to the responsible process, which is usually the `vanta-desk` binary itself or the terminal used to start it. If observation fails closed with a permission error, add `~/.local/bin/vanta-desk` to both lists, then restart the LaunchAgent:

```bash
launchctl kickstart -k "gui/$(id -u)/com.smfworks.vanta-desk"
```

Vanta Desk does not bypass TCC. Without these permissions it reports that the Computer plane is not ready rather than capturing or acting.

## Pairing with Vanta Prime

Start Vanta Prime with the same token and the loopback Desk URL:

```bash
set -a; . ~/.config/vanta-desk/gateway.env; set +a
VANTA_DESK_URL=http://127.0.0.1:18790 vanta start --foreground --host 127.0.0.1 --port 18789
```

If Vanta Prime runs as a LaunchAgent too, add `VANTA_DESK_URL` to its environment and load the token from the same `gateway.env` through a wrapper, rather than writing the token into a plist.

Then open `http://127.0.0.1:18789/#/activity/desk`. See [../../recipes/prime-plus-desk.md](../../recipes/prime-plus-desk.md).
