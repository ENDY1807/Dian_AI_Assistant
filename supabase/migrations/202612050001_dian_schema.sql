-- DIAN AI — Supabase Postgres Schema & RLS
-- All tables are in public with RLS enabled. Access is mediated by the
-- authenticated dian-api Edge Function using service_role + DIAN_API_TOKEN.

create extension if not exists pgcrypto;

create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  title text not null default 'Percakapan Baru',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_conversations_updated_at
  on public.conversations (updated_at desc);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  role text not null check (role in ('user', 'assistant', 'system')),
  content text not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_messages_conversation_created
  on public.messages (conversation_id, created_at asc);

create table if not exists public.memories (
  id uuid primary key default gen_random_uuid(),
  category text not null,
  title text not null,
  content text not null,
  tags text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_memories_category_updated
  on public.memories (category, updated_at desc);

create table if not exists public.ai_usage_logs (
  id bigint generated always as identity primary key,
  provider text not null,
  model text not null,
  status text not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_ai_usage_logs_created_at
  on public.ai_usage_logs (created_at desc);

create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  action text not null,
  target text not null,
  result text not null,
  detail text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists idx_audit_logs_created_at
  on public.audit_logs (created_at desc);

-- Enable RLS on all exposed tables; deny direct anon/authenticated access by default.
alter table public.conversations enable row level security;
alter table public.messages enable row level security;
alter table public.memories enable row level security;
alter table public.ai_usage_logs enable row level security;
alter table public.audit_logs enable row level security;
