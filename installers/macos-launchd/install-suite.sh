#!/usr/bin/env bash
# Vanta AI Agent Suite installer (macOS, launchd LaunchAgents).
#
# 1. Installs the pinned, checksum-verified Vanta Desk release as the
#    com.smfworks.vanta-desk LaunchAgent on 127.0.0.1:18790.
# 2. Installs the pinned Vanta Prime release as the com.smfworks.vanta-prime
#    LaunchAgent on 127.0.0.1:18789, wired to Vanta Desk (install-prime.sh).
#
# Safe and idempotent: existing files are backed up to
# ~/rollback/vanta-suite-macos-<timestamp>/ before they are replaced. An
# existing gateway token is never rotated. A Vanta Desk LaunchAgent that is
# already loaded and whose files are unchanged is left running. Tokens are
# never printed. Nothing is installed with sudo.
#
# Compatible with the bash 3.2 shipped with macOS.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MANIFEST="${VANTA_SUITE_MANIFEST:-${SUITE_ROOT}/suite.manifest.json}"

DRY_RUN=0
NO_START=0
SKIP_DESK=0
SKIP_GUARD=0
SKIP_PRIME=0
PRIME_ARGS=()

BIN_DIR="${HOME}/.local/bin"
BIN_PATH="${BIN_DIR}/vanta-desk"
CONFIG_DIR="${HOME}/.config/vanta-desk"
ENV_FILE="${CONFIG_DIR}/gateway.env"
WRAPPER_PATH="${CONFIG_DIR}/run-vanta-desk.sh"
DATA_DIR="${HOME}/.local/share/vanta-desk"
AGENT_DIR="${HOME}/Library/LaunchAgents"
PLIST_PATH="${AGENT_DIR}/com.smfworks.vanta-desk.plist"
LABEL="com.smfworks.vanta-desk"

usage() {
  cat <<'EOF'
Usage: install-suite.sh [--dry-run] [--no-start] [--skip-desk] [--skip-prime]
                        [--skip-build] [--restart] [--prime-dir <path>] [--manifest <path>]

  --dry-run          Print the planned actions without changing anything
  --no-start         Install files but do not load or restart LaunchAgents
  --skip-desk        Do not install or change Vanta Desk
  --skip-guard       Skip Guard and make its credentials optional
  --skip-prime       Do not install or change Vanta Prime
  --skip-build       Passed to install-prime.sh: reuse an existing Vanta Prime build
  --restart          Passed to install-prime.sh: restart Vanta Prime even if unchanged
  --prime-dir PATH   Vanta Prime checkout directory (default ~/src/vanta-prime)
  --manifest PATH    Use an alternate suite.manifest.json
  --help, -h         Show this help
EOF
}

log() { printf '%s\n' "$*"; }
die() { printf 'install-suite: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; PRIME_ARGS+=("--dry-run"); shift ;;
    --no-start) NO_START=1; PRIME_ARGS+=("--no-start"); shift ;;
    --skip-desk) SKIP_DESK=1; shift ;;
    --skip-guard) SKIP_GUARD=1; shift ;;
    --skip-prime) SKIP_PRIME=1; shift ;;
    --skip-build|--restart) PRIME_ARGS+=("$1"); shift ;;
    --prime-dir) [[ $# -ge 2 ]] || die "--prime-dir needs a path"; PRIME_ARGS+=("--prime-dir" "$2"); shift 2 ;;
    --manifest) [[ $# -ge 2 ]] || die "--manifest needs a path"; MANIFEST="$2"; PRIME_ARGS+=("--manifest" "$2"); shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "$1 is required but was not found on PATH"; }

if [[ "$(uname -s)" != "Darwin" && "${DRY_RUN}" -ne 1 ]]; then
  die "this installer supports macOS (launchd) only"
fi
[[ -f "${MANIFEST}" ]] || die "manifest not found: ${MANIFEST}"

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

sha256_of() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}'
  else sha256sum "$1" | awk '{print $1}'; fi
}

agent_loaded() {
  command -v launchctl >/dev/null 2>&1 && launchctl print "gui/$(id -u)/${LABEL}" >/dev/null 2>&1
}

STAMP="$(date +%Y%m%d-%H%M%S)"
ROLLBACK_DIR="${HOME}/rollback/vanta-suite-macos-${STAMP}"

backup_if_present() {
  local path="$1" name="$2"
  if [[ -e "${path}" ]]; then
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      log "[dry-run] back up ${path} -> ${ROLLBACK_DIR}/${name}"
    else
      mkdir -p "${ROLLBACK_DIR}"
      cp -p "${path}" "${ROLLBACK_DIR}/${name}"
      log "  backup: ${path} -> ${ROLLBACK_DIR}/${name}"
    fi
  fi
}

install_desk() {
  need_cmd python3
  need_cmd curl
  need_cmd tar
  case "$(uname -m)" in
    arm64|aarch64) TARGET="aarch64-apple-darwin" ;;
    x86_64) TARGET="x86_64-apple-darwin" ;;
    *) die "unsupported architecture: $(uname -m)" ;;
  esac

  local desk_tag desk_version base_url asset expected_sha desk_bind
  desk_tag="$(manifest_get components.vanta-desk.release.tag)"
  desk_version="$(manifest_get components.vanta-desk.release.version)"
  base_url="$(manifest_get components.vanta-desk.release.base_url)"
  asset="$(manifest_get "components.vanta-desk.assets.${TARGET}.file")"
  expected_sha="$(manifest_get "components.vanta-desk.assets.${TARGET}.sha256")"
  desk_bind="$(manifest_get components.vanta-desk.bind)"
  [[ "${expected_sha}" =~ ^[0-9a-f]{64}$ ]] || die "manifest checksum for ${TARGET} is not a SHA-256 hex digest"
  [[ "${desk_bind}" == "127.0.0.1:18790" ]] || die "manifest vanta-desk bind must be 127.0.0.1:18790"

  log "Vanta Desk (macOS launchd)"
  log "  vanta-desk:   ${desk_tag} (${TARGET})"
  log "  archive:      ${base_url}/${asset}"
  log "  sha256:       ${expected_sha}"
  log "  bind:         ${desk_bind}"

  local work rendered_plist
  work="$(mktemp -d)"
  rendered_plist="${work}/com.smfworks.vanta-desk.plist"
  sed -e "s|__HOME__|${HOME}|g" "${SCRIPT_DIR}/com.smfworks.vanta-desk.plist" > "${rendered_plist}"

  local installed_version=""
  if [[ -x "${BIN_PATH}" ]]; then
    installed_version="$("${BIN_PATH}" version 2>/dev/null | head -n 1 || true)"
  fi
  local bin_current=0
  if [[ -n "${installed_version}" && "${installed_version}" == *"${desk_version}"* ]]; then bin_current=1; fi

  local wrapper_current=0 plist_current=0
  if [[ -f "${WRAPPER_PATH}" ]] && cmp -s "${SCRIPT_DIR}/run-vanta-desk.sh" "${WRAPPER_PATH}"; then wrapper_current=1; fi
  # An installed plist may have had __HOME__ replaced in comments too; compare the keys that matter.
  if [[ -f "${PLIST_PATH}" ]] && cmp -s "${rendered_plist}" "${PLIST_PATH}"; then plist_current=1; fi
  if [[ -f "${PLIST_PATH}" && "${plist_current}" -eq 0 ]] \
     && grep -q "<string>${LABEL}</string>" "${PLIST_PATH}" \
     && grep -q "<string>${HOME}/.config/vanta-desk/run-vanta-desk.sh</string>" "${PLIST_PATH}"; then
    plist_current=1
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    if [[ "${bin_current}" -eq 1 ]]; then
      log "[dry-run] keep ${BIN_PATH} (already ${desk_version})"
    else
      log "[dry-run] download ${asset}, verify sha256 (fail closed on mismatch), install ${BIN_PATH}"
    fi
    if [[ -s "${ENV_FILE}" ]]; then
      log "[dry-run] keep existing ${ENV_FILE} (token unchanged)"
    else
      log "[dry-run] create ${ENV_FILE} (mode 0600) with a new random token"
    fi
    if [[ "${wrapper_current}" -eq 1 ]]; then log "[dry-run] keep ${WRAPPER_PATH} (unchanged)"; else log "[dry-run] install ${WRAPPER_PATH}"; fi
    if [[ "${plist_current}" -eq 1 ]]; then log "[dry-run] keep ${PLIST_PATH} (unchanged)"; else log "[dry-run] install ${PLIST_PATH}"; fi
    if [[ "${NO_START}" -eq 1 ]]; then
      log "[dry-run] skip loading ${LABEL} (--no-start)"
    else
      log "[dry-run] load ${LABEL} if not loaded; restart it only if its files changed"
    fi
    rm -rf "${work}"
    return 0
  fi

  local changed=0

  if [[ "${bin_current}" -eq 1 ]]; then
    log "Keeping ${BIN_PATH} (already ${installed_version})"
  else
    backup_if_present "${BIN_PATH}" "vanta-desk"
    log "Downloading ${asset}"
    curl -fsSL --retry 3 -o "${work}/${asset}" "${base_url}/${asset}" || die "download failed: ${base_url}/${asset}"
    local actual_sha
    actual_sha="$(sha256_of "${work}/${asset}")"
    [[ "${actual_sha}" == "${expected_sha}" ]] \
      || die "SHA-256 mismatch for ${asset}: expected ${expected_sha}, got ${actual_sha}. Refusing to install."
    log "SHA-256 verified"
    tar -xzf "${work}/${asset}" -C "${work}"
    local extracted
    extracted="$(find "${work}" -type f -name vanta-desk | head -n 1)"
    [[ -n "${extracted}" ]] || die "vanta-desk binary not found in ${asset}"
    mkdir -p "${BIN_DIR}"
    install -m 0755 "${extracted}" "${BIN_PATH}.new"
    mv -f "${BIN_PATH}.new" "${BIN_PATH}"
    changed=1
    log "Installed ${BIN_PATH} $("${BIN_PATH}" version 2>/dev/null | head -n 1 || true)"
  fi

  mkdir -p "${CONFIG_DIR}"
  chmod 0700 "${CONFIG_DIR}"
  if [[ -s "${ENV_FILE}" ]]; then
    chmod 0600 "${ENV_FILE}"
    log "Keeping existing ${ENV_FILE} (token unchanged)"
  else
    local token
    token="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
    [[ "${#token}" -eq 64 ]] || die "failed to generate a gateway token"
    ( umask 077 && printf 'VANTA_DESK_GATEWAY_TOKEN=%s\n' "${token}" > "${ENV_FILE}" )
    unset token
    chmod 0600 "${ENV_FILE}"
    changed=1
    log "Created ${ENV_FILE} (mode 0600) with a new gateway token"
  fi
  mkdir -p "${DATA_DIR}"
  chmod 0700 "${DATA_DIR}"

  if [[ "${wrapper_current}" -eq 1 ]]; then
    log "Unchanged ${WRAPPER_PATH}"
  else
    backup_if_present "${WRAPPER_PATH}" "run-vanta-desk.sh"
    install -m 0700 "${SCRIPT_DIR}/run-vanta-desk.sh" "${WRAPPER_PATH}"
    changed=1
    log "Installed ${WRAPPER_PATH}"
  fi

  mkdir -p "${AGENT_DIR}"
  if [[ "${plist_current}" -eq 1 ]]; then
    log "Unchanged ${PLIST_PATH}"
  else
    backup_if_present "${PLIST_PATH}" "com.smfworks.vanta-desk.plist"
    install -m 0644 "${rendered_plist}" "${PLIST_PATH}"
    changed=1
    log "Installed ${PLIST_PATH}"
  fi
  rm -rf "${work}"
  if command -v plutil >/dev/null 2>&1; then
    plutil -lint "${PLIST_PATH}" >/dev/null || die "installed Vanta Desk plist failed plutil -lint"
  fi

  if [[ "${NO_START}" -eq 1 ]]; then
    log "Skipped loading ${LABEL} (--no-start)"
    return 0
  fi
  command -v launchctl >/dev/null 2>&1 || die "launchctl not found"
  if agent_loaded; then
    if [[ "${changed}" -eq 1 ]]; then
      launchctl bootout "gui/$(id -u)/${LABEL}" >/dev/null 2>&1 || true
      for _ in 1 2 3 4 5 6 7 8 9 10; do agent_loaded || break; sleep 0.5; done
      launchctl bootstrap "gui/$(id -u)" "${PLIST_PATH}"
      log "Reloaded ${LABEL}"
    else
      log "${LABEL} already loaded and nothing changed; leaving it running"
    fi
  else
    launchctl bootstrap "gui/$(id -u)" "${PLIST_PATH}"
    log "Loaded ${LABEL}"
  fi

  local ok=0
  for _ in $(seq 1 30); do
    if curl -fsS -o /dev/null "http://${desk_bind}/healthz"; then ok=1; break; fi
    sleep 0.5
  done
  [[ "${ok}" -eq 1 ]] || die "Vanta Desk did not answer http://${desk_bind}/healthz"
  log "http://${desk_bind}/healthz OK"
}

log "Vanta AI Agent Suite installer (macOS)"
log "  rollback dir: ${ROLLBACK_DIR}"

if [[ "${SKIP_DESK}" -eq 1 ]]; then
  log "Skipping Vanta Desk (--skip-desk)"
else
  install_desk
fi

if [[ "${SKIP_GUARD}" -eq 1 ]]; then
  log "Skipping Vanta Guard (--skip-guard)"
  PRIME_ARGS+=(--skip-guard)
else
  GUARD_ARGS=(--manifest "${MANIFEST}")
  [[ "${DRY_RUN}" -eq 1 ]] && GUARD_ARGS+=(--dry-run)
  [[ "${NO_START}" -eq 1 ]] && GUARD_ARGS+=(--no-start)
  "${SCRIPT_DIR}/install-guard.sh" "${GUARD_ARGS[@]}"
fi

if [[ "${SKIP_PRIME}" -eq 1 ]]; then
  log "Skipping Vanta Prime (--skip-prime)"
else
  "${SCRIPT_DIR}/install-prime.sh" ${PRIME_ARGS[@]+"${PRIME_ARGS[@]}"}
fi

log "Vanta Suite install finished."
