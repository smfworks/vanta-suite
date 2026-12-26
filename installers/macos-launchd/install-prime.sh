#!/usr/bin/env bash
# Vanta Prime installer for macOS (launchd LaunchAgent).
#
# Installs or updates Vanta Prime from the pinned release tag in
# suite.manifest.json into ~/src/vanta-prime, builds it with pnpm, initializes
# ~/.vanta-prime if needed, and registers the com.smfworks.vanta-prime
# LaunchAgent bound to 127.0.0.1:18789. When the Vanta Desk gateway token file
# (~/.config/vanta-desk/gateway.env) exists, the LaunchAgent wrapper loads it so
# Vanta Prime is wired to Vanta Desk on 127.0.0.1:18790.
#
# Safe and idempotent: existing files are backed up to
# ~/rollback/vanta-suite-macos-<timestamp>/ before they are replaced. An
# existing Vanta Prime home, gateway token, or Vanta Desk token is never
# rotated or removed. Tokens are never printed. Nothing is installed with sudo.
#
# Compatible with the bash 3.2 shipped with macOS.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MANIFEST="${VANTA_SUITE_MANIFEST:-${SUITE_ROOT}/suite.manifest.json}"

DRY_RUN=0
NO_START=0
GUARD_REQUIRED=1
SKIP_BUILD=0
RESTART=0

PRIME_DIR="${VANTA_PRIME_DIR:-${HOME}/src/vanta-prime}"
PRIME_HOME="${VANTA_HOME:-${HOME}/.vanta-prime}"
CONFIG_DIR="${HOME}/.config/vanta-prime"
WRAPPER_PATH="${CONFIG_DIR}/run-vanta-prime.sh"
AGENT_DIR="${HOME}/Library/LaunchAgents"
PLIST_PATH="${AGENT_DIR}/com.smfworks.vanta-prime.plist"
LABEL="com.smfworks.vanta-prime"
LOG_DIR="${HOME}/Library/Logs"
DESK_ENV_FILE="${HOME}/.config/vanta-desk/gateway.env"
PRIME_URL="http://127.0.0.1:18789"

usage() {
  cat <<'EOF'
Usage: install-prime.sh [--dry-run] [--no-start] [--skip-build] [--restart]
                        [--prime-dir <path>] [--manifest <path>]

  --dry-run          Print the planned actions without changing anything
  --no-start         Install files but do not load or restart the LaunchAgent
  --skip-guard       Make Guard credentials optional
  --skip-build       Do not run pnpm install/build (reuse an existing build)
  --restart          Restart the LaunchAgent even if nothing changed
  --prime-dir PATH   Vanta Prime checkout directory (default ~/src/vanta-prime)
  --manifest PATH    Use an alternate suite.manifest.json
  --help, -h         Show this help

Environment:
  PNPM_BIN           pnpm executable to use when pnpm is not on PATH
EOF
}

log() { printf '%s\n' "$*"; }
die() { printf 'install-prime: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --no-start) NO_START=1; shift ;;
    --skip-guard) GUARD_REQUIRED=0; shift ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    --restart) RESTART=1; shift ;;
    --prime-dir) [[ $# -ge 2 ]] || die "--prime-dir needs a path"; PRIME_DIR="$2"; shift 2 ;;
    --manifest) [[ $# -ge 2 ]] || die "--manifest needs a path"; MANIFEST="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "$1 is required but was not found on PATH"; }

if [[ "$(uname -s)" != "Darwin" && "${DRY_RUN}" -ne 1 ]]; then
  die "this installer supports macOS (launchd) only"
fi
need_cmd git
need_cmd python3
need_cmd node
[[ -f "${MANIFEST}" ]] || die "manifest not found: ${MANIFEST}"
[[ -f "${SCRIPT_DIR}/com.smfworks.vanta-prime.plist" ]] || die "plist template missing"
[[ -f "${SCRIPT_DIR}/run-vanta-prime.sh" ]] || die "wrapper template missing"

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

PRIME_REPO="$(manifest_get components.vanta-prime.repository)"
PRIME_TAG="$(manifest_get components.vanta-prime.source.tag)"
PRIME_COMMIT="$(manifest_get components.vanta-prime.source.commit)"
PRIME_BIND="$(manifest_get components.vanta-prime.bind)"
[[ "${PRIME_COMMIT}" =~ ^[0-9a-f]{40}$ ]] || die "manifest vanta-prime commit is not a full SHA"
[[ "${PRIME_BIND}" == "127.0.0.1:18789" ]] || die "manifest vanta-prime bind must be 127.0.0.1:18789"
PRIME_GIT_URL="${VANTA_PRIME_GIT_URL:-https://github.com/${PRIME_REPO}.git}"

NODE_BIN="$(command -v node)"
NODE_MAJOR="$("${NODE_BIN}" -p "process.versions.node.split('.')[0]")"
[[ "${NODE_MAJOR}" -ge 22 ]] || die "Node.js >= 22 is required (found $("${NODE_BIN}" -v))"

find_pnpm() {
  if [[ -n "${PNPM_BIN:-}" ]]; then
    [[ -x "${PNPM_BIN}" ]] || die "PNPM_BIN is set but not executable: ${PNPM_BIN}"
    printf '%s\n' "${PNPM_BIN}"
    return 0
  fi
  if command -v pnpm >/dev/null 2>&1; then command -v pnpm; return 0; fi
  local c
  for c in /opt/homebrew/bin/pnpm /usr/local/bin/pnpm "${HOME}/Library/pnpm/pnpm" "${HOME}/.local/share/pnpm/pnpm"; do
    if [[ -x "${c}" ]]; then printf '%s\n' "${c}"; return 0; fi
  done
  return 1
}

PNPM=""
if [[ "${SKIP_BUILD}" -eq 0 ]]; then
  PNPM="$(find_pnpm)" || {
    if [[ "${DRY_RUN}" -eq 1 ]]; then PNPM="(pnpm not found)"; else
      die "pnpm >= 9 is required but was not found. Install it (for example: npm install -g pnpm) or set PNPM_BIN."
    fi
  }
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
ROLLBACK_DIR="${HOME}/rollback/vanta-suite-macos-${STAMP}"
UID_NUM="$(id -u)"
DOMAIN="gui/${UID_NUM}"

log "Vanta Prime installer (macOS launchd)"
log "  manifest:     ${MANIFEST}"
log "  vanta-prime:  ${PRIME_TAG} @ ${PRIME_COMMIT}"
log "  checkout:     ${PRIME_DIR}"
log "  home:         ${PRIME_HOME}"
log "  node:         ${NODE_BIN} ($("${NODE_BIN}" -v))"
log "  pnpm:         ${PNPM:-skipped (--skip-build)}"
log "  bind:         ${PRIME_BIND}"
log "  LaunchAgent:  ${PLIST_PATH}"
if [[ -s "${DESK_ENV_FILE}" ]]; then
  log "  vanta-desk:   token file present; wrapper will wire VANTA_DESK_URL=http://127.0.0.1:18790"
else
  log "  vanta-desk:   no token file at ${DESK_ENV_FILE}; Vanta Prime starts without the Desk wiring"
fi
log "  rollback dir: ${ROLLBACK_DIR}"

WORK_DIR="$(mktemp -d)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT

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

# Render the files that would be installed, so unchanged files can be detected.
RENDERED_WRAPPER="${WORK_DIR}/run-vanta-prime.sh"
RENDERED_PLIST="${WORK_DIR}/com.smfworks.vanta-prime.plist"
sed -e "s|__GUARD_REQUIRED__|${GUARD_REQUIRED}|g" -e "s|__NODE__|${NODE_BIN}|g" -e "s|__PRIME_DIR__|${PRIME_DIR}|g" \
  "${SCRIPT_DIR}/run-vanta-prime.sh" > "${RENDERED_WRAPPER}"
sed -e "s|__HOME__|${HOME}|g" "${SCRIPT_DIR}/com.smfworks.vanta-prime.plist" > "${RENDERED_PLIST}"

same_file() { [[ -f "$1" && -f "$2" ]] && cmp -s "$1" "$2"; }

agent_loaded() {
  command -v launchctl >/dev/null 2>&1 && launchctl print "${DOMAIN}/${LABEL}" >/dev/null 2>&1
}

# ---------------------------------------------------------------- source
CURRENT_COMMIT=""
if [[ -e "${PRIME_DIR}" ]]; then
  [[ -d "${PRIME_DIR}/.git" ]] || die "${PRIME_DIR} exists but is not a git checkout; move it aside or pass --prime-dir"
  CURRENT_COMMIT="$(git -C "${PRIME_DIR}" rev-parse HEAD)"
  if [[ -n "$(git -C "${PRIME_DIR}" status --porcelain --untracked-files=no)" ]]; then
    die "${PRIME_DIR} has uncommitted changes to tracked files; refusing to change it"
  fi
fi

SOURCE_CHANGED=0
if [[ "${CURRENT_COMMIT}" == "${PRIME_COMMIT}" ]]; then
  log "Checkout already at ${PRIME_TAG} (${PRIME_COMMIT})"
else
  SOURCE_CHANGED=1
fi

if [[ "${DRY_RUN}" -eq 1 ]]; then
  if [[ ! -e "${PRIME_DIR}" ]]; then
    log "[dry-run] git clone ${PRIME_GIT_URL} ${PRIME_DIR} and check out ${PRIME_TAG}"
  elif [[ "${SOURCE_CHANGED}" -eq 1 ]]; then
    log "[dry-run] fetch and check out ${PRIME_TAG} in ${PRIME_DIR} (currently ${CURRENT_COMMIT})"
  fi
  if [[ "${SKIP_BUILD}" -eq 0 ]]; then
    log "[dry-run] cd ${PRIME_DIR} && pnpm install --frozen-lockfile && pnpm build"
  fi
  if [[ -f "${PRIME_HOME}/gateway.token" ]]; then
    log "[dry-run] keep existing ${PRIME_HOME} (already initialized)"
  else
    log "[dry-run] node packages/cli/dist/bin.js init --home ${PRIME_HOME}"
  fi
  backup_if_present "${WRAPPER_PATH}" "run-vanta-prime.sh"
  backup_if_present "${PLIST_PATH}" "com.smfworks.vanta-prime.plist"
  log "[dry-run] install ${WRAPPER_PATH} (mode 0700)"
  log "[dry-run] install ${PLIST_PATH}"
  if [[ "${NO_START}" -eq 1 ]]; then
    log "[dry-run] skip loading ${LABEL} (--no-start)"
  else
    log "[dry-run] launchctl bootstrap ${DOMAIN} ${PLIST_PATH} (or restart it if already loaded and changed)"
    log "[dry-run] verify ${PRIME_URL}/health and, when Desk is wired, ${PRIME_URL}/api/desk/status"
  fi
  log "[dry-run] no changes made"
  exit 0
fi

if [[ ! -e "${PRIME_DIR}" ]]; then
  mkdir -p "$(dirname "${PRIME_DIR}")"
  log "Cloning ${PRIME_GIT_URL}"
  git clone --quiet "${PRIME_GIT_URL}" "${PRIME_DIR}"
fi
if [[ "${SOURCE_CHANGED}" -eq 1 ]]; then
  git -C "${PRIME_DIR}" fetch --quiet --tags origin
  git -C "${PRIME_DIR}" rev-parse -q --verify "refs/tags/${PRIME_TAG}^{commit}" >/dev/null \
    || die "tag ${PRIME_TAG} not found in ${PRIME_DIR}"
  TAG_COMMIT="$(git -C "${PRIME_DIR}" rev-parse "refs/tags/${PRIME_TAG}^{commit}")"
  [[ "${TAG_COMMIT}" == "${PRIME_COMMIT}" ]] \
    || die "tag ${PRIME_TAG} points to ${TAG_COMMIT}, manifest pins ${PRIME_COMMIT}"
  if [[ -n "${CURRENT_COMMIT}" ]]; then
    mkdir -p "${ROLLBACK_DIR}"
    printf '%s\n' "${CURRENT_COMMIT}" > "${ROLLBACK_DIR}/vanta-prime-previous-commit.txt"
    log "  backup: previous checkout commit ${CURRENT_COMMIT} recorded in ${ROLLBACK_DIR}"
  fi
  git -C "${PRIME_DIR}" checkout --quiet --detach "${PRIME_COMMIT}"
fi
ACTUAL_COMMIT="$(git -C "${PRIME_DIR}" rev-parse HEAD)"
[[ "${ACTUAL_COMMIT}" == "${PRIME_COMMIT}" ]] || die "checkout is at ${ACTUAL_COMMIT}, expected ${PRIME_COMMIT}"
log "Vanta Prime source at ${ACTUAL_COMMIT}"

# ---------------------------------------------------------------- build
BUILT=0
if [[ "${SKIP_BUILD}" -eq 0 ]]; then
  if [[ "${SOURCE_CHANGED}" -eq 1 || ! -f "${PRIME_DIR}/packages/cli/dist/bin.js" ]]; then
    log "Installing dependencies and building Vanta Prime"
    ( cd "${PRIME_DIR}" && "${PNPM}" install --frozen-lockfile && "${PNPM}" build )
    BUILT=1
  else
    log "Build output present and source unchanged; skipping build (use --restart to reload)"
  fi
fi
[[ -f "${PRIME_DIR}/packages/cli/dist/bin.js" ]] || die "build output missing: ${PRIME_DIR}/packages/cli/dist/bin.js"

# ---------------------------------------------------------------- init
if [[ -f "${PRIME_HOME}/gateway.token" ]]; then
  log "Keeping existing ${PRIME_HOME} (already initialized)"
else
  ( umask 077 && "${NODE_BIN}" "${PRIME_DIR}/packages/cli/dist/bin.js" init --home "${PRIME_HOME}" >/dev/null )
  log "Initialized ${PRIME_HOME}"
fi

# ---------------------------------------------------------------- files
CHANGED=0
mkdir -p "${CONFIG_DIR}" "${AGENT_DIR}" "${LOG_DIR}"
chmod 0700 "${CONFIG_DIR}"
if same_file "${RENDERED_WRAPPER}" "${WRAPPER_PATH}"; then
  log "Unchanged ${WRAPPER_PATH}"
else
  backup_if_present "${WRAPPER_PATH}" "run-vanta-prime.sh"
  install -m 0700 "${RENDERED_WRAPPER}" "${WRAPPER_PATH}"
  CHANGED=1
  log "Installed ${WRAPPER_PATH}"
fi
if same_file "${RENDERED_PLIST}" "${PLIST_PATH}"; then
  log "Unchanged ${PLIST_PATH}"
else
  backup_if_present "${PLIST_PATH}" "com.smfworks.vanta-prime.plist"
  install -m 0644 "${RENDERED_PLIST}" "${PLIST_PATH}"
  CHANGED=1
  log "Installed ${PLIST_PATH}"
fi
if command -v plutil >/dev/null 2>&1; then
  plutil -lint "${PLIST_PATH}" >/dev/null || die "installed plist failed plutil -lint"
fi

# ---------------------------------------------------------------- launchd
if [[ "${NO_START}" -eq 1 ]]; then
  log "Skipped loading ${LABEL} (--no-start)"
  exit 0
fi
command -v launchctl >/dev/null 2>&1 || die "launchctl not found"

if agent_loaded; then
  if [[ "${CHANGED}" -eq 1 || "${SOURCE_CHANGED}" -eq 1 || "${BUILT}" -eq 1 || "${RESTART}" -eq 1 ]]; then
    launchctl bootout "${DOMAIN}/${LABEL}" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do agent_loaded || break; sleep 0.5; done
    launchctl bootstrap "${DOMAIN}" "${PLIST_PATH}"
    log "Reloaded ${LABEL}"
  else
    log "${LABEL} already loaded and nothing changed; leaving it running"
  fi
else
  launchctl bootstrap "${DOMAIN}" "${PLIST_PATH}"
  log "Loaded ${LABEL}"
fi

# ---------------------------------------------------------------- verify
HEALTH_OK=0
for _ in $(seq 1 60); do
  if curl -fsS -o /dev/null "${PRIME_URL}/health"; then HEALTH_OK=1; break; fi
  sleep 1
done
[[ "${HEALTH_OK}" -eq 1 ]] || die "Vanta Prime did not answer ${PRIME_URL}/health (see ${LOG_DIR}/vanta-prime.log)"
log "${PRIME_URL}/health OK"

if [[ -s "${DESK_ENV_FILE}" && -f "${PRIME_HOME}/gateway.token" ]]; then
  STATUS="$(python3 - "${PRIME_HOME}/gateway.token" "${PRIME_URL}/api/desk/status" <<'PY'
import json, sys, urllib.request
with open(sys.argv[1], encoding="utf-8") as fh:
    token = fh.read().strip()
req = urllib.request.Request(sys.argv[2], headers={"Authorization": "Bearer " + token})
with urllib.request.urlopen(req, timeout=10) as resp:
    body = json.load(resp)
print("configured=%s healthy=%s" % (body.get("configured"), body.get("healthy")))
PY
)" || die "GET ${PRIME_URL}/api/desk/status failed"
  log "Vanta Prime /api/desk/status: ${STATUS}"
fi

log "Vanta Prime install complete. Operator Console: ${PRIME_URL}/#/activity/desk"
