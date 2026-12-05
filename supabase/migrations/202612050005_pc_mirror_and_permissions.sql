-- Extend pc_commands to support remote mirroring input and interactive approval dialogs.
alter table public.pc_commands
  add column if not exists payload jsonb not null default '{}'::jsonb,
  add column if not exists reason text not null default '';

alter table public.pc_commands
  drop constraint if exists pc_commands_status_check;

alter table public.pc_commands
  add constraint pc_commands_status_check
  check (status in ('awaiting_approval', 'pending', 'dispatched', 'rejected'));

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
    'key_backspace'
  ));
