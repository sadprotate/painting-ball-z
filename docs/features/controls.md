# Controls and input

**Painting Ball Z (PBZ-00 note):** inherited bindings. Conflicts with Painting Ball Z: `sprint` uses Left Shift (Painting Ball Z dodge) and `throw` uses the left mouse button (Painting Ball Z fire). PBZ-009 removed `push_to_talk` (action, `[input]` entry, registry row and its LB default; `Voice` ignores input without it); PBZ-010 retires `sprint`, `toggle_view`, `throw`, `drop` and `flashlight`; PBZ-015, PBZ-030 and PBZ-033 add `dodge`, `fire` and `reload` with controller defaults. Tab stays the scoreboard plus management.

## Action registry (Batch 05 Task 30)
Gameplay code reads only Input Map action names, never physical keys or buttons. Default bindings live in project.godot `[input]` (Project Settings > Input Map): keyboard/mouse events (WASD etc. as physical key codes, layout-independent) and one controller event per action (Xbox layout). `core/input_actions.gd` (`InputActions`, static) adds what the Input Map cannot express, per action: label, menu group, context (`GAMEPLAY`, `VOICE`, `GLOBAL`, `MENU`), whether it is listed on the Keybinds/Controller pages, rebindable, `required` (must keep a binding), `locked` (keyboard code that always stays: Escape for the menu), `hold` (held actions refuse the mouse wheel) and `stick` (analog actions using the stick deadzones). Development-only keys (DevTools F7–F9) are not actions and are never listed.

| Action | Keyboard/mouse | Controller (Xbox) | Used by |
| --- | --- | --- | --- |
| `move_forward/back/left/right` | W / S / A / D | Left stick | `PlayerInput.move` (`Input.get_vector`) |
| `look_up/down/left/right` | (mouse motion) | Right stick | `PlayerInput.look_stick` (controller only) |
| `jump` | Space | A | jump |
| `sprint` | Left Shift | L3 (left stick click) | sprint (Hold/Toggle) |
| `crouch` | Left Ctrl | B | crouch (Hold/Toggle) |
| `toggle_view` | V | R3 | first/third person (not listed when `game/third_person_enabled` is false) |
| `interact` | E | X | interact / pick up (hold for intercoms) |
| `drop` | G | Y | drop held object |
| `throw` | Left mouse | RT | throw held object |
| `flashlight` | F | D-pad Up | flashlight |
| `chat_open` | Enter | D-pad Left | opens text chat |
| `player_management` | Tab | View | Player Stats & Management |
| `toggle_diagnostics` | F3 | D-pad Down | F3 overlay (context GLOBAL) |
| `pause_menu` | Escape (locked) | Menu | Escape menu, closes overlays (GLOBAL, required) |

Deviation from the brief's proposed layout: **Y = Drop** (MFT has a separate drop action; X stays Interact / Pick Up, as proposed). Free buttons (RB, LT, D-pad Right) are left unassigned rather than inventing actions. Menu buttons are added by `InputActions.setup()` (not rebindable: essential navigation): `ui_accept` = A, `ui_cancel` = B, `ui_category_prev/next` = LB/RB; Godot's built-in `ui_up/down/left/right` already include the D-pad and left stick.

Games add actions with `InputActions.register({id, label, group, ...})` after adding their defaults to the Input Map (or pass `defaults = [InputEvent...]`); the Keybinds and Controller pages list them automatically.

## Bindings and storage (Tasks 31, 33, 38)
Stored in the profile settings file, not as registered settings: `[keybinds] <action> = ["<primary>", "<secondary>"]` and `[controller_binds] <action> = "<code>"`. Codes: `key:<physical keycode>`, `mouse:<button>`, `joybutton:<button>`, `joyaxis:<axis>:+|-`. Missing or invalid entries mean the default; an empty string means intentionally unbound. `InputActions.apply_action/apply_all` rebuilds each action's Input Map events (keyboard primary + secondary + controller binding; controller events bound to the active joypad `InputActions.joy_device`). Startup: `InputDevices._ready` → `InputActions.setup()` (menu buttons, saved bindings, deadzones, reset hooks). Reset Defaults on Keybinds resets keyboard/mouse bindings; on Controller it resets controller settings and bindings; Reset All resets both.

## Rebinding (Tasks 31, 32, 38)
`ui/settings/bindings_page.gd` (`BindingsPage`), one per page: Keybinds (Primary + Secondary per action, grouped Movement / Camera / Actions / Communication / Interface) and Controller Bindings (one input per action) on the Controller page.
- Select a binding → "Press a key or mouse button..." / "Press a controller button..." (the settings window ignores Escape/B and LB/RB meanwhile). The next key or mouse button (Keybinds), or controller button, D-pad, stick click, trigger or stick direction past 60 % (Controller; drift never binds) is captured. Escape cancels; Delete/Backspace removes an optional binding; a controller capture also ends unchanged after 5 s without input, or on a mouse click.
- Rules: required actions keep at least one binding (Move ×4, Pause Menu); Escape stays bound to the Pause Menu (locked, button disabled); held actions refuse the mouse wheel (it only sends single presses). Refusals are short inline messages in the settings footer; nothing changes.
- Conflicts: an input already used by another action in an overlapping context (all gameplay, voice and global actions can be active at once; menu navigation is separate) asks "Binding in use — <input> is already used by <action>. Replace it?" (Replace / Cancel; Cancel focused and on Escape/B). Replace removes it from the other action, unless that would break its required/locked rule (then refused before asking). Moving an input between an action's own two slots needs no confirmation.
- Prompts: `InputActions.prompt_label(action, controller, style)` and `PlayerInput.action_label(action)` give the active device's binding text ("E", "Left Mouse", "X", "RT"; PlayStation names when the controller's name says so: Cross/Circle/Square/Triangle, L1/R1/L2/R2). The HUD prompt reads it every frame; readable signs rebuild their "Read: <key>" on `InputDevices.prompts_changed` (bindings or active device changed); the Voice page shows the push-to-talk key ("change it in Keybinds"). No hard-coded key names in prompts.

## Controllers (Tasks 34–40)
`core/input_devices.gd` (autoload `InputDevices`, right after `Settings`).
- **Engine mapping:** Godot's SDL game controller database (Xbox-compatible XInput controllers, PlayStation and other mapped gamepads). Only the controllers listed in PLAYTEST.md as tested count as verified; no hardware was available to Claude.
- **Active device:** keyboard/mouse or controller, switched by deliberate input only (a key, a click, mouse movement ≥ 6 px; a controller button or a stick/trigger past 50 %), at most once per 250 ms, so prompts do not flicker and stick drift never switches. `device_changed`, `prompts_changed`.
- **One player, one controller:** controller bindings listen to one joypad (`active_joypad`). The first connected controller is used; another controller takes over when one of its buttons is pressed (its sticks never do). No combined control, no split-screen.
- **Hot-plugging:** connecting a controller with none active makes it active; disconnecting the active one releases every action (no stuck input) and switches to another connected controller or back to keyboard/mouse. In a match the HUD shows "Controller connected." / "Controller disconnected." (log too); no device details on screen.
- **Analog movement:** `Input.get_vector` with a circular deadzone = Left Stick Deadzone (rescaled, magnitude kept, never above 1, diagonals not faster). The same deadzones are set on the stick actions (`InputActions.apply_deadzones`).
- **Analog camera:** `PlayerInput.look_stick` → `stick_turn`: quadratic response × `PlayerConfig.stick_look_speed` (180°/s horizontal, 120°/s vertical at full deflection) × Controller Camera Sensitivity × delta; added to mouse look; the shared Invert X/Y applies once to both; first and third person alike.
- **Vibration:** `InputDevices.vibrate(weak, strong, seconds)` hook respecting `controller/vibration`; nothing in MFT vibrates, so the setting stays hidden until a game sets `vibration_used = true`.
- **Menus:** focus navigation with D-pad/left stick, A accept, B back everywhere, LB/RB switch settings categories; `App.focus_default()` focuses the top-most menu's first control when controller navigation, or an arrow key, arrives with nothing focused (that press only gives focus; Enter, Escape and Tab keep their meaning; B06-U16, ENet `session_ui` step "keyboard focus").
- `game/controller_enabled = false` disables controller bindings and hides the Controller category.
- **Text chat:** a controller opens chat (Text Chat binding) and B closes it, but typing needs a keyboard. No on-screen keyboard (accepted by the owner, Batch 05 closure); a future game may add one.

## Input handling and gating
- `PlayerInput` (`game/player/player_input.gd`): held states (`move`, `sprint`, `crouch`) polled each physics frame; one-shot presses (`jump`, `interact`, `throw`, `drop`, `flashlight`, `toggle_view`) recorded and consumed once; mouse motion accumulates until `consume_look()`.
- **Gate:** `PlayerInput.gameplay_allowed()` = cursor captured and `App.gameplay_input_allowed()` (match ACTIVE; no escape menu, settings, dialog or modal panel; no focused text field) and `App.window_focused()` (Godot reads controllers even in the background, so an unfocused instance ignores them; headless runs count as focused). While blocked, held inputs are zeroed and pending presses/look dropped: menus or text entry never move, turn, jump, interact or throw, and inputs held when a menu opens stop at once.
- **Sprint/crouch Hold or Toggle** (Gameplay settings): Toggle flips on each press. Toggles reset when input is blocked (menus, chat, dialogs), the mode changes, the window loses focus, a controller disconnects, or the character is placed (spawn, restart, recovery); sprint also ends when movement stops or stamina runs out, crouch when a jump stands up. An input still held when gameplay resumes (e.g. B closing a menu, B = crouch) waits for a release, so closing a menu never crouches.
- **Mouse look:** `controls/mouse_sensitivity_x|y` (multipliers of `PlayerConfig.mouse_sensitivity`), `controls/invert_x|y`; `PlayerCharacter.refresh_look_settings()` follows `Settings.setting_changed`.
- Window focus loss releases every action (`InputDevices.release_all`) and resets toggles.
- Text input: `App.text_input_focused()` is part of the gate and blocks push-to-talk; Enter opens chat only while gameplay input is allowed; Escape or B while typing closes chat (never opens the escape menu). Voice keys: `App.voice_keys_allowed()` / `voice_keys_block_reason()` (communication.md). `App.assume_window_focus` is a probe-only hook.
- Player Management: Tab/View opens it in a match; Tab, Escape or B close it.
- Tests drive characters with `input.scripted = true`.

## Tests
- Unit (simulated input, not hardware): `test_rebinding` (key capture applies and updates prompts, Escape cancels, required key kept, taking a required action's only key refused, Escape locked, wheel refused for a held action, conflict asks first and Replace moves the key, controller page: stick drift not captured, 5 s timeout, controller conflict replaced, Reset All restores) and `test_controller_defaults` (every listed action has a controller default, no default conflicts, Xbox layout, menu buttons, stick deadzones from settings and live changes, prompts per device and PlayStation names, stick turn speed, shared inversion) → PASS.
- `godot --path . res://tests/probes/input_gate_probe.tscn -- --profile=dev7 --provider=enet` (windowed): gating of the escape menu, text fields, signs, chat, push-to-talk, Player Management, settings window checks → 63 checks PASS (Batch 05). When Windows keeps the probe window in the background it verifies that push-to-talk is ignored ("game window not focused") and then sets `App.assume_window_focus` (printed as NOTE).
- Human (Batch 05 playtest, 2026-12-04, one physical controller, model not recorded, Xbox layout): left/right stick, L3 sprint, A jump, B crouch, X pickup, throwing, Y drop, R3 third-person switching, View player management, D-pad Up flashlight, D-pad Down F3, text chat access, settings menu navigation ("very fluid"), shared X/Y inversion on the controller camera, Reset Defaults, disconnection/reconnection with the connection notice → PASS on that hardware. Keyboard/mouse: Sprint and Crouch Toggle, mouse sensitivity, X/Y inversion → PASS.
- Still HUMAN TEST REQUIRED (deferred after MFT 1.0.0, docs/archive/mft-1.1.0/batch06/PLAYTEST.md; from docs/archive/mft-1.1.0/batch05/PLAYTEST.md "Carried to Batch 06"; additional controller models too): keyboard/mouse and controller custom rebinding, conflicts and prompts after rebinding, controller camera sensitivity and deadzones, LB push-to-talk, Menu button, prompt switching between devices, two controllers, PlayStation and other models, unfocused window, toggles ending on menus/Alt-Tab, keyboard-only menu navigation.

## History
- Batch 02 T25–26: gameplay actions, gating verified with the real app.
- Batch 03: push-to-talk action (rebindable in Settings > Voice), Player Management (Tab), chat gating.
- Batch 05: action registry, primary/secondary keyboard bindings, controller bindings and defaults, conflicts, prompts per device, controllers (analog move/look, deadzones, sensitivity, hot-plug, one active controller), Hold/Toggle sprint and crouch, sensitivity as multipliers with one shared inversion. Push-to-talk moved to Keybinds (old `[controls] push_to_talk` migrated).
- Batch 05 closure (2026-12-04): human-approved on the desktop with one physical controller (see Tests); chat typing by keyboard only accepted; no code change.
- Batch 06 (BUG_REGISTER.md): a controller press that only gives focus is consumed, and Show Code is never the default focus (`no_default_focus`, U02); menus read their rebindable close actions through `UIKit.menu_key`, which ignores mouse buttons and the accept input (U03); a controller button cancels a keyboard binding capture (U04); push-to-talk pauses only for editable text fields (U09); a damaged saved binding or an unbound required action returns the defaults (`InputActions._valid_keyboard_code`, U10); Player Management host menu and volume are focusable (U07). Controller paths need the owner's hardware (PLAYTEST.md).
- Batch 06 final validation (2026-12-05): push-to-talk and voice activation used by the owner on two PCs; no controller retest (the Batch 05 controller validation stays accepted).
