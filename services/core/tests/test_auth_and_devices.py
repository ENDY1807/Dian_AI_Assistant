from httpx import AsyncClient

from tests.conftest import register_test_user


async def test_register_login_and_refresh_rotation(client: AsyncClient) -> None:
    reg = await register_test_user(client)
    refresh_1 = reg["tokens"]["refresh_token"]

    # Login with same credentials
    login_resp = await client.post(
        "/api/v1/auth/login",
        json={
            "email": "owner@example.com",
            "password": "StrongPassword!123",
            "device": {
                "name": "Test-Workstation",
                "device_type": "desktop",
                "platform": "windows_11",
                "fingerprint": "win11-hw-fp-0001",
            },
        },
    )
    assert login_resp.status_code == 200

    # Refresh token rotation
    ref_resp = await client.post("/api/v1/auth/refresh", json={"refresh_token": refresh_1})
    assert ref_resp.status_code == 200
    refresh_2 = ref_resp.json()["refresh_token"]
    assert refresh_2 != refresh_1

    # Reusing rotated refresh_1 must trigger reuse detection and revoke family
    reuse_resp = await client.post("/api/v1/auth/refresh", json={"refresh_token": refresh_1})
    assert reuse_resp.status_code == 401
    assert reuse_resp.json()["error"]["code"] == "AUTH_REFRESH_REUSED"

    # Now refresh_2 from the same family must also be revoked
    after_reuse = await client.post("/api/v1/auth/refresh", json={"refresh_token": refresh_2})
    assert after_reuse.status_code == 401


async def test_device_registration_heartbeat_and_revocation(client: AsyncClient) -> None:
    reg = await register_test_user(client)
    access_token = reg["tokens"]["access_token"]
    headers = {"Authorization": f"Bearer {access_token}"}

    # Register a second device (Android companion)
    dev_resp = await client.post(
        "/api/v1/devices/register",
        headers=headers,
        json={
            "name": "Pixel-9-Pro",
            "device_type": "android",
            "platform": "android_15",
            "fingerprint": "android-fp-998877",
        },
    )
    assert dev_resp.status_code == 201
    android_id = dev_resp.json()["id"]

    # Heartbeat
    hb = await client.post(f"/api/v1/devices/{android_id}/heartbeat", headers=headers)
    assert hb.status_code == 200
    assert hb.json()["status"] == "online"

    # List devices
    listed = await client.get("/api/v1/devices", headers=headers)
    assert listed.status_code == 200
    assert len(listed.json()) == 2

    # Revoke Android device
    revoked = await client.post(f"/api/v1/devices/{android_id}/revoke", headers=headers)
    assert revoked.status_code == 200
    assert revoked.json()["status"] == "revoked"
