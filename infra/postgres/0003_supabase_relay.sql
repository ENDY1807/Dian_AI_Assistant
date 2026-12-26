-- DIAN AI — Supabase Cloud Relay Tables (for Mobile <-> PC over any network)
-- Run this in Supabase SQL Editor.

CREATE TABLE IF NOT EXISTS public.pc_telemetry (
    id TEXT PRIMARY KEY DEFAULT 'default',
    hostname VARCHAR(128) NOT NULL DEFAULT '',
    mac_address VARCHAR(32) NULL,
    os VARCHAR(64) NOT NULL DEFAULT '',
    architecture VARCHAR(32) NOT NULL DEFAULT '',
    cpu_percent DOUBLE PRECISION NOT NULL DEFAULT 0,
    cpu_cores_logical INTEGER NOT NULL DEFAULT 1,
    cpu_cores_physical INTEGER NOT NULL DEFAULT 1,
    ram_total_gb DOUBLE PRECISION NOT NULL DEFAULT 0,
    ram_used_gb DOUBLE PRECISION NOT NULL DEFAULT 0,
    ram_percent DOUBLE PRECISION NOT NULL DEFAULT 0,
    disk_total_gb DOUBLE PRECISION NOT NULL DEFAULT 0,
    disk_used_gb DOUBLE PRECISION NOT NULL DEFAULT 0,
    disk_percent DOUBLE PRECISION NOT NULL DEFAULT 0,
    uptime_seconds INTEGER NOT NULL DEFAULT 0,
    process_count INTEGER NOT NULL DEFAULT 0,
    emergency_stop BOOLEAN NOT NULL DEFAULT FALSE,
    snapshot_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.pc_telemetry
    ADD COLUMN IF NOT EXISTS snapshot_json JSONB NOT NULL DEFAULT '{}'::jsonb;

CREATE TABLE IF NOT EXISTS public.pc_commands (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    command_type VARCHAR(64) NOT NULL,
    payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    status VARCHAR(32) NOT NULL DEFAULT 'pending',
    result JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    executed_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS ix_pc_commands_status ON public.pc_commands (status, created_at);

-- Enable RLS
ALTER TABLE public.pc_telemetry ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pc_commands ENABLE ROW LEVEL SECURITY;

-- Allow mobile companion (publishable key / anon) to read telemetry and queue PC commands
DROP POLICY IF EXISTS "Allow read pc_telemetry" ON public.pc_telemetry;
CREATE POLICY "Allow read pc_telemetry" ON public.pc_telemetry
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Allow write pc_telemetry" ON public.pc_telemetry;
CREATE POLICY "Allow write pc_telemetry" ON public.pc_telemetry
    FOR ALL TO anon, authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow insert pc_commands" ON public.pc_commands;
CREATE POLICY "Allow insert pc_commands" ON public.pc_commands
    FOR INSERT TO anon, authenticated WITH CHECK (status = 'pending');

DROP POLICY IF EXISTS "Allow read pc_commands" ON public.pc_commands;
CREATE POLICY "Allow read pc_commands" ON public.pc_commands
    FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Allow update pc_commands" ON public.pc_commands;
CREATE POLICY "Allow update pc_commands" ON public.pc_commands
    FOR UPDATE TO anon, authenticated USING (true) WITH CHECK (true);
