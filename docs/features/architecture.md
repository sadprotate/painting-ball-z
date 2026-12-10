# Architecture and product configuration

Painting Ball Z (PBZ) is built on the released MFT v1.1.0 template (tag `v1.1.0`, commit `52fa40c`, network protocol 5; provenance in `docs/archive/README.md`). This document describes the **actual** architecture. Intended Painting Ball Z behavior is in `GAME.md`; the task inventory is in `ROADMAP.md`. MFT's original version of this file is archived in `docs/archive/mft-1.1.0/features/architecture.md`.

## Painting Ball Z status (Run 01 delivery, 2026-12-09)

Every task of ROADMAP.md revision 3 is implemented with automated evidence (`docs/run/STATUS.md`; summary in GAME.md §18). "Inherited" means implemented and tested in MFT v1.1.0 and reused through the extension points below; what Painting Ball Z changed is in the second list.

**1. Inherited and reused:**
- Engine and platform: Godot 4.7.2 stable Mono (`4.7.2.stable.mono.official.ed1daf0bf`), typed GDScript only (no C#), Forward+ renderer, D3D12 on Windows, Jolt Physics, Windows export with the EOS and Visual C++ runtime DLLs (export section).
- Online services: `NetworkProvider` abstraction, EOS provider (EOSG 2.3.1, EOS SDK 1.19.1.2), development-only local ENet provider, device-ID sign-in, lobbies, public browser, masked six-character lobby codes, join handshake (app ID, protocol, admission), text chat (networking.md, sessions.md).
- Session lifecycle, roster, host authority (peer 1), match start/end, return to lobby (sessions.md).
- Recovery: reservations (three minutes), reconnection, deliberate host transfer, unexpected host migration, state registry and chunked snapshots (recovery.md); late join exists internally and is disabled.
- Groups: parties, teams, team colours, player skin colours, team/party chat channels; nameplates (groups.md, player.md).
- First-person `CharacterBody3D` controller with owner-simulated, host-validated movement and camera (player.md), extended by Painting Ball Z movement (movement.md).
- Shared-world entities (`net_entity`), interaction requests, physics props (interactions.md; no generated arena places the inherited interaction objects).
- Settings registry, video/display/graphics, audio buses, keyboard/mouse and controller input with rebinding and active-device prompts (settings_ui.md, controls.md, audio.md).
- Administration (kick, vote kick, host controls), F3 diagnostics, logging, multi-instance profiles, headless test suite (administration.md, testing_diagnostics.md).
- Product identity through project settings, adapted to Painting Ball Z by PBZ-00 (product configuration below).

**2. Inherited and adapted or removed:**
| Inherited | Painting Ball Z | Task |
| --- | --- | --- |
| Late join (`online/default_late_join=true`, Host dialog option) | `online/late_join_allowed=false`, option removed; reconnection stays | PBZ-008 |
| Voice chat (`Voice`, voice devices, intercoms, radios, recorder, push-to-talk, voice settings) | `communication/voice_enabled=false`, no RTC room, transport or microphone (`audio/driver/enable_input` off), `push_to_talk` removed, voice settings and UI hidden; text chat and moderation stay (communication.md) | PBZ-009, PBZ-164 |
| Third-person view, sprint and stamina | Removed (settings, actions, `Stamina`, HUD bar, codec fields, host stamina model) | PBZ-010 |
| Demonstration map `world/test_map/` | Moved to `tests/fixtures/test_map/` (not exported); generated arenas, a new one every round; the graybox arena serves tests only and is not exported | PBZ-010, PBZ-176, PBZ-179, PBZ-164 |
| Input actions `sprint`, `throw`, `drop`, `flashlight`, `toggle_view`, `push_to_talk` | Shift = dodge, left mouse = fire; `fire`, `reload`, `dodge` with controller defaults (controls.md) | PBZ-009, PBZ-010, PBZ-015, PBZ-030, PBZ-033 |
| Team mode as a project setting; capacity 1..8 | Host chooses Team/FFA, shared income and rotation per lobby (`MatchSetup`, match.md); capacity 2–8, two-player start minimum, development-only solo start | PBZ-177 |
| Team, party and colour changes only in the lobby | Team switching through Tab during a match (match.md) | PBZ-073 |
| Host movement plausibility check (walk speed, teleport budget) | Accepts paid dodges, acknowledged knockback, pads, portals, variable gravity and purchased speed, within the safety envelope (movement.md) | PBZ-026, PBZ-161 |
| `PlayerConfig` movement values | `BalanceConfig` values resolved per player by `MovementStats`; `PlayerConfig` keeps controller technicalities only | PBZ-011, PBZ-014 |
| One map scene per match | A different arena every round with a load barrier (`MatchArena`, `GeneratedArena`, `ArenaLoader`; generation.md) | PBZ-179, PBZ-088 |
| Development keys F7–F9 | F4 inspection and F5 developer menu with host-validated, announced shared actions (testing_diagnostics.md) | PBZ-153 to PBZ-155 |
| Neutral grey MFT theme and template sounds | Original anime arcade presentation, interface and audio (presentation.md, settings_ui.md, audio.md) | PBZ-124 to PBZ-150, PBZ-164 |

**3. Painting Ball Z systems (implemented, by feature document):** movement (dodge and jump charges, slides, bunny hopping, knockback, gravity; movement.md); combat (ballistic paintballs, hit registration with lag compensation, five-hit and three-headshot chains, knockback and resistance, environmental attribution, scoring; combat.md); equipment (markers, hopper, gas, reload, barrels, propellant; equipment.md); progression (balance configuration, builds, wallets, shared income, shop, auras and bounties; progression.md); match flow (phases, respawn and protection, ten-map cycles, continuation and endless; match.md); objectives and loot (objectives.md); procedural arenas, hazards, portals, gravity and the seed library (generation.md); presentation (presentation.md); developer tools and performance evidence (testing_diagnostics.md).

**4. Limits of the evidence (human playtest, `docs/run/PLAYTEST.md`):**
- Real EOS: one identity only (sign-in, lobbies, peer-to-peer and lobby browser probes PASS, PBZ-167). Two-PC sessions, reconnection and migration over EOS, and cross-game invisibility against a running MFT are not tested.
- Every multiplayer and performance result comes from headless processes on one PC over the development-only ENet transport; no GPU frame was measured and no sound was heard.
- Inherited human tests MFT deferred (three to eight players on real EOS, physical monitors and DPI, group host migration) are not passed (`docs/run/PREPARATION.md`).
- Generation is deterministic and compared across processes on one PC; between different real PCs a mismatch is detected and recovered with the host's layout (PBZ-089), but how often it happens is untested.

## How Painting Ball Z systems integrate

Rules for every new system (CLAUDE.md §4.2), using the inherited extension points:
- **Game rules live in `game/`** (new subfolders such as `game/combat/`, `game/equipment/`, `game/match/`, `game/economy/`, `game/generation/`), maps and arena content in `world/`, UI in `ui/`. `net/` stays provider-independent session infrastructure; provider calls stay in `net/eos/` and `net/local/`.
- **Host authority:** clients send `any_peer` requests to the host only; the host maps the transport sender to the roster identity (never a client-supplied ID), validates type, range, rate, phase, ownership and plausibility, decides, and broadcasts. `server_relay=false`; the host relays explicitly. Reuse the `WorldSync` request pattern (interactions.md) and the `Session` roster (sessions.md).
- **Recoverable state:** each authoritative system registers a StateSync section in the task that creates it, so reconnection and host migration restore it. Painting Ball Z systems extend `GameSystem` (below), which registers the section, replicates and resets; inherited systems call `StateSync.registry.register(key, version, capture, restore, options)` directly (`Session`, `Admin`, `Groups`, `WorldSync`; recovery.md "State registry"). Players and `net_entity` nodes already follow reconnection and migration through the players and entities sections.
- **Identifiers:** take round, life and event ids from `GameState` ("Authoritative identifiers" below); never invent per-system counters that a migration could reset.
- **Validation:** check every received Variant with `Wire` (`is_int_in`, `is_number_in`, `is_vector3`, `is_user_id`, `int_or`) before use; never assume a type.
- **Packets:** compact binary (`PackedByteArray`), below the 1170-byte EOS limit; larger state through `SnapshotTransfer` chunks (networking.md).
- **Configuration:** gameplay numbers come from `Balance.active()` (`BalanceConfig`, progression.md); other numeric values in typed `Resource` configurations or project settings read through one accessor (like `PlayerConfig` and `Product`), never scattered constants. Player-controlled options go through the `Settings` registry (settings_ui.md).
- **Input:** new actions through `InputActions` with keyboard/mouse and controller defaults and rebinding (controls.md); prompts use the active device.
- **Arenas:** an arena is a scene (graybox) or a generated node tree whose root extends `MatchWorld` and provides its integration points ("Maps"). Every round gets a new arena (PBZ-179, `MatchArena`).
- **Developer features:** gated by `Product.developer_mode()`; the host still validates every shared-state change because any player can pass `--dev-tools` to a shipped build.

### GameSystem: the shape of a Painting Ball Z system (PBZ-012)
`game/state/game_system.gd` (`GameSystem extends Node`), the base of every host-authoritative Painting Ball Z autoload or system node:
- Override `_section_key()` (unique, stable), `_section_version()` (raise when the captured layout changes), `_section_scope()` (SESSION default; WORLD for arena-bound state), `_section_depends()` (default `["session"]`), `_capture_state()` (host: plain data, survives `var_to_bytes`), `_validate_state(data) -> String`, `_restore_state(data, as_host)`, `_reset_state()`, `_on_authority(as_host)`, `_after_takeover()`.
- PBZ-113: host steps that complete a takeover (a late settlement, payment, purchase or finalization) belong in `_after_takeover()`, requested from `_restore_state(data, true)` with `_complete_takeover()`: a takeover restores the sections before the peer is the host (`session_recovery._take_over`), so the step runs at once when the peer already hosts, otherwise from the authority hook right after `become_host`, in dependency order, once. Any host-gated call made directly inside `_restore_state(data, true)` is a silent no-op in a real takeover.
- PBZ-117: a client's `_restore_state(data, false)` may skip a replication whose serial is lower than its own ("a late message") only while `adopting` is false: the first replication of each new host connection is adopted whatever its serial (a new host continues from its own replica, which can be behind a former host or a client that saw more of the previous host; recovery.md "One new authority, stale host events").
- `_ready()` registers the section (validator and authority hook included) and connects `Session.state_changed` (leaving the session → `_reset_state()`), `Session.roster_changed` (host: send the state once to peers that have not received it) and `Session.host_changed` (new host: publish).
- `publish()` (host): marks the session envelope dirty (so a client that becomes host after an unexpected host loss restores the latest values from `StateSync.last_session_envelope`) and, deferred once per frame, sends `_replicate_state(data)` (reliable, `authority`) to every client. Clients validate before applying and log malformed data. Snapshot copies restore only on the new host (`as_host`); clients rely on replication, which is never older.
- `publish_now()` (host, PBZ-106): the same, sent at once instead of deferred, for a state that must be on the wire before whatever another system publishes later in the frame (reliable delivery keeps the order; `Objectives` sends its held times before the awards' score events reach the ledger). A deferred publication already queued still follows (a harmless repeat).
- Requests: subclasses add `@rpc("any_peer", "call_remote", "reliable")` handlers that start with `var user := request_user()` (host only; transport sender → roster identity; "" for unknown or away players) and `allow_request(user, op, per_second, burst)` (token bucket per player and operation), then validate every argument with `Wire`.
- Packets: the replicated state must stay below the 1170-byte EOS packet limit; larger state needs a compact encoding or `SnapshotTransfer` (networking.md).

### Authoritative identifiers (PBZ-012)
`GameState` (autoload after `Groups`, `game/state/game_state.gd`, a `GameSystem`) owns `GameIds` (`game/state/game_ids.gd`), section `game_ids` v1 (SESSION scope, after `session`):
| Identifier | Meaning | Issued by |
| --- | --- | --- |
| player `user_id` | stable provider identity (Session roster); never peer IDs or names | provider / Session |
| `Session.match_id`, `Session.epoch` | inherited match and host generation | Session |
| `cycle`, `round_in_cycle` | cycle index (continuation starts the next), map index in the cycle (−1 before the first round) | `GameState.host_begin_round(new_cycle)` |
| `round_serial` (`GameState.round_id()`) | monotonic round id for the whole session (cycles, continuation, endless) | same |
| life (`user_id`, n) | grows at every spawn, never reused in the session; `is_current_life(user, n)` rejects outcomes aimed at an earlier life | `GameState.host_begin_life(user_id)` (roster players only); called by `Combat.begin_life` at a player's first entry into the match world and at every death (PBZ-044) |
| `event_serial` | id of authoritative events (score, rewards, eliminations); after a takeover the new host skips 2²⁰ ahead (`EVENT_GAP_AFTER_TAKEOVER`) so ids the lost host issued after its last envelope are never reused | `GameState.host_next_event()` |
| `GameIds.life_key(user, life)`, `GameIds.reward_key(round, source, recipient)` | composite keys for exactly-once processing (deaths, reward settlement) | pure functions |
Clients only read them (host operations return 0 elsewhere). Limits: serials at most 2⁴⁰, at most 64 tracked players, user ids printable ASCII ≤ 64 characters; `GameIds.validate` rejects anything else. F3 shows `Game ids: c<cycle> r<round> s<serial> e<events> [user=life,…]`.

## Module layout

| Folder | Responsibility | Provider-specific? |
| --- | --- | --- |
| `core/` | Product configuration (`Product`), logging (`AppLog`), text validation (`TextRules`), instance profiles (`Profile`), settings registry (`Settings`, `SettingsSchema`), video/graphics application (`VideoSettings`, `GraphicsSettings`), input actions and devices (`InputActions`, `InputDevices`) | No |
| `net/` | Online services contract (`NetworkProvider`), async helper, session/lobby/match logic | No |
| `net/eos/` | EOS implementation of `NetworkProvider`, credential loading (`EOSConfig`) | **Yes — only place that calls EOSG** |
| `net/local/` | Development-only local ENet provider and peer voice transport | Yes (ENet) |
| `net/state/`, `net/recovery/` | State registry and snapshot transfer (`StateSync`), recovery state machine, session recovery, host selection, rejoin record (recovery.md) | No |
| `net/groups/`, `net/admin/` | Parties, teams and colours (`Groups`); administration and votes (`Admin`) | No |
| `addons/epic-online-services-godot/` | Third-party EOSG GDExtension (patched, see networking.md) | Yes |
| `audio/` | Audio manager (`Audio`), sound library resource, voice (`audio/voice/`, disabled in Painting Ball Z by PBZ-009, kept internally), acoustics (`audio/acoustics/`) | No |
| `assets/audio/` | Original sounds and music generated by this project (`tools/audio/`; audio.md provenance): `announcer/`, `aura/`, `environment/`, `feedback/`, `impact/`, `marker/`, `match/`, `movement/`, `music/`, `player/`, `ui/`; `interactions/` keeps the inherited test-fixture sounds | No |
| `ui/` | Theme, screens, dialogs, overlays, HUD (no networking calls except through `Session`/`Online`/`Admin`/`Voice`) | No |
| `game/` | Reusable gameplay systems: player character, rig, camera, interaction, networked objects, surfaces, appearance, gameplay noise, `MatchWorld`; Painting Ball Z systems: `game/balance/` (central balance configuration, PBZ-011), `game/state/` (`GameSystem`, `GameState`/`GameIds`, `Wire`, PBZ-012), `game/match/` (`MatchOptions`, `MatchSetup`, PBZ-177; `PhaseMachine`, `MatchPhases`, PBZ-051; `MatchArena`, PBZ-179; `Respawns`, PBZ-053), `game/progression/` (`Builds`, PBZ-029), `game/equipment/` (`Loadout`, PBZ-029; `MarkerTrigger`, `ShotClock`, `Markers`, PBZ-030), `game/environment/` (`MovementEnvironment`, `WaterVolume`, `ForceVolume`, `LaunchPad`, PBZ-022) | No |
| `world/` | Map content only: Painting Ball Z arenas — `world/generated/` (the generated arena scene, the match scene since PBZ-088) and `world/graybox/` (static graybox development arena, PBZ-176, tests only: PBZ-164 leaves it out of the export). The inherited demonstration map is a test fixture in `tests/fixtures/test_map/` (PBZ-010). Removing a map never removes `game/` systems | No |
| `tests/` | Automated checks: `unit/`, `probes/`, `e2e/` (ENet pairs and groups), `run_regression.sh`, `perf_run.ps1`, `core_config_test.gd` (testing_diagnostics.md). Not exported | No |
| `tools/` | Developer scripts, not exported: `export_windows.ps1` (export + package), `check_dll_dependencies.py`, `launch_instances.ps1`, `import_eos_credentials.py`, `generate_audio.py` (template sounds), `audio/make_sfx.py`, `audio/make_music.py`, `audio/make_announcer.py` with `audio/speak.ps1` and `audio/check_announcer.ps1` (the game's sounds, music and announcer; audio.md "Generated assets", "Announcer") + `build_audio_library.gd` (registers them), `build_test_map.gd` (fixture map generator, writes `tests/fixtures/test_map/`) | No |
| `config/` | `eos_credentials.example.cfg` (in Git); the real `eos_credentials.cfg` is gitignored and packed only into exports (networking.md) | — |
| `docs/` | `features/`: actual implementation knowledge (index `docs/features/README.md`); `run/`: Painting Ball Z run records; `archive/mft-1.1.0/`: frozen MFT records (no authority, ignored by Godot through `.gdignore`) | — |

Root documents: `CLAUDE.md` (engineering rules), `GAME.md`, `BALANCE.md`, `PROCEDURAL_GENERATION.md`, `TESTING.md`, `ROADMAP.md`, `README.md`. Markdown files are not Godot resources, so the export (`export_filter="all_resources"`) never packs them.

Autoload order (project.godot `[autoload]`): `EOSGRuntime` (EOSG runtime, ticks the SDK) → `Profile` → `Settings` → `InputDevices` (applies saved bindings, controllers) → `Online` → `StateSync` (before `Session`, which registers its state section and listens to it) → `Session` (child node `Recovery` = `SessionRecovery`) → `WorldSync` → `Groups` (parties, teams, skin colours) → `Builds` (per-player upgrade levels, PBZ-029) → `Markers` (host-validated firing, PBZ-030) → `Projectiles` (networked paintballs, PBZ-178, PBZ-038 to PBZ-040; transient) → `Combat` (accuracy chains, eliminations and lives, knockback, environmental attribution, PBZ-041 to PBZ-049; transient, combat.md) → `GameState` (authoritative identifiers, PBZ-012) → `MatchSetup` (lobby match configuration, PBZ-177) → `MatchPhases` (match phases, timers and live-play gates, PBZ-051; match.md) → `MatchArena` (per-round arena, load barrier and timeout, PBZ-179; match.md) → `Respawns` (respawn countdowns, PBZ-053; spawn protection, PBZ-055; match.md) → `Collapses` (breaking-bridge triggers, PBZ-098; generation.md) → `ScoreLedger` (per-player and team scores and statistics, PBZ-056; match.md) → `CycleResults` (finalized cycle and session totals, PBZ-068; match.md) → `CombatFeedback` (hit and achievement feedback stream, PBZ-057; combat.md) → `Auras` (power aura and shutdown bounty, PBZ-058; match.md) → `Economy` (wallets and round rewards, PBZ-060; progression.md) → `Shop` (purchase requests, PBZ-066; progression.md) → `GameNoise` → `Audio` → `Acoustics` → `Voice` → `Admin` → `DevControl` (shared developer actions, host-validated and announced, PBZ-153; testing_diagnostics.md). New Painting Ball Z autoloads that hold authoritative match state go after `Groups` (they need the roster and teams) and register their StateSync section in `_ready`; transient combat state (projectiles in flight, accuracy chains, fall attribution) is documented as reset at a host change instead.

Identity rules: the authenticated provider ID (EOS Product User ID) is the stable player identity; display names (`Settings`), transient multiplayer peer IDs and host authority are separate fields and never used as identity. Session state is kept in plain dictionaries keyed by stable ID and serialized through the state registry for late join, reconnection and host migration (recovery.md). Recovery configuration: `[online]` keys `reservation_sec` (180), `reconnect_enabled`, `recovery_timeout_sec`, `reconnect_attempt_timeout_sec`, `late_join_sync_timeout_sec`, `migration_rejoin_sec`, `freeze_timeout_sec`, `host_transfer_reply_sec`, `handover_timeout_sec`, `sign_in_attempts`.

## Responsibilities and dependency rules

| Responsibility | Owner (path) |
| --- | --- |
| Application lifecycle, screens, input gating queries, world loading | `App` (`ui/app.gd`; `App.instance`) |
| Session and lobby lifecycle, roster, admission, chat, host match controls | `Session` (`net/session.gd`) |
| Online provider and transport | `Online` (`net/online.gd`) → `EOSProvider` (`net/eos/`) or the development `LocalENetProvider` (`net/local/`) |
| Recovery (late join, reconnection, transfer, migration) | `SessionRecovery` (`net/recovery/`), `StateSync`/`StateRegistry` (`net/state/`) |
| World synchronization, interaction requests, prop ownership | `WorldSync` (`net/world_sync.gd`), `NetProp` (`game/objects/net_prop.gd`) |
| Character controller, camera, rig, nameplate | `game/player/` |
| Interaction infrastructure, doors, switches, lights, signs, voice devices, recorder | `game/interaction/`, `game/objects/`, `game/lighting/` |
| Voice communication (disabled by PBZ-009, internal only) | `Voice` (`audio/voice/`), transports in `net/eos/eos_voice_transport.gd` and `net/local/peer_voice_transport.gd` |
| Audio buses, sound library, propagation | `Audio` (`audio/audio_manager.gd`), `Acoustics` (`audio/acoustics/`) |
| Parties, teams, player skin colours | `Groups` (`net/groups/`), `SkinPalette` (`game/appearance/`); Session asks `Groups` for ready/start checks and chat channels |
| Administration (management panel rules, votes) | `Admin` (`net/admin/`); host match controls live in `Session` |
| Settings, input actions, devices, video/graphics | `Settings`, `InputActions`, `InputDevices`, `VideoSettings`, `GraphicsSettings` (`core/`) |
| UI components and theme | `ui/` (`UIKit`, `ModalDialog`, screens, settings pages) |
| Developer configuration | `project.godot` through `Product` (`core/product.gd`), `config/` for EOS credentials |
| Demonstration content (test fixture) | `tests/fixtures/test_map/` (map, areas, materials, demo-only objects; excluded from export by `tests/*`) |

Rules: UI reaches networking only through `Session`, `Online`, `Admin` and `Voice`; `core/`, `net/`, `audio/` and `game/` never build UI, and only ask `App.instance` whether gameplay or voice keys are allowed (always null-checked, so headless tests run without the app); provider-specific calls stay in `net/eos/` (EOSG) and `net/local/`; reusable code never references the test map: maps plug in through `MatchWorld` and `game/match_scene`. Host match controls stay in `Session` although they are administration: moving their RPCs would change RPC paths (network protocol) and the validated recovery integration.

## Maps and demonstration content

**Active map:** project setting `game/match_scene` = `res://world/generated/generated_arena.tscn` (PBZ-088: a generated arena per round from the host's descriptor; before, the static graybox development arena of PBZ-176, now a test scene only); `Session.world_scene()` (development-only `Session.match_scene_override` / `--match-scene=`), loaded by `App` at match start. There is no built-in fallback: a missing or broken scene ends the start for everyone within a second with "The match scene could not be loaded." (log names the path and the setting). The map is created at LOADING and freed when the match ends; one map serves the whole match. Painting Ball Z replaces the arena every round (PBZ-179).

**Map integration points** (everything a replacement map needs; nothing else refers to a map):
- Root node extends `MatchWorld` (`game/match_world.gd`): registers with `WorldSync`, spawns/removes one `PlayerCharacter` per roster entry, answers bounds and recovery-spawn queries. Exports: `player_scene`, `player_config` (null = `game/player_config`), `playable_bounds` (the arena box: below or beside it is the void, PBZ-025; props leaving it return home), `spawn_clearance`.
- Spawn points: `Marker3D` children of a node named `SpawnPoints`, in order (eight for eight players; fewer are reused in turn; none = map origin with a warning).
- Floors and walls: `StaticBody3D` on the world physics layer; optional meta `surface` (`concrete`, `metal`: footsteps, `game/surfaces/`) and `acoustic_material` (audio.md). Rooms and openings for sound: `AcousticZone` / `AcousticPortal` nodes (optional).
- Networked objects: nodes in group `net_entity` with `get_state()`/`apply_state()`, identified by `net_id` (explicit, or the node path relative to the map root). `MatchWorld._ready` registers them (`WorldSync.register_entities`); their state then follows late join, reconnection and host migration automatically. Generated arenas must assign stable, deterministic `net_id`s.
- Lighting and graphics: a `WorldEnvironment` (receives the AO/bloom/brightness settings); optional `InteriorZone` and `OpeningLight`.
- The map must not keep state elsewhere (autoloads hold the session).

**Demonstration content (isolated by PBZ-010):** the map scene, generated areas, materials and the demo-only beach ball scene and shader live in `tests/fixtures/test_map/` (generator `tools/build_test_map.gd`), excluded from export with the rest of `tests/`. The prop, door, switch, lamp, sign, flashlight and voice-device scripts stay in `game/` as fixture-only systems (no Painting Ball Z content uses them; their input actions `throw`, `drop`, `flashlight` are gone, scripted test input still sets them). The demo-only sounds `ball_*` stay in `audio/audio_library.tres` until the audio production tasks replace the library (PBZ-138 onward); `emitter_hum` is also the `SoundEmitter` default id. Reusable infrastructure (`core/`, `net/`, `game/` systems, `ui/` components) is unchanged.

**Tests that need the demonstration map** (they load the fixture directly or through the development-only `Session.match_scene_override`, PBZ-176): `tests/probes/map_probe`, `acoustics_probe`, `input_gate_probe` (sign checks; it sets the override), unit `test_prop_snapshot_codec` and `test_world_snapshot`, and every e2e role except `play` and `auto` (session_e2e sets the override from the role name): `objects`, `voice`, `admin`, `authz`, `group`/`full`, `cycles`, `recovery`, `migration`, `adverse`, `groups`, `vote`, `devkeys`. On the graybox arena: the e2e `play` roles (with and without the app), the `auto` group, `arena_probe`, and the solo probes started through the app (`screenshot_probe`, `perf_probe`, `ui_layout_probe`). Recovery, migration and authorization e2e roles are valuable regression tests: port them to the generated arenas (M05/M07) rather than deleting them.

MFT validated in a disposable copy that the demonstration content can be deleted without breaking the reusable infrastructure (archived MFT Batch 06 Tasks 52–56).

## Gameplay architecture (inherited decisions)

- `Session` keeps the roster (stable `user_id`, `order`, assigned `spawn`), match lifecycle and peer-to-identity mapping. Gameplay replication is a separate provider-independent autoload, `WorldSync`, on the same SceneMultiplayer peer: host = peer 1, clients send `any_peer` requests only to the host, the host maps the sender's peer ID to a roster identity, `server_relay = false` so the host relays explicitly.

1. **Movement: owner-simulated, host-validated.** Each peer simulates its own `CharacterBody3D` and sends a compact state (37-byte `PlayerStateCodec` record: position, velocity, yaw/pitch, movement flags, a reserved byte (stamina until PBZ-010), event counters) at `game/player_send_rate` (20 Hz), unreliable with sequence numbers. The host validates (sanity of values, speed against walk speed, out-of-bounds) and corrects with a sequenced teleport; it relays accepted states in one batched packet. Remote characters are interpolated `game/interpolation_delay_ms` (100 ms) behind with short extrapolation. Painting Ball Z keeps this model for responsiveness; knockback, launch pads and portals are host-decided impulses applied by the owner, and the plausibility check is extended for them (PBZ-024, PBZ-026).
2. **Shared world: host-authoritative.** Shared objects change only on the host after validating distance, line of sight and ownership; reliable state broadcasts. Physics props are simulated only on the host; clients show kinematic copies interpolated from unreliable snapshots. Simultaneous requests resolve in host arrival order.
3. **Stable identity everywhere.** Players by `user_id`; world objects by `net_id`. Compact packets use roster `order` and sorted object indices, never node references. `WorldSync.capture_snapshot()` / `restore_snapshot()` combine entity and player states for late join, reconnection and migration.
4. **Packet budget.** EOS rejects any packet above 1170 bytes and does not fragment. Gameplay packets are compact binary. Measured upload (MFT, ENet): host 11–13 kB/s with 4 players, 50 kB/s with 8. Painting Ball Z's projectile traffic needs its own budget (PBZ-178).
5. **One trigger per sound.** Each sound has one source per peer: local actions play locally and are relayed; host-confirmed changes play when the state arrives; footsteps are derived locally from movement.

Limitations: movement validation is a plausibility check, not anti-cheat; a modified client can move within its limits, and the host can cheat (CLAUDE.md §4.2).

## Product configuration

Single source: **project.godot** (Project Settings, "Advanced Settings"), read only through `core/product.gd` (`Product`). Painting Ball Z values set by PBZ-00:

| Setting | Painting Ball Z value | Meaning |
| --- | --- | --- |
| `application/config/name` | `Painting Ball Z` | Display name: window title, menus, messages, export product name |
| `product/app_id` | `PBZ` | Internal application ID (`Product.app_id()`): EOS lobby bucket, join handshake `game` check, snapshot envelopes, lobby-ID prefix. Builds with different IDs never see or join each other |
| `product/executable_name` | `PBZ` | Added by PBZ-00 (`Product.executable_name()`): exe, pck and package file names; falls back to the game name when empty |
| `application/config/use_custom_user_dir` + `custom_user_dir_name` | `true`, `Sad Dev/PBZ` | Local data namespace (`user://` = `%APPDATA%\Sad Dev\PBZ`): settings, EOS cache, rejoin record, logs. Fixed, independent of the display name |
| `application/config/version` | `0.0.1` | Game version (semantic), numeric form `0.0.1.0` for the exe |
| `product/studio_name` | `Sad Dev` | Export company name, menus |
| `product/template_origin` | `MFT 1.1.0` | Provenance, shown in F3 and the startup log line |
| `product/network_protocol_version` | `6` | Integer; peers must match exactly (policy below); 5 → 6 by PBZ-010 |
| `product/max_players` | `8` | Maximum lobby capacity, clamped to 1..8 (`Product.HARD_MAX_PLAYERS`) |
| `dotnet/project/assembly_name` | `PBZ` | Mono-editor entry only (no C# code) |
| `online/*` | inherited | Provider (`eos`), credentials path, timeouts, lobby code length, chat limits, Host Game defaults |
| `product/logo`, `product/menu_background`, `application/config/icon`, `gui/theme/custom` | PBZ-124: `ui/branding/pbz_logo.png`, no menu picture (PBZ-125 animates the menu), `ui/branding/pbz_icon.png`, `ui/theme/pbz_theme.tres`; boot splash and the export icon from the same branding (presentation.md "Branding, typography and interface theme") | Presentation identity |

Export metadata: `tools/export_windows.ps1` copies `config/name`, `config/version` (four-part) and `product/studio_name` into the Windows preset right before exporting (CLI exports ignore editor-plugin overrides).

**Version and protocol policy:** semantic game version, owner-confirmed (0.0.1 now). `product/network_protocol_version` is separate: it stays unchanged while message formats, RPCs, snapshot layout, lobby attributes and admission rules stay compatible; raise it by one at the first change that makes builds incompatible on the wire, at most once per distributed build. Run 01: 5 → 6 by PBZ-010 (teleport RPC signature, player state without stamina/sprint); no further raise before the Run 01 playtest build is distributed, since no Run 01 build has been distributed yet and all Run 01 wire changes ship together. Painting Ball Z builds already refuse MFT and O.N.L.Y. builds through the app ID, whatever the protocol (networking.md). Builds with different protocols refuse each other at the lobby browser (`Session.compatibility_problem`), at the join handshake and for snapshots.

## Instance profiles

`core/instance_profile.gd` (autoload `Profile`) chooses where settings and the EOS cache live:
- default (players): `user://settings.cfg`, `user://eos_cache/`
- `-- --profile=<name>`: `user://dev_profiles/<name>/`; `-- --profile=auto`: first free of dev1..dev8.

Lock: `<profile dir>/instance.lock` holds `pid unix_time`, rewritten every 2 s; a lock younger than 6 s blocks a second instance.

## Local settings

`core/settings.gd` (autoload `Settings`): ConfigFile at `Profile.settings_path()`; registry of every player setting (definitions in `core/settings_schema.gd`, validation, saving, file version and migration, reset, visibility: settings_ui.md). Also `[player] name` (2–16 chars), `[keybinds]` / `[controller_binds]` (controls.md), `[voice_players]` (communication.md; goes with voice removal). Settings are local only: never sent to other players and never part of session state, so they survive restarts, reconnection and migration unchanged.

## Tests

- `timeout 40 <godot> --headless --path . -s res://tests/core_config_test.gd` — Painting Ball Z identity (name, app ID, studio, version, template origin, executable name, protocol, data namespace not MFT's or O.N.L.Y.'s, lobby prefix, title), credential validation, name/chat sanitizing. Expected `core_config_test: PASS`.
- Unit `test_pbz_application_isolation` (`res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none --only=pbz_application_isolation`): PBZ hello admitted, MFT and O.N.L.Y. hellos refused, MFT snapshot envelope rejected.
- Profile locks: start 2–3 `res://tests/probes/profile_probe.tscn -- --profile=auto` instances 1.5 s apart → dev1, dev2, dev3.
- Gotcha: `-s` scripts run before autoloads exist and a script error inside `_init` leaves Godot running — always wrap test commands in `timeout`.
- PBZ-00 results: `docs/run/PREPARATION.md`.

## Windows export

Prerequisites: Godot 4.7.2 **mono** export templates, Python 3, the Microsoft Visual C++ 2015-2022 x64 runtime on the exporting PC, and a filled `config/eos_credentials.cfg` (gitignored; copied from MFT's local configuration by owner authorization; `-AllowMissingCredentials` builds an offline UI test build that cannot sign in).

`powershell -ExecutionPolicy Bypass -File tools\export_windows.ps1 -Godot "<godot>" [-AllowMissingCredentials] [-Zip -ZipSuffix <suffix> [-Revision N]]`
1. Validates the five credential values (never printed); stops if any is missing unless `-AllowMissingCredentials`.
2. Syncs product metadata into `export_presets.cfg` (preset "Windows Desktop").
3. Runs `--headless --export-release "Windows Desktop" build/windows/PBZ.exe` (`<exe>` = `product/executable_name`).
4. Bundles `vcruntime140.dll`, `vcruntime140_1.dll`, `msvcp140.dll` (Microsoft-signed check) and checks the output: `PBZ.exe`, `PBZ.pck` (contains `config/eos_credentials.cfg` when present), `EOSSDK-Win64-Shipping.dll`, `libeosg.windows.template_release.x86_64.dll`, `xaudio2_9redist.dll` and the three runtime DLLs; `tools/check_dll_dependencies.py` must print "every dependency is available on clean Windows".
5. `-Zip`: refuses unexpected files, packages `build/PBZ-v<version>[-<suffix>]-Windows[-r<N>].zip` with one top-level folder, never overwrites, re-reads every entry, rejects standalone credential/config/key files and writes `<zip>.sha256`. Release naming: CLAUDE.md §7.

Output `build/` is gitignored. Copy the whole `build/windows/` folder to another PC and run `PBZ.exe` (Windows 10/11 x64; no Godot, .NET or EOS SDK install). The preset excludes `tests/`, `tools/`, `docs/`, `build/` and the example credentials; Markdown files are never packed (not resources). PBZ-00 removed `Roadmap.png` from the exclude list because the image is now archived under a `.gdignore` folder. Each PC creates its own device identity on first launch.

Smoke test: `PBZ.exe --headless -- --profile=dev7 --smoke-exit=3` starts normally and leaves through the regular exit path after 3 s. Run 01 build (PBZ-172), unzipped outside OneDrive: exit 0, real EOS sign-in and network status online; development arguments (`--provider`, `--reservation-sec`) refused without `--dev-tools`. On the development PC any executable started from a OneDrive-synced folder made `RuntimeBroker.exe` grow (PBZ.exe about 1 MB/s, none from another folder), so players unzip outside OneDrive (PLAYTEST.md). PBZ-00 offline export and smoke test: `docs/run/PREPARATION.md`. Launch on a second PC: HUMAN TEST REQUIRED.
