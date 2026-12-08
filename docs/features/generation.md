# Arenas and procedural generation

Actual implementation. Intended rules: GAME.md §§12–13 and PROCEDURAL_GENERATION.md. Implemented: canonical encoding and signatures, the generation descriptor with its portable seed token (PBZ-074). Modular generation, validation, hazards, portals and the seed library are added by their roadmap tasks (M05, M06); until generated arenas replace it, the static graybox development arena (PBZ-176) is the match scene.

## Canonical encoding and signatures (PBZ-074)

**Purpose (PROCEDURAL_GENERATION.md §2.2, GEN-01):** one byte encoding, identical on every machine and in every process, for everything a generated arena's identity depends on, and signatures over it, so peers can prove they hold the same arena without comparing scenes, node ids or printed floats.

**Code:** `game/generation/canonical_writer.gd` (`CanonicalWriter`), `game/generation/canonical_reader.gd` (`CanonicalReader`).
- Integers: unsigned LEB128 (a logical shift, so negative values encode their 64 bits in at most 10 bytes), signed values zigzag first; fixed 64-bit values big-endian (`put_u64`).
- Floats: quantized before encoding (`POSITION_SCALE` 1000: millimetres; `ANGLE_SCALE` 10000), so last-bit float noise and number printing never reach a signature; non-finite values are refused.
- Strings UTF-8 with a length; arrays in their given order (the generator orders them stably); dictionaries sorted by the encoded bytes of their keys, never by insertion or hash order.
- `put_value()` tags each value's type (an int, a float and a string of the same digits differ) and refuses objects, callables and other runtime references (`failed`, `error`).
- Signature: the first 16 bytes of SHA-256 (`HashingContext`, not a platform or engine hash) of the encoding (`signature_of`, empty when the value cannot be encoded); `digest()` for other lengths.
- `CanonicalReader` reads untrusted input with bounds on every read: past the end, an integer longer than 10 bytes or a length beyond its limit fails instead of looping or allocating.

## Generation descriptor (PBZ-074)

**Purpose (PROCEDURAL_GENERATION.md §2.1, GAME.md §9.4, GEN-01, GEN-03):** the host's authoritative request for one arena and, after generation, its resolved identity: the single input of the generator (random streams derive from it, PBZ-075), the replicated arena identity (PBZ-089) and what the seed library stores (PBZ-090).

**Code:** `game/generation/gen_descriptor.gd` (`GenDescriptor`), `game/generation/gen_profile.gd` (`GenProfile`); configuration `BalanceConfig.generation_values()` (group "Generation": `generation_attempts`, 8 candidate attempts before the fallback, PROCEDURAL_GENERATION.md §2.3).

**Request** (`request_bytes()`; nothing else may influence the generator):
| Field | Content |
| --- | --- |
| `seed_value` | 63-bit seed (0 … 2^63−1) |
| `version` | generator version (`CURRENT_VERSION`, 1): raised with every change that alters what the same request builds |
| `players` | generation player count 2–8: the size-weighting input chosen at first generation, not the current roster |
| `profile_id`, `profile_digest` | the generation profile: id ("standard") and an 8-byte digest of every generation-affecting configuration value (`BalanceConfig.generation_values()`; each generation task that reads a configuration value adds it there) |
| `overrides` | validated request overrides (`SUPPORTED_OVERRIDES`; none exposed yet, so any is refused) |

**Resolution:** `attempt` (the candidate that passed validation, −1 = not generated), `fallback` (the deterministic fallback was used) and `signature` (16 bytes, `CanonicalWriter.signature_of` the resolved arena definition). `resolved()` returns a resolved copy; the request bytes never change with the resolution.

**Byte form** (`to_bytes`/`from_bytes`, at most 128 bytes; schema 1): schema, version (LEB128), seed (8 bytes), players, profile id (length + ASCII `[a-z0-9_-]`, ≤ 24), profile digest, overrides (count, sorted key/value pairs), attempt + 1, fallback flag, signature (length + bytes). Decoding (`decode_error`) refuses unknown layouts, truncated or trailing data, out-of-range seed, version, players or attempt, malformed profile ids, unsupported or unordered overrides and inconsistent resolutions.

**Portable token** (`to_token`/`from_token`/`token_error`): `PBZ-` + Crockford base32 (no I, L, O, U; read case-insensitively, I and L as 1, O as 0, hyphens and spaces ignored) of the byte form followed by a 4-byte SHA-256 checksum, so a typing or copying mistake is detected ("the token is damaged or mistyped"). About 60 characters unresolved, 90 resolved; at most 256 accepted. A token of another generator version decodes and reports itself through `compatibility()`.

**Seeds for people:** `seed_text()` shows a seed as 13 base32 characters in groups (`0000-0007-BF6HA`); `parse_seed()` accepts such a code, a decimal number up to 2^63−1, or any other phrase of up to 64 characters (case and surrounding spaces ignored, SHA-256 of `pbz-seed:` + phrase), and refuses empty, over-long and out-of-range input (−1). A 13-character text made only of base32 characters is read as a code. `random_seed()`: 8 bytes from `Crypto` (the host's choice; the descriptor records it).

**Compatibility (GAME.md §9.4, owner decision 2026-12-07):** `compatibility(roster_count, spawn_capacity, profile)`: `EXACT` only with the same generator version and profile (id and digest) and a roster that fits the layout's spawns; otherwise `VERSION_DIFFERS`, `PARAMETERS_DIFFER` or `ROSTER_EXCEEDS` with a text (`COMPAT_TEXT`) saying the arena would be a new generation from the same seed, not a reproduction. The seed library and rotations use it (PBZ-090, PBZ-092).

**Diagnostics:** `describe()` ("seed 0000-0007-BF6HA · v1 · 4 players · standard · candidate 2 · 572e31f5…"), `request_id()` (8 hex characters of the request's digest).

**Tests:** unit `test_gen_descriptor`: SHA-256 known answer; a known-answer signature, the same for a reordered dictionary; quantization to millimetres, distinct types and array order; non-finite numbers, objects and callables refused; integers round-trip through the reader and over-long or truncated input fails; known-answer descriptor bytes and tokens (unresolved and resolved: the same in every process run, GEN-01) and the request id; byte and token round trips with case, spaces and hyphens; damaged (checksum), truncated, foreign, over-long, malformed and unsupported input refused; seed texts, codes, decimals, phrases and refusals; random seeds; the profile digest stable and changed by a generation value; compatibility exact, roster exceeding spawns, newer version (still decodes), other parameters; request clamping. `test_balance_*` unchanged.

**Decisions:** PBZ-074:
- SHA-256 through `HashingContext` (engine-independent, available in every build) truncated to 16 bytes for signatures and 8 for profiles; never Godot's `hash()`.
- Quantize floats at encoding (1 mm, 1e-4 rad) rather than hashing raw doubles: the generator's float math is deterministic on the same build and architecture, and quantization keeps signatures stable against last-bit differences.
- Generation values live in the balance configuration (one source of truth; its fingerprint already gates joining) and reach the descriptor only through the profile digest.
- Seeds are 63 bits so they stay non-negative in GDScript integers and decimal entry is unambiguous.

## Graybox development arena (PBZ-176)

**Purpose:** a static, measurable arena for movement, combat, equipment and match work before generated arenas exist (M05): slopes, gaps, heights, fixed spawn slots with refill zones and an open combat centre. It is the match scene (`game/match_scene` = `res://world/graybox/graybox_arena.tscn`) until the generated arena per round replaces it (PBZ-179); afterwards it stays as a movement/equipment test fixture (selectable through `--match-scene=`). Development presentation only: the measuring-grid materials and floating labels are not the final art (M08).

**Files:** `tools/build_graybox_arena.gd` generates `world/graybox/graybox_arena.tscn` (root `MatchWorld`) and `world/graybox/materials/*.tres` (`godot --headless --path . -s res://tools/build_graybox_arena.gd -- --provider=none`; regenerating overwrites the scene, so change the layout in the builder, not in the editor). `world/graybox/graybox_grid.gdshader`: world-space grid, lines every 1 m and 5 m projected on the surface's dominant axis, so distances, heights and gap widths read directly.

**Layout** (+X east, −Z north, floor top y = 0; 96 × 96 m floor, 8 m perimeter walls; playable bounds 100 × 75 × 100 m from y −15):
| Area | Content | Metadata |
| --- | --- | --- |
| Centre | 8 × 8 m deck 1 m high with 15° ramps east and west; six cover blocks (3 × 1.2 × 0.8 m) on a 14 m ring | — |
| North-west | ramps of 10°, 20°, 30°, 40° (4 m wide) rising 3 m to the north, each with a 4 × 4 m top platform | `slope_deg` |
| North | slide ramp 20° up to a 6 m deck, long flat run-out back to the centre (crouch downhill, MOV-07) | `slope_deg` |
| North-east | blocks 0.5, 1, 1.5, 2, 3, 4 m high (3 × 3 m) | `height_m` |
| South-west | 20° access ramp to 2 m platforms (4 m long) separated by gaps of 2, 3, 4, 5 and 6 m; falling is harmless | `gap_before_m`, `slope_deg` |
| South | obstacle-free 80 m bunny-hop lane, marked strip only (MOV-09) | — |
| South-east | environment features (PBZ-022, MOV-10): 8 × 8 m ice rink at (16, 18) (surface `ice`), 8 × 8 × 1.4 m water pool at (28, 18), 8 × 6 × 8 m wind zone at (16, 29) pushing east at 8 m/s², 4 × 8 × 4 m fan column at (28, 29) lifting at 10 m/s², launch pad at (40, 29) launching 16 m/s up and west (lands about 8 m west) | `feature` |
| Spawns | eight fixed slots: west x = −40 (slots 1, 3, 5, 7) and east x = +40 (2, 4, 6, 8) at z −9, −3, 3, 9, alternating sides so two players start apart; each faces the centre | `SpawnPoints/SpawnN` |
| Refill zones | one `Area3D` per slot (4 × 3 × 4 m, mask player, group `refill_zone`, meta `spawn_slot` = slot index from 0) with a translucent pad; the gas refill (EQ-07, PBZ-035, equipment.md "Gas refill zone") queries them through `MatchWorld.in_refill_zone` | `spawn_slot` |

All bodies are `StaticBody3D` on the world layer with `surface = concrete` (footsteps) and `acoustic_material` (`wall` for the perimeter, `none` elsewhere). Sunny environment: procedural sky, one shadowed sun (GAME.md: sunny only). No networked entities: the arena is static and identical on every peer (same build).

**Spawn rule:** slots are assigned by the inherited roster order (`MatchWorld.assigned_spawn`, player.md); team-sided spawns and per-round generated spawns come with the match and generation tasks. GAME.md §13: spawns are stable, free of geometry and hazards and have an accessible exit; the arena probe verifies this for the static layout.

**Match scene override (development):** `Session.match_scene_override` (user argument `--match-scene=res://…`, or set by tests) replaces `game/match_scene` only when `Product.developer_mode()`; every instance of a session must use the same scene. The e2e roles that exercise the inherited test map's doors, props and voice devices set it to `tests/fixtures/test_map/test_map.tscn`; the `play` and `auto` roles use the graybox arena (architecture.md "Maps and demonstration content").

**Tests:** `tests/probes/arena_probe.tscn` (`godot --headless --fixed-fps 60 --path . res://tests/probes/arena_probe.tscn -- --profile=dev7 --provider=none [--scene=…]`, 31 checks): one environment and sun; geometry inside the playable bounds; out-of-bounds below the floor; 8 spawn slots on the ground, clear of geometry for a standing capsule, facing the centre, inside their own refill zone; first two slots on opposite sides; every slope's angle measured by a ray (10.00°, 20.00°, 30.00°, 40.00°, slide and access 20.00°); height block tops measured; gap widths; from every spawn a character walking forward with base movement reaches within 10 m of the centre (inside the cover ring) within 20 s; PBZ-019: the host's floor ray (`WorldSync._floor_normal_at`) measures flat floor and every slope; PBZ-022: five environment features, the environment sampled at each, the host's launch-pad search, walking onto the pad launches once and lands in the arena. PBZ-035: the refill zone queries match every spawn's zone (own inside, others and 3 m ahead outside, margin, wrapping). Result: PASS (PBZ-176; 32 checks since PBZ-019, 36 since PBZ-022, 37 since PBZ-035). ENet gameplay pairs (with and without the app) and the automation group run on the arena; screenshots: STATUS "Focused tests".

**Decisions:** PBZ-176 — generated by a builder script like the inherited test map (reproducible, reviewable diffs); features carry measurable metadata so movement and equipment tests do not hard-code coordinates; the inherited test map stays the fixture for entity-heavy regression roles instead of porting them now (architecture.md); development-only scene override instead of a second project setting.
