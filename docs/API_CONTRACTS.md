# DIAN AI — API Contracts (v1)

Base URL: `/api/v1`
Content-Type: `application/json`

## Standard Error Format
```json
{
  "error": {
    "code": "AUTH_INVALID_CREDENTIALS",
    "message": "Invalid email or password.",
    "request_id": "req_01J..."
  }
}
```

---

## 1. Health & System
- `GET /api/v1/health/live` — Liveness probe (`200 OK`).
- `GET /api/v1/health/ready` — Readiness probe checking DB connectivity (`200 OK` or `503 Service Unavailable`).
- `GET /api/v1/system/status` *(Auth required)* — Operational status, emergency stop state, registered agent count, connected device count.
- `POST /api/v1/system/emergency-stop` *(Auth required, owner/admin)* — Activates or clears global emergency stop; writes audit log.

## 2. Authentication & Session Management
- `POST /api/v1/auth/register` — Register user + initial device; returns `{ user, device, tokens }`.
- `POST /api/v1/auth/login` — Authenticate with email/password + device metadata; returns `{ user, device, tokens }`.
- `POST /api/v1/auth/refresh` — Rotate refresh token; returns new `{ access_token, refresh_token, expires_in }`. Reuse of revoked token revokes entire token family (`401`).
- `POST /api/v1/auth/logout` *(Auth required)* — Revoke current device refresh token family.
- `GET /api/v1/auth/me` *(Auth required)* — Current user profile & active device context.

## 3. Device Identity & Management
- `GET /api/v1/devices` *(Auth required)* — List user's registered devices.
- `POST /api/v1/devices/register` *(Auth required)* — Register a new companion device (`desktop`, `android`, `pc_agent`, `web`, `smart_hub`).
- `POST /api/v1/devices/{device_id}/heartbeat` *(Auth required)* — Update device `last_seen_at` and status.
- `POST /api/v1/devices/{device_id}/revoke` *(Auth required)* — Revoke device access and all its refresh tokens.

## 4. Agents & Permission Policies
- `GET /api/v1/agents` *(Auth required)* — List all 11 specialized agents with status, risk tier, allowed scopes, and approval-required scopes.
- `PATCH /api/v1/agents/{slug}` *(Auth required, owner/admin)* — Enable/disable an agent.
- `POST /api/v1/agents/evaluate` *(Auth required)* — Policy dry-run/evaluation endpoint: given `{ agent_slug, scope, target }`, returns `allow`, `require_approval`, or `deny` (respecting emergency stop, agent status, RBAC, and scope rules).

## 5. Audit Logs
- `GET /api/v1/audit-logs` *(Auth required, owner/admin)* — Paginated, filterable audit trail (`action`, `outcome`, `agent_slug`).

## 6. WebSocket Protocol (`/api/v1/ws`) — Phase 2 Foundation
- Connect with `?token=<access_token>`.
- Envelope:
```json
{
  "type": "ping | pong | status | command | approval | event",
  "id": "msg_uuid",
  "timestamp": "2026-12-21T13:47:48Z",
  "payload": {}
}
```
