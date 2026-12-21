import asyncio
import logging
import platform
import socket
import subprocess
import time

import httpx
import psutil

from app.api.v1.pc_control import get_primary_mac_address, send_magic_packet
from app.core.config import get_settings
from app.db.base import utc_now

logger = logging.getLogger("dian.supabase_relay")


def collect_host_telemetry() -> dict[str, object]:
    """Collect real-time Windows host metrics matching /api/v1/pc/metrics."""
    cpu_percent = psutil.cpu_percent(interval=0.2)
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


def _execute_relayed_command(command_type: str, payload: dict) -> dict[str, str]:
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

    return {"status": "failed", "error": f"Unknown command: {command_type}"}


async def supabase_relay_loop() -> None:
    """Push PC telemetry every 4s and poll pending mobile commands every 2s via Supabase."""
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

    tick = 0
    async with httpx.AsyncClient(timeout=8.0) as client:
        while True:
            try:
                if tick % 2 == 0:
                    telemetry = await asyncio.to_thread(collect_host_telemetry)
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
                        res = await asyncio.to_thread(
                            _execute_relayed_command,
                            cmd.get("command_type", ""),
                            cmd.get("payload") or {},
                        )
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
            await asyncio.sleep(2.0)
