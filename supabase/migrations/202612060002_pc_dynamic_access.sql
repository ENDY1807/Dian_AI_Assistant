-- Support dynamic Start Menu app discovery, file lookup, and approval-gated commands.
alter table public.pc_heartbeats
  add column if not exists installed_apps jsonb not null default '[]'::jsonb;

alter table public.pc_commands
  add column if not exists output text not null default '';

alter table public.pc_commands
  drop constraint if exists pc_commands_action_check;

alter table public.pc_commands
  add constraint pc_commands_action_check
  check (action in (
    'shutdown',
    'restart',
    'sleep',
    'click',
    'right_click',
    'double_click',
    'type_text',
    'key_enter',
    'key_backspace',
    'open_app',
    'open_any_app',
    'open_url',
    'media_control',
    'close_app',
    'run_pc_command'
  ));
