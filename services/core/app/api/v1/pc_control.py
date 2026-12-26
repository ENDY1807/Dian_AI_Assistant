import platform
import re
import socket
import subprocess
import time
from typing import Literal

import psutil
from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.db.session import get_db
from app.services.audit import record_audit_event
from app.services.pc_actions import (
    close_application,
    discover_installed_apps,
    launch_application,
    list_open_windows,
    mouse_click,
    move_mouse_relative,
    play_music,
    play_youtube,
    send_keyboard_input,
    send_media_key,
)

router = APIRouter(prefix="/pc", tags=["PC Control"])


class PcActionRequest(BaseModel):
    action: Literal[
        "launch_app",
        "close_app",
        "play_youtube",
        "play_music",
        "media_key",
        "handoff_to_pc",
        "mouse_move",
        "mouse_click",
        "keyboard_type",
        "keyboard_key",
    ]
    target: str = Field(default="", max_length=300)
    dx: int = 0
    dy: int = 0

MAC_REGEX = re.compile(r"^[0-9a-fA-F]{2}([:\-]?[0-9a-fA-F]{2}){5}$")


class PowerActionRequest(BaseModel):
    action: Literal["sleep", "restart", "shutdown"]
    confirmed: bool = False


class WakeOnLanRequest(BaseModel):
    mac_address: str = Field(min_length=12, max_length=17)
    broadcast_ip: str = Field(default="255.255.255.255", min_length=7, max_length=64)
    port: int = Field(default=9, ge=1, le=65535)


VIRTUAL_IFACE_KEYWORDS = (
    "loopback",
    "virtual",
    "vbox",
    "vmware",
    "zerotier",
    "vethernet",
    "hyper-v",
    "wsl",
    "tap",
    "tun",
    "bluetooth",
)


def get_primary_mac_address() -> str | None:
    """Return the first physical (non-virtual, non-loopback) NIC MAC address."""
    af_link = getattr(psutil, "AF_LINK", None)
    if af_link is None:
        return None
    fallback_mac: str | None = None
    for iface, addrs in psutil.net_if_addrs().items():
        lowered = iface.lower()
        if "loopback" in lowered:
            continue
        is_virtual = any(k in lowered for k in VIRTUAL_IFACE_KEYWORDS) or lowered in {"ethernet 4"}
        for addr in addrs:
            if addr.family == af_link and addr.address:
                cleaned = addr.address.replace("-", ":").upper()
                if cleaned != "00:00:00:00:00:00" and MAC_REGEX.match(cleaned):
                    if not is_virtual:
                        return cleaned
                    fallback_mac = fallback_mac or cleaned
    return fallback_mac


def send_magic_packet(mac_address: str, broadcast_ip: str = "255.255.255.255", port: int = 9) -> None:
    """Construct and broadcast a 102-byte Wake-on-LAN magic packet over UDP."""
    if not MAC_REGEX.match(mac_address):
        raise ValueError("Invalid MAC address format. Expected AA:BB:CC:DD:EE:FF.")
    hex_str = mac_address.replace(":", "").replace("-", "")
    mac_bytes = bytes.fromhex(hex_str)
    packet = b"\xff" * 6 + mac_bytes * 16

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        sock.sendto(packet, (broadcast_ip, port))


@router.get("/metrics")
async def get_pc_metrics(ctx: AuthContext = Depends(get_auth_context)) -> dict[str, object]:
    """Return real-time host PC CPU, RAM, Disk, OS, MAC address, uptime, and battery telemetry."""
    cpu_percent = psutil.cpu_percent(interval=None)
    if cpu_percent == 0.0:
        cpu_percent = psutil.cpu_percent(interval=0.1)
    mem = psutil.virtual_memory()
    disk_path = "C:\\" if platform.system() == "Windows" else "/"
    disk = psutil.disk_usage(disk_path)
    battery = psutil.sensors_battery()
    uptime_seconds = int(time.time() - psutil.boot_time())

    return {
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
        "uptime_seconds": uptime_seconds,
        "process_count": len(psutil.pids()),
        "battery_percent": round(battery.percent, 1) if battery else None,
        "battery_plugged": battery.power_plugged if battery else None,
    }


@router.post("/wake")
async def wake_pc(
    payload: WakeOnLanRequest,
    request: Request,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Send a Wake-on-LAN magic packet to wake a configured PC."""
    if ctx.user.emergency_stop:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail={"code": "EMERGENCY_STOP_ACTIVE", "message": "PC wake blocked by emergency stop."},
        )

    try:
        send_magic_packet(payload.mac_address, payload.broadcast_ip, payload.port)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail={"code": "INVALID_MAC_ADDRESS", "message": str(exc)},
        ) from exc
    except OSError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail={"code": "WOL_SEND_FAILED", "message": str(exc)},
        ) from exc

    await record_audit_event(
        db,
        action="pc.power.wake",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="pc_control",
        resource=payload.mac_address,
        ip_address=request.client.host if request.client else None,
        details={"broadcast_ip": payload.broadcast_ip, "port": payload.port},
    )
    return {
        "status": "magic_packet_sent",
        "mac_address": payload.mac_address,
        "broadcast_ip": payload.broadcast_ip,
        "port": payload.port,
    }


@router.post("/power")
async def execute_power_action(
    payload: PowerActionRequest,
    request: Request,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, str]:
    """Execute a confirmed Sleep, Restart, or Shutdown action on the Windows host."""
    if ctx.user.emergency_stop:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail={"code": "EMERGENCY_STOP_ACTIVE", "message": "PC power actions blocked by emergency stop."},
        )

    if not payload.confirmed:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail={
                "code": "CONFIRMATION_REQUIRED",
                "message": f"Power action '{payload.action}' requires explicit confirmation.",
            },
        )

    if platform.system() != "Windows":
        raise HTTPException(
            status_code=status.HTTP_501_NOT_IMPLEMENTED,
            detail={"code": "UNSUPPORTED_OS", "message": "Power control is only supported on Windows hosts."},
        )

    await record_audit_event(
        db,
        action=f"pc.power.{payload.action}",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="pc_control",
        resource=socket.gethostname(),
        ip_address=request.client.host if request.client else None,
    )

    if payload.action == "sleep":
        subprocess.Popen(["rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0"])
    elif payload.action == "restart":
        subprocess.Popen(["shutdown", "/r", "/t", "5"])
    elif payload.action == "shutdown":
        subprocess.Popen(["shutdown", "/s", "/t", "5"])

    return {"action": payload.action, "status": "scheduled"}


@router.post("/cancel-shutdown")
async def cancel_shutdown(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, str]:
    """Abort a pending Windows restart or shutdown."""
    if platform.system() == "Windows":
        subprocess.run(["shutdown", "/a"], check=False)
    await record_audit_event(
        db,
        action="pc.power.cancel",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="pc_control",
    )
    return {"status": "cancelled"}


@router.get("/apps")
async def list_pc_apps(ctx: AuthContext = Depends(get_auth_context)) -> dict[str, object]:
    """List installed Start Menu/Desktop apps and currently open windows on the host."""
    apps = sorted(discover_installed_apps().keys())
    open_windows = list_open_windows()
    return {"apps": apps[:150], "open_windows": open_windows}


@router.post("/action")
async def run_pc_action(
    payload: PcActionRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Execute a PC action (apps, YouTube, music, mouse, keyboard)."""
    if ctx.user.emergency_stop:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail={"code": "EMERGENCY_STOP_ACTIVE", "message": "PC actions blocked by emergency stop."},
        )

    if payload.action == "launch_app":
        res = launch_application(payload.target)
    elif payload.action == "close_app":
        res = close_application(payload.target)
    elif payload.action == "play_youtube":
        res = play_youtube(payload.target)
    elif payload.action == "play_music":
        res = play_music(payload.target)
    elif payload.action == "mouse_move":
        res = move_mouse_relative(payload.dx, payload.dy)
    elif payload.action == "mouse_click":
        res = mouse_click(payload.target or "left")
    elif payload.action == "keyboard_type":
        res = send_keyboard_input(text=payload.target)
    elif payload.action == "keyboard_key":
        res = send_keyboard_input(special_key=payload.target)
    elif payload.action == "handoff_to_pc":
        import webbrowser
        webbrowser.open("http://localhost:1420/")
        res = {"ok": True, "action": "handoff_to_pc", "message": f"System dipindahkan ke PC ({payload.target})."}
    else:
        res = send_media_key(payload.target or "play_pause")

    await record_audit_event(
        db,
        action=f"pc.action.{payload.action}",
        outcome="success" if res.get("ok") else "failure",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="pc_control",
        resource=payload.target,
    )
    return res
