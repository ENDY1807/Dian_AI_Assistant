import re
from typing import Literal

import httpx
from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field, HttpUrl
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.db.models import CommunicationDraft, ResearchReport
from app.db.session import get_db
from app.services.audit import record_audit_event

router = APIRouter(tags=["Research & Communications"])


class ResearchRunRequest(BaseModel):
    query: str = Field(min_length=2, max_length=500)
    urls: list[HttpUrl] = Field(min_length=1, max_length=5)


class DraftCreateRequest(BaseModel):
    channel: Literal["email", "message"]
    recipient: str = Field(min_length=1, max_length=320)
    subject: str | None = Field(default=None, max_length=256)
    body: str = Field(min_length=1, max_length=8000)


def _extract_title_and_snippet(html: str) -> tuple[str, str]:
    title_match = re.search(r"<title[^>]*>(.*?)</title>", html, re.IGNORECASE | re.DOTALL)
    title = re.sub(r"\s+", " ", title_match.group(1)).strip() if title_match else "Untitled"
    text = re.sub(r"<script[^>]*>.*?</script>", " ", html, flags=re.IGNORECASE | re.DOTALL)
    text = re.sub(r"<style[^>]*>.*?</style>", " ", text, flags=re.IGNORECASE | re.DOTALL)
    text = re.sub(r"<[^>]+>", " ", text)
    text = re.sub(r"\s+", " ", text).strip()
    return title[:160], text[:600]


@router.post("/research", status_code=status.HTTP_201_CREATED)
async def run_web_research(
    payload: ResearchRunRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Fetch accessible URLs, extract verified snippets, and record inaccessible sources honestly."""
    sources: list[dict[str, object]] = []
    claims: list[dict[str, object]] = []

    async with httpx.AsyncClient(timeout=10.0, follow_redirects=True) as client:
        for url in payload.urls:
            url_str = str(url)
            try:
                resp = await client.get(url_str, headers={"User-Agent": "DIAN-AI-Research/0.2"})
                resp.raise_for_status()
                title, snippet = _extract_title_and_snippet(resp.text)
                sources.append(
                    {
                        "url": url_str,
                        "status": "accessible",
                        "http_status": resp.status_code,
                        "title": title,
                    }
                )
                claims.append(
                    {
                        "source_url": url_str,
                        "excerpt": snippet,
                        "verification": "fetched_from_source",
                    }
                )
            except Exception as exc:
                sources.append(
                    {
                        "url": url_str,
                        "status": "inaccessible",
                        "error": str(exc),
                    }
                )

    accessible_count = sum(1 for s in sources if s["status"] == "accessible")
    summary = (
        f"Research on '{payload.query}': {accessible_count}/{len(sources)} sources accessible."
    )

    report = ResearchReport(
        user_id=ctx.user.id,
        query=payload.query,
        summary=summary,
        claims_json=claims,
        sources_json=sources,
    )
    db.add(report)
    await db.commit()
    await db.refresh(report)
    return {
        "id": report.id,
        "query": report.query,
        "summary": report.summary,
        "claims": report.claims_json,
        "sources": report.sources_json,
        "created_at": report.created_at.isoformat(),
    }


@router.get("/research")
async def list_research_reports(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    rows = (
        await db.scalars(
            select(ResearchReport)
            .where(ResearchReport.user_id == ctx.user.id)
            .order_by(ResearchReport.created_at.desc())
        )
    ).all()
    return [
        {
            "id": r.id,
            "query": r.query,
            "summary": r.summary,
            "sources": r.sources_json,
            "created_at": r.created_at.isoformat(),
        }
        for r in rows
    ]


@router.post("/communications/drafts", status_code=status.HTTP_201_CREATED)
async def create_draft(
    payload: DraftCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    """Create a communication draft requiring explicit approval before sending."""
    draft = CommunicationDraft(
        user_id=ctx.user.id,
        channel=payload.channel,
        recipient=payload.recipient,
        subject=payload.subject,
        body=payload.body,
        status="pending_approval",
    )
    db.add(draft)
    await db.commit()
    await db.refresh(draft)
    return {
        "id": draft.id,
        "channel": draft.channel,
        "recipient": draft.recipient,
        "status": draft.status,
        "created_at": draft.created_at.isoformat(),
    }


@router.get("/communications/drafts")
async def list_drafts(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    rows = (
        await db.scalars(
            select(CommunicationDraft)
            .where(CommunicationDraft.user_id == ctx.user.id)
            .order_by(CommunicationDraft.created_at.desc())
        )
    ).all()
    return [
        {
            "id": d.id,
            "channel": d.channel,
            "recipient": d.recipient,
            "subject": d.subject,
            "body": d.body,
            "status": d.status,
            "created_at": d.created_at.isoformat(),
        }
        for d in rows
    ]


@router.post("/communications/drafts/{draft_id}/approve")
async def approve_draft(
    draft_id: str,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, str]:
    draft = await db.scalar(
        select(CommunicationDraft).where(
            CommunicationDraft.id == draft_id, CommunicationDraft.user_id == ctx.user.id
        )
    )
    if draft is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "DRAFT_NOT_FOUND", "message": "Draft not found."},
        )
    draft.status = "approved"
    await db.commit()
    await record_audit_event(
        db,
        action="comm.draft_approved",
        outcome="success",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug="communication",
        resource=draft.id,
    )
    return {"id": draft.id, "status": draft.status}
