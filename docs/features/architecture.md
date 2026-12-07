# Architecture and product configuration

## Module layout

| Folder | Responsibility | Provider-specific? |
| --- | --- | --- |
| `core/` | Product configuration (`Product`), logging (`AppLog`), text validation (`TextRules`), instance profiles (`Profile`), settings registry (`Settings`, `SettingsSchema`), video/graphics application (`VideoSettings`, `GraphicsSettings`), input actions and devices (`InputActions`, `InputDevices`) | No |
| `net/` | Online services contract (`NetworkProvider`), async helper, session/lobby/match logic | No |
| `net/eos/` | EOS implementation of `NetworkProvider`, credential loading (`EOSConfig`) | **Yes — only place that calls EOSG** |
| `net/state/`, `net/recovery/` | Batch 04: state registry and snapshot transfer (`StateSync`), recovery state machine, session recovery, host selection, rejoin record (recovery.md) | No |
| `addons/epic-online-services-godot/` | Third-party EOSG GDExtension (patched, see networking.md) | Yes |
| `audio/` | Audio manager (`Audio`), sound library resource, voice (`audio/voice/`), acoustics (`audio/acoustics/`) | No |
| `assets/audio/` | Shared generated placeholder sounds: `ui/`, `music/`, `player/`, `interactions/` (door, switch, flashlight, impacts), `environment/` (`emitter_hum_loop`, the `SoundEmitter` default). Demo-only: `interactions/ball_*` | No |
| `ui/` | Theme, screens, dialogs, overlays (no networking calls except through `Session`/`Online`) | No |
| `game/` | Reusable gameplay systems: player character, rig, camera, stamina, interaction, networked objects, surfaces, gameplay noise (Batch 02) | No |
| `world/` | Map content only: `world/test_map/` is the removable demonstration map with its demo-only objects (architecture.md "Maps and demonstration content"). Removing a map never removes `game/` systems | No |
| `tests/` | Automated checks: `unit/`, `probes/`, `e2e/` (ENet pairs and groups), `run_regression.sh`, `perf_run.ps1`, `core_config_test.gd` (testing_diagnostics.md). Not exported | No |
| `tools/` | Developer scripts, not exported: `export_windows.ps1` (export + package), `check_dll_dependencies.py`, `launch_instances.ps1` (several local instances), `import_eos_credentials.py`, `generate_audio.py` + `build_audio_library.gd` (placeholder sounds), `build_test_map.gd` (demo map generator) | No |
| `config/` | `eos_credentials.example.cfg` (in Git); the real `eos_credentials.cfg` is gitignored and packed only into exports (networking.md) | — |
| `docs/` | `features/`: permanent template documentation (start with template_guide.md); `batchNN/`: historical batch records (brief, status, playtests, bug register). CLAUDE.md is the permanent development instruction file | — |

Autoload order (project.godot `[autoload]`): `EOSGRuntime` (EOSG runtime, ticks the SDK) → `Profile` → `Settings` → `InputDevices` (Batch 05: applies saved bindings, controllers) → `Online` → `StateSync` (Batch 04, before `Session`, which registers its state section and listens to it) → `Session` (child node `Recovery` = `SessionRecovery`) → `WorldSync` → `Groups` (v1.1.0: parties, teams, skin colours; groups.md) → `GameNoise` → `Audio` → `Acoustics` → `Voice` → `Admin`.

Identity rules: the authenticated provider ID (EOS Product User ID) is the stable player identity; display names (`Settings`), transient multiplayer peer IDs and host authority are separate fields and never used as identity. Session state is kept in plain dictionaries keyed by stable ID; Batch 04 serializes it through the state registry for late join, reconnection and host migration (recovery.md). Recovery configuration: `[online]` keys `reservation_sec`, `reconnect_enabled`, `recovery_timeout_sec`, `reconnect_attempt_timeout_sec`, `late_join_sync_timeout_sec`, `migration_rejoin_sec`, `freeze_timeout_sec`, `host_transfer_reply_sec`, `handover_timeout_sec`, `sign_in_attempts`.

## Responsibilities and dependency rules (Batch 06 Task 41)

| Responsibility | Owner (path) |
| --- | --- |
| Application lifecycle, screens, input gating queries, world loading | `App` (`ui/app.gd`; `App.instance`) |
| Session and lobby lifecycle, roster, admission, chat, host match controls | `Session` (`net/session.gd`) |
| Online provider and transport | `Online` (`net/online.gd`) → `EOSProvider` (`net/eos/`) or the development `LocalENetProvider` (`net/local/`) |
| Recovery (late join, reconnection, transfer, migration) | `SessionRecovery` (`net/recovery/`), `StateSync`/`StateRegistry` (`net/state/`) |
| World synchronization, interaction requests, prop ownership | `WorldSync` (`net/world_sync.gd`), `NetProp` (`game/objects/net_prop.gd`) |
| Character controller, camera, stamina, rig | `game/player/` |
| Interaction infrastructure, doors, switches, lights, signs, voice devices, recorder | `game/interaction/`, `game/objects/`, `game/lighting/` |
| Voice communication | `Voice` (`audio/voice/`), transports in `net/eos/eos_voice_transport.gd` and `net/local/peer_voice_transport.gd` |
| Audio buses, sound library, propagation | `Audio` (`audio/audio_manager.gd`), `Acoustics` (`audio/acoustics/`) |
| Parties, teams, player skin colours (v1.1.0) | `Groups` (`net/groups/`), `SkinPalette` (`game/appearance/`); Session asks `Groups` for ready/start checks and chat channels |
| Administration (management panel rules, votes) | `Admin` (`net/admin/`); host match controls live in `Session` |
| Settings, input actions, devices, video/graphics | `Settings`, `InputActions`, `InputDevices`, `VideoSettings`, `GraphicsSettings` (`core/`) |
| UI components and theme | `ui/` (`UIKit`, `ModalDialog`, screens, settings pages) |
| Developer configuration | `project.godot` through `Product` (`core/product.gd`), `config/` for EOS credentials |
| Demonstration content | `world/test_map/` (map, areas, materials, demo-only objects) |

Rules (kept by Batch 06 refactoring, Task 39): UI reaches networking only through `Session`, `Online`, `Admin` and `Voice`; `core/`, `net/`, `audio/` and `game/` never build UI, and only ask `App.instance` whether gameplay or voice keys are allowed (always null-checked, so headless tests run without the app); provider-specific calls stay in `net/eos/` (EOSG) and `net/local/`; reusable code never references the test map: maps plug in through `MatchWorld` and `game/match_scene` (Task 44). Host match controls stay in `Session` although they are administration: moving their RPCs would change RPC paths (network protocol) and the validated recovery integration.

## Maps and demonstration content (Batch 06 Tasks 43–44)

**Active map:** project setting `game/match_scene` (Project Settings > Game; `Session.world_scene()`), loaded by `App` at match start. There is no built-in fallback: a missing or broken scene ends the start for everyone within a second with "The match scene could not be loaded." (log names the path and the setting).

**Map integration points** (everything a replacement map needs; nothing else in the template refers to a map):
- Root node extends `MatchWorld` (`game/match_world.gd`): registers with `WorldSync`, spawns/removes one `PlayerCharacter` per roster entry, answers bounds and recovery-spawn queries. Exports: `player_scene`, `player_config` (null = `game/player_config`), `playable_bounds` (out-of-bounds recovery box), `spawn_clearance`.
- Spawn points: `Marker3D` children of a node named `SpawnPoints`, in order (eight for eight players; fewer are reused in turn; none = map origin with a warning).
- Floors and walls: `StaticBody3D` on the world physics layer; optional meta `surface` (`concrete`, `metal`: footsteps, `game/surfaces/`) and `acoustic_material` (audio.md "Configuring a map"). Rooms and openings for sound: `AcousticZone` / `AcousticPortal` nodes (optional; without them only walls block).
- Networked objects: nodes in group `net_entity` with `get_state()`/`apply_state()` (doors, switches, lights, `NetProp` physics props, voice devices, recorder, or a new class; interactions.md "Entities"). `MatchWorld._ready` registers them (`WorldSync.register_entities`); their state then follows late join, reconnection and host migration automatically (players and entities state sections).
- Lighting and graphics: a `WorldEnvironment` (its Environment receives the AO/bloom/brightness settings); optional `InteriorZone` (dark interiors) and `OpeningLight`.
- Session lifecycle: the map is created at LOADING and freed when the match ends, restarts or the player leaves; it must not keep state elsewhere (autoloads hold the session).

**Demonstration content (removable; the original stays in MFT):** `world/test_map/` (map scene, generated areas, materials, and the demo-only beach ball scene and shader in `world/test_map/objects/`), `tools/build_test_map.gd` (generator of that folder) and the demo-only sounds `ball_*` (remove their lines from `tools/generate_audio.py` and `tools/build_audio_library.gd`, their entries from `audio/audio_library.tres`, then the WAVs). `emitter_hum` (test map sound station) is also the `SoundEmitter` default id; keep it unless no emitter uses it. Everything else (`core/`, `net/`, `audio/`, `game/`, `ui/`, `assets/audio/` UI, music, player and door/switch/impact sounds) is reusable template infrastructure.

**Tests that need the demonstration map** (they check its objects; a game replaces or deletes them with the map): `tests/probes/map_probe`, `acoustics_probe`, the four sign checks of `input_gate_probe` (arena sign; without it Escape opens the menu, so the two Player Management checks after them fail as well), unit `test_prop_snapshot_codec` and `test_world_snapshot`, and the e2e roles that use the beach ball, doors or voice devices: `objects`, `voice`, `admin`, `authz`, `group`/`full`, `cycles`, `recovery`, `migration`, `adverse`. Map-agnostic: the other unit tests, `player_probe`, `settings_probe`, the rest of `input_gate_probe`, and the e2e session pairs and `play` roles.

**Replacing the test map:** create a scene whose root extends `MatchWorld` with the integration points above, point `game/match_scene` at it, then optionally delete the demonstration content listed above.

**Template reuse validation (Batch 06 Tasks 52–56):** checked in a disposable copy made with `git archive` (no credentials, no caches), renamed through project settings only, with its own `product/app_id` and data folder. Its test map was replaced by a 40 m floor + `WorldEnvironment` + light + eight spawn points (root `MatchWorld`), and the demonstration content above was deleted. Startup, menus, settings, input gating, the player controller, ENet sessions and match loading still worked, in the editor and in the exported copy. No product code depended on the test map. Remaining manual steps when renaming, all optional: `dotnet/project/assembly_name` (a Mono-editor entry; MFT has no C#), the theme file name `ui/theme/mft_theme.tres` (any path in `gui/theme/custom`), the project's own docs. Deleting `config/eos_credentials.cfg` is required after a plain folder copy (networking.md). Details: docs/archive/mft-1.1.0/batch06/STATUS.md Tasks 52–56.

## Gameplay architecture (Batch 02 Task 03)

Reviewed Batch 01 and kept unchanged: EOS init/auth/identity (`Online`, `EOSProvider`), lobbies/browser/codes, `Session` lifecycle, chat, handshake/compatibility, diagnostics, cleanup, export/runtime DLL handling. Extended instead of rewritten:
- `Session` keeps the roster (stable `user_id`, `order`, assigned `spawn`), match lifecycle and peer-to-identity mapping. Gameplay replication is a separate provider-independent autoload, `WorldSync` (`net/world_sync.gd`), on the same SceneMultiplayer peer and with the same rules: host = peer 1, clients send `any_peer` requests only to the host, the host maps the sender's peer ID to a roster identity (a client can never name another player), `server_relay = false` so the host relays explicitly. Provider code stays in `net/eos/`.
- The match scene path moves from a Session constant to project setting `game/match_scene`; any map whose root uses `MatchWorld` (`game/match_world.gd`) gets spawning, bounds and networked objects.
- The Batch 01 "look" RPCs and placeholder room are replaced by full player state sync and the test map.

Decisions:
1. **Movement: owner-simulated, host-validated.** Each peer simulates its own `CharacterBody3D` (no round trip per input) and sends a compact state (position, velocity, yaw/pitch, movement flags, stamina, event counters) at `game/player_send_rate` Hz, unreliable with sequence numbers. The host validates (sanity of values, speed against its own stamina model, out-of-bounds) and corrects with a sequenced teleport; it relays accepted states to the other clients in one batched packet. Remote characters are interpolated about 100 ms behind using the owner's timestamps (clock offset estimated from the lowest observed delay), with short extrapolation. Chosen over full server-side simulation with client reconciliation: far simpler, responsive under EOS relay latency, and adequate for a cooperative template; the host still owns every shared-world decision.
2. **Shared world: host-authoritative.** Doors, switches, lights, held objects and physics props change only on the host after validating distance, line of sight (host raycast) and ownership; the host broadcasts reliable state changes. Physics props are simulated only on the host; clients show frozen kinematic copies interpolated from unreliable snapshots. Simultaneous requests are resolved in host arrival order.
3. **Stable identity everywhere.** Players by `user_id`; world objects by `net_id` (explicit, or the node path relative to the map root, identical on every peer). Compact packets use roster `order` and sorted object indices, never node references. Every entity exposes `get_state()`/`apply_state()` dictionaries; `WorldSync.capture_snapshot()` / `restore_snapshot()` combine them with player states (sessions.md "World snapshot") for Batch 04 late join, reconnection and migration (not implemented now).
4. **Packet budget.** EOSG's `EOSGMultiplayerPeer` rejects any packet above the EOS limit (1170 bytes, verified from the library's error strings "Packet size exceeds limits"); it does not fragment. All gameplay packets are compact binary (`PackedByteArray`), well below 1 KB for eight players. The Batch 01 roster broadcast was 1.9 KB for eight players as dictionaries and is now an array format (0.84 KB), see sessions.md. Measured upload (Batch 06 Tasks 26–27, ENet): host 11–13 kB/s with 4 players, 50 kB/s with 8. Future option, not applied (Task 38): leave each recipient's own state out of the relay packet (about 10 % of the host's upload with 8 players) at the cost of one packet per recipient.
5. **One trigger per sound.** Each sound has exactly one source per peer: local actions play locally and are relayed to others only; host-confirmed world changes play when the state change arrives; footsteps are derived locally on every peer from each character's (interpolated) movement, so no footstep messages exist. Gameplay noise events are generated on the host only (`GameNoise`), independent of audio volume.

Limitations: movement validation is a plausibility check (speed/teleport budget), not anti-cheat; a modified client can still move within those limits. Host authority is fixed for the session until Batch 04 (migration).

## Product configuration (Task 05)

Single source: **project.godot**, editable in the editor under Project > Project Settings (toggle "Advanced Settings"). Read only through `core/product.gd` (`Product`).

| Setting | Meaning |
| --- | --- |
| `application/config/name` | Display name only: window title, main menu, exit dialog, player messages, EOS product name, export product name, exe and package file names. Changing it changes nothing players depend on (Batch 06 Task 48) |
| `product/app_id` | Internal application ID (`Product.app_id()`): EOS lobby bucket (public browser), join handshake `game` check, snapshot envelopes, provider lobby-ID prefix. Builds with different IDs never see or join each other. MFT: `MFT` |
| `application/config/use_custom_user_dir` + `custom_user_dir_name` | Local data namespace (`user://` = `%APPDATA%\<custom_user_dir_name>`): settings, EOS device identity cache (PUID), rejoin record, logs. Fixed, so a rename keeps settings and identity. MFT keeps the folder of its earlier builds: `Godot/app_userdata/MFT` |
| `application/config/version` | Game version, semantic (major.minor.patch): menus, diagnostics, lobby metadata, export file/product version, package name. Independent of the protocol and of the template origin |
| `product/studio_name` | Developer/studio (export company name, menus) |
| `product/template_origin` | Template provenance (`Product.template_origin()`), e.g. `MFT 1.1.0` in a game created from MFT; empty in MFT itself. F3 and the startup log line only |
| `product/network_protocol_version` | Integer; peers must match exactly. Bump on incompatible network changes |
| `product/max_players` | Default/maximum lobby capacity, clamped to 1..8 (`Product.HARD_MAX_PLAYERS`) |
| `online/*` | Provider (`eos`), credentials path, timeouts, lobby code length, chat limits, Host Game defaults (`default_lobby_public`, `default_late_join`) |
| `product/logo`, `product/menu_background`, `product/menu_background_color`, `application/config/icon`, `gui/theme/custom` | Batch 05 identity: logo, menu background, icon, theme/fonts/colours (settings_ui.md "Identity and developer defaults") |

Export metadata: `tools/export_windows.ps1` copies `config/name`, `config/version` (as a four-part number) and `product/studio_name` into the Windows preset (`application/product_name`, `file_description`, `company_name`, `file_version`, `product_version`) in `export_presets.cfg` right before exporting, so the exe's file properties always match. An EditorExportPlugin using `_get_export_option_overrides` was tried first and removed: Godot 4.7.2 never calls it during command-line exports (verified with debug prints; the exe had empty product/company fields). When exporting from the editor UI instead, run the script once after changing these values.

**Renaming the game or changing its version:** edit `application/config/name` / `application/config/version` (and `product/studio_name`) in Project Settings. Nothing else: the window title, menus, messages, export metadata and the exe/ZIP names follow (`tools/export_windows.ps1`). Saved settings, the EOS device identity, lobby search and compatibility stay as they are, because they use `product/app_id` and the fixed data namespace. **A new game** sets its own `product/app_id`, `custom_user_dir_name` (e.g. `MyStudio/MyGame`), version, `product/template_origin` and EOS project (networking.md) once, when it is created.

**Versioning (Batch 06 Task 49):** semantic versions. Major = incompatible template changes, minor = backward-compatible functionality, patch = fixes. `product/network_protocol_version` is separate: bump it whenever network messages, RPCs or lobby attributes change incompatibly (a version change alone does not). Batch 06 validation build: 0.0.6, protocol 4 unchanged (no message, RPC or attribute format changed in Batch 06). **MFT 1.0.0** (owner-approved 2026-12-05, tag `v1.0.0`) is the first official stable template version: protocol 4 unchanged, because the version change alone does not require a bump (the join handshake compares only `product/app_id` and the protocol, so 0.0.6 and 1.0.0 builds stay compatible). **MFT 1.1.0** (2026-12-07, docs/archive/mft-1.1.0/v1.1.0/): parties, teams, player skin colours, team/party text chat, nameplates and expanded display settings; **protocol 5**, because new RPCs (groups state, team/party/colour requests, chat channels) and the chat request format changed. 1.0.x builds (protocol 4) and 1.1.0 builds refuse each other at the lobby browser (`Session.compatibility_problem`), at the join handshake and for snapshots. Next template versions after 1.1.0: **1.1.x** compatible bug corrections, **1.2.0** backward-compatible template improvements, **2.0.0** incompatible template changes (a minor version may still need a protocol bump, as 1.1.0 did; it stays backward-compatible for games and projects, not on the wire). The version concepts stay separate: the template version (MFT's `application/config/version`), a derived game's own version, `product/network_protocol_version`, the internal `product/app_id`, and the EOS project (`config/eos_credentials.cfg`). A game created from MFT keeps its own version (e.g. 0.0.1), protocol and EOS project, records its origin in `product/template_origin`, and never updates automatically when MFT changes.

## Template maintenance (MFT 1.0.0 onwards, permanent)
- MFT is an independent reusable development template and stays independent of the games created from it. The seven-batch roadmap is complete; later changes are versioned maintenance (above), not new batches.
- Every game has its own repository, game identity, version, application ID (`product/app_id`), local data namespace (`custom_user_dir_name`), EOS project configuration, roadmap and release schedule. A game may start from a specific stable MFT tag (e.g. `v1.1.0` or `v1.0.0`; template_guide.md "Quick start").
- Games never receive MFT updates automatically. A reusable correction or improvement made in MFT may be ported into a game by hand when appropriate (compare the game's `product/template_origin` with the MFT release notes).
- Game-specific functionality (mechanics, content, rules, art direction of a particular game) belongs in that game's repository, never in MFT.
- MFT keeps its demonstration environment (`world/test_map/`, demo-only sounds, the tests that use it). A derived project must still be able to remove the demonstration map and its demo-only assets without breaking the reusable infrastructure ("Maps and demonstration content"; validated in Batch 06 Tasks 52–56).

## Instance profiles (Task 24 groundwork)

`core/instance_profile.gd` (autoload `Profile`) chooses where settings and the EOS cache live:
- default (players): `user://settings.cfg`, `user://eos_cache/`
- `-- --profile=<name>`: `user://dev_profiles/<name>/`; `-- --profile=auto`: first free of dev1..dev8.

Lock: `<profile dir>/instance.lock` holds `pid unix_time`, rewritten every 2 s; a lock younger than 6 s blocks a second instance (`Profile.is_locked_elsewhere`, `Profile.startup_error`). PID liveness cannot be used: `OS.is_process_running` only knows processes Godot started itself (tested: three concurrent instances all took dev1).

## Local settings

`core/settings.gd` (autoload `Settings`): ConfigFile at `Profile.settings_path()`; Batch 05 registry of every player setting (definitions in `core/settings_schema.gd`, validation, automatic and explicit saving, file version and migration, reset, visibility: settings_ui.md "Settings architecture"). Also `[player] name` (generated `PlayerNNNN` on first launch; validated by `TextRules`: 2–16 chars; letters, digits, space, `_ . - '`), `[keybinds]` / `[controller_binds]` (controls.md), `[voice_players]` (communication.md). Settings are local only: never sent to other players, never part of session or world state, so they survive late joining, restarts, return to lobby, reconnection, host transfer and migration unchanged, and changing one never restarts or interrupts the session.

## Tests

- `timeout 40 <godot_console> --headless --path . -s res://tests/core_config_test.gd` — product config, credential validation, name/chat sanitizing. Expected `core_config_test: PASS`.
- Profile locks: start 2–3 `res://tests/probes/profile_probe.tscn -- --profile=auto` instances 1.5 s apart → dev1, dev2, dev3; two default instances → second reports `locked_elsewhere=true`.
- Gotcha: `-s` scripts run before autoloads exist (autoload names fail to compile there) and a script error inside `_init` leaves Godot running — always wrap test commands in `timeout`.

## History
- Batch 01 T04–T05: module layout, `Product`, `Profile`, `Settings`, `TextRules`.
- Batch 01 T25: export metadata moved from an editor plugin to `tools/export_windows.ps1` (plugin overrides are ignored by CLI exports).
- Batch 06 Tasks 47–49: `product/app_id`, fixed data namespace, `product/template_origin`, version 0.0.6. Closure (2026-12-05): version 1.0.0 (official template), template maintenance principles; no code change from the approved 0.0.6 build.

## Windows export (Batch 01 Task 25; Batch 02: version 0.0.2, protocol 2; Batch 03: version 0.0.3, protocol 3; Batch 04: 0.0.4, protocol 4; Batch 05: 0.0.5, protocol 4 unchanged; Batch 06: 0.0.6, protocol 4 unchanged; MFT 1.0.0: protocol 4 unchanged; MFT 1.1.0: protocol 5)
Prerequisites: Godot 4.7.2 **mono** export templates installed (Editor > Manage Export Templates; PG has them) and a filled `config/eos_credentials.cfg`.

`powershell -ExecutionPolicy Bypass -File tools\export_windows.ps1 -Godot "<Godot console exe>" [-Zip -ZipSuffix Batch06 [-Revision N]]`
1. Validates the five credential values (never printed); stops if any is missing. `-AllowMissingCredentials` makes an offline, UI-only test build.
2. Syncs product metadata into `export_presets.cfg` (preset "Windows Desktop").
3. Runs `--headless --export-release "Windows Desktop" build/windows/<Game>.exe`, `<Game>` = the game name without characters Windows forbids in file names (`-Output` to change).
4. Checks the output: `<Game>.exe`, `<Game>.pck` (contains `config/eos_credentials.cfg` through the preset's include filter), `EOSSDK-Win64-Shipping.dll`, `libeosg.windows.template_release.x86_64.dll`, `xaudio2_9redist.dll` and the three Visual C++ runtime DLLs. Godot copies GDExtension dependency DLLs automatically.
5. `-Zip` (Batch 06): refuses unexpected files in the build folder, packages it as `build/<Game>-v<version>[-<ZipSuffix>]-Windows[-r<Revision>].zip` with a top-level folder of the same name (never overwrites an existing package; a corrected build uses `-Revision 2`, 3, …, the naming in CLAUDE.md §7), re-reads every entry, checks the file list (no standalone credential/config/key file) and writes `<zip>.sha256`. An official stable release uses no suffix: `-Zip` alone gives `build/MFT-v1.0.0-Windows.zip` for MFT 1.0.0, exported from the exact tagged `main` commit.

Output `build/windows/` (gitignored): copy the **whole folder** to another PC and run `<Game>.exe` (`MFT.exe` for MFT). No Godot, .NET, EOS SDK install, credentials file or Epic account is needed there (Windows 10/11 x64; the renderer falls back from D3D12 to Vulkan/OpenGL when needed). The preset excludes `tests/`, `tools/`, `docs/`, `build/`, `Roadmap.png` and the example credentials. Each PC creates its own device identity on first launch in the data namespace (`%APPDATA%\Godot\app_userdata\MFT\` for MFT).

Smoke test of an exported build: `MFT.exe --resolution 640x360 -- --profile=dev7 --smoke-exit=3` starts normally and leaves through the regular exit path after 3 s.

Verified (Batch 01): export with temporary fake credentials → the exported exe initializes EOS from the bundled DLLs and reports `InvalidCredentials`, proving the cfg is packed and read; exe properties MFT / MFT / 0.0.1.0; windowed smoke exit is clean (no leak warnings). Headless runs used to warn about a leaked music stream (dummy audio driver); music is now skipped when headless. Launch on a second PC: HUMAN TEST REQUIRED.

**Clean-PC portability (Batch 01 playtest fix):** the export also bundles `vcruntime140.dll`, `vcruntime140_1.dll` and `msvcp140.dll` (needed by the EOS SDK; missing on clean Windows) and runs `python tools/check_dll_dependencies.py build/windows`, which must print "every dependency is available on clean Windows". Python 3 is therefore required for exporting. The build folder now has 8 files. Details: networking.md, "Runtime dependencies".
