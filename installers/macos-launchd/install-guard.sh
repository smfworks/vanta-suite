#!/usr/bin/env bash
# Vanta Guard installer (macOS, launchd LaunchAgent).
# Compatible with the bash 3.2 shipped with macOS.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MANIFEST="${VANTA_SUITE_MANIFEST:-${SUITE_ROOT}/suite.manifest.json}"

DRY_RUN=0
NO_START=0

BIN_DIR="${HOME}/.local/bin"
BIN_PATH="${BIN_DIR}/vanta-guard"
CONFIG_DIR="${HOME}/.config/vanta-guard"
ENV_FILE="${CONFIG_DIR}/guard.env"
WRAPPER_PATH="${CONFIG_DIR}/run-vanta-guard.sh"
DATA_DIR="${HOME}/.local/share/vanta-guard"
AGENT_DIR="${HOME}/Library/LaunchAgents"
PLIST_PATH="${AGENT_DIR}/com.smfworks.vanta-guard.plist"
LABEL="com.smfworks.vanta-guard"

log() { printf '%s\n' "$*"; }
die() { printf 'install-guard: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --no-start) NO_START=1; shift ;;
    --manifest) [[ $# -ge 2 ]] || die "--manifest needs a path"; MANIFEST="$2"; shift 2 ;;
    --help|-h) log "Usage: install-guard.sh [--dry-run] [--no-start] [--manifest <path>]"; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" && "${DRY_RUN}" -ne 1 ]]; then
  die "this installer supports macOS (launchd) only"
fi
[[ -f "${MANIFEST}" ]] || die "manifest not found: ${MANIFEST}"

case "$(uname -m)" in
  arm64|aarch64) TARGET="aarch64-apple-darwin" ;;
  x86_64) TARGET="x86_64-apple-darwin" ;;
  *) die "unsupported architecture: $(uname -m)" ;;
esac

manifest_get() {
  python3 - "${MANIFEST}" "$1" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
cur = data
for part in sys.argv[2].split("."):
    cur = cur[part]
print(cur)
PY
}

TAG="$(manifest_get components.vanta-guard.release.tag)"
BASE_URL="$(manifest_get components.vanta-guard.release.base_url)"
ASSET_FILE="$(manifest_get "components.vanta-guard.assets.${TARGET}.file")"
ASSET_SHA="$(manifest_get "components.vanta-guard.assets.${TARGET}.sha256")"
DOWNLOAD_URL="${BASE_URL}/${ASSET_FILE}"

log "Vanta Guard installer (macOS launchd)"
log "  target:  ${TARGET}"
log "  release: ${TAG}"

if [[ "${DRY_RUN}" -eq 1 ]]; then
  log "[dry-run] would download ${DOWNLOAD_URL} and verify SHA-256 ${ASSET_SHA}"
  log "[dry-run] would install binary to ${BIN_PATH}"
  log "[dry-run] would ensure 0600 token file at ${ENV_FILE}"
  log "[dry-run] would install ${WRAPPER_PATH} and ${PLIST_PATH}"
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

curl -fsSL -o "${TMP_DIR}/${ASSET_FILE}" "${DOWNLOAD_URL}"
ACTUAL_SHA="$(shasum -a 256 "${TMP_DIR}/${ASSET_FILE}" | awk '{print $1}')"
[[ "${ACTUAL_SHA}" == "${ASSET_SHA}" ]] || die "SHA-256 mismatch for ${ASSET_FILE}"

tar -xzf "${TMP_DIR}/${ASSET_FILE}" -C "${TMP_DIR}"
EXTRACTED_BIN="$(find "${TMP_DIR}" -maxdepth 2 -type f -name vanta-guard | head -n 1)"
[[ -n "${EXTRACTED_BIN}" ]] || die "vanta-guard binary not found in archive"

ROLLBACK_DIR="${HOME}/rollback/vanta-guard-macos-$(date +%Y%m%d-%H%M%S)"
backup_if_exists() {
  if [[ -e "$1" ]]; then
    mkdir -p "${ROLLBACK_DIR}"
    cp -a "$1" "${ROLLBACK_DIR}/"
  fi
}

mkdir -p "${BIN_DIR}" "${CONFIG_DIR}" "${DATA_DIR}" "${AGENT_DIR}" "${HOME}/Library/Logs"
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

backup_if_exists "${WRAPPER_PATH}"
install -m 0700 "${SCRIPT_DIR}/run-vanta-guard.sh" "${WRAPPER_PATH}"

backup_if_exists "${PLIST_PATH}"
sed "s|__HOME__|${HOME}|g" "${SCRIPT_DIR}/com.smfworks.vanta-guard.plist" > "${PLIST_PATH}"
chmod 644 "${PLIST_PATH}"

if [[ "${NO_START}" -eq 0 ]]; then
  launchctl bootout "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || true
  launchctl bootstrap "gui/$(id -u)" "${PLIST_PATH}"
fi

log "Vanta Guard macOS install finished."
