#!/usr/bin/env bash
# Read-only health and interop check for the Vanta Prime + Vanta Desk stack.
# Never prints tokens. Does not create, revoke, or change any session.
set -euo pipefail

DESK_URL="${VANTA_DESK_URL:-http://127.0.0.1:18790}"
PRIME_URL="${VANTA_PRIME_URL:-http://127.0.0.1:18789}"
DESK_ENV_FILE="${VANTA_DESK_ENV_FILE:-${HOME}/.config/vanta-desk/gateway.env}"
PRIME_HOME="${VANTA_HOME:-${HOME}/.vanta-prime}"
PRIME_TOKEN_FILE="${VANTA_PRIME_TOKEN_FILE:-${PRIME_HOME}/gateway.token}"

FAILURES=0
log() { printf '%s\n' "$*"; }
pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; FAILURES=$((FAILURES + 1)); }

for cmd in curl python3; do
  command -v "${cmd}" >/dev/null 2>&1 || { echo "${cmd} is required" >&2; exit 2; }
done

# GET a URL with an optional bearer token supplied on stdin via curl config.
get_json() {
  local url="$1" token="${2:-}"
  if [[ -n "${token}" ]]; then
    printf 'header = "Authorization: Bearer %s"\n' "${token}" | curl -sS -K - --max-time 10 "${url}"
  else
    curl -sS --max-time 10 "${url}"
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
  DOCTOR="$(printf 'header = "Authorization: Bearer %s"\n' "${DESK_TOKEN}" | curl -sS -K - --max-time 10 \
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

unset DESK_TOKEN PRIME_TOKEN

if [[ "${FAILURES}" -eq 0 ]]; then
  log "All checks passed."
  exit 0
fi
log "${FAILURES} check(s) failed."
exit 1
