# Software Requirements Specification: `vanta-web`
**Component:** Sandboxed Browser & DOM Automation Addon  
**Ecosystem:** Vanta Suite (`vanta-prime`, `vanta-desk`, `vanta-suite`)  
**Status:** Draft / Proposal  

---

## 1. Overview & Purpose
`vanta-web` provides structured, deterministic browser automation for `vanta-prime`. Rather than relying on brittle pixel-based GUI control via `vanta-desk` to interact with web applications, `vanta-web` exposes a clean, DOM-aware interface backed by isolated browser profiles and strict network allowlists.

### 1.1 Goals
- Enable fast, reliable web research, form filling, and SaaS workflow automation.
- Keep web browsing isolated from the user's primary personal browser session and credentials.
- Enforce deny-by-default domain, HTTP method, and download policies.

---

## 2. Integration with Vanta Suite
- **Composition (`vanta-suite`):** Plugs in as a domain-specific execution addon alongside `vanta-desk`.
- **Control Plane (`vanta-prime`):** Exposes high-level semantic browser tools (`web.navigate`, `web.extract`, `web.click`, `web.fill`, `web.screenshot`).
- **Approval Layer (`vanta-guard`):** Requests human approval before submitting forms, executing `POST`/`PUT`/`DELETE` mutations on sensitive domains, or downloading files.

---

## 3. Functional Requirements

### 3.1 Browser Session Management
- **FR-01 (Isolated Profiles):** Support ephemeral (incognito) sessions by default, plus named persistent profiles stored in isolated directories (e.g., `~/.local/share/vanta-web/profiles/<name>`).
- **FR-02 (Headless & Headed Modes):** Run headless by default for background tasks, with an option to attach or launch a visible window for human takeover (e.g., solving CAPTCHAs or 2FA).
- **FR-03 (Session Snapshots):** Capture DOM snapshots, accessibility trees, and screenshots on demand for `vanta-prime` reasoning.

### 3.2 Semantic DOM Interaction
- **FR-04 (Accessibility Tree Extraction):** Convert complex web pages into a compact, token-efficient accessibility tree with stable element IDs for LLM consumption.
- **FR-05 (Structured Extraction):** Support extracting clean Markdown, tables, or CSS/XPath-targeted content without raw HTML bloat.
- **FR-06 (Deterministic Actions):** Support clicking, typing, selecting dropdowns, scrolling, and waiting for network idle or specific selectors.

### 3.3 Network & Content Controls
- **FR-07 (Domain Allowlist/Denylist):** Intercept all browser requests via CDP/Playwright routing and block any domain not permitted by the active capability policy.
- **FR-08 (Action Gating):** Distinguish between read-only navigation (`GET`) and state-mutating actions (form submissions, file uploads, downloads).
- **FR-09 (Download Sandboxing):** Restrict all file downloads to a designated temporary quarantine directory.

---

## 4. Security & Capability Model
- **OS-Level Sandboxing:** Run browser instances inside Linux namespaces / `bwrap` (Bubblewrap) or Firejail with no access to the user's `$HOME` directory.
- **Prompt Injection Defense:** Tag all extracted web content with clear untrusted-data boundaries before returning it to `vanta-prime`.
- **Credential Isolation:** Never access the user's system browser cookies or password managers unless an explicit, scoped profile is provisioned.

---

## 5. Non-Functional Requirements
- **NFR-01 (Engine):** Built on Chromium/Firefox via Playwright or direct Chrome DevTools Protocol (CDP).
- **NFR-02 (Resource Limits):** Enforce configurable memory and CPU caps per browser instance, plus automatic cleanup of orphaned browser processes on exit.
- **NFR-03 (Token Efficiency):** Accessibility tree distillation should reduce raw HTML size by at least 85% while preserving interactive elements.

---

## 6. Proposed Interface (Tool Schema)
```json
{
  "tool": "web.navigate",
  "parameters": {
    "url": "https://example.com",
    "profile": "ephemeral",
    "wait_until": "networkidle"
  }
}
```

---

## 7. Phased Roadmap
1. **MVP:** Headless Playwright bridge, domain allowlist interceptor, Markdown/accessibility-tree extraction, and basic click/fill actions.
2. **v1.0:** Bubblewrap sandboxing, headed human-takeover mode, persistent named profiles, and download quarantine.
3. **Future:** Multi-tab parallel research sessions and built-in visual grounding fallback for canvas-heavy web apps.