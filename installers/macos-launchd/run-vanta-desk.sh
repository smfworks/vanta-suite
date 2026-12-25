#!/bin/sh
# LaunchAgent wrapper for Vanta Desk on macOS.
# Loads the gateway token from gateway.env (mode 0600) and serves on loopback only.
set -eu
ENV_FILE="${HOME}/.config/vanta-desk/gateway.env"
if [ ! -r "${ENV_FILE}" ]; then
  echo "vanta-desk: missing ${ENV_FILE}" >&2
  exit 1
fi
set -a
# shellcheck source=/dev/null
. "${ENV_FILE}"
set +a
mkdir -p "${HOME}/.local/share/vanta-desk"
exec "${HOME}/.local/bin/vanta-desk" serve --bind 127.0.0.1:18790 --audit-db "${HOME}/.local/share/vanta-desk/audit.db"
