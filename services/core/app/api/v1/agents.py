from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context, require_roles
from app.db.models import Agent
from app.db.session import get_db
from app.schemas.agent import (
    AgentOut,
    AgentUpdateRequest,
    PolicyEvaluateRequest,
    PolicyEvaluateResponse,
)
from app.services.audit import record_audit_event
from app.services.policy import evaluate_agent_policy

router = APIRouter(prefix="/agents", tags=["Agents"])


@router.get("", response_model=list[AgentOut])
async def list_agents(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[AgentOut]:
    """List all specialized DIAN AI agents and their permission boundaries."""
    result = await db.scalars(select(Agent).order_by(Agent.slug.asc()))
    return [AgentOut.model_validate(a) for a in result.all()]


class AgentUpdateRequest(BaseModel):
    is_enabled: bool | None = None
    allowed_scopes: list[str] | None = None
    requires_approval_scopes: list[str] | None = None


@router.patch("/{slug}", response_model=AgentOut)
async def update_agent(
    slug: str,
    payload: AgentUpdateRequest,
    request: Request,
    ctx: AuthContext = Depends(require_roles("owner", "admin")),
    db: AsyncSession = Depends(get_db),
) -> AgentOut:
    """Enable/disable an agent or update its permission scopes."""
    agent = await db.scalar(select(Agent).where(Agent.slug == slug))
    if agent is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "AGENT_NOT_FOUND", "message": f"Agent '{slug}' not found."},
        )

    if payload.is_enabled is not None:
        agent.is_enabled = payload.is_enabled
    if payload.allowed_scopes is not None:
        agent.allowed_scopes = payload.allowed_scopes
    if payload.requires_approval_scopes is not None:
        agent.requires_approval_scopes = payload.requires_approval_scopes
    await db.commit()
    await db.refresh(agent)

    await record_audit_event(
        db,
        action="agent.toggle",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug=agent.slug,
        ip_address=request.client.host if request.client else None,
        details={"is_enabled": agent.is_enabled},
    )
    return AgentOut.model_validate(agent)


@router.post("/evaluate", response_model=PolicyEvaluateResponse)
async def evaluate_policy(
    payload: PolicyEvaluateRequest,
    request: Request,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> PolicyEvaluateResponse:
    """Evaluate whether a requested agent scope is allowed, requires approval, or is denied."""
    agent = await db.scalar(select(Agent).where(Agent.slug == payload.agent_slug))
    if agent is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "AGENT_NOT_FOUND", "message": f"Agent '{payload.agent_slug}' not found."},
        )

    result = evaluate_agent_policy(
        user=ctx.user,
        agent=agent,
        scope=payload.scope,
        triggered_by_untrusted_content=payload.triggered_by_untrusted_content,
    )

    await record_audit_event(
        db,
        action="policy.evaluate",
        outcome="denied" if result.decision == "deny" else (
            "pending_approval" if result.decision == "require_approval" else "success"
        ),
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug=agent.slug,
        resource=payload.target,
        ip_address=request.client.host if request.client else None,
        details={"scope": payload.scope, "decision": result.decision, "reason": result.reason},
    )
    return result
