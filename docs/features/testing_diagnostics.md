# Testing and diagnostics

## Diagnostics overlay (Task 23)
`ui/diagnostics_overlay.gd` (`DiagnosticsOverlay`, CanvasLayer 20 in `App`), toggled by action `toggle_diagnostics` (F3) on every screen. Refreshes 4×/s: build info, FPS, provider + status, profile, session state (+host), connection status, transport link (EOS: direct or relayed per P2P connection; "-" when unknown), lobby code (always masked "•••••• (hidden; …)", even after Show Code; settings_ui.md "Lobby code privacy"), players/capacity, local player ID (provider identity), local name, local peer ID, host name + ID, ping (host: per-player RTT; client: own RTT as measured by the host), packet loss "not measured", and (Batch 03, `Voice.diagnostics_text()`) voice: channel state, microphone status, mode, local voice state, intensity while transmitting, playback speakers/active routes, who is speaking, metadata and frame counters. Values that are not measured are labelled so, never estimated.

## Logging
`AppLog` (`core/app_log.gd`): one line per event, `[time] LEVEL [category] message`, to stdout/stderr and Godot's log file (`%APPDATA%\Godot\app_userdata\<game>\logs\godot.log`; concurrent instances share that folder, so use `--log-file <path>` per instance when logs must be separate). Categories: `profile`, `online`, `eos`, `enet`, `session`, `app`, `audio`, `settings`, `voice` (channel state, microphone start/stop/device/problems, notice choice, mute changes; never audio). Logged: SDK init/shutdown, sign-in result and PUID, lobby create/join/leave/close, code collisions, P2P host/client start, handshake rejections with reason, join/leave, state transitions, match start/load/active, timeouts, failures. Never logged: credentials, tokens, chat text, voice.

## Multiple local instances (Task 24)
- Identity/settings isolation: `-- --profile=<name>` → `user://dev_profiles/<name>/` (settings + EOS cache with the device credential); `-- --profile=auto` picks dev1..dev8. Players never need this.
- Accidental reuse protection: heartbeat lock per profile (architecture.md); a second instance on a locked profile stays offline with an explanation. The host also rejects a second connection with an identity already in the session.
- Launcher: `powershell -ExecutionPolicy Bypass -File tools\launch_instances.ps1 -Count 2 -Godot "<Godot console exe>"` (or `-Exe build\windows\MFT.exe`), small tiled windows, profiles dev1..devN; `-Enet` for the dev-only provider; `-EngineArgs "--headless"` for windowless instances.
- Low-resource / headless clients: `--headless` instances run the full networking stack without rendering or audio; the e2e driver below is the scripted headless client. Rendering windows: `--resolution 960x540`.
- Separate public IP addresses are not required (EOS P2P identifies peers by PUID and relays when needed).
- **EOS identity limit (verified):** the Device ID credential lives in Windows Credential Manager per Windows user, so every instance under one Windows account has the same PUID (dev1 and dev2 both signed in as the same user). Profiles still isolate settings and locks, and fully separate identities for the local ENet path. For two EOS identities on one PC, start the second instance under another Windows account: `runas /user:<OtherAccount> "<path>\build\windows\MFT.exe"` (the account needs a password; its settings live under that account's %APPDATA%). The host also refuses a second connection that uses an identity already in the session.
- Local instances do not replace real multi-device or multi-person tests.

## Automated tests (all headless; wrap in `timeout`)
| Test | Command | Checks |
| --- | --- | --- |
| EOSG loads | `godot --headless --path . -s res://tests/eosg_smoke_test.gd` | IEOS + EOSG classes |
| Core config | `godot --headless --path . -s res://tests/core_config_test.gd` | product config, credential validation, name/chat sanitizing |
| Unit (Batch 02) | `godot --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none [--only=<name>]` | packet sizes, encoders, stamina, surfaces, noise, state round trips (grows per task) |
| Compile all | `godot --headless --path . res://tests/probes/compile_probe.tscn` | every script/scene/resource under core, net, audio, ui, game, world loads |
| Player course | `godot --headless --fixed-fps 60 --path . res://tests/probes/player_probe.tscn -- --profile=dev7 --provider=none` | movement, stamina, jump, crouch, stairs, slopes (player.md) |
| Profiles | `res://tests/probes/profile_probe.tscn -- --profile=auto` ×3 | dev1/dev2/dev3; default lock |
| Online | `res://tests/probes/online_probe.tscn -- --profile=dev1` | READY + PUID, or clear failure (exit 2) |
| Settings | `res://tests/probes/settings_probe.tscn -- --profile=dev6 --set` then `--check` | volume/mute/name persistence |
| Sessions | `bash tests/e2e/run_pair.sh <godot> <dir> <roles> [--provider=enet] [--e2e-with-app] [--e2e-private]` | see sessions.md; roles `client`, `client_badproto`, `host_leave:client_hostleft`, `host_crash:client_hostleft`, `host_play:client_play` (gameplay sync, player.md), `host_objects:client_objects` (interactions.md), `host_voice:client_voice` (communication.md "Voice", synthetic microphone over the local transport), `host_admin:client_admin` (administration.md: mute, restart, return to lobby, kick/exclusion, end session) |
| Groups | `bash tests/e2e/run_group.sh <godot> <dir> <host_role> <client_role>[,<client_role>...] [args]` | host dev1 + clients dev2, dev3, …; `host_vote client_vote,client_target` = three-player vote kick (administration.md) |
| Single-instance | `res://tests/e2e/session_e2e.tscn -- --profile=dev3 --e2e-role=client_cancel|client_badcode` | cancel joining without late failures; code validation |
| Screenshot | `godot --path . res://tests/probes/screenshot_probe.tscn -- --shot=<png> [--shot-host] [--shot-match [--shot-hud] [--shot-pos=x,y,z --shot-yaw=deg --shot-pitch=deg] [--shot-use=id;id] [--shot-hold] [--shot-flashlight] [--shot-tp] [--shot-read] [--shot-nohud] [--shot-stats] [--shot-escape] [--shot-players] [--shot-other=x,y,z,yaw]] [--shot-diag]` (`--shot-stats` prints mean/median/99th-percentile/max luminance and the share of visible pixels, for lighting checks; `--shot-other` places a remote-mode player with its flashlight on, for glare checks) | visual check (not headless); match options described in the probe header |
| Input gating | `godot --path . res://tests/probes/input_gate_probe.tscn -- --profile=dev7 --provider=enet` | menus/text fields/sign panel block movement, cursor release (windowed, controls.md) |
| Test map | `godot --headless --fixed-fps 60 --path . res://tests/probes/map_probe.tscn -- --profile=dev7 --provider=none` | spawns, entity ids, signs, emitter, movement course, out-of-bounds pier ("Test map" below) |
| EOS lobbies | `res://tests/probes/eos_lobby_probe.tscn -- --profile=dev1` | real EOS, one identity: public/private lobbies, search, code lookup, leave |
| EOS P2P | `res://tests/probes/eos_p2p_probe.tscn -- --profile=dev1` | real EOS, one identity: relay setting, unreachable host (no EOS event in 30 s), cleanup after a failed attempt (retry and re-host on the same socket), two private lobbies in a row |
| Offline guard | `res://tests/e2e/session_e2e.tscn -- --profile=dev5 --e2e-role=offline_guard --provider=none` | no lobby action starts without a signed-in provider |
| Clean-PC DLLs | `python tools/check_dll_dependencies.py build/windows` | every import is in the folder or part of clean Windows (run by the export script) |
| Voice solo | `res://tests/probes/voice_solo_probe.tscn -- --profile=dev1 [--provider=enet]` | real EOS (or local) voice channel through Session, frames accepted, release on leave (communication.md) |
| Acoustics | `godot --headless --fixed-fps 60 --path . res://tests/probes/acoustics_probe.tscn -- --profile=dev7 --provider=none` | walls, doors, openings, bend, around, materials, one-shots, emitter, smooth door, cost (audio.md "Acoustics") |
| Lobby browser | `res://tests/probes/browser_probe.tscn -- --profile=dev1` | real EOS: auto search, auto refresh finds a new lobby, ~5 s cadence, no overlap, late-join disabled, automatic searches again after a failed join |
| Everything | `bash tests/run_regression.sh <godot> <work_dir> [enet|eos]` | runs the headless rows above incl. Batch 02 unit/course/map/gameplay pairs (session pairs need two identities, so use `enet` on one PC) |

`<godot>` for PG: see CLAUDE.md §9. Test runs write to `user://dev_profiles/dev*`; delete that folder to reset test identities.

## Test map (`world/test_map/`)
Generated by `tools/build_test_map.gd` (`godot --headless --path . -s res://tools/build_test_map.gd -- --provider=none`): `test_map.tscn` (root `MatchWorld`), one scene per area under `areas/`, shared materials under `materials/`. Change the map in the generator (regenerating overwrites editor changes). Project setting `game/match_scene` selects the match map. Area scenes are instanced at the origin and use world coordinates; each area is one generator function (`_arena`, `_interaction_area`, …), so a future map can drop or reuse areas. Laptop-friendly: primitive boxes only, 6 shadowed lights (sun, door lamp, 2 hall lamps, spotlight, entrance daylight) plus flashlights, 2 interior zones (reflection probes updated once, reflections off), one looping emitter.

| Area (where) | Contents |
| --- | --- |
| Ground | 100 × 100 m concrete slab, top y = 0, x/z −50..50 |
| Arena (centre, 28 × 28 m) | 8 spawn points (ring r = 5 m facing the centre), beach ball at the centre, 6 × 6 m metal plate (−8, 8), low walls with a 4 m opening per side, start sign (4, −10.5) with controls and the area overview |
| Interaction (north, z ≈ −24) | wall with a door, lamp above it + switch, wall-mounted sign |
| Lighting (west, x −36..−16) | roofed hall (`InteriorZone`, black ambient): north and south ceiling lamps (on) with a switch each beside the entrance, spotlight (off) + switch aimed past a pillar (shadow test), dark room without a lamp behind a door (`InteriorZone`, flashlight test), sign inside the entrance, `EntranceDaylight` (`OpeningLight`) outside the entrance door. All lamps off with doors closed = completely dark; opening the entrance door lets daylight in |
| Movement (east, x 16..30) | jump blocks 0.3 / 0.6 / 1.0 / 1.5 m (z −6), stairs 8 × 0.25 m (0.4 m treads) to a 2 m metal platform with a 25° slope down (z −10.5), 55° slope against a 2 m block (z −15.5), crouch tunnel 1.3 m clearance (x 20..28, z 5..7), sign at the entrance |
| Out of bounds (east edge) | 8 × 3 m metal pier past the ground edge (x 50..58, z 0) ending in striped markers; walking off falls below `playable_bounds` (y −12) → host recovery to a spawn; sign at (46, 2.5) |
| Sound (south, z 18..34) | emitter room (x −12..−4) with `SoundEmitter` `TestEmitter` (`emitter_hum`, Ambience) behind a north door and a connecting door to the quiet room (x −4..4, north door facing the arena); L-shaped 2 m corridor (door at (9, 18), corner (9, 33), door at (−6, 33)); open-top; sign at (3, 17) |
| Comms (Batch 03) | Intercom rooms A (x 14..20) and B (x 22..28), z 20..26, each with a north door and a wall intercom (`intercom_demo`); radios `RadioSouth` (−14, 0, 40) and `RadioNorth` (8, 0, −20) on `radio_demo`; recording block: Studio (x −24..−16) with the `RecorderStation`, Neighbour room (x −32..−24), z 22..30, north and connecting doors; acoustic zones and portals for all rooms |

Map probe: `godot --headless --fixed-fps 60 --path . res://tests/probes/map_probe.tscn -- --profile=dev7 --provider=none` loads the map with a scripted character: 8 spawns on open ground, 21 entities with unique ids (Batch 03: + 4 voice devices, 4 comms doors), 6 signs reachable by the interaction ray with all placeholders resolved, emitter playing on Ambience, 0.3 m step-up, 0.6 m block stops walking and is jumpable, stairs to the platform, down and up the 25° slope, 55° slope not climbable, stair descent walking and sprinting with ground contact (0 airborne frames, 0 landings), a 2 m drop still falls and lands, tunnel blocks standing and passes crouched, third-person camera never behind geometry (65 views each: yaw ±90° in 15° steps × pitch −60..60°) with the right and left shoulder against a wall, in an interior and an exterior corner, back and right shoulder to a closed door, crouched under the tunnel roof; full camera distance in the open and return to first person; crosshair targeting (playtest R01; first and third person: the crosshair aimed at the visible centre of the ball, the plaza and hall switches, a door, a sign, an intercom, a radio and the recording station selects it and the host accepts the point; aiming 0.2 m above the object or standing 0.6 m beyond reach does not; a synthetic target seen past a thin wall from a side view but hidden from the eye is not selected, and is selected once the wall is gone); walking off the pier leaves the bounds (~2.1 s); voice devices each paired, recording station present. Batch 02: 57/57 PASS; Batch 03 Tasks 19–24: all PASS.

## Batch 02 results
Final pass (Task 31, commit after Tasks 27–30): `bash tests/run_regression.sh <godot> <dir> enet` 18/18 PASS (EOSG smoke, core config, compile 79 files, unit 11, player course 31, test map 14, settings persistence, Batch 01 session pairs with/without UI, private, bad protocol, host leave, host crash, cancel join, offline guard, bad code; Batch 02 gameplay pair with UI and objects pair). Real EOS, one identity (dev1): sign-in + PUID, lobby probe, lobby browser, and a solo EOS host match through `input_gate_probe` (17/17): PASS. Two EOS identities need a second Windows account or PC (see "Multiple local instances"): HUMAN TEST REQUIRED, docs/batch02/PLAYTEST.md part B.

## Batch 01 results
Local ENet: full session (with and without UI), private flag, protocol mismatch, invalid/unknown code, cancel joining, graceful host leave ("The host closed the session."), host process kill ("Connection to the host was lost."), chat burst limiting: PASS (`run_regression.sh` 12/12 after a harness fix). Real EOS (one identity): sign-in, persistent PUID, lobby probe, invalid code, exported build sign-in: PASS. Two-identity EOS sessions: HUMAN TEST REQUIRED.

## Resolved issues
- "ObjectDB instances leaked at exit": the menu music stream was still playing at shutdown. `Audio.stop_all()` now runs in `App.quit_app()` and `Audio._exit_tree()`, and music is skipped under `--headless` (the dummy driver never releases a playing stream). Windowed and headless exits of the exported build are clean.
- The harness killed a host and immediately reused its profile; the lock correctly refused it. `run_pair.sh` now waits 7 s after a killed instance.

## Getting logs from a player's PC
1. Close MFT. Press Win+R, type `%APPDATA%\Godot\app_userdata\MFT\logs` and press Enter.
2. Send the newest `godot*.log` file (by date). It contains no credentials or chat text.
3. Useful lines: `[online]` (provider and its failure reason), `[eos]` (init, sign-in), `Can't open dynamic library … Error 126` (a DLL or its dependency is missing), `[session]` (state changes, failures).
F3 now also shows `EOS library: loaded / NOT LOADED`.

## Simulating a missing EOS library
Copy `build/windows` to a scratch folder, delete `EOSSDK-Win64-Shipping.dll`, run `MFT.exe --headless -- --profile=dev8 --smoke-exit=4`: the log must show Error 126 for libeosg followed by the `[online]` message naming the missing file (Batch 01: PASS). Missing System32 runtime DLLs cannot be simulated on a PC that has them installed; the dependency checker and the module-path check (Process Explorer or `(Get-Process MFT).Modules`) cover that.
