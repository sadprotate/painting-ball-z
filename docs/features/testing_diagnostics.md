# Testing and diagnostics

## Diagnostics overlay (Task 23)
`ui/diagnostics_overlay.gd` (`DiagnosticsOverlay`, CanvasLayer 20 in `App`), toggled by action `toggle_diagnostics` (F3) on every screen. Refreshes 4×/s: build info, FPS, provider + status, profile, session state (+host), connection status, lobby code, players/capacity, local player ID (provider identity), local name, local peer ID, host name + ID, ping (host: per-player RTT; client: own RTT as measured by the host), packet loss "not measured". Values that are not measured are labelled so, never estimated.

## Logging
`AppLog` (`core/app_log.gd`): one line per event, `[time] LEVEL [category] message`, to stdout/stderr and Godot's log file (`%APPDATA%\Godot\app_userdata\<game>\logs\godot.log`; concurrent instances share that folder, so use `--log-file <path>` per instance when logs must be separate). Categories: `profile`, `online`, `eos`, `enet`, `session`, `app`, `audio`, `settings`. Logged: SDK init/shutdown, sign-in result and PUID, lobby create/join/leave/close, code collisions, P2P host/client start, handshake rejections with reason, join/leave, state transitions, match start/load/active, timeouts, failures. Never logged: credentials, tokens, chat text, voice.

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
| Sessions | `bash tests/e2e/run_pair.sh <godot> <dir> <roles> [--provider=enet] [--e2e-with-app] [--e2e-private]` | see sessions.md; roles `client`, `client_badproto`, `host_leave:client_hostleft`, `host_crash:client_hostleft`, `host_play:client_play` (gameplay sync, player.md), `host_objects:client_objects` (interactions.md) |
| Single-instance | `res://tests/e2e/session_e2e.tscn -- --profile=dev3 --e2e-role=client_cancel|client_badcode` | cancel joining without late failures; code validation |
| Screenshot | `godot --path . res://tests/probes/screenshot_probe.tscn -- --shot=<png> [--shot-host] [--shot-match [--shot-hud] [--shot-pos=x,y,z --shot-yaw=deg --shot-pitch=deg] [--shot-use=id;id] [--shot-hold] [--shot-flashlight] [--shot-tp]] [--shot-diag]` | visual check (not headless); match options described in the probe header |
| Input gating | `godot --path . res://tests/probes/input_gate_probe.tscn -- --profile=dev7 --provider=enet` | menus/text fields block movement, cursor release (windowed, controls.md) |
| EOS lobbies | `res://tests/probes/eos_lobby_probe.tscn -- --profile=dev1` | real EOS, one identity: public/private lobbies, search, code lookup, leave |
| Offline guard | `res://tests/e2e/session_e2e.tscn -- --profile=dev5 --e2e-role=offline_guard --provider=none` | no lobby action starts without a signed-in provider |
| Clean-PC DLLs | `python tools/check_dll_dependencies.py build/windows` | every import is in the folder or part of clean Windows (run by the export script) |
| Lobby browser | `res://tests/probes/browser_probe.tscn -- --profile=dev1` | real EOS: auto search, auto refresh finds a new lobby, ~5 s cadence, no overlap, late-join disabled |
| Everything | `bash tests/run_regression.sh <godot> <work_dir> [enet|eos]` | runs the rows above (session pairs need two identities, so use `enet` on one PC) |

`<godot>` for PG: see CLAUDE.md §9. Test runs write to `user://dev_profiles/dev*`; delete that folder to reset test identities.

## Test map (`world/test_map/`)
Generated by `tools/build_test_map.gd` (`godot --headless --path . -s res://tools/build_test_map.gd -- --provider=none`): `test_map.tscn` (root `MatchWorld`), one scene per area under `areas/`, shared materials under `materials/`. Change the map in the generator (regenerating overwrites editor changes). Project setting `game/match_scene` selects the match map. Current state: environment (sky, sun with shadows), one 100 × 100 m concrete ground, 28 × 28 m arena (metal plate, low walls with an opening per side, beach ball at the centre), 8 spawn points; north interaction plaza (wall with door, lamp + switch); west lighting building (ceiling lamp + switch, spotlight + switch, shadow pillar, dark room behind a door, interior ambient probes). Area scenes are instanced at the origin and use world coordinates.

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
