import asyncio
from contextlib import asynccontextmanager, suppress
from uuid import uuid4

from fastapi import FastAPI, HTTPException, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.v1.router import api_v1_router
from app.core.config import get_settings
from app.core.logging import configure_logging
from app.core.rate_limit import SlidingWindowRateLimiter
from app.db.base import Base
from app.db.seed import seed_default_agents
from app.db.session import AsyncSessionLocal, engine
from app.services.supabase_relay import supabase_relay_loop


def create_app() -> FastAPI:
    settings = get_settings()
    configure_logging("DEBUG" if settings.debug else "INFO")
    rate_limiter = SlidingWindowRateLimiter(
        max_requests=settings.rate_limit_requests_per_minute,
        window_seconds=60,
    )

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        async with engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
        async with AsyncSessionLocal() as session:
            await seed_default_agents(session)
        relay_task = (
            asyncio.create_task(supabase_relay_loop())
            if settings.app_env != "test"
            else None
        )
        try:
            yield
        finally:
            if relay_task is not None:
                relay_task.cancel()
                with suppress(asyncio.CancelledError):
                    await relay_task

    app = FastAPI(
        title=settings.app_name,
        version="0.2.0",
        description="DIAN AI — Autonomous Personal AI Assistant Core Orchestrator",
        lifespan=lifespan,
    )
    app.state.rate_limiter = rate_limiter

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "X-Request-ID"],
    )

    @app.middleware("http")
    async def request_context_and_rate_limit(request: Request, call_next):
        request_id = request.headers.get("X-Request-ID") or f"req_{uuid4().hex[:12]}"
        request.state.request_id = request_id

        # Skip rate limit on health probes
        if not request.url.path.endswith(("/health/live", "/health/ready")):
            client_key = request.client.host if request.client else "unknown"
            allowed, remaining = app.state.rate_limiter.allow(client_key)
            if not allowed:
                return JSONResponse(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    content={
                        "error": {
                            "code": "RATE_LIMIT_EXCEEDED",
                            "message": "Too many requests. Please slow down.",
                            "request_id": request_id,
                        }
                    },
                    headers={"X-Request-ID": request_id, "X-RateLimit-Remaining": "0"},
                )
        else:
            remaining = settings.rate_limit_requests_per_minute

        response = await call_next(request)
        response.headers["X-Request-ID"] = request_id
        response.headers["X-RateLimit-Remaining"] = str(remaining)
        return response

    @app.exception_handler(HTTPException)
    async def http_exception_handler(request: Request, exc: HTTPException):
        request_id = getattr(request.state, "request_id", None)
        if isinstance(exc.detail, dict) and "code" in exc.detail:
            payload = {
                "error": {
                    "code": exc.detail["code"],
                    "message": exc.detail.get("message", "Request failed."),
                    "request_id": request_id,
                }
            }
        else:
            payload = {
                "error": {
                    "code": f"HTTP_{exc.status_code}",
                    "message": str(exc.detail),
                    "request_id": request_id,
                }
            }
        return JSONResponse(status_code=exc.status_code, content=payload)

    app.include_router(api_v1_router, prefix=settings.api_v1_prefix)
    return app


app = create_app()
