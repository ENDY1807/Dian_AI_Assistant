from httpx import AsyncClient

from tests.conftest import register_test_user


async def test_agents_list_and_policy_evaluation(client: AsyncClient) -> None:
    reg = await register_test_user(client)
    headers = {"Authorization": f"Bearer {reg['tokens']['access_token']}"}

    agents_resp = await client.get("/api/v1/agents", headers=headers)
    assert agents_resp.status_code == 200
    agents = agents_resp.json()
    assert len(agents) == 11
    slugs = {a["slug"] for a in agents}
    assert {"personal_assistant", "pc_control", "smart_home", "research"}.issubset(slugs)

    # 1. Auto-allowed scope
    allow_resp = await client.post(
        "/api/v1/agents/evaluate",
        headers=headers,
        json={"agent_slug": "pc_control", "scope": "pc:system_info"},
    )
    assert allow_resp.status_code == 200
    assert allow_resp.json()["decision"] == "allow"

    # 2. Approval-required scope
    approval_resp = await client.post(
        "/api/v1/agents/evaluate",
        headers=headers,
        json={"agent_slug": "pc_control", "scope": "pc:command_exec", "target": "dir"},
    )
    assert approval_resp.status_code == 200
    assert approval_resp.json()["decision"] == "require_approval"

    # 3. Untrusted content prompt-injection defense
    injection_resp = await client.post(
        "/api/v1/agents/evaluate",
        headers=headers,
        json={
            "agent_slug": "pc_control",
            "scope": "pc:system_info",
            "triggered_by_untrusted_content": True,
        },
    )
    assert injection_resp.status_code == 200
    assert injection_resp.json()["decision"] == "deny"

    # 4. Undeclared scope denied
    unknown_resp = await client.post(
        "/api/v1/agents/evaluate",
        headers=headers,
        json={"agent_slug": "research", "scope": "pc:command_exec"},
    )
    assert unknown_resp.status_code == 200
    assert unknown_resp.json()["decision"] == "deny"

    # 5. Disabled agent denied
    toggle_resp = await client.patch(
        "/api/v1/agents/pc_control",
        headers=headers,
        json={"is_enabled": False},
    )
    assert toggle_resp.status_code == 200
    assert toggle_resp.json()["is_enabled"] is False

    disabled_eval = await client.post(
        "/api/v1/agents/evaluate",
        headers=headers,
        json={"agent_slug": "pc_control", "scope": "pc:system_info"},
    )
    assert disabled_eval.status_code == 200
    assert disabled_eval.json()["decision"] == "deny"

    # 6. Verify audit logs recorded all events
    logs_resp = await client.get("/api/v1/audit-logs", headers=headers)
    assert logs_resp.status_code == 200
    logs = logs_resp.json()
    assert len(logs) >= 6
    assert any(log["action"] == "policy.evaluate" and log["outcome"] == "denied" for log in logs)
