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
- Separate public IP addresses are not required by MFT's design (EOS P2P identifies peers by PUID and relays when needed). Whether one PC's instances get distinct EOS identities depends on the device credential being stored in the per-profile cache folder: **unverified until EOS credentials exist**. If it is shared per Windows user, the fallback is running extra instances under another Windows account or adding the EOS Developer Authentication Tool for dev identities.
- Local instances do not replace real multi-device or multi-person tests.

## Automated tests (all headless; wrap in `timeout`)
| Test | Command | Checks |
| --- | --- | --- |
| EOSG loads | `godot --headless --path . -s res://tests/eosg_smoke_test.gd` | IEOS + EOSG classes |
| Core config | `godot --headless --path . -s res://tests/core_config_test.gd` | product config, credential validation, name/chat sanitizing |
| Compile all | `godot --headless --path . res://tests/probes/compile_probe.tscn` | every script/scene/resource under core, net, audio, ui, world loads |
| Profiles | `res://tests/probes/profile_probe.tscn -- --profile=auto` ×3 | dev1/dev2/dev3; default lock |
| Online | `res://tests/probes/online_probe.tscn -- --profile=dev1` | READY + PUID, or clear failure (exit 2) |
| Settings | `res://tests/probes/settings_probe.tscn -- --profile=dev6 --set` then `--check` | volume/mute/name persistence |
| Sessions | `bash tests/e2e/run_pair.sh <godot> <dir> <roles> [--provider=enet] [--e2e-with-app] [--e2e-private]` | see sessions.md; roles `client`, `client_badproto`, `host_leave:client_hostleft`, `host_crash:client_hostleft` |
| Single-instance | `res://tests/e2e/session_e2e.tscn -- --profile=dev3 --e2e-role=client_cancel|client_badcode` | cancel joining without late failures; code validation |
| Screenshot | `godot --path . res://tests/probes/screenshot_probe.tscn -- --shot=<png> [--shot-host] [--shot-diag]` | visual check (not headless) |

`<godot>` for PG: see CLAUDE.md §9. Test runs write to `user://dev_profiles/dev*`; delete that folder to reset test identities.

## Batch 01 results (local ENet unless stated)
Full session (with and without UI), protocol mismatch, invalid/unknown code, cancel joining, graceful host leave ("The host closed the session."), host process kill ("Connection to the host was lost."), chat burst limiting: PASS. EOS: init/platform creation and error paths PASS; real sign-in, lobbies and P2P BLOCKED (credentials empty).

## Known issues
- Intermittent "4 ObjectDB instances leaked at exit" warning seen once on a headless e2e client at quit; not reproduced with `--verbose`. Re-checked in the final regression pass.
