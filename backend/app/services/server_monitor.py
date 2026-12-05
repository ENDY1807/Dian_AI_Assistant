from typing import Any
import httpx
from mcstatus import JavaServer

from app.core.config import Settings


class ServerMonitor:
    """Isolated module for Pterodactyl Panel API and Minecraft server monitoring."""

    def __init__(self, settings: Settings) -> None:
        self.pterodactyl_url = settings.pterodactyl_url.strip().rstrip("/")
        self.pterodactyl_key = settings.pterodactyl_api_key.strip()
        self.minecraft_list = [
            s.strip() for s in settings.minecraft_servers.split(",") if s.strip()
        ]

    async def list_servers(self) -> dict[str, Any]:
        pterodactyl_servers = await self._fetch_pterodactyl()
        minecraft_servers = await self._fetch_minecraft()
        return {
            "pterodactyl": pterodactyl_servers,
            "minecraft": minecraft_servers,
        }

    async def _fetch_pterodactyl(self) -> list[dict[str, Any]]:
        if not self.pterodactyl_url or not self.pterodactyl_key:
            return []
        headers = {
            "Authorization": f"Bearer {self.pterodactyl_key}",
            "Accept": "application/json",
        }
        try:
            async with httpx.AsyncClient(timeout=6.0) as client:
                r = await client.get(f"{self.pterodactyl_url}/api/client", headers=headers)
                r.raise_for_status()
                items = r.json().get("data", [])
            return [
                {
                    "id": item.get("attributes", {}).get("identifier"),
                    "name": item.get("attributes", {}).get("name"),
                    "node": item.get("attributes", {}).get("node"),
                    "status": "listed",
                }
                for item in items
            ]
        except Exception as exc:
            return [{"name": "Pterodactyl Error", "status": "error", "detail": str(exc)}]

    async def _fetch_minecraft(self) -> list[dict[str, Any]]:
        results = []
        for address in self.minecraft_list:
            try:
                server = await JavaServer.async_lookup(address, timeout=4.0)
                status = await server.async_status()
                results.append(
                    {
                        "address": address,
                        "online": True,
                        "players_online": status.players.online,
                        "players_max": status.players.max,
                        "version": status.version.name,
                        "latency_ms": round(status.latency, 1),
                    }
                )
            except Exception as exc:
                results.append(
                    {
                        "address": address,
                        "online": False,
                        "detail": str(exc),
                    }
                )
        return results
