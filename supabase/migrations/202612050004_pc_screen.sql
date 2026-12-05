-- Add on-demand PC screen frame relay columns to pc_heartbeats.
alter table public.pc_heartbeats
  add column if not exists screen_base64 text not null default '',
  add column if not exists screen_watch_until timestamptz not null default to_timestamp(0);
