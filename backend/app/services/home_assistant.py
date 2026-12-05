from typing import Any
import httpx

from app.core.config import Settings

SUPPORTED_DOMAINS = {"light", "fan", "media_player", "automation", "scene", "switch"}


class HomeAssistantClient:
    """Real Home Assistant REST API client with capability detection."""

    def __init__(self, settings: Settings) -> None:
        self.base_url = settings.ha_url.strip().rstrip("/")
        self.token = settings.ha_token.strip()

    @property
    def is_configured(self) -> bool:
        return bool(self.base_url and self.token)

    def _headers(self) -> dict[str, str]:
        return {
            "Authorization": f"Bearer {self.token}",
            "Content-Type": "application/json",
        }

    async def check_health(self) -> dict[str, Any]:
        if not self.is_configured:
            return {"status": "unconfigured"}
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                r = await client.get(f"{self.base_url}/api/", headers=self._headers())
                return {"status": "online" if r.status_code < 400 else "error", "code": r.status_code}
        except Exception as exc:
            return {"status": "offline", "error": str(exc)}

    async def list_devices(self) -> list[dict[str, Any]]:
        if not self.is_configured:
            raise RuntimeError("Home Assistant URL atau token belum dikonfigurasi.")
        async with httpx.AsyncClient(timeout=8.0) as client:
            r = await client.get(f"{self.base_url}/api/states", headers=self._headers())
            r.raise_for_status()
            states = r.json()

        devices = []
        for item in states:
            entity_id = item.get("entity_id", "")
            domain = entity_id.split(".")[0] if "." in entity_id else ""
            if domain not in SUPPORTED_DOMAINS:
                continue
            attrs = item.get("attributes", {})
            devices.append(
                {
                    "entity_id": entity_id,
                    "domain": domain,
                    "name": attrs.get("friendly_name", entity_id),
                    "state": item.get("state", "unknown"),
                    "supported_features": attrs.get("supported_features", 0),
                    "brightness": attrs.get("brightness"),
                    "percentage": attrs.get("percentage"),
                    "supported_color_modes": attrs.get("supported_color_modes", []),
                }
            )
        return devices

    async def call_service(
        self, domain: str, service: str, entity_id: str, data: dict[str, Any] | None = None
    ) -> dict[str, Any]:
        if not self.is_configured:
            raise RuntimeError("Home Assistant URL atau token belum dikonfigurasi.")
        if domain not in SUPPORTED_DOMAINS:
            raise ValueError(f"Domain '{domain}' tidak diizinkan.")
        payload: dict[str, Any] = {"entity_id": entity_id}
        if data:
            payload.update(data)
        async with httpx.AsyncClient(timeout=8.0) as client:
            r = await client.post(
                f"{self.base_url}/api/services/{domain}/{service}",
                headers=self._headers(),
                json=payload,
            )
            r.raise_for_status()
            return {"status": "ok", "entity_id": entity_id, "service": f"{domain}.{service}"}
