#!/usr/bin/env bash
# Vanta AI Agent Suite installer (Linux, systemd --user).
#
# Installs the pinned, checksum-verified Vanta Desk release, creates the
# loopback gateway token file if it is absent, installs the Vanta Desk user
# service, and adds a drop-in that wires an existing vanta-prime.service to
# Vanta Desk.
#
# Safe and idempotent: existing files are backed up to
# ~/rollback/vanta-suite-<timestamp>/ before they are replaced, and an existing
# gateway token is never rotated. The gateway token is never printed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MANIFEST="${VANTA_SUITE_MANIFEST:-${SUITE_ROOT}/suite.manifest.json}"

DRY_RUN=0
NO_START=0
SKIP_VERIFY=0
SKIP_GUARD=0

BIN_DIR="${HOME}/.local/bin"
BIN_PATH="${BIN_DIR}/vanta-desk"
CONFIG_DIR="${HOME}/.config/vanta-desk"
ENV_FILE="${CONFIG_DIR}/gateway.env"
DATA_DIR="${HOME}/.local/share/vanta-desk"
UNIT_DIR="${HOME}/.config/systemd/user"
UNIT_PATH="${UNIT_DIR}/vanta-desk.service"
DROPIN_DIR="${UNIT_DIR}/vanta-prime.service.d"
DROPIN_PATH="${DROPIN_DIR}/vanta-desk.conf"

usage() {
  cat <<'EOF'
Usage: install-suite.sh [--dry-run] [--no-start] [--skip-verify] [--manifest <path>]

  --dry-run        Print the planned actions without changing anything
  --no-start       Install files but do not enable or start vanta-desk.service
  --skip-guard     Skip Guard installation
  --skip-verify    Do not run the post-install /healthz and desk.doctor checks
  --manifest PATH  Use an alternate suite.manifest.json
  --help, -h       Show this help
EOF
}

log() { printf '%s\n' "$*"; }
die() { printf 'install-suite: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --no-start) NO_START=1; shift ;;
    --skip-verify) SKIP_VERIFY=1; shift ;;
    --skip-guard) SKIP_GUARD=1; shift ;;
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

manifest_get() {
  python3 - "${MANIFEST}" "$1" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
node = data
for key in sys.argv[2].split("."):
    if not isinstance(node, dict) or key not in node:
        sys.exit("manifest key missing: " + sys.argv[2])
    node = node[key]
print(node)
PY
}

DESK_TAG="$(manifest_get components.vanta-desk.release.tag)"
DESK_VERSION="$(manifest_get components.vanta-desk.release.version)"
BASE_URL="$(manifest_get components.vanta-desk.release.base_url)"
ASSET="$(manifest_get "components.vanta-desk.assets.${TARGET}.file")"
EXPECTED_SHA="$(manifest_get "components.vanta-desk.assets.${TARGET}.sha256")"
DESK_BIND="$(manifest_get components.vanta-desk.bind)"
[[ "${EXPECTED_SHA}" =~ ^[0-9a-f]{64}$ ]] || die "manifest checksum for ${TARGET} is not a SHA-256 hex digest"
[[ "${DESK_BIND}" == 127.0.0.1:* ]] || die "manifest bind address must be loopback (127.0.0.1)"

DOWNLOAD_URL="${BASE_URL}/${ASSET}"
STAMP="$(date +%Y%m%d-%H%M%S)"
ROLLBACK_DIR="${HOME}/rollback/vanta-suite-${STAMP}"

log "Vanta AI Agent Suite installer"
log "  manifest:     ${MANIFEST}"
log "  vanta-desk:   ${DESK_TAG} (${TARGET})"
log "  archive:      ${DOWNLOAD_URL}"
log "  sha256:       ${EXPECTED_SHA}"
log "  bind:         ${DESK_BIND}"
log "  rollback dir: ${ROLLBACK_DIR}"

WORK_DIR=""
cleanup() { if [[ -n "${WORK_DIR}" && -d "${WORK_DIR}" ]]; then rm -rf "${WORK_DIR}"; fi; }
trap cleanup EXIT

backup_if_present() {
  local path="$1" name="$2"
  if [[ -e "${path}" ]]; then
    run mkdir -p "${ROLLBACK_DIR}"
    run cp -p "${path}" "${ROLLBACK_DIR}/${name}"
    log "  backup: ${path} -> ${ROLLBACK_DIR}/${name}"
  fi
}

install_guard() {
  [[ "${SKIP_GUARD}" -eq 0 ]] || return 0
  local args=(--manifest "${MANIFEST}")
  [[ "${DRY_RUN}" -eq 1 ]] && args+=(--dry-run)
  [[ "${NO_START}" -eq 1 || "${HAVE_SYSTEMD:-1}" -eq 0 ]] && args+=(--no-start)
  [[ "${SKIP_VERIFY}" -eq 1 ]] && args+=(--skip-verify)
  "${SCRIPT_DIR}/install-guard.sh" "${args[@]}"
}

log "Backing up existing files (if any)"
backup_if_present "${BIN_PATH}" "vanta-desk"
backup_if_present "${UNIT_PATH}" "vanta-desk.service"
backup_if_present "${DROPIN_PATH}" "vanta-prime-desk.dropin.conf"
backup_if_present "${ENV_FILE}" "gateway.env"

if [[ "${DRY_RUN}" -eq 1 ]]; then
  log "[dry-run] download ${DOWNLOAD_URL} and verify sha256 ${EXPECTED_SHA} (fail closed on mismatch)"
  log "[dry-run] install ${BIN_PATH}"
  if [[ -f "${ENV_FILE}" ]]; then
    log "[dry-run] keep existing ${ENV_FILE} (token unchanged)"
  else
    log "[dry-run] create ${ENV_FILE} (mode 0600) with a new CSPRNG token"
  fi
  log "[dry-run] install ${UNIT_PATH}"
  log "[dry-run] install ${DROPIN_PATH}"
  if [[ "${NO_START}" -eq 1 ]]; then
    log "[dry-run] skip enabling/starting vanta-desk.service (--no-start)"
  else
    log "[dry-run] systemctl --user daemon-reload, enable and restart vanta-desk.service"
  fi
  log "[dry-run] verify http://${DESK_BIND}/healthz and desk.doctor"
  install_guard
  log "[dry-run] no changes made"
  exit 0
fi

WORK_DIR="$(mktemp -d)"

log "Downloading ${ASSET}"
curl -fsSL --retry 3 -o "${WORK_DIR}/${ASSET}" "${DOWNLOAD_URL}" || die "download failed: ${DOWNLOAD_URL}"
ACTUAL_SHA="$(sha256sum "${WORK_DIR}/${ASSET}" | awk '{print $1}')"
if [[ "${ACTUAL_SHA}" != "${EXPECTED_SHA}" ]]; then
  die "SHA-256 mismatch for ${ASSET}: expected ${EXPECTED_SHA}, got ${ACTUAL_SHA}. Refusing to install."
fi
log "SHA-256 verified"

tar -xzf "${WORK_DIR}/${ASSET}" -C "${WORK_DIR}"
EXTRACTED="$(find "${WORK_DIR}" -type f -name vanta-desk | head -n 1)"
[[ -n "${EXTRACTED}" ]] || die "vanta-desk binary not found in ${ASSET}"

mkdir -p "${BIN_DIR}"
install -m 0755 "${EXTRACTED}" "${BIN_PATH}.new"
mv -f "${BIN_PATH}.new" "${BIN_PATH}"
INSTALLED_VERSION="$("${BIN_PATH}" version 2>/dev/null | head -n 1 || true)"
log "Installed ${BIN_PATH} (${INSTALLED_VERSION:-version unknown})"
if [[ -n "${INSTALLED_VERSION}" && "${INSTALLED_VERSION}" != *"${DESK_VERSION}"* ]]; then
  log "warning: installed binary reports '${INSTALLED_VERSION}', manifest pins ${DESK_VERSION}"
fi

# Gateway token file: create only if absent, never print the token.
mkdir -p "${CONFIG_DIR}"
chmod 0700 "${CONFIG_DIR}"
if [[ -s "${ENV_FILE}" ]]; then
  chmod 0600 "${ENV_FILE}"
  log "Keeping existing ${ENV_FILE} (token unchanged)"
else
  TOKEN="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
  [[ "${#TOKEN}" -eq 64 ]] || die "failed to generate a gateway token"
  ( umask 077 && printf 'VANTA_DESK_GATEWAY_TOKEN=%s\n' "${TOKEN}" > "${ENV_FILE}" )
  unset TOKEN
  chmod 0600 "${ENV_FILE}"
  log "Created ${ENV_FILE} (mode 0600) with a new gateway token"
fi

mkdir -p "${DATA_DIR}"
chmod 0700 "${DATA_DIR}"

mkdir -p "${UNIT_DIR}" "${DROPIN_DIR}"
install -m 0644 "${SCRIPT_DIR}/vanta-desk.service" "${UNIT_PATH}"
install -m 0644 "${SCRIPT_DIR}/vanta-prime-desk.dropin.conf" "${DROPIN_PATH}"
log "Installed ${UNIT_PATH}"
log "Installed ${DROPIN_PATH}"

HAVE_SYSTEMD=0
if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
  HAVE_SYSTEMD=1
fi

if [[ "${HAVE_SYSTEMD}" -eq 1 ]]; then
  systemctl --user daemon-reload
  if [[ "${NO_START}" -eq 0 ]]; then
    systemctl --user enable vanta-desk.service >/dev/null 2>&1 || true
    systemctl --user restart vanta-desk.service
    log "vanta-desk.service enabled and (re)started"
  else
    log "Skipped starting vanta-desk.service (--no-start)"
  fi
  if [[ -f "${UNIT_DIR}/vanta-prime.service" ]]; then
    log "Note: restart vanta-prime.service to load the Vanta Desk drop-in: systemctl --user restart vanta-prime.service"
  else
    log "Note: vanta-prime.service is not installed yet. Install Vanta Prime from its own repository; the drop-in is ready."
  fi
else
  log "warning: systemd --user is not available; files were installed but no service was started"
fi

install_guard

if [[ "${SKIP_VERIFY}" -eq 1 || "${NO_START}" -eq 1 || "${HAVE_SYSTEMD}" -eq 0 ]]; then
  log "Skipped post-install verification"
  exit 0
fi

# Post-install verification. The token is read from the env file and passed to
# curl through a config on stdin, so it never appears in process arguments or output.
HEALTH_OK=0
for _ in $(seq 1 30); do
  if curl -fsS -o /dev/null "http://${DESK_BIND}/healthz"; then HEALTH_OK=1; break; fi
  sleep 0.5
done
[[ "${HEALTH_OK}" -eq 1 ]] || die "Vanta Desk did not answer http://${DESK_BIND}/healthz"
log "/healthz OK"

TOKEN_VALUE="$(sed -n 's/^VANTA_DESK_GATEWAY_TOKEN=//p' "${ENV_FILE}" | head -n 1)"
[[ -n "${TOKEN_VALUE}" ]] || die "VANTA_DESK_GATEWAY_TOKEN missing from ${ENV_FILE}"
DOCTOR="$(printf 'header = "Authorization: Bearer %s"\n' "${TOKEN_VALUE}" | curl -fsS -K - \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"desk.doctor","params":{}}' \
  "http://${DESK_BIND}/rpc")" || die "desk.doctor request failed"
unset TOKEN_VALUE
printf '%s' "${DOCTOR}" | python3 -c '
import json, sys
body = json.load(sys.stdin)
result = body.get("result") or {}
if "error" in body or not result:
    sys.exit("desk.doctor returned an error")
print("desk.doctor OK: version=%s protocol=%s adapter=%s readiness=%s" % (
    result.get("version"), result.get("protocol"), result.get("adapter"), result.get("readiness")))
' || die "desk.doctor check failed"

log "Vanta Suite install complete."
