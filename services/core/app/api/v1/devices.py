from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.core.security import hash_sha256
from app.db.base import utc_now
from app.db.models import Device, RefreshToken
from app.db.session import get_db
from app.schemas.auth import DeviceOut, DeviceRegistrationInput
from app.services.audit import record_audit_event

router = APIRouter(prefix="/devices", tags=["Devices"])


@router.get("", response_model=list[DeviceOut])
async def list_devices(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[DeviceOut]:
    """List all devices registered to the authenticated user."""
    result = await db.scalars(
        select(Device).where(Device.user_id == ctx.user.id).order_by(Device.created_at.desc())
    )
    return [DeviceOut.model_validate(d) for d in result.all()]


@router.post("/register", response_model=DeviceOut, status_code=status.HTTP_201_CREATED)
async def register_device(
    payload: DeviceRegistrationInput,
    request: Request,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> DeviceOut:
    """Register a new companion device under the authenticated user."""
    fp_hash = hash_sha256(payload.fingerprint)
    existing = await db.scalar(
        select(Device).where(Device.user_id == ctx.user.id, Device.fingerprint_hash == fp_hash)
    )
    if existing is not None:
        if existing.status == "revoked":
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail={"code": "DEVICE_REVOKED", "message": "Revoked device cannot re-register."},
            )
        existing.name = payload.name
        existing.status = "online"
        existing.last_seen_at = utc_now()
        await db.commit()
        await db.refresh(existing)
        return DeviceOut.model_validate(existing)

    device = Device(
        user_id=ctx.user.id,
        name=payload.name,
        device_type=payload.device_type,
        platform=payload.platform,
        fingerprint_hash=fp_hash,
        status="online",
        trust_level="standard",
        last_seen_at=utc_now(),
    )
    db.add(device)
    await db.commit()
    await db.refresh(device)

    await record_audit_event(
        db,
        action="device.register",
        outcome="success",
        user_id=ctx.user.id,
        device_id=device.id,
        ip_address=request.client.host if request.client else None,
        details={"device_type": device.device_type, "platform": device.platform},
    )
    return DeviceOut.model_validate(device)


@router.post("/{device_id}/heartbeat", response_model=DeviceOut)
async def device_heartbeat(
    device_id: str,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> DeviceOut:
    """Update device heartbeat and online status."""
    device = await db.scalar(
        select(Device).where(Device.id == device_id, Device.user_id == ctx.user.id)
    )
    if device is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "DEVICE_NOT_FOUND", "message": "Device not found."},
        )
    if device.status == "revoked":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail={"code": "DEVICE_REVOKED", "message": "Device has been revoked."},
        )

    device.status = "online"
    device.last_seen_at = utc_now()
    await db.commit()
    await db.refresh(device)
    return DeviceOut.model_validate(device)


@router.post("/{device_id}/revoke", response_model=DeviceOut)
async def revoke_device(
    device_id: str,
    request: Request,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> DeviceOut:
    """Revoke a device and invalidate all of its refresh tokens."""
    device = await db.scalar(
        select(Device).where(Device.id == device_id, Device.user_id == ctx.user.id)
    )
    if device is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "DEVICE_NOT_FOUND", "message": "Device not found."},
        )

    now = utc_now()
    device.status = "revoked"
    await db.execute(
        update(RefreshToken)
        .where(RefreshToken.device_id == device.id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=now)
    )
    await db.commit()
    await db.refresh(device)

    await record_audit_event(
        db,
        action="device.revoke",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        resource=device.id,
        ip_address=request.client.host if request.client else None,
    )
    return DeviceOut.model_validate(device)
