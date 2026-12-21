from datetime import datetime
from typing import Literal

from pydantic import BaseModel, EmailStr, Field

DeviceType = Literal["desktop", "android", "pc_agent", "web", "smart_hub"]


class DeviceRegistrationInput(BaseModel):
    name: str = Field(min_length=1, max_length=128)
    device_type: DeviceType
    platform: str = Field(min_length=1, max_length=64)
    fingerprint: str = Field(min_length=8, max_length=256)


class RegisterRequest(BaseModel):
    email: EmailStr
    username: str = Field(min_length=3, max_length=64, pattern=r"^[a-zA-Z0-9_.-]+$")
    password: str = Field(min_length=10, max_length=128)
    device: DeviceRegistrationInput


class LoginRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)
    device: DeviceRegistrationInput


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=16, max_length=512)


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int


class UserOut(BaseModel):
    id: str
    email: str
    username: str
    role: str
    is_active: bool
    emergency_stop: bool
    created_at: datetime

    model_config = {"from_attributes": True}


class DeviceOut(BaseModel):
    id: str
    user_id: str
    name: str
    device_type: str
    platform: str
    status: str
    trust_level: str
    last_seen_at: datetime | None
    created_at: datetime

    model_config = {"from_attributes": True}


class AuthResponse(BaseModel):
    user: UserOut
    device: DeviceOut
    tokens: TokenPair
