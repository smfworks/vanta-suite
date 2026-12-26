#!/bin/sh
# LaunchAgent wrapper for Vanta Prime on macOS (loopback only).
#
# install-prime.sh writes this file with the absolute Node.js path and the
# Vanta Prime checkout path filled in. When the Vanta Desk gateway token file
# exists, it is loaded here so Vanta Prime can reach Vanta Desk on
# 127.0.0.1:18790. The token is never written into the LaunchAgent plist and
# never printed.
set -eu

NODE_BIN="__NODE__"
PRIME_DIR="__PRIME_DIR__"
PRIME_HOME="${VANTA_HOME:-${HOME}/.vanta-prime}"
DESK_ENV_FILE="${HOME}/.config/vanta-desk/gateway.env"
GUARD_ENV_FILE="${HOME}/.config/vanta-guard/guard.env"

PATH="$(dirname "${NODE_BIN}"):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export PATH

if [ -r "${DESK_ENV_FILE}" ]; then
  set -a
  # shellcheck source=/dev/null
  . "${DESK_ENV_FILE}"
  set +a
  if [ -n "${VANTA_DESK_GATEWAY_TOKEN:-}" ]; then
    VANTA_DESK_URL="${VANTA_DESK_URL:-http://127.0.0.1:18790}"
    # VANTA_DESK_TOKEN is accepted by Vanta Prime as a fallback name.
    VANTA_DESK_TOKEN="${VANTA_DESK_TOKEN:-${VANTA_DESK_GATEWAY_TOKEN}}"
    export VANTA_DESK_URL VANTA_DESK_TOKEN
  fi
fi

guard_required="__GUARD_REQUIRED__"
unset VANTA_GUARD_TOKEN
if [ -f "${GUARD_ENV_FILE}" ] && [ -r "${GUARD_ENV_FILE}" ]; then
  VANTA_GUARD_TOKEN="$(sed -n 's/^VANTA_GUARD_TOKEN=//p' "${GUARD_ENV_FILE}")"
fi
case "${VANTA_GUARD_TOKEN:-}" in
  ''|*[!A-Za-z0-9._~+/=-]*)
    unset VANTA_GUARD_TOKEN
    if [ "$guard_required" != 0 ]; then
      echo "Required Guard token unavailable" >&2
      exit 1
    fi ;;
  *)
    VANTA_GUARD_URL="${VANTA_GUARD_URL:-http://127.0.0.1:18791}"
    export VANTA_GUARD_URL VANTA_GUARD_TOKEN ;;
esac

VANTA_HOST=127.0.0.1
VANTA_PORT=18789
export VANTA_HOST VANTA_PORT

exec "${NODE_BIN}" "${PRIME_DIR}/packages/cli/dist/bin.js" start --foreground \
  --home "${PRIME_HOME}" --host 127.0.0.1 --port 18789
