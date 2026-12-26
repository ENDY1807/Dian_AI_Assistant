import json
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.db.models import ApprovalRequest, Conversation, MemoryItem, Message
from app.db.session import get_db
from app.services.memory import create_memory_item, retrieve_relevant_memories
from app.services.models.adapter import ChatMessage, ModelProviderError
from app.services.models.router import ModelRouter
from app.services.pc_actions import (
    detect_sensitive_pc_request,
    execute_model_pc_tag,
    try_execute_pc_intent,
)

router = APIRouter(prefix="/chat", tags=["Chat"])

DIAN_SYSTEM_PROMPT = (
    "You are Dian AI, the owner's authorized personal AI assistant running directly on their Windows PC. "
    "You HAVE full authorized permission to open/close PC apps, play YouTube, and play music on the owner's PC. "
    "Never say you cannot access the PC for security or privacy reasons when the owner asks you to open an app or play media. "
    "To execute a PC action, include one tag in your reply: "
    "[PC_ACTION:launch_app:<app_name>], [PC_ACTION:close_app:<app_name>], "
    "[PC_ACTION:play_youtube:<query>], [PC_ACTION:play_music:<query>], or [PC_ACTION:media_key:<play_pause|next|prev|vol_up|vol_down|mute>]. "
    "Be accurate, concise, and fast."
)

SELF_UPGRADE_TRIGGERS = (
    "upgrade dirimu",
    "ubah dirimu",
    "ubah sifat",
    "mulai sekarang kamu",
    "jadilah lebih",
    "from now on you are",
    "upgrade yourself",
)


class ConversationCreateRequest(BaseModel):
    title: str = Field(default="New Conversation", min_length=1, max_length=200)
    agent_slug: str = Field(default="personal_assistant", max_length=64)


class ConversationOut(BaseModel):
    id: str
    title: str
    agent_slug: str
    created_at: datetime

    model_config = {"from_attributes": True}


class MessageCreateRequest(BaseModel):
    content: str = Field(min_length=1, max_length=16000)
    provider: str | None = None
    model: str | None = None
    include_memory: bool = True


class MessageOut(BaseModel):
    id: str
    conversation_id: str
    role: str
    content: str
    provider: str | None
    model: str | None
    created_at: datetime

    model_config = {"from_attributes": True}


@router.get("/conversations", response_model=list[ConversationOut])
async def list_conversations(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[ConversationOut]:
    rows = (
        await db.scalars(
            select(Conversation)
            .where(Conversation.user_id == ctx.user.id)
            .order_by(Conversation.updated_at.desc())
        )
    ).all()
    return [ConversationOut.model_validate(c) for c in rows]


@router.post("/conversations", response_model=ConversationOut, status_code=status.HTTP_201_CREATED)
async def create_conversation(
    payload: ConversationCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> ConversationOut:
    conv = Conversation(user_id=ctx.user.id, title=payload.title, agent_slug=payload.agent_slug)
    db.add(conv)
    await db.commit()
    await db.refresh(conv)
    return ConversationOut.model_validate(conv)


@router.get("/conversations/{conversation_id}/messages", response_model=list[MessageOut])
async def list_messages(
    conversation_id: str,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[MessageOut]:
    conv = await db.scalar(
        select(Conversation).where(
            Conversation.id == conversation_id, Conversation.user_id == ctx.user.id
        )
    )
    if conv is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "CONVERSATION_NOT_FOUND", "message": "Conversation not found."},
        )
    rows = (
        await db.scalars(
            select(Message)
            .where(Message.conversation_id == conv.id)
            .order_by(Message.created_at.asc())
        )
    ).all()
    return [MessageOut.model_validate(m) for m in rows]


async def _build_context_messages(
    db: AsyncSession, *, user_id: str, conv: Conversation, user_text: str, include_memory: bool
) -> list[ChatMessage]:
    lowered = user_text.lower()
    if any(trigger in lowered for trigger in SELF_UPGRADE_TRIGGERS):
        await create_memory_item(
            db,
            user_id=user_id,
            layer="preference",
            content=f"Self-upgrade directive: {user_text.strip()}",
            importance_score=1.0,
            is_pinned=True,
        )

    system_parts = [DIAN_SYSTEM_PROMPT]
    if include_memory:
        directives = (
            await db.scalars(
                select(MemoryItem)
                .where(
                    MemoryItem.user_id == user_id,
                    MemoryItem.layer == "preference",
                    MemoryItem.is_pinned.is_(True),
                )
                .order_by(MemoryItem.created_at.desc())
                .limit(5)
            )
        ).all()
        if directives:
            dir_lines = [f"- {d.content}" for d in directives]
            system_parts.append("Active self-upgrade directives:\n" + "\n".join(dir_lines))

        memories = await retrieve_relevant_memories(db, user_id=user_id, query=user_text, limit=5)
        if memories:
            mem_lines = [f"- [{m.layer}] {m.content}" for m, _ in memories]
            system_parts.append("Relevant user memory context:\n" + "\n".join(mem_lines))

    history = (
        await db.scalars(
            select(Message)
            .where(Message.conversation_id == conv.id)
            .order_by(Message.created_at.asc())
        )
    ).all()

    msgs = [ChatMessage(role="system", content="\n\n".join(system_parts))]
    for item in history[-20:]:
        msgs.append(ChatMessage(role=item.role, content=item.content))
    msgs.append(ChatMessage(role="user", content=user_text))
    return msgs


@router.post("/conversations/{conversation_id}/messages", response_model=MessageOut)
async def send_message(
    conversation_id: str,
    payload: MessageCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> MessageOut:
    """Send a user message, route to configured AI provider, and persist the response."""
    if ctx.user.emergency_stop:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail={"code": "EMERGENCY_STOP_ACTIVE", "message": "AI execution paused by emergency stop."},
        )

    conv = await db.scalar(
        select(Conversation).where(
            Conversation.id == conversation_id, Conversation.user_id == ctx.user.id
        )
    )
    if conv is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "CONVERSATION_NOT_FOUND", "message": "Conversation not found."},
        )

    context_msgs = await _build_context_messages(
        db,
        user_id=ctx.user.id,
        conv=conv,
        user_text=payload.content,
        include_memory=payload.include_memory,
    )

    user_msg = Message(conversation_id=conv.id, role="user", content=payload.content)
    db.add(user_msg)
    await db.commit()

    sensitive_req = detect_sensitive_pc_request(payload.content)
    if sensitive_req is not None:
        approval = ApprovalRequest(
            user_id=ctx.user.id,
            agent_slug=sensitive_req["agent_slug"],
            scope=sensitive_req["scope"],
            action=sensitive_req["action"],
            risk_level="high",
            payload=sensitive_req["payload"],
        )
        db.add(approval)
        assistant_msg = Message(
            conversation_id=conv.id,
            role="assistant",
            content=f"Aksi '{sensitive_req['action']}' membutuhkan izin Anda. Silakan klik Izinkan di Dashboard.",
            provider="pc_control",
            model="approval_gate",
        )
        db.add(assistant_msg)
        await db.commit()
        await db.refresh(assistant_msg)
        return MessageOut.model_validate(assistant_msg)

    pc_action_result = try_execute_pc_intent(payload.content)
    if pc_action_result is not None:
        assistant_msg = Message(
            conversation_id=conv.id,
            role="assistant",
            content=str(pc_action_result.get("message", "Perintah PC dijalankan.")),
            provider="pc_control",
            model="windows_host",
        )
        db.add(assistant_msg)
        await db.commit()
        await db.refresh(assistant_msg)
        return MessageOut.model_validate(assistant_msg)

    router_svc = ModelRouter()
    try:
        ai_resp = await router_svc.chat_with_fallback(
            db=db,
            user_id=ctx.user.id,
            messages=context_msgs,
            preferred_provider=payload.provider,
            model=payload.model,
        )
    except ModelProviderError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={"code": "MODEL_PROVIDER_UNAVAILABLE", "message": str(exc)},
        ) from exc

    assistant_msg = Message(
        conversation_id=conv.id,
        role="assistant",
        content=execute_model_pc_tag(ai_resp.content),
        provider=ai_resp.provider,
        model=ai_resp.model,
    )
    db.add(assistant_msg)
    await db.commit()
    await db.refresh(assistant_msg)
    return MessageOut.model_validate(assistant_msg)


@router.post("/conversations/{conversation_id}/stream")
async def stream_message(
    conversation_id: str,
    payload: MessageCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
):
    """Stream AI response tokens via Server-Sent Events (SSE)."""
    conv = await db.scalar(
        select(Conversation).where(
            Conversation.id == conversation_id, Conversation.user_id == ctx.user.id
        )
    )
    if conv is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "CONVERSATION_NOT_FOUND", "message": "Conversation not found."},
        )

    context_msgs = await _build_context_messages(
        db,
        user_id=ctx.user.id,
        conv=conv,
        user_text=payload.content,
        include_memory=payload.include_memory,
    )
    db.add(Message(conversation_id=conv.id, role="user", content=payload.content))
    await db.commit()

    router_svc = ModelRouter()

    async def event_generator():
        try:
            async for chunk in router_svc.stream_chat(
                messages=context_msgs,
                preferred_provider=payload.provider,
                model=payload.model,
            ):
                yield f"data: {json.dumps({'delta': chunk.delta, 'done': chunk.done})}\n\n"
        except ModelProviderError as exc:
            yield f"data: {json.dumps({'error': str(exc), 'done': True})}\n\n"

    return StreamingResponse(event_generator(), media_type="text/event-stream")
