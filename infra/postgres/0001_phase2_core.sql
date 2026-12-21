-- DIAN AI — Phase 2 Core Schema for PostgreSQL 16 + pgvector (Supabase-ready)
-- Run this in Supabase SQL Editor or psql.

-- 1. Extensions
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 2. Tables
CREATE TABLE IF NOT EXISTS public.users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email VARCHAR(320) NOT NULL UNIQUE,
    username VARCHAR(64) NOT NULL UNIQUE,
    hashed_password VARCHAR(255) NOT NULL,
    role VARCHAR(32) NOT NULL DEFAULT 'owner',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    emergency_stop BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.devices (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    name VARCHAR(128) NOT NULL,
    device_type VARCHAR(32) NOT NULL,
    platform VARCHAR(64) NOT NULL,
    fingerprint_hash VARCHAR(128) NOT NULL,
    status VARCHAR(32) NOT NULL DEFAULT 'online',
    trust_level VARCHAR(32) NOT NULL DEFAULT 'standard',
    last_seen_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_devices_user_id ON public.devices (user_id);

CREATE TABLE IF NOT EXISTS public.refresh_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    device_id UUID NOT NULL REFERENCES public.devices(id) ON DELETE CASCADE,
    token_family UUID NOT NULL,
    token_hash VARCHAR(128) NOT NULL UNIQUE,
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_refresh_tokens_user_id ON public.refresh_tokens (user_id);
CREATE INDEX IF NOT EXISTS ix_refresh_tokens_device_id ON public.refresh_tokens (device_id);
CREATE INDEX IF NOT EXISTS ix_refresh_tokens_token_family ON public.refresh_tokens (token_family);

CREATE TABLE IF NOT EXISTS public.agents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    slug VARCHAR(64) NOT NULL UNIQUE,
    name VARCHAR(128) NOT NULL,
    description TEXT NOT NULL,
    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    risk_tier VARCHAR(32) NOT NULL,
    allowed_scopes JSONB NOT NULL DEFAULT '[]'::jsonb,
    requires_approval_scopes JSONB NOT NULL DEFAULT '[]'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    device_id UUID NULL REFERENCES public.devices(id) ON DELETE SET NULL,
    agent_slug VARCHAR(64) NULL,
    action VARCHAR(128) NOT NULL,
    resource VARCHAR(256) NULL,
    outcome VARCHAR(32) NOT NULL,
    ip_address VARCHAR(64) NULL,
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_audit_logs_user_id ON public.audit_logs (user_id);
CREATE INDEX IF NOT EXISTS ix_audit_logs_agent_slug ON public.audit_logs (agent_slug);
CREATE INDEX IF NOT EXISTS ix_audit_logs_action ON public.audit_logs (action);
CREATE INDEX IF NOT EXISTS ix_audit_logs_outcome ON public.audit_logs (outcome);
CREATE INDEX IF NOT EXISTS ix_audit_logs_created_at ON public.audit_logs (created_at DESC);

-- 3. Row-Level Security (RLS)
-- Enabled on all exposed public tables by default (deny anon/client Data API access;
-- DIAN AI Core backend connects with privileged service role / Postgres role).
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.refresh_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.agents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

-- 4. Seed the 11 Specialized DIAN AI Agents
INSERT INTO public.agents (slug, name, description, risk_tier, allowed_scopes, requires_approval_scopes)
VALUES
    ('personal_assistant', 'Personal Assistant Agent', 'Primary conversational reasoning, context management, and user assistance.', 'low', '["chat:respond", "memory:read", "context:manage"]'::jsonb, '["memory:delete_bulk"]'::jsonb),
    ('research', 'Research Agent', 'Multi-source web research, fact verification, and structured report synthesis.', 'low', '["web:search", "web:fetch_public", "report:create"]'::jsonb, '["web:authenticated_fetch"]'::jsonb),
    ('productivity', 'Productivity Agent', 'Task management, scheduling, reminders, and workflow tracking.', 'medium', '["task:read", "task:create", "task:update", "reminder:set"]'::jsonb, '["task:delete_all"]'::jsonb),
    ('pc_control', 'PC Control Agent', 'Permission-gated Windows 11 desktop control, system info, and workflows.', 'critical', '["pc:system_info", "pc:window_list", "pc:clipboard_read"]'::jsonb, '["pc:app_launch", "pc:app_close", "pc:command_exec", "pc:screenshot"]'::jsonb),
    ('file_management', 'File Management Agent', 'Authorized file search, metadata inspection, and controlled file operations.', 'high', '["file:search", "file:read_metadata", "file:read_authorized"]'::jsonb, '["file:write", "file:move", "file:delete"]'::jsonb),
    ('browser', 'Browser Agent', 'Controlled web navigation and authenticated browser workflow automation.', 'high', '["browser:read_tab", "browser:navigate_public"]'::jsonb, '["browser:form_submit", "browser:auth_action"]'::jsonb),
    ('notification', 'Notification Agent', 'Priority classification, deduplication, quiet hours, and escalation.', 'low', '["notify:create", "notify:group", "notify:read"]'::jsonb, '["notify:override_quiet_hours"]'::jsonb),
    ('communication', 'Communication Agent', 'Email, calendar, messaging summarization, drafting, and approved outreach.', 'high', '["comm:summarize", "comm:draft_create"]'::jsonb, '["comm:send_email", "comm:send_message", "comm:voice_call"]'::jsonb),
    ('smart_home', 'Smart Home Agent', 'Home Assistant device discovery, state sync, and safety-checked automations.', 'high', '["home:discover", "home:read_state"]'::jsonb, '["home:actuate_device", "home:run_routine", "home:security_device"]'::jsonb),
    ('device_management', 'Device Management Agent', 'Connected device registration, heartbeat monitoring, and trust lifecycle.', 'medium', '["device:list", "device:status"]'::jsonb, '["device:revoke", "device:pair"]'::jsonb),
    ('monitoring', 'Monitoring Agent', 'System health telemetry, event ingestion, and anomaly escalation.', 'low', '["monitor:metrics_read", "monitor:event_ingest"]'::jsonb, '["monitor:alert_escalate_call"]'::jsonb)
ON CONFLICT (slug) DO NOTHING;
