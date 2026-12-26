from datetime import datetime
from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import AuthContext, get_auth_context
from app.db.base import utc_now
from app.db.models import ApprovalRequest, TaskItem
from app.db.session import get_db
from app.services.audit import record_audit_event
from app.services.pc_actions import run_approved_shell_command

router = APIRouter(tags=["Tasks & Approvals"])


class TaskCreateRequest(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    description: str | None = Field(default=None, max_length=2000)
    priority: Literal["low", "normal", "high", "urgent"] = "normal"
    due_at: datetime | None = None


class TaskUpdateRequest(BaseModel):
    status: Literal["pending", "in_progress", "completed", "cancelled"] | None = None
    priority: Literal["low", "normal", "high", "urgent"] | None = None


class ApprovalCreateRequest(BaseModel):
    agent_slug: str = Field(min_length=1, max_length=64)
    scope: str = Field(min_length=1, max_length=128)
    action: str = Field(min_length=1, max_length=128)
    risk_level: Literal["medium", "high", "critical"] = "high"
    payload: dict[str, Any] = Field(default_factory=dict)


class ApprovalDecisionRequest(BaseModel):
    decision: Literal["approved", "rejected"]


@router.get("/tasks")
async def list_tasks(
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    rows = (
        await db.scalars(
            select(TaskItem)
            .where(TaskItem.user_id == ctx.user.id)
            .order_by(TaskItem.created_at.desc())
        )
    ).all()
    return [
        {
            "id": t.id,
            "title": t.title,
            "description": t.description,
            "status": t.status,
            "priority": t.priority,
            "assigned_agent": t.assigned_agent,
            "due_at": t.due_at.isoformat() if t.due_at else None,
            "created_at": t.created_at.isoformat(),
        }
        for t in rows
    ]


@router.post("/tasks", status_code=status.HTTP_201_CREATED)
async def create_task(
    payload: TaskCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    task = TaskItem(
        user_id=ctx.user.id,
        title=payload.title,
        description=payload.description,
        priority=payload.priority,
        due_at=payload.due_at,
    )
    db.add(task)
    await db.commit()
    await db.refresh(task)
    return {
        "id": task.id,
        "title": task.title,
        "status": task.status,
        "priority": task.priority,
        "created_at": task.created_at.isoformat(),
    }


@router.patch("/tasks/{task_id}")
async def update_task(
    task_id: str,
    payload: TaskUpdateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    task = await db.scalar(
        select(TaskItem).where(TaskItem.id == task_id, TaskItem.user_id == ctx.user.id)
    )
    if task is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "TASK_NOT_FOUND", "message": "Task not found."},
        )
    if payload.status is not None:
        task.status = payload.status
    if payload.priority is not None:
        task.priority = payload.priority
    await db.commit()
    await db.refresh(task)
    return {"id": task.id, "title": task.title, "status": task.status, "priority": task.priority}


@router.get("/approvals")
async def list_approvals(
    status_filter: str | None = Query(default=None, alias="status"),
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, object]]:
    stmt = (
        select(ApprovalRequest)
        .where(ApprovalRequest.user_id == ctx.user.id)
        .order_by(ApprovalRequest.created_at.desc())
    )
    if status_filter:
        stmt = stmt.where(ApprovalRequest.status == status_filter)
    rows = (await db.scalars(stmt)).all()
    return [
        {
            "id": a.id,
            "agent_slug": a.agent_slug,
            "scope": a.scope,
            "action": a.action,
            "risk_level": a.risk_level,
            "payload": a.payload,
            "status": a.status,
            "created_at": a.created_at.isoformat(),
            "decided_at": a.decided_at.isoformat() if a.decided_at else None,
        }
        for a in rows
    ]


@router.post("/approvals", status_code=status.HTTP_201_CREATED)
async def create_approval_request(
    payload: ApprovalCreateRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    req = ApprovalRequest(
        user_id=ctx.user.id,
        agent_slug=payload.agent_slug,
        scope=payload.scope,
        action=payload.action,
        risk_level=payload.risk_level,
        payload=payload.payload,
    )
    db.add(req)
    await db.commit()
    await db.refresh(req)
    return {"id": req.id, "status": req.status, "agent_slug": req.agent_slug, "action": req.action}


@router.post("/approvals/{approval_id}/decide")
async def decide_approval(
    approval_id: str,
    payload: ApprovalDecisionRequest,
    ctx: AuthContext = Depends(get_auth_context),
    db: AsyncSession = Depends(get_db),
) -> dict[str, object]:
    req = await db.scalar(
        select(ApprovalRequest).where(
            ApprovalRequest.id == approval_id, ApprovalRequest.user_id == ctx.user.id
        )
    )
    if req is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail={"code": "APPROVAL_NOT_FOUND", "message": "Approval request not found."},
        )
    if req.status != "pending":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail={"code": "APPROVAL_ALREADY_DECIDED", "message": f"Already {req.status}."},
        )

    req.status = payload.decision
    req.decided_by_device_id = ctx.device.id
    req.decided_at = utc_now()
    await db.commit()

    exec_result: dict[str, Any] | None = None
    if payload.decision == "approved" and req.payload:
        ctype = req.payload.get("command_type")
        if ctype == "shell_exec" and req.payload.get("command"):
            exec_result = run_approved_shell_command(str(req.payload["command"]))
        elif ctype == "power":
            import platform
            import subprocess
            act = str(req.payload.get("action", "")).lower()
            if platform.system() == "Windows":
                if act == "sleep":
                    subprocess.Popen(["rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0"])
                elif act == "restart":
                    subprocess.Popen(["shutdown", "/r", "/t", "5"])
                elif act == "shutdown":
                    subprocess.Popen(["shutdown", "/s", "/t", "5"])
                exec_result = {"ok": True, "action": act}

    await record_audit_event(
        db,
        action=f"approval.{payload.decision}",
        outcome="success" if payload.decision == "approved" else "denied",
        user_id=ctx.user.id,
        device_id=ctx.device.id,
        agent_slug=req.agent_slug,
        resource=req.action,
        details={"approval_id": req.id, "scope": req.scope, "exec_result": exec_result},
    )
    return {"id": req.id, "status": req.status, "decided_at": req.decided_at.isoformat(), "exec_result": exec_result}
