from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field


class AgentOut(BaseModel):
    id: str
    slug: str
    name: str
    description: str
    is_enabled: bool
    risk_tier: str
    allowed_scopes: list[str]
    requires_approval_scopes: list[str]

    model_config = {"from_attributes": True}


class AgentUpdateRequest(BaseModel):
    is_enabled: bool


class PolicyEvaluateRequest(BaseModel):
    agent_slug: str = Field(min_length=1, max_length=64)
    scope: str = Field(min_length=1, max_length=128)
    target: str | None = Field(default=None, max_length=256)
    triggered_by_untrusted_content: bool = False


class PolicyEvaluateResponse(BaseModel):
    decision: Literal["allow", "require_approval", "deny"]
    reason: str
    risk_tier: str
    agent_slug: str
    scope: str


class AuditLogOut(BaseModel):
    id: str
    user_id: str | None
    device_id: str | None
    agent_slug: str | None
    action: str
    resource: str | None
    outcome: str
    ip_address: str | None
    details: dict[str, Any]
    created_at: datetime

    model_config = {"from_attributes": True}


class SystemStatusOut(BaseModel):
    status: Literal["operational", "emergency_stop"]
    app_name: str
    environment: str
    emergency_stop: bool
    total_agents: int
    enabled_agents: int
    connected_devices: int


class EmergencyStopRequest(BaseModel):
    active: bool
    reason: str = Field(default="User triggered emergency stop", max_length=256)
