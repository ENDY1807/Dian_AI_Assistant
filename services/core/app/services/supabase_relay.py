import asyncio
import logging
import platform
import socket
import subprocess
import time

import httpx
import psutil
from sqlalchemy import select

from app.api.deps import _get_or_create_local_owner
from app.api.v1.chat import DIAN_SYSTEM_PROMPT, SELF_UPGRADE_TRIGGERS
from app.api.v1.pc_control import get_primary_mac_address, send_magic_packet
from app.core.config import get_settings
from app.db.base import utc_now
from app.db.models import (
    Agent,
    AuditLog,
    CallLog,
    Device,
    MemoryItem,
    ModelUsageLog,
    Notification,
    ResearchReport,
    SmartHomeDevice,
    TaskItem,
)
from app.db.session import AsyncSessionLocal
from app.services.memory import create_memory_item, retrieve_relevant_memories
from app.services.models.adapter import ChatMessage
from app.services.models.router import ModelRouter
from app.services.pc_actions import (
    close_application,
    launch_application,
    play_music,
    play_youtube,
    send_media_key,
    try_execute_pc_intent,
)

logger = logging.getLogger("dian.supabase_relay")


def collect_host_telemetry() -> dict[str, object]:
    """Collect real-time Windows host metrics matching Task Manager."""
    cpu_percent = psutil.cpu_percent(interval=None)
    mem = psutil.virtual_memory()
    disk_path = "C:\\" if platform.system() == "Windows" else "/"
    disk = psutil.disk_usage(disk_path)
    return {
        "id": "default",
        "hostname": socket.gethostname(),
        "mac_address": get_primary_mac_address(),
        "os": f"{platform.system()} {platform.release()}",
        "architecture": platform.machine(),
        "cpu_percent": round(cpu_percent, 1),
        "cpu_cores_logical": psutil.cpu_count(logical=True) or 1,
        "cpu_cores_physical": psutil.cpu_count(logical=False) or 1,
        "ram_total_gb": round(mem.total / (1024**3), 2),
        "ram_used_gb": round((mem.total - mem.available) / (1024**3), 2),
        "ram_percent": round(mem.percent, 1),
        "disk_total_gb": round(disk.total / (1024**3), 2),
        "disk_used_gb": round(disk.used / (1024**3), 2),
        "disk_percent": round(disk.percent, 1),
        "uptime_seconds": int(time.time() - psutil.boot_time()),
        "process_count": len(psutil.pids()),
        "updated_at": utc_now().isoformat(),
    }


async def collect_menu_snapshot() -> dict[str, object]:
    """Collect Core DB state so mobile menus stay populated over Supabase Cloud Relay."""
    async with AsyncSessionLocal() as db:
        user, _ = await _get_or_create_local_owner(db)
        agents = (await db.scalars(select(Agent).order_by(Agent.slug.asc()))).all()
        tasks = (
            await db.scalars(
                select(TaskItem).where(TaskItem.user_id == user.id).order_by(TaskItem.created_at.desc()).limit(30)
            )
        ).all()
        notifs = (
            await db.scalars(
                select(Notification).where(Notification.user_id == user.id).order_by(Notification.created_at.desc()).limit(30)
            )
        ).all()
        memories = (
            await db.scalars(
                select(MemoryItem).where(MemoryItem.user_id == user.id).order_by(MemoryItem.created_at.desc()).limit(30)
            )
        ).all()
        devices = (
            await db.scalars(select(Device).where(Device.user_id == user.id))
        ).all()
        logs = (
            await db.scalars(
                select(AuditLog).where(AuditLog.user_id == user.id).order_by(AuditLog.created_at.desc()).limit(25)
            )
        ).all()
        research = (
            await db.scalars(
                select(ResearchReport).where(ResearchReport.user_id == user.id).order_by(ResearchReport.created_at.desc()).limit(15)
            )
        ).all()
        smart = (
            await db.scalars(select(SmartHomeDevice).where(SmartHomeDevice.user_id == user.id))
        ).all()
        usage_rows = (
            await db.scalars(
                select(ModelUsageLog).where(ModelUsageLog.user_id == user.id).order_by(ModelUsageLog.created_at.desc()).limit(50)
            )
        ).all()
        ringing_call = await db.scalar(
            select(CallLog)
            .where(CallLog.user_id == user.id, CallLog.status == "ringing")
            .order_by(CallLog.created_at.desc())
        )

        return {
            "emergency_stop": user.emergency_stop,
            "incoming_call": (
                {
                    "id": ringing_call.id,
                    "status": ringing_call.status,
                    "message": ringing_call.transcript_summary,
                }
                if ringing_call
                else None
            ),
            "agents": [
                {"id": a.id, "slug": a.slug, "name": a.name, "risk_tier": a.risk_tier, "is_enabled": a.is_enabled}
                for a in agents
            ],
            "tasks": [
                {"id": t.id, "title": t.title, "status": t.status, "priority": t.priority}
                for t in tasks
            ],
            "notifications": [
                {
                    "id": n.id,
                    "category": n.category,
                    "title": n.title,
                    "body": n.body,
                    "acknowledged_at": n.acknowledged_at.isoformat() if n.acknowledged_at else None,
                }
                for n in notifs
            ],
            "memories": [
                {"id": m.id, "layer": m.layer, "content": m.content, "importance_score": m.importance_score}
                for m in memories
            ],
            "devices": [
                {"id": d.id, "name": d.name, "device_type": d.device_type, "platform": d.platform, "status": d.status}
                for d in devices
            ],
            "logs": [
                {
                    "id": l.id,
                    "action": l.action,
                    "outcome": l.outcome,
                    "agent_slug": l.agent_slug,
                    "created_at": l.created_at.isoformat(),
                }
                for l in logs
            ],
            "research": [
                {"id": r.id, "query": r.query, "summary": r.summary}
                for r in research
            ],
            "smart_home": [
                {"id": s.id, "ha_entity_id": s.ha_entity_id, "friendly_name": s.friendly_name, "state": s.state}
                for s in smart
            ],
            "usage": {
                "summary": {
                    "total_requests": len(usage_rows),
                    "total_prompt_tokens": sum(u.prompt_tokens for u in usage_rows),
                    "total_completion_tokens": sum(u.completion_tokens for u in usage_rows),
                }
            },
        }


async def _handle_relayed_ai_chat(payload: dict) -> dict[str, str]:
    user_text = str(payload.get("message", "")).strip()
    if not user_text:
        return {"status": "failed", "error": "Empty message"}

    pc_action = try_execute_pc_intent(user_text)
    if pc_action is not None:
        return {
            "status": "executed",
            "reply": str(pc_action.get("message", "Perintah PC dijalankan.")),
            "model": "pc_control",
        }

    async with AsyncSessionLocal() as db:
        user, _ = await _get_or_create_local_owner(db)
        if any(t in user_text.lower() for t in SELF_UPGRADE_TRIGGERS):
            await create_memory_item(
                db,
                user_id=user.id,
                layer="preference",
                content=f"Self-upgrade directive: {user_text}",
                importance_score=1.0,
                is_pinned=True,
            )

        memories = await retrieve_relevant_memories(db, user_id=user.id, query=user_text, limit=5)
        sys_prompt = DIAN_SYSTEM_PROMPT
        if memories:
            sys_prompt += "\n\nActive memory & directives:\n" + "\n".join(
                f"- [{m.layer}] {m.content}" for m, _ in memories
            )

        router_svc = ModelRouter()
        resp = await router_svc.chat_with_fallback(
            db=db,
            user_id=user.id,
            messages=[
                ChatMessage(role="system", content=sys_prompt),
                ChatMessage(role="user", content=user_text),
            ],
        )
        return {"status": "executed", "reply": resp.content, "model": resp.model}


def _execute_relayed_command(command_type: str, payload: dict) -> dict[str, object]:
    if command_type == "power":
        action = str(payload.get("action", "")).lower()
        if platform.system() != "Windows":
            return {"status": "failed", "error": "Unsupported OS"}
        if action == "sleep":
            subprocess.Popen(["rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0"])
        elif action == "restart":
            subprocess.Popen(["shutdown", "/r", "/t", "5"])
        elif action == "shutdown":
            subprocess.Popen(["shutdown", "/s", "/t", "5"])
        else:
            return {"status": "failed", "error": f"Unknown power action: {action}"}
        return {"status": "executed", "action": action}

    if command_type == "cancel_shutdown":
        if platform.system() == "Windows":
            subprocess.run(["shutdown", "/a"], check=False)
        return {"status": "executed"}

    if command_type == "wake":
        mac = str(payload.get("mac_address", ""))
        send_magic_packet(mac)
        return {"status": "executed", "mac_address": mac}

    if command_type == "pc_action":
        act = str(payload.get("action", ""))
        target = str(payload.get("target", ""))
        if act == "launch_app":
            return {"status": "executed", **launch_application(target)}
        if act == "close_app":
            return {"status": "executed", **close_application(target)}
        if act == "play_youtube":
            return {"status": "executed", **play_youtube(target)}
        if act == "play_music":
            return {"status": "executed", **play_music(target)}
        if act == "media_key":
            return {"status": "executed", **send_media_key(target or "play_pause")}
        if act == "handoff_to_pc":
            import webbrowser
            webbrowser.open("http://localhost:1420/")
            return {"status": "executed", "ok": True, "message": f"System dipindahkan ke PC: {target}"}

    return {"status": "failed", "error": f"Unknown command: {command_type}"}


async def supabase_relay_loop() -> None:
    """Push real-time PC telemetry + menu snapshot and poll mobile commands every 1s."""
    settings = get_settings()
    if not settings.supabase_url or not settings.supabase_secret_key:
        logger.info("Supabase relay disabled (SUPABASE_URL or SUPABASE_SECRET_KEY not set).")
        return

    base = settings.supabase_url.rstrip("/")
    headers = {
        "apikey": settings.supabase_secret_key,
        "Authorization": f"Bearer {settings.supabase_secret_key}",
        "Content-Type": "application/json",
    }

    psutil.cpu_percent(interval=None)
    tick = 0
    cached_snapshot: dict[str, object] = {}

    async with httpx.AsyncClient(timeout=8.0) as client:
        while True:
            try:
                if tick % 5 == 0:
                    cached_snapshot = await collect_menu_snapshot()

                if tick % 2 == 0:
                    telemetry = await asyncio.to_thread(collect_host_telemetry)
                    telemetry["emergency_stop"] = bool(cached_snapshot.get("emergency_stop", False))
                    telemetry["snapshot_json"] = cached_snapshot
                    await client.post(
                        f"{base}/rest/v1/pc_telemetry",
                        headers={**headers, "Prefer": "resolution=merge-duplicates"},
                        json=telemetry,
                    )

                cmd_resp = await client.get(
                    f"{base}/rest/v1/pc_commands?status=eq.pending&order=created_at.asc&limit=5",
                    headers=headers,
                )
                if cmd_resp.status_code == 200:
                    for cmd in cmd_resp.json():
                        cmd_id = cmd["id"]
                        ctype = cmd.get("command_type", "")
                        cpayload = cmd.get("payload") or {}
                        if ctype == "ai_chat":
                            res = await _handle_relayed_ai_chat(cpayload)
                        else:
                            res = await asyncio.to_thread(_execute_relayed_command, ctype, cpayload)

                        await client.patch(
                            f"{base}/rest/v1/pc_commands?id=eq.{cmd_id}",
                            headers=headers,
                            json={
                                "status": res.get("status", "executed"),
                                "result": res,
                                "executed_at": utc_now().isoformat(),
                            },
                        )
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                logger.debug("Supabase relay tick skipped: %s", exc)

            tick += 1
            await asyncio.sleep(1.0)
