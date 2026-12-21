from datetime import datetime, timezone
from uuid import uuid4

import jwt
from fastapi import APIRouter, Query, WebSocket, WebSocketDisconnect, status
from sqlalchemy import select

from app.core.security import decode_access_token
from app.db.models import Device, User
from app.db.session import AsyncSessionLocal

router = APIRouter(tags=["WebSocket"])


@router.websocket("/ws")
async def websocket_endpoint(
    websocket: WebSocket,
    token: str = Query(...),
) -> None:
    """Authenticated real-time WebSocket channel for companion devices."""
    try:
        payload = decode_access_token(token)
    except jwt.InvalidTokenError:
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return

    async with AsyncSessionLocal() as db:
        user = await db.scalar(select(User).where(User.id == payload["sub"]))
        device = await db.scalar(
            select(Device).where(Device.id == payload["dev"], Device.user_id == payload["sub"])
        )
        if user is None or not user.is_active or device is None or device.status == "revoked":
            await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
            return

    await websocket.accept()
    await websocket.send_json(
        {
            "type": "status",
            "id": str(uuid4()),
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "payload": {
                "connected": True,
                "user_id": payload["sub"],
                "device_id": payload["dev"],
            },
        }
    )

    try:
        while True:
            data = await websocket.receive_json()
            msg_type = data.get("type")
            if msg_type == "ping":
                await websocket.send_json(
                    {
                        "type": "pong",
                        "id": str(uuid4()),
                        "timestamp": datetime.now(timezone.utc).isoformat(),
                        "payload": {},
                    }
                )
            else:
                await websocket.send_json(
                    {
                        "type": "ack",
                        "id": str(uuid4()),
                        "timestamp": datetime.now(timezone.utc).isoformat(),
                        "payload": {"received_type": msg_type},
                    }
                )
    except WebSocketDisconnect:
        return
