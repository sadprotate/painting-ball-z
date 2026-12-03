# Settings, UI and navigation

## Theme (Task 11)
One theme: `ui/theme/mft_theme.tres`, applied project-wide by `gui/theme/custom`. Grayscale, square (StyleBoxFlat without corner radius), Godot's default font at size 18, no artwork or animation. Type variations: `TitleLabel` (44), `HeaderLabel` (24), `DimLabel` (15, gray). Styled: Button, CheckBox, LineEdit, OptionButton, PopupMenu, ItemList, Tree, RichTextLabel, HSlider, ProgressBar, Panel/PanelContainer, TooltipPanel.
**Replacing the look:** edit or replace the theme resource (or point `gui/theme/custom` elsewhere). Screens set no colors or fonts themselves; `UIKit` only builds layouts and assigns type variations. Layout scales with the window (`display/window/stretch/mode = canvas_items`, aspect `expand`; base 1152×648).

## Structure
- `ui/app.tscn` / `ui/app.gd` (`App`, main scene, `App.instance`): layers — World (3D), UI screens (CanvasLayer 1, gray background), overlays (5: settings, escape menu), dialogs (10), diagnostics (20). Switches screens from `Session.state_changed`; never pauses the tree.
- `ui/ui_kit.gd` (`UIKit`): `centered_panel`, `vbox`, `hbox`, `label`, `button(text, callable, sound)`, `line_edit`, `readonly_field`, `expand`, `spacer`.
- `ui/modal_dialog.gd` (`ModalDialog.ask(parent, title, message, choices, cancel) -> choice`): in-window modal; Escape = cancel choice.
- `ui/readable_panel.gd` (`ReadablePanel.open(title, text)`, `is_open()`): in-match reading panel for signs on the overlay layer (dimmed backdrop, theme panel, Close); a modal panel for input gating; interact/Escape close it; closes itself outside ACTIVE (interactions.md "Signs").

| Session state | Screen |
| --- | --- |
| MAIN_MENU | `screens/main_menu.gd` (host screen `screens/host_screen.gd` is a local sub-screen) |
| DISCOVERY | `screens/join_screen.gd` (code + public browser) |
| CREATING / JOINING / STARTING / LOADING / LEAVING | `screens/progress_screen.gd` (Cancel except LEAVING; loading shows per-player load state) |
| LOBBY | `screens/lobby_screen.gd` |
| ACTIVE | small HUD hint; world visible; `EscapeMenu` on Escape |
| FAILED | main menu + dialog with the reason, "Retry" when `Session.has_retry()` |

## Screens
- **Main menu:** game name, version + protocol, editable player name (Save/Enter, validated by `TextRules`, saved per profile), Host / Join / Settings / Exit (confirmation), online status line with Retry. Host/Join disabled until signed in.
- **Host:** lobby name, Public/Private, capacity 1..`product/max_players`, "Allow late joining" checkbox disabled and labelled unavailable until Batch 04 (lobbies are created with late_join = false).
- **Join:** code field (masked while typing or pasting, Show Code/Hide Code beside it; Enter or button; format errors inline), public lobby list (Lobby, Host, Players, Status, Version compatibility, Ping = "n/a" because it cannot be measured before joining), Refresh, Cancel Search, Join Selected (double-click), Back/Escape. Searches automatically on entry, then every `online/browser_refresh_sec` (5 s) after the previous search ends (no overlap; failures back off to 30 s; Cancel Search pauses until Refresh); keeps the selection. New EOS lobbies take about 5–15 s to appear (EOS indexing; measured 4.6 s and 12.7 s in Batch 02), so the empty-list message says that a new lobby can take up to 15 s and that the list refreshes itself. A failed join returns to the main menu; reopening Join Game builds a fresh browser that searches again on its own. Test: `tests/probes/browser_probe.tscn` (real EOS; Batch 02 adds a failed join by unused code followed by automatic searches in the reopened browser).
- Playtest C05 (Batch 02, "lobby only appeared after Refresh"): not reproduced. `join_screen.gd` is unchanged since Batch 01; with real EOS the probe saw a lobby created after the browser opened appear without Refresh (4.6 s / 1 search, and 12.7 s / 2 searches in a second run), refreshes about every 5 s, never overlapping, and automatic searches after a failed join. Most likely cause: the EOS indexing delay (a lobby is invisible to searches for up to ~13 s), possibly combined with the laptop process problem of C04. Refresh stays.
- **Lobby:** name, lobby code (`LobbyCodeField`: masked, Show Code/Hide Code, Copy Code), visibility/late-join line, roster (name, host marker, READY, host-measured ping, "you"), plain-text chat (`RichTextLabel.add_text`, BBCode off), Ready/Unready, Start (host only, enabled when all ready; enforcement is in `Session`), Settings, Leave (confirmation; Escape also asks).
- **Escape menu (in match):** Resume, Settings, lobby code (`LobbyCodeField`), Leave Match (confirmation), Exit Game (confirmation). Cursor released; world and session keep running.
- **Match HUD** (`ui/hud/match_hud.gd`, `MatchHud`, created by `App._show_match_hud`, `App.hud()`): centre dot crosshair that becomes a ring while an interactable is targeted; interaction prompt under it (`[<key>]  <PlayerCharacter.interaction_prompt>`, key from `PlayerInput.action_label`, so rebinding updates it); stamina bar (220 × 6 px, bottom centre above the hint; white, dark gray while exhausted; fades out 1.5 s after it is full); notices at the top (`show_notice(text)`, 4 s, e.g. out-of-bounds recovery); two-line controls hint bottom-left built from the Input Map, fading after 20 s. Crosshair and prompt hide while a menu, dialog or text field owns the input. Grayscale only; no health, damage, ammunition, inventory, score, objectives or nameplates. Diagnostics stay on F3 (overlay). Batch 03: `MatchHud.chat` = `ChatPanel` (bottom-left, communication.md "Text chat"), created only when `communication/text_chat_enabled`; the hint lists Enter Chat.
- **Graphics (infrastructure, Batch 02 T18):** `GraphicsSettings.apply(viewport)` at startup reads `[graphics] shadow_quality` (low/medium/high, default medium) from the profile settings file; see interactions.md "Shadows". No menu yet (Batch 05).
- **Settings:** volume sliders (Master, Music, Interface) — see audio.md. Opens over any screen; Escape closes.

## Lobby code privacy (permanent interface rule, Batch 02 playtest C06)
Streamer safety: a lobby code never appears on screen unless the local player reveals it.
- `ui/lobby_code_field.gd` (`LobbyCodeField`, HBox): read-only field showing one `MASK_CHAR` ("•") per code character, a Show Code/Hide Code toggle and Copy Code. Copy Code always copies the real code (`DisplayServer.clipboard_set`) and emits `copied`; screens confirm with "Lobby code copied to the clipboard." without the code. The masked field is not selectable. Every screen that shows a code must use this component (lobby screen header, Escape menu); `LobbyCodeField.display_text(code)` gives the on-screen form for other displays that follow the reveal choice. The diagnostics overlay (F3) never shows the code, even after Show Code (playtest R02: diagnostics are often on screen while streaming): `DiagnosticsOverlay.lobby_code_text()` = "•••••• (hidden; Show/Copy Code in the lobby or Escape menu)"; F3 has no buttons.
- Reveal state: `Session.code_revealed` + `code_visibility_changed`, set by `Session.set_code_revealed()`. Shared by the code fields of the current lobby/session (revealing in the lobby also shows it in the Escape menu; never in F3) and reset to hidden by `Session._begin()` (create/join) and `_reset_session()` (leave/failure), so every new lobby or session starts hidden.
- Join by Code input: `secret` LineEdit with the same mask character and its own Show Code toggle (per visit to the Join screen); pasting works while masked.
- No code in chat, notices, dialogs or error messages: the creation message is "Public lobby created." / "Private lobby created."; failures say "That lobby no longer exists or the code is wrong." without echoing it. Log files still record codes and EOS lobby IDs for diagnosis (not shown on screen).
- Tests: unit `test_lobby_code_privacy` (masked by default, font has the mask glyph, masked field not selectable, copy keeps it hidden and puts the real code on the clipboard when windowed, Show reveals, shared state, Hide masks every field, F3 text and overlay masked even while revealed, new session hidden); e2e host steps "neutral creation message without code" (public and private pairs); screenshot probe `--shot-host --shot-diag` and `--shot-match --shot-escape`.

## Input rules
Actions and gameplay input gating: see controls.md. The mouse is captured exactly when `App.gameplay_input_allowed()` is true (ACTIVE, no menu/settings/dialog/modal panel, no focused text field); the character reads no input otherwise. Batch 05 adds rebinding.

## Exit
Exit buttons ask for confirmation; window close quits directly. `App.quit_app()` leaves the session (waits at most 3 s), then quits; `Online` shuts EOS down on exit.

## Tests
- Visual (Batch 01): one screenshot each of main menu (EOS credentials error shown with Retry) and lobby (local ENet) — layout and theme OK. `tests/probes/screenshot_probe.tscn -- --shot=<png> [--shot-host] [--provider=enet]`.
- `tests/e2e/run_pair.sh ... client --provider=enet --e2e-with-app`: full session with real screens and world loading on both instances → PASS.
- Batch 02 HUD: `screenshot_probe.tscn -- --shot=<png> --shot-match --shot-hud --provider=enet` (hosts alone, sample prompt/stamina/notice) — one capture; the stamina bar overlapped the hint and was moved up.
- `tests/probes/input_gate_probe.tscn` (windowed): escape menu/text field gating, see controls.md → PASS.
- Batch 02 C06: lobby (with diagnostics) and Escape menu captures: masked code, Show Code/Copy Code fit, diagnostics "•••••• (hidden)", neutral chat line.
- Interactive navigation, keyboard focus, pasting a copied code into another program: HUMAN TEST REQUIRED.
