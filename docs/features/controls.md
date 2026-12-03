# Controls and input

## Input actions (project.godot `[input]`, Batch 02 Task 25)
Gameplay code reads only these action names (never physical keys), so Batch 05 can remap them through the Input Map. WASD use physical key codes (layout-independent positions).

| Action | Default | Used by |
| --- | --- | --- |
| `move_forward` / `move_back` / `move_left` / `move_right` | W / S / A / D | `PlayerInput.move` |
| (look) | mouse motion | `PlayerInput.look_delta` (`screen_relative`, resolution-independent) |
| `sprint` | Left Shift (hold) | sprint |
| `crouch` | Left Ctrl (hold) | crouch |
| `jump` | Space | jump |
| `interact` | E | interact / pick up |
| `throw` | Left mouse button | throw held object |
| `drop` | G | drop held object |
| `flashlight` | F | flashlight toggle |
| `toggle_view` | V | first/third person |
| `chat_open` | Enter | opens the in-match chat input (`ChatPanel`); Enter in the field sends, Escape cancels |
| `push_to_talk` | T (physical) | push-to-talk (communication.md "Microphone notice and modes"); rebindable in Settings > Voice to a key or mouse button 3–9, saved as `Settings [controls] push_to_talk` and applied at startup by `Voice._apply_saved_ptt()` |
| `player_management` | Tab (physical) | opens/closes Player Stats & Management in a match (administration.md); Tab or Escape closes it |
| `pause_menu` | Escape | escape menu, closes overlays (Batch 01) |
| `toggle_diagnostics` | F3 | diagnostics overlay (Batch 01) |

## Input handling
- `PlayerInput` (`game/player/player_input.gd`): held states (`move`, `sprint`, `crouch`) are polled each physics frame; one-shot presses (`jump`, `interact`, `throw`, `drop`, `flashlight`, `toggle_view`) are recorded from `_unhandled_input` and consumed once (`consume(action)`); mouse motion accumulates until `consume_look()`.
- Gate: `PlayerInput.gameplay_allowed()` = cursor captured **and** `App.gameplay_input_allowed()` (match ACTIVE; no escape menu, settings, dialog or modal panel such as a readable sign; no focused `LineEdit`/`TextEdit`). While blocked, `poll()` zeroes held inputs and drops pending presses and look motion, so menus or text entry never move, turn, jump, interact, throw or drop, and keys held when a menu opens stop acting immediately (no stuck movement). Gameplay UI events consumed by controls never reach `_unhandled_input`.
- Text input: `App.text_input_focused()` (a `LineEdit`/`TextEdit` has focus) is part of the gate and also blocks push-to-talk; `App.refresh_input()` re-evaluates cursor capture after an overlay opens or closes. Chat: Enter opens only while gameplay input is allowed; Escape while typing is consumed by `ChatPanel._input` (closes chat, never opens the escape menu); sending, cancelling or losing focus closes chat and recaptures the cursor. Keys pressed while typing go to the text field; held movement keys act again only if still held after closing (no stuck input).
- Voice keys: `App.voice_keys_allowed()` (lobby or match; no escape menu, settings, dialog or focused text field; window focused); `App.voice_keys_block_reason()` names the blocker for the outgoing voice status (e.g. the lobby chat field keeps focus after sending, so push-to-talk shows "paused: typing in a text field" until the player clicks elsewhere). `App.assume_window_focus` is a probe-only hook. `Voice._input` arms push-to-talk only on a press while allowed; `Voice._ptt_held()` disarms as soon as the key is up or input is taken (no stuck transmission after chat, menus, focus loss or leaving).
- Player Management (Batch 03): Tab opens it only while gameplay input is allowed; while open `App.gameplay_input_allowed()` is false (no movement, interaction, device holds); push-to-talk still works (`voice_keys_allowed` ignores it). Its `_input` consumes Tab/Escape (never opens the escape menu); ignored while a confirmation dialog is open.
- `App.push_modal_panel()` / `pop_modal_panel()` let overlay panels take the cursor; `_update_mouse()` captures the cursor exactly when `gameplay_input_allowed()` is true.
- Mouse look: `[controls] look_sensitivity_x`, `look_sensitivity_y` (rad/px, default `PlayerConfig.mouse_sensitivity`), `invert_x`, `invert_y` in the profile's settings file; `PlayerCharacter.refresh_look_settings()` re-reads them.
- Clicking into the window to recapture the cursor never throws: the character sees the click first, while the cursor is still free, and ignores it; `App` then captures. Window focus loss releases held keys (engine behaviour); focus return recaptures when allowed.
- `PlayerInput.action_label(action)` returns the first binding's short label ("E", "Left Mouse") for prompts, menu labels and signs (the HUD controls hint was removed in Batch 03 round 3, UI-001).
- Tests drive characters with `input.scripted = true` and set fields / call `press(action)` directly.
- Test: `godot --path . res://tests/probes/input_gate_probe.tscn -- --profile=dev7 --provider=enet` (windowed, needs window focus): walk while captured, escape menu releases the cursor and stops movement at once, world keeps running, crosshair hidden, resume recaptures, focused text field blocks movement, readable sign panel opens with interact, blocks input, closes with interact (without reopening) or Escape (without opening the escape menu). Batch 02: 17/17 PASS. Batch 03: + chat (Enter opens and blocks movement/crosshair, Enter sends and restores input, Escape closes chat without the menu) → 23/23 PASS; + push-to-talk (held key arms, release stops, typing T in chat does not transmit, works again after chat, opening the menu releases a held key) → 28/28 PASS; + Player Management (Tab opens and releases the cursor, no movement while open, Tab closes and input returns, Escape closes without the menu, Escape menu Players button) → 33/33 PASS. Round 2: + on-screen chat (C01) and the outgoing voice path per mode (C02, communication.md) → 49/49 PASS. The probe grabs window focus; when Windows keeps it in the background it first checks that push-to-talk is ignored with the reason "game window not focused", then sets `App.assume_window_focus` for the rest (printed as NOTE). Earlier intermittent push-to-talk failures in this probe came from the probe window lacking OS focus, not from the gate.
- Headless runs: `action_label` uses the physical keycode directly (no keyboard layout mapping without a display server).

## History
- Batch 02 T25: gameplay actions added; Batch 01 `pause_menu` and `toggle_diagnostics` kept.
- Batch 02 T26: gating verified with the real app; action labels for UI.
