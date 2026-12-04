# Batch 05 â€” Complete Settings & Template Customization: status

Branch: `MFT-05-PG` (from `main` @ `727225a`). Developer: PG. Target version: 0.0.5.

**State: in progress.**

## Tasks
- [x] 01 â€” Project preparation
- [x] 02 â€” Master roadmap correction
- [x] 03 â€” Review the existing settings architecture
- [x] 04 â€” Permanent settings and UI design principles
- [x] 05 â€” Unified reusable settings interface
- [x] 06 â€” Settings persistence architecture
- [x] 07 â€” Explicit Save Settings button
- [x] 08 â€” Reset and default behavior
- [x] 09 â€” Gameplay settings category
- [x] 10 â€” Optional FPS and ping indicators
- [x] 11 â€” Gameplay visual comfort settings
- [x] 12 â€” Crosshair configuration
- [x] 13 â€” Sprint and crouch input behavior
- [x] 14 â€” Dedicated Camera settings category
- [x] 15 â€” First-person field of view
- [x] 16 â€” Third-person camera customization
- [x] 17 â€” Video settings category
- [x] 18 â€” Safe display mode and resolution changes
- [x] 19 â€” V-Sync and frame rate limits
- [x] 20 â€” Render scale and brightness
- [x] 21 â€” Graphics settings category
- [x] 22 â€” Graphics quality presets
- [x] 23 â€” Functional graphics adjustments
- [x] 24 â€” Audio settings category
- [x] 25 â€” Audio routing and volume behavior
- [x] 26 â€” Voice settings category
- [x] 27 â€” Voice settings and administrative restrictions
- [x] 28 â€” Controls settings category
- [x] 29 â€” Universal axis inversion
- [x] 30 â€” Complete input action registry
- [x] 31 â€” Keyboard and mouse keybinds category
- [x] 32 â€” Keybind capture and conflict handling
- [x] 33 â€” Contextual interaction prompt integration
- [x] 34 â€” Functional controller support
- [x] 35 â€” Controller settings category
- [x] 36 â€” Controller analog input behavior
- [x] 37 â€” Default Xbox controller layout
- [x] 38 â€” Complete controller rebinding
- [x] 39 â€” Controller menu navigation
- [x] 40 â€” Controller detection and hot-plugging
- [x] 41 â€” Shared UI theme and reusable components
- [x] 42 â€” Centralized template identity customization
- [x] 43 â€” Centralized gameplay and session defaults
- [x] 44 â€” EOS project customization
- [x] 45 â€” Extensible settings registration
- [x] 46 â€” Configurable settings and category visibility
- [x] 47 â€” Settings during multiplayer and recovery
- [x] 48 â€” Preserve outstanding Batch 06 requirements
- [x] 49 â€” Focused automated settings and input tests
- [x] 50 â€” Final integration and regression pass
- [x] 51 â€” Categorized developer documentation
- [x] 52 â€” Human playtest checklist
- [ ] 53 â€” Windows export and automatic GitHub prerelease
- [ ] 54 â€” Batch completion report

## Task notes
- **01:** working directory `C:\Users\orsin\OneDrive\Desktop\MFT`; Godot `4.7.2.stable.mono.official.ed1daf0bf`. `main` clean and equal to `origin/main` @ `727225a` (Batch 04 merge, PR #6); no open PRs, no merge/rebase/cherry-pick in progress, no stashes. `MFT-05-PG` created from `main`; branches `MFT-00..04-PG` and all release tags preserved. EOS configuration and renderer untouched.
- **02:** CLAUDE.md Â§10: Batch 05 marked current; Batch 06 renamed "Final Validation & Template Preparation", "release as MFT 1.0.0" replaced by preparation wording, with the rule that the final release, systematic debugging, project-wide refactoring and closure procedures are decided separately by the owner, and that the roadmap stays at seven batches. Earlier batch PROMPT.md files keep the old name (verbatim records).

- **03 (review):** Already working and kept: `Settings` autoload (ConfigFile per profile at `Profile.settings_path()`, every `set_value` saved at once, `saved(ok)` signal); audio bus volumes (Master/Music/UI/Effects/Ambience/Voice, linear 0..1) and output device in `Audio`; validated voice settings in `Voice` (mode, gain, threshold, microphone device, push-to-talk binding `[controls] push_to_talk`, calibration, consent, per-player volume/mute); one `SettingsPanel` (Audio, Voice tabs) already opened by main menu, lobby and Escape menu through `App.open_settings()`; one theme (`ui/theme/mft_theme.tres`); `PlayerInput.action_label` feeding HUD prompts and sign placeholders. Present in code but without UI: mouse sensitivity/inversion (`[controls]`), camera overrides (`CameraConfig.option`, `[camera] fov/third_person_distance/head_bobâ€¦`), shadow quality (`[graphics] shadow_quality`). Missing: settings schema with defaults/validation/versioning/reset, debounced saving, explicit Save, Gameplay/Camera/Video/Graphics/Controls/Keybinds/Controller categories, FPS/ping indicators, crosshair toggle, sprint/crouch toggle, third-person height/angle, video settings, graphics presets, mute when unfocused, full rebinding and any controller support (no joypad events; built-in `ui_accept`/`ui_cancel` have no joypad buttons in 4.7.2), identity assets, session defaults. Engine limits found by a capability probe (Godot 4.7.2 Forward+): no built-in motion blur (needs a CompositorEffect); fullscreen modes always use the desktop resolution (no display-mode switching) and the refresh rate cannot be set; anisotropic filtering only affects materials using anisotropic texture filters and the test map has no textures; one audio output device for all game audio (voices included). Available: MSAA, FXAA, SMAA, TAA, 3D render scale (bilinear), SSAO quality, glow, colour adjustments, `Engine.max_fps`, V-Sync modes, `Viewport.texture_mipmap_bias`, `anisotropic_filtering_level`.
- **04:** CLAUDE.md Â§5 gains the permanent "Settings and input design" requirement (one interface, one setting/location/source of truth, central defaults, no unsupported settings, minimal confirmations, F3/logs for technical details, customizable, prompts follow bindings and the active device; tutorial prohibition unchanged).

- **05–08 (settings window, persistence, Save, reset):** `ui/settings_panel.gd` rewritten as the one window (main menu, lobby, Escape menu through `App.open_settings()`): sidebar with the nine categories, scrolling page of generic rows built from the registry, custom sections (Voice, bindings, controller), footer Reset All Settings (confirmation) · inline feedback · Reset Defaults (category) · Save Settings · Back; LB/RB switch categories, Escape/B/Menu close. `core/settings.gd` rewritten as a registry (definitions, validation, ranges, options, defaults once, pending values, debounced automatic save + explicit `save_now()` with the real result, file version 2 with migration of Batch 01–04 files, obsolete-key cleanup, per-category reset hooks, visibility). Definitions in `core/settings_schema.gd`. Tests: unit `settings_registry`, `settings_migration`, `settings_window` PASS; windowed `input_gate_probe` settings checks PASS; screenshots of Video and Gameplay pages reviewed (a clipped check box label "O" found and fixed: `UIKit.CHECK_MIN_WIDTH`).
- **09–13 (Gameplay):** Show FPS / Show Ping (top-left HUD lines "FPS: N" / "Ping: N ms", "n/a"/"measuring..." when unmeasured, same measurement as F3, hidden while F3 is open), Screen Shake and Head Bob intensity (0 % = off), Motion Blur hidden behind `PlayerCamera.motion_blur_provider` (no engine effect in Forward+), Show Crosshair (prompt and ray unchanged), Sprint/Crouch Hold/Toggle with resets on blocked input, focus loss, controller loss, mode change and placement (spawn/restart/recovery). Tests: unit `hud_indicators`; player probe PASS; toggles in real play: HUMAN TEST.
- **14–16 (Camera):** FOV 55–95° vertical; third-person height, angle, distance (collision clearance unchanged); rows hidden without third person. Player and map probes PASS; visual check: HUMAN TEST.
- **17–20 (Video):** `core/video_settings.gd`: Windowed/Borderless/Fullscreen, monitor, resolution (Windowed only), V-Sync, FPS limit, render scale (bilinear), brightness; 15 s Keep/Revert (`ui/settings/display_confirm.gd`); safe launch fallbacks; command-line display flags override. No refresh-rate setting (Godot does not change the monitor mode). Unit `display_confirmation` PASS; real display changes: HUMAN TEST.
- **21–23 (Graphics):** presets Low/Medium/High/Ultra/Custom (`GraphicsSettings.PRESETS`), shadows, AA, AO, bloom; texture quality and anisotropic filtering hidden (no textured content). Unit `graphics_presets` PASS.
- **24–27 (Audio, Voice):** volumes as registered settings, output device with runtime fallback that keeps the saved choice, Mute When Unfocused; Voice page = Batch 03 tools unchanged, push-to-talk key shown (rebound in Keybinds), host global mute unaffected. Unit `audio_settings`, existing voice tests and `voice_setup_dialog_probe` PASS.
- **28–29 (Controls):** mouse sensitivity H/V as multipliers (old rad/px values migrated), one Invert X/Y for mouse and controller in both views. Unit `controller_defaults` (shared inversion) PASS.
- **30–33 (actions, keybinds, conflicts, prompts):** `core/input_actions.gd` registry; `ui/settings/bindings_page.gd` (primary/secondary, capture, Escape/Delete, required/locked rules, wheel refused for held actions, Replace/Cancel conflicts); prompts and signs follow bindings and the active device. Unit `rebinding` PASS (simulated input).
- **34–40 (controllers):** `core/input_devices.gd` autoload; Xbox default layout in `[input]`; analog move/look with deadzones and sensitivity; controller bindings; menu navigation (B back on every screen, `App.focus_default()`); hot-plug and one active controller; PlayStation button names. Unit `controller_defaults`, `rebinding` PASS with simulated events; no physical controller available to Claude: HUMAN TEST (PLAYTEST Part B).
- **41–46 (theme, identity, defaults, EOS docs, registration, visibility):** theme variations SectionLabel/FeedbackLabel/HudLabel + separator, `UIKit` row helpers and spacing constants; `product/logo`, `product/menu_background(_color)`, `online/default_lobby_public`, `online/default_late_join`, `game/third_person_enabled`, `game/controller_enabled`, `settings_ui/hidden`; developer vs player configuration table (settings_ui.md), EOS project replacement guide (networking.md, no credentials changed or rotated); registration and visibility API with examples.
- **47 (settings during multiplayer):** settings are local only (never in session/world state or sent), so they survive late join, restart, return to lobby, reconnection, transfer and migration; the settings window never pauses the tree, and the Batch 04 recovery freeze is unchanged. Input stays gated while menus are open (keyboard, mouse and controller; unfocused windows ignore controllers). New e2e step in `client_play`: with the settings window open the client changes FOV, graphics preset, sprint mode, music volume and render scale and saves; the session stays ACTIVE with both players, no freeze, no pause; the movement/correction/recovery checks then pass on the same session. `run_pair.sh host_play:client_play --provider=enet --e2e-with-app` → host PASS, client PASS (ENet, not EOS evidence).
- **48 (Batch 06 carry-over):** nothing deferred was marked passed; the list (automatic reconnection without restart, reserved reconnection with late join off, recovery and administration with 3+ players, group voice, vote kick and thresholds, latency/reliability-based host selection, laptop sign-in timeouts, packet-loss observations, shutdown warnings, voice setup dialog and F3 visual checks, F8 on the owner's PCs, eight-player performance) is kept in CLAUDE.md §10 and PLAYTEST.md "Carried to Batch 06". No related regression found in Batch 05.
- **50 (regression):** see Check.
- **51 (docs):** settings_ui.md (window, architecture, categories, video, graphics, identity/defaults, extension examples), controls.md (registry, bindings, rebinding, controllers, gating), player.md (camera settings, toggles), audio.md (volume settings, focus mute, device fallback), communication.md (Voice page integration), networking.md (configuring another game's EOS project), architecture.md (autoloads, identity keys, local-only settings), testing_diagnostics.md, README index. Player-facing texts no longer name F3 literally (overlay hint follows the binding; voice messages say "diagnostics overlay").
- **52 (playtest):** `docs/batch05/PLAYTEST.md`: Part A desktop (17 checks), Part B controller (8 checks, NOT RUN if no controller), Part C desktop + laptop (4 short checks), Batch 06 carry-over. Version 0.0.5, protocol 4 (no network message changed).

## Decisions
- Tasks 05–46 were developed together because every category is defined in one shared registry/schema and one settings window; they are committed together (with their tests and docs) instead of one commit per task.
- Controller layout deviation: Y = Drop (MFT has a separate drop action); RB, LT and D-pad Right stay unassigned. Text Chat on D-pad Left as proposed (B closes it).
- No Refresh Rate setting: Godot keeps the desktop mode in both fullscreen modes, so a refresh-rate choice would not work (documented). Resolution applies to Windowed only, with a note pointing to Render Scale.
- Motion Blur, Texture Quality, Anisotropic Filtering and Vibration are registered but hidden (no working effect in MFT); each has a documented hook to show it.
- FPS/Ping indicators exist in the match HUD only (gameplay screen per the brief).
- Settings window 1000 × 620 (fits 1152 × 648 minus margins); the controller binding capture ends after 5 s without input.

## Questions

## Issues
- A compile check was run once without `--profile`, so this PC's default (non-dev) MFT settings file was migrated to version 2 early (same conversion every player gets on first launch of 0.0.5; nothing lost).
- Unit test runs end with "ObjectDB instances leaked at exit" from UI sounds still playing at teardown (test artefact, also before Batch 05 changes); not a product leak.

## Check
Final integration/regression pass (2026-12-04, PG desktop):
- `bash tests/run_regression.sh <godot> <dir> enet`: 27/27 PASS — eosg_smoke, core_config, compile_all, unit, voice_setup, player_course, test_map, acoustics, settings_set/check, voice_solo, session_ui, session_private, badproto, gameplay_ui (with the new mid-match settings step), objects, voice, admin, vote (3 instances), host_leave, host_crash, recovery, migration, devkeys, cancel_join, offline_guard, bad_code. ENet session tests are not EOS evidence.
- Real EOS (one Windows identity, dev1): online_probe (READY), eos_lobby_probe, eos_p2p_probe, browser_probe, voice_solo_probe → all exit 0 (PASS). Two-identity EOS sessions need two PCs: HUMAN TEST (PLAYTEST Part C).
- Windowed `input_gate_probe` 63 checks PASS; after the version bump and last text edits: unit 42/42, compile 139 files, core_config PASS.
- NOT RUN here: physical controllers, real display mode changes on monitors, multi-monitor, two-PC EOS checks, visual review of every page (two screenshots reviewed: Video, Gameplay).
