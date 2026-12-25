#!/usr/bin/env node
// Validates suite.manifest.json and every JSON file in the repository.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const root = new URL("..", import.meta.url).pathname;
let failures = 0;
const fail = (msg) => { failures++; console.error("FAIL  " + msg); };
const pass = (msg) => console.log("PASS  " + msg);

function walk(dir, out = []) {
  for (const name of readdirSync(dir)) {
    if (name === ".git" || name === "node_modules") continue;
    const p = join(dir, name);
    if (statSync(p).isDirectory()) walk(p, out);
    else if (name.endsWith(".json")) out.push(p);
  }
  return out;
}

for (const file of walk(root)) {
  try {
    JSON.parse(readFileSync(file, "utf8"));
    pass("valid JSON: " + relative(root, file));
  } catch (err) {
    fail("invalid JSON: " + relative(root, file) + ": " + err.message);
  }
}

const m = JSON.parse(readFileSync(join(root, "suite.manifest.json"), "utf8"));
const check = (cond, msg) => (cond ? pass(msg) : fail(msg));
const sha256 = /^[0-9a-f]{64}$/;
const sha1 = /^[0-9a-f]{40}$/;

check(m.schema === "vanta.suite/v1", "manifest schema is vanta.suite/v1");
const prime = m.components?.["vanta-prime"];
const desk = m.components?.["vanta-desk"];
check(prime?.repository === "smfworks/vanta-prime", "vanta-prime repository");
check(sha1.test(prime?.source?.commit ?? ""), "vanta-prime commit is a full SHA");
check(prime?.bind === "127.0.0.1:18789", "vanta-prime binds 127.0.0.1:18789");
check(Array.isArray(prime?.required_env) && prime.required_env.includes("VANTA_DESK_URL") && prime.required_env.includes("VANTA_DESK_GATEWAY_TOKEN"), "vanta-prime required env vars listed");
check(desk?.repository === "smfworks/vanta-desk", "vanta-desk repository");
check(/^v\d+\.\d+\.\d+$/.test(desk?.release?.tag ?? ""), "vanta-desk release tag");
check(sha1.test(desk?.release?.commit ?? ""), "vanta-desk release commit is a full SHA");
check(desk?.protocol === "vanta.desk/v1", "vanta-desk protocol is vanta.desk/v1");
check(desk?.bind === "127.0.0.1:18790", "vanta-desk binds 127.0.0.1:18790");
check(Array.isArray(desk?.required_env) && desk.required_env.includes("VANTA_DESK_GATEWAY_TOKEN"), "vanta-desk required env vars listed");

const targets = [
  "x86_64-unknown-linux-gnu",
  "aarch64-unknown-linux-gnu",
  "x86_64-apple-darwin",
  "aarch64-apple-darwin",
  "x86_64-pc-windows-msvc",
  "aarch64-pc-windows-msvc",
];
for (const t of targets) {
  const a = desk?.assets?.[t];
  check(Boolean(a) && sha256.test(a.sha256 ?? "") && typeof a.file === "string" && a.file.includes(desk.release.tag) && a.file.includes(t), "asset pinned with SHA-256: " + t);
}
check(Object.keys(desk?.assets ?? {}).length === targets.length, "exactly six release targets pinned");
check(Array.isArray(m.future_components), "future_components slot present");

if (failures) {
  console.error(failures + " validation failure(s)");
  process.exit(1);
}
console.log("All manifest checks passed.");
