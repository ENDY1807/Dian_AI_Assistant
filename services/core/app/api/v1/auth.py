from datetime import datetime, timedelta, timezone
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Request, status
from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.core.config import get_settings
from app.core.security import (
    create_access_token,
    generate_refresh_token,
    hash_password,
    hash_sha256,
    verify_password,
)
from app.db.base import utc_now
from app.db.models import Device, RefreshToken, User
from app.db.session import get_db
from app.schemas.auth import (
    AuthResponse,
    DeviceOut,
    LoginRequest,
    RefreshRequest,
    RegisterRequest,
    TokenPair,
    UserOut,
)
from app.services.audit import record_audit_event

router = APIRouter(prefix="/auth", tags=["Authentication"])


def _client_ip(request: Request) -> str | None:
    return request.client.host if request.client else None


async def _issue_token_pair(
    db: AsyncSession, *, user: User, device: Device, token_family: str | None = None
) -> TokenPair:
    settings = get_settings()
    access_token, expires_in = create_access_token(
        user_id=user.id,
        device_id=device.id,
        role=user.role,
        scopes=["core:access"],
    )
    raw_refresh = generate_refresh_token()
    family = token_family or str(uuid4())
    refresh_record = RefreshToken(
        user_id=user.id,
        device_id=device.id,
        token_family=family,
        token_hash=hash_sha256(raw_refresh),
        expires_at=utc_now() + timedelta(days=settings.refresh_token_expire_days),
    )
    db.add(refresh_record)
    await db.commit()
    return TokenPair(
        access_token=access_token,
        refresh_token=raw_refresh,
        expires_in=expires_in,
    )


@router.post("/register", response_model=AuthResponse, status_code=status.HTTP_201_CREATED)
async def register(
    payload: RegisterRequest,
    request: Request,
    db: AsyncSession = Depends(get_db),
) -> AuthResponse:
    """Register a new user account and initial device."""
    normalized_email = payload.email.lower()
    existing_email = await db.scalar(select(User).where(User.email == normalized_email))
    if existing_email is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail={"code": "AUTH_EMAIL_EXISTS", "message": "Email is already registered."},
        )

    existing_username = await db.scalar(select(User).where(User.username == payload.username))
    if existing_username is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail={"code": "AUTH_USERNAME_EXISTS", "message": "Username is already taken."},
        )

    user = User(
        email=normalized_email,
        username=payload.username,
        hashed_password=hash_password(payload.password),
        role="owner",
    )
    db.add(user)
    await db.flush()

    device = Device(
        user_id=user.id,
        name=payload.device.name,
        device_type=payload.device.device_type,
        platform=payload.device.platform,
        fingerprint_hash=hash_sha256(payload.device.fingerprint),
        status="online",
        trust_level="trusted",
        last_seen_at=utc_now(),
    )
    db.add(device)
    await db.flush()

    tokens = await _issue_token_pair(db, user=user, device=device)
    await record_audit_event(
        db,
        action="auth.register",
        outcome="success",
        user_id=user.id,
        device_id=device.id,
        ip_address=_client_ip(request),
        details={"device_type": device.device_type, "platform": device.platform},
    )
    return AuthResponse(
        user=UserOut.model_validate(user),
        device=DeviceOut.model_validate(device),
        tokens=tokens,
    )


@router.post("/login", response_model=AuthResponse)
async def login(
    payload: LoginRequest,
    request: Request,
    db: AsyncSession = Depends(get_db),
) -> AuthResponse:
    """Authenticate user credentials and bind session to the presenting device."""
    normalized_email = payload.email.lower()
    user = await db.scalar(select(User).where(User.email == normalized_email))
    if user is None or not verify_password(payload.password, user.hashed_password):
        await record_audit_event(
            db,
            action="auth.login",
            outcome="denied",
            user_id=user.id if user else None,
            ip_address=_client_ip(request),
            details={"email": normalized_email},
        )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_INVALID_CREDENTIALS", "message": "Invalid email or password."},
        )

    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail={"code": "AUTH_USER_INACTIVE", "message": "Account is disabled."},
        )

    fp_hash = hash_sha256(payload.device.fingerprint)
    device = await db.scalar(
        select(Device).where(Device.user_id == user.id, Device.fingerprint_hash == fp_hash)
    )
    if device is None:
        device = Device(
            user_id=user.id,
            name=payload.device.name,
            device_type=payload.device.device_type,
            platform=payload.device.platform,
            fingerprint_hash=fp_hash,
            status="online",
            trust_level="standard",
            last_seen_at=utc_now(),
        )
        db.add(device)
        await db.flush()
    else:
        if device.status == "revoked":
            await record_audit_event(
                db,
                action="auth.login",
                outcome="denied",
                user_id=user.id,
                device_id=device.id,
                ip_address=_client_ip(request),
                details={"reason": "device_revoked"},
            )
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail={"code": "AUTH_DEVICE_REVOKED", "message": "This device has been revoked."},
            )
        device.status = "online"
        device.last_seen_at = utc_now()

    tokens = await _issue_token_pair(db, user=user, device=device)
    await record_audit_event(
        db,
        action="auth.login",
        outcome="success",
        user_id=user.id,
        device_id=device.id,
        ip_address=_client_ip(request),
    )
    return AuthResponse(
        user=UserOut.model_validate(user),
        device=DeviceOut.model_validate(device),
        tokens=tokens,
    )


@router.post("/refresh", response_model=TokenPair)
async def refresh_tokens(
    payload: RefreshRequest,
    request: Request,
    db: AsyncSession = Depends(get_db),
) -> TokenPair:
    """Rotate refresh token; revoke entire token family on reuse detection."""
    token_hash = hash_sha256(payload.refresh_token)
    existing = await db.scalar(select(RefreshToken).where(RefreshToken.token_hash == token_hash))
    if existing is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_INVALID_REFRESH", "message": "Invalid refresh token."},
        )

    now = utc_now()
    if existing.revoked_at is not None:
        # Reuse detected: revoke all tokens in this family
        await db.execute(
            update(RefreshToken)
            .where(
                RefreshToken.token_family == existing.token_family,
                RefreshToken.revoked_at.is_(None),
            )
            .values(revoked_at=now)
        )
        await db.commit()
        await record_audit_event(
            db,
            action="auth.refresh_reuse_detected",
            outcome="denied",
            user_id=existing.user_id,
            device_id=existing.device_id,
            ip_address=_client_ip(request),
            details={"token_family": existing.token_family},
        )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={
                "code": "AUTH_REFRESH_REUSED",
                "message": "Refresh token reuse detected. Session family revoked.",
            },
        )

    expires_at = existing.expires_at
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)
    if expires_at <= now:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_REFRESH_EXPIRED", "message": "Refresh token expired."},
        )

    user = await db.scalar(select(User).where(User.id == existing.user_id))
    device = await db.scalar(select(Device).where(Device.id == existing.device_id))
    if user is None or not user.is_active or device is None or device.status == "revoked":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"code": "AUTH_SESSION_INVALID", "message": "User or device is no longer active."},
        )

    existing.revoked_at = now
    device.last_seen_at = now
    tokens = await _issue_token_pair(
        db, user=user, device=device, token_family=existing.token_family
    )
    await record_audit_event(
        db,
        action="auth.refresh",
        outcome="success",
        user_id=user.id,
        device_id=device.id,
        ip_address=_client_ip(request),
    )
    return tokens


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
async def logout(
    request: Request,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> None:
    """Revoke all active refresh tokens for the current device."""
    now = utc_now()
    await db.execute(
        update(RefreshToken)
        .where(
            RefreshToken.user_id == ctx.user.id,
            RefreshToken.device_id == ctx.device.id,
            RefreshToken.revoked_at.is_(None),
        )
        .values(revoked_at=now)
    )
    ctx.device.status = "offline"
    await db.commit()
    await record_audit_event(
        db,
        action="auth.logout",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        ip_address=_client_ip(request),
    )


@router.get("/me")
async def get_me(ctx: AuthContext = Depends(get_auth_context)) -> dict[str, object]:
    """Return current authenticated user and active device."""
    return {
        "user": UserOut.model_validate(ctx.user),
        "device": DeviceOut.model_validate(ctx.device),
    }
