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
import pygame
import pyttsx3
import sounddevice as sd
import speech_recognition as sr


ENV_PATH = Path(__file__).resolve().parent.parent / ".env"
ENV = dotenv_values(ENV_PATH) if ENV_PATH.exists() else {}
SUPABASE_API_URL = str(ENV.get("SUPABASE_API_URL", "")).strip().rstrip("/")
SUPABASE_API_TOKEN = str(ENV.get("SUPABASE_API_TOKEN", "")).strip()
PC_NAME = str(ENV.get("PC_NAME", "Dell OptiPlex 3080")).strip()

WAKE_WORDS = ("dian", "jarvis", "hey dian", "halo dian", "ok dian")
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


class JarvisHudApp:
    """Floating Sci-Fi JARVIS HUD + Background Voice Listener."""

    def __init__(self) -> None:
        self.root = tk.Tk()
        self.root.title("DIAN JARVIS")
        self.root.overrideredirect(True)
        self.root.attributes("-topmost", True)
        self.root.attributes("-alpha", 0.92)
        self.root.configure(bg="#070B12")

        sw = self.root.winfo_screenwidth()
        sh = self.root.winfo_screenheight()
        win_w, win_h = 330, 152
        self.root.geometry(f"{win_w}x{win_h}+{sw - win_w - 22}+{sh - win_h - 58}")

        self._drag_x = 0
        self._drag_y = 0
        self.state = "STANDBY"
        self.muted = False
        self.force_listen = threading.Event()
        self.stop_event = threading.Event()
        self.speaker = NeuralSpeaker()
        self.conversation_id: str | None = None
        self.active_until = 0.0
        self._phase = 0.0
        self._ui_queue: queue.Queue[tuple[str, str, str]] = queue.Queue()

        self._build_ui()
        self._animate()
        self._poll_ui_queue()

    def _build_ui(self) -> None:
        border = tk.Frame(
            self.root,
            bg="#070B12",
            highlightbackground="#00E5FF",
            highlightthickness=1,
        )
        border.pack(fill="both", expand=True)

        header = tk.Frame(border, bg="#0B1220", height=26)
        header.pack(fill="x")
        header.bind("<Button-1>", self._start_drag)
        header.bind("<B1-Motion>", self._on_drag)

        title = tk.Label(
            header,
            text="  DIAN • JARVIS PC",
            fg="#00E5FF",
            bg="#0B1220",
            font=("Segoe UI", 9, "bold"),
        )
        title.pack(side="left", pady=3)
        title.bind("<Button-1>", self._start_drag)
        title.bind("<B1-Motion>", self._on_drag)

        btn_close = tk.Button(
            header,
            text="✕",
            fg="#94A3B8",
            bg="#0B1220",
            activebackground="#1E293B",
            activeforeground="#FFFFFF",
            bd=0,
            command=self._shutdown,
            font=("Segoe UI", 9, "bold"),
            padx=8,
        )
        btn_close.pack(side="right")

        body = tk.Frame(border, bg="#070B12")
        body.pack(fill="both", expand=True, padx=10, pady=6)

        self.canvas = tk.Canvas(
            body, width=74, height=74, bg="#070B12", highlightthickness=0
        )
        self.canvas.pack(side="left", padx=(0, 10))
        self.canvas.bind("<Button-1>", lambda _e: self.force_listen.set())

        right = tk.Frame(body, bg="#070B12")
        right.pack(side="left", fill="both", expand=True)

        self.status_lbl = tk.Label(
            right,
            text="STANDBY • Bilang 'Dian'",
            fg="#00E5FF",
            bg="#070B12",
            anchor="w",
            font=("Segoe UI", 9, "bold"),
        )
        self.status_lbl.pack(fill="x")

        self.subtitle_lbl = tk.Label(
            right,
            text="Siap mendengar perintah...",
            fg="#E2E8F0",
            bg="#070B12",
            anchor="nw",
            justify="left",
            wraplength=215,
            height=3,
            font=("Segoe UI", 8),
        )
        self.subtitle_lbl.pack(fill="both", expand=True, pady=(3, 4))

        controls = tk.Frame(border, bg="#070B12")
        controls.pack(fill="x", padx=10, pady=(0, 7))

        self.mute_btn = tk.Button(
            controls,
            text="Mic: ON",
            fg="#070B12",
            bg="#00E5FF",
            bd=0,
            font=("Segoe UI", 8, "bold"),
            padx=10,
            pady=2,
            command=self._toggle_mute,
        )
        self.mute_btn.pack(side="left")

        talk_btn = tk.Button(
            controls,
            text="Bicara Sekarang",
            fg="#E2E8F0",
            bg="#1E293B",
            bd=0,
            font=("Segoe UI", 8),
            padx=10,
            pady=2,
            command=lambda: self.force_listen.set(),
        )
        talk_btn.pack(side="left", padx=6)

    def _start_drag(self, event: tk.Event) -> None:
        self._drag_x = event.x
        self._drag_y = event.y

    def _on_drag(self, event: tk.Event) -> None:
        x = self.root.winfo_x() + (event.x - self._drag_x)
        y = self.root.winfo_y() + (event.y - self._drag_y)
        self.root.geometry(f"+{x}+{y}")

    def _toggle_mute(self) -> None:
        self.muted = not self.muted
        if self.muted:
            self.mute_btn.configure(text="Mic: MUTED", bg="#475569", fg="#E2E8F0")
            self.set_ui("MUTED", "Mic dijeda")
        else:
            self.mute_btn.configure(text="Mic: ON", bg="#00E5FF", fg="#070B12")
            self.set_ui("STANDBY", "Siap mendengar 'Dian'...")

    def set_ui(self, state: str, subtitle: str = "", label: str = "") -> None:
        self._ui_queue.put((state, subtitle, label))

    def _poll_ui_queue(self) -> None:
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
        cx, cy = 37, 37
        speed = 0.25 if self.state in ("LISTENING", "SPEAKING", "THINKING") else 0.08
        self._phase += speed
        pulse = math.sin(self._phase) * (5 if self.state != "STANDBY" else 2)

        ring_color = {
            "STANDBY": "#00E5FF",
            "LISTENING": "#22C55E",
            "THINKING": "#F59E0B",
            "SPEAKING": "#38BDF8",
            "MUTED": "#475569",
        }.get(self.state, "#00E5FF")

        r1 = 28 + pulse * 0.4
        r2 = 18 - pulse * 0.3
        self.canvas.create_oval(
            cx - r1, cy - r1, cx + r1, cy + r1, outline=ring_color, width=2
        )
        self.canvas.create_oval(
            cx - r2, cy - r2, cx + r2, cy + r2, outline=ring_color, width=2
        )
        start_deg = (self._phase * 45) % 360
        self.canvas.create_arc(
            cx - 23,
            cy - 23,
            cx + 23,
            cy + 23,
            start=start_deg,
            extent=110,
            style="arc",
            outline="#E0F2FE",
            width=2,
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

    def _record_utterance(self, sample_rate: int = 16000) -> bytes | None:
        """Record speech using energy-based Voice Activity Detection (no PyAudio needed)."""
        chunk_samples = int(sample_rate * 0.1)  # 100ms chunks
        ring: list[np.ndarray] = []
        recorded: list[np.ndarray] = []
        speaking = False
        silent_chunks = 0
        max_chunks = 90  # 9s max utterance
        threshold = 0.015

        with sd.InputStream(
            samplerate=sample_rate, channels=1, dtype="int16", blocksize=chunk_samples
        ) as stream:
            while not self.stop_event.is_set():
                if self.muted and not self.force_listen.is_set():
                    time.sleep(0.15)
                    continue
                data, _ = stream.read(chunk_samples)
                norm = np.abs(data.astype(np.float32) / 32768.0).mean()
                if not speaking:
                    ring.append(data.copy())
                    if len(ring) > 4:
                        ring.pop(0)
                    if norm >= threshold or self.force_listen.is_set():
                        self.force_listen.clear()
                        speaking = True
                        self.set_ui("LISTENING", "Mendengar suara...")
                        recorded.extend(ring)
                        recorded.append(data.copy())
                        silent_chunks = 0
                else:
                    recorded.append(data.copy())
                    if norm < threshold * 0.75:
                        silent_chunks += 1
                    else:
                        silent_chunks = 0
                    if silent_chunks >= 10 or len(recorded) >= max_chunks:
                        break

        if not recorded:
            return None
        pcm = np.concatenate(recorded, axis=0)
        return pcm.tobytes()

    def _voice_loop(self) -> None:
        recognizer = sr.Recognizer()
        # Startup JARVIS greeting
        greeting = _greeting_text()
        self.set_ui("SPEAKING", greeting)
        self.speaker.speak(greeting)
        self.set_ui("STANDBY", "Bilang 'Dian ...' untuk perintah")

        while not self.stop_event.is_set():
            try:
                pcm_bytes = self._record_utterance()
                if not pcm_bytes or self.stop_event.is_set():
                    continue
                audio = sr.AudioData(pcm_bytes, 16000, 2)
                try:
                    text = recognizer.recognize_google(audio, language="id-ID").strip()
                except sr.UnknownValueError:
                    self.set_ui("STANDBY")
                    continue
                except Exception:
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
                cleaned = text
                for w in ("hey dian", "halo dian", "ok dian", "dian", "jarvis"):
                    cleaned = re.sub(rf"^\s*{w}[,\s]*", "", cleaned, flags=re.IGNORECASE).strip()
                if not cleaned:
                    self.active_until = time.time() + 20.0
                    self.set_ui("SPEAKING", "Ya, ada apa Endy?")
                    self.speaker.speak("Ya, ada apa Endy?")
                    self.set_ui("STANDBY", "Silakan lanjutkan perintah...")
                    continue

                if any(k in lower for k in ("jangan dengar", "mute mic", "diam dulu")):
                    self.muted = True
                    self.set_ui("MUTED", "Siap, mic dijeda.")
                    self.speaker.speak("Siap, mic dijeda.")
                    continue

                self.set_ui("THINKING", f"Kamu: {cleaned}")
                reply = self._send_to_dian(cleaned)
                self.active_until = time.time() + 22.0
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


def main() -> None:
    app = JarvisHudApp()
    app.run()


if __name__ == "__main__":
    main()
