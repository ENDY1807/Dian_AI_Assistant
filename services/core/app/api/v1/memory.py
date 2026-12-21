from datetime import datetime
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.db.models import MemoryItem
from app.db.session import get_db
from app.services.audit import record_audit_event
from app.services.memory import (
    MemoryLayer,
    create_memory_item,
    prune_expired_memories,
    retrieve_relevant_memories,
)

router = APIRouter(prefix="/memory", tags=["Memory"])


class MemoryCreateRequest(BaseModel):
    layer: MemoryLayer
    content: str = Field(min_length=1, max_length=4000)
    importance_score: float = Field(default=0.5, ge=0.0, le=1.0)
    is_pinned: bool = False
    ttl_days: int | None = Field(default=None, ge=1, le=3650)


class MemoryUpdateRequest(BaseModel):
    content: str | None = Field(default=None, min_length=1, max_length=4000)
    layer: MemoryLayer | None = None
    importance_score: float | None = Field(default=None, ge=0.0, le=1.0)
    is_pinned: bool | None = None
    user_verified: bool | None = None


class MemoryOut(BaseModel):
    id: str
    layer: str
    content: str
    importance_score: float
    is_pinned: bool
    user_verified: bool
    expires_at: datetime | None
    created_at: datetime
    relevance_score: float | None = None


@router.get("", response_model=list[MemoryOut])
async def list_or_search_memories(
    query: str = Query(default=""),
    layer: Literal["working", "episodic", "semantic", "preference", "task"] | None = Query(default=None),
    limit: int = Query(default=25, ge=1, le=100),
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[MemoryOut]:
    """Retrieve and rank memories across all 5 layers."""
    ranked = await retrieve_relevant_memories(
        db, user_id=ctx.user.id, query=query, layer=layer, limit=limit
    )
    return [
        MemoryOut(
            id=item.id,
            layer=item.layer,
            content=item.content,
            importance_score=item.importance_score,
            is_pinned=item.is_pinned,
            user_verified=item.user_verified,
            expires_at=item.expires_at,
            created_at=item.created_at,
            relevance_score=score,
        )
        for item, score in ranked
    ]


@router.post("", response_model=MemoryOut, status_code=status.HTTP_201_CREATED)
async def add_memory(
    payload: MemoryCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> MemoryOut:
    """Explicitly store a memory item."""
    item = await create_memory_item(
        db,
        user_id=ctx.user.id,
        layer=payload.layer,
        content=payload.content,
        importance_score=payload.importance_score,
        is_pinned=payload.is_pinned,
        ttl_days=payload.ttl_days,
    )
    await record_audit_event(
        db,
        action="memory.create",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="personal_assistant",
        resource=item.id,
        details={"layer": item.layer},
    )
    return MemoryOut(
        id=item.id,
        layer=item.layer,
        content=item.content,
        importance_score=item.importance_score,
        is_pinned=item.is_pinned,
        user_verified=item.user_verified,
        expires_at=item.expires_at,
        created_at=item.created_at,
    )


@router.patch("/{memory_id}", response_model=MemoryOut)
async def update_memory(
    memory_id: str,
    payload: MemoryUpdateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> MemoryOut:
    """Allow the user to edit, reclassify, pin, or verify a memory item."""
    item = await db.scalar(
        select(MemoryItem).where(MemoryItem.id == memory_id, MemoryItem.user_id == ctx.user.id)
    )
    if item is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "MEMORY_NOT_FOUND", "message": "Memory item not found."},
        )

    if payload.content is not None:
        item.content = payload.content
    if payload.layer is not None:
        item.layer = payload.layer
    if payload.importance_score is not None:
        item.importance_score = payload.importance_score
    if payload.is_pinned is not None:
        item.is_pinned = payload.is_pinned
    if payload.user_verified is not None:
        item.user_verified = payload.user_verified

    await db.commit()
    await db.refresh(item)
    return MemoryOut(
        id=item.id,
        layer=item.layer,
        content=item.content,
        importance_score=item.importance_score,
        is_pinned=item.is_pinned,
        user_verified=item.user_verified,
        expires_at=item.expires_at,
        created_at=item.created_at,
    )


@router.delete("/{memory_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_memory(
    memory_id: str,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> None:
    """User-controlled deletion of a memory item."""
    item = await db.scalar(
        select(MemoryItem).where(MemoryItem.id == memory_id, MemoryItem.user_id == ctx.user.id)
    )
    if item is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "MEMORY_NOT_FOUND", "message": "Memory item not found."},
        )
    await db.delete(item)
    await db.commit()


@router.post("/prune-expired")
async def prune_memories(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, int]:
    """Remove expired memory items."""
    removed = await prune_expired_memories(db, user_id=ctx.user.id)
    return {"removed": removed}
