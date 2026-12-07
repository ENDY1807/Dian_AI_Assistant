-- Allow full PC exploration, screen inspection, GUI automation, game playing, and remote mouse/keyboard actions.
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
    'move',
    'scroll',
    'drag',
    'type_text',
    'key_enter',
    'key_backspace',
    'key_escape',
    'key_tab',
    'key_space',
    'key_up',
    'key_down',
    'key_left',
    'key_right',
    'key_win',
    'key_alt_tab',
    'key_combo',
    'key_hold',
    'key_press',
    'mouse_move_rel',
    'mouse_hold',
    'open_app',
    'open_any_app',
    'open_url',
    'media_control',
    'close_app',
    'run_pc_command',
    'app_search_and_play',
    'write_pc_file',
    'pc_gui_task',
    'pc_play_game',
    'stop_game',
    'pc_explore',
    'pc_screen_inspect'
  ));
