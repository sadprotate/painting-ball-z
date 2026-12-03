# Batch 02 — First-Person Controller & Interactive World: status

Branch: `MFT-02-PG` (from `main` @ `b98a161`). Developer: PG.

## Tasks
- [x] 01 — Project preparation and branch creation
- [x] 02 — Preserve and refine the permanent roadmap
- [x] 03 — Review existing player and network architecture
- [x] 04 — Reusable full-body player scene
- [x] 05 — Core player movement
- [x] 06 — Sprinting, jumping and crouching
- [x] 07 — Character animations and physical presence
- [x] 08 — First-person and third-person camera systems
- [x] 09 — Stamina system
- [x] 10 — Basic gameplay HUD
- [x] 11 — Multiplayer movement synchronization
- [x] 12 — Spawn management and out-of-bounds recovery
- [x] 13 — Reusable interaction system
- [x] 14 — Physical object ownership
- [x] 15 — Networked beach ball
- [x] 16 — Reusable doors
- [x] 17 — Light switches and environmental lighting
- [x] 18 — Dynamic shadows
- [x] 19 — Reusable player flashlight
- [x] 20 — Expandable physical surface system
- [x] 21 — Generate original movement sounds
- [x] 22 — Generate original interaction sounds
- [x] 23 — Positional environmental audio
- [x] 24 — Reusable gameplay noise infrastructure
- [x] 25 — Centralized input actions
- [x] 26 — Input handling and existing gameplay menus
- [x] 27 — Lightweight multiplayer testing map
- [x] 28 — Readable signs and test instructions
- [x] 29 — Serializable player and world state
- [x] 30 — Categorized implementation documentation
- [x] 31 — Final integration and regression testing
- [x] 32 — Human multiplayer playtest checklist
- [x] 33 — Windows export and automatic GitHub prerelease
- [x] 34 — Batch completion report

## Progress notes
- 01: Working directory is the MFT repo. Godot `4.7.2.stable.mono.official.ed1daf0bf` (exit 0). After fetch, `main` = `origin/main` = `b98a161` (Batch 01 merge, PR #2), working tree clean. No `MFT-02-PG` existed locally or on GitHub; created from `main`. EOS credentials file (`config/eos_credentials.cfg`, gitignored) left untouched.
- 02: CLAUDE.md §10 roadmap: batch organization kept (00–06); Batch 02 marked current and Batches 02–06 rewritten with the brief's refinements (voice activation default, dynamic mic intensity, per-speaker processing, communication devices, occlusion in 03; full rebinding etc. in 05). New §5 "Permanent template boundaries" (no health/damage/combat/weapons/death/AI/inventory/classes/sanity/objectives/nameplates/manual resets/game art; out-of-bounds recovery is technical). `Roadmap.png` stays the visual reference; the written roadmap wins.
- 03: Reviewed Session/App/world/audio/test harness. Architecture recorded in `docs/features/architecture.md` ("Gameplay architecture"): new provider-independent `WorldSync` autoload, owner-simulated host-validated movement, host-authoritative world objects, stable `user_id`/`net_id` identities with `get_state`/`apply_state`, compact binary packets, one trigger per sound, host-only gameplay noise. **Found and fixed a Batch 01 latent bug:** EOSG refuses packets over 1170 bytes (no fragmentation) and the roster broadcast for eight players was 1928 bytes; now an array format (840 bytes). Tests: unit `test_roster_fits_eos_packet` PASS; ENet session pair `client` PASS (roster, chat, ready, match, leave).
- 04–09, 25 (one commit; the controller, rig, camera, stamina and input actions depend on each other): `game/player/` — `PlayerCharacter` (player.tscn), `PlayerConfig` + `default_player_config.tres`, `Stamina`, `PlayerInput`, `PlayerCamera` + `CameraConfig`, replaceable `CharacterRig` with `ProceduralHumanoidRig` (primitive-mesh humanoid, two-bone IK, procedural idle/breathing/walk/run/crouch/air/land/turn/reach/hold/throw/drop). Input actions in project.godot; `App.gameplay_input_allowed()` gate (Task 26 groundwork). Physics layer names world/player/prop/interactable. Tests: `tests/probes/player_probe.tscn` 31 checks PASS (speeds, diagonal, sprint/stamina drain/exhaustion/regen delay/rate/resume threshold, jump height, landing, no double jump, crouch speed, blocked stand-up and jump under a low ceiling, stairs up/down, 30° slope up/stand, 60° refused, wall, pitch limits, footsteps only when moving); compile probe 43 files PASS. Visual (`tests/probes/character_shot.tscn`, 5 captures — justified: first-person body visibility is the core visual requirement and needed two corrections): hands visible at level view; at −62° hands, knees, shins and feet visible; at −75° chest; full-body self-shadow including the head; other characters complete; third-person walk pose OK. Corrections from the captures: forearms sleeve-coloured with box hands; shorter leg segments so knees no longer hide the feet. Remaining: animation feel, sway/bob comfort → HUMAN TEST REQUIRED.
- 11–12 (one commit; recovery is part of the host validation path): `WorldSync` autoload, `PlayerStateCodec` (37 bytes), `SnapshotBuffer`, player network hooks, `MatchWorld` (spawns, bounds, recovery spawn, player spawn/removal), `game/match_scene` setting, generated test map (`tools/build_test_map.gd`; arena, environment, 8 spawns). Removed the Batch 01 `send_look` RPCs and the placeholder room. Tests: unit codec/buffer PASS; compile probe 52 files PASS; ENet pair `host_play:client_play` PASS without and with the UI (movement sync exact after settling, crouch, host movement, speed-hack correction, out-of-bounds recovery to spawn on both peers, leave cleanup, world released); Batch 01 ENet pair `client` PASS (session.gd changed). EOS two-identity movement sync: HUMAN TEST REQUIRED.
- 10 + 26 (one commit; the HUD visibility depends on the gate): `MatchHud` (crosshair, prompt, stamina bar, notices, controls hint), `PlayerCharacter.interaction_prompt`, `PlayerInput.action_label`, `App.hud()` / `overlay_layer()`. The Batch 01 escape menu already had Resume, Settings, copyable code, Leave Match, Exit Game and no pausing; kept. Tests: compile probe 53 files PASS; HUD screenshot (1, `--shot-match`) — layout OK after moving the stamina bar above the hint; `input_gate_probe` 11/11 PASS. Readability at other resolutions and feel: HUMAN TEST REQUIRED.
- 07, 13–19 (one commit; entity registry, validation, prop sync and the test-map objects depend on each other): `PlayerInteractor`, WorldSync entities (`register_entities`, `request_interact`/`check_reach`, `broadcast_entity`, prop snapshots, `request_release`, `release_objects_of`), `NetProp` + beach ball, `Door`, `LightSwitch`, `LightFixture`, `GraphicsSettings`, flashlight, `Audio.play_at` (positional pool, refined in T23), `SurfaceLibrary`/`SurfaceDefinition` (completed in T20), `GameNoise` autoload (completed in T24); test map: ground, interaction plaza, lighting building, ball. Task 07: reach/hold/throw/drop now fire from real interactions. Tests: unit 8/8 PASS (prop codec, door/switch state, door never traps, surfaces, graphics); compile probe 71 files PASS; ENet pair `host_objects:client_objects` PASS (see interactions.md); visual: 2 captures (hold pose; lighting hall) — fix: flashlight moved ahead of the first-person hands. Failed approach: rotating a hinge parent of an `AnimatableBody3D` left the physics panel closed (client hit the closed position) → the panel body is moved directly. Sounds (door, switch, ball, flashlight) are wired by id; the generated files come in T21–T22. HUMAN TEST REQUIRED: feel, throw latency on the thrower's screen, EOS two-PC sync.
- 20–24 (one commit; sounds, surfaces, spatial playback and noise share the footstep/impact paths): generator extended (`tools/generate_audio.py`, 28 new WAVs, UI/music files byte-identical), `tools/build_audio_library.gd` (library ids, footstep randomizers), `PlayerSounds`, head `AudioListener3D`, `Audio.play_at` spatial profiles + duplicate guard, `SoundEmitter`, Effects/Ambience sliders, `NoiseConfig.step_intensity`, noise from footsteps/landings/doors/switches/pickups. Tests: unit 10/10 PASS (`test_sound_library`, `test_gameplay_noise`); compile 75 files PASS; player probe 31/31 PASS; ENet pairs play (incl. 3 client footstep noise events at 0.5 on the host) and objects PASS. Headless leak messages for audio playbacks at exit are a dummy-driver artifact (none windowed); test scripts now stop audio before quitting. HUMAN TEST REQUIRED: listening (balance, surfaces distinct, attenuation, no doubles).
- 27–29 (one commit; the signs live in the generated map and the snapshot test uses it): generator areas `_movement_area` (jump blocks, stairs + platform + 25° slope, 55° slope, crouch tunnel, out-of-bounds pier) and `_sound_area` (emitter room, quiet room, L-shaped corridor, 5 more doors), `_ramp` and `_sign` helpers; `ReadableSign` + `ReadablePanel`, 6 signs; `WorldSync.capture_snapshot`/`capture_player`/`restore_snapshot`/`restore_player`/`snapshot_to_bytes`/`snapshot_from_bytes`. **Fixed** a controller step-up failure on 0.25 m risers with 0.4 m treads, found by the new map probe (down-sweep hit the next riser's edge → half-distance retry). Tests: map probe 14/14 PASS; player probe 31/31 PASS (re-run after the step-up change); input gate 17/17 PASS (6 new sign checks); unit 11/11 PASS (`test_world_snapshot`); compile 79 files PASS. Captures (2): movement-course sign (title readable on the board) and the open start-sign panel (layout OK). Windowed gate run printed "7 RIDs of type Texture leaked" at exit (sign `Label3D`s freed during quit; no functional effect). HUMAN TEST REQUIRED: course feel, sign readability, emitter audibility through the doors.
- 30: Category docs were updated with each task (player, controls, interactions, audio, networking, sessions, settings_ui, testing_diagnostics, architecture); final pass: index rows cover every Batch 02 topic, networking.md lists all gameplay RPCs with modes and sizes, stale forward references removed. No separate per-task reports.
- 31: Regression runner extended with the Batch 02 rows (unit, player course, test map, gameplay pair with UI, objects pair). Results (automated): ENet regression 18/18 PASS; EOS single identity: online probe (READY + PUID), EOS lobby probe, lobby browser probe, solo EOS host match with the input gate probe 17/17 — PASS. No regressions found, no fixes needed in this pass. Not run: two independently authenticated EOS clients (one Windows account shares one EOS identity; a second account needs a password) → HUMAN TEST REQUIRED; windowed gate probe and screenshots are not part of the headless runner (run separately in Tasks 26–28).
- 32: `docs/batch02/PLAYTEST.md`: part A (one PC, solo: body/cameras, movement, stamina, signs, course, out of bounds, ball, door, lights, flashlight, sounds, non-pausing menu, laptop FPS) and part B (desktop + laptop over EOS: spawns, movement/animation sync, flashlight direction, competing pickup, throw convergence, door safety, lights, recovery, release on leave, late-join refusal), diagnostics and known limits.
- 33: Version 0.0.1 → 0.0.2 and network protocol 1 → 2 (`project.godot`; Batch 01 builds cannot join Batch 02 builds — intended, the gameplay RPCs changed). `tools/export_windows.ps1`: export OK, product metadata synced (0.0.2.0), Visual C++ runtime bundled, `check_dll_dependencies.py` "every dependency is available on clean Windows". `MFT.pck` contains the test map areas, signs and gameplay sounds; no tests/tools/docs. Smoke test of the exported exe (`MFT.exe --headless -- --profile=dev8 --smoke-exit=8`): SDK initialized (MFT 0.0.2), signed in to EOS — PASS. ZIP: 8 files in a top-level `MFT-v0.0.2-Batch02-Windows/` folder, integrity OK, no standalone credential/config/key files (the restricted game-client values are only inside `MFT.pck`), 47.9 MB, SHA-256 `5942c26eea6bc81d1105dd3d0daddf50c216bdb449ec618001cc4ea1da86dd00`.

## Decisions
- 03: Movement is owner-simulated and host-validated (not server-simulated with reconciliation); shared world objects are host-authoritative. Rationale in architecture.md.
- 03: Gameplay replication uses a custom autoload (`WorldSync`) rather than MultiplayerSpawner/MultiplayerSynchronizer: explicit host relay with `server_relay = false`, validation per request, compact packets under the EOS limit, and stable ids for Batch 04.
- 04: First-person arms are the rig's own arms with camera-space IK targets (not a separate floating viewmodel); head/neck are shadow-only locally so the full-body shadow stays complete.
- 05: Stairs handled by a step-up routine in the controller (not ramp colliders), so any map with real steps up to `step_height` works.
- 09: Jump stamina cost is applied but never blocks a jump (configurable to 0).
- 11: Falling speed is not validated (gravity, drops); only horizontal speed and rise. Downward teleports therefore pass validation but end in out-of-bounds recovery when they leave the map.
- 14: Players do not collide with props; the host pushes props away from players instead (stable, no standing on the ball, no proxy-induced depenetration impulses).
- 15: Props leaving the playable bounds return to their map placement automatically (technical recovery, not a reset control).
- 16: Doors swing away from the opener; closing is refused/undone while a player is in the sweep.
- 23: Sound duplication is prevented by design (one trigger per sound) plus a 40 ms same-id/same-spot guard in `Audio.play_at`; the local player hears from the head, not the third-person camera.
- 24: Gameplay noise uses the host's view of each player (interpolated proxies) and is independent of audio settings.
- 27: Sound area rooms and the L corridor are open-top (sunlit, cheap); occlusion in Batch 03 uses walls and doors, not roofs.
- 28: Signs are local-only interactables (no host round trip, no network state); placeholders follow the current bindings.
- 29: Snapshots use Godot binary serialization of plain dictionaries (stable ids only); restoring crouch/flashlight of remote players is left to their owners (Batch 04 reconnect flow).
- 12: The test map is generated by a script (`tools/build_test_map.gd`) so every area stays reproducible and reviewable as code; the outputs are normal scenes.

## Questions

## Issues
- 03 (fixed): eight-player roster exceeded the EOS packet limit (see notes).

## Check
Batch 02 completion report (Task 34):
- Tasks 01–34 complete on `MFT-02-PG`. Implemented: full-body first-person character with replaceable procedural rig and animations, walk/sprint/jump/crouch, stamina, first/third-person cameras with optional effects, HUD, input actions and gating; host-validated player sync with out-of-bounds recovery; interaction system, host-authoritative object ownership, beach ball physics sync, doors that never trap players, light switches/fixtures, shadows, flashlight; concrete/metal surfaces, generated movement/interaction/environment sounds, positional audio, gameplay noise events (no consumers); generated test map (arena, interaction plaza, lighting building with dark room, movement course, out-of-bounds pier, sound rooms and L corridor) with readable instruction signs; serializable world/player snapshot entry points for Batch 04.
- Automated results: ENet regression 18/18 PASS; unit 11/11; player course 31/31; test map 14/14; input gate 17/17 (ENet and EOS); EOS single identity sign-in/lobby/browser PASS; exported exe EOS sign-in PASS. Visual checks: 10 captures over the batch (reasons in the notes above).
- Fixed during the batch: eight-player roster over the EOS packet limit (Batch 01 latent bug); door physics not following a rotating hinge parent; step-up failing on 0.25 m risers with 0.4 m treads.
- Not tested by Claude (HUMAN TEST REQUIRED, PLAYTEST.md): two EOS identities / desktop + laptop sync of players, ball, doors, lights and flashlight; listening checks; feel (movement, throw, door, camera effects); sign readability; laptop performance.
- Known limits: thrower sees a short pause before the ball flies; sounds are not occluded yet (Batch 03); no late join, reconnect or migration (Batch 04); world snapshot is larger than one EOS packet (Batch 04 chunks it).
- Decisions made without explicit guidance: see Decisions (movement authority model, custom WorldSync instead of MultiplayerSynchronizer, generated map, props not colliding with players, step-up instead of ramp colliders, open-top sound area, local-only signs, protocol bump to 2).
- External setup: none new (same EOS credentials file; never committed).

## Human playtest — round 1 and approval (2026-12-03)
Build `v0.0.2-batch02-playtest`, desktop + laptop over real EOS. Owner-confirmed (HUMAN PASS): standalone build works on both PCs; player names persist; both PCs host public matches and join each other's; real EOS connectivity; movement synchronization; walking, sprinting, jumping, crouching; stair ascent; crouch tunnel; first-person hands and legs acceptable; first/third-person switching on both PCs; stamina depletion and regeneration; ball pickup, carry, drop, throw, bounce; throwing responsiveness acceptable; simultaneous pickup by both players twice → one owner each time; a non-host leaving while holding the ball drops it; door operation and sync; doors refuse to close on a player; light switches and sync; dynamic shadows; flashlights on both PCs; footstep surface detection; crouch/walk/sprint loudness distinguishable; distance attenuation; readable signs; out-of-bounds recovery; world keeps running behind the Escape menu. Performance: desktop 144 FPS / ~50 ms ping, laptop 60 FPS / ~39 ms ping — acceptable.

Failed or reported (corrections requested, owner brief in PROMPT.md): C01 stair descent bounces step by step; C02 lighting room still visible with both lamps off; C03 third-person camera sees through walls at some angles with the right shoulder against a wall; C04 private lobby joined by code failed ("peer-to-peer connection could not be established", host timed out; retry did not help; public lobby later worked after restarting); C05 public lobby only appeared after pressing Refresh; C06 lobby codes visible on screen and in chat (streamer safety). Walls and doors do not block sound: expected (Batch 03).

Not explicitly confirmed (not counted as passed): private lobby join by code in this build (failed, C04), late-join refusal, remote view of another player's flashlight direction, identical ball resting spot on both PCs, remote view of out-of-bounds recovery, jump blocks and steep slope, ball impact sound on metal, Effects/Ambience sliders, sign close keys, version/protocol text, F3 review beyond FPS and ping.

## Final corrections (owner brief, 2026-12-03)
- [x] C01 — Smooth stair descent: cause and fix in player.md ("Stair descent"). Reproduced first: map stairs 46 airborne frames / 3 landings walking down, player-probe stairs 27 / 2. After `_try_step_down()`: 0 airborne frames and 0 landings walking and sprinting down the map stairs and the probe stairs; a 2 m drop still falls and lands; step-up, slopes, steep slope, jump blocks, tunnel unchanged. Tests: map probe 17/17 PASS, player probe 32/32 PASS. The first version undid step-ups (the lifted body was slid back down before reaching the step) → step-down is skipped in a step-up frame and never moves against the direction of travel. Movement packets unchanged; ENet sync pairs in the final pass. HUMAN TEST REQUIRED: feel of walking down stairs.
- [x] C02 — Fully lit and completely dark lighting room: causes and fix in interactions.md ("Interior darkness"): new reusable `InteriorZone` (black ambient, no sky, no edge blending, no reflections) for the hall and the dark room; the hall's single lamp replaced by north and south ceiling lamps with a switch each (entity count 12 → 13). Measured with the new screenshot-probe luminance stats: all on 98.5 % visible, one lamp 85.7 %, all off 0.0 % (max 0.0000), flashlight only 14.5 %, dark room 0.0 %. 3 captures viewed (justified: the acceptance criteria are visual): all lamps on (evenly lit, pillar shadow), flashlight only (beam on black), HUD in darkness (crosshair, notice, stamina bar and hint readable). Map probe 17/17, unit 11/11, compile 80 files PASS. HUMAN TEST REQUIRED: darkness and lamp comfort on both monitors, remote flashlight in the dark hall.
- [x] C03 — Third-person camera wall clipping: cause and fix in player.md ("Cameras"). Reproduced first with new map-probe camera checks (pivot→camera ray and a near-plane sphere must not touch world geometry): right shoulder to wall 25/65 views behind the wall, left 0/65, interior corner 36, back to closed door 14, right shoulder to closed door 27, crouched under the tunnel roof 39. After `clear_offset()`: 0 in all seven cases; full 2.83 m arm in the open; back to first person. Map probe 26/26 PASS. HUMAN TEST REQUIRED: camera feel against walls on both sides.
- [ ] C04 — Private lobby P2P connection failure
- [ ] C05 — Automatic lobby browser refresh
- [ ] C06 — Streamer-safe lobby code privacy
- [ ] Batch 03 occlusion requirements confirmed in the roadmap

## Releases
| Tag | Commit | ZIP | State |
| --- | --- | --- | --- |
| `v0.0.2-batch02-playtest` | `6d5f617` | `MFT-v0.0.2-Batch02-Windows.zip` | Playtested 2026-12-03: core approved; corrections C01–C06 requested |
