# Batch 05 — Human playtest checklist

Build: `v0.0.5-batch05-playtest` → `MFT-v0.0.5-Batch05-Windows.zip` (version 0.0.5; network protocol unchanged at 4 because no network message changed). Use the same ZIP on both PCs.

**Part A** needs one PC (desktop), **Part B** a game controller (or record it as NOT RUN / deferred), **Part C** both PCs for a few short checks. Record each item as PASS / FAIL / NOT RUN; for a FAIL write what you saw and keep the logs (below). Automated tests used simulated controller input only: nothing here has been tried with a physical controller yet.

## Setup
- Unzip; run `MFT.exe`. Your earlier MFT settings are converted automatically on first start (volumes, push-to-talk key, mouse sensitivity are kept).
- If a display setting ever leaves the screen unusable: wait 15 s (it reverts by itself), or start from PowerShell in the game folder with `.\MFT.exe --windowed` (command-line display options override the saved ones).
- Settings opens from the main menu, the lobby (Settings) and the Escape menu.

## Logs to collect when something fails
`%APPDATA%\Godot\app_userdata\MFT\logs\` → the newest `godot*.log` (from both PCs in Part C), plus `%APPDATA%\Godot\app_userdata\MFT\settings.cfg` for settings problems. Logs never contain voice, passwords or the lobby code.

## Part A — desktop (about 25 minutes)
| # | Steps | Expected |
| --- | --- | --- |
| A1 | Open Settings from the main menu. Click through all categories. | One window, same size on every page: Gameplay, Camera, Video, Graphics, Audio, Voice, Controls, Keybinds, Controller. Text readable, controls aligned, no overlaps; long pages scroll. Footer: Reset All Settings · note · Reset Defaults · Save Settings · Back. |
| A2 | Change a slider, then press **Save Settings**. | The change applies at once; "Settings saved successfully." appears beside the buttons for a few seconds (no popup). |
| A3 | Change something on Graphics, then **Reset Defaults**. Then **Reset All Settings** → Cancel, and again → Reset All. | Reset Defaults resets only Graphics. Reset All asks first; Cancel changes nothing; Reset All restores every category (also key bindings). |
| A4 | Gameplay: turn on Show FPS and Show Ping, start a match alone. Press F3, then F3 again. | Top-left "FPS: N" and "Ping: n/a" (alone: no measurement). They hide while F3 is open and return after. F3 itself is unchanged. |
| A5 | Gameplay: Show Crosshair off; Screen Shake 0 %; Head Bob 0 %; walk, sprint and jump from a height. | No crosshair (the "[E] …" prompt still works at the screen centre); no landing dip; no walking bob. Back at 100 %: as before. |
| A6 | Gameplay: Sprint Behavior and Crouch Behavior = Toggle. Tap Shift, walk; tap Ctrl; open the Escape menu and close it; Alt-Tab away and back. | Tap starts/stops sprint and crouch. Sprint stops when you stop moving or stamina runs out. Opening a menu or Alt-Tab ends both toggles; nothing stays stuck. Hold mode behaves as before. |
| A7 | Camera: FOV 55 and 95; press V (third person) and change Height, Angle, Distance; stand with your back to a wall. | FOV changes immediately. Third-person camera moves as set; with the back to a wall the camera never goes through it. |
| A8 | Video: Display Mode → Borderless, then Keep Changes. Then → Fullscreen and do nothing for 15 s. Then Windowed and pick another Resolution → Revert. | Borderless covers the screen and stays after Keep. Fullscreen reverts by itself after the countdown. Revert restores the previous window. Resolution is greyed out in Borderless/Fullscreen with a short note. |
| A9 | Video: V-Sync off, FPS Limit 60 (F3 or Show FPS); Render Scale 50 %; Brightness 120 %. | FPS stays at or below 60. 3D image softer at 50 % while menus stay sharp. Picture brighter; dark rooms stay dark. |
| A10 | Graphics: Quality Preset Low, then Ultra; then change Bloom only. | Low: harder shadows, no AA/AO/bloom (good for the laptop). Ultra: softer shadows, smoother edges, AO and glow. Changing one option shows "Custom". |
| A11 | Audio: change each volume; Mute When Unfocused on, Alt-Tab while music plays. If you have two output devices, switch device. | Each slider changes its sound group. Sound stops while another window is active and returns. Device switch works; unplugging it falls back to the default. |
| A12 | Voice page. | Same tools as Batch 04 (transmission mode, outgoing voice, microphone, gain, threshold, meter, test, calibration, incoming volume). Push-to-talk key shown with "change it in Keybinds". |
| A13 | Keybinds: change Jump to J; change Flashlight to G (used by Drop) → Replace; try Delete on Move Forward; set Interact's secondary to a mouse button. | J jumps. The Replace question appears; after Replace, G = Flashlight and Drop shows "Not bound". Move Forward refuses to lose its only key (short message). Mouse button works as Interact. Escape for the menu cannot be changed. |
| A14 | Look at the beach ball, a sign ("Read: …") and the intercom prompt after rebinding Interact. | Prompts show your new key, not "E". |
| A15 | Controls: Horizontal/Vertical sensitivity, Invert X and Invert Y; first and third person. | Turning speed changes per axis; inversion applies in both views. |
| A16 | Close the game, start it again, open Settings. | Every changed value is still there. |
| A17 | Look at main menu, Host, Join, lobby and the Escape menu with a keyboard only (arrows, Enter, Escape). | Everything reachable; Escape always goes back one step; menus look consistent with Settings. |

## Part B — game controller (about 20 minutes; NOT RUN if no controller)
Note the controller model(s) used. Xbox-compatible controllers are the reference.
| # | Steps | Expected |
| --- | --- | --- |
| B1 | Start with the controller connected; navigate the main menu with D-pad/left stick, A, B. Open Settings; LB/RB. | Focus is visible ("›" before a row name, framed buttons); A selects, B goes back; LB/RB switch categories. |
| B2 | Host a match alone: left stick move, right stick look, A jump, B crouch, L3 sprint, R3 camera, X interact/pick up, Y drop, RT throw, D-pad Up flashlight, Down F3, Left chat, View players, Menu pause. | Each works. Diagonal movement is not faster; slight stick drift does not move or turn the character. |
| B3 | Look at prompts after touching the controller, then after moving the mouse. | Prompts switch between "[X]" and "[E]"; no flicker while both are idle. |
| B4 | Controller page: change Camera Sensitivity and both Deadzones; rebind Jump to Y (Replace Drop) and Throw to LT. | Changes apply at once; capture shows "Press a controller button..."; no input for 5 s cancels; triggers and stick clicks can be bound. Reset Defaults restores the Xbox layout. |
| B5 | Unplug the controller while walking; plug it in again. | Character stops (nothing stuck); short "Controller disconnected." / "Controller connected." notice; control returns. |
| B6 | Two controllers: press a button on the second one. | The second takes over; the first no longer controls the character; never both at once. |
| B7 | (If available) PlayStation controller. | Works with the same layout; prompts show Cross/Circle/Square/Triangle, L1/R1/L2/R2. |
| B8 | Alt-Tab to another window and move the sticks. | The game ignores the controller while unfocused. |

## Part C — desktop + laptop over EOS (about 10 minutes)
| # | Steps | Expected |
| --- | --- | --- |
| C1 | Laptop joins the desktop's lobby; laptop opens Settings in the lobby and during the match and changes FOV, preset, volumes, toggles. | The desktop player is not affected; the match never pauses or restarts; nobody disconnects. |
| C2 | Both: Show Ping on. | Each shows a real value in ms (client: its ping to the host; host: the highest client ping); never "0 ms" when unmeasured. |
| C3 | Laptop: rebind Push-to-Talk (Keybinds), Transmission = Push-to-talk; talk. Host: Mute for All on the laptop. | Push-to-talk works with the new key; host mute still blocks the laptop's voice whatever its settings. |
| C4 | Make Host to the laptop (Player Stats & Management), then back; or a short Wi-Fi drop on the laptop with a running match. | After the transfer/reconnection both players still have their own settings (FOV, bindings, volumes) unchanged. |

## Automated coverage (reference, not a substitute)
Unit tests (settings registry, migration, window, display confirmation, presets, audio, HUD indicators, rebinding, controller defaults — simulated controller events), windowed input-gate probe (settings window checks), settings persistence probe, compile probe, player/map probes and the ENet session regression including a mid-match settings change: see STATUS.md "Check".

## Carried to Batch 06 (not human-tested; do not mark as passed)
Preserved unchanged from Batches 03–04 (Task 48), still assigned to Batch 06:
- Automatic reconnection after a temporary interruption without restarting the application.
- Reserved-player reconnection when ordinary late joining is disabled.
- Recovery with three or more actual players; multi-player administrative state recovery.
- Group voice communication with several simultaneous speakers and multi-player voice routing.
- Vote kicking: initiation, resolution, 50 % threshold, tied votes, group moderation.
- Host candidate selection by average peer latency and connection reliability, with join-order fallback (currently join order / EOS lobby owner).
- Intermittent EOS sign-in timeouts on the laptop (mitigated by retries, cause unconfirmed) and intermittent packet-loss observations.
- Remaining shutdown/resource cleanup warnings.
- Visual verification of the voice certificate setup dialogs (F7 preview) and the F3 overlay.
- F8 developer simulation on the owner's computers.
- Eight-player performance and stability.
