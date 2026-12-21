from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from fastapi.responses import Response
from pydantic import BaseModel, Field

from app.api.deps import AuthContext, get_auth_context
from app.services.voice import VoiceState, voice_pipeline

router = APIRouter(prefix="/voice", tags=["Voice"])


class VoiceStateUpdateRequest(BaseModel):
    state: VoiceState
    continuous_mode: bool | None = None


class VoiceProfileUpdateRequest(BaseModel):
    name: str = Field(min_length=1, max_length=64)
    voice_name: str = Field(min_length=1, max_length=64)
    wake_word: str = Field(default="Hey DIAN", min_length=2, max_length=64)
    vad_sensitivity: float = Field(default=0.6, ge=0.1, le=1.0)
    continuous_mode: bool = False
    speech_rate: float = Field(default=1.0, ge=0.5, le=2.0)


class TtsRequest(BaseModel):
    text: str = Field(min_length=1, max_length=2000)
    voice_name: str = "alloy"


@router.get("/state")
async def get_voice_state(ctx: AuthContext = Depends(get_auth_context)) -> dict[str, object]:
    session = voice_pipeline.get_session(ctx.user.id)
    return {
        "state": session.state,
        "continuous_mode": session.continuous_mode,
        "interrupted": session.interrupted,
        "profile": session.active_profile.__dict__,
    }


@router.post("/state")
async def set_voice_state(
    payload: VoiceStateUpdateRequest,
    ctx: AuthContext = Depends(get_auth_context),
) -> dict[str, object]:
    session = voice_pipeline.transition(ctx.user.id, payload.state)
    if payload.continuous_mode is not None:
        session.continuous_mode = payload.continuous_mode
    return {
        "state": session.state,
        "continuous_mode": session.continuous_mode,
        "interrupted": session.interrupted,
    }


@router.post("/interrupt")
async def interrupt_voice(ctx: AuthContext = Depends(get_auth_context)) -> dict[str, object]:
    session = voice_pipeline.interrupt(ctx.user.id)
    return {"state": session.state, "interrupted": session.interrupted}


@router.put("/profile")
async def update_voice_profile(
    payload: VoiceProfileUpdateRequest,
    ctx: AuthContext = Depends(get_auth_context),
) -> dict[str, object]:
    session = voice_pipeline.get_session(ctx.user.id)
    session.active_profile.name = payload.name
    session.active_profile.voice_name = payload.voice_name
    session.active_profile.wake_word = payload.wake_word
    session.active_profile.vad_sensitivity = payload.vad_sensitivity
    session.active_profile.continuous_mode = payload.continuous_mode
    session.active_profile.speech_rate = payload.speech_rate
    session.continuous_mode = payload.continuous_mode
    return {"profile": session.active_profile.__dict__}


@router.post("/stt")
async def speech_to_text(
    file: UploadFile = File(...),
    ctx: AuthContext = Depends(get_auth_context),
) -> dict[str, str]:
    audio_bytes = await file.read()
    try:
        text = await voice_pipeline.transcribe_audio(
            audio_bytes=audio_bytes, filename=file.filename or "audio.wav"
        )
        return {"text": text}
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={"code": "VOICE_STT_UNAVAILABLE", "message": str(exc)},
        ) from exc


@router.post("/tts")
async def text_to_speech(
    payload: TtsRequest,
    ctx: AuthContext = Depends(get_auth_context),
) -> Response:
    try:
        audio = await voice_pipeline.synthesize_speech(
            text=payload.text, voice_name=payload.voice_name
        )
        return Response(content=audio, media_type="audio/mpeg")
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={"code": "VOICE_TTS_UNAVAILABLE", "message": str(exc)},
        ) from exc
