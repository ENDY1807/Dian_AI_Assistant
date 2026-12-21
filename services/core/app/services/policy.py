from app.db.models import Agent, User
from app.schemas.agent import PolicyEvaluateResponse

ROLE_ALLOWED_RISK_TIERS: dict[str, set[str]] = {
    "owner": {"low", "medium", "high", "critical"},
    "admin": {"low", "medium", "high", "critical"},
    "member": {"low", "medium", "high"},
    "viewer": {"low"},
}


def evaluate_agent_policy(
    *,
    user: User,
    agent: Agent,
    scope: str,
    triggered_by_untrusted_content: bool = False,
) -> PolicyEvaluateResponse:
    """Evaluate whether an agent action is allowed, needs approval, or is denied."""
    if user.emergency_stop:
        return PolicyEvaluateResponse(
            decision="deny",
            reason="Global emergency stop is active.",
            risk_tier=agent.risk_tier,
            agent_slug=agent.slug,
            scope=scope,
        )

    if not agent.is_enabled:
        return PolicyEvaluateResponse(
            decision="deny",
            reason=f"Agent '{agent.slug}' is currently disabled.",
            risk_tier=agent.risk_tier,
            agent_slug=agent.slug,
            scope=scope,
        )

    allowed_tiers = ROLE_ALLOWED_RISK_TIERS.get(user.role, set())
    if agent.risk_tier not in allowed_tiers:
        return PolicyEvaluateResponse(
            decision="deny",
            reason=f"Role '{user.role}' cannot invoke '{agent.risk_tier}' risk tier.",
            risk_tier=agent.risk_tier,
            agent_slug=agent.slug,
            scope=scope,
        )

    if triggered_by_untrusted_content:
        return PolicyEvaluateResponse(
            decision="deny",
            reason="Untrusted external content cannot directly trigger agent execution.",
            risk_tier=agent.risk_tier,
            agent_slug=agent.slug,
            scope=scope,
        )

    if scope in agent.requires_approval_scopes:
        return PolicyEvaluateResponse(
            decision="require_approval",
            reason=f"Scope '{scope}' requires explicit user confirmation.",
            risk_tier=agent.risk_tier,
            agent_slug=agent.slug,
            scope=scope,
        )

    if scope in agent.allowed_scopes:
        return PolicyEvaluateResponse(
            decision="allow",
            reason="Scope is within agent's auto-approved boundaries.",
            risk_tier=agent.risk_tier,
            agent_slug=agent.slug,
            scope=scope,
        )

    return PolicyEvaluateResponse(
        decision="deny",
        reason=f"Scope '{scope}' is not declared for agent '{agent.slug}'.",
        risk_tier=agent.risk_tier,
        agent_slug=agent.slug,
        scope=scope,
    )
