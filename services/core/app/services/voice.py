from dataclasses import dataclass, field
from typing import Literal

import httpx

from app.core.config import get_settings

VoiceState = Literal["idle", "listening", "processing", "speaking"]


@dataclass
class VoiceProfile:
    id: str
    name: str
    voice_name: str
    wake_word: str = "Hey DIAN"
    vad_sensitivity: float = 0.6
    continuous_mode: bool = False
    speech_rate: float = 1.0


@dataclass
class VoiceSessionState:
    user_id: str
    state: VoiceState = "idle"
    continuous_mode: bool = False
    interrupted: bool = False
    active_profile: VoiceProfile = field(
        default_factory=lambda: VoiceProfile(
            id="default",
            name="DIAN Natural",
            voice_name="alloy",
        )
    )


class VoicePipelineService:
    """Manages voice session state, VAD/wake-word settings, STT, and TTS."""

    def __init__(self) -> None:
        self._sessions: dict[str, VoiceSessionState] = {}

    def get_session(self, user_id: str) -> VoiceSessionState:
        if user_id not in self._sessions:
            self._sessions[user_id] = VoiceSessionState(user_id=user_id)
        return self._sessions[user_id]

    def transition(self, user_id: str, new_state: VoiceState) -> VoiceSessionState:
        session = self.get_session(user_id)
        session.state = new_state
        if new_state != "speaking":
            session.interrupted = False
        return session

    def interrupt(self, user_id: str) -> VoiceSessionState:
        session = self.get_session(user_id)
        session.interrupted = True
        session.state = "listening" if session.continuous_mode else "idle"
        return session

    async def transcribe_audio(self, *, audio_bytes: bytes, filename: str = "audio.wav") -> str:
        settings = get_settings()
        if settings.voice_stt_provider == "cloud_openai":
            if not settings.cloud_ai_api_key:
                raise RuntimeError("CLOUD_AI_API_KEY is required for cloud OpenAI STT.")
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(
                    f"{settings.cloud_ai_base_url.rstrip('/')}/audio/transcriptions",
                    headers={"Authorization": f"Bearer {settings.cloud_ai_api_key}"},
                    data={"model": "whisper-1"},
                    files={"file": (filename, audio_bytes, "audio/wav")},
                )
                resp.raise_for_status()
                return resp.json().get("text", "")
        raise RuntimeError("Local Whisper STT server is not configured in this environment.")

    async def synthesize_speech(self, *, text: str, voice_name: str = "alloy") -> bytes:
        settings = get_settings()
        if settings.voice_tts_provider == "cloud_openai":
            if not settings.cloud_ai_api_key:
                raise RuntimeError("CLOUD_AI_API_KEY is required for cloud OpenAI TTS.")
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(
                    f"{settings.cloud_ai_base_url.rstrip('/')}/audio/speech",
                    headers={
                        "Authorization": f"Bearer {settings.cloud_ai_api_key}",
                        "Content-Type": "application/json",
                    },
                    json={"model": "tts-1", "input": text, "voice": voice_name},
                )
                resp.raise_for_status()
                return resp.content
        raise RuntimeError("Local Piper TTS server is not configured in this environment.")


voice_pipeline = VoicePipelineService()
