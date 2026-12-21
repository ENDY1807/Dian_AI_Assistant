from dataclasses import dataclass

import jwt
from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import get_settings
from app.core.security import decode_access_token, hash_password, hash_sha256
from app.db.base import utc_now
from app.db.models import Device, User
from app.db.session import get_db

bearer_scheme = HTTPBearer(auto_error=False)


@dataclass
class AuthContext:
    user: User
    device: Device
    scopes: list[str]


async def _get_or_create_local_owner(db: AsyncSession) -> tuple[User, Device]:
    """Return the default local owner and desktop device when auth_required=False."""
    user = await db.scalar(select(User).order_by(User.created_at.asc()))
    if user is None:
        user = User(
            email="owner@dian.ai",
            username="dian_owner",
            hashed_password=hash_password("local-owner-mode"),
            role="owner",
            is_active=True,
        )
        db.add(user)
        await db.flush()

    device = await db.scalar(
        select(Device).where(Device.user_id == user.id, Device.status != "revoked").order_by(Device.created_at.asc())
    )
    if device is None:
        device = Device(
            user_id=user.id,
            name="DIAN-Local",
            device_type="desktop",
            platform="windows_11",
            fingerprint_hash=hash_sha256("dian-local-default"),
            status="online",
            trust_level="trusted",
            last_seen_at=utc_now(),
        )
        db.add(device)
    await db.commit()
    await db.refresh(user)
    await db.refresh(device)
    return user, device


async def get_auth_context(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: AsyncSession = Depends(get_db),
) -> AuthContext:
    """Validate Bearer JWT when present, or use local owner context if auth_required=False."""
    settings = get_settings()
    if credentials is None:
        if not settings.auth_required:
            user, device = await _get_or_create_local_owner(db)
            request.state.user_id = user.id
            request.state.device_id = device.id
            return AuthContext(user=user, device=device, scopes=["core:access"])
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_MISSING_TOKEN", "message": "Authentication required."},
        )

    if credentials.scheme.lower() != "bearer":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_MISSING_TOKEN", "message": "Authentication required."},
        )

    try:
        payload = decode_access_token(credentials.credentials)
    except jwt.ExpiredSignatureError as exc:
        if not settings.auth_required:
            user, device = await _get_or_create_local_owner(db)
            request.state.user_id = user.id
            request.state.device_id = device.id
            return AuthContext(user=user, device=device, scopes=["core:access"])
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_TOKEN_EXPIRED", "message": "Access token expired."},
        ) from exc
    except jwt.InvalidTokenError as exc:
        if not settings.auth_required:
            user, device = await _get_or_create_local_owner(db)
            request.state.user_id = user.id
            request.state.device_id = device.id
            return AuthContext(user=user, device=device, scopes=["core:access"])
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_INVALID_TOKEN", "message": "Invalid access token."},
        ) from exc

    user = await db.scalar(select(User).where(User.id == payload["sub"]))
    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_USER_INACTIVE", "message": "User account is inactive or missing."},
        )

    device = await db.scalar(
        select(Device).where(Device.id == payload["dev"], Device.user_id == user.id)
    )
    if device is None or device.status == "revoked":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_DEVICE_REVOKED", "message": "Device is revoked or unrecognized."},
        )

    request.state.user_id = user.id
    request.state.device_id = device.id
    return AuthContext(user=user, device=device, scopes=list(payload.get("scopes", [])))


def require_roles(*allowed_roles: str):
    """Dependency factory enforcing RBAC user roles."""

    async def _checker(ctx: AuthContext = Depends(get_auth_context)) -> AuthContext:
        if ctx.user.role not in allowed_roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail={
                    "code": "AUTH_FORBIDDEN",
                    "message": f"Role '{ctx.user.role}' lacks permission for this action.",
                },
            )
        return ctx

    return _checker
