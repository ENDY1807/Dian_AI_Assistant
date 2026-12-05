-- PC Relay tables so Android can monitor & control PC via Supabase
-- even when router AP Isolation blocks direct LAN or from outside home.

create table if not exists public.pc_heartbeats (
  pc_name text primary key,
  metrics jsonb not null default '{}'::jsonb,
  notifications jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.pc_commands (
  id uuid primary key default gen_random_uuid(),
  pc_name text not null,
  action text not null check (action in ('shutdown', 'restart', 'sleep')),
  status text not null default 'pending' check (status in ('pending', 'dispatched')),
  created_at timestamptz not null default now()
);

create index if not exists idx_pc_commands_pending
  on public.pc_commands (pc_name, status, created_at asc);

alter table public.pc_heartbeats enable row level security;
alter table public.pc_commands enable row level security;

grant all privileges on table public.pc_heartbeats to service_role;
grant all privileges on table public.pc_commands to service_role;
