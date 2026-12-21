import math
from datetime import datetime, timedelta, timezone
from typing import Literal

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.base import utc_now
from app.db.models import MemoryItem

MemoryLayer = Literal["working", "episodic", "semantic", "preference", "task"]

DEFAULT_TTL_DAYS: dict[str, int | None] = {
    "working": 1,
    "episodic": 90,
    "semantic": None,
    "preference": None,
    "task": 30,
}


def cosine_similarity(vec_a: list[float], vec_b: list[float]) -> float:
    """Compute cosine similarity between two equal-length vectors."""
    if not vec_a or not vec_b or len(vec_a) != len(vec_b):
        return 0.0
    dot = sum(a * b for a, b in zip(vec_a, vec_b))
    norm_a = math.sqrt(sum(a * a for a in vec_a))
    norm_b = math.sqrt(sum(b * b for b in vec_b))
    if norm_a == 0.0 or norm_b == 0.0:
        return 0.0
    return dot / (norm_a * norm_b)


def lexical_overlap_score(query: str, content: str) -> float:
    """Lightweight keyword overlap fallback when vector embeddings are absent."""
    q_tokens = {t for t in query.lower().split() if len(t) > 2}
    if not q_tokens:
        return 0.0
    c_tokens = set(content.lower().split())
    return len(q_tokens & c_tokens) / len(q_tokens)


def score_memory_item(
    item: MemoryItem,
    *,
    query: str = "",
    query_embedding: list[float] | None = None,
) -> float:
    """Compute combined relevance score from semantic/lexical match, importance, and pin status."""
    semantic = (
        cosine_similarity(query_embedding, item.embedding)
        if query_embedding and item.embedding
        else lexical_overlap_score(query, item.content)
    )
    pin_bonus = 0.25 if item.is_pinned else 0.0
    return round(0.6 * semantic + 0.3 * item.importance_score + pin_bonus, 4)


async def create_memory_item(
    db: AsyncSession,
    *,
    user_id: str,
    layer: MemoryLayer,
    content: str,
    importance_score: float = 0.5,
    is_pinned: bool = False,
    embedding: list[float] | None = None,
    ttl_days: int | None = None,
) -> MemoryItem:
    """Persist a memory item with layer-appropriate expiration policy."""
    effective_ttl = ttl_days if ttl_days is not None else DEFAULT_TTL_DAYS.get(layer)
    expires_at: datetime | None = (
        utc_now() + timedelta(days=effective_ttl) if effective_ttl is not None else None
    )
    item = MemoryItem(
        user_id=user_id,
        layer=layer,
        content=content,
        embedding=embedding or [],
        importance_score=max(0.0, min(1.0, importance_score)),
        is_pinned=is_pinned,
        user_verified=True,
        expires_at=expires_at,
    )
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return item


async def retrieve_relevant_memories(
    db: AsyncSession,
    *,
    user_id: str,
    query: str = "",
    layer: str | None = None,
    limit: int = 8,
) -> list[tuple[MemoryItem, float]]:
    """Retrieve non-expired memories ranked by relevance score."""
    now = utc_now()
    stmt = select(MemoryItem).where(MemoryItem.user_id == user_id)
    if layer:
        stmt = stmt.where(MemoryItem.layer == layer)

    rows = (await db.scalars(stmt)).all()
    active: list[tuple[MemoryItem, float]] = []
    for item in rows:
        if item.expires_at is not None:
            exp = item.expires_at
            if exp.tzinfo is None:
                exp = exp.replace(tzinfo=timezone.utc)
            if exp <= now:
                continue
        score = score_memory_item(item, query=query)
        active.append((item, score))

    active.sort(key=lambda pair: pair[1], reverse=True)
    return active[:limit]


async def prune_expired_memories(db: AsyncSession, *, user_id: str) -> int:
    """Delete expired memory items for the user and return count removed."""
    now = utc_now()
    result = await db.execute(
        delete(MemoryItem).where(
            MemoryItem.user_id == user_id,
            MemoryItem.expires_at.is_not(None),
            MemoryItem.expires_at <= now,
        )
    )
    await db.commit()
    return int(result.rowcount or 0)
