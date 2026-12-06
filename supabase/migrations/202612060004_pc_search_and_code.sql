-- Allow in-app search & play and safe workspace code file creation in pc_commands.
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
    'run_pc_command',
    'app_search_and_play',
    'write_pc_file'
  ));
