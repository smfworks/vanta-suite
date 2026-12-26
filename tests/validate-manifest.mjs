#!/usr/bin/env node
// Validates suite.manifest.json and every JSON file in the repository.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";

import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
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
const guard = m.components?.["vanta-guard"];

const recipe = readFileSync(join(root, "recipes/prime-plus-desk.md"), "utf8");
check(recipe.includes("release tag `" + prime?.source?.tag + "` (commit `" + prime?.source?.commit + "`)") &&
  recipe.split(/\r?\n/).includes("git checkout " + prime?.source?.tag), "recipe matches Prime tag and commit");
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

check(guard?.repository === "smfworks/vanta-guard", "vanta-guard repository");
check(/^v\d+\.\d+\.\d+$/.test(guard?.release?.tag ?? ""), "vanta-guard release tag");
check(sha1.test(guard?.release?.commit ?? ""), "vanta-guard release commit is a full SHA");
check(guard?.protocol === "vanta.guard/v1", "vanta-guard protocol is vanta.guard/v1");
check(guard?.bind === "127.0.0.1:18791", "vanta-guard binds 127.0.0.1:18791");
check(Array.isArray(guard?.required_env) && guard.required_env.includes("VANTA_GUARD_TOKEN"), "vanta-guard required env vars listed");

const targets = [
  "x86_64-unknown-linux-gnu",
  "aarch64-unknown-linux-gnu",
  "x86_64-apple-darwin",
  "aarch64-apple-darwin",
  "x86_64-pc-windows-msvc",
  "aarch64-pc-windows-msvc",
];
for (const [name, comp] of [["vanta-desk", desk], ["vanta-guard", guard]]) {
  for (const t of targets) {
    const a = comp?.assets?.[t];
    check(Boolean(a) && sha256.test(a.sha256 ?? "") && typeof a.file === "string" && a.file.includes(comp.release.tag) && a.file.includes(t), name + " asset pinned with SHA-256: " + t);
  }
  check(Object.keys(comp?.assets ?? {}).length === targets.length, name + " has exactly six release targets pinned");
}

check(
  Array.isArray(m.wiring) &&
    m.wiring.some((w) => w.from === "vanta-prime" && w.to === "vanta-desk" && w.loopback_only === true) &&
    m.wiring.some((w) => w.from === "vanta-prime" && w.to === "vanta-guard" && w.loopback_only === true),
  "wiring includes loopback-only vanta-prime -> vanta-desk and vanta-prime -> vanta-guard"
);
check(Array.isArray(m.future_components), "future_components slot present");

if (failures) {
  console.error(failures + " validation failure(s)");
  process.exit(1);
}
console.log("All manifest checks passed.");
