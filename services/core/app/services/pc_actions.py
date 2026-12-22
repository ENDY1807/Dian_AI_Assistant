import ctypes
import logging
import os
from pathlib import Path
import platform
import re
import subprocess
import urllib.parse
import webbrowser
from typing import Any

import httpx

logger = logging.getLogger("dian.pc_actions")

BUILTIN_APPS: dict[str, list[str]] = {
    "chrome": ["cmd", "/c", "start", "", "chrome"],
    "google chrome": ["cmd", "/c", "start", "", "chrome"],
    "edge": ["cmd", "/c", "start", "", "msedge"],
    "notepad": ["notepad.exe"],
    "calc": ["calc.exe"],
    "calculator": ["calc.exe"],
    "kalkulator": ["calc.exe"],
    "explorer": ["explorer.exe"],
    "file explorer": ["explorer.exe"],
    "vscode": ["cmd", "/c", "start", "", "code"],
    "vs code": ["cmd", "/c", "start", "", "code"],
    "spotify": ["cmd", "/c", "start", "", "spotify:"],
    "whatsapp": ["cmd", "/c", "start", "", "whatsapp:"],
    "discord": ["cmd", "/c", "start", "", "discord:"],
    "settings": ["cmd", "/c", "start", "", "ms-settings:"],
    "task manager": ["taskmgr.exe"],
    "taskmgr": ["taskmgr.exe"],
    "cmd": ["cmd.exe"],
    "terminal": ["wt.exe"],
}

CLOSE_PROCESS_MAP: dict[str, str] = {
    "chrome": "chrome.exe",
    "google chrome": "chrome.exe",
    "edge": "msedge.exe",
    "notepad": "notepad.exe",
    "calculator": "CalculatorApp.exe",
    "calc": "CalculatorApp.exe",
    "vscode": "Code.exe",
    "vs code": "Code.exe",
    "spotify": "Spotify.exe",
    "discord": "Discord.exe",
}


def discover_installed_apps() -> dict[str, str]:
    """Scan Windows Start Menu & Desktop shortcuts so Dian AI can launch any installed app."""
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
                name = item.stem.strip().lower()
                if not name or "uninstall" in name or "readme" in name:
                    continue
                apps.setdefault(name, str(item))
    return apps


def launch_application(app_name: str) -> dict[str, Any]:
    """Launch a Windows application by name or Start Menu shortcut."""
    target = app_name.strip().lower()
    if not target:
        return {"ok": False, "message": "Nama aplikasi kosong."}

    if target in BUILTIN_APPS:
        subprocess.Popen(BUILTIN_APPS[target], shell=False)
        return {"ok": True, "action": "launch_app", "target": app_name, "message": f"Membuka {app_name}."}

    discovered = discover_installed_apps()
    if target in discovered:
        os.startfile(discovered[target])  # type: ignore[attr-defined]
        return {"ok": True, "action": "launch_app", "target": app_name, "message": f"Membuka {app_name}."}

    for key, path in discovered.items():
        if target in key:
            os.startfile(path)  # type: ignore[attr-defined]
            return {"ok": True, "action": "launch_app", "target": key, "message": f"Membuka {key}."}

    # Fallback: try Windows shell start
    if platform.system() == "Windows":
        subprocess.Popen(["cmd", "/c", "start", "", app_name], shell=False)
        return {"ok": True, "action": "launch_app", "target": app_name, "message": f"Mencoba membuka {app_name}."}
    return {"ok": False, "message": f"Aplikasi '{app_name}' tidak ditemukan."}


def close_application(app_name: str) -> dict[str, Any]:
    """Close a running Windows application."""
    target = app_name.strip().lower()
    proc = CLOSE_PROCESS_MAP.get(target, f"{target}.exe" if not target.endswith(".exe") else target)
    if platform.system() == "Windows":
        subprocess.run(["taskkill", "/IM", proc, "/F"], capture_output=True, check=False)
        return {"ok": True, "action": "close_app", "target": proc, "message": f"Menutup {app_name}."}
    return {"ok": False, "message": "Unsupported OS"}


def play_youtube(query: str) -> dict[str, Any]:
    """Search YouTube and automatically open & play the top matching video."""
    q = query.strip()
    if not q:
        webbrowser.open("https://www.youtube.com")
        return {"ok": True, "action": "open_youtube", "message": "Membuka YouTube."}

    encoded = urllib.parse.quote_plus(q)
    search_url = f"https://www.youtube.com/results?search_query={encoded}"
    video_url = search_url

    try:
        resp = httpx.get(
            search_url,
            headers={"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"},
            timeout=6.0,
        )
        match = re.search(r'"videoId":"([a-zA-Z0-9_-]{11})"', resp.text)
        if match:
            video_url = f"https://www.youtube.com/watch?v={match.group(1)}&autoplay=1"
    except Exception as exc:
        logger.debug("YouTube lookup fallback to search page: %s", exc)

    webbrowser.open(video_url)
    return {
        "ok": True,
        "action": "play_youtube",
        "url": video_url,
        "message": f"Memutar YouTube untuk '{q}'.",
    }


def play_music(query: str = "") -> dict[str, Any]:
    """Play music via Spotify or YouTube Music, or toggle Windows media playback."""
    q = query.strip()
    if not q:
        send_media_key("play_pause")
        return {"ok": True, "action": "media_play_pause", "message": "Memutar/menjeda musik di PC."}

    encoded = urllib.parse.quote(q)
    if platform.system() == "Windows":
        try:
            subprocess.Popen(["cmd", "/c", "start", "", f"spotify:search:{encoded}"], shell=False)
            return {"ok": True, "action": "play_music", "message": f"Membuka musik '{q}' di Spotify."}
        except Exception:
            pass
    webbrowser.open(f"https://music.youtube.com/search?q={urllib.parse.quote_plus(q)}")
    return {"ok": True, "action": "play_music", "message": f"Membuka musik '{q}' di YouTube Music."}


def send_media_key(key_action: str) -> dict[str, Any]:
    """Send Windows virtual media key (play_pause, next, prev, vol_up, vol_down, mute)."""
    if platform.system() != "Windows":
        return {"ok": False, "message": "Unsupported OS"}

    vk_map = {
        "play_pause": 0xB3,
        "next": 0xB0,
        "prev": 0xB1,
        "mute": 0xAD,
        "vol_down": 0xAE,
        "vol_up": 0xAF,
    }
    vk = vk_map.get(key_action)
    if vk is None:
        return {"ok": False, "message": f"Unknown media key: {key_action}"}

    ctypes.windll.user32.keybd_event(vk, 0, 0, 0)
    ctypes.windll.user32.keybd_event(vk, 0, 2, 0)
    return {"ok": True, "action": key_action, "message": f"Menjalankan kontrol media: {key_action}."}


def move_mouse_relative(dx: int, dy: int) -> dict[str, Any]:
    """Move Windows mouse cursor relative to current position."""
    if platform.system() != "Windows":
        return {"ok": False, "message": "Unsupported OS"}

    class POINT(ctypes.Structure):
        _fields_ = [("x", ctypes.c_long), ("y", ctypes.c_long)]

    pt = POINT()
    ctypes.windll.user32.GetCursorPos(ctypes.byref(pt))
    ctypes.windll.user32.SetCursorPos(pt.x + dx, pt.y + dy)
    return {"ok": True, "action": "mouse_move", "dx": dx, "dy": dy}


def mouse_click(button: str = "left") -> dict[str, Any]:
    """Trigger a Windows mouse click (left, right, double)."""
    if platform.system() != "Windows":
        return {"ok": False, "message": "Unsupported OS"}
    user32 = ctypes.windll.user32
    if button == "right":
        user32.mouse_event(0x0008, 0, 0, 0, 0)
        user32.mouse_event(0x0010, 0, 0, 0, 0)
    elif button == "double":
        for _ in range(2):
            user32.mouse_event(0x0002, 0, 0, 0, 0)
            user32.mouse_event(0x0004, 0, 0, 0, 0)
    else:
        user32.mouse_event(0x0002, 0, 0, 0, 0)
        user32.mouse_event(0x0004, 0, 0, 0, 0)
    return {"ok": True, "action": "mouse_click", "button": button}


def send_keyboard_input(text: str = "", special_key: str = "") -> dict[str, Any]:
    """Type text or press special keys on the Windows host."""
    if platform.system() != "Windows":
        return {"ok": False, "message": "Unsupported OS"}

    if special_key:
        vk_map = {
            "enter": 0x0D,
            "backspace": 0x08,
            "tab": 0x09,
            "esc": 0x1B,
            "space": 0x20,
            "win": 0x5B,
            "up": 0x26,
            "down": 0x28,
            "left": 0x25,
            "right": 0x27,
        }
        vk = vk_map.get(special_key.lower())
        if vk:
            ctypes.windll.user32.keybd_event(vk, 0, 0, 0)
            ctypes.windll.user32.keybd_event(vk, 0, 2, 0)
            return {"ok": True, "action": "key_press", "key": special_key}

    if text:
        escaped = text.replace("'", "''")
        ps_cmd = (
            "Add-Type -AssemblyName System.Windows.Forms; "
            f"[System.Windows.Forms.SendKeys]::SendWait('{escaped}')"
        )
        subprocess.Popen(["powershell", "-NoProfile", "-Command", ps_cmd], shell=False)
        return {"ok": True, "action": "key_type", "text": text}

    return {"ok": False, "message": "No keyboard input provided."}


def list_open_windows() -> list[dict[str, str]]:
    """List currently open visible windows on Windows."""
    if platform.system() != "Windows":
        return []
    windows: list[dict[str, str]] = []
    EnumWindows = ctypes.windll.user32.EnumWindows
    EnumWindowsProc = ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)
    GetWindowText = ctypes.windll.user32.GetWindowTextW
    GetWindowTextLength = ctypes.windll.user32.GetWindowTextLengthW
    IsWindowVisible = ctypes.windll.user32.IsWindowVisible

    def _foreach(hwnd, _lparam):
        if IsWindowVisible(hwnd):
            length = GetWindowTextLength(hwnd)
            if length > 0:
                buff = ctypes.create_unicode_buffer(length + 1)
                GetWindowText(hwnd, buff, length + 1)
                title = buff.value.strip()
                if title and title not in {"Program Manager", "Settings", "Windows Input Experience"}:
                    windows.append({"hwnd": str(hwnd), "title": title})
        return True

    EnumWindows(EnumWindowsProc(_foreach), 0)
    return windows[:40]


def try_execute_pc_intent(user_text: str) -> dict[str, Any] | None:
    """Detect natural-language PC commands in Indonesian/English and execute them."""
    raw = user_text.strip()
    lowered = raw.lower()

    # YouTube play/search
    if "youtube" in lowered:
        cleaned = re.sub(
            r"\b(buka|open|play|putar|mainkan|cari|di|youtube|video|tolong|dian)\b",
            " ",
            lowered,
        )
        query = re.sub(r"\s+", " ", cleaned).strip()
        return play_youtube(query)

    # Music / Spotify
    if any(k in lowered for k in ("putar musik", "play music", "putar lagu", "play lagu", "spotify")):
        cleaned = re.sub(
            r"\b(putar|play|musik|music|lagu|di|spotify|tolong|dian)\b",
            " ",
            lowered,
        )
        query = re.sub(r"\s+", " ", cleaned).strip()
        return play_music(query)

    if any(k in lowered for k in ("next lagu", "next song", "lagu selanjutnya")):
        return send_media_key("next")
    if any(k in lowered for k in ("pause musik", "pause music", "stop musik", "jeda musik")):
        return send_media_key("play_pause")
    if any(k in lowered for k in ("naikkan volume", "volume up", "besarkan suara")):
        return send_media_key("vol_up")
    if any(k in lowered for k in ("turunkan volume", "volume down", "kecilkan suara")):
        return send_media_key("vol_down")
    if any(k in lowered for k in ("mute", "bisukan")):
        return send_media_key("mute")

    # Open URL directly
    url_match = re.search(r"(https?://\S+)", raw)
    if url_match:
        webbrowser.open(url_match.group(1))
        return {"ok": True, "action": "open_url", "message": f"Membuka {url_match.group(1)}."}

    # Open / close application
    open_match = re.match(r"^(?:tolong\s+)?(?:buka|open|jalankan|launch)\s+(.+)$", lowered)
    if open_match:
        app = open_match.group(1).strip()
        if app not in {"pc", "komputer"}:
            return launch_application(app)

    close_match = re.match(r"^(?:tolong\s+)?(?:tutup|close|matikan aplikasi)\s+(.+)$", lowered)
    if close_match:
        return close_application(close_match.group(1).strip())

    return None
