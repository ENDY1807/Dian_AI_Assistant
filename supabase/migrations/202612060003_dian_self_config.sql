-- Dynamic self-configuration for DIAN AI (custom app whitelist & dashboard widgets)
-- plus running_apps telemetry on pc_heartbeats.

alter table public.pc_heartbeats
  add column if not exists running_apps jsonb not null default '[]'::jsonb;

create table if not exists public.dian_config (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.dian_config enable row level security;
grant all privileges on table public.dian_config to service_role;
