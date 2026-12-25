#!/usr/bin/env bash
# Vanta AI Agent Suite uninstaller (macOS, launchd LaunchAgents).
#
# Unloads com.smfworks.vanta-prime and com.smfworks.vanta-desk, and removes
# their LaunchAgent plists, wrapper scripts, and the installed vanta-desk
# binary. The Vanta Prime checkout, the Vanta Prime home, the Vanta Desk audit
# database, and the gateway token file are preserved unless --purge is passed.
# Everything removed is first copied to
# ~/rollback/vanta-suite-macos-uninstall-<timestamp>/. Tokens are never printed.
#
# Compatible with the bash 3.2 shipped with macOS.
set -euo pipefail

PURGE=0
DRY_RUN=0
KEEP_DESK=0
KEEP_PRIME=0

DESK_BIN="${HOME}/.local/bin/vanta-desk"
DESK_CONFIG_DIR="${HOME}/.config/vanta-desk"
DESK_ENV_FILE="${DESK_CONFIG_DIR}/gateway.env"
DESK_WRAPPER="${DESK_CONFIG_DIR}/run-vanta-desk.sh"
DESK_DATA_DIR="${HOME}/.local/share/vanta-desk"
PRIME_CONFIG_DIR="${HOME}/.config/vanta-prime"
PRIME_WRAPPER="${PRIME_CONFIG_DIR}/run-vanta-prime.sh"
PRIME_DIR="${VANTA_PRIME_DIR:-${HOME}/src/vanta-prime}"
PRIME_HOME="${VANTA_HOME:-${HOME}/.vanta-prime}"
AGENT_DIR="${HOME}/Library/LaunchAgents"
DESK_PLIST="${AGENT_DIR}/com.smfworks.vanta-desk.plist"
PRIME_PLIST="${AGENT_DIR}/com.smfworks.vanta-prime.plist"

usage() {
  cat <<'EOF'
Usage: uninstall-suite.sh [--dry-run] [--purge] [--keep-desk] [--keep-prime]

  --dry-run     Print the planned actions without changing anything
  --purge       Also remove the Vanta Desk audit database, the gateway token
                file, the Vanta Prime home, and the Vanta Prime checkout
  --keep-desk   Leave the Vanta Desk LaunchAgent and files untouched
  --keep-prime  Leave the Vanta Prime LaunchAgent and files untouched
  --help, -h    Show this help
EOF
}

log() { printf '%s\n' "$*"; }
die() { printf 'uninstall-suite: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --purge) PURGE=1; shift ;;
    --keep-desk) KEEP_DESK=1; shift ;;
    --keep-prime) KEEP_PRIME=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" && "${DRY_RUN}" -ne 1 ]]; then
  die "this uninstaller supports macOS (launchd) only"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="${HOME}/rollback/vanta-suite-macos-uninstall-${STAMP}"
DOMAIN="gui/$(id -u)"

unload_agent() {
  local label="$1" plist="$2"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "[dry-run] launchctl bootout ${DOMAIN}/${label} (if loaded)"
    return 0
  fi
  if command -v launchctl >/dev/null 2>&1 && launchctl print "${DOMAIN}/${label}" >/dev/null 2>&1; then
    launchctl bootout "${DOMAIN}/${label}" >/dev/null 2>&1 || launchctl bootout "${DOMAIN}" "${plist}" >/dev/null 2>&1 || true
    log "Unloaded ${label}"
  fi
}

backup_then_remove() {
  local path="$1" name="$2"
  [[ -e "${path}" ]] || return 0
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "[dry-run] back up ${path} -> ${BACKUP_DIR}/${name} and remove it"
    return 0
  fi
  mkdir -p "${BACKUP_DIR}"
  if [[ -d "${path}" ]]; then cp -Rp "${path}" "${BACKUP_DIR}/${name}"; rm -rf "${path}"
  else cp -p "${path}" "${BACKUP_DIR}/${name}"; rm -f "${path}"; fi
  log "removed ${path} (backup: ${BACKUP_DIR}/${name})"
}

log "Vanta AI Agent Suite uninstaller (macOS)"

if [[ "${KEEP_PRIME}" -eq 0 ]]; then
  unload_agent "com.smfworks.vanta-prime" "${PRIME_PLIST}"
  backup_then_remove "${PRIME_PLIST}" "com.smfworks.vanta-prime.plist"
  backup_then_remove "${PRIME_WRAPPER}" "run-vanta-prime.sh"
else
  log "Keeping Vanta Prime (--keep-prime)"
fi

if [[ "${KEEP_DESK}" -eq 0 ]]; then
  unload_agent "com.smfworks.vanta-desk" "${DESK_PLIST}"
  backup_then_remove "${DESK_PLIST}" "com.smfworks.vanta-desk.plist"
  backup_then_remove "${DESK_WRAPPER}" "run-vanta-desk.sh"
  backup_then_remove "${DESK_BIN}" "vanta-desk"
else
  log "Keeping Vanta Desk (--keep-desk)"
fi

if [[ "${PURGE}" -eq 1 ]]; then
  if [[ "${KEEP_DESK}" -eq 0 ]]; then
    backup_then_remove "${DESK_ENV_FILE}" "gateway.env"
    backup_then_remove "${DESK_DATA_DIR}" "vanta-desk-data"
  fi
  if [[ "${KEEP_PRIME}" -eq 0 ]]; then
    backup_then_remove "${PRIME_HOME}" "vanta-prime-home"
    backup_then_remove "${PRIME_DIR}" "vanta-prime-checkout"
  fi
else
  log "preserved ${DESK_DATA_DIR} (audit database), ${DESK_ENV_FILE}, ${PRIME_HOME}, and ${PRIME_DIR}; pass --purge to remove them"
fi

log "Vanta Suite uninstall finished."
