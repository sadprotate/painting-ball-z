# Arenas and procedural generation

Actual implementation. Intended rules: GAME.md §§12–13 and PROCEDURAL_GENERATION.md. Seed identity, modular generation, validation, hazards, portals and the seed library are added to this document by their roadmap tasks (M05); until then it describes the static graybox development arena (PBZ-176) that M02–M04 use as the match scene.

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
