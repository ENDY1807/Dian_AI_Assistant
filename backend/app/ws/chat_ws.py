import secrets
from fastapi import APIRouter, WebSocket, WebSocketDisconnect

from app.core.config import get_settings
from app.db.database import get_db
from app.services.ai_engine import AIEngine

ws_router = APIRouter()


@ws_router.websocket("/ws/chat/{conversation_id}")
async def chat_websocket(websocket: WebSocket, conversation_id: str) -> None:
    settings = get_settings()
    token = websocket.query_params.get("token", "")
    expected = settings.dian_api_token.strip()
    if not expected or not secrets.compare_digest(token, expected):
        await websocket.close(code=4401)
        return

    await websocket.accept()
    db = get_db()
    engine = AIEngine(settings, db)

    try:
        while True:
            data = await websocket.receive_json()
            user_text = str(data.get("message", "")).strip()
            if not user_text:
                continue

            db.add_message(conversation_id, "user", user_text)
            await websocket.send_json({"type": "thinking", "status": True})
            try:
                result = await engine.generate_reply(conversation_id, user_text)
                reply = result["reply"]
                db.add_message(conversation_id, "assistant", reply)
                # Stream chunks for responsive UX on mobile
                chunk_size = 24
                for i in range(0, len(reply), chunk_size):
                    await websocket.send_json(
                        {"type": "chunk", "content": reply[i : i + chunk_size]}
                    )
                await websocket.send_json({"type": "done", "content": reply})
            except Exception as exc:
                await websocket.send_json({"type": "error", "detail": str(exc)})
    except WebSocketDisconnect:
        return
