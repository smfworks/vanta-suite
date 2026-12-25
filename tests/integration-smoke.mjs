#!/usr/bin/env node
// Cross-repo integration smoke test: Vanta Prime (pinned commit) + Vanta Desk (pinned signed release).
// Read-mostly: creates one session directly on Vanta Desk and revokes it through Vanta Prime.
// Never prints tokens.
import net from "node:net";
import { readFileSync } from "node:fs";

const DESK = process.env.VANTA_DESK_URL ?? "http://127.0.0.1:18790";
const PRIME = process.env.VANTA_PRIME_URL ?? "http://127.0.0.1:18789";
const DESK_TOKEN = process.env.VANTA_DESK_GATEWAY_TOKEN ?? "";
const PRIME_TOKEN = process.env.VANTA_PRIME_GATEWAY_TOKEN
  ?? (process.env.VANTA_PRIME_TOKEN_FILE ? readFileSync(process.env.VANTA_PRIME_TOKEN_FILE, "utf8").trim() : "");
const GUARD = process.env.VANTA_GUARD_URL ?? "http://127.0.0.1:18791";
const GUARD_TOKEN = process.env.VANTA_GUARD_TOKEN ?? "";
const EXPECTED_DESK_VERSION = process.env.VANTA_DESK_EXPECTED_VERSION ?? "0.1.1";
const EXPECTED_GUARD_VERSION = process.env.VANTA_GUARD_EXPECTED_VERSION ?? "0.1.0";

let failures = 0;
const pass = (m) => console.log("PASS  " + m);
const fail = (m) => { failures++; console.error("FAIL  " + m); };
const check = (cond, m) => (cond ? pass(m) : fail(m));

if (!DESK_TOKEN || !PRIME_TOKEN) {
  console.error("VANTA_DESK_GATEWAY_TOKEN and a Vanta Prime gateway token (VANTA_PRIME_GATEWAY_TOKEN or VANTA_PRIME_TOKEN_FILE) are required");
  process.exit(2);
}

function leaks(text) {
  return text.includes(DESK_TOKEN) || text.includes(PRIME_TOKEN) || (GUARD_TOKEN ? text.includes(GUARD_TOKEN) : false);
}

// Raw HTTP/1.1 request so response header bytes can be inspected directly.
function rawGet(base, path) {
  const url = new URL(base);
  return new Promise((resolve, reject) => {
    const sock = net.connect(Number(url.port), url.hostname, () => {
      sock.write("GET " + path + " HTTP/1.1\r\nHost: " + url.host + "\r\nConnection: close\r\n\r\n");
    });
    const chunks = [];
    sock.on("data", (c) => chunks.push(c));
    sock.on("error", reject);
    sock.on("end", () => {
      const raw = Buffer.concat(chunks).toString("latin1");
      const split = raw.indexOf("\r\n\r\n");
      const head = split >= 0 ? raw.slice(0, split) : raw;
      const body = split >= 0 ? raw.slice(split + 4) : "";
      const lines = head.split("\r\n");
      resolve({ statusLine: lines[0], headers: lines.slice(1), body });
    });
  });
}

async function primeGet(path, method = "GET", body) {
  const res = await fetch(PRIME + path, {
    method,
    headers: { Authorization: "Bearer " + PRIME_TOKEN, ...(body ? { "Content-Type": "application/json" } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* reported by caller */ }
  return { status: res.status, text, json };
}

async function deskRpc(method, params) {
  const res = await fetch(DESK + "/rpc", {
    method: "POST",
    headers: { Authorization: "Bearer " + DESK_TOKEN, "Content-Type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }),
  });
  const text = await res.text();
  return { status: res.status, text, json: JSON.parse(text) };
}

async function waitFor(fn, label, tries = 60) {
  for (let i = 0; i < tries; i++) {
    try { if (await fn()) return true; } catch { /* retry */ }
    await new Promise((r) => setTimeout(r, 500));
  }
  fail("timed out waiting for " + label);
  return false;
}

// 1. Vanta Desk /healthz with RFC-compliant headers.
await waitFor(async () => (await rawGet(DESK, "/healthz")).statusLine.includes(" 200 "), "vanta-desk /healthz");
const health = await rawGet(DESK, "/healthz");
check(/^HTTP\/1\.1 200 /.test(health.statusLine), "vanta-desk /healthz returns HTTP 200 (" + health.statusLine + ")");
const token68 = /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+:[ \t]?[^\r\n]*$/;
const badHeaders = health.headers.filter((h) => !token68.test(h));
check(health.headers.length > 0 && badHeaders.length === 0, "vanta-desk /healthz headers are RFC 9110 compliant (no leading whitespace, valid field names)");
let healthBody = null;
try { healthBody = JSON.parse(health.body); } catch { /* chunked or invalid */ }
if (!healthBody) {
  const res = await fetch(DESK + "/healthz");
  healthBody = await res.json();
}
check(healthBody?.status === "ok" && healthBody?.protocol === "vanta.desk/v1", "vanta-desk /healthz body reports status ok on vanta.desk/v1");

// 2. Vanta Prime desk status.
await waitFor(async () => (await primeGet("/api/desk/status")).status === 200, "vanta-prime /api/desk/status");
const status = await primeGet("/api/desk/status");
check(status.status === 200, "vanta-prime /api/desk/status returns 200");
check(status.json?.configured === true, "vanta-prime desk status configured: true");
check(status.json?.healthy === true, "vanta-prime desk status healthy: true");
const deskVersion = status.json?.version ?? status.json?.doctor?.version;
check(deskVersion === EXPECTED_DESK_VERSION, "vanta-prime desk status reports vanta-desk version " + EXPECTED_DESK_VERSION + " (got " + deskVersion + ")");
check(!leaks(status.text), "vanta-prime desk status leaks no token");
const unauth = await fetch(PRIME + "/api/desk/status");
check(unauth.status === 401, "vanta-prime /api/desk/status rejects unauthenticated requests (got " + unauth.status + ")");

// 3. Session created directly on Vanta Desk is visible through Vanta Prime, and revoking it drops sessions_active to 0.
const before = await primeGet("/api/desk/sessions");
const baseline = before.json?.sessions_active ?? (before.json?.sessions ?? []).length;
const created = await deskRpc("desk.session.create", { caller: "vanta-suite-smoke", scopes: { "desk.screen.observe": "allow" }, ttl_seconds: 120 });
const sessionId = created.json?.result?.session_id;
check(typeof sessionId === "string" && sessionId.length > 0, "desk.session.create directly on vanta-desk returns a session id");

const listed = await primeGet("/api/desk/sessions");
const ids = (listed.json?.sessions ?? []).map((s) => s.session_id);
check(listed.status === 200 && ids.includes(sessionId), "session created directly on vanta-desk appears in vanta-prime GET /api/desk/sessions");
check(!leaks(listed.text) && !(listed.json?.sessions ?? []).some((s) => "token" in s), "vanta-prime session list leaks no token");
check((listed.json?.sessions_active ?? ids.length) === baseline + 1, "sessions_active increased by 1 after direct session create");

if (sessionId) {
  const revoked = await primeGet("/api/desk/sessions/" + encodeURIComponent(sessionId) + "/revoke", "POST", {});
  check(revoked.status === 200 && revoked.json?.revoked === true, "vanta-prime POST /api/desk/sessions/:id/revoke revokes the session");
  check(!leaks(revoked.text), "revoke response leaks no token");
}
const after = await primeGet("/api/desk/sessions");
const afterIds = (after.json?.sessions ?? []).map((s) => s.session_id);
check(!afterIds.includes(sessionId), "revoked session no longer listed");
const doctor = await deskRpc("desk.doctor", {});
check(doctor.json?.result?.sessions_active === baseline, "vanta-desk sessions_active returned to baseline (" + baseline + ") after revoke (got " + doctor.json?.result?.sessions_active + ")");
if (baseline === 0) {
  check((after.json?.sessions_active ?? afterIds.length) === 0, "sessions_active dropped to 0");
}

// 4. Audit chain verification through Vanta Prime.
const audit = await primeGet("/api/desk/audit/verify");
check(audit.status === 200 && audit.json?.valid === true, "vanta-prime GET /api/desk/audit/verify returns valid: true (verified_count " + audit.json?.verified_count + ")");
check(!leaks(audit.text), "audit verify response leaks no token");

// 5. Vanta Guard health, audit verification, and Vanta Prime wiring (when VANTA_GUARD_TOKEN is set).
if (GUARD_TOKEN) {
  await waitFor(async () => (await fetch(GUARD + "/healthz")).status === 200, "vanta-guard /healthz");
  const guardHealthRes = await fetch(GUARD + "/healthz");
  const guardHealthText = await guardHealthRes.text();
  const guardHealth = JSON.parse(guardHealthText);
  check(guardHealthRes.status === 200 && guardHealth.protocol === "vanta.guard/v1", "vanta-guard /healthz reports vanta.guard/v1");
  check(guardHealth.version === EXPECTED_GUARD_VERSION, "vanta-guard /healthz reports version " + EXPECTED_GUARD_VERSION + " (got " + guardHealth.version + ")");
  check(!leaks(guardHealthText), "vanta-guard /healthz leaks no token");

  const guardRpc = async (method, params = {}) => {
    const res = await fetch(GUARD + "/rpc", {
      method: "POST",
      headers: { Authorization: "Bearer " + GUARD_TOKEN, "Content-Type": "application/json" },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }),
    });
    const text = await res.text();
    return { status: res.status, text, json: JSON.parse(text) };
  };

  const guardDoctor = await guardRpc("guard.doctor");
  check(guardDoctor.status === 200 && guardDoctor.json?.result?.protocol === "vanta.guard/v1", "vanta-guard guard.doctor responds");
  check(!leaks(guardDoctor.text), "vanta-guard guard.doctor leaks no token");

  const guardAudit = await guardRpc("guard.audit.verify");
  check(guardAudit.status === 200 && guardAudit.json?.result?.valid === true, "vanta-guard guard.audit.verify reports valid: true");
  check(!leaks(guardAudit.text), "vanta-guard guard.audit.verify leaks no token");

  const primeGuard = await primeGet("/api/guard/status");
  check(primeGuard.status === 200 && primeGuard.json?.configured === true && primeGuard.json?.reachable === true, "vanta-prime GET /api/guard/status reports configured and reachable");
  check(!leaks(primeGuard.text), "vanta-prime /api/guard/status leaks no token");
  const unauthGuard = await fetch(PRIME + "/api/guard/status");
  check(unauthGuard.status === 401, "vanta-prime /api/guard/status rejects unauthenticated requests (got " + unauthGuard.status + ")");
}

if (failures) {
  console.error(failures + " smoke check(s) failed");
  process.exit(1);
}
console.log("Cross-repo integration smoke test passed.");
