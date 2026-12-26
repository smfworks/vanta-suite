#!/usr/bin/env bash
# Read-only health and interop check for the Vanta Prime + Vanta Desk stack.
# Never prints tokens. Does not create, revoke, or change any session.
set -euo pipefail

DESK_URL="${VANTA_DESK_URL:-http://127.0.0.1:18790}"
PRIME_URL="${VANTA_PRIME_URL:-http://127.0.0.1:18789}"
DESK_ENV_FILE="${VANTA_DESK_ENV_FILE:-${HOME}/.config/vanta-desk/gateway.env}"
GUARD_URL="${VANTA_GUARD_URL:-http://127.0.0.1:18791}"
GUARD_ENV_FILE="${VANTA_GUARD_ENV_FILE:-${HOME}/.config/vanta-guard/guard.env}"
PRIME_HOME="${VANTA_HOME:-${HOME}/.vanta-prime}"
PRIME_TOKEN_FILE="${VANTA_PRIME_TOKEN_FILE:-${PRIME_HOME}/gateway.token}"

FAILURES=0
log() { printf '%s\n' "$*"; }
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; FAILURES=$((FAILURES + 1)); }

for cmd in curl python3; do
  command -v "${cmd}" >/dev/null 2>&1 || { echo "${cmd} is required" >&2; exit 2; }
done

# Accept only numeric loopback origins. Reject userinfo, paths and curl globs.
origin='^https?://(127\.0\.0\.1|\[::1\])(:([0-9]{1,5}))?$'
for url in "${DESK_URL}" "${PRIME_URL}" "${GUARD_URL}"; do
  if [[ ! "$url" =~ $origin ]] || (( 10#${BASH_REMATCH[3]:-1} < 1 || 10#${BASH_REMATCH[3]:-1} > 65535 )); then
    echo "Expected a numeric loopback HTTP(S) origin" >&2
    exit 2
  fi
done

local_curl() {
  curl -q --noproxy '*' --globoff "$@"
}

# GET a URL with an optional bearer token supplied on stdin via curl header input.
get_json() {
  local url="$1" token="${2:-}"
  if [[ -n "${token}" ]]; then
    printf 'Authorization: Bearer %s\n' "${token}" | local_curl -sS -H @- --max-time 10 "${url}"
  else
    local_curl -sS --max-time 10 "${url}"
  fi
}

json_check() {
  # json_check <description> <python expression over body "b">
  local desc="$1" expr="$2" body="$3"
  if printf '%s' "${body}" | python3 -c '
import json, sys
try:
    b = json.load(sys.stdin)
except Exception:
    sys.exit(1)
sys.exit(0 if eval(sys.argv[2]) else 1)
' _ "${expr}"; then
    pass "${desc}"
  else
    fail "${desc}"
  fi
}

no_leak() {
  local desc="$1" body="$2"
  shift 2
  local leaked=0 secret
  for secret in "$@"; do
    if [[ -n "${secret}" && "${body}" == *"${secret}"* ]]; then leaked=1; fi
  done
  if [[ "${leaked}" -eq 0 ]]; then pass "${desc}"; else fail "${desc}"; fi
}

DESK_TOKEN="${VANTA_DESK_GATEWAY_TOKEN:-}"
if [[ -z "${DESK_TOKEN}" && -r "${DESK_ENV_FILE}" ]]; then
  DESK_TOKEN="$(sed -n 's/^VANTA_DESK_GATEWAY_TOKEN=//p' "${DESK_ENV_FILE}" | head -n 1)"
fi
GUARD_TOKEN="${VANTA_GUARD_TOKEN:-}"
if [[ -z "${GUARD_TOKEN}" && -r "${GUARD_ENV_FILE}" ]]; then
  GUARD_TOKEN="$(sed -n 's/^VANTA_GUARD_TOKEN=//p' "${GUARD_ENV_FILE}" | head -n 1)"
fi
PRIME_TOKEN=""
if [[ -r "${PRIME_TOKEN_FILE}" ]]; then
  PRIME_TOKEN="$(tr -d '\r\n' < "${PRIME_TOKEN_FILE}")"
fi

log "Vanta Suite stack check"
log "  vanta-desk:  ${DESK_URL}"
log "  vanta-prime: ${PRIME_URL}"

HEALTH="$(get_json "${DESK_URL}/healthz" || true)"
json_check "vanta-desk /healthz reports status ok" 'b.get("status") == "ok" and b.get("protocol") == "vanta.desk/v1"' "${HEALTH}"

if [[ -z "${DESK_TOKEN}" ]]; then
  fail "vanta-desk gateway token not found (set VANTA_DESK_GATEWAY_TOKEN or provide ${DESK_ENV_FILE})"
else
  DOCTOR="$(printf 'Authorization: Bearer %s\n' "${DESK_TOKEN}" | local_curl -sS -H @- --max-time 10 \
    -H 'Content-Type: application/json' \
    -d '{"jsonrpc":"2.0","id":1,"method":"desk.doctor","params":{}}' "${DESK_URL}/rpc" || true)"
  json_check "vanta-desk desk.doctor responds" 'isinstance(b.get("result"), dict) and "version" in b["result"]' "${DOCTOR}"
  no_leak "vanta-desk desk.doctor response contains no token" "${DOCTOR}" "${DESK_TOKEN}"
fi

if [[ -z "${PRIME_TOKEN}" ]]; then
  fail "vanta-prime gateway token file not readable: ${PRIME_TOKEN_FILE}"
else
  STATUS="$(get_json "${PRIME_URL}/api/desk/status" "${PRIME_TOKEN}" || true)"
  json_check "vanta-prime /api/desk/status configured and healthy" 'b.get("configured") is True and b.get("healthy") is True' "${STATUS}"
  no_leak "vanta-prime /api/desk/status contains no token" "${STATUS}" "${DESK_TOKEN}" "${PRIME_TOKEN}"

  SESSIONS="$(get_json "${PRIME_URL}/api/desk/sessions" "${PRIME_TOKEN}" || true)"
  json_check "vanta-prime /api/desk/sessions returns a session list" 'isinstance(b.get("sessions"), list)' "${SESSIONS}"
  no_leak "vanta-prime /api/desk/sessions contains no token" "${SESSIONS}" "${DESK_TOKEN}" "${PRIME_TOKEN}"

  AUDIT="$(get_json "${PRIME_URL}/api/desk/audit/verify" "${PRIME_TOKEN}" || true)"
  json_check "vanta-prime /api/desk/audit/verify reports valid" 'b.get("valid") is True' "${AUDIT}"
  no_leak "vanta-prime /api/desk/audit/verify contains no token" "${AUDIT}" "${DESK_TOKEN}" "${PRIME_TOKEN}"
fi

if [[ -n "${GUARD_TOKEN}" ]]; then
  log "  vanta-guard: ${GUARD_URL}"
  GUARD_HEALTH="$(get_json "${GUARD_URL}/healthz" || true)"
  json_check "vanta-guard /healthz reports protocol vanta.guard/v1" 'b.get("protocol") == "vanta.guard/v1" and b.get("status") in ("ok", "halted")' "${GUARD_HEALTH}"
  no_leak "vanta-guard /healthz contains no token" "${GUARD_HEALTH}" "${GUARD_TOKEN}" "${DESK_TOKEN}" "${PRIME_TOKEN}"

  GUARD_DOCTOR="$(printf 'Authorization: Bearer %s\n' "${GUARD_TOKEN}" | local_curl -sS -H @- --max-time 10 \
    -H 'Content-Type: application/json' \
    -d '{"jsonrpc":"2.0","id":1,"method":"guard.doctor","params":{}}' "${GUARD_URL}/rpc" || true)"
  json_check "vanta-guard guard.doctor responds" 'isinstance(b.get("result"), dict) and b["result"].get("protocol") == "vanta.guard/v1"' "${GUARD_DOCTOR}"
  no_leak "vanta-guard guard.doctor contains no token" "${GUARD_DOCTOR}" "${GUARD_TOKEN}" "${DESK_TOKEN}" "${PRIME_TOKEN}"

  GUARD_AUDIT="$(printf 'Authorization: Bearer %s\n' "${GUARD_TOKEN}" | local_curl -sS -H @- --max-time 10 \
    -H 'Content-Type: application/json' \
    -d '{"jsonrpc":"2.0","id":2,"method":"guard.audit.verify","params":{}}' "${GUARD_URL}/rpc" || true)"
  json_check "vanta-guard guard.audit.verify reports valid" 'isinstance(b.get("result"), dict) and b["result"].get("valid") is True' "${GUARD_AUDIT}"
  no_leak "vanta-guard guard.audit.verify contains no token" "${GUARD_AUDIT}" "${GUARD_TOKEN}" "${DESK_TOKEN}" "${PRIME_TOKEN}"

  if [[ -n "${PRIME_TOKEN}" ]]; then
    PRIME_GUARD="$(get_json "${PRIME_URL}/api/guard/status" "${PRIME_TOKEN}" || true)"
    json_check "vanta-prime /api/guard/status configured and reachable" 'b.get("configured") is True and b.get("reachable") is True' "${PRIME_GUARD}"
    no_leak "vanta-prime /api/guard/status contains no token" "${PRIME_GUARD}" "${GUARD_TOKEN}" "${DESK_TOKEN}" "${PRIME_TOKEN}"
  fi
fi

unset DESK_TOKEN GUARD_TOKEN PRIME_TOKEN

if [[ "${FAILURES}" -eq 0 ]]; then
  log "All checks passed."
  exit 0
fi
log "${FAILURES} check(s) failed."
exit 1
