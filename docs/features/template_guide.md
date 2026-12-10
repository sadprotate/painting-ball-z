# Starting a game from MFT (developer guide)

## Painting Ball Z: creation steps (PBZ-00, 2026-12-07)
Painting Ball Z followed the quick start below. Status of each step in this repository:

| Step | Status |
| --- | --- |
| 1. Start from a stable release | Done: clone of tag `v1.1.0` (commit `52fa40c`), MFT remote replaced by `sadprotate/painting-ball-z`, history kept, MFT tags not copied |
| 2. Name the game | Done: `Painting Ball Z`, studio `Sad Dev` |
| 3. Version it | Done: `0.0.1`; protocol 5 kept (architecture.md policy) |
| 4. Identity and data folder | Done: `product/app_id=PBZ`, `Sad Dev/PBZ`, `product/template_origin=MFT 1.1.0`; also the new `product/executable_name=PBZ` (exe and package names) |
| 5. Own EOS project | **Owner exception:** the inherited MFT EOS configuration is kept temporarily (networking.md "Painting Ball Z EOS configuration"); the gitignored credentials file was copied from MFT's local configuration with owner authorization (2026-12-07) |
| 6. Restyle | Done: original anime arcade presentation, interface and audio (PBZ-124 to PBZ-150, presentation.md). Step 6's "keep menus bland" is MFT's own rule and does not apply to Painting Ball Z |
| 7. Replace the demonstration map | Graybox arena done (PBZ-176, `world/graybox/`, generation.md); generated arenas, a new one every round (PBZ-179, PBZ-088); the graybox arena is a test fixture left out of the export (PBZ-164) |
| 8. Remove demonstration content | Done (PBZ-010): the demonstration map is a test fixture in `tests/fixtures/test_map/`, recovery tests kept |
| 9. Configure the environment | Done: no late join (PBZ-008), no voice (PBZ-009), Team/FFA per lobby (PBZ-177) |
| 10–11. Keep infrastructure, register systems | Rule for every task (CLAUDE.md §4) |
| 12. Export and test | Offline export (`-AllowMissingCredentials`) and exported smoke test done; real-EOS sign-in and lobby probes pass; the Run 01 playtest build is exported with the credentials packed (PBZ-171 to PBZ-173, testing_diagnostics.md) |


The practical path from the MFT template to a new game. Read it first, then only the category docs it points to. Applies to **MFT 1.1.0** (Git tag `v1.1.0`): MFT 1.0.0 (tag `v1.0.0`, the first official stable template) plus parties, teams, player skin colours, team and party text chat, player nameplates and expanded display settings (docs/archive/mft-1.1.0/v1.1.0/). The reuse path was validated in Batch 06 Tasks 52–56 on a disposable copy (architecture.md "Template reuse validation"); v1.1.0 adds only configurable, removable systems on top of it.

## Quick start
1. **Start from a stable MFT release** in the game's own new repository: `git clone --branch v1.1.0 <MFT repository URL> <GameFolder>` (the exact 1.1.0 source; then `git remote set-url origin <game repository>` or start a fresh history), or `git archive --format=zip --output <file>.zip v1.1.0` for the files only. Neither contains `config/eos_credentials.cfg` (gitignored) or the `.godot/` cache; after a plain folder copy, delete both. A game never updates automatically when MFT changes ("MFT versions and maintenance").
2. **Name the game:** Project Settings (Advanced) → `application/config/name`, `product/studio_name`. The window title, menus, messages, F3, export metadata and the exe/ZIP names follow. No script edits.
3. **Version it:** `application/config/version` (semantic, e.g. `0.0.1`). Keep `product/network_protocol_version` and bump it whenever messages, RPCs or lobby attributes change incompatibly (architecture.md "Versioning").
4. **Give it its own identity and data folder:** `product/app_id` (e.g. `MYGAME`: lobby search, joining, snapshots), `application/config/custom_user_dir_name` (e.g. `MyStudio/MyGame`: settings, EOS device identity, logs), `product/template_origin` (e.g. `MFT 1.1.0`, diagnostics only).
5. **Connect its own EOS project:** networking.md "Configuring another game's EOS project": the game's own product, sandbox, deployment and game-client credentials, in `config/eos_credentials.cfg`. Never reuse MFT's (Painting Ball Z: owner exception, above).
6. **Restyle:** `gui/theme/custom` (theme: fonts, sizes, colours, panels), `product/logo`, `product/menu_background`, `product/menu_background_color`, `application/config/icon`. Keep menus bland and readable (CLAUDE.md §5 applies to MFT itself; a game sets its own art direction).
7. **Replace the demonstration map:** make a scene whose root extends `MatchWorld` (architecture.md "Map integration points"), set `game/match_scene` to it.
8. **Remove demonstration content:** `world/test_map/` (Painting Ball Z isolated it as the test fixture `tests/fixtures/test_map/` in PBZ-010), `tools/build_test_map.gd`, the `ball_*` sounds, and the tests that check the test map (architecture.md "Demonstration content" and "Tests that need the demonstration map").
9. **Configure the game environment:** capacity (`product/max_players`, at most 8: the validated limit), Host Game defaults (`online/default_lobby_public`, `online/default_late_join`), reservation and recovery timeouts (`online/*`), vote-kick rules (`administration/*`), chat/voice switches (`communication/*`), parties, teams, skin colours and nameplates (`parties/*`, `teams/*`, `appearance/*`, `nameplates/*`; recipes below), hidden settings (`settings_ui/hidden`). Full tables: settings_ui.md "Identity and developer defaults", groups.md "Configuration", player.md "Nameplates".
10. **Keep the reusable infrastructure** (below).
11. **Register gameplay systems** through the extension points (below). Put game code in new folders (e.g. `game/<feature>/`, `world/<map>/`), not inside the template's systems.
12. **Export and test:** compile and unit tests, the map-agnostic ENet pairs, then `tools/export_windows.ps1 -Godot <console exe> -Zip -ZipSuffix <tag>` (validates credentials without printing them, bundles the runtime, checks DLLs and the package) and a sign-in smoke test of the exe. Test commands: testing_diagnostics.md "Automated tests".

## What to keep
Everything outside the demonstration map (`tests/fixtures/test_map/` in Painting Ball Z): `core/` (configuration, settings, input, logging), `net/` (sessions, providers, recovery, state sync, administration), `audio/` (buses, library, voice, acoustics), `game/` (player, interaction, doors, switches, lights, props, voice devices, recorder, surfaces, noise), `ui/` (theme, screens, dialogs, overlays), `assets/audio/` (UI, music, player, door/switch/impact sounds), `addons/epic-online-services-godot/` (with its local patch, networking.md), `config/eos_credentials.example.cfg`, `default_bus_layout.tres`, `tools/` (export, DLL check, credentials import, audio generation), `tests/` (adapt the map-dependent ones). Remove `game/` systems only after checking that nothing references them (e.g. `RecorderStation` and `VoiceDevice` are map objects: unused ones can stay).

Rules that keep the template safe (do not weaken them): the host validates every client request and derives the player from the transport sender, never from message content; stable identities are provider IDs, never display names or peer IDs; RPC node paths are part of the network protocol (moving an `_rpc_*` method is a protocol change); only restricted game-client credentials may ship; lobby codes stay masked by default (`LobbyCodeField`); recordings stay local and temporary; no secrets or voice content in logs.

## Extending
| To add or change | How | Details |
| --- | --- | --- |
| Session configuration | project settings `product/max_players`, `online/*` (timeouts, defaults, chat limits); per lobby `Session.host_lobby({name, public, capacity, late_join})` | sessions.md, settings_ui.md "Identity and developer defaults" |
| Character controller | movement values in a `PlayerConfig` resource (`game/player_config`, or `MatchWorld.player_config` per map); camera in `CameraConfig`; a new model: scene extending `CharacterRig`, assigned to `PlayerConfig.rig_scene` | player.md "Movement", "Character rig and animation" |
| Networked object | node in groups `net_entity` (+ `interactable` for E), `net_id`, `get_state()`/`apply_state()`, host changes sent with `WorldSync.broadcast_entity`; physics props extend `NetProp` | interactions.md "Entities", example below |
| World state outside objects | `StateSync.registry.register(key, version, capture, restore, {scope, depends_on, validate, on_authority})` | recovery.md "State registry and snapshots", example below |
| Late joining, reconnection, host migration | automatic for players, `net_entity` objects and registered sections; host-only processes (timers, AI later) restart in `on_authority(as_host)`; switches `online/default_late_join`, `online/reconnect_enabled`, `online/reservation_sec` | recovery.md |
| Gameplay settings | `Settings.define({id = "gameplay/x", category, group, label, default, ...})` from a game autoload after `Settings`; hide with `Settings.set_hidden` or `settings_ui/hidden` | settings_ui.md "Extending" |
| Audio categories and sounds | `AudioManager.define_volume(Settings, "Creatures", "Creature Volume")` (bus + volume row); sounds in `audio/audio_library.tres` `extra` (or `tools/build_audio_library.gd`), played with `Audio.play_at(id, position)` or a `SoundEmitter` | audio.md "Audio manager", "Library and replacement" |
| Voice communication | `VoiceConfig` (`communication/voice_config`: ranges, activation, gain); routed speakers with `VoiceDevice` (same `channel` = paired); another transport implements `VoiceTransport`; disable with `communication/voice_enabled` | communication.md "Disable, replace or extend", "Remote voice routing" |
| Acoustic environments | floor/wall meta `acoustic_material`, `AcousticZone` rooms, `AcousticPortal` openings and doors, `AcousticConfig` (`audio/acoustic_config`) | audio.md "Acoustics" |
| Keyboard and mouse actions | default events in the Input Map (`[input]`), then `InputActions.register({id, label, group})`; prompts use `PlayerInput.action_label(id)` | controls.md "Action registry" |
| Controller actions | add the controller event to the same Input Map action (one per action); `controller = false` hides it from the Controller page; `game/controller_enabled` switches controllers off | controls.md "Controllers" |
| UI theme | edit or replace the theme in `gui/theme/custom`; build screens with `UIKit` and the type variations (`TitleLabel`, `HeaderLabel`, `DimLabel`) so they follow it | settings_ui.md |
| Parties and teams | `parties/*`, `teams/*` (counts, names, capacities, assignment, balancing, chat); game rules read `Groups.team_of`, `Groups.are_teammates`, `Groups.party_of` and signal `Groups.changed`; team spawning, scoring, friendly fire and victory stay in the game | groups.md "Configuration", "Queries for games" |
| Player skin colours | `appearance/color_mode`, `appearance/allow_duplicate_colors`, `appearance/palette` (a `SkinPalette` of up to ten named colours; keep its order stable, indices travel on the network); team colours with `teams/colors` + `teams/color_override`; a new rig overrides `CharacterRig.set_skin_color(color)` (null = its own neutral look) to tint its own material instances | groups.md, player.md "Character rig and animation" |
| Nameplates | `nameplates/*` (`enabled`, `visibility`, distance, offset, text size, scaling, fade, occlusion); a new rig overrides `CharacterRig.nameplate_anchor()` | player.md "Nameplates" |
| Text chat channels | `teams/text_chat`, `parties/text_chat`; the host checks the channel and delivers team and party lines only to current members (`Groups.chat_recipients`); voice never uses groups | communication.md "Text chat channels" |
| Display settings | resolutions come from `VideoSettings.CATALOGUE` plus the monitor's own size; add a size there; hide a row with `settings_ui/hidden` | settings_ui.md "Video" |
| Administration | `administration/*` (vote-kick threshold, minimum players, duration, cooldown, switches); extra panel content with `PlayerManagementPanel.row_extensions` / `section_extensions`; host-only rules stay in `Admin`/`Session` | administration.md |

Networked object (a lever; see `game/objects/light_switch.gd` for a complete one):
```gdscript
extends Node3D
@export var net_id := ""   # "" = node path relative to the map root (same on every peer)
var net_index := -1        # assigned by WorldSync
var pulled := false

func _ready() -> void:
	add_to_group(&"net_entity")     # registered by MatchWorld: late join, reconnection, migration
	add_to_group(&"interactable")   # plus a child collider on physics layer 4 "interactable"

func interaction_prompt(_player: PlayerCharacter) -> String:
	return "Pull the lever"

func host_interact(_player: PlayerCharacter) -> void:   # host only, after reach and line-of-sight checks
	pulled = not pulled
	WorldSync.broadcast_entity(self)

func get_state() -> Dictionary:
	return {pulled = pulled}

func apply_state(state: Dictionary, _event: StringName = &"") -> void:
	pulled = bool(state.get("pulled", pulled))
```

State section (plain data only; restored for late joiners, reconnections and the new host):
```gdscript
func _ready() -> void:   # in a game autoload listed after StateSync
	StateSync.registry.register("objectives", 1, _capture, _restore,
		{scope = StateRegistry.Scope.WORLD, depends_on = ["players"], validate = _validate})

func _capture(_context: Dictionary) -> Variant:
	return {done = done.duplicate()}            # null = nothing to save now

func _restore(data: Variant, _context: Dictionary) -> void:
	done = (data.done as Array).duplicate()

func _validate(data: Variant) -> String:
	return "" if data is Dictionary and data.get("done") is Array else "bad objectives section"
```
Bump the section version when its format changes; peers ignore sections they do not know and skip sections with another version.

## Group configuration recipes (v1.1.0)
Project settings only (Project Settings > Advanced, or `project.godot`); no script changes. Keys and defaults: groups.md "Configuration", player.md "Nameplates". The host sends its party, team and colour rules to every client; nameplate settings are local to each build.

| Game style | Settings |
| --- | --- |
| Co-operative (everyone together) | `teams/enabled=false`; parties as wanted (`parties/enabled=true` lets friends group in the lobby and use party chat); `appearance/color_mode="selectable"`; `nameplates/visibility="all"` |
| Free-for-all | `teams/enabled=false`, `parties/enabled=false`; `appearance/color_mode="selectable"` (or `"automatic"`), `appearance/allow_duplicate_colors=false`; `nameplates/visibility="all"` or `nameplates/enabled=false` |
| Team-based | `teams/enabled=true`, `teams/count=2`, `teams/names`, `teams/capacities`; `teams/auto_assign=true` (keeps parties together), `teams/auto_balance=true`, `teams/host_assignment=true`; team colours on the models with `teams/color_override=true` and `teams/colors`; `nameplates/visibility="teammates"` (or `"opponents"`); `teams/text_chat=true` |
| No party or team system | `teams/enabled=false`, `parties/enabled=false` (no lobby rows, no roster columns, no team or party chat; the start and ready rules are the MFT 1.0.0 ones) |
| Anonymous (no names or colours in the world) | `nameplates/enabled=false`, `appearance/color_mode="uniform"` (everyone the same neutral gray); optionally teams and parties off as above. Names still appear in the lobby, chat and administration, which need them |
| Original MFT 1.0.0 look | `appearance/color_mode="shades"` (neutral grays by join order), `nameplates/enabled=false`, teams and parties off |

## MFT versions and maintenance
- MFT versions: 1.0.0 is the first official stable template (tag `v1.0.0`); 1.1.0 (tag `v1.1.0`, network protocol 5) adds parties, teams, skin colours, team and party chat, nameplates and expanded display settings. Next: 1.1.x / 1.0.x = compatible bug corrections, 1.2.0 = backward-compatible template improvements, 2.0.0 = incompatible template changes. A game on 1.0.0 that ports 1.1.0 systems must take the protocol bump with them (architecture.md "Versioning"). Older tags (`v0.0.x-batchNN-playtest*`) are development builds, not starting points.
- A game is independent from the moment it is created: own repository, identity, version, `product/app_id`, data folder, EOS project, roadmap and releases. Record the starting point in `product/template_origin` (e.g. `MFT 1.1.0`).
- MFT changes never reach a game automatically. When a later MFT release fixes or improves something the game also uses, port that change by hand (its release notes and commits name the files) and test it in the game.
- Game-specific features stay in the game's repository; MFT keeps only reusable infrastructure and its removable demonstration map. Full principles: `docs/archive/mft-1.1.0/features/architecture.md` "Template maintenance".
