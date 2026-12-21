from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context, require_roles
from app.core.config import get_settings
from app.db.models import Agent, AuditLog, Device
from app.db.session import get_db
from app.schemas.agent import AuditLogOut, EmergencyStopRequest, SystemStatusOut
from app.services.audit import record_audit_event

router = APIRouter(tags=["System & Audit"])


@router.get("/system/status", response_model=SystemStatusOut)
async def get_system_status(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> SystemStatusOut:
    """Return real-time operational status of DIAN AI Core for the current user."""
    settings = get_settings()
    total_agents = await db.scalar(select(func.count(Agent.id))) or 0
    enabled_agents = await db.scalar(
        select(func.count(Agent.id)).where(Agent.is_enabled.is_(True))
    ) or 0
    connected_devices = await db.scalar(
        select(func.count(Device.id)).where(
            Device.user_id == ctx.user.id,
            Device.status == "online",
        )
    ) or 0

    return SystemStatusOut(
        status="emergency_stop" if ctx.user.emergency_stop else "operational",
        app_name=settings.app_name,
        environment=settings.app_env,
        emergency_stop=ctx.user.emergency_stop,
        total_agents=total_agents,
        enabled_agents=enabled_agents,
        connected_devices=connected_devices,
    )


@router.post("/system/emergency-stop", response_model=SystemStatusOut)
async def set_emergency_stop(
    payload: EmergencyStopRequest,
    request: Request,
    ctx: AuthContext = Depends(require_roles("owner", "admin")),
    db: AsyncSession = Depends(get_db),
) -> SystemStatusOut:
    """Activate or clear the global emergency stop kill switch."""
    ctx.user.emergency_stop = payload.active
    await db.commit()
    await db.refresh(ctx.user)

    await record_audit_event(
        db,
        action="system.emergency_stop",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        ip_address=request.client.host if request.client else None,
        details={"active": payload.active, "reason": payload.reason},
    )
    return await get_system_status(ctx=ctx, db=db)


@router.get("/audit-logs", response_model=list[AuditLogOut])
async def list_audit_logs(
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    action: str | None = Query(default=None),
    outcome: str | None = Query(default=None),
    agent_slug: str | None = Query(default=None),
    ctx: AuthContext = Depends(require_roles("owner", "admin")),
    db: AsyncSession = Depends(get_db),
) -> list[AuditLogOut]:
    """Retrieve paginated audit logs for the user's ecosystem."""
    stmt = (
        select(AuditLog)
        .where(AuditLog.user_id == ctx.user.id)
        .order_by(AuditLog.created_at.desc())
        .limit(limit)
        .offset(offset)
    )
    if action:
        stmt = stmt.where(AuditLog.action == action)
    if outcome:
        stmt = stmt.where(AuditLog.outcome == outcome)
    if agent_slug:
        stmt = stmt.where(AuditLog.agent_slug == agent_slug)

    result = await db.scalars(stmt)
    return [AuditLogOut.model_validate(row) for row in result.all()]
