from typing import Any
from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import BaseModel, Field

from app.core.config import Settings, get_settings
from app.core.security import verify_api_token
from app.db.database import BackendDatabase, get_db
from app.services.ai_engine import AIEngine
from app.services.home_assistant import HomeAssistantClient
from app.services.pc_manager import PCManager
from app.services.server_monitor import ServerMonitor

router = APIRouter(prefix="/api/v1")


class ChatRequest(BaseModel):
    conversation_id: str | None = None
    message: str = Field(min_length=1, max_length=8000)


class MemoryPayload(BaseModel):
    category: str = Field(min_length=1, max_length=64)
    title: str = Field(min_length=1, max_length=200)
    content: str = Field(min_length=1, max_length=4000)
    tags: str = ""


class HomeServicePayload(BaseModel):
    domain: str
    service: str
    entity_id: str
    data: dict[str, Any] | None = None


class PCPowerPayload(BaseModel):
    action: str
    confirmed: bool = False


@router.get("/health")
async def health(
    settings: Settings = Depends(get_settings),
    db: BackendDatabase = Depends(get_db),
) -> dict[str, Any]:
    ha = HomeAssistantClient(settings)
    ha_status = await ha.check_health() if ha.is_configured else {"status": "unconfigured"}
    ai_usage = db.get_ai_usage_summary(settings.ai_provider, settings.ai_model)
    return {
        "status": "online",
        "app": "DIAN Backend",
        "ai_provider": settings.ai_provider,
        "ai_model": settings.ai_model,
        "ai_configured": bool(settings.ai_api_key or settings.ai_provider == "ollama"),
        "ai_usage": ai_usage,
        "home_assistant": ha_status["status"],
        "pc_configured": bool(settings.pc_mac or settings.pc_agent_url),
    }


@router.get("/ai/usage", dependencies=[Depends(verify_api_token)])
async def ai_usage(
    settings: Settings = Depends(get_settings),
    db: BackendDatabase = Depends(get_db),
) -> dict[str, Any]:
    return db.get_ai_usage_summary(settings.ai_provider, settings.ai_model)


@router.get("/chat/conversations", dependencies=[Depends(verify_api_token)])
async def list_conversations(
    q: str = "", db: BackendDatabase = Depends(get_db)
) -> list[dict[str, Any]]:
    return db.list_conversations(query=q)


@router.post("/chat/conversations", dependencies=[Depends(verify_api_token)])
async def create_conversation(
    title: str = "Percakapan Baru", db: BackendDatabase = Depends(get_db)
) -> dict[str, Any]:
    return db.create_conversation(title=title)


@router.get("/chat/conversations/{conversation_id}/messages", dependencies=[Depends(verify_api_token)])
async def get_messages(
    conversation_id: str, db: BackendDatabase = Depends(get_db)
) -> list[dict[str, Any]]:
    return db.get_messages(conversation_id)


@router.delete("/chat/conversations/{conversation_id}", dependencies=[Depends(verify_api_token)])
async def delete_conversation(
    conversation_id: str, db: BackendDatabase = Depends(get_db)
) -> dict[str, str]:
    db.delete_conversation(conversation_id)
    return {"status": "deleted"}


@router.post("/chat/send", dependencies=[Depends(verify_api_token)])
async def send_chat(
    payload: ChatRequest,
    settings: Settings = Depends(get_settings),
    db: BackendDatabase = Depends(get_db),
) -> dict[str, Any]:
    conv_id = payload.conversation_id
    if not conv_id:
        conv = db.create_conversation(title=payload.message[:40])
        conv_id = conv["id"]

    db.add_message(conv_id, "user", payload.message)
    engine = AIEngine(settings, db)
    try:
        result = await engine.generate_reply(conv_id, payload.message)
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"AI Engine error: {exc}",
        ) from exc

    assistant_msg = db.add_message(conv_id, "assistant", result["reply"])
    return {
        "conversation_id": conv_id,
        "message": assistant_msg,
        "provider": result["provider"],
        "model": result["model"],
    }


@router.get("/memories", dependencies=[Depends(verify_api_token)])
async def list_memories(
    category: str = "", q: str = "", db: BackendDatabase = Depends(get_db)
) -> list[dict[str, Any]]:
    return db.list_memories(category=category, query=q)


@router.post("/memories", dependencies=[Depends(verify_api_token)])
async def create_memory(
    payload: MemoryPayload, db: BackendDatabase = Depends(get_db)
) -> dict[str, Any]:
    try:
        return db.create_memory(
            payload.category, payload.title, payload.content, payload.tags
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.put("/memories/{mem_id}", dependencies=[Depends(verify_api_token)])
async def update_memory(
    mem_id: str, payload: MemoryPayload, db: BackendDatabase = Depends(get_db)
) -> dict[str, Any]:
    try:
        updated = db.update_memory(
            mem_id, payload.category, payload.title, payload.content, payload.tags
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    if not updated:
        raise HTTPException(status_code=404, detail="Memory not found.")
    return updated


@router.delete("/memories/{mem_id}", dependencies=[Depends(verify_api_token)])
async def delete_memory(
    mem_id: str, db: BackendDatabase = Depends(get_db)
) -> dict[str, str]:
    if not db.delete_memory(mem_id):
        raise HTTPException(status_code=404, detail="Memory not found.")
    return {"status": "deleted"}


@router.get("/home/devices", dependencies=[Depends(verify_api_token)])
async def list_home_devices(
    settings: Settings = Depends(get_settings),
) -> list[dict[str, Any]]:
    client = HomeAssistantClient(settings)
    try:
        return await client.list_devices()
    except Exception as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc


@router.post("/home/service", dependencies=[Depends(verify_api_token)])
async def call_home_service(
    payload: HomeServicePayload,
    request: Request,
    settings: Settings = Depends(get_settings),
    db: BackendDatabase = Depends(get_db),
) -> dict[str, Any]:
    client = HomeAssistantClient(settings)
    try:
        res = await client.call_service(
            payload.domain, payload.service, payload.entity_id, payload.data
        )
        db.add_audit_log(
            action=f"home.{payload.domain}.{payload.service}",
            target=payload.entity_id,
            result="OK",
            ip_address=request.client.host if request.client else "",
        )
        return res
    except Exception as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc


@router.get("/pc/status", dependencies=[Depends(verify_api_token)])
async def pc_status(settings: Settings = Depends(get_settings)) -> dict[str, Any]:
    return await PCManager(settings).get_status()


@router.get("/pc/notifications", dependencies=[Depends(verify_api_token)])
async def pc_notifications(settings: Settings = Depends(get_settings)) -> list[dict[str, Any]]:
    return await PCManager(settings).get_notifications()


@router.post("/pc/wol", dependencies=[Depends(verify_api_token)])
async def pc_wol(
    request: Request,
    settings: Settings = Depends(get_settings),
    db: BackendDatabase = Depends(get_db),
) -> dict[str, Any]:
    try:
        res = await PCManager(settings).wake_pc()
        db.add_audit_log(
            action="pc.wol",
            target=settings.pc_mac,
            result="SENT",
            ip_address=request.client.host if request.client else "",
        )
        return res
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/pc/power", dependencies=[Depends(verify_api_token)])
async def pc_power(
    payload: PCPowerPayload,
    request: Request,
    settings: Settings = Depends(get_settings),
    db: BackendDatabase = Depends(get_db),
) -> dict[str, Any]:
    try:
        res = await PCManager(settings).send_power_action(
            payload.action, payload.confirmed
        )
        db.add_audit_log(
            action=f"pc.{payload.action}",
            target=settings.pc_name,
            result="OK",
            ip_address=request.client.host if request.client else "",
        )
        return res
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc


@router.get("/servers", dependencies=[Depends(verify_api_token)])
async def list_servers(settings: Settings = Depends(get_settings)) -> dict[str, Any]:
    return await ServerMonitor(settings).list_servers()


@router.get("/audit-logs", dependencies=[Depends(verify_api_token)])
async def audit_logs(db: BackendDatabase = Depends(get_db)) -> list[dict[str, Any]]:
    return db.get_audit_logs()
