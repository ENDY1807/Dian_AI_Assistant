import asyncio
from contextlib import asynccontextmanager, suppress
import ctypes
import os
from pathlib import Path
import platform
import secrets
import subprocess
import sys
import time
from typing import Any
import webbrowser

# Ensure pythonw.exe (windowless) does not crash uvicorn logging when stdout/stderr are None.
if sys.stdout is None:
    sys.stdout = open(os.devnull, "w", encoding="utf-8")
if sys.stderr is None:
    sys.stderr = open(os.devnull, "w", encoding="utf-8")

import httpx
import psutil
from fastapi import Depends, FastAPI, HTTPException, status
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

ALLOWED_APPS: dict[str, list[str]] = {
    "chrome": ["cmd", "/c", "start", "", "chrome"],
    "edge": ["cmd", "/c", "start", "", "msedge"],
    "opera": ["cmd", "/c", "start", "", "opera"],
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
    "opera": "opera.exe",
    "notepad": "notepad.exe",
    "calc": "CalculatorApp.exe",
    "calculator": "CalculatorApp.exe",
    "vscode": "Code.exe",
    "spotify": "Spotify.exe",
    "discord": "Discord.exe",
}


def _execute_windows_power(action: str) -> None:
    if platform.system() != "Windows":
        return
    if action == "shutdown":
        subprocess.Popen(["shutdown", "/s", "/t", "5"])
    elif action == "restart":
        subprocess.Popen(["shutdown", "/r", "/t", "5"])
    elif action == "sleep":
        subprocess.Popen(["rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0"])


def _discover_start_menu_apps() -> dict[str, str]:
    """Scan Windows Start Menu shortcuts (.lnk) so DIAN can launch any installed app."""
    if platform.system() != "Windows":
        return {}
    roots = [
        Path(os.environ.get("PROGRAMDATA", r"C:\ProgramData"))
        / "Microsoft"
        / "Windows"
        / "Start Menu"
        / "Programs",
        Path(os.environ.get("APPDATA", ""))
        / "Microsoft"
        / "Windows"
        / "Start Menu"
        / "Programs",
    ]
    apps: dict[str, str] = {}
    for root in roots:
        if not root.exists():
            continue
        for lnk in root.rglob("*.lnk"):
            name = lnk.stem.strip()
            lowered = name.lower()
            if not name or "uninstall" in lowered or "readme" in lowered:
                continue
            apps.setdefault(lowered, str(lnk))
    return apps


_START_MENU_CACHE: dict[str, str] = _discover_start_menu_apps()
_CUSTOM_APPS_CACHE: dict[str, str] = {}

_IGNORED_WINDOW_EXES = {
    "textinputhost.exe",
    "applicationframehost.exe",
    "shellexperiencehost.exe",
    "startmenuexperiencehost.exe",
    "searchhost.exe",
    "systemsettings.exe",
    "lockapp.exe",
    "nvidia overlay.exe",
}

_FRIENDLY_APP_NAMES: dict[str, str] = {
    "chrome": "Google Chrome",
    "msedge": "Microsoft Edge",
    "opera": "Opera",
    "brave": "Brave",
    "firefox": "Firefox",
    "code": "VS Code",
    "auralys": "Auralys",
    "spotify": "Spotify",
    "discord": "Discord",
    "whatsapp": "WhatsApp",
    "explorer": "File Explorer",
    "notepad": "Notepad",
    "obs64": "OBS Studio",
    "steam": "Steam",
    "vlc": "VLC Player",
    "windowsterminal": "Terminal",
    "powershell": "PowerShell",
    "cmd": "Command Prompt",
    "antigravity": "Antigravity",
}


def _get_running_apps() -> list[dict[str, str]]:
    """Return only visible top-level desktop applications (excluding background processes)."""
    if platform.system() != "Windows":
        return []

    user32 = ctypes.windll.user32
    seen_exes: set[str] = set()
    apps: list[dict[str, str]] = []

    WNDENUMPROC = ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)

    def _enum_cb(hwnd: int, _lparam: int) -> bool:
        if not user32.IsWindowVisible(hwnd):
            return True
        length = user32.GetWindowTextLengthW(hwnd)
        if length <= 0:
            return True
        buf = ctypes.create_unicode_buffer(length + 1)
        user32.GetWindowTextW(hwnd, buf, length + 1)
        title = buf.value.strip()
        if not title or title in {"Program Manager", "Settings"}:
            return True

        pid = ctypes.c_ulong()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if not pid.value:
            return True
        try:
            exe_name = psutil.Process(pid.value).name()
        except Exception:
            return True

        lower_exe = exe_name.lower()
        if lower_exe in _IGNORED_WINDOW_EXES:
            return True
        stem = lower_exe[:-4] if lower_exe.endswith(".exe") else lower_exe
        if stem in seen_exes:
            return True
        seen_exes.add(stem)
        friendly = _FRIENDLY_APP_NAMES.get(stem, stem.capitalize())
        apps.append({"name": friendly, "exe": stem, "title": title[:60]})
        return True

    user32.EnumWindows(WNDENUMPROC(_enum_cb), 0)
    return apps[:15]


def _focus_window_by_exe(exe_stem: str) -> bool:
    if platform.system() != "Windows":
        return False
    user32 = ctypes.windll.user32
    found_hwnd: list[int] = []
    WNDENUMPROC = ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)

    def _cb(hwnd: int, _lp: int) -> bool:
        if not user32.IsWindowVisible(hwnd) or user32.GetWindowTextLengthW(hwnd) <= 0:
            return True
        pid = ctypes.c_ulong()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        try:
            pname = psutil.Process(pid.value).name().lower()
            if exe_stem.lower() in pname:
                found_hwnd.append(hwnd)
                return False
        except Exception:
            pass
        return True

    user32.EnumWindows(WNDENUMPROC(_cb), 0)
    if found_hwnd:
        hwnd = found_hwnd[0]
        user32.ShowWindow(hwnd, 9)  # SW_RESTORE
        user32.SetForegroundWindow(hwnd)
        return True
    return False


def _execute_windows_app_action(action: str, payload: dict[str, Any]) -> None:
    if platform.system() != "Windows":
        return
    target = str(payload.get("target", "")).strip()
    key = target.lower()

    if action in {"open_app", "open_any_app"}:
        cmd = ALLOWED_APPS.get(key)
        if cmd:
            subprocess.Popen(cmd, shell=False)
            return
        custom_target = _CUSTOM_APPS_CACHE.get(key)
        if custom_target:
            ct_lower = custom_target.lower()
            if ct_lower in ALLOWED_APPS:
                subprocess.Popen(ALLOWED_APPS[ct_lower], shell=False)
                return
            if Path(custom_target).exists():
                os.startfile(custom_target)
                return
            key = ct_lower
        global _START_MENU_CACHE
        if not _START_MENU_CACHE:
            _START_MENU_CACHE = _discover_start_menu_apps()
        exact = _START_MENU_CACHE.get(key)
        if exact:
            os.startfile(exact)
            return
        matches = [path for name, path in _START_MENU_CACHE.items() if key in name]
        if matches:
            os.startfile(matches[0])
            return
        raise ValueError(f"Aplikasi '{target}' tidak ditemukan di Start Menu.")
    elif action == "open_url":
        if not (key.startswith("http://") or key.startswith("https://")):
            raise ValueError("URL must start with http:// or https://")
        browser = str(payload.get("browser", "default")).strip().lower()
        browser_exe = {"chrome": "chrome", "edge": "msedge", "opera": "opera"}.get(browser)
        if browser_exe:
            try:
                subprocess.Popen(["cmd", "/c", "start", "", browser_exe, target], shell=False)
                return
            except Exception:
                pass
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


def _type_unicode_text(text: str) -> None:
    user32 = ctypes.windll.user32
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
        time.sleep(0.01)


def _press_combo(ctrl: bool, vk_key: int) -> None:
    user32 = ctypes.windll.user32
    if ctrl:
        user32.keybd_event(0x11, 0, 0, 0)  # VK_CONTROL
    user32.keybd_event(vk_key, 0, 0, 0)
    user32.keybd_event(vk_key, 0, 0x0002, 0)
    if ctrl:
        user32.keybd_event(0x11, 0, 0x0002, 0)


def _execute_search_and_play(payload: dict[str, Any]) -> None:
    if platform.system() != "Windows":
        return
    app_name = str(payload.get("app_name", "")).strip()
    query = str(payload.get("query", "")).strip()
    shortcut = str(payload.get("shortcut", "ctrl+k")).lower()
    if not app_name or not query:
        return
    if _focus_window_by_exe(app_name):
        time.sleep(0.5)
    else:
        _execute_windows_app_action("open_any_app", {"target": app_name})
        time.sleep(2.5)
    # Ctrl+F (0x46) or Ctrl+K (0x4B) to focus in-app search bar
    vk_letter = 0x4B if "k" in shortcut else 0x46
    _press_combo(True, vk_letter)
    time.sleep(0.35)
    _type_unicode_text(query)
    time.sleep(0.35)
    _press_combo(False, 0x0D)  # Enter


def _execute_write_pc_file(payload: dict[str, Any]) -> None:
    rel = str(payload.get("relative_path", "")).strip().lstrip("/\\")
    content = str(payload.get("content", ""))
    if not rel or ".." in rel:
        raise ValueError("Invalid relative path")
    base_dir = Path(r"D:\Coding\DIAN_Projects").resolve()
    target = (base_dir / rel).resolve()
    if base_dir not in target.parents and target != base_dir:
        raise ValueError("Path escapes workspace")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8")


def _execute_approved_command(payload: dict[str, Any]) -> None:
    if platform.system() != "Windows":
        return
    command = str(payload.get("command", "")).strip()
    if not command:
        return
    blocked = ("format ", "diskpart", "rm -rf", "del /s", "rd /s", "bcdedit")
    if any(b in command.lower() for b in blocked):
        return
    subprocess.Popen(
        ["powershell", "-NoProfile", "-Command", command],
        shell=False,
    )


async def _supabase_heartbeat_loop() -> None:
    url = settings.supabase_api_url.strip().rstrip("/")
    token = settings.supabase_api_token.strip()
    if not url or not token:
        return

    installed_names = sorted(_START_MENU_CACHE.keys())[:120]
    async with httpx.AsyncClient(timeout=8.0) as client:
        while True:
            try:
                payload: dict[str, Any] = {
                    "pc_name": settings.pc_name,
                    "metrics": metrics(),
                    "notifications": notifications(),
                    "installed_apps": installed_names,
                    "running_apps": _get_running_apps(),
                }
                resp = await client.post(
                    f"{url}/pc/heartbeat",
                    headers={"Authorization": f"Bearer {token}"},
                    json=payload,
                )
                if resp.status_code == 200:
                    data = resp.json()
                    custom = data.get("custom_apps")
                    if isinstance(custom, dict):
                        _CUSTOM_APPS_CACHE.clear()
                        _CUSTOM_APPS_CACHE.update(
                            {str(k).lower(): str(v) for k, v in custom.items()}
                        )
                    for cmd in data.get("commands", []):
                        act = str(cmd.get("action", "")).lower()
                        cmd_payload = cmd.get("payload") or {}
                        if act in {"shutdown", "restart", "sleep"}:
                            _execute_windows_power(act)
                        elif act in {
                            "open_app",
                            "open_any_app",
                            "open_url",
                            "media_control",
                            "close_app",
                        }:
                            try:
                                _execute_windows_app_action(act, cmd_payload)
                            except Exception:
                                pass
                        elif act == "app_search_and_play":
                            try:
                                await asyncio.to_thread(
                                    _execute_search_and_play, cmd_payload
                                )
                            except Exception:
                                pass
                        elif act == "write_pc_file":
                            try:
                                _execute_write_pc_file(cmd_payload)
                            except Exception:
                                pass
                        elif act == "run_pc_command":
                            try:
                                _execute_approved_command(cmd_payload)
                            except Exception:
                                pass
            except Exception:
                pass
            await asyncio.sleep(2.5)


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
        "cpu_percent": psutil.cpu_percent(interval=0.1),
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
