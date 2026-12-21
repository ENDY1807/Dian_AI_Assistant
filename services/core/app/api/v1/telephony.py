from datetime import datetime, timezone
from typing import Literal

import httpx
from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.api.v1.events import is_in_quiet_hours
from app.core.config import get_settings
from app.db.models import CallLog, Notification
from app.db.session import get_db
from app.services.audit import record_audit_event

router = APIRouter(prefix="/calls", tags=["Voice Calls"])


class OutboundCallRequest(BaseModel):
    message: str = Field(min_length=5, max_length=1000)
    event_id: str | None = None
    override_quiet_hours: bool = False


class CallRespondRequest(BaseModel):
    action: Literal["answer", "decline", "end"]


def _mask_phone(number: str) -> str:
    return f"***{number[-4:]}" if len(number) >= 4 else "****"


@router.post("/outbound", status_code=status.HTTP_201_CREATED)
async def initiate_outbound_call(
    payload: OutboundCallRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Ring the user's DIAN AI app (In-App Call) or trigger SIP webhook for urgent info."""
    if ctx.user.emergency_stop:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail={"code": "EMERGENCY_STOP_ACTIVE", "message": "Calling blocked by emergency stop."},
        )

    settings = get_settings()
    if settings.telephony_provider == "disabled":
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={"code": "VOICE_CALL_DISABLED", "message": "Voice calling is disabled."},
        )

    now_hour = datetime.now(timezone.utc).hour
    if not payload.override_quiet_hours and is_in_quiet_hours(
        now_hour, ctx.user.quiet_hours_start, ctx.user.quiet_hours_end
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail={"code": "QUIET_HOURS_ACTIVE", "message": "Outbound calls suppressed during quiet hours."},
        )

    target_label = (
        _mask_phone(settings.telephony_verified_user_number)
        if settings.telephony_verified_user_number
        else "companion_app"
    )

    if settings.telephony_provider == "sip_webhook":
        if not settings.sip_webhook_url:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail={"code": "SIP_WEBHOOK_MISSING", "message": "SIP_WEBHOOK_URL is not configured."},
            )
        headers = {"Content-Type": "application/json"}
        if settings.sip_webhook_token:
            headers["Authorization"] = f"Bearer {settings.sip_webhook_token}"
        try:
            async with httpx.AsyncClient(timeout=15.0) as client:
                resp = await client.post(
                    settings.sip_webhook_url,
                    headers=headers,
                    json={
                        "to": settings.telephony_verified_user_number,
                        "message": payload.message,
                        "event_id": payload.event_id,
                    },
                )
                resp.raise_for_status()
        except Exception as exc:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail={"code": "SIP_WEBHOOK_ERROR", "message": str(exc)},
            ) from exc
    else:
        db.add(
            Notification(
                user_id=ctx.user.id,
                category="urgent",
                title="DIAN AI Incoming Call",
                body=payload.message,
                delivery_status="delivered",
            )
        )

    log = CallLog(
        user_id=ctx.user.id,
        event_id=payload.event_id,
        provider=settings.telephony_provider,
        to_number_masked=target_label,
        status="ringing",
        transcript_summary=payload.message,
    )
    db.add(log)
    await db.commit()
    await db.refresh(log)

    await record_audit_event(
        db,
        action="call.outbound",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="communication",
        resource=log.id,
    )
    return {
        "id": log.id,
        "provider": log.provider,
        "to_number_masked": log.to_number_masked,
        "status": log.status,
        "message": log.transcript_summary,
    }


@router.get("/incoming")
async def get_incoming_call(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object] | None:
    """Return the latest active ringing or answered in-app AI call, if any."""
    call = await db.scalar(
        select(CallLog)
        .where(CallLog.user_id == ctx.user.id, CallLog.status.in_(["ringing", "answered"]))
        .order_by(CallLog.created_at.desc())
    )
    if call is None:
        return None
    return {
        "id": call.id,
        "provider": call.provider,
        "status": call.status,
        "message": call.transcript_summary,
        "created_at": call.created_at.isoformat(),
    }


@router.post("/{call_id}/respond")
async def respond_to_call(
    call_id: str,
    payload: CallRespondRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Answer, decline, or end an incoming DIAN AI call."""
    call = await db.scalar(
        select(CallLog).where(CallLog.id == call_id, CallLog.user_id == ctx.user.id)
    )
    if call is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "CALL_NOT_FOUND", "message": "Call not found."},
        )

    status_map = {"answer": "answered", "decline": "declined", "end": "completed"}
    call.status = status_map[payload.action]
    await db.commit()
    await db.refresh(call)

    await record_audit_event(
        db,
        action=f"call.{payload.action}",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="communication",
        resource=call.id,
    )
    return {
        "id": call.id,
        "status": call.status,
        "message": call.transcript_summary,
    }


@router.get("")
async def list_call_logs(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    rows = (
        await db.scalars(
            select(CallLog)
            .where(CallLog.user_id == ctx.user.id)
            .order_by(CallLog.created_at.desc())
        )
    ).all()
    return [
        {
            "id": c.id,
            "provider": c.provider,
            "to_number_masked": c.to_number_masked,
            "status": c.status,
            "transcript_summary": c.transcript_summary,
            "duration_sec": c.duration_sec,
            "created_at": c.created_at.isoformat(),
        }
        for c in rows
    ]
