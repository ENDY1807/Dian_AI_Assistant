# DIAN AI — System Architecture & Engineering Blueprint

## 1. Product Overview

**DIAN AI** is a modular, distributed, security-first Autonomous Personal AI Assistant ecosystem connecting a user's digital and physical environments across Windows 11, Android, Web/Desktop command center, Cloud/VPS backend, and Home Assistant smart home infrastructure.

---

## 2. High-Level Architecture

```
+-----------------------------------------------------------------------------+
|                              CLIENT SURFACES                                |
|  +-----------------------+  +--------------------+  +--------------------+  |
|  |  Desktop Command      |  |  Android Companion |  |  Voice Pipeline    |  |
|  |  Center (Tauri/React) |  |  (Flutter)         |  |  (Wake/STT/TTS)    |  |
|  +-----------+-----------+  +---------+----------+  +---------+----------+  |
+--------------|------------------------|-----------------------|-------------+
               | HTTPS / WSS            | HTTPS / WSS           | Audio / WSS
               v                        v                       v
+-----------------------------------------------------------------------------+
|                         API GATEWAY & EDGE SECURITY                         |
|  TLS 1.3  |  JWT + Refresh Rotation  |  Per-Device Auth  |  Rate Limiter    |
+---------------------------------------+-------------------------------------+
                                        |
                                        v
+-----------------------------------------------------------------------------+
|                        DIAN AI CORE (Python / FastAPI)                      |
|  +-------------------+  +--------------------+  +------------------------+  |
|  | Orchestrator &    |  | Model Router       |  | Policy & Permission    |  |
|  | Planner           |  | (Ollama / Cloud)   |  | Engine (RBAC + Scopes) |  |
|  +--------+----------+  +---------+----------+  +-----------+------------+  |
|           |                       |                         |               |
|  +--------v-----------------------v-------------------------v------------+  |
|  |                    11 Specialized Agent Runtime                       |  |
|  |  Personal | Research | Productivity | PC Control | File | Browser     |  |
|  |  Notification | Communication | Smart Home | Device | Monitoring      |  |
|  +----------------------------------+------------------------------------+  |
+-------------------------------------|---------------------------------------+
                                      |
          +---------------------------+---------------------------+
          |                           |                           |
          v                           v                           v
+-------------------+     +-----------------------+     +---------------------+
|   DATA & MEMORY   |     |  EVENT & WORKER BUS   |     |   DEVICE / EDGE     |
|  PostgreSQL 16    |     |  Redis 7 (Streams,    |     |  Windows PC Agent   |
|  + pgvector       |     |  Pub/Sub, Cache)      |     |  (Rust Service)     |
|  (5 Memory Layers)|     |  Async Workers        |     |  Home Assistant     |
|  Audit Logs       |     |  Event Engine         |     |  (REST/WS/MQTT)     |
+-------------------+     +-----------------------+     +---------------------+
```

---

## 3. Service Boundaries

| Service | Tech Stack | Responsibility | Deployment Unit |
| :--- | :--- | :--- | :--- |
| **DIAN AI Core** (`services/core`) | Python 3.12, FastAPI, SQLAlchemy 2 (async), Pydantic v2 | Auth, RBAC, device identity, agent orchestration, model routing, memory management, policy enforcement, audit logging, REST + WS APIs | Docker container (`dian-core`) |
| **Event & Worker Engine** (`services/worker` — Phase 8+) | Python 3.12, Redis Streams / ARQ | Background jobs, scheduled triggers, notification deduplication/escalation, telemetry ingestion | Docker container (`dian-worker`) |
| **Windows PC Agent** (`services/pc-agent` — Phase 6) | Rust (`tokio`, `windows-rs`, `tungstenite`) | Windows background service: permission-gated app launch, file search, window/clipboard control, approved commands, system metrics | Native Windows Service (`.exe`) |
| **Desktop Command Center** (`apps/desktop` — Phase 12) | Tauri 2 + React + TypeScript | 17-page dark-first command center UI, local IPC + Core WSS/REST | Native Windows Installer |
| **Android Companion** (`apps/android` — Phase 7) | Flutter (Dart) | Voice chat, FCM push notifications, task approvals, device status, background WebSocket/WorkManager | Android APK/AAB |
| **Smart Home Bridge** (`services/core` / MQTT — Phase 11) | Home Assistant REST/WS + Mosquitto MQTT | Device discovery, state sync, safety-checked automations | Docker (`mosquitto`) + External HA |

---

## 4. Security Architecture

1. **Zero-Trust Device Identity**: Every client (Desktop, Android, PC Agent) registers a unique `device_id`, hardware/platform fingerprint, and Ed25519/ECDSA public key or device secret.
2. **Token Lifecycle**:
   - Short-lived JWT Access Tokens (15 min) bound to `user_id`, `device_id`, `role`, and `scopes`.
   - Opaque Refresh Tokens (30 days) stored as SHA-256 hashes in PostgreSQL with **strict rotation & reuse detection** (reusing a rotated token revokes the entire token family).
3. **Emergency Stop (Kill Switch)**: Global and per-agent emergency stop flag in Core/Redis immediately halts active tool executions, outbound calls, and PC/smart-home actions.
4. **Prompt Injection Defense**:
   - Strict separation between `system` policy instructions, `user` commands, and `untrusted` external data (web pages, emails, tool outputs).
   - Untrusted inputs are wrapped in explicit data delimiters and never granted tool-execution authority without policy evaluation and user confirmation for high-impact scopes.
5. **Auditability**: Every auth event, permission change, tool execution, approval decision, and emergency stop is written to an append-only `audit_logs` table.

---

## 5. External Dependencies

| Category | Dependency | Purpose | Phase |
| :--- | :--- | :--- | :--- |
| **Database** | PostgreSQL 16 + `pgvector` | Relational state + semantic vector embeddings | Phase 1–4 |
| **Cache / Bus** | Redis 7 | Rate limiting, session state, event streams, pub/sub | Phase 1–8 |
| **Local LLM** | Ollama | Privacy-preserving local inference & embeddings | Phase 3 |
| **Cloud LLM** | OpenAI / Anthropic / Gemini APIs (adapter-based) | Frontier reasoning, tool calling, fallback routing | Phase 3 |
| **Voice** | Whisper / Deepgram (STT), Piper / ElevenLabs (TTS), Silero VAD | Low-latency voice pipeline | Phase 5 |
| **Smart Home** | Home Assistant + Mosquitto MQTT | Device control & telemetry | Phase 11 |
| **Telephony** | Twilio / Telnyx (adapter-based) | Authorized outbound AI voice calls | Phase 10 |
| **Push** | Firebase Cloud Messaging (FCM) | Android push notifications | Phase 7–8 |

---

## 6. Development Roadmap (13 Phases)

- **Phase 1: Architecture & Repository Setup** *(Current)* — Monorepo layout, docs, Docker Compose, DB schema design, CI/tooling baseline.
- **Phase 2: Authentication & DIAN AI Core** *(Current)* — FastAPI Core, JWT + refresh rotation, RBAC, device registration, audit logging, policy engine foundation, health checks, test suite.
- **Phase 3: Model Provider Integration** — Unified `ModelAdapter` interface, Ollama + Cloud adapters, streaming, tool-calling schema, fallback router, cost/usage tracking.
- **Phase 4: Chat & Long-Term Memory** — 5-layer memory (Working, Episodic, Semantic, Preference, Task) on PostgreSQL + `pgvector`, relevance scoring, expiration, user edit/delete.
- **Phase 5: Voice Assistant** — Wake word, Silero VAD, STT, NLU/reasoning, interruptible TTS, voice state machine.
- **Phase 6: Windows PC Agent (Rust)** — Windows service, mTLS/WSS link to Core, permission-gated executor, approval flow, audit trail.
- **Phase 7: Android Companion App (Flutter)** — Auth, secure storage, voice UI, approvals, WorkManager/FCM.
- **Phase 8: Event & Notification Engine** — Priority classification, deduplication, quiet hours, escalation rules.
- **Phase 9: Research & Communication Integrations** — Multi-source web research with citation verification; Email/Calendar connectors with draft/approval workflows.
- **Phase 10: Telephony Integration** — Outbound AI voice calls with verified numbers, thresholds, retry limits, emergency stop.
- **Phase 11: Home Assistant Integration** — REST/WS/MQTT bridge, device grouping, safety constraints.
- **Phase 12: Unified Multi-Device Dashboard (Tauri + React)** — All 17 command-center views backed by live Core APIs.
- **Phase 13: Testing, Hardening & Production Deployment** — Load testing, security audit, backup/recovery drills, production compose/Kubernetes manifests.
