from fastapi import APIRouter

from app.api.v1 import (
    agents,
    auth,
    chat,
    devices,
    events,
    health,
    memory,
    models,
    pc_control,
    research_comm,
    smart_home,
    system,
    tasks_approvals,
    telephony,
    voice,
    ws,
)

api_v1_router = APIRouter()
api_v1_router.include_router(health.router)
api_v1_router.include_router(auth.router)
api_v1_router.include_router(devices.router)
api_v1_router.include_router(agents.router)
api_v1_router.include_router(system.router)
api_v1_router.include_router(models.router)
api_v1_router.include_router(pc_control.router)
api_v1_router.include_router(chat.router)
api_v1_router.include_router(memory.router)
api_v1_router.include_router(voice.router)
api_v1_router.include_router(events.router)
api_v1_router.include_router(tasks_approvals.router)
api_v1_router.include_router(research_comm.router)
api_v1_router.include_router(telephony.router)
api_v1_router.include_router(smart_home.router)
api_v1_router.include_router(ws.router)
