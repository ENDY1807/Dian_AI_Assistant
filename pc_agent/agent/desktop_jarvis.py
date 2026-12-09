"""DIAN Desktop JARVIS: Always-on PC Voice Assistant, Neural TTS & Floating Sci-Fi HUD."""

from __future__ import annotations

import asyncio
from datetime import datetime
import io
import math
import os
from pathlib import Path
import queue
import re
import socket
import sys
import tempfile
import threading
import time
import tkinter as tk
from typing import Any

from dotenv import dotenv_values
import edge_tts
import httpx
import numpy as np
import psutil
import pygame
import pyttsx3
import sounddevice as sd
import speech_recognition as sr


ENV_PATH = Path(__file__).resolve().parent.parent / ".env"
ENV = dotenv_values(ENV_PATH) if ENV_PATH.exists() else {}
SUPABASE_API_URL = str(ENV.get("SUPABASE_API_URL", "")).strip().rstrip("/")
SUPABASE_API_TOKEN = str(ENV.get("SUPABASE_API_TOKEN", "")).strip()
PC_NAME = str(ENV.get("PC_NAME", "Dell OptiPlex 3080")).strip()

WAKE_WORDS = ("dian", "jarvis", "hey dian", "halo dian", "hai dian", "ok dian")
TTS_VOICE = "id-ID-ArdiNeural"


def _sanitize_speech(raw: str) -> str:
    txt = re.sub(r"```[\s\S]*?```", ", kode sudah disiapkan, ", raw)
    txt = re.sub(r"https?://\S+", "tautan", txt)
    txt = re.sub(r"\*\*|\*|`|#{1,6}\s?|[•▪▫◦]", "", txt)
    txt = re.sub(r"\n+", ", ", txt)
    return re.sub(r",\s*,+", ", ", txt).strip()


def _greeting_text() -> str:
    hr = datetime.now().hour
    if hr < 11:
        part = "pagi"
    elif hr < 15:
        part = "siang"
    elif hr < 18:
        part = "sore"
    else:
        part = "malam"
    return f"Selamat {part}, Endy. Sistem DIAN di PC sudah aktif dan siap."


class NeuralSpeaker:
    """Human-like Indonesian Neural TTS (Edge TTS ArdiNeural) with pyttsx3 offline fallback."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._mixer_ready = False
        try:
            pygame.mixer.init(frequency=24000)
            self._mixer_ready = True
        except Exception:
            self._mixer_ready = False

    def speak(self, text: str) -> None:
        clean = _sanitize_speech(text)
        if not clean:
            return
        with self._lock:
            if self._mixer_ready and self._speak_edge(clean):
                return
            self._speak_pyttsx3(clean)

    def _speak_edge(self, text: str) -> bool:
        tmp_path = ""
        try:
            with tempfile.NamedTemporaryFile(suffix=".mp3", delete=False) as tmp:
                tmp_path = tmp.name

            async def _gen() -> None:
                comm = edge_tts.Communicate(text, TTS_VOICE, rate="+4%")
                await comm.save(tmp_path)

            asyncio.run(_gen())
            pygame.mixer.music.load(tmp_path)
            pygame.mixer.music.play()
            while pygame.mixer.music.get_busy():
                time.sleep(0.08)
            pygame.mixer.music.unload()
            return True
        except Exception:
            return False
        finally:
            if tmp_path and os.path.exists(tmp_path):
                try:
                    os.remove(tmp_path)
                except Exception:
                    pass

    def _speak_pyttsx3(self, text: str) -> None:
        try:
            eng = pyttsx3.init()
            eng.setProperty("rate", 172)
            eng.say(text)
            eng.runAndWait()
        except Exception:
            pass


LOG_PATH = Path(__file__).resolve().parent.parent / "jarvis_desktop.log"


def _log(msg: str) -> None:
    try:
        with open(LOG_PATH, "a", encoding="utf-8") as f:
            f.write(f"[{datetime.now().strftime('%H:%M:%S')}] {msg}\n")
    except Exception:
        pass


def _list_real_mics() -> list[tuple[int, str, int]]:
    """Return list of (device_index, name, sample_rate) prioritizing real hardware mics."""
    mics: list[tuple[int, int, str, int]] = []
    seen_names: set[str] = set()
    try:
        for idx, d in enumerate(sd.query_devices()):
            if d.get("max_input_channels", 0) <= 0:
                continue
            name = str(d.get("name", "")).strip()
            low = name.lower()
            if not name or name in seen_names:
                continue
            if any(b in low for b in ("droidcam", "voicewave", "stereo mix", "midi", "sound mapper", "primary sound")):
                continue
            sr_val = 16000
            try:
                sd.check_input_settings(device=idx, samplerate=16000, channels=1)
            except Exception:
                sr_val = int(d.get("default_samplerate") or 44100)
                try:
                    sd.check_input_settings(device=idx, samplerate=sr_val, channels=1)
                except Exception:
                    continue
            seen_names.add(name)
            score = 0
            if "usb" in low or "ab13x" in low:
                score += 50
            if "frontmic" in low or "realtek" in low:
                score += 30
            mics.append((score, idx, name, sr_val))
    except Exception as exc:
        _log(f"query_devices error: {exc}")
    mics.sort(key=lambda x: x[0], reverse=True)
    return [(idx, name, sr_val) for _, idx, name, sr_val in mics]


class JarvisHudApp:
    """Floating Sci-Fi JARVIS HUD + Background Voice Listener."""

    def __init__(self) -> None:
        self.root = tk.Tk()
        self.root.title("DIAN JARVIS")
        self.root.overrideredirect(True)
        self.root.attributes("-topmost", True)
        self.root.attributes("-alpha", 0.94)
        self.root.configure(bg="#050810")

        self.sw = self.root.winfo_screenwidth()
        self.sh = self.root.winfo_screenheight()
        self.fullscreen_mode = True
        self.root.geometry(f"{self.sw}x{self.sh}+0+0")
        self.root.bind("<Escape>", lambda _e: self.hide_hud())
        self.root.bind("<F11>", lambda _e: self._toggle_fullscreen())

        self._drag_x = 0
        self._drag_y = 0
        self.state = "STANDBY"
        self.muted = False
        self.force_listen = threading.Event()
        self.stop_event = threading.Event()
        self.speaker = NeuralSpeaker()
        self.conversation_id: str | None = None
        self.active_until = 0.0
        self.pin_hud = False
        self.hud_visible = True
        self._last_active_ts = time.time()
        self._phase = 0.0
        self._ui_queue: queue.Queue[tuple[str, str, str]] = queue.Queue()
        self._vis_queue: queue.Queue[bool] = queue.Queue()
        self.mics = _list_real_mics()
        self.mic_pos = 0
        self.mic_switch_event = threading.Event()
        if self.mics:
            _log(f"Selected mic: {self.mics[0]}")
        else:
            _log("No hardware mic found; using system default")

        self._build_ui()
        self._animate()
        self._poll_ui_queue()
        self._update_telemetry()

    def _build_ui(self) -> None:
        self.border = tk.Frame(
            self.root,
            bg="#050810",
            highlightbackground="#00E5FF",
            highlightthickness=2,
        )
        self.border.pack(fill="both", expand=True)

        header = tk.Frame(self.border, bg="#09101D", height=36)
        header.pack(fill="x")
        header.bind("<Button-1>", self._start_drag)
        header.bind("<B1-Motion>", self._on_drag)

        title = tk.Label(
            header,
            text=f"  DIAN • J.A.R.V.I.S SYSTEM  |  {PC_NAME.upper()}",
            fg="#00E5FF",
            bg="#09101D",
            font=("Segoe UI", 11, "bold"),
        )
        title.pack(side="left", pady=6)
        title.bind("<Button-1>", self._start_drag)
        title.bind("<B1-Motion>", self._on_drag)

        btn_close = tk.Button(
            header,
            text="✕",
            fg="#94A3B8",
            bg="#09101D",
            activebackground="#1E293B",
            activeforeground="#FFFFFF",
            bd=0,
            command=self._shutdown,
            font=("Segoe UI", 11, "bold"),
            padx=12,
        )
        btn_close.pack(side="right")

        btn_hide = tk.Button(
            header,
            text="—",
            fg="#94A3B8",
            bg="#09101D",
            activebackground="#1E293B",
            activeforeground="#FFFFFF",
            bd=0,
            command=self.hide_hud,
            font=("Segoe UI", 11, "bold"),
            padx=10,
        )
        btn_hide.pack(side="right")

        self.fs_btn = tk.Button(
            header,
            text="Mode Mini",
            fg="#38BDF8",
            bg="#09101D",
            activebackground="#1E293B",
            bd=0,
            command=self._toggle_fullscreen,
            font=("Segoe UI", 9, "bold"),
            padx=10,
        )
        self.fs_btn.pack(side="right")

        self.pin_btn = tk.Button(
            header,
            text="Auto",
            fg="#00E5FF",
            bg="#09101D",
            activebackground="#1E293B",
            bd=0,
            command=self._toggle_pin,
            font=("Segoe UI", 9),
            padx=8,
        )
        self.pin_btn.pack(side="right")

        self.telemetry_lbl = tk.Label(
            header,
            text="ONLINE",
            fg="#22C55E",
            bg="#09101D",
            font=("Consolas", 10, "bold"),
        )
        self.telemetry_lbl.pack(side="right", padx=12)

        body = tk.Frame(self.border, bg="#050810")
        body.pack(fill="both", expand=True, padx=24, pady=12)

        self.canvas = tk.Canvas(
            body, width=280, height=280, bg="#050810", highlightthickness=0
        )
        self.canvas.pack(pady=(24, 16))
        self.canvas.bind("<Button-1>", lambda _e: self.force_listen.set())

        self.status_lbl = tk.Label(
            body,
            text="STANDBY • Bilang 'Halo Dian'",
            fg="#00E5FF",
            bg="#050810",
            font=("Segoe UI", 18, "bold"),
        )
        self.status_lbl.pack(pady=(4, 10))

        self.subtitle_lbl = tk.Label(
            body,
            text="Siap mendengar perintah...",
            fg="#E2E8F0",
            bg="#050810",
            justify="center",
            wraplength=760,
            font=("Segoe UI", 14),
        )
        self.subtitle_lbl.pack(fill="x", padx=40, pady=(4, 12))

        controls = tk.Frame(self.border, bg="#050810")
        controls.pack(fill="x", padx=24, pady=(0, 20))

        btn_wrap = tk.Frame(controls, bg="#050810")
        btn_wrap.pack()

        self.mute_btn = tk.Button(
            btn_wrap,
            text="Mic: ON",
            fg="#050810",
            bg="#00E5FF",
            bd=0,
            font=("Segoe UI", 10, "bold"),
            padx=16,
            pady=6,
            command=self._toggle_mute,
        )
        self.mute_btn.pack(side="left", padx=6)

        talk_btn = tk.Button(
            btn_wrap,
            text="Bicara Sekarang",
            fg="#E2E8F0",
            bg="#1E293B",
            bd=0,
            font=("Segoe UI", 10, "bold"),
            padx=16,
            pady=6,
            command=lambda: self.force_listen.set(),
        )
        talk_btn.pack(side="left", padx=6)

        mic_name = self.mics[0][1][:18] if self.mics else "Default"
        self.mic_pick_btn = tk.Button(
            btn_wrap,
            text=f"Mic: {mic_name}",
            fg="#94A3B8",
            bg="#0F172A",
            bd=0,
            font=("Segoe UI", 10),
            padx=14,
            pady=6,
            command=self._cycle_mic,
        )
        self.mic_pick_btn.pack(side="left", padx=6)

    def _start_drag(self, event: tk.Event) -> None:
        self._drag_x = event.x
        self._drag_y = event.y

    def _on_drag(self, event: tk.Event) -> None:
        x = self.root.winfo_x() + (event.x - self._drag_x)
        y = self.root.winfo_y() + (event.y - self._drag_y)
        self.root.geometry(f"+{x}+{y}")

    def _cycle_mic(self) -> None:
        if not self.mics:
            return
        self.mic_pos = (self.mic_pos + 1) % len(self.mics)
        _, name, _ = self.mics[self.mic_pos]
        self.mic_pick_btn.configure(text=f"Mic: {name[:14]}")
        self.mic_switch_event.set()
        self.set_ui("STANDBY", f"Mic aktif: {name}")

    def _toggle_mute(self) -> None:
        self.muted = not self.muted
        if self.muted:
            self.mute_btn.configure(text="Mic: MUTED", bg="#475569", fg="#E2E8F0")
            self.set_ui("MUTED", "Mic dijeda")
        else:
            self.mute_btn.configure(text="Mic: ON", bg="#00E5FF", fg="#070B12")
            self.set_ui("STANDBY", "Siap mendengar 'Dian'...")

    def _toggle_pin(self) -> None:
        self.pin_hud = not self.pin_hud
        self.pin_btn.configure(
            text="Pinned" if self.pin_hud else "Auto",
            fg="#22C55E" if self.pin_hud else "#00E5FF",
        )

    def _toggle_fullscreen(self) -> None:
        self.fullscreen_mode = not self.fullscreen_mode
        if self.fullscreen_mode:
            self.root.geometry(f"{self.sw}x{self.sh}+0+0")
            self.canvas.configure(width=280, height=280)
            self.status_lbl.configure(font=("Segoe UI", 18, "bold"))
            self.subtitle_lbl.configure(font=("Segoe UI", 14), wraplength=760)
            self.fs_btn.configure(text="Mode Mini")
        else:
            w, h = 420, 260
            self.root.geometry(f"{w}x{h}+{self.sw - w - 22}+{self.sh - h - 58}")
            self.canvas.configure(width=110, height=110)
            self.status_lbl.configure(font=("Segoe UI", 11, "bold"))
            self.subtitle_lbl.configure(font=("Segoe UI", 9), wraplength=360)
            self.fs_btn.configure(text="Full Screen")

    def _update_telemetry(self) -> None:
        try:
            cpu = psutil.cpu_percent(interval=None)
            ram = psutil.virtual_memory().percent
            now_s = datetime.now().strftime("%H:%M:%S")
            self.telemetry_lbl.configure(
                text=f"CPU {cpu:.0f}%  |  RAM {ram:.0f}%  |  {now_s}"
            )
        except Exception:
            pass
        if not self.stop_event.is_set():
            self.root.after(1500, self._update_telemetry)

    def show_hud(self) -> None:
        self._last_active_ts = time.time()
        self._vis_queue.put(True)

    def hide_hud(self) -> None:
        self._vis_queue.put(False)

    def set_ui(self, state: str, subtitle: str = "", label: str = "") -> None:
        if state in ("LISTENING", "THINKING", "SPEAKING"):
            self._last_active_ts = time.time()
        self._ui_queue.put((state, subtitle, label))

    def _poll_ui_queue(self) -> None:
        try:
            while True:
                vis = self._vis_queue.get_nowait()
                if vis and not self.hud_visible:
                    self.root.deiconify()
                    self.root.lift()
                    self.hud_visible = True
                elif not vis and self.hud_visible:
                    self.root.withdraw()
                    self.hud_visible = False
        except queue.Empty:
            pass
        if (
            self.hud_visible
            and not self.pin_hud
            and self.state == "STANDBY"
            and (time.time() - self._last_active_ts) > 180.0
        ):
            self.root.withdraw()
            self.hud_visible = False
        try:
            while True:
                st, sub, lbl = self._ui_queue.get_nowait()
                self.state = st
                color_map = {
                    "STANDBY": "#00E5FF",
                    "LISTENING": "#22C55E",
                    "THINKING": "#F59E0B",
                    "SPEAKING": "#38BDF8",
                    "MUTED": "#64748B",
                }
                c = color_map.get(st, "#00E5FF")
                status_text = lbl or {
                    "STANDBY": "STANDBY • Bilang 'Dian'",
                    "LISTENING": "MENDENGARKAN...",
                    "THINKING": "MEMPROSES...",
                    "SPEAKING": "DIAN BERBICARA...",
                    "MUTED": "MIC DIJEDA",
                }.get(st, st)
                self.status_lbl.configure(text=status_text, fg=c)
                if sub:
                    self.subtitle_lbl.configure(text=sub[:140])
        except queue.Empty:
            pass
        if not self.stop_event.is_set():
            self.root.after(80, self._poll_ui_queue)

    def _animate(self) -> None:
        self.canvas.delete("all")
        size = 280 if self.fullscreen_mode else 110
        cx = cy = size / 2.0
        scale = size / 280.0
        speed = 0.25 if self.state in ("LISTENING", "SPEAKING", "THINKING") else 0.08
        self._phase += speed
        pulse = math.sin(self._phase) * (10 if self.state != "STANDBY" else 4) * scale

        ring_color = {
            "STANDBY": "#00E5FF",
            "LISTENING": "#22C55E",
            "THINKING": "#F59E0B",
            "SPEAKING": "#38BDF8",
            "MUTED": "#475569",
        }.get(self.state, "#00E5FF")

        r_outer = 118 * scale + pulse * 0.45
        r_mid = 88 * scale - pulse * 0.3
        r_inner = 56 * scale + pulse * 0.25

        self.canvas.create_oval(
            cx - r_outer, cy - r_outer, cx + r_outer, cy + r_outer,
            outline=ring_color, width=max(2, int(3 * scale))
        )
        self.canvas.create_oval(
            cx - r_mid, cy - r_mid, cx + r_mid, cy + r_mid,
            outline="#0EA5E9", width=max(1, int(2 * scale))
        )
        self.canvas.create_oval(
            cx - r_inner, cy - r_inner, cx + r_inner, cy + r_inner,
            outline=ring_color, width=max(2, int(3 * scale))
        )
        deg1 = (self._phase * 48) % 360
        deg2 = (-self._phase * 65) % 360
        for off in (0, 120, 240):
            self.canvas.create_arc(
                cx - 104 * scale, cy - 104 * scale,
                cx + 104 * scale, cy + 104 * scale,
                start=(deg1 + off) % 360, extent=72, style="arc",
                outline="#E0F2FE", width=max(2, int(4 * scale)),
            )
        for off in (0, 180):
            self.canvas.create_arc(
                cx - 72 * scale, cy - 72 * scale,
                cx + 72 * scale, cy + 72 * scale,
                start=(deg2 + off) % 360, extent=110, style="arc",
                outline=ring_color, width=max(2, int(3 * scale)),
            )
        self.canvas.create_text(
            cx, cy, text="DIAN", fill="#E0F2FE",
            font=("Segoe UI", max(10, int(20 * scale)), "bold"),
        )
        if not self.stop_event.is_set():
            self.root.after(45, self._animate)

    def _shutdown(self) -> None:
        self.stop_event.set()
        self.root.destroy()

    def _send_to_dian(self, message: str) -> str:
        if not SUPABASE_API_URL or not SUPABASE_API_TOKEN:
            return "Konfigurasi Supabase belum ada di file env PC Agent."
        payload: dict[str, Any] = {"message": message}
        if self.conversation_id:
            payload["conversation_id"] = self.conversation_id
        try:
            with httpx.Client(timeout=30.0) as client:
                r = client.post(
                    f"{SUPABASE_API_URL}/chat/send",
                    headers={"Authorization": f"Bearer {SUPABASE_API_TOKEN}"},
                    json=payload,
                )
                if r.status_code == 200:
                    data = r.json()
                    self.conversation_id = data.get("conversation_id") or self.conversation_id
                    return str(data.get("message", {}).get("content", "")).strip()
                return f"Backend error {r.status_code}"
        except Exception as exc:
            return f"Gagal terhubung ke DIAN: {exc}"

    def _record_utterance(self) -> tuple[bytes, int] | None:
        """Record speech using adaptive VAD on the selected hardware microphone."""
        dev_idx = self.mics[self.mic_pos][0] if self.mics else None
        sample_rate = self.mics[self.mic_pos][2] if self.mics else 16000
        chunk_samples = int(sample_rate * 0.1)  # 100ms chunks
        ring: list[np.ndarray] = []
        recorded: list[np.ndarray] = []
        speaking = False
        silent_chunks = 0
        max_chunks = 95  # 9.5s max utterance
        mean_thresh = 0.0032
        peak_thresh = 0.025

        with sd.InputStream(
            device=dev_idx,
            samplerate=sample_rate,
            channels=1,
            dtype="int16",
            blocksize=chunk_samples,
        ) as stream:
            while not self.stop_event.is_set():
                if self.mic_switch_event.is_set():
                    self.mic_switch_event.clear()
                    return None
                if self.muted and not self.force_listen.is_set():
                    time.sleep(0.15)
                    continue
                data, _ = stream.read(chunk_samples)
                f32 = np.abs(data.astype(np.float32) / 32768.0)
                mean_amp = float(f32.mean())
                peak_amp = float(f32.max())
                is_voice = mean_amp >= mean_thresh or peak_amp >= peak_thresh

                if not speaking:
                    ring.append(data.copy())
                    if len(ring) > 5:
                        ring.pop(0)
                    if is_voice or self.force_listen.is_set():
                        self.force_listen.clear()
                        speaking = True
                        self.set_ui("LISTENING", "Mendengar suara...")
                        recorded.extend(ring)
                        recorded.append(data.copy())
                        silent_chunks = 0
                else:
                    recorded.append(data.copy())
                    if not is_voice:
                        silent_chunks += 1
                    else:
                        silent_chunks = 0
                    if silent_chunks >= 10 or len(recorded) >= max_chunks:
                        break

        if not recorded:
            return None
        pcm = np.concatenate(recorded, axis=0)
        return pcm.tobytes(), sample_rate

    def _voice_loop(self) -> None:
        recognizer = sr.Recognizer()
        recognizer.operation_timeout = 8
        # Startup JARVIS greeting
        greeting = _greeting_text()
        self.set_ui("SPEAKING", greeting)
        self.speaker.speak(greeting)
        self.set_ui("STANDBY", "Bilang 'Dian ...' untuk perintah")

        while not self.stop_event.is_set():
            try:
                rec = self._record_utterance()
                if not rec or self.stop_event.is_set():
                    continue
                pcm_bytes, sample_rate = rec
                audio = sr.AudioData(pcm_bytes, sample_rate, 2)
                try:
                    text = recognizer.recognize_google(audio, language="id-ID").strip()
                    _log(f"Heard: {text}")
                except sr.UnknownValueError:
                    self.set_ui("STANDBY")
                    continue
                except Exception as exc:
                    _log(f"STT error: {exc}")
                    self.set_ui("STANDBY")
                    continue

                if not text:
                    self.set_ui("STANDBY")
                    continue

                lower = text.lower()
                now = time.time()
                in_window = now < self.active_until
                has_wake = any(w in lower for w in WAKE_WORDS)
                if not has_wake and not in_window:
                    self.set_ui("STANDBY", f"Terdengar: {text}")
                    continue

                # Strip wake word prefix cleanly
                self.show_hud()
                cleaned = text
                for w in ("hey dian", "halo dian", "hai dian", "ok dian", "dian", "jarvis"):
                    cleaned = re.sub(rf"^\s*{w}[,\s]*", "", cleaned, flags=re.IGNORECASE).strip()
                if not cleaned:
                    self.active_until = time.time() + 45.0
                    self.set_ui("SPEAKING", "Ya, ada apa Endy?")
                    self.speaker.speak("Ya, ada apa Endy?")
                    self.set_ui("STANDBY", "Silakan lanjutkan perintah...")
                    continue

                if any(k in lower for k in ("sembunyikan gui", "tutup gui", "dian sembunyikan", "minimize dian")):
                    self.set_ui("STANDBY", "HUD disembunyikan.")
                    self.speaker.speak("Siap, gw standby di latar belakang.")
                    self.hide_hud()
                    continue

                if any(k in lower for k in ("dian jangan dengar", "mute mic dian", "dian diam dulu")):
                    self.muted = True
                    self.set_ui("MUTED", "Siap, mic dijeda.")
                    self.speaker.speak("Siap, mic dijeda.")
                    continue

                self.set_ui("THINKING", f"Kamu: {cleaned}")
                reply = self._send_to_dian(cleaned)
                self.active_until = time.time() + 45.0
                self.set_ui("SPEAKING", f"DIAN: {reply}")
                self.speaker.speak(reply)
                self.set_ui("STANDBY", f"DIAN: {reply}")
            except Exception:
                self.set_ui("STANDBY")
                time.sleep(0.5)

    def run(self) -> None:
        t = threading.Thread(target=self._voice_loop, daemon=True)
        t.start()
        self.root.mainloop()


_INSTANCE_LOCK_SOCK: socket.socket | None = None


def _acquire_single_instance() -> bool:
    global _INSTANCE_LOCK_SOCK
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        sock.bind(("127.0.0.1", 48765))
        sock.listen(4)
        _INSTANCE_LOCK_SOCK = sock
        return True
    except OSError:
        try:
            with socket.create_connection(("127.0.0.1", 48765), timeout=1.5) as client:
                client.sendall(b"SHOW")
        except Exception:
            pass
        return False


def _listen_ipc_wake(app: JarvisHudApp) -> None:
    if _INSTANCE_LOCK_SOCK is None:
        return
    _INSTANCE_LOCK_SOCK.settimeout(1.0)
    while not app.stop_event.is_set():
        try:
            conn, _ = _INSTANCE_LOCK_SOCK.accept()
            with conn:
                data = conn.recv(64)
                if b"SHOW" in data:
                    app.show_hud()
        except TimeoutError:
            continue
        except Exception:
            break


def main() -> None:
    if not _acquire_single_instance():
        print("DIAN JARVIS sudah aktif di latar belakang — menampilkan GUI...")
        _log("Already running; sent SHOW signal to existing instance.")
        return
    app = JarvisHudApp()
    threading.Thread(target=_listen_ipc_wake, args=(app,), daemon=True).start()
    app.run()


if __name__ == "__main__":
    main()
