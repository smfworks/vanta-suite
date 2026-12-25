# Vanta AI Agent Suite Roadmap: Proposed Components

This directory holds the proposed future components of the **Vanta AI Agent Suite**. Each document is a draft software requirements specification (SRS). Nothing here is implemented or released yet, and none of these components is part of the pinned suite in [`suite.manifest.json`](../../suite.manifest.json).

Today the suite composes three pinned components:

- **Vanta Prime** (`vanta-prime`): the agent runtime, gateway, and Operator Console. It is the control plane, with a deny-by-default capability policy.
- **Vanta Desk** (`vanta-desk`): the cross-platform computer-use engine that observes and acts on the desktop.
- **Vanta Guard** (`vanta-guard`): the human-in-the-loop approval overlay, global kill switch, and hash-chained audit log (shipped and pinned in `suite.manifest.json`).
- **Vanta Suite** (`vanta-suite`): the thin composition layer that pins verified versions and ships the installers, wiring recipes, and cross-repo integration tests.

The proposed components plug into that same structure. Each one would be a standalone component with its own repository and releases, wired in through `vanta-suite` using the checklist in [`recipes/adding-a-component.md`](../../recipes/adding-a-component.md).

## Proposed components

| Component | Description | Status | Spec |
| --- | --- | --- | --- |
| `vanta-guard` | Human-in-the-loop approval overlay and immutable, hash-chained audit log for actions outside an agent's pre-approved capabilities. | **Shipped** (`v0.1.0`, [smfworks/vanta-guard](https://github.com/smfworks/vanta-guard)) | [vanta-guard.md](vanta-guard.md) |
| `vanta-vault` | Scoped, local-first memory and context engine with capability-scoped memory namespaces. | Repo initialized ([smfworks/vanta-vault](https://github.com/smfworks/vanta-vault)) | [vanta-vault.md](vanta-vault.md) |
| `vanta-web` | Sandboxed browser and DOM automation addon with isolated profiles and deny-by-default network allowlists. | Draft / Proposed | [vanta-web.md](vanta-web.md) |
| `vanta-pulse` | Linux-native event and trigger bus for filesystem, timer, D-Bus, and local webhook events. | Draft / Proposed | [vanta-pulse.md](vanta-pulse.md) |
| `vanta-link` | Ambient local voice interface and encrypted remote interface over a private mesh network. | Draft / Proposed | [vanta-link.md](vanta-link.md) |

## How they fit together

- **`vanta-guard`** sits between `vanta-prime` and the execution addons (`vanta-desk`, `vanta-web`, `vanta-vault`). It intercepts actions that need approval, returns a decision to `vanta-prime`, and records every decision in a tamper-evident local audit log.
- **`vanta-vault`** registers as a memory and context provider for `vanta-prime`, with an optional read-only feed of approved workspace context from `vanta-desk`.
- **`vanta-web`** is a domain-specific execution addon alongside `vanta-desk`. It gives `vanta-prime` semantic browser tools and asks `vanta-guard` for approval before state-changing actions.
- **`vanta-pulse`** is an inbound event producer. It turns local system events into policy-checked triggers that start pre-registered `vanta-prime` workflows with least-privilege capability profiles.
- **`vanta-link`** is a frontend transport adapter. It sends user intents from local voice or a paired remote device to `vanta-prime`, and it can relay `vanta-guard` approval prompts to the user when they are away from the keyboard.

All five keep the suite's deny-by-default model: capabilities are granted explicitly, and anything not granted is refused.
