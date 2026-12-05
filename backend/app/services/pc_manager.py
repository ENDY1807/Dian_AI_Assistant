import asyncio
from typing import Any
import httpx
from wakeonlan import send_magic_packet

from app.core.config import Settings

ALLOWED_POWER_ACTIONS = {"shutdown", "restart", "sleep"}


class PCManager:
    """Manages Dell OptiPlex 3080 via Wake-on-LAN and Windows 11 PC Agent."""

    def __init__(self, settings: Settings) -> None:
        self.pc_name = settings.pc_name
        self.pc_ip = settings.pc_ip.strip()
        self.pc_mac = settings.pc_mac.strip()
        self.broadcast = settings.pc_broadcast.strip() or "255.255.255.255"
        self.agent_url = settings.pc_agent_url.strip().rstrip("/")
        self.agent_token = settings.pc_agent_token.strip()

    async def wake_pc(self) -> dict[str, Any]:
        if not self.pc_mac:
            raise RuntimeError("PC_MAC belum dikonfigurasi.")
        send_magic_packet(self.pc_mac, ip_address=self.broadcast)
        # Never claim PC is ON just because packet was sent — verify via agent/network.
        await asyncio.sleep(1.0)
        verified = await self.get_status()
        return {
            "packet_sent": True,
            "mac": self.pc_mac,
            "verified_online": verified.get("online", False),
            "status": verified,
        }

    async def get_status(self) -> dict[str, Any]:
        if not self.agent_url:
            return {
                "pc_name": self.pc_name,
                "online": False,
                "configured": False,
                "detail": "PC_AGENT_URL belum dikonfigurasi.",
            }
        headers = (
            {"Authorization": f"Bearer {self.agent_token}"} if self.agent_token else {}
        )
        try:
            async with httpx.AsyncClient(timeout=4.0) as client:
                r = await client.get(f"{self.agent_url}/metrics", headers=headers)
                r.raise_for_status()
                data = r.json()
                data["pc_name"] = self.pc_name
                data["online"] = True
                data["configured"] = True
                return data
        except Exception as exc:
            return {
                "pc_name": self.pc_name,
                "online": False,
                "configured": True,
                "detail": str(exc),
            }

    async def get_notifications(self) -> list[dict[str, Any]]:
        if not self.agent_url:
            return []
        headers = (
            {"Authorization": f"Bearer {self.agent_token}"} if self.agent_token else {}
        )
        try:
            async with httpx.AsyncClient(timeout=4.0) as client:
                r = await client.get(f"{self.agent_url}/notifications", headers=headers)
                r.raise_for_status()
                return r.json()
        except Exception as exc:
            return [
                {
                    "id": "pc-offline",
                    "level": "warning",
                    "title": f"{self.pc_name} Offline",
                    "message": f"PC Agent tidak dapat dihubungi ({exc})",
                }
            ]

    async def send_power_action(self, action: str, confirmed: bool) -> dict[str, Any]:
        if action not in ALLOWED_POWER_ACTIONS:
            raise ValueError(f"Aksi '{action}' tidak diizinkan.")
        if not confirmed:
            raise ValueError("Aksi daya PC membutuhkan konfirmasi eksplisit.")
        if not self.agent_url or not self.agent_token:
            raise RuntimeError("PC_AGENT_URL atau PC_AGENT_TOKEN belum dikonfigurasi.")

        async with httpx.AsyncClient(timeout=6.0) as client:
            r = await client.post(
                f"{self.agent_url}/power",
                headers={"Authorization": f"Bearer {self.agent_token}"},
                json={"action": action, "confirmed": True},
            )
            r.raise_for_status()
            return r.json()
