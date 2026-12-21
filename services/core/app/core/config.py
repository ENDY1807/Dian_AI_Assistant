from functools import lru_cache
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Application configuration loaded from environment variables."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    app_name: str = "DIAN AI Core"
    app_env: Literal["development", "staging", "production", "test"] = "development"
    debug: bool = False
    api_v1_prefix: str = "/api/v1"

    # Security
    auth_required: bool = False
    jwt_secret_key: str = Field(
        default="dev-only-insecure-secret-change-in-production-32bytes",
        min_length=32,
    )
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 15
    refresh_token_expire_days: int = 30

    # Database & Cache
    database_url: str = "sqlite+aiosqlite:///./dian_dev.db"
    redis_url: str = "redis://localhost:6379/0"

    # Optional Supabase Integration
    supabase_url: str | None = None
    supabase_publishable_key: str | None = None
    supabase_secret_key: str | None = None
    supabase_jwks_url: str | None = None

    # Phase 3: Model Providers
    ollama_base_url: str = "http://localhost:11434"
    ollama_default_model: str = "llama3.1"
    cloud_ai_base_url: str = "https://api.openai.com/v1"
    cloud_ai_api_key: str | None = None
    cloud_ai_default_model: str = "gpt-4o-mini"
    gemini_base_url: str = "https://generativelanguage.googleapis.com/v1beta"
    gemini_api_key: str | None = None
    gemini_default_model: str = "gemini-3.5-flash-lite"
    default_model_provider: Literal["ollama", "cloud", "gemini"] = "gemini"

    # Phase 5: Voice
    voice_stt_provider: Literal["local_whisper", "cloud_openai"] = "cloud_openai"
    voice_tts_provider: Literal["local_piper", "cloud_openai"] = "cloud_openai"

    # Phase 10: Voice Call System (No Twilio — In-App VoIP / Generic SIP Webhook)
    telephony_provider: Literal["in_app_voip", "sip_webhook", "disabled"] = "in_app_voip"
    sip_webhook_url: str | None = None
    sip_webhook_token: str | None = None
    telephony_verified_user_number: str | None = None
    telephony_max_retries: int = 2

    # Phase 11: Home Assistant
    home_assistant_url: str | None = None
    home_assistant_token: str | None = None
    mqtt_broker_host: str = "localhost"
    mqtt_broker_port: int = 1883

    # CORS & Rate Limiting
    cors_origins: list[str] = ["http://localhost:1420", "http://localhost:5173"]
    rate_limit_requests_per_minute: int = 120


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings."""
    return Settings()
