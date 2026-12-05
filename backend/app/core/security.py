import secrets
from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.config import Settings, get_settings
from app.db.database import BackendDatabase, get_db

bearer_scheme = HTTPBearer(auto_error=False)


def verify_api_token(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    settings: Settings = Depends(get_settings),
    db: BackendDatabase = Depends(get_db),
) -> str:
    """Verify Bearer token when DIAN_API_TOKEN is configured."""
    expected = settings.dian_api_token.strip()
    if not expected:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="DIAN_API_TOKEN is not configured on backend.",
        )

    if credentials is None or not secrets.compare_digest(
        credentials.credentials, expected
    ):
        client_ip = request.client.host if request.client else "unknown"
        db.add_audit_log(
            action="auth.failed",
            target=str(request.url.path),
            result="DENIED",
            ip_address=client_ip,
        )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or missing Bearer token.",
        )
    return "authenticated"
