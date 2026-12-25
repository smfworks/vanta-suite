# Software Requirements Specification: `vanta-pulse`
**Component:** Linux-Native Event & Trigger Bus  
**Ecosystem:** Vanta (`vanta-prime`, `vanta-desk`, `vanta-suite`)  
**Status:** Draft / Proposed  

---

## 1. Overview & Purpose
`vanta-pulse` transforms `vanta-prime` from a purely reactive, prompt-driven assistant into an event-driven local automation daemon. It listens to native Linux system events (filesystem changes, D-Bus signals, timers, and local webhooks) and dispatches structured, policy-checked triggers into `vanta-suite`.

## 2. Architectural Fit
* **Composition (`vanta-suite`):** Acts as an inbound event producer that invokes pre-registered `vanta-prime` workflows/playbooks with least-privilege capability profiles.
* **OS Integration:** Runs as a lightweight `systemd --user` service, bridging Linux kernel/desktop primitives to the Vanta control plane.

---

## 3. Functional Requirements

### 3.1 Event Sources (Watchers)
* **FR-1.1 (Filesystem):** Watch specific directories/files via Linux `inotify` (e.g., `CREATE`, `CLOSE_WRITE`, `MOVED_TO`) with glob filtering (e.g., `~/Downloads/*.pdf`).
* **FR-1.2 (Schedule / Timers):** Support cron-style and `systemd`-style recurring schedules (e.g., daily morning briefing, weekly repo cleanup).
* **FR-1.3 (D-Bus):** Subscribe to desktop D-Bus signals (e.g., desktop notifications, USB device mount, battery/power state changes, screen lock/unlock).
* **FR-1.4 (Local Webhooks):** Optional `127.0.0.1`-only HTTP listener for local tools (e.g., Git hooks, local CI runners) to emit events.

### 3.2 Routing, Filtering & Debouncing
* **FR-2.1:** Declarative rule definitions (TOML/YAML) mapping an event source + filter condition to a target `vanta-prime` workflow.
* **FR-2.2:** Support debouncing and rate-limiting per rule (e.g., "trigger at most once every 30 seconds" or "batch file events over a 5-second window") to prevent runaway agent loops.
* **FR-2.3:** Support dead-letter logging for failed or rejected triggers.

### 3.3 Context Injection
* **FR-3.1:** Package event metadata (file path, timestamp, D-Bus payload) into a sanitized JSON payload passed to `vanta-prime`.

---

## 4. Non-Functional Requirements
* **NFR-1 (Resource Efficiency):** Idle memory footprint `< 20MB` RAM and near-zero CPU usage (strictly event-driven, no polling loops).
* **NFR-2 (Reliability):** Persist pending/scheduled state across reboots and recover gracefully if `vanta-prime` is temporarily offline.
* **NFR-3 (Observability):** Emit structured logs to `journald` and `vanta-guard`.

---

## 5. Security & Deny-by-Default Model
* **Explicit Workflow Binding:** `vanta-pulse` can only trigger pre-defined, user-signed/approved workflow definitions—never arbitrary free-form prompts constructed from untrusted event payloads.
* **Least-Privilege Profiles:** Each trigger rule must declare a static, minimal capability profile (e.g., an invoice-sorting trigger gets read access to `~/Downloads` and write access to `~/Documents/Invoices`, with zero shell or web access).
* **Loop Prevention:** Track origin metadata on filesystem/desktop actions so an agent modifying a watched directory does not recursively re-trigger itself.

---

## 6. Proposed Rule Configuration Example
```toml
[[rule]]
id = "sort-downloaded-invoices"
source = "inotify"
path = "~/Downloads"
events = ["CLOSE_WRITE"]
glob = "*invoice*.pdf"
debounce_sec = 5
max_runs_per_hour = 10

[rule.target]
workflow = "extract-and-file-invoice"
capability_profile = "invoices-restricted"
```

---

## 7. Phased Delivery Plan
* **Phase 1 (MVP):** `systemd --user` daemon, `inotify` watcher, cron scheduler, TOML rule engine, debouncing, and `vanta-prime` IPC trigger dispatch.
* **Phase 2:** D-Bus signal subscriber, loop-prevention tagging, and rate-limiting.
* **Phase 3:** Localhost webhook receiver, rule dry-run/testing CLI (`vanta-pulse test`), and pause/resume controls via `vanta-guard`.