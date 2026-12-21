from datetime import datetime, timezone
from uuid import uuid4

from sqlalchemy.orm import DeclarativeBase


def utc_now() -> datetime:
    """Return current UTC datetime."""
    return datetime.now(timezone.utc)


def new_uuid() -> str:
    """Return a new UUIDv4 string."""
    return str(uuid4())


class Base(DeclarativeBase):
    """Base declarative class for all DIAN AI database models."""
