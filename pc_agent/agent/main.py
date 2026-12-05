import asyncio
import base64
from contextlib import asynccontextmanager, suppress
import ctypes
from io import BytesIO
import platform
import secrets
import subprocess
import time
from typing import Any
import webbrowser

import httpx
import mss
from PIL import Image, ImageGrab
import psutil
from fastapi import Depends, FastAPI, HTTPException, Response, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel
from pydantic_settings import BaseSettings, SettingsConfigDict


class AgentSettings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    pc_agent_host: str = "0.0.0.0"
    pc_agent_port: int = 8765
    pc_agent_token: str = ""
    pc_name: str = "Dell OptiPlex 3080"
    supabase_api_url: str = ""
    supabase_api_token: str = ""


settings = AgentSettings()
bearer = HTTPBearer(auto_error=False)


def _execute_windows_power(action: str) -> None:
    if platform.system() != "Windows":
        return
    if action == "shutdown":
        subprocess.Popen(["shutdown", "/s", "/t", "5"])
    elif action == "restart":
        subprocess.Popen(["shutdown", "/r", "/t", "5"])
    elif action == "sleep":
        subprocess.Popen(["rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0"])


ALLOWED_APPS: dict[str, list[str]] = {
    "chrome": ["cmd", "/c", "start", "", "chrome"],
    "edge": ["cmd", "/c", "start", "", "msedge"],
    "notepad": ["notepad.exe"],
    "calc": ["calc.exe"],
    "calculator": ["calc.exe"],
    "explorer": ["explorer.exe"],
    "vscode": ["cmd", "/c", "start", "", "code"],
    "spotify": ["cmd", "/c", "start", "", "spotify:"],
    "whatsapp": ["cmd", "/c", "start", "", "whatsapp:"],
    "discord": ["cmd", "/c", "start", "", "discord:"],
    "settings": ["cmd", "/c", "start", "", "ms-settings:"],
    "taskmgr": ["taskmgr.exe"],
}

ALLOWED_CLOSE_PROCS: dict[str, str] = {
    "chrome": "chrome.exe",
    "edge": "msedge.exe",
    "notepad": "notepad.exe",
    "calc": "CalculatorApp.exe",
    "calculator": "CalculatorApp.exe",
    "vscode": "Code.exe",
    "spotify": "Spotify.exe",
    "discord": "Discord.exe",
}


def _execute_windows_app_action(action: str, payload: dict[str, Any]) -> None:
    if platform.system() != "Windows":
        return
    target = str(payload.get("target", "")).strip()
    key = target.lower()

    if action == "open_app":
        cmd = ALLOWED_APPS.get(key)
        if not cmd:
            raise ValueError(f"App '{target}' is not in the allowed whitelist.")
        subprocess.Popen(cmd, shell=False)
    elif action == "open_url":
        if not (key.startswith("http://") or key.startswith("https://")):
            raise ValueError("URL must start with http:// or https://")
        webbrowser.open(target)
    elif action == "close_app":
        proc = ALLOWED_CLOSE_PROCS.get(key)
        if not proc:
            raise ValueError(f"Process '{target}' is not in the allowed whitelist.")
        subprocess.Popen(["taskkill", "/IM", proc, "/F"], shell=False)
    elif action == "media_control":
        vk_map = {
            "volume_mute": 0xAD,
            "volume_down": 0xAE,
            "volume_up": 0xAF,
            "next_track": 0xB0,
            "prev_track": 0xB1,
            "play_pause": 0xB3,
        }
        vk = vk_map.get(key)
        if vk is None:
            raise ValueError(f"Media control '{target}' not allowed.")
        user32 = ctypes.windll.user32
        repeat = 3 if key in {"volume_up", "volume_down"} else 1
        for _ in range(repeat):
            user32.keybd_event(vk, 0, 0, 0)
            user32.keybd_event(vk, 0, 0x0002, 0)


def _execute_windows_input(action: str, payload: dict[str, Any]) -> None:
    if platform.system() != "Windows":
        return
    user32 = ctypes.windll.user32
    if action in {"click", "right_click", "double_click"}:
        x_ratio = max(0.0, min(1.0, float(payload.get("x_ratio", 0.5))))
        y_ratio = max(0.0, min(1.0, float(payload.get("y_ratio", 0.5))))
        screen_w = user32.GetSystemMetrics(0)
        screen_h = user32.GetSystemMetrics(1)
        x = int(x_ratio * screen_w)
        y = int(y_ratio * screen_h)
        user32.SetCursorPos(x, y)
        if action == "right_click":
            user32.mouse_event(0x0008, 0, 0, 0, 0)  # RIGHTDOWN
            user32.mouse_event(0x0010, 0, 0, 0, 0)  # RIGHTUP
        elif action == "double_click":
            for _ in range(2):
                user32.mouse_event(0x0002, 0, 0, 0, 0)  # LEFTDOWN
                user32.mouse_event(0x0004, 0, 0, 0, 0)  # LEFTUP
        else:
            user32.mouse_event(0x0002, 0, 0, 0, 0)
            user32.mouse_event(0x0004, 0, 0, 0, 0)
    elif action == "key_enter":
        user32.keybd_event(0x0D, 0, 0, 0)
        user32.keybd_event(0x0D, 0, 0x0002, 0)
    elif action == "key_backspace":
        user32.keybd_event(0x08, 0, 0, 0)
        user32.keybd_event(0x08, 0, 0x0002, 0)
    elif action == "type_text":
        text = str(payload.get("text", ""))
        for ch in text:
            vk = user32.VkKeyScanW(ord(ch))
            if vk == -1:
                continue
            shift = (vk & 0x0100) != 0
            key_code = vk & 0xFF
            if shift:
                user32.keybd_event(0x10, 0, 0, 0)
            user32.keybd_event(key_code, 0, 0, 0)
            user32.keybd_event(key_code, 0, 0x0002, 0)
            if shift:
                user32.keybd_event(0x10, 0, 0x0002, 0)


def _capture_screen_jpeg() -> bytes:
    img: Image.Image | None = None
    try:
        with mss.mss() as sct:
            monitor = sct.monitors[1] if len(sct.monitors) > 1 else sct.monitors[0]
            shot = sct.grab(monitor)
            img = Image.frombytes("RGB", shot.size, shot.rgb)
    except Exception:
        img = ImageGrab.grab()

    if img.width > 960:
        ratio = 960 / img.width
        img = img.resize(
            (960, max(1, int(img.height * ratio))),
            Image.Resampling.BILINEAR,
        )
    buf = BytesIO()
    img.save(buf, format="JPEG", quality=55, optimize=True)
    return buf.getvalue()


async def _supabase_heartbeat_loop() -> None:
    url = settings.supabase_api_url.strip().rstrip("/")
    token = settings.supabase_api_token.strip()
    if not url or not token:
        return

    watch_screen = False
    async with httpx.AsyncClient(timeout=8.0) as client:
        while True:
            try:
                payload: dict[str, Any] = {
                    "pc_name": settings.pc_name,
                    "metrics": metrics(),
                    "notifications": notifications(),
                }
                if watch_screen:
                    jpeg_bytes = await asyncio.to_thread(_capture_screen_jpeg)
                    payload["screen_base64"] = base64.b64encode(jpeg_bytes).decode(
                        "ascii"
                    )

                resp = await client.post(
                    f"{url}/pc/heartbeat",
                    headers={"Authorization": f"Bearer {token}"},
                    json=payload,
                )
                if resp.status_code == 200:
                    data = resp.json()
                    watch_screen = bool(data.get("watch_screen", False))
                    for cmd in data.get("commands", []):
                        act = str(cmd.get("action", "")).lower()
                        cmd_payload = cmd.get("payload") or {}
                        if act in {"shutdown", "restart", "sleep"}:
                            _execute_windows_power(act)
                        elif act in {"open_app", "open_url", "media_control", "close_app"}:
                            try:
                                _execute_windows_app_action(act, cmd_payload)
                            except Exception:
                                pass
                        elif act in {
                            "click",
                            "right_click",
                            "double_click",
                            "type_text",
                            "key_enter",
                            "key_backspace",
                        }:
                            _execute_windows_input(act, cmd_payload)
            except Exception:
                pass
            await asyncio.sleep(2.0 if watch_screen else 3.0)


@asynccontextmanager
async def lifespan(app: FastAPI):
    task = asyncio.create_task(_supabase_heartbeat_loop())
    try:
        yield
    finally:
        task.cancel()
        with suppress(asyncio.CancelledError):
            await task


app = FastAPI(title="DIAN PC Agent", version="1.0.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


def verify_token(credentials: HTTPAuthorizationCredentials | None = Depends(bearer)) -> None:
    expected = settings.pc_agent_token.strip()
    if not expected:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="PC_AGENT_TOKEN not configured.",
        )
    if credentials is None or not secrets.compare_digest(credentials.credentials, expected):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Unauthorized")


class PowerRequest(BaseModel):
    action: str
    confirmed: bool = False


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "online", "host": platform.node(), "os": platform.system()}


@app.get("/metrics", dependencies=[Depends(verify_token)])
def metrics() -> dict[str, Any]:
    vm = psutil.virtual_memory()
    disk = psutil.disk_usage("C:\\" if platform.system() == "Windows" else "/")
    boot_ts = psutil.boot_time()
    uptime_seconds = max(0, int(time.time() - boot_ts))
    net = psutil.net_io_counters()

    temps: dict[str, float] = {}
    if hasattr(psutil, "sensors_temperatures"):
        try:
            raw_temps = psutil.sensors_temperatures() or {}
            for name, entries in raw_temps.items():
                if entries:
                    temps[name] = entries[0].current
        except Exception:
            pass

    return {
        "hostname": platform.node(),
        "os": f"{platform.system()} {platform.release()}",
        "cpu_percent": psutil.cpu_percent(interval=0.2),
        "ram_percent": vm.percent,
        "ram_used_gb": round(vm.used / (1024**3), 2),
        "ram_total_gb": round(vm.total / (1024**3), 2),
        "disk_percent": disk.percent,
        "disk_free_gb": round(disk.free / (1024**3), 2),
        "disk_total_gb": round(disk.total / (1024**3), 2),
        "uptime_seconds": uptime_seconds,
        "bytes_sent_mb": round(net.bytes_sent / (1024**2), 2),
        "bytes_recv_mb": round(net.bytes_recv / (1024**2), 2),
        "temperatures": temps,
    }


@app.get("/notifications", dependencies=[Depends(verify_token)])
def notifications() -> list[dict[str, Any]]:
    alerts: list[dict[str, Any]] = []
    cpu = psutil.cpu_percent(interval=0.1)
    vm = psutil.virtual_memory()
    disk = psutil.disk_usage("C:\\" if platform.system() == "Windows" else "/")

    if cpu >= 85:
        alerts.append(
            {
                "id": "high-cpu",
                "level": "warning",
                "title": "CPU Tinggi",
                "message": f"Penggunaan CPU mencapai {cpu:.1f}%",
            }
        )
    if vm.percent >= 85:
        alerts.append(
            {
                "id": "high-ram",
                "level": "warning",
                "title": "RAM Hampir Penuh",
                "message": f"Penggunaan RAM mencapai {vm.percent:.1f}%",
            }
        )
    if disk.percent >= 90:
        alerts.append(
            {
                "id": "low-disk",
                "level": "error",
                "title": "Storage Hampir Penuh",
                "message": f"Disk terpakai {disk.percent:.1f}%",
            }
        )
    if not alerts:
        alerts.append(
            {
                "id": "pc-healthy",
                "level": "info",
                "title": f"{platform.node()} Normal",
                "message": f"CPU {cpu:.0f}% • RAM {vm.percent:.0f}% • Disk {disk.percent:.0f}%",
            }
        )
    return alerts


@app.get("/screen", dependencies=[Depends(verify_token)])
def screen_capture() -> Response:
    try:
        jpeg_bytes = _capture_screen_jpeg()
        return Response(content=jpeg_bytes, media_type="image/jpeg")
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail=f"Screen capture unavailable (session locked or non-interactive): {exc}",
        ) from exc


class InputRequest(BaseModel):
    action: str
    payload: dict[str, Any] = {}


@app.post("/input", dependencies=[Depends(verify_token)])
def input_action(req: InputRequest) -> dict[str, str]:
    act = req.action.strip().lower()
    if act not in {
        "click",
        "right_click",
        "double_click",
        "type_text",
        "key_enter",
        "key_backspace",
    }:
        raise HTTPException(status_code=400, detail="Input action not allowed.")
    _execute_windows_input(act, req.payload)
    return {"status": "ok", "action": act}


@app.post("/power", dependencies=[Depends(verify_token)])
def power_action(payload: PowerRequest) -> dict[str, Any]:
    if not payload.confirmed:
        raise HTTPException(status_code=400, detail="Explicit confirmation required.")
    action = payload.action.strip().lower()
    if action not in {"shutdown", "restart", "sleep"}:
        raise HTTPException(status_code=400, detail="Action not allowed.")
    if platform.system() != "Windows":
        raise HTTPException(status_code=501, detail="Power actions only supported on Windows.")

    _execute_windows_power(action)
    return {"status": "scheduled", "action": action}
