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

## Results — owner, 2026-12-04 (desktop, laptop, physical controller, real EOS)
**Batch 05 approved: Parts A, B and C accepted overall.** No confirmed gameplay bugs; no corrections requested. Human results only; automated and simulated results are in STATUS.md "Check". Only checks the owner confirmed individually are marked PASS. "Not confirmed" means not reported individually (neither failed nor passed); "Not tested" means not tried. Some individual observations were not recorded because the owner's microphone disconnected from the conversation used to report them; this is not an MFT microphone defect.

### Part A — desktop (approved overall)
| # | Result | Owner's observation |
| --- | --- | --- |
| A1 | PASS | Clean, readable settings interface; the left-side navigation with all nine categories approved. |
| A2 | PASS | Save Settings works; "Settings saved successfully." feedback shown. |
| A3 | Partly confirmed | Reset Defaults works; reset values persist after a restart. Reset All Settings (confirmation, Cancel, accept): not confirmed. |
| A4 | Not confirmed | Show FPS / Show Ping. |
| A5 | Not confirmed | Show Crosshair, Screen Shake, Head Bob. |
| A6 | PASS | Sprint Toggle and Crouch Toggle work. Toggles ending on menus/Alt-Tab: not confirmed separately. |
| A7 | Partly confirmed | FOV adjustment works. Third-person height, angle and distance: not confirmed. |
| A8 | Partly confirmed | Resolution change confirmation and fullscreen change confirmation work. Automatic rollback after the confirmation timeout, Borderless: not confirmed. Multiple monitors: not tested. |
| A9 | Not confirmed | V-Sync, FPS limit, render scale, brightness. |
| A10 | Not confirmed | Graphics presets and individual graphics settings. |
| A11 | Not confirmed | Individual audio settings (volumes, Mute When Unfocused, output device). |
| A12 | Not confirmed | Voice page (voice itself worked in Part C). |
| A13 | Not tested | Keyboard and mouse custom rebinding and conflicts. |
| A14 | Not tested | Prompts after rebinding. |
| A15 | PASS | Mouse sensitivity, X-axis inversion and Y-axis inversion work. |
| A16 | PASS | Settings persist after closing and restarting the application. |
| A17 | Not confirmed | Keyboard-only menu navigation. |

### Part B — physical controller (approved)
Controller model not recorded; Xbox default layout. Physical controller support is human-validated **for the tested hardware only**; other models (PlayStation included) are not physically validated.
| # | Result | Owner's observation |
| --- | --- | --- |
| B1 | PASS | Controller settings menu navigation works, described as "very fluid". |
| B2 | PASS (listed inputs) | Left stick movement, right stick camera, L3 sprint, A jump, B crouch, X beach ball pickup, beach ball throwing, Y drop, third-person camera switching, View player management panel, D-pad Up flashlight, D-pad Down F3, text chat access. Menu button, LB push-to-talk, diagonal speed and stick drift: not confirmed. |
| B3 | Not confirmed | Prompt switching between controller and keyboard/mouse. |
| B4 | Partly confirmed | The shared Invert X/Y affects controller camera movement; Reset Defaults restores normal controller camera movement. Controller camera sensitivity, deadzones and controller rebinding: not tested. |
| B5 | PASS | Disconnection and reconnection work; connection notification shown. |
| B6 | Not tested | Two controllers. |
| B7 | Not tested | PlayStation or other controller models. |
| B8 | Not confirmed | Controller ignored while the window is unfocused. |

### Part C — desktop + laptop over EOS (approved)
| # | Result | Owner's observation |
| --- | --- | --- |
| C1 | PASS | Desktop hosted a public session, the laptop joined, both entered gameplay. Settings opened during gameplay; changing the desktop's FOV and mouse sensitivity did not affect the laptop's; saving settings and resetting controls during gameplay work; multiplayer connectivity stayed functional during the local settings changes. |
| C2 | Not confirmed | Show Ping on both PCs. |
| C3 | Partly confirmed | Two-way voice works and stays functional after settings changes. Push-to-talk rebinding and host Mute for All with it: not tested. |
| C4 | Not tested | Settings after host transfer or reconnection. |
| — | PASS | End Session concluded the multiplayer playtest. |

### Accepted limitations (owner, 2026-12-04)
- Typing in text chat needs a keyboard; a controller can open chat but there is no on-screen keyboard, and none will be added.
- Controllers are validated only on the hardware used in this playtest.
- Unchanged from the build: no refresh-rate setting (Godot keeps the desktop mode in fullscreen); Motion Blur, Texture Quality, Anisotropic Filtering and Vibration hidden (no effect in MFT); one audio output device for all game audio.

## Carried to Batch 06 (not human-tested; do not mark as passed)
From Batch 05 (individual checks; Batch 05 itself is approved and not reopened):
- Display: automatic rollback after the confirmation timeout, Borderless and multiple monitors (A8); V-Sync, FPS limit, render scale, brightness (A9).
- Individual graphics settings and presets (A10); individual audio settings (A11); Voice page review (A12).
- Show FPS / Show Ping, including real ping values on two PCs (A4, C2); Show Crosshair, Screen Shake, Head Bob (A5); third-person camera height, angle and distance ranges (A7); Reset All Settings (A3); toggles ending on menus/Alt-Tab (A6); keyboard-only menu navigation (A17).
- Keyboard and mouse custom rebinding, conflicts and prompts after rebinding (A13, A14).
- Controller: custom rebinding, camera sensitivity and deadzones (B4); LB push-to-talk, Menu button, diagonal speed and stick drift (B2); prompt switching (B3); two controllers (B6); PlayStation and other models (B7); unfocused window (B8).
- Push-to-talk rebinding with host Mute for All (C3); settings after host transfer or reconnection (C4).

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
