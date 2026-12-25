#!/usr/bin/env bash
# Vanta AI Agent Suite uninstaller (Linux, systemd --user).
#
# Stops and disables vanta-desk.service, removes the suite-installed unit and
# the Vanta Prime drop-in, and removes the installed vanta-desk binary.
# The audit database and the gateway token file are preserved unless --purge
# is passed. Everything removed is first copied to ~/rollback/vanta-suite-uninstall-<timestamp>/.
# Vanta Prime itself is never removed. Tokens are never printed.
set -euo pipefail

PURGE=0
DRY_RUN=0
RESTORE=0

BIN_PATH="${HOME}/.local/bin/vanta-desk"
CONFIG_DIR="${HOME}/.config/vanta-desk"
ENV_FILE="${CONFIG_DIR}/gateway.env"
DATA_DIR="${HOME}/.local/share/vanta-desk"
UNIT_DIR="${HOME}/.config/systemd/user"
UNIT_PATH="${UNIT_DIR}/vanta-desk.service"
DROPIN_DIR="${UNIT_DIR}/vanta-prime.service.d"
DROPIN_PATH="${DROPIN_DIR}/vanta-desk.conf"

usage() {
  cat <<'EOF'
Usage: uninstall-suite.sh [--purge] [--restore] [--dry-run]

  --purge     Also remove the Vanta Desk audit database and gateway token file
  --restore   After removal, restore files from the newest ~/rollback/vanta-suite-<timestamp>/
              backup created by install-suite.sh (useful to return to a previous version)
  --dry-run   Print the planned actions without changing anything
  --help, -h  Show this help
EOF
}

log() { printf '%s\n' "$*"; }
die() { printf 'uninstall-suite: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --purge) PURGE=1; shift ;;
    --restore) RESTORE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

run() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="${HOME}/rollback/vanta-suite-uninstall-${STAMP}"

HAVE_SYSTEMD=0
if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
  HAVE_SYSTEMD=1
fi

if [[ "${HAVE_SYSTEMD}" -eq 1 ]]; then
  run systemctl --user disable --now vanta-desk.service || true
else
  log "systemd --user is not available; skipping service stop"
fi

backup_then_remove() {
  local path="$1" name="$2"
  if [[ -e "${path}" ]]; then
    run mkdir -p "${BACKUP_DIR}"
    run cp -p "${path}" "${BACKUP_DIR}/${name}"
    run rm -f "${path}"
    if [[ "${DRY_RUN}" -eq 1 ]]; then log "would remove ${path}"; else log "removed ${path} (backup: ${BACKUP_DIR}/${name})"; fi
  fi
}

backup_then_remove "${UNIT_PATH}" "vanta-desk.service"
backup_then_remove "${DROPIN_PATH}" "vanta-prime-desk.dropin.conf"
backup_then_remove "${BIN_PATH}" "vanta-desk"

if [[ -d "${DROPIN_DIR}" ]] && [[ "${DRY_RUN}" -eq 0 ]] && [[ -z "$(ls -A "${DROPIN_DIR}")" ]]; then
  rmdir "${DROPIN_DIR}"
fi

if [[ "${PURGE}" -eq 1 ]]; then
  backup_then_remove "${ENV_FILE}" "gateway.env"
  if [[ -d "${DATA_DIR}" ]]; then
    run mkdir -p "${BACKUP_DIR}"
    run cp -rp "${DATA_DIR}" "${BACKUP_DIR}/vanta-desk-data"
    run rm -rf "${DATA_DIR}"
    log "removed ${DATA_DIR} (backup: ${BACKUP_DIR}/vanta-desk-data)"
  fi
else
  log "preserved ${DATA_DIR} (audit database) and ${ENV_FILE}; pass --purge to remove them"
fi

if [[ "${RESTORE}" -eq 1 ]]; then
  LATEST="$(find "${HOME}/rollback" -maxdepth 1 -type d -name 'vanta-suite-2*' 2>/dev/null | sort | tail -n 1 || true)"
  if [[ -z "${LATEST}" ]]; then
    log "no install backup found under ~/rollback; nothing to restore"
  else
    log "restoring from ${LATEST}"
    [[ -f "${LATEST}/vanta-desk" ]] && run install -m 0755 "${LATEST}/vanta-desk" "${BIN_PATH}"
    [[ -f "${LATEST}/vanta-desk.service" ]] && run install -m 0644 "${LATEST}/vanta-desk.service" "${UNIT_PATH}"
    if [[ -f "${LATEST}/vanta-prime-desk.dropin.conf" ]]; then
      run mkdir -p "${DROPIN_DIR}"
      run install -m 0644 "${LATEST}/vanta-prime-desk.dropin.conf" "${DROPIN_PATH}"
    fi
    if [[ "${PURGE}" -eq 1 && -f "${LATEST}/gateway.env" ]]; then
      run mkdir -p "${CONFIG_DIR}"
      run install -m 0600 "${LATEST}/gateway.env" "${ENV_FILE}"
    fi
  fi
fi

if [[ "${HAVE_SYSTEMD}" -eq 1 ]]; then
  run systemctl --user daemon-reload
  if [[ -f "${UNIT_DIR}/vanta-prime.service" ]]; then
    log "Note: restart vanta-prime.service so it drops the Vanta Desk settings: systemctl --user restart vanta-prime.service"
  fi
fi

log "Vanta Suite uninstall finished."
