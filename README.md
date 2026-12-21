# DIAN AI — Autonomous Personal AI Assistant Ecosystem

DIAN AI is a modular, security-first personal AI assistant ecosystem connecting Windows 11, Android, Desktop Command Center, Smart Home (Home Assistant), and Cloud/VPS orchestration.

## Repository Structure

```
.
├── docs/                   # Architecture, DB schemas, API contracts, Agent permissions
├── infra/                  # Docker Compose, PostgreSQL + pgvector init, Redis, Mosquitto
├── services/
│   ├── core/               # DIAN AI Core (Python 3.12 + FastAPI) — Phase 2 Active
│   ├── worker/             # Event & Notification Engine (Phase 8+)
│   └── pc-agent/           # Windows Background Agent in Rust (Phase 6)
└── apps/
    ├── desktop/            # Tauri + React + TypeScript Command Center (Phase 12)
    └── android/            # Flutter Android Companion App (Phase 7)
```

## Documentation
- [System Architecture & Roadmap](docs/ARCHITECTURE.md)
- [Database Schema](docs/DATABASE_SCHEMA.md)
- [API Contracts (v1)](docs/API_CONTRACTS.md)
- [Agent Permissions & Boundaries](docs/AGENT_PERMISSIONS.md)

## Quick Start (DIAN AI Core — Phase 2)

```bash
cd services/core
cp .env.example .env
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```

Run tests:
```bash
cd services/core
pytest
```
