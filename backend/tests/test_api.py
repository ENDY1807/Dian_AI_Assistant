from fastapi.testclient import TestClient

from app.core.config import get_settings
from app.main import app


def test_health_endpoint(monkeypatch):
    monkeypatch.setenv("DIAN_API_TOKEN", "test-secret-token")
    get_settings.cache_clear()
    client = TestClient(app)
    resp = client.get("/api/v1/health")
    assert resp.status_code == 200
    data = resp.json()
    assert data["status"] == "online"
    assert data["app"] == "DIAN Backend"


def test_auth_rejects_missing_token(monkeypatch):
    monkeypatch.setenv("DIAN_API_TOKEN", "test-secret-token")
    get_settings.cache_clear()
    client = TestClient(app)
    resp = client.get("/api/v1/memories")
    assert resp.status_code == 401


def test_memory_blocks_sensitive_keywords(monkeypatch, tmp_path):
    monkeypatch.setenv("DIAN_API_TOKEN", "test-secret-token")
    monkeypatch.setenv("DIAN_DB_PATH", str(tmp_path / "test.db"))
    get_settings.cache_clear()
    client = TestClient(app)
    resp = client.post(
        "/api/v1/memories",
        headers={"Authorization": "Bearer test-secret-token"},
        json={
            "category": "Notes",
            "title": "My router password",
            "content": "secret123",
        },
    )
    assert resp.status_code == 400
