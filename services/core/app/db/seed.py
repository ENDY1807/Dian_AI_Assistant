from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import Agent

DEFAULT_AGENTS: list[dict[str, object]] = [
    {
        "slug": "personal_assistant",
        "name": "Personal Assistant Agent",
        "description": "Primary conversational reasoning, context management, and user assistance.",
        "risk_tier": "low",
        "allowed_scopes": ["chat:respond", "memory:read", "context:manage"],
        "requires_approval_scopes": ["memory:delete_bulk"],
    },
    {
        "slug": "research",
        "name": "Research Agent",
        "description": "Multi-source web research, fact verification, and structured report synthesis.",
        "risk_tier": "low",
        "allowed_scopes": ["web:search", "web:fetch_public", "report:create"],
        "requires_approval_scopes": ["web:authenticated_fetch"],
    },
    {
        "slug": "productivity",
        "name": "Productivity Agent",
        "description": "Task management, scheduling, reminders, and workflow tracking.",
        "risk_tier": "medium",
        "allowed_scopes": ["task:read", "task:create", "task:update", "reminder:set"],
        "requires_approval_scopes": ["task:delete_all"],
    },
    {
        "slug": "pc_control",
        "name": "PC Control Agent",
        "description": "Permission-gated Windows 11 desktop control, system info, and workflows.",
        "risk_tier": "critical",
        "allowed_scopes": ["pc:system_info", "pc:window_list", "pc:clipboard_read"],
        "requires_approval_scopes": ["pc:app_launch", "pc:app_close", "pc:command_exec", "pc:screenshot"],
    },
    {
        "slug": "file_management",
        "name": "File Management Agent",
        "description": "Authorized file search, metadata inspection, and controlled file operations.",
        "risk_tier": "high",
        "allowed_scopes": ["file:search", "file:read_metadata", "file:read_authorized"],
        "requires_approval_scopes": ["file:write", "file:move", "file:delete"],
    },
    {
        "slug": "browser",
        "name": "Browser Agent",
        "description": "Controlled web navigation and authenticated browser workflow automation.",
        "risk_tier": "high",
        "allowed_scopes": ["browser:read_tab", "browser:navigate_public"],
        "requires_approval_scopes": ["browser:form_submit", "browser:auth_action"],
    },
    {
        "slug": "notification",
        "name": "Notification Agent",
        "description": "Priority classification, deduplication, quiet hours, and escalation.",
        "risk_tier": "low",
        "allowed_scopes": ["notify:create", "notify:group", "notify:read"],
        "requires_approval_scopes": ["notify:override_quiet_hours"],
    },
    {
        "slug": "communication",
        "name": "Communication Agent",
        "description": "Email, calendar, messaging summarization, drafting, and approved outreach.",
        "risk_tier": "high",
        "allowed_scopes": ["comm:summarize", "comm:draft_create"],
        "requires_approval_scopes": ["comm:send_email", "comm:send_message", "comm:voice_call"],
    },
    {
        "slug": "smart_home",
        "name": "Smart Home Agent",
        "description": "Home Assistant device discovery, state sync, and safety-checked automations.",
        "risk_tier": "high",
        "allowed_scopes": ["home:discover", "home:read_state"],
        "requires_approval_scopes": ["home:actuate_device", "home:run_routine", "home:security_device"],
    },
    {
        "slug": "device_management",
        "name": "Device Management Agent",
        "description": "Connected device registration, heartbeat monitoring, and trust lifecycle.",
        "risk_tier": "medium",
        "allowed_scopes": ["device:list", "device:status"],
        "requires_approval_scopes": ["device:revoke", "device:pair"],
    },
    {
        "slug": "monitoring",
        "name": "Monitoring Agent",
        "description": "System health telemetry, event ingestion, and anomaly escalation.",
        "risk_tier": "low",
        "allowed_scopes": ["monitor:metrics_read", "monitor:event_ingest"],
        "requires_approval_scopes": ["monitor:alert_escalate_call"],
    },
]


async def seed_default_agents(session: AsyncSession) -> None:
    """Idempotently insert all 11 specialized DIAN AI agents."""
    existing_slugs = set((await session.execute(select(Agent.slug))).scalars().all())
    for spec in DEFAULT_AGENTS:
        if spec["slug"] not in existing_slugs:
            session.add(Agent(**spec))
    await session.commit()
