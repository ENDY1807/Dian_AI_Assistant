from typing import Any

import httpx
from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.core.config import get_settings
from app.db.models import SmartHomeDevice
from app.db.session import get_db
from app.services.audit import record_audit_event

router = APIRouter(prefix="/smart-home", tags=["Smart Home"])

HAZARDOUS_DOMAINS = {"lock", "alarm_control_panel", "cover", "valve"}


class SmartHomeActionRequest(BaseModel):
    entity_id: str = Field(min_length=3, max_length=128)
    service: str = Field(min_length=2, max_length=64)
    data: dict[str, Any] = Field(default_factory=dict)
    confirmed: bool = False


@router.get("/devices")
async def list_smart_home_devices(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    rows = (
        await db.scalars(
            select(SmartHomeDevice)
            .where(SmartHomeDevice.user_id == ctx.user.id)
            .order_by(SmartHomeDevice.friendly_name.asc())
        )
    ).all()
    return [
        {
            "id": d.id,
            "ha_entity_id": d.ha_entity_id,
            "domain": d.domain,
            "friendly_name": d.friendly_name,
            "state": d.state,
            "attributes": d.attributes_json,
            "updated_at": d.updated_at.isoformat(),
        }
        for d in rows
    ]


@router.post("/sync")
async def sync_home_assistant(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Discover and synchronize entities from Home Assistant REST API."""
    settings = get_settings()
    if not settings.home_assistant_url or not settings.home_assistant_token:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={
                "code": "HOME_ASSISTANT_NOT_CONFIGURED",
                "message": "HOME_ASSISTANT_URL and HOME_ASSISTANT_TOKEN must be configured.",
            },
        )

    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.get(
                f"{settings.home_assistant_url.rstrip('/')}/api/states",
                headers={"Authorization": f"Bearer {settings.home_assistant_token}"},
            )
            resp.raise_for_status()
            states = resp.json()
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail={"code": "HOME_ASSISTANT_UNREACHABLE", "message": str(exc)},
        ) from exc

    synced = 0
    for item in states:
        entity_id = item.get("entity_id", "")
        if "." not in entity_id:
            continue
        domain = entity_id.split(".", 1)[0]
        attrs = item.get("attributes", {})
        friendly = attrs.get("friendly_name", entity_id)
        existing = await db.scalar(
            select(SmartHomeDevice).where(
                SmartHomeDevice.user_id == ctx.user.id,
                SmartHomeDevice.ha_entity_id == entity_id,
            )
        )
        if existing is None:
            db.add(
                SmartHomeDevice(
                    user_id=ctx.user.id,
                    ha_entity_id=entity_id,
                    domain=domain,
                    friendly_name=friendly,
                    state=str(item.get("state", "unknown")),
                    attributes_json=attrs,
                )
            )
        else:
            existing.state = str(item.get("state", "unknown"))
            existing.attributes_json = attrs
        synced += 1

    await db.commit()
    return {"synced_entities": synced}


@router.post("/actuate")
async def actuate_smart_home_device(
    payload: SmartHomeActionRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Execute a safety-checked Home Assistant service call."""
    if ctx.user.emergency_stop:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail={"code": "EMERGENCY_STOP_ACTIVE", "message": "Smart home actuation paused."},
        )

    domain = payload.entity_id.split(".", 1)[0] if "." in payload.entity_id else "homeassistant"
    if domain in HAZARDOUS_DOMAINS and not payload.confirmed:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail={
                "code": "CONFIRMATION_REQUIRED",
                "message": f"Actuating '{domain}' requires explicit user confirmation.",
            },
        )

    settings = get_settings()
    if not settings.home_assistant_url or not settings.home_assistant_token:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={
                "code": "HOME_ASSISTANT_NOT_CONFIGURED",
                "message": "Home Assistant URL/token not configured.",
            },
        )

    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.post(
                f"{settings.home_assistant_url.rstrip('/')}/api/services/{domain}/{payload.service}",
                headers={"Authorization": f"Bearer {settings.home_assistant_token}"},
                json={"entity_id": payload.entity_id, **payload.data},
            )
            resp.raise_for_status()
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail={"code": "HOME_ASSISTANT_ERROR", "message": str(exc)},
        ) from exc

    await record_audit_event(
        db,
        action="smart_home.actuate",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="smart_home",
        resource=payload.entity_id,
        details={"service": payload.service},
    )
    return {"entity_id": payload.entity_id, "service": payload.service, "status": "executed"}
