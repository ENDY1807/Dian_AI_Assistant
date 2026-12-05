import sqlite3
import time
import uuid
from contextlib import contextmanager
from typing import Any

from app.core.config import get_settings

SENSITIVE_KEYWORDS = (
    "password",
    "api_key",
    "apikey",
    "secret",
    "token",
    "private_key",
)


class BackendDatabase:
    """Lightweight SQLite store for DIAN Backend conversations, memories, and audit logs."""

    def __init__(self, db_path: str) -> None:
        self.db_path = db_path
        self._init_schema()

    @contextmanager
    def _conn(self):
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        try:
            yield conn
            conn.commit()
        finally:
            conn.close()

    def _init_schema(self) -> None:
        with self._conn() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS conversations (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS messages (
                    id TEXT PRIMARY KEY,
                    conversation_id TEXT NOT NULL,
                    role TEXT NOT NULL,
                    content TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS memories (
                    id TEXT PRIMARY KEY,
                    category TEXT NOT NULL,
                    title TEXT NOT NULL,
                    content TEXT NOT NULL,
                    tags TEXT DEFAULT '',
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS audit_logs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    action TEXT NOT NULL,
                    target TEXT NOT NULL,
                    result TEXT NOT NULL,
                    ip_address TEXT DEFAULT '',
                    detail TEXT DEFAULT '',
                    created_at INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS ai_usage_logs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    provider TEXT NOT NULL,
                    model TEXT NOT NULL,
                    status TEXT NOT NULL,
                    created_at INTEGER NOT NULL
                );
                """
            )

    def add_audit_log(
        self,
        action: str,
        target: str,
        result: str,
        ip_address: str = "",
        detail: str = "",
    ) -> None:
        now = int(time.time() * 1000)
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO audit_logs (action, target, result, ip_address, detail, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (action, target, result, ip_address, detail, now),
            )

    def get_audit_logs(self, limit: int = 50) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                "SELECT * FROM audit_logs ORDER BY created_at DESC LIMIT ?",
                (limit,),
            ).fetchall()
            return [dict(r) for r in rows]

    def record_ai_usage(self, provider: str, model: str, status: str) -> None:
        now = int(time.time() * 1000)
        with self._conn() as conn:
            conn.execute(
                "INSERT INTO ai_usage_logs (provider, model, status, created_at) VALUES (?, ?, ?, ?)",
                (provider, model, status, now),
            )

    def get_ai_usage_summary(self, provider: str, model: str) -> dict[str, Any]:
        now_ms = int(time.time() * 1000)
        one_min_ago = now_ms - 60_000
        # Start of current UTC day
        day_start_ms = (now_ms // 86_400_000) * 86_400_000
        with self._conn() as conn:
            req_min = conn.execute(
                "SELECT COUNT(*) AS c FROM ai_usage_logs WHERE created_at >= ?",
                (one_min_ago,),
            ).fetchone()["c"]
            req_day = conn.execute(
                "SELECT COUNT(*) AS c FROM ai_usage_logs WHERE created_at >= ?",
                (day_start_ms,),
            ).fetchone()["c"]
            last = conn.execute(
                "SELECT status, created_at FROM ai_usage_logs ORDER BY created_at DESC LIMIT 1"
            ).fetchone()
        return {
            "provider": provider,
            "model": model,
            "requests_last_minute": req_min,
            "requests_today": req_day,
            "last_status": last["status"] if last else "IDLE",
        }

    # Conversations & Messages
    def create_conversation(self, title: str = "Percakapan Baru") -> dict[str, Any]:
        conv_id = str(uuid.uuid4())
        now = int(time.time() * 1000)
        with self._conn() as conn:
            conn.execute(
                "INSERT INTO conversations (id, title, created_at, updated_at) VALUES (?, ?, ?, ?)",
                (conv_id, title, now, now),
            )
        return {"id": conv_id, "title": title, "created_at": now, "updated_at": now}

    def list_conversations(self, query: str = "") -> list[dict[str, Any]]:
        with self._conn() as conn:
            if query.strip():
                like = f"%{query.strip()}%"
                rows = conn.execute(
                    "SELECT * FROM conversations WHERE title LIKE ? ORDER BY updated_at DESC",
                    (like,),
                ).fetchall()
            else:
                rows = conn.execute(
                    "SELECT * FROM conversations ORDER BY updated_at DESC"
                ).fetchall()
            return [dict(r) for r in rows]

    def delete_conversation(self, conversation_id: str) -> None:
        with self._conn() as conn:
            conn.execute("DELETE FROM messages WHERE conversation_id = ?", (conversation_id,))
            conn.execute("DELETE FROM conversations WHERE id = ?", (conversation_id,))

    def add_message(self, conversation_id: str, role: str, content: str) -> dict[str, Any]:
        msg_id = str(uuid.uuid4())
        now = int(time.time() * 1000)
        with self._conn() as conn:
            existing = conn.execute(
                "SELECT id FROM conversations WHERE id = ?", (conversation_id,)
            ).fetchone()
            if not existing:
                conn.execute(
                    "INSERT INTO conversations (id, title, created_at, updated_at) VALUES (?, ?, ?, ?)",
                    (conversation_id, content[:40] or "Percakapan", now, now),
                )
            conn.execute(
                "INSERT INTO messages (id, conversation_id, role, content, created_at) VALUES (?, ?, ?, ?, ?)",
                (msg_id, conversation_id, role, content, now),
            )
            conn.execute(
                "UPDATE conversations SET updated_at = ? WHERE id = ?",
                (now, conversation_id),
            )
        return {
            "id": msg_id,
            "conversation_id": conversation_id,
            "role": role,
            "content": content,
            "created_at": now,
        }

    def get_messages(self, conversation_id: str, limit: int = 30) -> list[dict[str, Any]]:
        with self._conn() as conn:
            rows = conn.execute(
                """
                SELECT * FROM messages
                WHERE conversation_id = ?
                ORDER BY created_at ASC
                LIMIT ?
                """,
                (conversation_id, limit),
            ).fetchall()
            return [dict(r) for r in rows]

    # Personal Memory System
    def create_memory(
        self, category: str, title: str, content: str, tags: str = ""
    ) -> dict[str, Any]:
        lowered = f"{title} {content}".lower()
        if any(k in lowered for k in SENSITIVE_KEYWORDS):
            raise ValueError(
                "Jangan menyimpan password, API key, atau token autentikasi sebagai memori biasa."
            )
        mem_id = str(uuid.uuid4())
        now = int(time.time() * 1000)
        with self._conn() as conn:
            conn.execute(
                """
                INSERT INTO memories (id, category, title, content, tags, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (mem_id, category, title, content, tags, now, now),
            )
        return {
            "id": mem_id,
            "category": category,
            "title": title,
            "content": content,
            "tags": tags,
            "created_at": now,
            "updated_at": now,
        }

    def list_memories(self, category: str = "", query: str = "") -> list[dict[str, Any]]:
        sql = "SELECT * FROM memories WHERE 1=1"
        params: list[Any] = []
        if category.strip():
            sql += " AND category = ?"
            params.append(category.strip())
        if query.strip():
            sql += " AND (title LIKE ? OR content LIKE ? OR tags LIKE ?)"
            like = f"%{query.strip()}%"
            params.extend([like, like, like])
        sql += " ORDER BY updated_at DESC"
        with self._conn() as conn:
            rows = conn.execute(sql, params).fetchall()
            return [dict(r) for r in rows]

    def update_memory(
        self, mem_id: str, category: str, title: str, content: str, tags: str = ""
    ) -> dict[str, Any] | None:
        lowered = f"{title} {content}".lower()
        if any(k in lowered for k in SENSITIVE_KEYWORDS):
            raise ValueError(
                "Jangan menyimpan password, API key, atau token autentikasi sebagai memori biasa."
            )
        now = int(time.time() * 1000)
        with self._conn() as conn:
            cur = conn.execute(
                """
                UPDATE memories
                SET category = ?, title = ?, content = ?, tags = ?, updated_at = ?
                WHERE id = ?
                """,
                (category, title, content, tags, now, mem_id),
            )
            if cur.rowcount == 0:
                return None
            row = conn.execute("SELECT * FROM memories WHERE id = ?", (mem_id,)).fetchone()
            return dict(row) if row else None

    def delete_memory(self, mem_id: str) -> bool:
        with self._conn() as conn:
            cur = conn.execute("DELETE FROM memories WHERE id = ?", (mem_id,))
            return cur.rowcount > 0


_db_instance: BackendDatabase | None = None


def get_db() -> BackendDatabase:
    global _db_instance
    if _db_instance is None:
        _db_instance = BackendDatabase(get_settings().dian_db_path)
    return _db_instance
