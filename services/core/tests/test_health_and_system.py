from httpx import AsyncClient

from tests.conftest import register_test_user


async def test_health_probes(client: AsyncClient) -> None:
    live = await client.get("/api/v1/health/live")
    assert live.status_code == 200
    assert live.json() == {"status": "alive"}
    assert "X-Request-ID" in live.headers

    ready = await client.get("/api/v1/health/ready")
    assert ready.status_code == 200
    assert ready.json()["database"] == "connected"


async def test_system_status_and_emergency_stop(client: AsyncClient) -> None:
    auth = await register_test_user(client)
    headers = {"Authorization": f"Bearer {auth['tokens']['access_token']}"}

    status_resp = await client.get("/api/v1/system/status", headers=headers)
    assert status_resp.status_code == 200
    body = status_resp.json()
    assert body["status"] == "operational"
    assert body["total_agents"] == 11
    assert body["enabled_agents"] == 11
    assert body["connected_devices"] == 1

    stop_resp = await client.post(
        "/api/v1/system/emergency-stop",
        headers=headers,
        json={"active": True, "reason": "Manual test drill"},
    )
    assert stop_resp.status_code == 200
    assert stop_resp.json()["emergency_stop"] is True
    assert stop_resp.json()["status"] == "emergency_stop"

    clear_resp = await client.post(
        "/api/v1/system/emergency-stop",
        headers=headers,
        json={"active": False, "reason": "Drill complete"},
    )
    assert clear_resp.status_code == 200
    assert clear_resp.json()["emergency_stop"] is False
