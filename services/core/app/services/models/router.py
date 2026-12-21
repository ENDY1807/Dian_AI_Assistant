import time
from collections.abc import AsyncIterator
from typing import Any

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import get_settings
from app.db.models import ModelUsageLog
from app.services.models.adapter import (
    ChatMessage,
    ModelAdapter,
    ModelProviderError,
    ModelResponse,
    StreamChunk,
)
from app.services.models.cloud import OpenAICompatibleAdapter
from app.services.models.gemini import GeminiAdapter
from app.services.models.ollama import OllamaAdapter


def estimate_cost_usd(provider: str, prompt_tokens: int, completion_tokens: int) -> float:
    """Estimate USD cost (local Ollama = $0; cloud uses conservative baseline)."""
    if provider == "ollama":
        return 0.0
    return round((prompt_tokens * 0.00015 + completion_tokens * 0.0006) / 1000.0, 6)


def trim_context_window(messages: list[ChatMessage], max_chars: int = 24000) -> list[ChatMessage]:
    """Keep system prompt + most recent messages within a safe context budget."""
    if not messages:
        return []
    system_msgs = [m for m in messages if m.role == "system"]
    other_msgs = [m for m in messages if m.role != "system"]

    budget = max_chars - sum(len(m.content) for m in system_msgs)
    kept: list[ChatMessage] = []
    for msg in reversed(other_msgs):
        if budget - len(msg.content) < 0 and kept:
            break
        kept.append(msg)
        budget -= len(msg.content)
    kept.reverse()
    return system_msgs + kept


class ModelRouter:
    """Selects primary & fallback model adapters and records usage."""

    def __init__(self) -> None:
        settings = get_settings()
        self.adapters: dict[str, ModelAdapter] = {
            "gemini": GeminiAdapter(
                settings.gemini_api_key,
                settings.gemini_default_model,
                settings.gemini_base_url,
            ),
            "ollama": OllamaAdapter(settings.ollama_base_url, settings.ollama_default_model),
            "cloud": OpenAICompatibleAdapter(
                settings.cloud_ai_base_url,
                settings.cloud_ai_api_key,
                settings.cloud_ai_default_model,
            ),
        }
        self.default_provider = settings.default_model_provider

    def _ordered_providers(self, preferred: str | None) -> list[str]:
        primary = preferred or self.default_provider
        order = [primary]
        for key in self.adapters:
            if key not in order:
                order.append(key)
        return order

    async def chat_with_fallback(
        self,
        *,
        db: AsyncSession,
        user_id: str,
        messages: list[ChatMessage],
        preferred_provider: str | None = None,
        model: str | None = None,
        tools: list[dict[str, Any]] | None = None,
        allow_fallback: bool = True,
    ) -> ModelResponse:
        trimmed = trim_context_window(messages)
        providers = self._ordered_providers(preferred_provider)
        if not allow_fallback:
            providers = providers[:1]

        errors: list[str] = []
        for provider_name in providers:
            adapter = self.adapters[provider_name]
            started = time.monotonic()
            try:
                chosen_model = model or (
                    adapter.default_model if hasattr(adapter, "default_model") else ""
                )
                resp = await adapter.chat(messages=trimmed, model=chosen_model, tools=tools)
                latency_ms = int((time.monotonic() - started) * 1000)
                db.add(
                    ModelUsageLog(
                        user_id=user_id,
                        provider=resp.provider,
                        model=resp.model,
                        prompt_tokens=resp.prompt_tokens,
                        completion_tokens=resp.completion_tokens,
                        estimated_cost_usd=estimate_cost_usd(
                            resp.provider, resp.prompt_tokens, resp.completion_tokens
                        ),
                        latency_ms=latency_ms,
                        status="success",
                    )
                )
                await db.commit()
                return resp
            except ModelProviderError as exc:
                latency_ms = int((time.monotonic() - started) * 1000)
                errors.append(str(exc))
                db.add(
                    ModelUsageLog(
                        user_id=user_id,
                        provider=provider_name,
                        model=model or "default",
                        latency_ms=latency_ms,
                        status="error",
                    )
                )
                await db.commit()

        raise ModelProviderError("router", "All model providers failed: " + "; ".join(errors))

    async def stream_chat(
        self,
        *,
        messages: list[ChatMessage],
        preferred_provider: str | None = None,
        model: str | None = None,
    ) -> AsyncIterator[StreamChunk]:
        trimmed = trim_context_window(messages)
        provider_name = preferred_provider or self.default_provider
        adapter = self.adapters[provider_name]
        chosen_model = model or (adapter.default_model if hasattr(adapter, "default_model") else "")
        async for chunk in adapter.stream_chat(messages=trimmed, model=chosen_model):
            yield chunk
