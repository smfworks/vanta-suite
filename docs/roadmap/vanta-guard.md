# Software Requirements Specification: `vanta-guard`
**Component:** Human-in-the-Loop Approval Overlay & Immutable Audit Log  
**Ecosystem:** Vanta Suite (`vanta-prime`, `vanta-desk`, `vanta-suite`)  
**Status:** Draft / Proposal  

---

## 1. Overview & Purpose
`vanta-guard` makes `vanta-prime`'s deny-by-default security model ergonomic for daily use. When an agent attempts an action outside its pre-approved capabilities (e.g., running a destructive shell command, clicking "Send" in an email, or accessing a new directory), `vanta-guard` intercepts the request, presents a fast Linux-native approval prompt, and records every decision and tool execution in a tamper-evident local audit log.

### 1.1 Goals
- Provide frictionless, real-time capability elevation without editing config files mid-task.
- Give the user complete visibility and an emergency "kill switch" over active agent actions.
- Maintain a searchable, cryptographically chained local audit log of all agent activity.

---

## 2. Integration with Vanta Suite
- **Composition (`vanta-suite`):** Acts as a middleware/interceptor sitting between `vanta-prime` and all execution addons (`vanta-desk`, `vanta-web`, `vanta-vault`).
- **Control Plane (`vanta-prime`):** Receives synchronous approval decisions (`ALLOW_ONCE`, `ALLOW_SESSION`, `DENY`, `ABORT_TASK`) over a local Unix domain socket.

---

## 3. Functional Requirements

### 3.1 Real-Time Approval UI
- **FR-01 (Native Overlay Daemon):** Display a lightweight, keyboard-driven approval dialog on Linux (Wayland layer-shell and X11 support).
- **FR-02 (Clear Context Display):** Show the requesting addon, exact tool name, human-readable summary, raw arguments, and risk level (Low / Medium / High).
- **FR-03 (Granular Decisions):** Allow the user to choose:
  - `Allow Once` (this exact call)
  - `Allow for Session` (scoped to this task/pattern)
  - `Deny` (return error to agent, let it adapt)
  - `Kill Task` (immediately terminate the active agent loop)
- **FR-04 (Timeout Behavior):** Automatically `DENY` if the user does not respond within a configurable timeout (default: 60 seconds).

### 3.2 Emergency Controls
- **FR-05 (Global Kill Switch):** Bind a configurable global hotkey (e.g., `Super+Escape`) or CLI command (`vanta-guard halt`) to immediately freeze all `vanta-desk` and `vanta-prime` execution.
- **FR-06 (Active Indicator):** Provide a minimal system tray icon or status bar module (Waybar/Polybar compatible JSON output) showing when an agent is actively running.

### 3.3 Immutable Audit Log
- **FR-07 (Comprehensive Logging):** Record every tool invocation, capability check, approval decision, timestamp, and exit status in a local SQLite or append-only JSONL log.
- **FR-08 (Hash Chaining):** Chain each log entry with the SHA-256 hash of the previous entry to detect tampering.
- **FR-09 (Audit Viewer):** Provide a CLI (`vanta-guard log --since 1h --addon vanta-desk`) to filter, inspect, and replay agent execution traces.

---

## 4. Security & Capability Model
- **Process Isolation:** `vanta-guard` runs as a separate user-owned daemon; `vanta-prime` and its addons must never have write access to `vanta-guard`'s policy store or audit logs.
- **Anti-Spoofing:** Approval dialogs must be rendered directly by `vanta-guard` using a distinct visual theme and focus-stealing protection so a rogue GUI action from `vanta-desk` cannot click "Allow" on its own prompt.

---

## 5. Non-Functional Requirements
- **NFR-01 (Responsiveness):** Approval overlay must appear within 50ms of an intercepted tool call.
- **NFR-02 (Desktop Compatibility):** Full support for Sway/Hyprland (Wayland), GNOME/KDE, and X11 window managers, with a fallback terminal UI (TUI) for SSH/headless sessions.
- **NFR-03 (Reliability):** If `vanta-guard` is unreachable, `vanta-prime` must fail closed (deny all elevated actions).

---

## 6. Proposed Interface (IPC Request)
```json
{
  "request_id": "uuid-v4",
  "task_id": "task-123",
  "addon": "vanta-desk",
  "tool": "shell.exec",
  "risk": "high",
  "summary": "Delete 14 files in ~/Downloads/temp",
  "arguments": { "cmd": "rm -rf ~/Downloads/temp/*" }
}
```

---

## 7. Phased Roadmap
1. **MVP:** Unix socket interceptor daemon, TUI/CLI approval prompt, fail-closed enforcement, and append-only JSONL audit log.
2. **v1.0:** Native Wayland/X11 overlay UI, global kill switch, Waybar status output, and hash-chained SQLite audit log.
3. **Future:** Policy learning (suggesting permanent allowlist rules based on repeated approvals) and remote approval forwarding via `vanta-link`.