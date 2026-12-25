#!/usr/bin/env bash
# Vanta Guard installer (Linux, systemd --user).
#
# Installs the pinned, checksum-verified Vanta Guard release, creates the
# loopback token file (0600) if absent, installs vanta-guard.service, and
# installs the vanta-prime.service drop-in. Existing files are backed up before
# replacement. Existing tokens are never rotated and never printed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MANIFEST="${VANTA_SUITE_MANIFEST:-${SUITE_ROOT}/suite.manifest.json}"

DRY_RUN=0
NO_START=0
SKIP_VERIFY=0

BIN_DIR="${HOME}/.local/bin"
BIN_PATH="${BIN_DIR}/vanta-guard"
CONFIG_DIR="${HOME}/.config/vanta-guard"
ENV_FILE="${CONFIG_DIR}/guard.env"
DATA_DIR="${HOME}/.local/share/vanta-guard"
UNIT_DIR="${HOME}/.config/systemd/user"
UNIT_PATH="${UNIT_DIR}/vanta-guard.service"
DROPIN_DIR="${UNIT_DIR}/vanta-prime.service.d"
DROPIN_PATH="${DROPIN_DIR}/vanta-guard.conf"

usage() {
  cat <<'EOF'
Usage: install-guard.sh [--dry-run] [--no-start] [--skip-verify] [--manifest <path>]
EOF
}

log() { printf '%s\n' "$*"; }
die() { printf 'install-guard: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --no-start) NO_START=1; shift ;;
    --skip-verify) SKIP_VERIFY=1; shift ;;
    --manifest) [[ $# -ge 2 ]] || die "--manifest needs a path"; MANIFEST="$2"; shift 2 ;;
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

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "$1 is required but was not found on PATH"; }

[[ "$(uname -s)" == "Linux" ]] || die "this installer supports Linux with systemd --user only"
need_cmd python3
need_cmd curl
need_cmd tar
need_cmd sha256sum
[[ -f "${MANIFEST}" ]] || die "manifest not found: ${MANIFEST}"

case "$(uname -m)" in
  x86_64|amd64) TARGET="x86_64-unknown-linux-gnu" ;;
  aarch64|arm64) TARGET="aarch64-unknown-linux-gnu" ;;
  *) die "unsupported architecture: $(uname -m)" ;;
esac

readarray -t PIN < <(python3 - "${MANIFEST}" "${TARGET}" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
g = m["components"]["vanta-guard"]
a = g["assets"][sys.argv[2]]
print(g["release"]["tag"])
print(g["release"]["base_url"])
print(a["file"])
print(a["sha256"])
PY
)
TAG="${PIN[0]}"
BASE_URL="${PIN[1]}"
ASSET_FILE="${PIN[2]}"
ASSET_SHA="${PIN[3]}"
DOWNLOAD_URL="${BASE_URL}/${ASSET_FILE}"

ROLLBACK_DIR="${HOME}/rollback/vanta-guard-$(date +%Y%m%d-%H%M%S)"
backup_if_exists() {
  local p="$1"
  if [[ -e "$p" ]]; then
    run mkdir -p "${ROLLBACK_DIR}"
    run cp -a "$p" "${ROLLBACK_DIR}/"
  fi
}

log "Vanta Guard installer (Linux systemd --user)"
log "  target:  ${TARGET}"
log "  release: ${TAG}"

if [[ "${DRY_RUN}" -eq 1 ]]; then
  log "[dry-run] would download ${DOWNLOAD_URL} and verify SHA-256 ${ASSET_SHA}"
  log "[dry-run] would install binary to ${BIN_PATH}"
  log "[dry-run] would ensure 0600 token file at ${ENV_FILE}"
  log "[dry-run] would install ${UNIT_PATH} and ${DROPIN_PATH}"
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

curl -fsSL -o "${TMP_DIR}/${ASSET_FILE}" "${DOWNLOAD_URL}"
printf '%s  %s\n' "${ASSET_SHA}" "${TMP_DIR}/${ASSET_FILE}" | sha256sum -c - >/dev/null
tar -xzf "${TMP_DIR}/${ASSET_FILE}" -C "${TMP_DIR}"
EXTRACTED_BIN="$(find "${TMP_DIR}" -maxdepth 2 -type f -name vanta-guard | head -n 1)"
[[ -n "${EXTRACTED_BIN}" ]] || die "vanta-guard binary not found in archive"

mkdir -p "${BIN_DIR}" "${CONFIG_DIR}" "${DATA_DIR}" "${UNIT_DIR}" "${DROPIN_DIR}"
chmod 700 "${CONFIG_DIR}" "${DATA_DIR}"

backup_if_exists "${BIN_PATH}"
install -m 0755 "${EXTRACTED_BIN}" "${BIN_PATH}"

if [[ ! -f "${ENV_FILE}" ]]; then
  TOKEN="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
  (umask 077 && printf 'VANTA_GUARD_TOKEN=%s\n' "${TOKEN}" > "${ENV_FILE}")
  chmod 600 "${ENV_FILE}"
  unset TOKEN
  log "Created loopback token file: ${ENV_FILE} (mode 0600)"
else
  chmod 600 "${ENV_FILE}"
  log "Keeping existing token file: ${ENV_FILE}"
fi

backup_if_exists "${UNIT_PATH}"
install -m 0644 "${SCRIPT_DIR}/vanta-guard.service" "${UNIT_PATH}"

backup_if_exists "${DROPIN_PATH}"
install -m 0644 "${SCRIPT_DIR}/vanta-prime-guard.dropin.conf" "${DROPIN_PATH}"

if [[ "${NO_START}" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
  systemctl --user daemon-reload
  systemctl --user enable --now vanta-guard.service
  if systemctl --user is-active --quiet vanta-prime.service 2>/dev/null; then
    systemctl --user restart vanta-prime.service
  fi
  if [[ "${SKIP_VERIFY}" -eq 0 ]]; then
    for _ in $(seq 1 20); do
      if curl -fsS http://127.0.0.1:18791/healthz >/dev/null 2>&1; then
        log "Vanta Guard is healthy on http://127.0.0.1:18791"
        break
      fi
      sleep 0.5
    done
  fi
fi

log "Vanta Guard install finished."
