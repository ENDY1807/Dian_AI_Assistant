# DIAN AI — Agent Permissions & Execution Boundaries

DIAN AI enforces **least-privilege** and **policy-before-execution**. No agent can bypass the Core Policy Engine.

## Risk Tiers & Execution Rules
- **Low**: Read-only or local non-destructive actions. Auto-allowed if agent is enabled and user role permits.
- **Medium**: State-changing internal actions (creating tasks, saving memories, drafting messages). Allowed unless restricted by user policy.
- **High**: OS automation, file modification/deletion, smart home physical actuation, outbound messages. **Requires explicit user approval** unless pre-authorized by an explicit rule.
- **Critical**: Privilege escalation, destructive shell/file commands, outbound AI voice calls, financial/security-sensitive actions. **Always requires explicit confirmation** and is blocked during Emergency Stop.

---

## The 11 Specialized Agents

| # | Slug | Agent Name | Risk Tier | Allowed Scopes (Auto) | Approval-Required Scopes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `personal_assistant` | Personal Assistant Agent | `low` | `chat:respond`, `memory:read`, `context:manage` | `memory:delete_bulk` |
| 2 | `research` | Research Agent | `low` | `web:search`, `web:fetch_public`, `report:create` | `web:authenticated_fetch` |
| 3 | `productivity` | Productivity Agent | `medium` | `task:read`, `task:create`, `task:update`, `reminder:set` | `task:delete_all` |
| 4 | `pc_control` | PC Control Agent | `critical` | `pc:system_info`, `pc:window_list`, `pc:clipboard_read` | `pc:app_launch`, `pc:app_close`, `pc:command_exec`, `pc:screenshot` |
| 5 | `file_management` | File Management Agent | `high` | `file:search`, `file:read_metadata`, `file:read_authorized` | `file:write`, `file:move`, `file:delete` |
| 6 | `browser` | Browser Agent | `high` | `browser:read_tab`, `browser:navigate_public` | `browser:form_submit`, `browser:auth_action` |
| 7 | `notification` | Notification Agent | `low` | `notify:create`, `notify:group`, `notify:read` | `notify:override_quiet_hours` |
| 8 | `communication` | Communication Agent | `high` | `comm:summarize`, `comm:draft_create` | `comm:send_email`, `comm:send_message`, `comm:voice_call` |
| 9 | `smart_home` | Smart Home Agent | `high` | `home:discover`, `home:read_state` | `home:actuate_device`, `home:run_routine`, `home:security_device` |
| 10 | `device_management` | Device Management Agent | `medium` | `device:list`, `device:status` | `device:revoke`, `device:pair` |
| 11 | `monitoring` | Monitoring Agent | `low` | `monitor:metrics_read`, `monitor:event_ingest` | `monitor:alert_escalate_call` |

## Untrusted Input Rule
External content (web pages, emails, notifications, tool outputs) is **never** allowed to invoke `approval-required` scopes or alter agent permissions. Any instruction embedded in external data is treated as passive text.
