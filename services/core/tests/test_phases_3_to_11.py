from httpx import AsyncClient

from tests.conftest import register_test_user


async def test_memory_5_layers_and_ranking(client: AsyncClient) -> None:
    auth = await register_test_user(client)
    headers = {"Authorization": f"Bearer {auth['tokens']['access_token']}"}

    for layer, content, pinned in [
        ("working", "Currently debugging Rust PC agent", False),
        ("semantic", "User develops DIAN AI in Python and Rust", True),
        ("preference", "User prefers dark-first UI", False),
    ]:
        resp = await client.post(
            "/api/v1/memory",
            headers=headers,
            json={"layer": layer, "content": content, "importance_score": 0.8, "is_pinned": pinned},
        )
        assert resp.status_code == 201, resp.text

    search = await client.get("/api/v1/memory?query=Rust", headers=headers)
    assert search.status_code == 200
    items = search.json()
    assert len(items) == 3
    assert items[0]["layer"] == "semantic"

    mem_id = items[0]["id"]
    upd = await client.patch(f"/api/v1/memory/{mem_id}", headers=headers, json={"user_verified": True})
    assert upd.status_code == 200

    deleted = await client.delete(f"/api/v1/memory/{mem_id}", headers=headers)
    assert deleted.status_code == 204


async def test_voice_state_machine_and_interrupt(client: AsyncClient) -> None:
    auth = await register_test_user(client)
    headers = {"Authorization": f"Bearer {auth['tokens']['access_token']}"}

    r1 = await client.post(
        "/api/v1/voice/state", headers=headers, json={"state": "speaking", "continuous_mode": True}
    )
    assert r1.status_code == 200
    assert r1.json()["state"] == "speaking"

    r2 = await client.post("/api/v1/voice/interrupt", headers=headers)
    assert r2.status_code == 200
    assert r2.json()["interrupted"] is True
    assert r2.json()["state"] == "listening"


async def test_events_notifications_tasks_approvals_and_safety_gates(client: AsyncClient) -> None:
    auth = await register_test_user(client)
    headers = {"Authorization": f"Bearer {auth['tokens']['access_token']}"}

    # Event ingestion
    ev = await client.post(
        "/api/v1/events",
        headers=headers,
        json={"source": "pc_agent", "event_type": "cpu_spike", "priority": "high", "relevance_score": 0.9},
    )
    assert ev.status_code == 201

    # Notification deduplication
    n1 = await client.post(
        "/api/v1/notifications",
        headers=headers,
        json={"category": "urgent", "title": "CPU Alert", "body": "95% usage", "dedup_key": "cpu-95"},
    )
    assert n1.status_code == 201
    n2 = await client.post(
        "/api/v1/notifications",
        headers=headers,
        json={"category": "urgent", "title": "CPU Alert", "body": "95% usage", "dedup_key": "cpu-95"},
    )
    assert n2.json()["delivery_status"] == "deduplicated"

    # Tasks & Approvals
    tk = await client.post("/api/v1/tasks", headers=headers, json={"title": "Review audit logs", "priority": "high"})
    assert tk.status_code == 201

    ap = await client.post(
        "/api/v1/approvals",
        headers=headers,
        json={"agent_slug": "pc_control", "scope": "pc:app_launch", "action": "launch notepad", "risk_level": "high"},
    )
    assert ap.status_code == 201
    ap_id = ap.json()["id"]

    dec = await client.post(f"/api/v1/approvals/{ap_id}/decide", headers=headers, json={"decision": "approved"})
    assert dec.status_code == 200
    assert dec.json()["status"] == "approved"

    # Smart home hazardous domain confirmation gate
    sh = await client.post(
        "/api/v1/smart-home/actuate",
        headers=headers,
        json={"entity_id": "lock.front_door", "service": "unlock", "confirmed": False},
    )
    assert sh.status_code == 409

    # Models provider & usage endpoints (shows configured default provider)
    prov = await client.get("/api/v1/models/providers", headers=headers)
    assert prov.status_code == 200
    providers_list = prov.json()["providers"]
    assert len(providers_list) >= 1
    assert any(p["provider"] == "gemini" and p["is_default"] is True for p in providers_list)

    # PC metrics and power confirmation gate
    pc_metrics = await client.get("/api/v1/pc/metrics", headers=headers)
    assert pc_metrics.status_code == 200
    assert pc_metrics.json()["ram_total_gb"] > 0

    power_unconfirmed = await client.post(
        "/api/v1/pc/power", headers=headers, json={"action": "shutdown", "confirmed": False}
    )
    assert power_unconfirmed.status_code == 409

    wol_resp = await client.post(
        "/api/v1/pc/wake",
        headers=headers,
        json={"mac_address": "AA:BB:CC:DD:EE:FF", "broadcast_ip": "127.0.0.1", "port": 9},
    )
    assert wol_resp.status_code == 200
    assert wol_resp.json()["status"] == "magic_packet_sent"

    # In-app AI voice call ring -> answer -> end flow
    call_resp = await client.post(
        "/api/v1/calls/outbound",
        headers=headers,
        json={"message": "Ada jadwal penting dalam 15 menit.", "override_quiet_hours": True},
    )
    assert call_resp.status_code == 201
    call_id = call_resp.json()["id"]
    assert call_resp.json()["status"] == "ringing"

    ans = await client.post(f"/api/v1/calls/{call_id}/respond", headers=headers, json={"action": "answer"})
    assert ans.status_code == 200
    assert ans.json()["status"] == "answered"

    end = await client.post(f"/api/v1/calls/{call_id}/respond", headers=headers, json={"action": "end"})
    assert end.status_code == 200
    assert end.json()["status"] == "completed"
