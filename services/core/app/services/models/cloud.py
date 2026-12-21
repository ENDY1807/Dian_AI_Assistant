import json
from collections.abc import AsyncIterator
from typing import Any

import httpx

from app.services.models.adapter import (
    ChatMessage,
    ModelAdapter,
    ModelProviderError,
    ModelResponse,
    StreamChunk,
)


class OpenAICompatibleAdapter(ModelAdapter):
    """Cloud AI adapter supporting OpenAI-compatible REST APIs."""

    provider_name = "cloud"

    def __init__(self, base_url: str, api_key: str | None, default_model: str = "gpt-4o-mini") -> None:
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key
        self.default_model = default_model

    def _headers(self) -> dict[str, str]:
        if not self.api_key:
            raise ModelProviderError(self.provider_name, "CLOUD_AI_API_KEY is not configured.")
        return {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json",
        }

    async def list_models(self) -> list[str]:
        headers = self._headers()
        try:
            async with httpx.AsyncClient(timeout=10.0) as client:
                resp = await client.get(f"{self.base_url}/models", headers=headers)
                resp.raise_for_status()
                data = resp.json()
                return [m["id"] for m in data.get("data", []) if "id" in m]
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Failed to list cloud models: {exc}") from exc

    async def chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        tools: list[dict[str, Any]] | None = None,
        temperature: float = 0.4,
    ) -> ModelResponse:
        headers = self._headers()
        chosen_model = model or self.default_model
        payload: dict[str, Any] = {
            "model": chosen_model,
            "messages": [{"role": m.role, "content": m.content} for m in messages],
            "temperature": temperature,
        }
        if tools:
            payload["tools"] = tools

        try:
            async with httpx.AsyncClient(timeout=60.0) as client:
                resp = await client.post(f"{self.base_url}/chat/completions", headers=headers, json=payload)
                resp.raise_for_status()
                data = resp.json()
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Chat completion failed: {exc}") from exc

        choice = data.get("choices", [{}])[0]
        message = choice.get("message", {})
        usage = data.get("usage", {})
        return ModelResponse(
            content=message.get("content") or "",
            provider=self.provider_name,
            model=data.get("model", chosen_model),
            prompt_tokens=int(usage.get("prompt_tokens", 0)),
            completion_tokens=int(usage.get("completion_tokens", 0)),
            tool_calls=message.get("tool_calls") or [],
        )

    async def stream_chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        temperature: float = 0.4,
    ) -> AsyncIterator[StreamChunk]:
        headers = self._headers()
        chosen_model = model or self.default_model
        payload = {
            "model": chosen_model,
            "messages": [{"role": m.role, "content": m.content} for m in messages],
            "temperature": temperature,
            "stream": True,
        }
        try:
            async with httpx.AsyncClient(timeout=60.0) as client:
                async with client.stream(
                    "POST", f"{self.base_url}/chat/completions", headers=headers, json=payload
                ) as resp:
                    resp.raise_for_status()
                    async for line in resp.aiter_lines():
                        if not line.startswith("data: "):
                            continue
                        raw = line[6:].strip()
                        if raw == "[DONE]":
                            yield StreamChunk(delta="", done=True, provider=self.provider_name, model=chosen_model)
                            break
                        chunk = json.loads(raw)
                        delta = (
                            chunk.get("choices", [{}])[0]
                            .get("delta", {})
                            .get("content")
                            or ""
                        )
                        yield StreamChunk(delta=delta, done=False, provider=self.provider_name, model=chosen_model)
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Streaming failed: {exc}") from exc

    async def embed(self, *, text: str, model: str | None = None) -> list[float]:
        headers = self._headers()
        payload = {"model": model or "text-embedding-3-small", "input": text}
        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(f"{self.base_url}/embeddings", headers=headers, json=payload)
                resp.raise_for_status()
                data = resp.json()
                items = data.get("data", [])
                return [float(x) for x in items[0]["embedding"]] if items else []
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Embedding failed: {exc}") from exc
