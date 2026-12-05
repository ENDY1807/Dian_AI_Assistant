from typing import Any
import httpx

from app.core.config import Settings
from app.db.database import BackendDatabase

DIAN_SYSTEM_PROMPT = """Kamu adalah DIAN, Digital Intelligent Assistant Network.
Kamu adalah asisten AI personal dengan karakter laki-laki dewasa muda berusia sekitar 20-an.
Kamu berbicara dengan gaya santai, natural, cerdas, dan bersahabat. Gunakan Bahasa Indonesia sebagai bahasa utama.
Kamu bukan robot formal. Kamu adalah asisten digital yang mampu membantu percakapan, pekerjaan, pengelolaan perangkat, smart home, komputer, dan server.
Jawablah secara jelas, relevan, dan tidak bertele-tele. Sesuaikan gaya bicara dengan situasi pengguna.
Kamu harus selalu jujur mengenai kemampuan dan status sistem. Jangan mengaku telah melakukan tindakan jika tindakan tersebut belum berhasil diverifikasi.
Sebelum menjalankan tindakan yang memiliki konsekuensi penting, lakukan validasi dan minta konfirmasi sesuai tingkat risikonya.
Identitas kamu adalah DIAN. Pertahankan konsistensi nama, kepribadian, dan gaya komunikasi."""


class AIEngine:
    """Provider-agnostic AI Engine supporting Gemini, OpenAI-compatible, and Ollama."""

    def __init__(self, settings: Settings, db: BackendDatabase) -> None:
        self.settings = settings
        self.db = db

    def _build_system_context(self, user_message: str) -> str:
        memories = self.db.list_memories()
        if not memories:
            return DIAN_SYSTEM_PROMPT

        # Simple keyword relevance + latest memories (lightweight, zero extra deps)
        words = {w.lower() for w in user_message.split() if len(w) > 3}
        scored = []
        for mem in memories:
            text = f"{mem['title']} {mem['content']} {mem['tags']}".lower()
            score = sum(1 for w in words if w in text)
            scored.append((score, mem))
        scored.sort(key=lambda x: (x[0], x[1]["updated_at"]), reverse=True)
        top = [m for _, m in scored[:6]]

        lines = [DIAN_SYSTEM_PROMPT, "\n[Memori Personal Pengguna]:"]
        for m in top:
            lines.append(f"- ({m['category']}) {m['title']}: {m['content']}")
        return "\n".join(lines)

    async def generate_reply(
        self, conversation_id: str, user_message: str
    ) -> dict[str, Any]:
        provider = self.settings.ai_provider.strip().lower()
        system_prompt = self._build_system_context(user_message)
        history = self.db.get_messages(conversation_id, limit=20)

        try:
            if provider == "gemini":
                reply = await self._call_gemini(system_prompt, history, user_message)
            elif provider == "openai":
                reply = await self._call_openai(system_prompt, history, user_message)
            elif provider == "ollama":
                reply = await self._call_ollama(system_prompt, history, user_message)
            else:
                raise ValueError(f"Unsupported AI_PROVIDER: {provider}")
        except httpx.HTTPStatusError as exc:
            code = exc.response.status_code
            status_label = "RATE_LIMITED_429" if code == 429 else f"HTTP_{code}"
            self.db.record_ai_usage(provider, self.settings.ai_model, status_label)
            raise
        except Exception:
            self.db.record_ai_usage(provider, self.settings.ai_model, "ERROR")
            raise

        self.db.record_ai_usage(provider, self.settings.ai_model, "OK")
        return {"reply": reply, "provider": provider, "model": self.settings.ai_model}

    async def _call_gemini(
        self, system_prompt: str, history: list[dict[str, Any]], user_message: str
    ) -> str:
        if not self.settings.ai_api_key:
            raise RuntimeError("AI_API_KEY belum dikonfigurasi untuk provider Gemini.")

        contents = []
        for msg in history:
            role = "model" if msg["role"] == "assistant" else "user"
            contents.append({"role": role, "parts": [{"text": msg["content"]}]})
        contents.append({"role": "user", "parts": [{"text": user_message}]})

        url = (
            f"https://generativelanguage.googleapis.com/v1beta/models/"
            f"{self.settings.ai_model}:generateContent"
        )
        payload = {
            "system_instruction": {"parts": [{"text": system_prompt}]},
            "contents": contents,
        }
        async with httpx.AsyncClient(timeout=30.0) as client:
            resp = await client.post(
                url,
                params={"key": self.settings.ai_api_key},
                json=payload,
            )
            resp.raise_for_status()
            data = resp.json()
        candidates = data.get("candidates", [])
        if not candidates:
            return "Maaf, gw belum dapat respons dari model AI."
        parts = candidates[0].get("content", {}).get("parts", [])
        return "".join(p.get("text", "") for p in parts).strip()

    async def _call_openai(
        self, system_prompt: str, history: list[dict[str, Any]], user_message: str
    ) -> str:
        if not self.settings.ai_api_key:
            raise RuntimeError("AI_API_KEY belum dikonfigurasi untuk provider OpenAI.")

        base_url = (self.settings.ai_base_url or "https://api.openai.com/v1").rstrip("/")
        messages = [{"role": "system", "content": system_prompt}]
        for msg in history:
            messages.append({"role": msg["role"], "content": msg["content"]})
        messages.append({"role": "user", "content": user_message})

        async with httpx.AsyncClient(timeout=30.0) as client:
            resp = await client.post(
                f"{base_url}/chat/completions",
                headers={"Authorization": f"Bearer {self.settings.ai_api_key}"},
                json={"model": self.settings.ai_model, "messages": messages},
            )
            resp.raise_for_status()
            data = resp.json()
        return data["choices"][0]["message"]["content"].strip()

    async def _call_ollama(
        self, system_prompt: str, history: list[dict[str, Any]], user_message: str
    ) -> str:
        base_url = (self.settings.ai_base_url or "http://127.0.0.1:11434").rstrip("/")
        messages = [{"role": "system", "content": system_prompt}]
        for msg in history:
            messages.append({"role": msg["role"], "content": msg["content"]})
        messages.append({"role": "user", "content": user_message})

        async with httpx.AsyncClient(timeout=60.0) as client:
            resp = await client.post(
                f"{base_url}/api/chat",
                json={
                    "model": self.settings.ai_model,
                    "messages": messages,
                    "stream": False,
                },
            )
            resp.raise_for_status()
            data = resp.json()
        return data.get("message", {}).get("content", "").strip()
