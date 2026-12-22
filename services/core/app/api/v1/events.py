from datetime import datetime, timezone
from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.db.base import utc_now
from app.db.models import CallLog, EventRecord, Notification
from app.db.session import get_db

router = APIRouter(tags=["Events & Notifications"])

PriorityLevel = Literal["low", "normal", "high", "urgent"]
NotificationCategory = Literal["informational", "reminder", "important", "urgent"]


def is_in_quiet_hours(hour_utc: int, start: int, end: int) -> bool:
    if start == end:
        return False
    if start < end:
        return start <= hour_utc < end
    return hour_utc >= start or hour_utc < end


class EventIngestRequest(BaseModel):
    source: str = Field(min_length=1, max_length=64)
    event_type: str = Field(min_length=1, max_length=64)
    priority: PriorityLevel = "normal"
    relevance_score: float = Field(default=0.5, ge=0.0, le=1.0)
    payload: dict[str, Any] = Field(default_factory=dict)


class NotificationCreateRequest(BaseModel):
    category: NotificationCategory = "informational"
    title: str = Field(min_length=1, max_length=200)
    body: str = Field(min_length=1, max_length=2000)
    dedup_key: str | None = Field(default=None, max_length=128)


@router.post("/events", status_code=status.HTTP_201_CREATED)
async def ingest_event(
    payload: EventIngestRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    event = EventRecord(
        user_id=ctx.user.id,
        source=payload.source,
        event_type=payload.event_type,
        priority=payload.priority,
        relevance_score=payload.relevance_score,
        payload=payload.payload,
        processed_at=utc_now(),
    )
    db.add(event)
    await db.commit()
    await db.refresh(event)
    return {
        "id": event.id,
        "source": event.source,
        "event_type": event.event_type,
        "priority": event.priority,
        "relevance_score": event.relevance_score,
        "created_at": event.created_at.isoformat(),
    }


@router.get("/events")
async def list_events(
    limit: int = Query(default=50, ge=1, le=200),
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    rows = (
        await db.scalars(
            select(EventRecord)
            .where(EventRecord.user_id == ctx.user.id)
            .order_by(EventRecord.created_at.desc())
            .limit(limit)
        )
    ).all()
    return [
        {
            "id": e.id,
            "source": e.source,
            "event_type": e.event_type,
            "priority": e.priority,
            "relevance_score": e.relevance_score,
            "payload": e.payload,
            "created_at": e.created_at.isoformat(),
        }
        for e in rows
    ]


@router.post("/notifications", status_code=status.HTTP_201_CREATED)
async def create_notification(
    payload: NotificationCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Create a proactive notification with deduplication and quiet-hours enforcement."""
    if payload.dedup_key:
        existing = await db.scalar(
            select(Notification).where(
                Notification.user_id == ctx.user.id,
                Notification.dedup_key == payload.dedup_key,
                Notification.acknowledged_at.is_(None),
            )
        )
        if existing is not None:
            return {
                "id": existing.id,
                "category": existing.category,
                "title": existing.title,
                "delivery_status": "deduplicated",
            }

    now_hour = datetime.now(timezone.utc).hour
    in_quiet = is_in_quiet_hours(now_hour, ctx.user.quiet_hours_start, ctx.user.quiet_hours_end)
    delivery_status = "suppressed_quiet_hours" if (in_quiet and payload.category != "urgent") else "delivered"

    notif = Notification(
        user_id=ctx.user.id,
        category=payload.category,
        dedup_key=payload.dedup_key,
        title=payload.title,
        body=payload.body,
        delivery_status=delivery_status,
    )
    db.add(notif)

    # Automatically trigger an incoming AI call for urgent/important events (unless in quiet hours)
    auto_call_id: str | None = None
    if payload.category == "urgent" or (payload.category == "important" and not in_quiet):
        call = CallLog(
            user_id=ctx.user.id,
            provider="in_app_voip",
            to_number_masked="companion_app",
            status="ringing",
            transcript_summary=f"{payload.title}: {payload.body}",
        )
        db.add(call)
        await db.flush()
        auto_call_id = call.id

    await db.commit()
    await db.refresh(notif)
    return {
        "id": notif.id,
        "category": notif.category,
        "title": notif.title,
        "body": notif.body,
        "delivery_status": notif.delivery_status,
        "auto_call_id": auto_call_id,
        "created_at": notif.created_at.isoformat(),
    }


@router.get("/notifications")
async def list_notifications(
    unacknowledged_only: bool = Query(default=False),
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    stmt = (
        select(Notification)
        .where(Notification.user_id == ctx.user.id)
        .order_by(Notification.created_at.desc())
        .limit(100)
    )
    if unacknowledged_only:
        stmt = stmt.where(Notification.acknowledged_at.is_(None))
    rows = (await db.scalars(stmt)).all()
    return [
        {
            "id": n.id,
            "category": n.category,
            "title": n.title,
            "body": n.body,
            "delivery_status": n.delivery_status,
            "acknowledged_at": n.acknowledged_at.isoformat() if n.acknowledged_at else None,
            "created_at": n.created_at.isoformat(),
        }
        for n in rows
    ]


@router.post("/notifications/{notification_id}/ack")
async def acknowledge_notification(
    notification_id: str,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, str]:
    notif = await db.scalar(
        select(Notification).where(
            Notification.id == notification_id, Notification.user_id == ctx.user.id
        )
    )
    if notif is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "NOTIFICATION_NOT_FOUND", "message": "Notification not found."},
        )
    notif.acknowledged_at = utc_now()
    await db.commit()
    return {"id": notif.id, "status": "acknowledged"}
