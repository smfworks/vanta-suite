#!/bin/sh
# LaunchAgent wrapper for Vanta Guard on macOS.
# Loads VANTA_GUARD_TOKEN from guard.env (mode 0600) and serves on loopback only.
set -eu
ENV_FILE="${HOME}/.config/vanta-guard/guard.env"
if [ ! -r "${ENV_FILE}" ]; then
  echo "vanta-guard: missing ${ENV_FILE}" >&2
  exit 1
fi
set -a
# shellcheck source=/dev/null
. "${ENV_FILE}"
set +a
mkdir -p "${HOME}/.local/share/vanta-guard"
exec "${HOME}/.local/bin/vanta-guard" serve --bind 127.0.0.1:18791 --audit-db "${HOME}/.local/share/vanta-guard/audit.db" --prompt auto
