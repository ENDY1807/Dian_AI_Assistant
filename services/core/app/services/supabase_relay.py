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
from app.core.security import hash_sha256
from app.db.base import utc_now
from app.db.models import (
    Agent,
    ApprovalRequest,
    AuditLog,
    CallLog,
    CustomModelConfig,
    Device,
    MemoryItem,
    ModelUsageLog,
    ResearchReport,
    SmartHomeDevice,
    TaskItem,
)
from app.db.session import AsyncSessionLocal
from app.services.memory import create_memory_item, retrieve_relevant_memories
from app.services.models.adapter import ChatMessage
from app.services.models.cloud import OpenAICompatibleAdapter
from app.services.models.router import ModelRouter
from app.services.pc_actions import (
    close_application,
    detect_sensitive_pc_request,
    discover_installed_apps,
    execute_model_pc_tag,
    launch_application,
    list_open_windows,
    mouse_click,
    move_mouse_relative,
    play_music,
    play_youtube,
    run_approved_shell_command,
    send_keyboard_input,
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
    """Collect Core DB + PC apps/windows state so mobile menus stay populated."""
    apps = sorted(discover_installed_apps().keys())[:150]
    open_windows = list_open_windows()

    async with AsyncSessionLocal() as db:
        user, _ = await _get_or_create_local_owner(db)
        agents = (await db.scalars(select(Agent).order_by(Agent.slug.asc()))).all()
        tasks = (
            await db.scalars(
                select(TaskItem).where(TaskItem.user_id == user.id).order_by(TaskItem.created_at.desc()).limit(30)
            )
        ).all()
        memories = (
            await db.scalars(
                select(MemoryItem).where(MemoryItem.user_id == user.id).order_by(MemoryItem.created_at.desc()).limit(30)
            )
        ).all()
        devices = (await db.scalars(select(Device).where(Device.user_id == user.id))).all()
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
        smart = (await db.scalars(select(SmartHomeDevice).where(SmartHomeDevice.user_id == user.id))).all()
        custom_models = (
            await db.scalars(
                select(CustomModelConfig).where(CustomModelConfig.user_id == user.id).order_by(CustomModelConfig.created_at.desc())
            )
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
        pending_approvals = (
            await db.scalars(
                select(ApprovalRequest)
                .where(ApprovalRequest.user_id == user.id, ApprovalRequest.status == "pending")
                .order_by(ApprovalRequest.created_at.desc())
                .limit(10)
            )
        ).all()

        return {
            "emergency_stop": user.emergency_stop,
            "pc_apps": apps,
            "open_windows": open_windows,
            "pending_approvals": [
                {
                    "id": a.id,
                    "agent_slug": a.agent_slug,
                    "scope": a.scope,
                    "action": a.action,
                    "risk_level": a.risk_level,
                    "status": a.status,
                }
                for a in pending_approvals
            ],
            "incoming_call": (
                {"id": ringing_call.id, "status": ringing_call.status, "message": ringing_call.transcript_summary}
                if ringing_call
                else None
            ),
            "agents": [
                {
                    "id": a.id,
                    "slug": a.slug,
                    "name": a.name,
                    "risk_tier": a.risk_tier,
                    "is_enabled": a.is_enabled,
                    "allowed_scopes": a.allowed_scopes,
                    "requires_approval_scopes": a.requires_approval_scopes,
                }
                for a in agents
            ],
            "tasks": [{"id": t.id, "title": t.title, "status": t.status, "priority": t.priority} for t in tasks],
            "memories": [
                {"id": m.id, "layer": m.layer, "content": m.content, "importance_score": m.importance_score}
                for m in memories
            ],
            "devices": [
                {"id": d.id, "name": d.name, "device_type": d.device_type, "platform": d.platform, "status": d.status}
                for d in devices
            ],
            "logs": [
                {"id": l.id, "action": l.action, "outcome": l.outcome, "agent_slug": l.agent_slug, "created_at": l.created_at.isoformat()}
                for l in logs
            ],
            "research": [{"id": r.id, "query": r.query, "summary": r.summary} for r in research],
            "smart_home": [{"id": s.id, "ha_entity_id": s.ha_entity_id, "friendly_name": s.friendly_name, "state": s.state} for s in smart],
            "custom_models": [
                {"id": c.id, "name": c.name, "base_url": c.base_url, "model_id": c.model_id, "assigned_agent": c.assigned_agent}
                for c in custom_models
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

    sensitive_req = detect_sensitive_pc_request(user_text)
    if sensitive_req is not None:
        async with AsyncSessionLocal() as db:
            user, _ = await _get_or_create_local_owner(db)
            db.add(
                ApprovalRequest(
                    user_id=user.id,
                    agent_slug=sensitive_req["agent_slug"],
                    scope=sensitive_req["scope"],
                    action=sensitive_req["action"],
                    risk_level="high",
                    payload=sensitive_req["payload"],
                )
            )
            await db.commit()
        return {
            "status": "executed",
            "reply": f"Aksi '{sensitive_req['action']}' membutuhkan izin Anda. Silakan klik Izinkan di Dashboard.",
            "model": "approval_gate",
        }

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
        sys_prompt = DIAN_SYSTEM_PROMPT + " Answer concisely and fast for voice conversation."
        if memories:
            sys_prompt += "\n\nActive memory & directives:\n" + "\n".join(
                f"- [{m.layer}] {m.content}" for m, _ in memories
            )

        custom_model = await db.scalar(
            select(CustomModelConfig)
            .where(CustomModelConfig.user_id == user.id, CustomModelConfig.is_active.is_(True))
            .order_by(CustomModelConfig.created_at.desc())
        )
        if custom_model is not None:
            try:
                adapter = OpenAICompatibleAdapter(
                    base_url=custom_model.base_url,
                    api_key=custom_model.api_key,
                    default_model=custom_model.model_id,
                )
                resp = await adapter.chat(
                    messages=[
                        ChatMessage(role="system", content=sys_prompt),
                        ChatMessage(role="user", content=user_text),
                    ],
                    model=custom_model.model_id,
                )
                return {"status": "executed", "reply": execute_model_pc_tag(resp.content), "model": resp.model}
            except Exception:
                pass

        router_svc = ModelRouter()
        resp = await router_svc.chat_with_fallback(
            db=db,
            user_id=user.id,
            messages=[
                ChatMessage(role="system", content=sys_prompt),
                ChatMessage(role="user", content=user_text),
            ],
        )
        return {"status": "executed", "reply": execute_model_pc_tag(resp.content), "model": resp.model}


async def _handle_db_mutation(command_type: str, payload: dict) -> dict[str, object]:
    async with AsyncSessionLocal() as db:
        user, _ = await _get_or_create_local_owner(db)
        if command_type == "add_memory":
            item = await create_memory_item(
                db,
                user_id=user.id,
                layer=payload.get("layer", "semantic"),
                content=str(payload.get("content", "")),
                importance_score=0.9,
            )
            return {"status": "executed", "id": item.id}
        if command_type == "update_agent":
            agent = await db.scalar(select(Agent).where(Agent.slug == payload.get("slug")))
            if agent is None:
                return {"status": "failed", "error": "Agent not found"}
            if "is_enabled" in payload:
                agent.is_enabled = bool(payload["is_enabled"])
            if "allowed_scopes" in payload:
                agent.allowed_scopes = list(payload["allowed_scopes"])
            await db.commit()
            return {"status": "executed"}
        if command_type == "add_device":
            dev = Device(
                user_id=user.id,
                name=str(payload.get("name", "Device")),
                device_type=str(payload.get("device_type", "smart_hub")),
                platform=str(payload.get("platform", "home_assistant")),
                fingerprint_hash=hash_sha256(str(payload.get("name", "dev")) + utc_now().isoformat()),
                status="online",
            )
            db.add(dev)
            await db.commit()
            return {"status": "executed", "id": dev.id}
        if command_type == "decide_approval":
            req = await db.scalar(select(ApprovalRequest).where(ApprovalRequest.id == payload.get("id")))
            if req is None:
                return {"status": "failed", "error": "Approval not found"}
            decision = str(payload.get("decision", "rejected"))
            req.status = decision
            req.decided_at = utc_now()
            await db.commit()
            if decision == "approved" and req.payload:
                ctype = req.payload.get("command_type")
                if ctype == "shell_exec" and req.payload.get("command"):
                    run_approved_shell_command(str(req.payload["command"]))
                elif ctype == "power":
                    _execute_relayed_command("power", req.payload)
            return {"status": "executed", "decision": decision}
        if command_type == "add_custom_model":
            cfg = CustomModelConfig(
                user_id=user.id,
                name=str(payload.get("name", "Custom AI")),
                base_url=str(payload.get("base_url", "")).rstrip("/"),
                api_key=str(payload.get("api_key", "")),
                model_id=str(payload.get("model_id", "")),
                assigned_agent=str(payload.get("assigned_agent", "personal_assistant")),
            )
            db.add(cfg)
            await db.commit()
            return {"status": "executed", "id": cfg.id}
    return {"status": "failed", "error": f"Unknown db command: {command_type}"}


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
        if act == "mouse_move":
            return {"status": "executed", **move_mouse_relative(int(payload.get("dx", 0)), int(payload.get("dy", 0)))}
        if act == "mouse_click":
            return {"status": "executed", **mouse_click(target or "left")}
        if act == "keyboard_type":
            return {"status": "executed", **send_keyboard_input(text=target)}
        if act == "keyboard_key":
            return {"status": "executed", **send_keyboard_input(special_key=target)}
        if act == "handoff_to_pc":
            import webbrowser
            webbrowser.open("http://localhost:1420/")
            return {"status": "executed", "ok": True, "message": f"System dipindahkan ke PC: {target}"}

    return {"status": "failed", "error": f"Unknown command: {command_type}"}


async def supabase_relay_loop() -> None:
    """Push real-time PC telemetry + menu snapshot and poll mobile commands every 0.5s."""
    settings = get_settings()
    if not settings.supabase_url or not settings.supabase_secret_key:
        logger.info("Supabase relay disabled (SUPABASE_URL or SUPABASE_SECRET_KEY not set).")
        return

    base = settings.supabase_url.rstrip("/")
    active_key = settings.supabase_secret_key or settings.supabase_publishable_key
    if not active_key:
        logger.info("Supabase relay disabled (no Supabase key set).")
        return

    def _make_headers(key: str) -> dict[str, str]:
        h = {"apikey": key, "Content-Type": "application/json"}
        if not key.startswith("sb_"):
            h["Authorization"] = f"Bearer {key}"
        return h

    headers = _make_headers(active_key)

    psutil.cpu_percent(interval=None)
    tick = 0
    cached_snapshot: dict[str, object] = {}

    while True:
        try:
            async with httpx.AsyncClient(
                timeout=8.0,
                limits=httpx.Limits(max_keepalive_connections=5, max_connections=10),
            ) as client:
                while True:
                    if tick % 12 == 0:
                        cached_snapshot = await collect_menu_snapshot()

                    if tick % 6 == 0:
                        telemetry = await asyncio.to_thread(collect_host_telemetry)
                        telemetry["emergency_stop"] = bool(cached_snapshot.get("emergency_stop", False))
                        telemetry["snapshot_json"] = cached_snapshot
                        tel_resp = await client.post(
                            f"{base}/rest/v1/pc_telemetry",
                            headers={**headers, "Prefer": "resolution=merge-duplicates"},
                            json=telemetry,
                        )
                        if tel_resp.status_code == 401 and settings.supabase_publishable_key and active_key != settings.supabase_publishable_key:
                            active_key = settings.supabase_publishable_key
                            headers = _make_headers(active_key)
                            logger.warning("Supabase secret key rejected (401); switched relay to publishable key.")

                    cmd_resp = await client.get(
                        f"{base}/rest/v1/pc_commands?status=eq.pending&order=created_at.asc&limit=5",
                        headers=headers,
                    )
                    if cmd_resp.status_code == 401 and settings.supabase_publishable_key and active_key != settings.supabase_publishable_key:
                        active_key = settings.supabase_publishable_key
                        headers = _make_headers(active_key)
                    if cmd_resp.status_code == 200:
                        for cmd in cmd_resp.json():
                            cmd_id = cmd["id"]
                            ctype = cmd.get("command_type", "")
                            cpayload = cmd.get("payload") or {}
                            if ctype == "ai_chat":
                                res = await _handle_relayed_ai_chat(cpayload)
                            elif ctype in {"add_memory", "update_agent", "add_device", "add_custom_model", "decide_approval"}:
                                res = await _handle_db_mutation(ctype, cpayload)
                                cached_snapshot = await collect_menu_snapshot()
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

                    tick += 1
                    await asyncio.sleep(0.3)
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            logger.warning("Supabase relay reconnecting after error: %s", exc)
            await asyncio.sleep(2.0)
