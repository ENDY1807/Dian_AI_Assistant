# DIAN AI — Database Schema Specification (PostgreSQL 16 + pgvector)

All tables use UUIDv7/UUIDv4 primary keys, UTC timestamps (`TIMESTAMPTZ`), and strict foreign-key integrity.

---

## 1. Phase 2 Core Tables (Implemented Now)

### `users`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | User identifier |
| `email` | `VARCHAR(320)` | `UNIQUE, NOT NULL` | Normalized lowercase |
| `username` | `VARCHAR(64)` | `UNIQUE, NOT NULL` | Display handle |
| `hashed_password` | `VARCHAR(255)` | `NOT NULL` | Argon2id / bcrypt hash |
| `role` | `VARCHAR(32)` | `NOT NULL, DEFAULT 'owner'` | `owner`, `admin`, `member`, `viewer` |
| `is_active` | `BOOLEAN` | `NOT NULL, DEFAULT TRUE` | Account status |
| `emergency_stop` | `BOOLEAN` | `NOT NULL, DEFAULT FALSE` | Global kill switch for user's ecosystem |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### `devices`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | Device identifier |
| `user_id` | `UUID` | `FK -> users.id, NOT NULL` | Owner |
| `name` | `VARCHAR(128)` | `NOT NULL` | e.g., "Workstation-Win11" |
| `device_type` | `VARCHAR(32)` | `NOT NULL` | `desktop`, `android`, `pc_agent`, `web`, `smart_hub` |
| `platform` | `VARCHAR(64)` | `NOT NULL` | `windows_11`, `android_15`, `linux`, etc. |
| `fingerprint_hash` | `VARCHAR(128)` | `NOT NULL` | Hardware/installation hash |
| `status` | `VARCHAR(32)` | `NOT NULL, DEFAULT 'online'` | `online`, `offline`, `revoked` |
| `trust_level` | `VARCHAR(32)` | `NOT NULL, DEFAULT 'standard'` | `trusted`, `standard`, `restricted` |
| `last_seen_at` | `TIMESTAMPTZ` | `NULL` | Heartbeat timestamp |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### `refresh_tokens`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | |
| `user_id` | `UUID` | `FK -> users.id, NOT NULL` | |
| `device_id` | `UUID` | `FK -> devices.id, NOT NULL` | Bound to specific device |
| `token_family` | `UUID` | `NOT NULL, INDEX` | Shared across rotations for reuse detection |
| `token_hash` | `VARCHAR(128)` | `UNIQUE, NOT NULL` | SHA-256 of opaque refresh token |
| `expires_at` | `TIMESTAMPTZ` | `NOT NULL` | |
| `revoked_at` | `TIMESTAMPTZ` | `NULL` | Set on rotation, logout, or reuse compromise |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### `agents`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | |
| `slug` | `VARCHAR(64)` | `UNIQUE, NOT NULL` | e.g., `pc_control`, `research` |
| `name` | `VARCHAR(128)` | `NOT NULL` | Human-readable name |
| `description` | `TEXT` | `NOT NULL` | Role & boundaries |
| `is_enabled` | `BOOLEAN` | `NOT NULL, DEFAULT TRUE` | Toggleable per system |
| `risk_tier` | `VARCHAR(32)` | `NOT NULL` | `low`, `medium`, `high`, `critical` |
| `allowed_scopes` | `JSONB` | `NOT NULL` | List of permitted capability scopes |
| `requires_approval_scopes` | `JSONB` | `NOT NULL` | Scopes requiring explicit user confirmation |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL` | |

### `audit_logs`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PK` | |
| `user_id` | `UUID` | `FK -> users.id, NULL` | Actor (if authenticated) |
| `device_id` | `UUID` | `FK -> devices.id, NULL` | Source device |
| `agent_slug` | `VARCHAR(64)` | `NULL` | Agent involved |
| `action` | `VARCHAR(128)` | `NOT NULL, INDEX` | e.g., `auth.login`, `policy.deny`, `agent.execute` |
| `resource` | `VARCHAR(256)` | `NULL` | Target resource |
| `outcome` | `VARCHAR(32)` | `NOT NULL` | `success`, `denied`, `failure`, `pending_approval` |
| `ip_address` | `VARCHAR(64)` | `NULL` | Client IP |
| `details` | `JSONB` | `NOT NULL, DEFAULT '{}'` | Structured metadata (no secrets) |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL, INDEX` | Append-only timestamp |

---

## 2. Phase 3–12 Planned Tables

- **`conversations` & `messages`** (Phase 3–4): Session tracking, model used, token counts, cost estimation.
- **`memory_items`** (Phase 4): `id`, `user_id`, `layer` (`working`, `episodic`, `semantic`, `preference`, `task`), `content`, `embedding` (`vector(1536)` via `pgvector`), `importance_score`, `expires_at`, `source_message_id`, `is_pinned`, `user_verified`.
- **`events`** (Phase 8): `id`, `source`, `event_type`, `priority` (`low`, `normal`, `high`, `urgent`), `relevance_score`, `payload`, `processed_at`.
- **`notifications`** (Phase 8): `id`, `user_id`, `category` (`informational`, `reminder`, `important`, `urgent`), `dedup_key`, `title`, `body`, `delivery_status`, `acknowledged_at`.
- **`approval_requests`** (Phase 6–11): `id`, `user_id`, `agent_slug`, `action`, `risk_level`, `payload`, `status` (`pending`, `approved`, `rejected`, `expired`), `decided_by_device_id`, `expires_at`.
- **`tasks`** (Phase 4–8): `id`, `user_id`, `title`, `status`, `due_at`, `recurrence`, `assigned_agent`.
- **`research_reports`** (Phase 9): `id`, `user_id`, `query`, `summary`, `claims_json`, `sources_json`, `created_at`.
- **`call_logs`** (Phase 10): `id`, `user_id`, `event_id`, `provider`, `to_number_masked`, `status`, `transcript_summary`, `duration_sec`.
- **`smart_home_devices`** (Phase 11): `id`, `ha_entity_id`, `domain`, `friendly_name`, `capabilities`, `last_state`, `safety_limits`.
