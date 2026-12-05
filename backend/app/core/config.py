from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Environment-driven configuration for DIAN Backend."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    dian_host: str = "0.0.0.0"
    dian_port: int = 8000
    dian_api_token: str = ""
    dian_db_path: str = "./dian_backend.db"

    ai_provider: str = "gemini"  # openai | gemini | ollama
    ai_api_key: str = ""
    ai_model: str = "gemini-3.5-flash-lite"
    ai_base_url: str = ""

    ha_url: str = ""
    ha_token: str = ""

    mqtt_host: str = ""
    mqtt_port: int = 1883
    mqtt_username: str = ""
    mqtt_password: str = ""

    pc_name: str = "Dell OptiPlex 3080"
    pc_ip: str = ""
    pc_mac: str = ""
    pc_broadcast: str = "255.255.255.255"
    pc_agent_url: str = ""
    pc_agent_token: str = ""

    pterodactyl_url: str = ""
    pterodactyl_api_key: str = ""
    minecraft_servers: str = ""  # comma-separated host:port


@lru_cache
def get_settings() -> Settings:
    return Settings()
