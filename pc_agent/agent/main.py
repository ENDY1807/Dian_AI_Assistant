import asyncio
import base64
from contextlib import asynccontextmanager, suppress
import ctypes
from ctypes import wintypes
import io
import os
from pathlib import Path
import platform
import secrets
import subprocess
import sys
import threading
import time
from typing import Any
import webbrowser

# Ensure pythonw.exe (windowless) does not crash uvicorn logging when stdout/stderr are None.
if sys.stdout is None:
    sys.stdout = open(os.devnull, "w", encoding="utf-8")
if sys.stderr is None:
    sys.stderr = open(os.devnull, "w", encoding="utf-8")

import httpx
import mss
from PIL import Image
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
    """Scan Windows Start Menu, Desktop, and Game folders so DIAN can launch any app or game."""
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
        Path.home() / "Desktop",
        Path(os.environ.get("PUBLIC", r"C:\Users\Public")) / "Desktop",
    ]
    apps: dict[str, str] = {}
    for root in roots:
        if not root.exists():
            continue
        for ext in ("*.lnk", "*.url"):
            for item in root.rglob(ext):
                name = item.stem.strip()
                lowered = name.lower()
                if not name or "uninstall" in lowered or "readme" in lowered:
                    continue
                apps.setdefault(lowered, str(item))

    # Also discover Steam / standalone PC games
    game_roots = [
        Path(r"C:\Program Files (x86)\Steam\steamapps\common"),
        Path(r"D:\SteamLibrary\steamapps\common"),
        Path(r"D:\Games"),
        Path(r"C:\Games"),
    ]
    for groot in game_roots:
        if not groot.exists():
            continue
        for folder in groot.iterdir():
            if not folder.is_dir():
                continue
            exes = [
                e for e in folder.glob("*.exe")
                if not any(b in e.name.lower() for b in ("unins", "crash", "redist", "setup", "helper"))
            ]
            if exes:
                apps.setdefault(folder.name.strip().lower(), str(exes[0]))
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


def _capture_screen_base64(max_width: int = 1024, quality: int = 55) -> str:
    """Capture primary monitor and encode as a lightweight JPEG base64 string."""
    try:
        with mss.mss() as sct:
            monitor = sct.monitors[1] if len(sct.monitors) > 1 else sct.monitors[0]
            raw = sct.grab(monitor)
            img = Image.frombytes("RGB", raw.size, raw.bgra, "raw", "BGRX")
    except Exception:
        from PIL import ImageGrab

        img = ImageGrab.grab().convert("RGB")
    if img.width > max_width:
        ratio = max_width / float(img.width)
        new_h = max(1, int(img.height * ratio))
        img = img.resize((max_width, new_h), Image.Resampling.BILINEAR)
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=quality, optimize=True)
    return base64.b64encode(buf.getvalue()).decode("ascii")


def _get_screen_size() -> tuple[int, int]:
    user32 = ctypes.windll.user32
    return max(1, int(user32.GetSystemMetrics(0))), max(1, int(user32.GetSystemMetrics(1)))


def _resolve_xy(payload: dict[str, Any], x_key: str = "x", y_key: str = "y") -> tuple[int, int]:
    sw, sh = _get_screen_size()
    rx = float(payload.get(x_key, 0.5))
    ry = float(payload.get(y_key, 0.5))
    if 0.0 <= rx <= 1.0 and 0.0 <= ry <= 1.0:
        return int(rx * sw), int(ry * sh)
    return int(rx), int(ry)


class _MOUSEINPUT(ctypes.Structure):
    _fields_ = [
        ("dx", wintypes.LONG),
        ("dy", wintypes.LONG),
        ("mouseData", wintypes.DWORD),
        ("dwFlags", wintypes.DWORD),
        ("time", wintypes.DWORD),
        ("dwExtraInfo", ctypes.c_size_t),
    ]


class _KEYBDINPUT(ctypes.Structure):
    _fields_ = [
        ("wVk", wintypes.WORD),
        ("wScan", wintypes.WORD),
        ("dwFlags", wintypes.DWORD),
        ("time", wintypes.DWORD),
        ("dwExtraInfo", ctypes.c_size_t),
    ]


class _INPUT_UNION(ctypes.Union):
    _fields_ = [("mi", _MOUSEINPUT), ("ki", _KEYBDINPUT)]


class _INPUT(ctypes.Structure):
    _fields_ = [("type", wintypes.DWORD), ("union", _INPUT_UNION)]


def _send_scancode_key(vk: int, hold_ms: int = 80) -> None:
    """Press and hold a key using hardware scan codes so DirectX/3D games recognize it."""
    user32 = ctypes.windll.user32
    KEYEVENTF_SCANCODE = 0x0008
    KEYEVENTF_KEYUP = 0x0002
    scan = user32.MapVirtualKeyW(vk, 0)
    down = _INPUT(
        type=1,
        union=_INPUT_UNION(
            ki=_KEYBDINPUT(wVk=vk, wScan=scan, dwFlags=KEYEVENTF_SCANCODE, time=0, dwExtraInfo=0)
        ),
    )
    up = _INPUT(
        type=1,
        union=_INPUT_UNION(
            ki=_KEYBDINPUT(
                wVk=vk,
                wScan=scan,
                dwFlags=KEYEVENTF_SCANCODE | KEYEVENTF_KEYUP,
                time=0,
                dwExtraInfo=0,
            )
        ),
    )
    user32.SendInput(1, ctypes.byref(down), ctypes.sizeof(_INPUT))
    time.sleep(max(0.03, min(4.0, hold_ms / 1000.0)))
    user32.SendInput(1, ctypes.byref(up), ctypes.sizeof(_INPUT))


def _mouse_move_rel(dx: int, dy: int) -> None:
    """Relative mouse movement via SendInput MOUSEEVENTF_MOVE (works in 3D games)."""
    user32 = ctypes.windll.user32
    inp = _INPUT(
        type=0,
        union=_INPUT_UNION(
            mi=_MOUSEINPUT(dx=dx, dy=dy, mouseData=0, dwFlags=0x0001, time=0, dwExtraInfo=0)
        ),
    )
    user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(_INPUT))


def _type_unicode_text(
    text: str,
    delay_ms: int = 12,
    use_scancode: bool = False,
) -> None:
    """Type text reliably using hardware scan codes (for games) or KEYEVENTF_UNICODE."""
    if not text:
        return
    user32 = ctypes.windll.user32
    KEYEVENTF_UNICODE = 0x0004
    KEYEVENTF_KEYUP = 0x0002
    delay_s = max(0.005, min(0.25, delay_ms / 1000.0))

    for ch in text:
        if ch == "\n":
            _send_scancode_key(0x0D, hold_ms=18) if use_scancode else _press_combo(False, 0x0D)
            time.sleep(delay_s)
            continue

        if use_scancode and ("a" <= ch <= "z" or "0" <= ch <= "9" or ch == " "):
            vk = 0x20 if ch == " " else ord(ch.upper())
            _send_scancode_key(vk, hold_ms=16)
            time.sleep(delay_s)
            continue

        code = ord(ch)
        down = _INPUT(
            type=1,
            union=_INPUT_UNION(
                ki=_KEYBDINPUT(wVk=0, wScan=code, dwFlags=KEYEVENTF_UNICODE, time=0, dwExtraInfo=0)
            ),
        )
        up = _INPUT(
            type=1,
            union=_INPUT_UNION(
                ki=_KEYBDINPUT(
                    wVk=0,
                    wScan=code,
                    dwFlags=KEYEVENTF_UNICODE | KEYEVENTF_KEYUP,
                    time=0,
                    dwExtraInfo=0,
                )
            ),
        )
        arr = (_INPUT * 2)(down, up)
        user32.SendInput(2, arr, ctypes.sizeof(_INPUT))
        time.sleep(delay_s)


def _press_combo(ctrl: bool, vk_key: int, alt: bool = False, shift: bool = False) -> None:
    user32 = ctypes.windll.user32
    if ctrl:
        user32.keybd_event(0x11, 0, 0, 0)  # VK_CONTROL
    if alt:
        user32.keybd_event(0x12, 0, 0, 0)  # VK_MENU
    if shift:
        user32.keybd_event(0x10, 0, 0, 0)  # VK_SHIFT
    user32.keybd_event(vk_key, 0, 0, 0)
    user32.keybd_event(vk_key, 0, 0x0002, 0)
    if shift:
        user32.keybd_event(0x10, 0, 0x0002, 0)
    if alt:
        user32.keybd_event(0x12, 0, 0x0002, 0)
    if ctrl:
        user32.keybd_event(0x11, 0, 0x0002, 0)


_VK_NAME_MAP: dict[str, int] = {
    "enter": 0x0D,
    "return": 0x0D,
    "backspace": 0x08,
    "esc": 0x1B,
    "escape": 0x1B,
    "tab": 0x09,
    "space": 0x20,
    "up": 0x26,
    "down": 0x28,
    "left": 0x25,
    "right": 0x27,
    "win": 0x5B,
    "delete": 0x2E,
    "del": 0x2E,
    "home": 0x24,
    "end": 0x23,
    "f1": 0x70,
    "f2": 0x71,
    "f3": 0x72,
    "f4": 0x73,
    "f5": 0x74,
    "f11": 0x7A,
    "play_pause": 0xB3,
    "next_track": 0xB0,
    "prev_track": 0xB1,
    "volume_up": 0xAF,
    "volume_down": 0xAE,
    "volume_mute": 0xAD,
}

INPUT_ACTIONS = {
    "click",
    "double_click",
    "right_click",
    "move",
    "scroll",
    "drag",
    "type_text",
    "key_enter",
    "key_backspace",
    "key_escape",
    "key_tab",
    "key_space",
    "key_up",
    "key_down",
    "key_left",
    "key_right",
    "key_win",
    "key_alt_tab",
    "key_combo",
    "key_hold",
    "key_press",
    "mouse_move_rel",
    "mouse_hold",
}


def _execute_input_action(action: str, payload: dict[str, Any]) -> None:
    """Execute remote mouse or keyboard input on Windows."""
    if platform.system() != "Windows":
        return
    user32 = ctypes.windll.user32
    MOUSEEVENTF_LEFTDOWN = 0x0002
    MOUSEEVENTF_LEFTUP = 0x0004
    MOUSEEVENTF_RIGHTDOWN = 0x0008
    MOUSEEVENTF_RIGHTUP = 0x0010
    MOUSEEVENTF_WHEEL = 0x0800

    if action == "click":
        if "x" in payload and "y" in payload:
            px, py = _resolve_xy(payload)
            user32.SetCursorPos(px, py)
            time.sleep(0.02)
        user32.mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
        user32.mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
    elif action == "double_click":
        if "x" in payload and "y" in payload:
            px, py = _resolve_xy(payload)
            user32.SetCursorPos(px, py)
            time.sleep(0.02)
        for _ in range(2):
            user32.mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
            user32.mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
            time.sleep(0.06)
    elif action == "right_click":
        if "x" in payload and "y" in payload:
            px, py = _resolve_xy(payload)
            user32.SetCursorPos(px, py)
            time.sleep(0.02)
        user32.mouse_event(MOUSEEVENTF_RIGHTDOWN, 0, 0, 0, 0)
        user32.mouse_event(MOUSEEVENTF_RIGHTUP, 0, 0, 0, 0)
    elif action == "move":
        if "dx" in payload or "dy" in payload:
            pt = wintypes.POINT()
            user32.GetCursorPos(ctypes.byref(pt))
            sw, sh = _get_screen_size()
            nx = max(0, min(sw - 1, pt.x + int(float(payload.get("dx", 0)))))
            ny = max(0, min(sh - 1, pt.y + int(float(payload.get("dy", 0)))))
            user32.SetCursorPos(nx, ny)
        else:
            px, py = _resolve_xy(payload)
            user32.SetCursorPos(px, py)
    elif action == "scroll":
        if "x" in payload and "y" in payload:
            px, py = _resolve_xy(payload)
            user32.SetCursorPos(px, py)
        delta = int(payload.get("delta", -3))
        user32.mouse_event(MOUSEEVENTF_WHEEL, 0, 0, delta * 120, 0)
    elif action == "drag":
        x1, y1 = _resolve_xy(payload, "x1", "y1")
        x2, y2 = _resolve_xy(payload, "x2", "y2")
        user32.SetCursorPos(x1, y1)
        time.sleep(0.03)
        user32.mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
        time.sleep(0.05)
        user32.SetCursorPos((x1 + x2) // 2, (y1 + y2) // 2)
        time.sleep(0.03)
        user32.SetCursorPos(x2, y2)
        time.sleep(0.03)
        user32.mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
    elif action == "type_text":
        _type_unicode_text(
            str(payload.get("text", "")),
            delay_ms=int(payload.get("delay_ms", 12)),
            use_scancode=bool(payload.get("scancode", False)),
        )
    elif action == "key_enter":
        _press_combo(False, 0x0D)
    elif action == "key_backspace":
        _press_combo(False, 0x08)
    elif action == "key_escape":
        _press_combo(False, 0x1B)
    elif action == "key_tab":
        _press_combo(False, 0x09)
    elif action == "key_space":
        _press_combo(False, 0x20)
    elif action == "key_up":
        _press_combo(False, 0x26)
    elif action == "key_down":
        _press_combo(False, 0x28)
    elif action == "key_left":
        _press_combo(False, 0x25)
    elif action == "key_right":
        _press_combo(False, 0x27)
    elif action == "key_win":
        _press_combo(False, 0x5B)
    elif action == "key_alt_tab":
        _press_combo(False, 0x09, alt=True)
    elif action == "key_combo":
        keys = [str(k).strip().lower() for k in (payload.get("keys") or []) if str(k).strip()]
        ctrl = "ctrl" in keys or "control" in keys
        alt = "alt" in keys
        shift = "shift" in keys
        main_keys = [k for k in keys if k not in {"ctrl", "control", "alt", "shift"}]
        if not main_keys:
            return
        k = main_keys[-1]
        vk = _VK_NAME_MAP.get(k)
        if vk is None and len(k) == 1:
            vk = ord(k.upper())
        if vk is not None:
            _press_combo(ctrl, vk, alt=alt, shift=shift)
    elif action in {"key_hold", "key_press"}:
        k = str(payload.get("key", "")).strip().lower()
        duration_ms = int(payload.get("duration_ms", 600 if action == "key_hold" else 80))
        vk = _VK_NAME_MAP.get(k)
        if vk is None and len(k) == 1:
            vk = ord(k.upper())
        if vk is not None:
            _send_scancode_key(vk, hold_ms=duration_ms)
    elif action == "mouse_move_rel":
        dx = int(float(payload.get("dx", 0)))
        dy = int(float(payload.get("dy", 0)))
        _mouse_move_rel(dx, dy)
    elif action == "mouse_hold":
        btn = str(payload.get("button", "left")).strip().lower()
        duration_ms = max(40, min(4000, int(payload.get("duration_ms", 500))))
        if "x" in payload and "y" in payload:
            px, py = _resolve_xy(payload)
            user32.SetCursorPos(px, py)
            time.sleep(0.02)
        down_flag = MOUSEEVENTF_RIGHTDOWN if btn == "right" else MOUSEEVENTF_LEFTDOWN
        up_flag = MOUSEEVENTF_RIGHTUP if btn == "right" else MOUSEEVENTF_LEFTUP
        user32.mouse_event(down_flag, 0, 0, 0, 0)
        time.sleep(duration_ms / 1000.0)
        user32.mouse_event(up_flag, 0, 0, 0, 0)


def _request_vision_plan(goal: str, screen_b64: str, step_idx: int, history: list[str]) -> dict[str, Any]:
    """Ask dian-api Gemini Vision for exact normalized UI actions to achieve goal."""
    url = settings.supabase_api_url.strip().rstrip("/")
    token = settings.supabase_api_token.strip()
    if not url or not token:
        return {"done": True, "actions": []}
    try:
        with httpx.Client(timeout=20.0) as client:
            resp = client.post(
                f"{url}/pc/vision-plan",
                headers={"Authorization": f"Bearer {token}"},
                json={
                    "goal": goal,
                    "screen_base64": screen_b64,
                    "step": step_idx,
                    "history": history[-6:],
                },
            )
            if resp.status_code == 200:
                data = resp.json()
                if isinstance(data, dict):
                    return data
    except Exception:
        pass
    return {"done": True, "actions": []}


def _execute_gui_task(payload: dict[str, Any]) -> None:
    """Multi-step Vision-guided UI automation so DIAN can perform any on-screen task."""
    if platform.system() != "Windows":
        return
    goal = str(payload.get("goal", "")).strip()
    app_name = str(payload.get("app_name", "")).strip()
    max_steps = max(1, min(8, int(payload.get("max_steps", 5))))
    delay_seconds = max(0.0, min(8.0, float(payload.get("delay_seconds", 0.0))))
    if not goal:
        return

    if delay_seconds > 0:
        time.sleep(delay_seconds)

    if app_name:
        lower_app = app_name.lower()
        if lower_app in {"youtube", "google", "browser", "web", "internet"}:
            for b in ("opera", "chrome", "msedge"):
                if _focus_window_by_exe(b):
                    time.sleep(0.4)
                    break
        elif _focus_window_by_exe(app_name):
            time.sleep(0.5)
        else:
            try:
                _execute_windows_app_action("open_any_app", {"target": app_name})
                time.sleep(2.5)
                _focus_window_by_exe(app_name)
                time.sleep(0.4)
            except Exception:
                pass

    history: list[str] = []
    for step_idx in range(1, max_steps + 1):
        screen_b64 = _capture_screen_base64(max_width=1280, quality=65)
        plan = _request_vision_plan(goal, screen_b64, step_idx, history)
        actions = plan.get("actions") or []
        if not isinstance(actions, list) or not actions:
            break
        for act_item in actions:
            if not isinstance(act_item, dict):
                continue
            act_name = str(act_item.get("action", "")).strip().lower()
            if act_name in INPUT_ACTIONS:
                _execute_input_action(act_name, act_item)
                history.append(f"step {step_idx}: {act_name} {act_item}")
                time.sleep(0.3)
            elif act_name == "wait":
                time.sleep(min(3.0, float(act_item.get("seconds", 1.0))))
        if plan.get("done"):
            break
        time.sleep(0.85)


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
        _focus_window_by_exe(app_name)
        time.sleep(0.4)

    # Ctrl+F (0x46) or Ctrl+K (0x4B) to focus in-app search bar
    vk_letter = 0x4B if "k" in shortcut else 0x46
    _press_combo(True, vk_letter)
    time.sleep(0.35)
    _press_combo(True, 0x41)  # Ctrl+A to clear previous search query
    time.sleep(0.1)
    _type_unicode_text(query)
    time.sleep(0.35)
    _press_combo(False, 0x0D)  # Enter
    time.sleep(1.3)

    # Use Vision-guided UI automation to actually click Play / double-click the first song result
    _execute_gui_task(
        {
            "app_name": app_name,
            "goal": (
                f"In {app_name}, search results for '{query}' should now be visible. "
                f"Click the Play button on the first matching song/track (or double-click the first song row) "
                f"so the song actually starts playing. If the search bar wasn't focused, click the search bar, type '{query}', press Enter, and play the first result. "
                f"Once playback is started, return done=true."
            ),
            "max_steps": 3,
        }
    )


_GAME_LOOP_STOP = threading.Event()
_LAST_TOOL_RESULT: dict[str, Any] | None = None
_FORCE_SCREEN_UPLOAD = False


def _execute_game_loop(payload: dict[str, Any]) -> None:
    """Continuous Vision-guided game playing loop using hardware scan-code inputs."""
    if platform.system() != "Windows":
        return
    _GAME_LOOP_STOP.clear()
    game_name = str(payload.get("game_name", "")).strip()
    goal = str(payload.get("goal", "")).strip()
    max_steps = max(1, min(25, int(payload.get("max_steps", 10))))
    duration_seconds = max(3.0, min(90.0, float(payload.get("duration_seconds", 25.0))))
    if not goal:
        return

    if game_name:
        if _focus_window_by_exe(game_name):
            time.sleep(0.5)
        else:
            try:
                _execute_windows_app_action("open_any_app", {"target": game_name})
                time.sleep(4.0)
                _focus_window_by_exe(game_name)
                time.sleep(0.5)
            except Exception:
                pass

    deadline = time.time() + duration_seconds
    history: list[str] = []

    # Step 0: Analyze the active game screen first so AI understands the genre, HUD, and controls
    init_screen = _capture_screen_base64(max_width=1024, quality=60)
    analysis_plan = _request_vision_plan(
        f"[ANALYZE GAME] Identify what game and mode is on screen right now (e.g. Roblox obby/tycoon/simulator/battle, menu, or gameplay), describe the visible targets/obstacles/HUD buttons, and state the best controls (WASD, Space, E, Click, mouse_move_rel). User goal: {goal}. Put your concise game analysis in 'reason' and optionally return initial actions.",
        init_screen,
        0,
        history,
    )
    game_analysis = str(analysis_plan.get("reason", "")).strip()
    if game_analysis:
        history.append(f"analysis: {game_analysis[:180]}")

    for act_item in (analysis_plan.get("actions") or []):
        if _GAME_LOOP_STOP.is_set() or time.time() >= deadline:
            break
        if isinstance(act_item, dict):
            act_name = str(act_item.get("action", "")).strip().lower()
            if act_name in INPUT_ACTIONS:
                _execute_input_action(act_name, act_item)
                history.append(f"s0:{act_name}")
                time.sleep(0.15)

    for step_idx in range(1, max_steps + 1):
        if _GAME_LOOP_STOP.is_set() or time.time() >= deadline:
            break
        screen_b64 = _capture_screen_base64(max_width=1024, quality=58)
        plan = _request_vision_plan(
            f"[GAME MODE] Game Analysis: {game_analysis or 'Active PC game'}. Goal: {goal}. "
            f"For typing games (Monkeytype, TypeRacer, Word Bomb, Roblox typing), read the exact active/next words on screen and emit {{\"action\": \"type_text\", \"text\": \"<exact text>\", \"scancode\": true, \"delay_ms\": 22}} (plus key_enter if needed). "
            f"For action/3D games, use key_hold (key, duration_ms), key_press (key), mouse_move_rel (dx, dy), mouse_hold (button, duration_ms), click (x, y).",
            screen_b64,
            step_idx,
            history,
        )
        actions = plan.get("actions") or []
        if not isinstance(actions, list) or not actions:
            if plan.get("done"):
                break
            time.sleep(0.4)
            continue
        for act_item in actions:
            if _GAME_LOOP_STOP.is_set() or time.time() >= deadline:
                break
            if not isinstance(act_item, dict):
                continue
            act_name = str(act_item.get("action", "")).strip().lower()
            if act_name in INPUT_ACTIONS:
                _execute_input_action(act_name, act_item)
                history.append(f"s{step_idx}:{act_name}")
                time.sleep(0.15)
            elif act_name == "wait":
                time.sleep(min(2.0, float(act_item.get("seconds", 0.5))))
        if plan.get("done"):
            break
        time.sleep(0.35)


def _execute_pc_explore(payload: dict[str, Any]) -> dict[str, Any]:
    """Explore files, directories, drives, or processes anywhere on the PC."""
    request_id = str(payload.get("request_id", "")).strip()
    op = str(payload.get("operation", "list_dir")).strip().lower()
    raw_path = str(payload.get("path", "")).strip()
    query = str(payload.get("query", "")).strip()

    try:
        if op == "list_dir":
            target = Path(raw_path).expanduser() if raw_path else Path.home() / "Desktop"
            if not target.exists():
                return {"request_id": request_id, "ok": False, "detail": f"Path tidak ditemukan: {target}"}
            entries = []
            for p in sorted(target.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower()))[:80]:
                entries.append({
                    "name": p.name,
                    "type": "dir" if p.is_dir() else "file",
                    "size_kb": round(p.stat().st_size / 1024, 1) if p.is_file() else None,
                })
            return {"request_id": request_id, "ok": True, "path": str(target), "entries": entries}

        elif op == "read_file":
            target = Path(raw_path).expanduser()
            if not target.is_file():
                return {"request_id": request_id, "ok": False, "detail": f"File tidak ditemukan: {target}"}
            text = target.read_text(encoding="utf-8", errors="replace")
            return {
                "request_id": request_id,
                "ok": True,
                "path": str(target),
                "content": text[:6000],
                "truncated": len(text) > 6000,
            }

        elif op == "search_files":
            root = Path(raw_path).expanduser() if raw_path else Path.home()
            if not root.exists():
                return {"request_id": request_id, "ok": False, "detail": f"Folder tidak ditemukan: {root}"}
            matches = []
            q_low = query.lower()
            for p in root.rglob("*"):
                if q_low in p.name.lower():
                    matches.append(str(p))
                    if len(matches) >= 40:
                        break
            return {"request_id": request_id, "ok": True, "matches": matches}

        elif op == "list_processes":
            procs = []
            for p in psutil.process_iter(["name", "memory_percent"]):
                try:
                    info = p.info
                    procs.append({"name": info["name"], "mem": round(info.get("memory_percent") or 0, 1)})
                except Exception:
                    pass
            procs.sort(key=lambda x: x["mem"], reverse=True)
            return {"request_id": request_id, "ok": True, "processes": procs[:35]}

        elif op == "list_drives":
            drives = [d.device for d in psutil.disk_partitions()]
            return {"request_id": request_id, "ok": True, "drives": drives}

        return {"request_id": request_id, "ok": False, "detail": f"Operasi '{op}' tidak dikenal."}
    except Exception as exc:
        return {"request_id": request_id, "ok": False, "detail": str(exc)}


def _execute_write_pc_file(payload: dict[str, Any]) -> None:
    raw = str(payload.get("relative_path", "")).strip()
    content = str(payload.get("content", ""))
    if not raw:
        raise ValueError("Path wajib diisi")
    p = Path(raw).expanduser()
    if p.is_absolute():
        target = p.resolve()
        lowered = str(target).lower()
        if lowered.startswith(r"c:\windows\system32") or lowered.startswith(r"c:\windows\syswow64"):
            raise ValueError("Protected Windows system path")
    else:
        rel = raw.lstrip("/\\")
        if ".." in rel:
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
    global _LAST_TOOL_RESULT, _FORCE_SCREEN_UPLOAD
    url = settings.supabase_api_url.strip().rstrip("/")
    token = settings.supabase_api_token.strip()
    if not url or not token:
        return

    installed_names = sorted(_START_MENU_CACHE.keys())[:150]
    watch_screen = False
    fast_next = False
    async with httpx.AsyncClient(timeout=10.0) as client:
        while True:
            try:
                m = metrics()
                if _LAST_TOOL_RESULT is not None:
                    m["last_tool_result"] = _LAST_TOOL_RESULT
                payload: dict[str, Any] = {
                    "pc_name": settings.pc_name,
                    "metrics": m,
                    "notifications": notifications(),
                    "installed_apps": installed_names,
                    "running_apps": _get_running_apps(),
                }
                if watch_screen or _FORCE_SCREEN_UPLOAD:
                    payload["screen_base64"] = await asyncio.to_thread(
                        _capture_screen_base64, 1280 if _FORCE_SCREEN_UPLOAD else 1024, 62 if _FORCE_SCREEN_UPLOAD else 52
                    )
                    _FORCE_SCREEN_UPLOAD = False
                resp = await client.post(
                    f"{url}/pc/heartbeat",
                    headers={"Authorization": f"Bearer {token}"},
                    json=payload,
                )
                if resp.status_code == 200:
                    _LAST_TOOL_RESULT = None
                    fast_next = False
                    data = resp.json()
                    watch_screen = bool(data.get("watch_screen", False))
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
                                if act == "open_url":
                                    await asyncio.sleep(1.8)
                            except Exception:
                                pass
                        elif act == "app_search_and_play":
                            try:
                                await asyncio.to_thread(
                                    _execute_search_and_play, cmd_payload
                                )
                            except Exception:
                                pass
                        elif act == "pc_gui_task":
                            try:
                                await asyncio.to_thread(
                                    _execute_gui_task, cmd_payload
                                )
                            except Exception:
                                pass
                        elif act == "pc_play_game":
                            threading.Thread(
                                target=_execute_game_loop,
                                args=(cmd_payload,),
                                daemon=True,
                            ).start()
                        elif act == "stop_game":
                            _GAME_LOOP_STOP.set()
                        elif act == "pc_explore":
                            _LAST_TOOL_RESULT = await asyncio.to_thread(
                                _execute_pc_explore, cmd_payload
                            )
                            fast_next = True
                        elif act == "pc_screen_inspect":
                            _FORCE_SCREEN_UPLOAD = True
                            _LAST_TOOL_RESULT = {
                                "request_id": str(cmd_payload.get("request_id", "")),
                                "ok": True,
                                "screen_ready": True,
                            }
                            fast_next = True
                        elif act in INPUT_ACTIONS:
                            try:
                                await asyncio.to_thread(
                                    _execute_input_action, act, cmd_payload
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
            await asyncio.sleep(0.15 if fast_next else (0.55 if watch_screen else 2.5))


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


class InputRequest(BaseModel):
    action: str
    payload: dict[str, Any] = {}


@app.get("/screen", dependencies=[Depends(verify_token)])
def get_screen(max_width: int = 1024, quality: int = 55) -> dict[str, Any]:
    if platform.system() != "Windows":
        raise HTTPException(status_code=501, detail="Screen capture only supported on Windows.")
    sw, sh = _get_screen_size()
    return {
        "online": True,
        "width": sw,
        "height": sh,
        "screen_base64": _capture_screen_base64(
            max_width=max(320, min(1920, max_width)),
            quality=max(25, min(90, quality)),
        ),
    }


@app.post("/input", dependencies=[Depends(verify_token)])
def post_input(req: InputRequest) -> dict[str, Any]:
    if platform.system() != "Windows":
        raise HTTPException(status_code=501, detail="Remote input only supported on Windows.")
    act = req.action.strip().lower()
    if act not in INPUT_ACTIONS:
        raise HTTPException(status_code=400, detail=f"Input action '{act}' not allowed.")
    _execute_input_action(act, req.payload)
    return {"status": "executed", "action": act}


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
