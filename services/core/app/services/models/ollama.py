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


class OllamaAdapter(ModelAdapter):
    """Local LLM adapter via Ollama REST API."""

    provider_name = "ollama"

    def __init__(self, base_url: str, default_model: str = "llama3.1") -> None:
        self.base_url = base_url.rstrip("/")
        self.default_model = default_model

    async def list_models(self) -> list[str]:
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.get(f"{self.base_url}/api/tags")
                resp.raise_for_status()
                data = resp.json()
                return [m["name"] for m in data.get("models", []) if "name" in m]
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Unable to reach Ollama at {self.base_url}: {exc}") from exc

    async def chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        tools: list[dict[str, Any]] | None = None,
        temperature: float = 0.4,
    ) -> ModelResponse:
        payload: dict[str, Any] = {
            "model": model or self.default_model,
            "messages": [{"role": m.role, "content": m.content} for m in messages],
            "stream": False,
            "options": {"temperature": temperature},
        }
        if tools:
            payload["tools"] = tools

        try:
            async with httpx.AsyncClient(timeout=60.0) as client:
                resp = await client.post(f"{self.base_url}/api/chat", json=payload)
                resp.raise_for_status()
                data = resp.json()
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Chat request failed: {exc}") from exc

        msg = data.get("message", {})
        return ModelResponse(
            content=msg.get("content", ""),
            provider=self.provider_name,
            model=data.get("model", model or self.default_model),
            prompt_tokens=int(data.get("prompt_eval_count", 0)),
            completion_tokens=int(data.get("eval_count", 0)),
            tool_calls=msg.get("tool_calls") or [],
        )

    async def stream_chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        temperature: float = 0.4,
    ) -> AsyncIterator[StreamChunk]:
        chosen_model = model or self.default_model
        payload = {
            "model": chosen_model,
            "messages": [{"role": m.role, "content": m.content} for m in messages],
            "stream": True,
            "options": {"temperature": temperature},
        }
        try:
            async with httpx.AsyncClient(timeout=60.0) as client:
                async with client.stream("POST", f"{self.base_url}/api/chat", json=payload) as resp:
                    resp.raise_for_status()
                    async for line in resp.aiter_lines():
                        if not line:
                            continue
                        chunk = json.loads(line)
                        delta = chunk.get("message", {}).get("content", "")
                        done = bool(chunk.get("done", False))
                        yield StreamChunk(
                            delta=delta,
                            done=done,
                            provider=self.provider_name,
                            model=chosen_model,
                        )
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Streaming failed: {exc}") from exc

    async def embed(self, *, text: str, model: str | None = None) -> list[float]:
        payload = {"model": model or self.default_model, "input": text}
        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(f"{self.base_url}/api/embed", json=payload)
                resp.raise_for_status()
                data = resp.json()
                embeddings = data.get("embeddings") or []
                return [float(x) for x in embeddings[0]] if embeddings else []
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Embedding failed: {exc}") from exc
