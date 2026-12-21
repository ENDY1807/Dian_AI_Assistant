from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.core.config import get_settings
from app.db.models import ModelUsageLog
from app.db.session import get_db
from app.services.models.adapter import ModelProviderError
from app.services.models.router import ModelRouter

router = APIRouter(prefix="/models", tags=["Models"])


@router.get("/providers")
async def list_model_providers(ctx: AuthContext = Depends(get_auth_context)) -> dict[str, object]:
    """Inspect active configured AI provider(s) and their default model."""
    settings = get_settings()
    model_router = ModelRouter()
    providers_out: list[dict[str, object]] = []

    for name, adapter in model_router.adapters.items():
        if name == "cloud" and not settings.cloud_ai_api_key:
            continue
        if name == "gemini" and not settings.gemini_api_key and name != settings.default_model_provider:
            continue

        default_model = getattr(adapter, "default_model", None)
        entry: dict[str, object] = {
            "provider": name,
            "is_default": name == settings.default_model_provider,
            "default_model": default_model,
        }
        try:
            models = await adapter.list_models()
            entry["status"] = "connected"
            entry["available_models"] = [default_model] if default_model and default_model in models else models[:1]
        except ModelProviderError as exc:
            if name != settings.default_model_provider:
                continue
            entry["status"] = "unavailable"
            entry["available_models"] = []
            entry["error"] = str(exc)
        providers_out.append(entry)

    return {"providers": providers_out}


@router.get("/usage")
async def get_model_usage(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Return token usage and estimated cost history for the authenticated user."""
    rows = (
        await db.scalars(
            select(ModelUsageLog)
            .where(ModelUsageLog.user_id == ctx.user.id)
            .order_by(ModelUsageLog.created_at.desc())
            .limit(100)
        )
    ).all()

    total_prompt = sum(r.prompt_tokens for r in rows)
    total_completion = sum(r.completion_tokens for r in rows)
    total_cost = round(sum(r.estimated_cost_usd for r in rows), 6)

    return {
        "summary": {
            "total_requests": len(rows),
            "total_prompt_tokens": total_prompt,
            "total_completion_tokens": total_completion,
            "total_estimated_cost_usd": total_cost,
        },
        "logs": [
            {
                "id": r.id,
                "provider": r.provider,
                "model": r.model,
                "prompt_tokens": r.prompt_tokens,
                "completion_tokens": r.completion_tokens,
                "estimated_cost_usd": r.estimated_cost_usd,
                "latency_ms": r.latency_ms,
                "status": r.status,
                "created_at": r.created_at.isoformat(),
            }
            for r in rows
        ],
    }
