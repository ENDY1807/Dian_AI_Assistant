from typing import Any

from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import AuditLog


async def record_audit_event(
    db: AsyncSession,
    *,
    action: str,
    outcome: str,
    user_id: str | None = None,
    device_id: str | None = None,
    agent_slug: str | None = None,
    resource: str | None = None,
    ip_address: str | None = None,
    details: dict[str, Any] | None = None,
    commit: bool = True,
) -> AuditLog:
    """Persist an append-only audit log entry."""
    entry = AuditLog(
        user_id=user_id,
        device_id=device_id,
        agent_slug=agent_slug,
        action=action,
        resource=resource,
        outcome=outcome,
        ip_address=ip_address,
        details=details or {},
    )
    db.add(entry)
    if commit:
        await db.commit()
    return entry
