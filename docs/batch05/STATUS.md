# Batch 05 â€” Complete Settings & Template Customization: status

Branch: `MFT-05-PG` (from `main` @ `727225a`). Developer: PG. Target version: 0.0.5.

**State: in progress.**

## Tasks
- [x] 01 â€” Project preparation
- [x] 02 â€” Master roadmap correction
- [x] 03 â€” Review the existing settings architecture
- [x] 04 â€” Permanent settings and UI design principles
- [ ] 05 â€” Unified reusable settings interface
- [ ] 06 â€” Settings persistence architecture
- [ ] 07 â€” Explicit Save Settings button
- [ ] 08 â€” Reset and default behavior
- [ ] 09 â€” Gameplay settings category
- [ ] 10 â€” Optional FPS and ping indicators
- [ ] 11 â€” Gameplay visual comfort settings
- [ ] 12 â€” Crosshair configuration
- [ ] 13 â€” Sprint and crouch input behavior
- [ ] 14 â€” Dedicated Camera settings category
- [ ] 15 â€” First-person field of view
- [ ] 16 â€” Third-person camera customization
- [ ] 17 â€” Video settings category
- [ ] 18 â€” Safe display mode and resolution changes
- [ ] 19 â€” V-Sync and frame rate limits
- [ ] 20 â€” Render scale and brightness
- [ ] 21 â€” Graphics settings category
- [ ] 22 â€” Graphics quality presets
- [ ] 23 â€” Functional graphics adjustments
- [ ] 24 â€” Audio settings category
- [ ] 25 â€” Audio routing and volume behavior
- [ ] 26 â€” Voice settings category
- [ ] 27 â€” Voice settings and administrative restrictions
- [ ] 28 â€” Controls settings category
- [ ] 29 â€” Universal axis inversion
- [ ] 30 â€” Complete input action registry
- [ ] 31 â€” Keyboard and mouse keybinds category
- [ ] 32 â€” Keybind capture and conflict handling
- [ ] 33 â€” Contextual interaction prompt integration
- [ ] 34 â€” Functional controller support
- [ ] 35 â€” Controller settings category
- [ ] 36 â€” Controller analog input behavior
- [ ] 37 â€” Default Xbox controller layout
- [ ] 38 â€” Complete controller rebinding
- [ ] 39 â€” Controller menu navigation
- [ ] 40 â€” Controller detection and hot-plugging
- [ ] 41 â€” Shared UI theme and reusable components
- [ ] 42 â€” Centralized template identity customization
- [ ] 43 â€” Centralized gameplay and session defaults
- [ ] 44 â€” EOS project customization
- [ ] 45 â€” Extensible settings registration
- [ ] 46 â€” Configurable settings and category visibility
- [ ] 47 â€” Settings during multiplayer and recovery
- [ ] 48 â€” Preserve outstanding Batch 06 requirements
- [ ] 49 â€” Focused automated settings and input tests
- [ ] 50 â€” Final integration and regression pass
- [ ] 51 â€” Categorized developer documentation
- [ ] 52 â€” Human playtest checklist
- [ ] 53 â€” Windows export and automatic GitHub prerelease
- [ ] 54 â€” Batch completion report

## Task notes
- **01:** working directory `C:\Users\orsin\OneDrive\Desktop\MFT`; Godot `4.7.2.stable.mono.official.ed1daf0bf`. `main` clean and equal to `origin/main` @ `727225a` (Batch 04 merge, PR #6); no open PRs, no merge/rebase/cherry-pick in progress, no stashes. `MFT-05-PG` created from `main`; branches `MFT-00..04-PG` and all release tags preserved. EOS configuration and renderer untouched.
- **02:** CLAUDE.md Â§10: Batch 05 marked current; Batch 06 renamed "Final Validation & Template Preparation", "release as MFT 1.0.0" replaced by preparation wording, with the rule that the final release, systematic debugging, project-wide refactoring and closure procedures are decided separately by the owner, and that the roadmap stays at seven batches. Earlier batch PROMPT.md files keep the old name (verbatim records).

- **03 (review):** Already working and kept: `Settings` autoload (ConfigFile per profile at `Profile.settings_path()`, every `set_value` saved at once, `saved(ok)` signal); audio bus volumes (Master/Music/UI/Effects/Ambience/Voice, linear 0..1) and output device in `Audio`; validated voice settings in `Voice` (mode, gain, threshold, microphone device, push-to-talk binding `[controls] push_to_talk`, calibration, consent, per-player volume/mute); one `SettingsPanel` (Audio, Voice tabs) already opened by main menu, lobby and Escape menu through `App.open_settings()`; one theme (`ui/theme/mft_theme.tres`); `PlayerInput.action_label` feeding HUD prompts and sign placeholders. Present in code but without UI: mouse sensitivity/inversion (`[controls]`), camera overrides (`CameraConfig.option`, `[camera] fov/third_person_distance/head_bobâ€¦`), shadow quality (`[graphics] shadow_quality`). Missing: settings schema with defaults/validation/versioning/reset, debounced saving, explicit Save, Gameplay/Camera/Video/Graphics/Controls/Keybinds/Controller categories, FPS/ping indicators, crosshair toggle, sprint/crouch toggle, third-person height/angle, video settings, graphics presets, mute when unfocused, full rebinding and any controller support (no joypad events; built-in `ui_accept`/`ui_cancel` have no joypad buttons in 4.7.2), identity assets, session defaults. Engine limits found by a capability probe (Godot 4.7.2 Forward+): no built-in motion blur (needs a CompositorEffect); fullscreen modes always use the desktop resolution (no display-mode switching) and the refresh rate cannot be set; anisotropic filtering only affects materials using anisotropic texture filters and the test map has no textures; one audio output device for all game audio (voices included). Available: MSAA, FXAA, SMAA, TAA, 3D render scale (bilinear), SSAO quality, glow, colour adjustments, `Engine.max_fps`, V-Sync modes, `Viewport.texture_mipmap_bias`, `anisotropic_filtering_level`.
- **04:** CLAUDE.md Â§5 gains the permanent "Settings and input design" requirement (one interface, one setting/location/source of truth, central defaults, no unsupported settings, minimal confirmations, F3/logs for technical details, customizable, prompts follow bindings and the active device; tutorial prohibition unchanged).

## Decisions

## Questions

## Issues

## Check
