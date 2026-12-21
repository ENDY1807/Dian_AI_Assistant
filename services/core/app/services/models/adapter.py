from abc import ABC, abstractmethod
from collections.abc import AsyncIterator
from dataclasses import dataclass, field
from typing import Any


class ModelProviderError(Exception):
    """Raised when a model provider fails or is misconfigured."""

    def __init__(self, provider: str, message: str) -> None:
        self.provider = provider
        super().__init__(f"[{provider}] {message}")


@dataclass
class ChatMessage:
    role: str
    content: str
    name: str | None = None
    tool_calls: list[dict[str, Any]] | None = None


@dataclass
class ModelResponse:
    content: str
    provider: str
    model: str
    prompt_tokens: int = 0
    completion_tokens: int = 0
    tool_calls: list[dict[str, Any]] = field(default_factory=list)


@dataclass
class StreamChunk:
    delta: str
    done: bool = False
    provider: str = ""
    model: str = ""


class ModelAdapter(ABC):
    """Unified interface for local and cloud AI model providers."""

    provider_name: str

    @abstractmethod
    async def list_models(self) -> list[str]:
        """Return available model identifiers from the provider."""

    @abstractmethod
    async def chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        tools: list[dict[str, Any]] | None = None,
        temperature: float = 0.4,
    ) -> ModelResponse:
        """Execute a non-streaming chat completion."""

    @abstractmethod
    def stream_chat(
        self,
        *,
        messages: list[ChatMessage],
        model: str,
        temperature: float = 0.4,
    ) -> AsyncIterator[StreamChunk]:
        """Stream chat completion tokens."""

    @abstractmethod
    async def embed(self, *, text: str, model: str | None = None) -> list[float]:
        """Generate an embedding vector for semantic memory."""
