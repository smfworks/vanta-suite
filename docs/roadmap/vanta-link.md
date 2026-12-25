# Software Requirements Specification: `vanta-link`
**Component:** Ambient Voice & Encrypted Remote Interface  
**Ecosystem:** Vanta (`vanta-prime`, `vanta-desk`, `vanta-suite`)  
**Status:** Draft / Proposed  

---

## 1. Overview & Purpose
`vanta-link` decouples how you interact with Vanta from sitting in front of a local terminal. It provides two complementary ambient interfaces: a **fully local voice loop** (hands-free desktop control) and an **encrypted remote bridge** (dispatching tasks and responding to `vanta-guard` approvals from a mobile device or another machine over a private mesh network).

## 2. Architectural Fit
* **Composition (`vanta-suite`):** Acts as a frontend transport adapter that sends user intents to `vanta-prime` and streams status updates/responses back to the user.
* **Security Integration (`vanta-guard`):** Can relay `vanta-guard` approval requests to the user's phone when they are away from the keyboard (AFK).

---

## 3. Functional Requirements

### 3.1 Local Voice Interface (Optional Module)
* **FR-1.1 (Wake Word / Push-to-Talk):** Support a configurable global hotkey (Push-to-Talk) and optional local wake-word detection (e.g., OpenWakeWord).
* **FR-1.2 (Local STT):** Transcribe speech offline using local models (e.g., `whisper.cpp`).
* **FR-1.3 (Local TTS):** Speak concise status updates and responses offline using local synthesis (e.g., Piper TTS).
* **FR-1.4 (Audio Ducking):** Optionally pause or duck system media playback via PipeWire/PulseAudio while listening or speaking.

### 3.2 Encrypted Remote Bridge
* **FR-2.1 (Transport):** Expose a lightweight API/WebSocket bound strictly to a private interface (e.g., Tailscale/WireGuard IP) with mutual TLS (mTLS) or Noise Protocol encryption—never exposed to the public internet.
* **FR-2.2 (Task Dispatch & Streaming):** Allow authenticated remote clients (mobile PWA, CLI, or Matrix/Signal local bridge) to submit tasks, view live step-by-step progress, and cancel running tasks.
* **FR-2.3 (Remote Approvals):** Receive `vanta-guard` approval prompts remotely and send cryptographically signed `allow_once` / `deny` / `abort` responses.

---

## 4. Non-Functional Requirements
* **NFR-1 (Voice Latency):** End-to-end voice turnaround (end-of-speech to intent dispatch) must be `< 1.0s` on local GPU or modern CPU.
* **NFR-2 (Offline Operation):** The voice module must function with zero internet connectivity.
* **NFR-3 (Battery/Idle Efficiency):** Remote bridge must use lightweight keepalives and push-style event streaming rather than aggressive polling.

---

## 5. Security & Deny-by-Default Model
* **Device Pairing:** Remote devices must be explicitly paired via local QR code / out-of-band key exchange and can be revoked instantly via `vanta-link revoke <device-id>`.
* **Remote Capability Ceiling:** Remote sessions default to a stricter capability ceiling than local physical sessions (e.g., disallowing raw shell execution unless explicitly unlocked).
* **Voice Safety:** Voice-transcribed commands that map to destructive actions must always trigger a confirmation step (`vanta-guard` or explicit verbal/button confirmation) to prevent misheard transcriptions from causing damage.

---

## 6. Proposed Architecture Overview
```text
[Mobile Client / Local Mic]
         │
         ▼ (mTLS over Tailscale / PipeWire Audio)
   [ vanta-link ]
    ├── Voice Engine (whisper.cpp + Piper)
    └── Remote Gateway (Device Auth + Event Stream)
         │
         ▼ (Local Unix Socket)
   [ vanta-suite ] ──► [ vanta-prime ] & [ vanta-guard ]
```

---

## 7. Phased Delivery Plan
* **Phase 1 (MVP):** Encrypted remote gateway over Tailscale/WireGuard with device pairing, mobile-friendly local PWA for task dispatch, and live status streaming.
* **Phase 2:** `vanta-guard` remote approval integration and remote capability ceilings.
* **Phase 3:** Local voice module (Push-to-Talk, `whisper.cpp`, Piper TTS, and PipeWire audio ducking).