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


class GeminiAdapter(ModelAdapter):
    """Google Gemini API adapter via Gemini v1beta REST API."""

    provider_name = "gemini"
    _shared_client: httpx.AsyncClient | None = None

    def __init__(
        self,
        api_key: str | None,
        default_model: str = "gemini-3.5-flash-lite",
        base_url: str = "https://generativelanguage.googleapis.com/v1beta",
    ) -> None:
        self.api_key = api_key
        self.default_model = default_model
        self.base_url = base_url.rstrip("/")

    @classmethod
    def _get_client(cls) -> httpx.AsyncClient:
        if cls._shared_client is None or cls._shared_client.is_closed:
            cls._shared_client = httpx.AsyncClient(
                timeout=30.0,
                limits=httpx.Limits(max_keepalive_connections=10, max_connections=20),
            )
        return cls._shared_client

    def _require_key(self) -> str:
        if not self.api_key:
            raise ModelProviderError(
                self.provider_name,
                "GEMINI_API_KEY is not configured in services/core/.env.",
            )
        return self.api_key

    @staticmethod
    def _build_payload(
        messages: list[ChatMessage],
        temperature: float,
    ) -> dict[str, Any]:
        system_texts = [m.content for m in messages if m.role == "system"]
        contents: list[dict[str, Any]] = []
        for msg in messages:
            if msg.role == "system":
                continue
            gemini_role = "model" if msg.role == "assistant" else "user"
            contents.append({"role": gemini_role, "parts": [{"text": msg.content}]})

        payload: dict[str, Any] = {
            "contents": contents,
            "generationConfig": {
                "temperature": temperature,
                "thinkingConfig": {"thinkingBudget": 0},
            },
        }
        if system_texts:
            payload["systemInstruction"] = {
                "parts": [{"text": "\n\n".join(system_texts)}]
            }
        return payload

    async def list_models(self) -> list[str]:
        api_key = self._require_key()
        try:
            async with httpx.AsyncClient(timeout=10.0) as client:
                resp = await client.get(f"{self.base_url}/models", params={"key": api_key})
                resp.raise_for_status()
                data = resp.json()
                models: list[str] = []
                for item in data.get("models", []):
                    name = item.get("name", "")
                    methods = item.get("supportedGenerationMethods", [])
                    if "generateContent" in methods:
                        models.append(name.removeprefix("models/"))
                return models
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Failed to list Gemini models: {exc}") from exc

    async def chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        tools: list[dict[str, Any]] | None = None,
        temperature: float = 0.4,
    ) -> ModelResponse:
        api_key = self._require_key()
        primary = (model or self.default_model).removeprefix("models/")
        candidates_order = list(
            dict.fromkeys(
                [
                    primary,
                    "gemini-3-flash-preview",
                    "gemini-3.5-flash",
                    "gemini-3.5-flash-lite",
                    "gemini-flash-latest",
                ]
            )
        )
        payload = self._build_payload(messages, temperature)

        last_error = ""
        data: dict[str, Any] | None = None
        chosen_model = primary

        client = self._get_client()
        for candidate_model in candidates_order:
            try:
                resp = await client.post(
                    f"{self.base_url}/models/{candidate_model}:generateContent",
                    params={"key": api_key},
                    json=payload,
                )
                if resp.status_code == 400 and "thinkingConfig" in payload.get("generationConfig", {}):
                    fallback_payload = {
                        **payload,
                        "generationConfig": {"temperature": temperature},
                    }
                    resp = await client.post(
                        f"{self.base_url}/models/{candidate_model}:generateContent",
                        params={"key": api_key},
                        json=fallback_payload,
                    )
                if resp.status_code in {401, 403}:
                    raise ModelProviderError(
                        self.provider_name,
                        "GEMINI_API_KEY tidak valid atau kedaluwarsa (HTTP 401). Ambil key baru (AIza...) di https://aistudio.google.com/apikey",
                    )
                if resp.status_code in {404, 429, 500, 502, 503, 504}:
                    last_error = f"{candidate_model}: HTTP {resp.status_code}"
                    continue
                resp.raise_for_status()
                data = resp.json()
                chosen_model = candidate_model
                break
            except httpx.HTTPStatusError as exc:
                last_error = f"{candidate_model}: HTTP {exc.response.status_code}"
            except Exception as exc:
                last_error = f"{candidate_model}: {type(exc).__name__}"

        if data is None:
            raise ModelProviderError(self.provider_name, f"Gemini chat failed ({last_error})")

        candidates = data.get("candidates", [])
        parts = candidates[0].get("content", {}).get("parts", []) if candidates else []
        text = "".join(p.get("text", "") for p in parts)
        usage = data.get("usageMetadata", {})

        return ModelResponse(
            content=text,
            provider=self.provider_name,
            model=chosen_model,
            prompt_tokens=int(usage.get("promptTokenCount", 0)),
            completion_tokens=int(usage.get("candidatesTokenCount", 0)),
        )

    async def stream_chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        temperature: float = 0.4,
    ) -> AsyncIterator[StreamChunk]:
        api_key = self._require_key()
        chosen_model = (model or self.default_model).removeprefix("models/")
        payload = self._build_payload(messages, temperature)

        try:
            async with httpx.AsyncClient(timeout=60.0) as client:
                async with client.stream(
                    "POST",
                    f"{self.base_url}/models/{chosen_model}:streamGenerateContent",
                    params={"alt": "sse", "key": api_key},
                    json=payload,
                ) as resp:
                    resp.raise_for_status()
                    async for line in resp.aiter_lines():
                        if not line.startswith("data: "):
                            continue
                        raw = line[6:].strip()
                        if not raw:
                            continue
                        chunk = json.loads(raw)
                        candidates = chunk.get("candidates", [])
                        parts = candidates[0].get("content", {}).get("parts", []) if candidates else []
                        delta = "".join(p.get("text", "") for p in parts)
                        done = bool(candidates and candidates[0].get("finishReason"))
                        yield StreamChunk(
                            delta=delta,
                            done=done,
                            provider=self.provider_name,
                            model=chosen_model,
                        )
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Gemini streaming failed: {exc}") from exc

    async def embed(self, *, text: str, model: str | None = None) -> list[float]:
        api_key = self._require_key()
        embed_model = (model or "text-embedding-004").removeprefix("models/")
        payload = {"content": {"parts": [{"text": text}]}}
        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(
                    f"{self.base_url}/models/{embed_model}:embedContent",
                    params={"key": api_key},
                    json=payload,
                )
                resp.raise_for_status()
                data = resp.json()
                values = data.get("embedding", {}).get("values", [])
                return [float(x) for x in values]
        except Exception as exc:
            raise ModelProviderError(self.provider_name, f"Gemini embedding failed: {exc}") from exc
