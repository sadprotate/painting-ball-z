# Arenas and procedural generation

Actual implementation. Intended rules: GAME.md §§12–13 and PROCEDURAL_GENERATION.md. Implemented: canonical encoding and signatures, the generation descriptor with its portable seed token (PBZ-074), named deterministic random streams and stable orderings (PBZ-075), the generation pipeline with bounded retries, fallback, failure reporting and reproduction (PBZ-076), player-count-weighted size and biome selection (PBZ-077), modular terrain pieces with matching mesh and collision (PBZ-078), open, irregular and donut topologies (PBZ-079). Modular generation, validation, hazards, portals and the seed library are added by their roadmap tasks (M05, M06); until generated arenas replace it, the static graybox development arena (PBZ-176) is the match scene.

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

**Code:** `game/generation/gen_descriptor.gd` (`GenDescriptor`), `game/generation/gen_profile.gd` (`GenProfile`); configuration `BalanceConfig.generation_values()` (group "Generation": `generation_attempts`, 8 candidate attempts before the fallback, PROCEDURAL_GENERATION.md §2.3; `generation_work_budget`, PBZ-076).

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

## Random streams and stable ordering (PBZ-075)

**Purpose (PROCEDURAL_GENERATION.md §2.3, GEN-01):** every random choice the generator makes comes from a named stream derived only from the descriptor's request, so the same request builds the same arena in every process, a new draw in one subsystem never shifts another subsystem's values, and nothing depends on Godot's global RNG, an engine hash, a clock or collection order.

**Code:** `game/generation/gen_random.gd` (`GenRandom`), `game/generation/gen_streams.gd` (`GenStreams`), `game/generation/gen_order.gd` (`GenOrder`).

**Generator (`GenRandom`):** xoshiro128** (Blackman and Vigna, public domain) on 32-bit words kept in 64-bit integers; state = the first 16 bytes (four big-endian words) of a 32-byte SHA-256 key (an all-zero state becomes 1, 0, 0, 0).
- `next_u32()`; `next_float()`: [0, 1) with 53 bits from two values (`(a >> 5) · 2^26 + (b >> 6)`, divided by 2^53).
- `range_int(low, high)`: inclusive, unbiased by rejection (`2^32 − 2^32 mod span`), at most 64 rejections (probability below 2^−64; keeps the loop finite); spans above 2^32 or empty report an error and return `low`.
- `range_float`, `chance(p)` (always one float), `weighted_index(weights)` (non-positive and non-finite weights never chosen, −1 if none, always one float), `pick`, `shuffle` (Fisher–Yates from the end, one `range_int(0, i)` per position).
- `fork(label)`: a child stream keyed by SHA-256 of `pbz-fork:` + this key + label; never consumes the parent, so per-item streams (a structure, a tile) do not depend on how many values were drawn before.
- `draws` counts consumed 32-bit values (diagnostics).

**Streams (`GenStreams`):** `for_attempt(descriptor, attempt, fallback)`; a stream's key is the SHA-256 of `pbz-stream:` + request bytes (length-prefixed; `GenDescriptor.request_bytes()`, never the resolution) + attempt (LEB128) + fallback flag + name (length-prefixed UTF-8). Approved names (`NAMES`): size, biome, gravity, topology, terrain, structures, hazards, features, spawns, objectives, loot, decoration; an unknown name is reported as an error. Streams are created on first use; creation order does not matter. Every candidate attempt and the fallback have their own streams (a retry re-rolls everything, reproducibly). `draw_counts()` and `describe()` ("candidate 0 · draws: size 4, loot 4") serve diagnostics (PBZ-087).

**Stable ordering (`GenOrder`):** `sorted_keys(dictionary)` (by canonical key encoding, whatever the insertion order), `stable_sorted(items, less)` (Godot's `sort_custom` is not stable: ties keep their original position), `vector_less(a, b)` (x, y, z on millimetre-quantized values). Generation code orders collections with them before drawing over them or writing them into an arena definition.

**Rule (enforced by a unit-test scan of `game/generation/`):** no `randi`/`randf`/`randomize`/`seed`/`RandomNumberGenerator`, `hash()`, `Array.shuffle()`/`pick_random()`, `Time`, `OS.get_ticks*`, instance ids or frame counters in generation code (comments excepted). The host's random seed choice (`GenDescriptor.random_seed()`, `Crypto`) is an input, not generation.

**Tests:** unit `test_gen_streams`: xoshiro128** published reference vectors (state 1, 2, 3, 4); known-answer values for the PBZ-074 fixture descriptor (size, loot, attempt 1, fallback, a die roll sequence, a float, a fork, a shuffle) computed by an independent Python implementation of the same key derivation (identical in every process, GEN-01); independence from other streams' draws, creation order, the global RNG and the resolution; seed, players, attempt and fallback change the values; ranges inclusive and roughly uniform (6000 draws), floats in range, weights, shuffles as permutations, picks; forks deterministic and non-consuming; draw counts; canonical dictionary keys, stable sorts and quantized position order; the source scan.

**Decisions:** PBZ-075:
- xoshiro128** on 32-bit words rather than a 64-bit generator: GDScript integers are signed 64-bit, so 32-bit words never overflow and every operation is exact; the 53-bit float needs two draws.
- SHA-256 key derivation per (request, attempt, fallback, name) instead of seeding one generator and splitting it: streams are independent by construction, and adding a stream or a draw changes nothing else.
- Retries re-roll every stream (size and biome included): a candidate rejected because of its size or topology must be able to change them; the resolved attempt index makes the result reproducible.

## Generation stages, retries and failure reporting (PBZ-076)

**Purpose (PROCEDURAL_GENERATION.md §2.3 and §3, GEN-04):** one pipeline that turns a descriptor into a signed arena definition, with bounded deterministic retries, the deterministic fallback from the same seed, a clean failure when even the fallback is rejected, and reproduction of a resolved descriptor on another machine.

**Code:** `game/generation/arena_generator.gd` (`ArenaGenerator`), `gen_stage.gd` (`GenStage`), `gen_context.gd` (`GenContext`), `gen_result.gd` (`GenResult`); configuration through the generation profile (`BalanceConfig.generation_values()`: `generation_attempts` 8, `generation_work_budget` 1 000 000 work units per candidate).

**Stages:** a `GenStage` (subclass overriding `run(ctx)`, or `GenStage.of(name, callable)`) reads the descriptor and the attempt's named streams (`ctx.rng(name)`), adds plain data to `ctx.definition` and returns "" or a short rejection reason. Stages hold no state; every attempt gets a fresh `GenContext`, so nothing a rejected candidate built leaks into the next. `ArenaGenerator.standard()` lists the stages in dependency order (selection, terrain, structures, features, spawns, objectives, loot, validation); each generation task adds its stage there when implemented (selection since PBZ-077, topology since PBZ-079).

**Order of `generate(request)`:**
1. Request check (`request_error`): valid encoding, this generator version, the active generation profile (id and digest). A request that cannot be honoured fails at once, without running any stage (a saved seed of another version or profile is the seed library's decision, PBZ-090).
2. Candidates 0 … `attempts`−1: every stage in order. A rejection, an exhausted work budget (`ctx.work(units)` returns false, and the pipeline rejects the candidate even if the stage ignores it), an empty definition or one `CanonicalWriter` cannot encode (`finalize`) rejects the candidate; the rejection `{attempt, fallback, stage, reason}` (reason ≤ 160 characters) is recorded.
3. Fallback: the same stages on the fallback streams of the same request (`ctx.fallback`: stages choose their simplest valid options; the fallback layout itself is completed by PBZ-087). Its resolved descriptor records `fallback` and the number of candidates tried as its attempt.
4. Otherwise `FAILED`: `error` names the attempts and the last rejection; the descriptor stays the unresolved request; the definition is empty. The caller returns to a recoverable state; a different seed is never substituted.

**Result (`GenResult`):** `status` (GENERATED, FALLBACK, FAILED), the resolved `descriptor` (attempt, fallback flag, 16-byte signature of the definition), `definition`, `rejections`, `rejection_lines()`, `stage_runs`, `work_spent`, the accepted attempt's `stage_work`, `stream_draws` and stage `notes`, `describe()`. Player-facing texts `FALLBACK_NOTICE` and `FAILURE_NOTICE` (announced by the arena flow, PBZ-087/PBZ-089).

**Reproduction (`reproduce(resolved)`):** rebuilds only the recorded candidate (or the fallback) on a fresh context and compares the signature: a mismatch (or a rejection of the recorded candidate on this machine) is `FAILED` with both short signatures. Candidates are independent by construction (their streams depend only on the request and the attempt), so no earlier attempt needs to run. Clients and the seed library use it (PBZ-089, PBZ-090).

**Bounds:** at most `attempts` + 1 candidates, each at most `work_budget` work units in content-dependent loops; every stage loop is finite. Generation is synchronous and renders nothing (seed sweeps run headless).

**Tests:** unit `test_gen_stages`: stages in order, signed definition, resolved descriptor; deterministic retries with recorded stage and reason and nothing leaking from rejected candidates; forced exhaustion → fallback of the same seed after the configured attempts (token round trip); fallback rejected too → FAILED with every rejection and the same seed; a runaway stage stops exactly at the budget per candidate; over-budget, unencodable and empty definitions reject; invalid, other-version and other-settings requests fail without running stages; `reproduce()` runs only the recorded candidate or fallback and refuses a signature mismatch or an unresolved descriptor; attempts and budget follow the generation profile. `test_gen_descriptor`, `test_gen_streams`, `test_balance_*` unchanged.

**Decisions:** PBZ-076:
- The fallback runs the same stages with `ctx.fallback` rather than a separate builder: one code path, the same validation and signature rules; PBZ-087 completes the conservative fallback choices and the diagnostics around them.
- The work budget is a generation profile value (it can change which candidate passes), so changing it changes the profile digest and saved seeds report other settings instead of silently differing.
- Failure is a returned status, never an assertion or a loop: the caller (arena flow, PBZ-088/PBZ-089) decides how the session recovers.

## Size and biome selection (PBZ-077)

**Purpose (PROCEDURAL_GENERATION.md §3 step 1, §4.1 and §4.3, GAME.md §9, GEN-02, GEN-06):** the first stage of the standard pipeline: the arena's size class weighted by the generation player count (a weight, never a limit: a huge two-player world and a small eight-player arena stay possible), a traversal diameter within the class, and an original biome chosen independently of topology and size.

**Code:** `game/generation/stages/gen_selection_stage.gd` (`GenSelectionStage`, stage name `selection`); ids `BalanceIds.SizeClass` and `BalanceIds.Biome`; configuration (generation profile, `BalanceConfig` group "Generation"):
| Key | Default | Meaning |
| --- | --- | --- |
| `size_weights_2`, `size_weights_3_4`, `size_weights_5_6`, `size_weights_7_8` | 65/25/9/1, 40/40/17/3, 20/45/30/5, 10/30/45/15 | size class weights (small, medium, large, huge) per player-count band (PROCEDURAL_GENERATION.md §4.1) |
| `size_diameters` | 35, 55, 85, 125, 180 m | class boundaries: class *i* spans entries *i* and *i*+1 (BALANCE.md §9 trial ranges) |
| `size_diameter_step` | 0.5 m | diameters are drawn in these steps |
| `biome_weights` | 1 each | grassland (sunny Earth-like), snow, rocky, alien, cloud |
`validate()` refuses tables of the wrong length, non-positive totals, and diameters that are not positive and strictly ascending. All of these values are in `generation_values()`, so they belong to the profile digest.

**Behaviour:** band = 2, 3–4, 5–6, 7–8 players (`size_band`); class = `weighted_index` on stream `size`, diameter = `range_float` within the class on stream `size`, snapped to the step and clamped to the class; biome = `weighted_index` on stream `biome` (a separate stream: biome and size never influence each other). Stages read the profile values from `ctx.values` (set by `ArenaGenerator` from the profile the request was checked against), never from `Balance.active()` directly. Fallback: the most likely class for the band (the first on a tie), its middle diameter, grassland.

**Definition:** `size = {class: "small"|"medium"|"large"|"huge", diameter: metres}`, `biome: "grassland"|"snow"|"rocky"|"alien"|"cloud"` (stable text ids `SIZE_IDS`, `BIOME_IDS`; never enum numbers). "Floating motes", "ancient temples" and "cities" of GAME.md §9 are topology and structure families (PBZ-079–PBZ-082), not biomes; the biome is the visual and material profile (PBZ-083).

**Tests:** unit `test_gen_selection`: bands and ids; 1500 seeds per band (2, 4, 6, 8 players) through the standard pipeline: class frequencies within 4σ + 0.5 % of the table, a huge two-player and a small eight-player arena occur, diameters inside their class in steps, deterministic per seed; biomes within 3 % of uniform and at least three biomes per size class; fallback per band (small 45 m, small 45 m on the 40/40 tie, medium 70 m, large 105 m, grassland); forced weights decide; the digest changes with the tables and the step; invalid tables refused. The source scan of PBZ-075 covers `stages/`.

**Decisions:** PBZ-077:
- The size class is a probability per band and the diameter a uniform draw inside the class: simple, faithful to §4.1, and the physical meaning of a diameter is left to each topology (PBZ-079–PBZ-082 interpret it as usable extent, island spread or vertical range).
- Five biomes with equal provisional weights; the biome is chosen on its own stream so a snowy donut or a rocky floating world is as likely as any other combination (§4.3).

## Modular terrain pieces (PBZ-078)

**Purpose (PROCEDURAL_GENERATION.md §2.2, §4.2 and §15, GEN-06):** the terrain vocabulary every topology builds from: plain-data pieces in the arena definition (signable, replicable, testable without rendering) and one builder that turns them into render meshes and collision with exactly the same surfaces, so collision corresponds to visible terrain, with no invisible walls, seams or holes.

**Code:** `game/generation/terrain_kit.gd` (`TerrainKit`: piece constructors, validation, geometry), `game/arena/terrain_builder.gd` (`TerrainBuilder`: nodes).

**Pieces** (Dictionary; `pos` and `yaw` place the piece, every number quantized to 1 mm by the constructors, so a piece keeps exactly the values its signature encodes):
| Kind | Data | Shape | Collision |
| --- | --- | --- | --- |
| `box` | `size` | box centred on `pos` | `BoxShape3D` (exact) |
| `wedge` | `size` | ramp in the box: slope rising along local +Z, angle atan(size.y / size.z) | `ConvexPolygonShape3D` of its 6 vertices |
| `prism` | `points` (3–64 local x, z; either winding), `bottom`, `top` | simple polygon extruded: irregular floors, island plates, ring segments, walls | convex → `ConvexPolygonShape3D`; concave → `ConcavePolygonShape3D` of its triangles |
| `heightfield` | `nx`, `nz` (1–128 cells), `cell` (0.25–64 m), `heights` ((nx+1)(nz+1), row-major), `base` | grid centred on `pos`, skirts down to a flat base | `ConcavePolygonShape3D` of its triangles |
Every piece also has `surface` (SurfaceLibrary id: footsteps, ice), `material` (visual key, resolved by the biome profile, PBZ-083) and optionally `acoustic` (`none` or `wall`). Ids are `[a-z0-9_]`, ≤ 32 characters.

**Validation (`piece_error`, `terrain_error`):** known kind; finite position within ±2000 m; finite yaw; ids; sizes 0.05–1000 m; prisms with 3–64 finite points, height ≥ 0.05 m, no degenerate edge, an area, no self-intersection, a full triangulation; heightfields with valid grid, cell size, height count, finite heights and a base below every height; at most 4096 pieces and 400 000 triangles per terrain.

**Geometry (`local_triangles`):** the single source of a piece's surface: closed and outward-wound (Godot front faces: outward normal = (c − a) × (b − a); `_tri` orients every triangle against an outward hint). Prisms are normalized to counter-clockwise and triangulated (`Geometry2D.triangulate_polygon`); heightfields split every cell along the same diagonal, add skirts along the border and close the base with a fan over the same border points (no T-junctions). `triangles()` (arena space), `convex_points()`, `aabb()`, `triangle_count()`.

**Builder (`TerrainBuilder.build(pieces, materials)`):** returns a `Terrain` node (or null with an error for an invalid terrain): `Meshes` holds one `ArrayMesh` per material key and 64 m chunk (flat normals, shared material, culling per chunk; development colours per key until PBZ-083 supplies `materials`); `Bodies` holds one `StaticBody3D` per (surface, acoustic) pair with `surface` and `acoustic_material` meta (read by SurfaceLibrary and the inherited acoustics) and one `CollisionShape3D` per piece (`Piece<index>`). Meta `terrain_stats` (pieces, triangles, meshes, bodies, shapes). Deterministic, identical on every peer, nothing networked; instantiation in a match comes with PBZ-088.

**Measured physics note:** a ray within float error of an exactly shared edge of a rotated concave shape can slip between its two triangles in Jolt's ray test (0 of 475 misses once 0.01 mm away from the edge; none for unrotated shapes). This is an engine precision property of measure zero for gameplay rays; shape casts (character movement) are unaffected.

**Tests:** unit `test_terrain_kit`: for every kind (two boxes, a wedge, a convex hexagon, a concave L, a rotated bumpy heightfield, a clockwise square) the surface is closed with every directed edge matched once in reverse, outward-wound, and encloses the exact volume; convex hulls only where exact; quantization; refusals (size, position, NaN, ids, acoustic, polygons, heightfields, kinds, piece and triangle budgets); the builder's meshes hold every triangle, bodies per surface and acoustic, exact shape type per piece. Unit `test_terrain_collision` (physics): 200+ downward rays inside every piece hit the collision and the render mesh within 2 mm, sideways rays hit box, prism and the concave notch wall at the same point, rays through gaps and the concave notch miss both. `test_gen_streams` scan covers `terrain_kit.gd`.

**Decisions:** PBZ-078:
- Four primitive kinds cover the approved topologies (open floors, donut and perforated plates as prisms, islands, ramps, structures, smooth and rough mountains as heightfields) without per-topology mesh code; structures compose boxes, wedges and prisms.
- Collision from the same geometry rather than from a simplified proxy: exact boxes and convex hulls where the shape is convex, the render triangles otherwise; backface collision on concave shapes so thin walls block from both sides.
- Flat-shaded merged meshes per material and chunk: few draw calls and readable stylized facets; the cel-shaded biome materials of PBZ-083 replace the development colours without changing geometry.

## Topologies (PBZ-079, PBZ-080)

**Purpose (PROCEDURAL_GENERATION.md §3 steps 1–3 and §4.2, GEN-06):** the second stage of the standard pipeline: a topology family chosen by weight, built from terrain pieces at the selected diameter, with the ground surface of the selected biome. Implemented families: open, irregular, donut and islands (mountains PBZ-081, temple and city PBZ-082).

**Code:** `game/generation/stages/gen_topology_stage.gd` (`GenTopologyStage`, stage `topology`: family choice, dispatch, terrain validation, bounds), `game/generation/topology/flat_topologies.gd` (`FlatTopologies`), `game/generation/topology/island_topologies.gd` (`IslandTopologies`), `game/generation/gen_geometry.gd` (`GenGeometry`: headless ray queries over a terrain's exact triangles, terrain bounds, playable bounds); `tools/arena_map.gd` (top-down height map contact sheet of generated arenas, headless; colours span the visible top surfaces). Configuration: `topology_weights` per `BalanceIds.Topology` (open 14, irregular 12, donut 12, islands 14, soft mountains 12, rough mountains 12, temple 12, city 12; families without a builder are skipped; in the generation profile, validated).

**Definition:** `topology` = {family, family details}, `terrain` (pieces), `main_area` = {points, radius} (where the main fight is: spawn routes and objectives use it), `bounds` = {center, size} (terrain union widened 25 m sideways, 40 m up, 15 m down: knockback room, jumps, falls before elimination). The floor top is y = 0; arenas float, their edges and voids are falls (elimination: void boundary, PBZ-084). Ground surface per biome: grass, snow, rock, alien, cloud (SurfaceLibrary ids; sounds come with M09); bridges `stone`. Material keys: ground, rock (raised levels), path (ramps), structure (bridges).

**Families:**
- **open:** floor prism of radius diameter/2 with a round, oval (x × 0.65–0.9) or squarish outline and slight smooth noise; up to 5 mounds (cosine bumps 1–4 m high, radius 4–10 m, heightfields sunk 5 cm into the floor so they rise out of it) and up to 3 regular plateaus (6 or 8 sides, 1.2–3 m) with ramps, placed without overlap inside the floor's safe radius. Details: shape, mounds, plateaus, ramp_feet. Main area: the centre.
- **irregular:** strongly noisy floor (radius 0.42 × diameter, roughness 0.15–0.28) with 2–5 terraces at distinct heights (1.2, 1.9, 2.6, 3.3, 4.0 m) around it, overhanging its edge; each terrace outline is cut by a straight edge facing the centre that carries its ramp, whose foot must stand on the floor ≥ 1.5 m from its edge (otherwise the terrace is skipped). Details: terraces, ramp_feet. Main area: the centre.
- **donut:** 16–40 ring segments (prisms sharing their edges exactly) around a central void: ring width 12–20 % of the diameter (6–22 m), inner radius varying ±30 % and outer ±4 % with smooth noise, inner radius at least 6 m; optionally (void ≥ 14 m, 50 %) a central octagonal island with 1–4 radial bridges, otherwise none or one chord bridge; up to 3 raised ring plateaus along the ring with a ramp, clear of bridges. Details: segments, ring_width, void, island, bridges, plateaus, ramp_feet. Main area: eight points on the ring's centre line (and the island).
- **islands (PBZ-080, GEN-11):** floating islands over the void (`game/generation/topology/island_topologies.gd`, `IslandTopologies`). A main island at the centre (radius 0.16–0.22 × diameter, at least 5.5 m; top at y = 0; the main area) and 2–11 satellites (1.2–2 per 40 m of diameter; radius 0.07–0.13 × diameter within 3.5–16 m) spread around it in even angular slots with their far edge at 0.85–1 × the arena radius (or just clear of the main island), at least 2.5 m apart edge to edge. Each island: a rough round or oval top slab (2.5 m thick, 24 points, turned at random) over a tapered rock underside (layers at 0.72, 0.42 and 0.16 × the outline). Bridges: a spanning tree (Kruskal, shortest edge gap first, at most 40 m), never closer than 5 m to another bridge and never passing over another island; islands the tree cannot reach are left out and fewer than two islands rejects the candidate. Heights are drawn along the tree (main 0, within ±0.06 × diameter limited to 2.5–9 m), each within what its gap allows (`max_rise`: a 20° ramp plus 1.5 m of flat deck, at most 6 m). A bridge is a flat 2–4 m deck (`stone`) at the lower island's height, 4 cm below its top, with a straight ramp on the deck up to the higher island when the heights differ by more than 0.25 m (smaller differences are a step). Up to a quarter as many loop bridges as islands add alternative routes where the heights allow. Optional parkour: up to 3 stepping-stone routes across 6–30 m gaps between unbridged islands, and up to 2 motes (small islands, 2.5–4 m, 1.5–4 m above their nearest island, diameters from 50 m) reachable only by stones; stones (1–1.8 m, rock) are evenly spaced with edge gaps 1–3.2 m (aimed at 1.8–3.2 m) and steps of at most 0.9 m including onto and off the islands, calibrated to the default jump (about 7 m flat and 1.8 m high at normal gravity) and tagged by the reachability validation with the arena's actual gravity (PBZ-086). Details: islands ({center at its top, radius}), bridges ({from, to, low (deck start), high (far top), width}), loops, routes ({from, to or −1, mote or −1, stones [{center, radius}]}), motes, height_spread, ramp_feet (bridge ramp feet, on their deck). Main area: the main island.
- **Fallback:** the plain round open floor (no noise, mounds or plateaus).

**Shared rules:** every raised level has a straight ramp (20°, up to 3.5 m wide, at least 2 m) ending in the wall it climbs; overlapping helper pieces never share a coplanar top face with a floor (ramps end in walls, mounds rise out of the floor, bridges sit 4 cm below the floors they rest on): no z-fighting. Placement loops are bounded (12 tries per feature) and spend generation work. Shape parameters are named constants at the top of `flat_topologies.gd` (generator design constants: changing one changes what seeds build).

**Tests:** unit `test_gen_topology`: per family (forced by weight) 24 seeds over 2–8 players through the standard pipeline: right family, valid terrain, horizontal extent 0.75–1.3 × diameter, inside the playable bounds, ground under every main-area point, every ramp foot on the floor (headless rays, `GenGeometry`), donut voids (at least half of 24 rays through the void miss), variation (open shapes, terrace counts, ring widths) and features; default weights choose only implemented families in proportion (240 seeds, ±10 %); the fallback is the plain round open floor. Measured on the development PC: about 4–5 ms per arena for selection and topology (open 4.3, irregular 4.1, donut 5.2). Islands (PBZ-080) in the same test: ground at every island and mote top, every island joined by bridges (union of bridge ends), each bridge continuous from its deck to the far island (19 samples) and within `max_rise` of its gap, every stone route with edge gaps 1–3.5 m and steps up to 0.9 m including its ends, at least a fifth of the columns over the terrain empty; a 300-seed sweep generated every islands arena on its first candidate (3–10 islands; 265 routes, 158 motes, 52 loop bridges; about 10 ms per arena). Visual check: `tools/arena_map.gd` contact sheet of 4 seeds per family (open outlines with mounds and ramped plateaus; irregular floors with cut-edge terraces and centre-facing ramps; donuts with voids, chord or island bridges and ramped ring plateaus) reviewed. `test_gen_selection` now sweeps the selection stage alone.

**Decisions:** PBZ-079:
- Families are builders registered in `GenTopologyStage.builders()`; weights exist for every approved family from the start and unimplemented ones are skipped, so later tasks only register builders.
- Topology shape parameters are named generator constants rather than balance values: they define the algorithm (covered by the generator version), while the balance-relevant choices (size, biome, family weights) stay in the generation profile. The generator version stays 1 until the first distributed build: no seed can have been saved before it.
- Main area as a set of points with a radius: one shape for a central arena and a ring.

PBZ-080:
- Baseline connectivity of island arenas comes from bridges only (walkable at any gravity); jumps are optional parkour, so the gravity chosen later (PBZ-093) never isolates an island. Stones are sized against the default jump as generator constants rather than read from the movement balance, so movement tuning never changes what a seed builds; the reachability validation (PBZ-086) judges them with the actual movement and gravity.
- Heights follow the bridge tree within each gap's ramp allowance instead of being drawn first: every tree bridge is walkable by construction, and loop bridges are added only where the drawn heights allow.
- Bridge ramps stand on the deck against the higher island (no sloped decks: the terrain kit has no pitched pieces); undersides are stacked shrinking prisms, so no upward-facing ledge sticks out below an island.
- Computed minimum distances carry a 5 cm slack: float rounding of an exact fit rejected every placement at the minimum distance in small arenas (found during PBZ-080).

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
