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

**Streams (`GenStreams`):** `for_attempt(descriptor, attempt, fallback)`; a stream's key is the SHA-256 of `pbz-stream:` + request bytes (length-prefixed; `GenDescriptor.request_bytes()`, never the resolution) + attempt (LEB128) + fallback flag + name (length-prefixed UTF-8). Approved names (`NAMES`): size, biome, gravity, topology, terrain, structures, hazards, features, spawns, pads (PBZ-096), platforms (PBZ-097), collapses (PBZ-098), portals (PBZ-100), objectives, loot, decoration; an unknown name is reported as an error. Streams are created on first use; creation order does not matter. Every candidate attempt and the fallback have their own streams (a retry re-rolls everything, reproducibly). `draw_counts()` and `describe()` ("candidate 0 · draws: size 4, loot 4") serve diagnostics (PBZ-087: generation reports).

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

**Stages:** a `GenStage` (subclass overriding `run(ctx)`, or `GenStage.of(name, callable)`) reads the descriptor and the attempt's named streams (`ctx.rng(name)`), adds plain data to `ctx.definition` and returns "" or a short rejection reason. Stages hold no state; every attempt gets a fresh `GenContext`, so nothing a rejected candidate built leaks into the next. `ArenaGenerator.standard()` lists the stages in dependency order (selection, terrain, structures, features, spawns, objectives, loot, validation); each generation task adds its stage there when implemented (selection since PBZ-077, topology since PBZ-079, hazards since PBZ-084, features since PBZ-094, spawns since PBZ-085, reach since PBZ-086, pads since PBZ-096, platforms since PBZ-097, collapses since PBZ-098, portals since PBZ-100).

**Order of `generate(request)`:**
1. Request check (`request_error`): valid encoding, this generator version, the active generation profile (id and digest). A request that cannot be honoured fails at once, without running any stage (a saved seed of another version or profile is the seed library's decision, PBZ-090).
2. Candidates 0 … `attempts`−1: every stage in order. A rejection, an exhausted work budget (`ctx.work(units)` returns false, and the pipeline rejects the candidate even if the stage ignores it), an empty definition or one `CanonicalWriter` cannot encode (`finalize`) rejects the candidate; the rejection `{attempt, fallback, stage, reason}` (reason ≤ 160 characters) is recorded.
3. Fallback: the same stages on the fallback streams of the same request (`ctx.fallback`: stages choose their simplest valid options; the fallback layout and diagnostics: "Rejections, fallback and diagnostics (PBZ-087)"). Its resolved descriptor records `fallback` and the number of candidates tried as its attempt.
4. Otherwise `FAILED`: `error` names the attempts and the last rejection; the descriptor stays the unresolved request; the definition is empty. The caller returns to a recoverable state; a different seed is never substituted.

**Result (`GenResult`):** `status` (GENERATED, FALLBACK, FAILED), the resolved `descriptor` (attempt, fallback flag, 16-byte signature of the definition), `definition`, `rejections`, `rejection_lines()`, `stage_runs`, `work_spent`, the accepted attempt's `stage_work`, `stream_draws` and stage `notes`, `describe()`. Player-facing texts `FALLBACK_NOTICE` and `FAILURE_NOTICE` (the host announces a fallback arena in chat, PBZ-089); timing, notices, summaries and reports since PBZ-087.

**Reproduction (`reproduce(resolved)`):** rebuilds only the recorded candidate (or the fallback) on a fresh context and compares the signature: a mismatch (or a rejection of the recorded candidate on this machine) is `FAILED` with both short signatures. Candidates are independent by construction (their streams depend only on the request and the attempt), so no earlier attempt needs to run. Clients and the seed library use it (PBZ-089, PBZ-090).

**Bounds:** at most `attempts` + 1 candidates, each at most `work_budget` work units in content-dependent loops; every stage loop is finite. Generation is synchronous and renders nothing (seed sweeps run headless).

**Tests:** unit `test_gen_stages`: stages in order, signed definition, resolved descriptor; deterministic retries with recorded stage and reason and nothing leaking from rejected candidates; forced exhaustion → fallback of the same seed after the configured attempts (token round trip); fallback rejected too → FAILED with every rejection and the same seed; a runaway stage stops exactly at the budget per candidate; over-budget, unencodable and empty definitions reject; invalid, other-version and other-settings requests fail without running stages; `reproduce()` runs only the recorded candidate or fallback and refuses a signature mismatch or an unresolved descriptor; attempts and budget follow the generation profile. `test_gen_descriptor`, `test_gen_streams`, `test_balance_*` unchanged.

**Decisions:** PBZ-076:
- The fallback runs the same stages with `ctx.fallback` rather than a separate builder: one code path, the same validation and signature rules; PBZ-087 completed the conservative fallback choices and the diagnostics around them.
- The work budget is a generation profile value (it can change which candidate passes), so changing it changes the profile digest and saved seeds report other settings instead of silently differing.
- Failure is a returned status, never an assertion or a loop: the caller decides how the session recovers (arena flow: the host gives the arena a new seed, a client receives the host's layout, PBZ-089).

## Size and biome selection (PBZ-077)

**Purpose (PROCEDURAL_GENERATION.md §3 step 1, §4.1 and §4.3, GAME.md §9, GEN-02, GEN-06):** the first stage of the standard pipeline: the arena's size class weighted by the generation player count (a weight, never a limit: a huge two-player world and a small eight-player arena stay possible), a traversal diameter within the class, and an original biome chosen independently of topology and size, and (PBZ-093) the arena's gravity multiplier (section "Gravity").

**Code:** `game/generation/stages/gen_selection_stage.gd` (`GenSelectionStage`, stage name `selection`); ids `BalanceIds.SizeClass` and `BalanceIds.Biome`; configuration (generation profile, `BalanceConfig` group "Generation"):
| Key | Default | Meaning |
| --- | --- | --- |
| `size_weights_2`, `size_weights_3_4`, `size_weights_5_6`, `size_weights_7_8` | 65/25/9/1, 40/40/17/3, 20/45/30/5, 10/30/45/15 | size class weights (small, medium, large, huge) per player-count band (PROCEDURAL_GENERATION.md §4.1) |
| `size_diameters` | 35, 55, 85, 125, 180 m | class boundaries: class *i* spans entries *i* and *i*+1 (BALANCE.md §9 trial ranges) |
| `size_diameter_step` | 0.5 m | diameters are drawn in these steps |
| `biome_weights` | 1 each | grassland (sunny Earth-like), snow, rocky, alien, cloud |
`validate()` refuses tables of the wrong length, non-positive totals, and diameters that are not positive and strictly ascending. All of these values are in `generation_values()`, so they belong to the profile digest.

**Behaviour:** band = 2, 3–4, 5–6, 7–8 players (`size_band`); class = `weighted_index` on stream `size`, diameter = `range_float` within the class on stream `size`, snapped to the step and clamped to the class; biome = `weighted_index` on stream `biome` (a separate stream: biome and size never influence each other); gravity on stream `gravity` (PBZ-093). Stages read the profile values from `ctx.values` (set by `ArenaGenerator` from the profile the request was checked against), never from `Balance.active()` directly. Fallback: the most likely class for the band (the first on a tie), its middle diameter, grassland, gravity 1.

**Definition:** `size = {class: "small"|"medium"|"large"|"huge", diameter: metres}`, `gravity` (multiplier, PBZ-093), `biome: "grassland"|"snow"|"rocky"|"alien"|"cloud"` (stable text ids `SIZE_IDS`, `BIOME_IDS`; never enum numbers). "Floating motes", "ancient temples" and "cities" of GAME.md §9 are topology and structure families (PBZ-079–PBZ-082), not biomes; the biome is the visual and material profile (PBZ-083).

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
| `heightfield` | `nx`, `nz` (1–128 cells), `cell` (0.25–64 m), `heights` ((nx+1)(nz+1), row-major), `base`, optional `mask` (PBZ-081: nx × nz bytes, 1 = cell present) | grid centred on `pos`, skirts down to a flat base; with a mask only the present cells, each closed by skirts where its neighbour is absent and a base of its own | `ConcavePolygonShape3D` of its triangles |
Every piece also has `surface` (SurfaceLibrary id: footsteps, ice), `material` (visual key, resolved by the biome profile, PBZ-083) and optionally `acoustic` (`none` or `wall`). Ids are `[a-z0-9_]`, ≤ 32 characters.

**Validation (`piece_error`, `terrain_error`):** known kind; finite position within ±2000 m; finite yaw; ids; sizes 0.05–1000 m; prisms with 3–64 finite points, height ≥ 0.05 m, no degenerate edge, an area, no self-intersection, a full triangulation; heightfields with valid grid, cell size, height count, finite heights and a base below every height, and a mask (if any) of nx × nz values 0 or 1 with at least one present cell and no two cells touching only at a corner (the surface would not be a manifold); at most 4096 pieces and 400 000 triangles per terrain.

**Geometry (`local_triangles`):** the single source of a piece's surface: closed and outward-wound (Godot front faces: outward normal = (c − a) × (b − a); `_tri` orients every triangle against an outward hint). Prisms are normalized to counter-clockwise and triangulated (`Geometry2D.triangulate_polygon`); heightfields split every cell along the same diagonal, add skirts along the border and close the base with a fan over the same border points (no T-junctions); masked heightfields give every present cell its two top triangles, two base triangles and a skirt on each side without a present neighbour. `triangles()` (arena space), `convex_points()`, `aabb()`, `triangle_count()`.

**Builder (`TerrainBuilder.build(pieces, materials)`):** returns a `Terrain` node (or null with an error for an invalid terrain): `Meshes` holds one `ArrayMesh` per material key and 64 m chunk (flat normals, shared material, culling per chunk; `materials` = `ArenaLook.materials(biome)`, the biome's toon materials (PBZ-083, presentation.md); development colours only for keys a caller leaves out); `Bodies` holds one `StaticBody3D` per (surface, acoustic) pair with `surface` and `acoustic_material` meta (read by SurfaceLibrary and the inherited acoustics) and one `CollisionShape3D` per piece (`Piece<index>`). Meta `terrain_stats` (pieces, triangles, meshes, bodies, shapes). Deterministic, identical on every peer, nothing networked; instantiated in matches by `GeneratedArena` (PBZ-088). Terrain meshes also render on `RENDER_LAYER` (1 << 18), which ground decals target (PBZ-088).

**Measured physics note:** a ray within float error of an exactly shared edge of a rotated concave shape can slip between its two triangles in Jolt's ray test (0 of 475 misses once 0.01 mm away from the edge; none for unrotated shapes). This is an engine precision property of measure zero for gameplay rays; shape casts (character movement) are unaffected.

**Tests:** unit `test_terrain_kit`: for every kind (two boxes, a wedge, a convex hexagon, a concave L, a rotated bumpy heightfield, a clockwise square, a rotated masked heightfield with a hole, PBZ-081) the surface is closed with every directed edge matched once in reverse, outward-wound, and encloses the exact volume; convex hulls only where exact; quantization; refusals (size, position, NaN, ids, acoustic, polygons, heightfields, masks of the wrong size, corner-only contacts, no cell or values other than 0 and 1, kinds, piece and triangle budgets); the builder's meshes hold every triangle, bodies per surface and acoustic, exact shape type per piece. Unit `test_terrain_collision` (physics): 200+ downward rays inside every piece hit the collision and the render mesh within 2 mm, sideways rays hit box, prism and the concave notch wall at the same point, rays through gaps, the concave notch and the masked heightfield's hole miss both. `test_gen_streams` scan covers `terrain_kit.gd`.

**Decisions:** PBZ-078:
- Four primitive kinds cover the approved topologies (open floors, donut and perforated plates as prisms, islands, ramps, structures, smooth and rough mountains as heightfields) without per-topology mesh code; structures compose boxes, wedges and prisms.
- Collision from the same geometry rather than from a simplified proxy: exact boxes and convex hulls where the shape is convex, the render triangles otherwise; backface collision on concave shapes so thin walls block from both sides.
- Flat-shaded merged meshes per material and chunk: few draw calls and readable stylized facets; the cel-shaded biome materials of PBZ-083 (presentation.md) replace the development colours without changing geometry.

## Topologies (PBZ-079, PBZ-080, PBZ-081, PBZ-082)

**Purpose (PROCEDURAL_GENERATION.md §3 steps 1–3 and §4.2, GEN-06):** the second stage of the standard pipeline: a topology family chosen by weight, built from terrain pieces at the selected diameter, with the ground surface of the selected biome. Implemented families: all eight approved ones (open, irregular, donut, islands, soft and rough mountains, temple, city); the perforated floor of PROCEDURAL_GENERATION.md §4.2 is a variant of the open family.

**Code:** `game/generation/stages/gen_topology_stage.gd` (`GenTopologyStage`, stage `topology`: family choice, dispatch, terrain validation, bounds), `game/generation/topology/flat_topologies.gd` (`FlatTopologies`), `game/generation/topology/island_topologies.gd` (`IslandTopologies`), `game/generation/topology/mountain_topologies.gd` (`MountainTopologies`), `game/generation/topology/structure_kit.gd` (`StructureKit`: masked flat floors, connectivity-preserving hole cutting, step stairs, walls with doorways, pillars, cover pieces), `game/generation/topology/structure_topologies.gd` (`StructureTopologies`: temple, city, perforated floor, scattered cover), `game/generation/gen_geometry.gd` (`GenGeometry`: headless ray queries over a terrain's exact triangles with the piece of each hit, terrain bounds, outward face normals from the winding, lowest walkable surface, playable bounds); `tools/arena_map.gd` (top-down height map contact sheet of generated arenas, headless; colours span the visible top surfaces; `--look=auto|<biome>` draws the biome's toon palette preview instead, PBZ-083, presentation.md; lava pools in orange and `--lava-chance=<0..1>` to force them for review, PBZ-084; spawn slots as cyan squares with a dark centre, PBZ-085; `--reach=1` route tags, PBZ-086). Configuration: `topology_weights` per `BalanceIds.Topology` (open 14, irregular 12, donut 12, islands 14, soft mountains 12, rough mountains 12, temple 12, city 12; families without a builder are skipped; in the generation profile, validated).

**Definition:** `topology` = {family, family details}, `terrain` (pieces), `main_area` = {points, radius} (where the main fight is: spawn routes and objectives use it), `bounds` = {center, size}: the environmental death boundary (PBZ-084, "Hazards and the void boundary"): the terrain union widened 25 m sideways (knockback room) and 40 m up (jumps), its floor 15 m below the lowest walkable surface. The floor top is y = 0; arenas float, their edges and voids are falls. The built terrain's horizontal extent must lie within `EXTENT_RANGE` (0.75–1.3) × the diameter, otherwise the candidate is rejected (PBZ-084). Ground surface per biome: grass, snow, rock, alien, cloud (SurfaceLibrary ids; sounds come with M09); bridges `stone`. Material keys: ground, rock (raised levels), path (ramps), structure (bridges, buildings, walls, pillars, roofs, stairs), accent (cover pieces and cars).

**Families:**
- **open:** floor prism of radius diameter/2 with a round, oval (x × 0.65–0.9) or squarish outline and slight smooth noise; up to 5 mounds (cosine bumps 1–4 m high, radius 4–10 m, heightfields sunk 5 cm into the floor so they rise out of it) and up to 3 regular plateaus (6 or 8 sides, 1.2–3 m) with ramps, placed without overlap inside the floor's safe radius. Perforated (PBZ-082, 40 %): instead of the prism, a masked flat floor over the outline's cells (diameter / 48, 1–2.5 m) with distributed round holes (1–2 per 15 m of diameter, 2–14, radius 1.5–4.5 m and at least 1.2 cells, 2 m inside the outline, none within the main area plus 2 m), each cut only if the floor stays one region; mounds, plateaus and cover keep clear of the holes. Cover (PBZ-082, 70 %): 0.5–1.5 pieces per 15 m of diameter. Details: shape, mounds, plateaus, ramp_feet, holes ({center (at a removed cell), radius}), cover. Main area: the centre.
- **irregular:** strongly noisy floor (radius 0.42 × diameter, roughness 0.15–0.28) with 2–5 terraces at distinct heights (1.2, 1.9, 2.6, 3.3, 4.0 m) around it, overhanging its edge; each terrace outline is cut by a straight edge facing the centre that carries its ramp, whose foot must stand on the floor ≥ 1.5 m from its edge (otherwise the terrace is skipped). Details: terraces, ramp_feet. Main area: the centre.
- **donut:** 16–40 ring segments (prisms sharing their edges exactly) around a central void: ring width 12–20 % of the diameter (6–22 m), inner radius varying ±30 % and outer ±4 % with smooth noise, inner radius at least 6 m; optionally (void ≥ 14 m, 50 %) a central octagonal island with 1–4 radial bridges, otherwise none or one chord bridge; up to 3 raised ring plateaus along the ring with a ramp, clear of bridges. Details: segments, ring_width, void, island, bridges, plateaus, ramp_feet. Main area: eight points on the ring's centre line (and the island).
- **soft_mountains and rough_mountains (PBZ-081, GEN-11):** mountain worlds (`game/generation/topology/mountain_topologies.gd`, `MountainTopologies`) on one masked heightfield: a rough round or oval outline (48 points, roughness 0.07, ovals 30 %, turned at random) cut into square cells (diameter / 64, 1–3 m; cells whose centre lies inside, corner-only contacts filled, only the region connected to the centre kept). The relief stays under a cone falling at 26° to zero at the outline (smooth minimum over 2 m), so slopes run out to a low edge over the void; the heightfield is 3 m thick below its lowest point. The whole relief is then scaled down, if needed, until its steepest triangle is within the family's slope limit (soft 36°, rough 32°; the controller walks up to 46°): every heightfield surface is walkable, so the main area is reachable from everywhere by basic movement. `surface_height()` gives the exact triangulated height; `max_slope()`, `slope_share()` and `grid_of()` serve tests and tools.
  - **soft:** 3–9 smooth hills (cos² bumps, radius 0.14–0.3 × diameter, height 0.22–0.5 × radius, at most 28 m) in a basin (a ring around a central valley), peak (one central mountain, radius 0.3–0.42 × diameter) or rolling layout, over a gentle swell (0.4–1.2 m, wavelengths 18–45 m). At least a quarter of the surface must be 10° or steeper for crouched downhill sliding (`SOFT_MIN_SLIDE_SHARE`; otherwise the candidate is rejected, about 1 % of candidates). Details: layout, hills, relief, slide_share, cell, slope_limit. Main area: near the centre on the surface.
  - **rough:** lower rugged hills (radius 0.1–0.22 × diameter, height 0.15–0.35 × radius) over the swell and a short rugged ripple (0.3–0.8 m, 5–10 m). Pads flatten the ground (blended back over 0.06 × diameter, 3–6 m): from 60 m a central main-area pad (0.08 × diameter, at least 4 m), and one under each mesa and its ramp. Mesas: 1–7 (0.8–1.6 per 40 m) placed along a random direction between the main pad and the outline (the pad circle must lie inside the outline: ovals use their long axis); 2–4 irregular rock tiers (radius 0.05–0.09 × diameter within 3.5–10 m): the first 1.2–2.2 m high with a straight cut edge facing the centre that carries its ramp, each higher one 1–1.5 m up (a single jump at the default jump), shrunk to 0.6–0.8 and shifted while leaving a ledge of at least 1.2 m. Spire chains (optional parkour perches, GEN-11): 0–2 chains of 3–5 rock spires (radius 0.8–1.3 m, edge gaps 1.4–2.6 m, gently curving), the first 0.8–1.2 m above the highest ground under it, each next 0.4–1 m higher; a chain stops where a spire would not stand 0.6 m clear of the ground (fewer than three: none). Details: hills, relief, cell, slope_limit, mesas ({center (pad level), tiers (top heights), summit (top tier centre)}), spires (chains of {center (top), radius}), ramp_feet. Main area: the central pad (or near the centre on the surface).
- **islands (PBZ-080, GEN-11):** floating islands over the void (`game/generation/topology/island_topologies.gd`, `IslandTopologies`). A main island at the centre (radius 0.16–0.22 × diameter, at least 5.5 m; top at y = 0; the main area) and 2–11 satellites (1.2–2 per 40 m of diameter; radius 0.07–0.13 × diameter within 3.5–16 m) spread around it in even angular slots with their far edge at 0.85–1 × the arena radius (or just clear of the main island), at least 2.5 m apart edge to edge. Each island: a rough round or oval top slab (2.5 m thick, 24 points, turned at random) over a tapered rock underside (layers at 0.72, 0.42 and 0.16 × the outline). Bridges: a spanning tree (Kruskal, shortest edge gap first, at most 40 m), never closer than 5 m to another bridge and never passing over another island; islands the tree cannot reach are left out and fewer than two islands rejects the candidate. Heights are drawn along the tree (main 0, within ±0.06 × diameter limited to 2.5–9 m), each within what its gap allows (`max_rise`: a 20° ramp plus 1.5 m of flat deck, at most 6 m). A bridge is a flat 2–4 m deck (`stone`) at the lower island's height, 4 cm below its top, with a straight ramp on the deck up to the higher island when the heights differ by more than 0.25 m (smaller differences are a step). Up to a quarter as many loop bridges as islands add alternative routes where the heights allow. Optional parkour: up to 3 stepping-stone routes across 6–30 m gaps between unbridged islands, and up to 2 motes (small islands, 2.5–4 m, 1.5–4 m above their nearest island, diameters from 50 m) reachable only by stones; stones (1–1.8 m, rock) are evenly spaced with edge gaps 1–3.2 m (aimed at 1.8–3.2 m) and steps of at most 0.9 m including onto and off the islands, calibrated to the default jump (about 7 m flat and 1.8 m high at normal gravity) and tagged by the reachability validation with the arena's actual gravity (PBZ-086). Details: islands ({center at its top, radius}), bridges ({from, to, low (deck start), high (far top), width}), loops, routes ({from, to or −1, mote or −1, stones [{center, radius}]}), motes, height_spread, ramp_feet (bridge ramp feet, on their deck). Main area: the main island.
- **temple (PBZ-082, GEN-06):** a square compound (`game/generation/topology/structure_topologies.gd`, `StructureTopologies`, from `StructureKit` pieces) on one masked flat floor: an odd number of modules (3–13 per side, 8–11 m, about 0.85 × diameter including the terrace) and a 2-cell walkway (terrace) around them. The centre module (3 × 3 from 9 modules) is the courtyard; the others are open (3), pillared halls (3), walled chambers (2.5) or pits (1, the middle 2 × 2 cells removed, rim kept). Halls and chambers carry a 0.5 m roof slab 4.5–5.5 m up (merged per row), on pillars (0.8–1.2 m) at every corner of a roofed module. Chambers have walls (0.5 m) between their pillars: a doorway (2.6–3.4 m wide, 3 m high) on every inner edge and on half of the outer ones (onto the terrace), none where stairs climb against them; solid walls are then opened, next to the reachable region, until every module is reachable from the courtyard (a sealed module rejects the candidate). Up to half the module count (1–4) of open modules next to a roofed one become stairs: real steps (risers at most 0.3 m, treads 0.32–0.45 m on a 2 mm grid, 2.4–3.2 m wide) ending at the roof slab's edge. Cover (crates, low walls, barriers, broken pillars; `accent`) in the courtyard and open modules. Details: modules, module, roof (slab top), layout (one letter per module: c courtyard, o open, h hall, r chamber, p pit, s stairs), closed (solid wall edges), doors, pits, stairs ({foot, top, roof}), cover. Main area: the courtyard.
- **city (PBZ-082, GEN-06):** a grid of blocks and streets on one masked flat floor, streets all around: an odd number of blocks per side (3–9; the count drops while the floor grid would exceed 128 cells), blocks about 12–20 m and streets 5–8 m adapted to 0.9 × diameter (blocks under 10 m narrow the streets down to 4 m first; at least 6 m). The centre block is a plaza; the others hold buildings (6), parks (1.5) or nothing (void blocks, 0.6, kept only if the floor stays connected). Building blocks split into 1, 2 or 4 lots (blocks of at least 14 m), each a building set back 0.4–1 m of 1–4 floors (3.5 m each); 30 % of buildings with 2+ floors have a ground-floor passage (3.2 × 3.2 m tunnel) through their middle (interior shortcut). Rooftop bridges (2–3 m, 40 %) join equally high buildings facing each other across a street. Half the buildings get roof access along a facade on the block edge, never across a passage exit or under a bridge: stairs (2 m wide, 0.32 m treads) or, for one floor, a 20° ramp (2.5 m wide); the inner side reaches 5 cm into the building. Sinkholes (0–3) cut 2–4 cells long and up to 3 of a street's 4 cells wide at one side of a street segment, so a lane always remains. Cover: cars (1.9 × 1.6 × 4.2 m, `accent`) or cover pieces in one lane of 45 % of street segments (none beside a sinkhole), 1–3 pieces in the plaza and parks. Details: blocks, block, street, layout (b buildings, k park, v void, c plaza), buildings ({center at the roof, size}), passages ({center, axis, length}), access ({kind, foot, top, roof}), bridges ({from, to, deck, width}), sinkholes, cover. Main area: the plaza.
- **Fallback:** the plain round open floor (no noise, mounds or plateaus).

**Shared rules:** every raised level has a straight ramp (20°, up to 3.5 m wide, at least 2 m) ending in the wall it climbs; overlapping helper pieces never share a coplanar top face with a floor (ramps end in walls, mounds rise out of the floor, bridges sit 4 cm below the floors they rest on): no z-fighting. Placement loops are bounded (12 tries per feature) and spend generation work. Shape parameters are named constants at the top of `flat_topologies.gd` (generator design constants: changing one changes what seeds build).

**Tests:** unit `test_gen_topology`: per family (forced by weight) 24 seeds over 2–8 players through the standard pipeline: right family, valid terrain, horizontal extent within `EXTENT_RANGE` × diameter, held by the bounds with the void floor in place (`GenHazardStage.boundary_error`), ground under every main-area point, every ramp foot on the floor (headless rays, `GenGeometry`), donut voids (at least half of 24 rays through the void miss), variation (open shapes, terrace counts, ring widths) and features; default weights choose only implemented families in proportion (240 seeds, ±10 %); the fallback is the plain round open floor. Measured on the development PC: about 4–5 ms per arena for selection and topology (open 4.3, irregular 4.1, donut 5.2). Islands (PBZ-080) in the same test: ground at every island and mote top, every island joined by bridges (union of bridge ends), each bridge continuous from its deck to the far island (19 samples) and within `max_rise` of its gap, every stone route with edge gaps 1–3.5 m and steps up to 0.9 m including its ends, at least a fifth of the columns over the terrain empty; a 300-seed sweep generated every islands arena on its first candidate (3–10 islands; 265 routes, 158 motes, 52 loop bridges; about 10 ms per arena). Mountains (PBZ-081) in the same test: the masked heightfield within the slope limit; soft: slide share at least `SOFT_MIN_SLIDE_SHARE` at `SLIDE_SLOPE_DEG`, relief at least 0.04 × diameter, `surface_height()` equal to the ray-traced ground (5 mm) at 12 points; rough: at least one mesa, ground at every mesa summit and spire top, tier rises within `TIER_RISE`, spire gaps and rises within their ranges. 200-seed sweeps per family: soft all generated (2 candidates retried as too flat; slide share median 0.56, minimum 0.26; relief median 0.11 × diameter; about 38 ms per arena); rough all generated on their first candidate, 1–6 mesas each, 163 spire chains; about 45 ms per arena. Structures (PBZ-082) in the same test: the masked floor one connected region and every pit, sinkhole and perforation hole open; temple: every module reachable from the courtyard on the geometry (some chest-height crossing of each module edge without a hit; the terrace joins open outer edges), every stairs climb from the floor rising at most a step per 0.25 m sample to the roof, and the roof slab beyond it; city: roof stairs and ramps climbable the same way to their roof, rooftop bridges continuous (9 samples), passages clear at 1.5 m through their building with floor under them. 120-seed sweeps per family (2–8 players): temples, cities and open floors all generated on their first candidate with no problem; temples 3–13 modules (extent 0.81–0.91 × diameter), 279 stairs, 506 pits; cities 3–7 blocks (0.87–0.97 × diameter), 1745 buildings, 321 roof accesses, 153 bridges, 305 passages, 187 sinkholes; 50 perforated open floors with 357 holes; about 47 ms per temple, 51 ms per city, 20 ms per open arena. Visual check: `tools/arena_map.gd` contact sheet of 4 seeds per family (open outlines with mounds and ramped plateaus; irregular floors with cut-edge terraces and centre-facing ramps; donuts with voids, chord or island bridges and ramped ring plateaus; PBZ-082: temples with terrace, roofs, pits and stairs, cities with blocks, bridges and sinkholes, perforated open floors) reviewed. `test_gen_selection` now sweeps the selection stage alone.

**Decisions:** PBZ-084:
- The size contract (extent 0.75–1.3 × diameter) is enforced by the topology stage for every family instead of only by the test: an island cluster that loses its unbridgeable satellites can end up too small (3 of 24 test seeds once the profile digest changed the streams), and a rejected candidate costs one retry (about 3 % of island arenas).
- Clipped terrace outlines drop corners closer than 15 cm (`FlatTopologies.clean_ring`, shared with the mountain tiers): about 15 % of irregular candidates were rejected as degenerate prisms and retried; now none.
- The spire check samples 13 mm off the spire's centre: a segment exactly through a diagonal of the top cap's triangulation slipped between its triangles and hit the spire's own bottom face (a probe artefact, the spire was whole).

PBZ-082:
- Structures stand on one masked flat floor (the PBZ-081 mask) rather than tiles: holes, pits, void blocks and sinkholes are absent cells, and every cut goes through `StructureKit.try_remove`, which refuses any cut that splits the floor or leaves corner-only contacts, so the floor stays one walkable region by construction.
- Temple access is guaranteed on the layout (a module graph opened until every module is reachable from the courtyard) and checked independently on the geometry by the test; a city keeps a whole lane on every street, and roof access, bridges, passages and street cover exclude each other where they would block one another (found during PBZ-082: stairs ran under a bridge).
- Stairs are real steps, not ramps: treads on a 2 mm grid and feet on the 1 mm grid keep consecutive steps sharing their faces exactly after quantization (a sweep found sub-millimetre slits between steps).
- The perforated floor is a variant of the open family rather than a ninth weighted family, keeping the approved family list and its configuration; small cities narrow their streets before shrinking blocks, and temples choose a module count whose module size fits its range (both found by size sweeps).

PBZ-079:
- Families are builders registered in `GenTopologyStage.builders()`; weights exist for every approved family from the start and unimplemented ones are skipped, so later tasks only register builders.
- Topology shape parameters are named generator constants rather than balance values: they define the algorithm (covered by the generator version), while the balance-relevant choices (size, biome, family weights) stay in the generation profile. The generator version stays 1 until the first distributed build: no seed can have been saved before it.
- Main area as a set of points with a radius: one shape for a central arena and a ring.

PBZ-081:
- Mountain worlds are one masked heightfield (a mask added to the terrain kit) rather than tiles or overlapping hills: one seamless collision shape with no internal skirts or seams, any outline, and holes available for later families.
- Walkability by construction: the relief is scaled down globally to the family's slope limit (linear, so pads stay flat), so baseline access never depends on a route search; parkour comes from separate pieces (mesa tiers, spires). A rim cone replaces a multiplicative edge fade, which made hills near the rim fall steeply and the global scale then flattened the whole world (found during PBZ-081).
- Soft worlds that end up too flat to slide are rejected rather than repaired, keeping the family's purpose a checked property; the bounded candidate retries absorb it (about 1 %).
- Mesas sit on flattened pads, and their placement samples a distance along a random direction between the main pad and the outline: uniform disc sampling almost never hit the narrow ring that fits a mesa in medium and oval worlds (10–15 % of rough worlds had none, found during PBZ-081). Shrunk and cut tier outlines drop points closer than 15 cm (degenerate-edge rejections).

PBZ-080:
- Baseline connectivity of island arenas comes from bridges only (walkable at any gravity); jumps are optional parkour, so the arena's gravity (PBZ-093) never isolates an island. Stones are sized against the default jump as generator constants rather than read from the movement balance, so movement tuning never changes what a seed builds; the reachability validation (PBZ-086) judges them with the actual movement and gravity.
- Heights follow the bridge tree within each gap's ramp allowance instead of being drawn first: every tree bridge is walkable by construction, and loop bridges are added only where the drawn heights allow.
- Bridge ramps stand on the deck against the higher island (no sloped decks: the terrain kit has no pitched pieces); undersides are stacked shrinking prisms, so no upward-facing ledge sticks out below an island.
- Computed minimum distances carry a 5 cm slack: float rounding of an exact fit rejected every placement at the minimum distance in small arenas (found during PBZ-080).

## Hazards and the void boundary (PBZ-084)

**Purpose (PROCEDURAL_GENERATION.md §2.2 "environmental death boundaries, hazard definitions", §3 step 4 and §6 "Floating islands, holes, cliffs" and "Lava / lethal surfaces", GAME.md §5.6 and §9.2, GEN-05, CMB-16):** every arena has one clear environmental death boundary, and some arenas lethal surfaces, as deterministic data placed after the terrain. Runtime resolution of lava contact and its attribution: combat.md "Lethal hazards" (PBZ-099, through `GeneratedArena.lethal_hazard`); the arena instantiation that hands the boundary to `MatchWorld` and builds the lava's look is PBZ-088 (presentation PBZ-180).

**Code:** `game/generation/stages/gen_hazard_stage.gd` (`GenHazardStage`, stage `hazards`, stream `hazards`; third in `ArenaGenerator.standard()`), `game/generation/hazard_kit.gd` (`HazardKit`: records, validation, lethal volume and distance queries, shared by later placement stages and the runtime), `GenGeometry.lowest_walkable`, `playable_bounds`, `bounds_aabb`, `piece_of_face`. Configuration: `lava_chance` (0.35) and `lava_max_pools` (4) in BalanceConfig (generation profile, validated; BALANCE.md §9).

**Void boundary:** `bounds` (topology stage, `GenGeometry.playable_bounds`) are the elimination boundary, with `MatchWorld.classify` semantics (PBZ-025): below the floor or beside the bounds is the void (a gameplay elimination, Combat's `void` cause with last-opposing-hitter attribution, PBZ-049), above is open sky, beyond ±10 km invalid (technical recovery). The floor lies `VOID_DEPTH` (15 m) below the lowest walkable surface (lowest point of any face whose outward normal is within about 45° of vertical, `WALKABLE_NORMAL_Y` 0.7), so every fall off an edge, through a hole, pit, sinkhole or donut void, or between islands lasts at least that drop and ends at the same depth, whatever hangs below (island undersides and mountain skirts may reach below the floor). Sideways 25 m beyond the terrain, 40 m headroom. Measured: falls of 15 m (floor-level families; ramp wedges sink 5 cm into the floor, so their floors sit at −15.05) to about 23 m from the lowest ground of mountains and islands, where the old terrain-bottom rule gave 17–38 m. The stage rejects a candidate whose bounds do not hold the terrain or whose floor is misplaced (`boundary_error`).

**Lethal surfaces (`hazards`, always written, possibly empty):** with `lava_chance` the arena gets lava; then a target of 1 to min(1 + diameter / 30 m, `lava_max_pools`) pools, each tried at up to 24 random sites (fork `lava <n>` of stream `hazards`): radius 2.5 m to 0.07 × diameter (at most 8 m); footprint a star-shaped 10-gon (angles jittered by 0.3 of a step, radii 0.72–1 × radius). A site is accepted when its centre and every 1 m grid point within radius + 2 m and 16 points on that circle are the topmost surface, level (normal within 2.6° of vertical, height within 2 cm of the centre) and natural ground (material key `ground`: never roofs, structures, paths, ramps, rock tiers or cover), so the pool lies on a floor with a flat walkable ring of 2 m around it (a way around always exists, no lava over a hole), and (PBZ-094) no solid piece (box, wedge or prism) rising above that floor comes within radius + 2 m (`GenHazardStage.obstacles`, `clear_of_obstacles`: exact footprints, because the 1 m samples can miss anything thinner than a metre: a parked city car 0.8 m deep once reached 1 m into a pool between two sample rows); clear of the main area (main radius + pool radius + 3 m from every main point), of the earlier pools (radii + 4 m) and of every access point in the topology record (ramp feet, stair and roof-access feet and tops, bridge ends, stones: pool radius + 3 m); and the pools together cover at most 10 % of the arena's disc. A pool without a site is skipped (an arena may have fewer pools or none); the fallback places none. Records (`HazardKit.lava`): `id` "lava0", "lava1", … in placement order (stable, unique), `kind` "lava", `center` (y = surface, 5 cm above the ground: no z-fighting), `points` (world x/z polygon), `depth` (0.5 m). **Lethal volume:** the footprint prism from the surface − depth to the surface + `LETHAL_HEIGHT` (0.3 m): feet inside eliminate (`HazardKit.contains`, `lethal_at`); the surface has no collision (players stand on the ground under it; paintballs hit that ground). Purely seed-derived: no mutable state, nothing to replicate or recover beyond the definition (PROCEDURAL_GENERATION.md §6). Later stages keep spawns, refill zones, objectives and loot off lava with `HazardKit.horizontal_distance` (PBZ-085 onward).

**Measured (120-seed sweep per family, default profile, development PC):** every arena generated; arenas with lava: open 32, irregular 33, city 18, islands 13, temple 4, donut 2, soft and rough mountains 0 (no flat natural ground; donut rings, temple modules and island tops are mostly main area or near access points); hazard stage 16–85 work units per arena, generation 5–77 ms per arena as before. With `lava_chance` 1 and 6 pools: open 19/20 arenas with lava (32 pools), irregular 18/20, city 8/20, islands 4/20.

**Tests:** unit `test_gen_hazards`: 20 seeds per family with lava forced (chance 1, up to 6 pools): the void floor `VOID_DEPTH` below the lowest walkable surface (−15 to −15.1 for floor-level families), `MatchWorld.classify` inside above the main-area ground and in the open sky, void just below the floor and beside the bounds, inside just above the floor; valid records with ids in order; under every 0.5 m point of each footprint level natural ground at the pool's level, lethal there; a walkable ring 1 m beyond each footprint, not lethal; clear of the main area, access points and each other; total area within the share; sites found on open floors (≥ 15/20), irregular (≥ 12/20), city (≥ 4/20) and donut, island and temple arenas together (≥ 5); the same request places the same hazards (signature equal); default density over 120 mixed arenas between 4 and 42 with lava (since PBZ-086; 40 arenas between 3 and 28 failed about once in five re-rolls of the sample), at most `lava_max_pools` each; the fallback places none; missing configuration and a misplaced floor reject the candidate; record validation (kind, simple polygon, finite centre, unique ids); the lethal volume's vertical and horizontal limits, area and distances; `lava_chance` changes the profile digest and out-of-range values are refused. `test_gen_topology` now checks the bounds with `boundary_error`. Visual: `tools/arena_map.gd --look=auto --lava-chance=1` contact sheet (open, irregular, city, islands, temple; 5 seeds) reviewed: pools on floors, streets and island tops, clear of ramps, plazas and courts.

**Decisions:** PBZ-084:
- The playable bounds are the death boundary (one source for `MatchWorld`, projectiles and the overview), with their floor a fixed depth below the lowest walkable surface rather than below the lowest piece: every ring-out falls the same visible 15 m before the elimination instead of up to 38 m past island undersides, and a later void presentation (cloud layer or abyss, PBZ-180) has one height to show.
- Lava only on level natural ground with a walkable ring: no lava on roofs, rock tiers or structures, never over a hole, never a dead end; mountain valleys get no lava lakes (their sliding slopes into lava would make the soft family's purpose a trap). Lava lakes filling basins are a possible extension if playtests want more hazards (HUMAN TEST REQUIRED).
- Lava density (`lava_chance`, `lava_max_pools`) is a balance value in the generation profile; pool geometry constants are generator constants (generator version), as for topologies.
- Lethal volumes are data with exact semantics (prism, 0.3 m above the surface) shared by generator and runtime through `HazardKit`, so spawn and objective placement can avoid exactly what kills.

**Outstanding checks:** the GPU look of the lava and void mist (PBZ-180, presentation.md "Environment art"), hazard density and pool size: HUMAN TEST REQUIRED.

## Ice and water (PBZ-094)

**Purpose (PROCEDURAL_GENERATION.md §3 step 4 and §6 "Ice" and "Water", GAME.md §9.2, GEN-08, MOV-10):** generated arenas get slippery ice sheets and walk-in water basins as seed-derived features, using the movement physics of PBZ-022. They change how players move, never whether they can: no feature blocks a route, traps anyone or touches a spawn station.

**Code:**
- `game/generation/stages/gen_feature_stage.gd` (`GenFeatureStage`, stage `features`, stream `features`; fourth in `ArenaGenerator.standard()`, after hazards and before spawns).
- `game/generation/feature_kit.gd` (`FeatureKit`): records, validation and geometry queries, shared by the spawn stage, the arena and the later placement stages.
- `GeneratedArena` builds the water volumes. `GenHazardStage.level_natural_ground` is the site test shared with lava.

**Configuration** (generation profile, `BalanceConfig` group "Generation", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `ice_chance` | 0.25 | chance that an arena has ice sheets at all |
| `ice_snow_chance` | 0.7 | the same in the snow biome |
| `ice_max_patches` | 3 | most sheets in one arena |
| `water_chance` | 0.3 | chance that an arena has water basins at all |
| `water_max_pools` | 2 | most basins in one arena |

Shapes and clearances are generator constants (generator version), as for lava.

**Placement (`GenFeatureStage`):**
- **Draws.** The stream decides whether there is water and ice, then how many: 1 to min(1 + diameter / 45 m, `water_max_pools`) basins and 1 to min(1 + diameter / 30 m, `ice_max_patches`) sheets. Each feature then gets up to `TRIES` 24 sites on its own fork of the stream (`water <n>`, `ice <n>`). Basins are placed first because they need the most room; since PBZ-095, wind zones and fans come between basins and ice ("Wind and fans"). A feature that finds no site is skipped, so an arena may get fewer or none. The fallback places none.
- **Site test.** The whole footprint plus a margin (basins 0.5 m, sheets 0.5 m) must be level natural ground at one height. That is the topmost surface, normal within 2.6° of vertical, height within 2 cm, material `ground`: never roofs, structures, paths, ramps or rock tiers. Every feature keeps `FEATURE_GAP` 3 m beyond the reach of lava and of the other features, and 3 m beyond its own reach from every access point (ramp feet, stair and bridge ends). Basins also stay 3 m beyond the main area. Ice may lie in the main area.
- **Ice sheet.** A jittered star of 10 corners, radius 2.5 m up to 0.08 × diameter (at most 9 m). All sheets together cover at most 15 % of the arena's disc. The record is {`id` "ice<k>", `kind` "ice", `center` (y = the top), `points` (world x/z)}. Its terrain piece is a prism from 5 cm below to 5 cm above the ground, surface `ice` (slippery: ground acceleration and braking × `ice_friction_factor`), material `ice`. Collision, footsteps and the look come from the terrain like every surface. The 5 cm edge never trips a walking character.
- **Water basin.**
  - Shape: an inner rectangle 4.5–7 m (local x) × 3.5–6 m, turned at random.
  - Rim: a stone rim 0.9 m high and 0.6 m wide (four boxes, surface `stone`, material `structure`).
  - Steps: on both short sides, two steps 0.3 m high, 0.75 m deep and 2 m wide outside, and two more inside.
  - Water: 0.8 m deep.
  - Record: {`id` "water<k>", `kind` "water", `center` (y = the floor), `size` (inner width, depth, inner length), `yaw`}.
  - Access: three 0.3 m risers from the ground to the rim top, within the controller's 0.35 m step height. A basin is entered and left by walking at every gravity, and its floor is part of the main area's walking component.
- **Checks.** The pieces are appended to `terrain`, and the stage re-checks the terrain limits and the void boundary.

**Spawns:** every spawn site keeps `FEATURE_CLEARANCE` 2 m beyond each feature's reach (basins counted with their rim and steps), so nobody respawns on ice, in water or on a rim, or (PBZ-095) in wind or on a fan (`GenSpawnStage`).

**Runtime:**
- `GeneratedArena` (node "Features") builds one `WaterVolume` per basin, with the box of `FeatureKit.water_transform` on the environment layer and its toon water surface with ripples and edge foam (PBZ-180, presentation.md "Environment art").
- `MovementEnvironment.sample` treats it like every water area (PBZ-022), for the owner's simulation and for the host's check alike. In water the gait and accelerations are × `water_movement_factor`; drag, the sink limit and swim jumps apply. There is no drowning and no damage.
- Ice works through the terrain's surface meta, read by `MovementEnvironment.surface_below`.
- Everything is static map content: it is in the signed definition, generated identically or received with the host's layout, and has no mutable state, replication or recovery of its own.
- `definition_error` refuses malformed `features`. A definition without the key counts as having none.

**Measured** (at PBZ-094; PBZ-095's density values changed the profile digest and so every arena: current figures in "Wind and fans"):
- Default profile, mixed families, seeds 1–150 (2–8 players): water in 15 arenas (18 basins), ice in 42 (60 sheets); 18 of the 30 snow arenas have ice. Water is rarer than its chance (0.3) because basins need the most flat room outside the main area.
- Ice and water forced on, 12 seeds per family: every arena generated without fallback. Basins open 11, irregular 4, islands 4, temple 2, city 2, donut 1, soft and rough mountains 0; sheets open 18, irregular 20, donut 22, islands 19, city 16, temple 11, rough mountains 3 (plateaus), soft mountains 0.
- `tools/gen_sweep.gd --seeds=300` (default profile, mixed): 300 generated, no fallback or failure, 5 rejected candidates; time per arena mean 295 ms, 95th percentile 805 ms, worst 1.93 s (seed 252); features work 108 units per arena (budget 1 000 000). Generation now also includes gravity and features: the PBZ-087 figure (mean 228 ms) predates both.

**Tests:**
- Unit `test_gen_features`:
  - the densities are in the generation profile, and out-of-range values are refused;
  - ice and water (since PBZ-095 also wind and fans) forced on, 5 arenas per family (2–8 players): every arena generates. The records are valid with ids in order, and each record's pieces are in the terrain (ice: surface and material `ice`). The clearances from lava, other features, access points, the main area (basins) and spawn stations hold. Every basin floor is in the main area's walking component. Generation is deterministic. Totals at PBZ-094: { water 13, ice 49 } over 40 arenas;
  - chance 0 and the fallback place none;
  - 8 malformed lists are refused, and a definition holding them is not built;
  - `in_water` and `on_ice` queries;
  - built arenas: one water volume per basin, with its box, sampled as water on the floor and dry above the rim; ice sheets slippery at their record's height; the ground beside a spawn dry and not slippery.
- Probe `tests/probes/feature_probe.tscn` (regression `features_course`, `--fixed-fps 60`): a real scripted character in a generated open arena (ice and water forced on). At 1× and 2.5× gravity the character walks from the flat margin over the steps and rim (highest point 0.91 m) into the water, crosses the floor at exactly the water gait (5.20 m/s) and walks out the far side, without jumping. Braking from 4 m/s slides 0.65 m on an ice sheet against 0.09 m on the ground beside a spawn, and it walks onto the sheet and off its far side.

**Decisions:** PBZ-094:
- **Basins, not floating water.** Water is a stone-rimmed basin on flat ground with steps rather than a sunken pond (topologies cannot cut their floors after the fact) or a free-standing block of water (not finished-looking, ART_DIRECTION.md §6). The steps make it walkable at every gravity. The 0.8 m depth reaches the movement sample point (0.5 m above the feet) on the floor.
- **Flat ground only.** Features sit on flat natural ground only, so ice on slopes and water in mountain valleys are not generated. Mountain worlds therefore rarely get features (rough mountains: a few sheets on plateaus). Readable controls on ice (PROCEDURAL_GENERATION.md §6) are kept, and every site is tested the same way as lava.
- **Ice in the main area.** Ice may lie in the main area (it changes how players fight, not whether they can reach it). Basins stay out of it, so the common fighting area stays open.
- **Spawn stations.** Spawn stations keep clear of every feature (respawning onto ice or into water would cost control during the 3 s protection).
- **Densities.** The densities are provisional generation-profile values, with more ice in snow arenas (ART_DIRECTION.md: ice kits for snowy worlds).

**Outstanding:**
- The water look is done (PBZ-180); splashes and sounds (M09 audio).
- Routes over the features' tags for objectives and loot (later M06 tasks).
- Feel of ice and water in play: HUMAN TEST REQUIRED.
- Real EOS: HUMAN TEST REQUIRED.

## Wind and fans (PBZ-095)

**Purpose (PROCEDURAL_GENERATION.md §6 "Wind" and "Fans", GAME.md §9.2, GEN-08, MOV-10):** generated arenas get local wind zones (a directional push on players) and fans (an updraft that boosts jumps, a launch opportunity) as seed-derived features of the features stage, using the `ForceVolume` physics of PBZ-022. Wind is a local zone, not weather (GAME.md: no weather or global modifiers). Both act on players only, never on paintballs.

**Code:** `GenFeatureStage` (constants `WIND_*`, `FAN_*`, `fans_suit`, `fan_piece`, `feature_pieces`, `feature_ground`, `site_reach`); `FeatureKit` (`wind`, `fan`, `AIRFLOW`, `airflow_transform`, `airflow_direction`, `airflow_local_direction`, `in_airflow`); `GeneratedArena._airflow_node` and `arena_airflow`.

**Configuration** (generation profile, `BalanceConfig` group "Generation", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `wind_chance` | 0.25 | chance that an arena has wind zones at all |
| `wind_max_zones` | 2 | most wind zones in one arena |
| `fan_chance` | 0.3 | chance that an arena has fans at all |
| `fan_max_units` | 3 | most fans in one arena |
| `fan_acceleration_range` | 3–10 m/s² | strengths of wind and fans (BALANCE.md §3.2; now part of the generation profile as `force_range` and validated: finite, 0 < minimum ≤ maximum ≤ 100) |

**Placement (`GenFeatureStage`):**
- **Order and draws.** Water basins, then wind zones, then fans, then ice sheets (largest first). The stream draws whether there is wind and whether there are fans after the PBZ-094 draws, then 1 to min(1 + diameter / 50 m, `wind_max_zones`) zones and 1 to min(1 + diameter / 35 m, `fan_max_units`) fans. Each gets up to 24 sites on its own fork (`wind <n>`, `fan <n>`). A feature without a site is skipped; the fallback places none.
- **Site test.** The same as for basins: the footprint plus a margin (wind 2 m, fans 1 m) is level natural ground at one height. No solid piece stands on or over it within the site reach (`GenHazardStage.obstacles`: so nothing hangs over an updraft or a zone). It keeps the feature gap from lava and the other features, and the access clearance. Wind zones and fans may lie in the main area.
- **Wind zone.** A rectangle 5–9 m wide (local x) and 8–14 m long (local z, the airflow's axis), 4 m high, turned at random. It blows along its local −z with a strength of lerp(minimum, maximum, share) of `fan_acceleration_range`, share drawn in 0–0.6 (3–7.2 m/s² by default). Record {`id` "wind<k>", `kind` "wind", `center` (y = the ground), `size` (width, height, length), `yaw`, `strength`}. It has no terrain pieces.
- **Fan.** A square housing 2.5 m wide and 0.25 m high (a step up, under the controller's 0.35 m step height; surface `metal`, material `accent`), with an updraft column of the same footprint 8 m high above it.
  - Strength: clamp(arena gravity × share, `fan_acceleration_range`), share drawn in 0.45–0.6. A fan is therefore always weaker than gravity: it never lifts a standing player and nobody is trapped (walking off the housing leaves it). A jump in the updraft rises to jump_speed² / (2 (g − strength)), 1.8–2.5 times an ordinary jump.
  - Gravity: `fans_suit` allows fans only where the clamped strength stays between 0.3 and 0.6 × the arena's gravity. With the default range and table that is ×0.5, ×1 and ×1.5. At ×0.1 the weakest fan (3 m/s²) would lift everyone; at ×2.5 the strongest (10 m/s²) barely helps a jump.
  - Record {`id` "fan<k>", `kind` "fan", `center` (y = the housing top, where the updraft starts), `size` (side, updraft height, side), `yaw`, `strength`}.

**Spawns:** spawn stations keep `FEATURE_CLEARANCE` 2 m beyond each zone's and fan's reach, like every feature: nobody respawns in wind or on a fan.

**Runtime:**
- `GeneratedArena` builds one `ForceVolume` per record ("Wind_<id>", "Fan_<id>"). It has the record's box (`airflow_transform`), local direction (FORWARD or UP), strength and kind (presentation). The look (PBZ-180, presentation.md "Environment art"): streaks flowing with the air through the box ("Airflow"); wind zones also get three chevron strips on the ground running downwind ("Arrow<k>"), fans a turning rotor at their base ("Rotor").
- `MovementEnvironment.sample` sums the acceleration for the owner's simulation and the host's check alike (PBZ-022):
  - horizontal airflow always (ground braking cancels most of it when standing);
  - vertical airflow in the air or when it exceeds gravity (never, for generated fans).
- The host's speed and rise envelopes already include the airflow at the previous and claimed positions (movement.md "Arena gravity and environment"). Static map content: no mutable state, no replication or recovery of its own.

**Measured:**
- Default profile, mixed families, seeds 1–150 (2–8 players): wind in 11 arenas (15 zones), fans in 26 (49 fans: 18 arenas at ×1, 5 at ×1.5, 3 at ×0.5, none at ×0.1 or ×2.5), ice in 38 (68 sheets), water in 7 (7 basins); 12 of the 36 snow arenas have ice. Ice now comes last and shares the flat ground with wind and fans; the drop in water (7 against 15 at PBZ-094) is the new profile digest reshuffling every arena (basins still come first).
- All four kinds forced on, 12 seeds per family: every arena generated without fallback. Wind open 10, irregular 7, donut 5, islands 5, city 4, temple, soft and rough mountains 0; fans open 22, donut 20, irregular 17, temple 17, city 16, islands 15, rough mountains 3, soft mountains 0.
- `tools/gen_sweep.gd --seeds=300` (default profile, mixed): 300 generated, no fallback or failure, 2 rejected candidates (topology); features work 175 units per arena (108 at PBZ-094; budget 1 000 000). Time per arena mean 563 ms, 95th percentile 1.59 s, worst 3.46 s, measured while the PC was also running a game. A same-load comparison of 60 seeds against the PBZ-094 commit gave 497–498 ms (old) against 466–491 ms (new): no regression; the PBZ-094 figure (295 ms) was taken on an idle machine.

**Tests:**
- Unit `test_gen_features` (extended):
  - densities and `force_range` are in the generation profile; out-of-range densities and an inverted range are refused;
  - `fans_suit` holds exactly for ×0.5, ×1 and ×1.5;
  - all four kinds forced on, 5 arenas per family: no fans at an unsuitable gravity. Fan housing tops are at the record's height and a step above the ground, with strength at most 0.6 × gravity; wind strengths are within their share. The ids, pieces, clearances, obstacle checks and determinism of PBZ-094 hold. Totals: { fan 43, ice 30, water 9, wind 9 } over 40 arenas;
  - 12 malformed lists are refused (zero, nonfinite or missing strength, an updraft over 20 m, …);
  - `in_airflow` and `airflow_direction` queries;
  - built arena: one ForceVolume per zone and fan with the record's kind, sampled with exactly the record's (clamped) acceleration inside and nothing above. Each fan housing is solid at its record's height, and spawn 0 is calm.
- Probe `feature_probe` (regression `features_course`), second arena (open, 1×, wind and fans forced on): standing on a fan housing (8.46 m/s² at 18 m/s² gravity) the character is never lifted (0.000 m); a jump in the updraft peaks at 3.42 m (expected 3.35 m, ordinary 1.78 m) and lands; walking off the housing it stands on the ground outside the updraft. Standing in a 6.05 m/s² wind zone it drifts 0.20 m in 2 s; a jump (0.90 s in the air) is carried 2.59 m downwind and lands at 5.55 m/s downwind; walking upwind it crosses the whole 10.5 m zone.

**Decisions:** PBZ-095:
- **Fans boost jumps, they do not lift.** At the 18 m/s² base gravity the configured range (≤ 10 m/s²) cannot lift anyone at ×1 anyway. Tying the strength to a share of gravity keeps a fan's effect similar across gravities and guarantees an easy exit. Fans are left out where they would lift everyone or barely help, rather than widening the balance range.
- **Wind on flat open ground.** Wind zones lie on level natural ground with a 2 m margin, so wind never acts across a gap or ledge. It cannot invalidate the jump routes the reach stage proved, and walking upwind always works (the probe crosses a zone against the wind). A jump inside a zone is carried a few metres; air control can counter it.
- **Air features may lie in the main area.** Like ice, they change how players fight there.
- **Densities and shares.** The densities and the wind and fan shares are provisional generation values (BALANCE.md §9).

**Outstanding:**
- The wind and fan look is done (PBZ-180); their sounds (M09 audio).
- Feel of wind and fans in play: HUMAN TEST REQUIRED.
- Host acceptance of generated airflow is covered by the shared sampling and the PBZ-022 ENet test on the graybox. A real client crossing a generated zone over ENet and real EOS: HUMAN TEST REQUIRED.

## Spawn slots and refill stations (PBZ-085)

**Purpose (PROCEDURAL_GENERATION.md §3 step 5 and §8 "Spawn and refill contract", GAME.md §7.2, §9.3 and §11, GEN-05, EQ-07):** every generated arena gets fixed spawn slots, chosen when the arena is generated and kept for all respawns of the round, each with a gas refill station and a respawn view, on stable ground clear of lava and geometry, with a base-movement exit to the main combat area. Handing them to `MatchWorld` (spawn markers, refill zones, the respawn countdown camera) is the arena instantiation, PBZ-088; full reachability validation and parkour tagging reuse the walk grid in PBZ-086.

**Code:** `game/generation/stages/gen_spawn_stage.gd` (`GenSpawnStage`, stage `spawns`, stream `spawns`; fifth in `ArenaGenerator.standard()`), `game/generation/gen_walk_grid.gd` (`GenWalkGrid`: walking surfaces and their connectivity, headless; shared by later placement and validation stages), `GenGeometry.outward_normal`, `lowest_walkable_y`; `tools/arena_map.gd` draws the slots (cyan squares with a dark centre). Generator design constants at the top of both scripts (generator version); no balance value.

**Walk grid (`GenWalkGrid.build(terrain, hazards, ctx)`):** square columns of `CELL` 0.5 m over the terrain's bounds (at most 512 per side). Each column is followed down the exact triangles face by face (up to 16 hits): every piece kind is solid along a vertical line from its top surface to its flat bottom, so a top face met inside or touching a solid only extends it, and a surface counts only where the column is outside every piece (no floor inside a wall, pillar or rock under a roof); an underside ends the solid and becomes the ceiling of the next surface down. Each column thus holds its surface layers from the top down (a street under a bridge, a hall floor under its roof), each with height, outward normal (from the triangle winding: Godot's ray hit normal faces the ray and says nothing about the face) and ceiling (INF = open sky). A layer is usable when walkable (normal within 45°, `WALK_NORMAL_Y`), with `HEADROOM` 1.9 m to stand (player 1.8 m) and outside every lethal volume (`HazardKit` semantics, the prisms precomputed once). Usable layers of 4-neighbour columns are joined when their heights differ by at most `RISE` 0.6 m under a shared clearance of `HEADROOM`: a step or hop base movement manages both ways at every arena gravity (the jump still rises about 0.7 m at 2.5×; step height 0.35 m), so the connectivity is gravity-independent. Components are labelled breadth-first in layer order (rows, then layers top down): deterministic; the labelling also records each usable layer's edge bits (EDGE: a 4-neighbour column holds no layer joined to it; VOID: a 4-neighbour column is empty or off the grid) and each component's mean x/z for the route graph (PBZ-086). Work: one unit per column and per 256 labelled layers.

**Slots (`spawns`):**
- **Access:** only layers of the component holding the most usable layers within the main area (`main_component`); none: the candidate is rejected ("main area not walkable"). So every slot's way out to the main area and back to its refill station needs no upgrade, teammate, jump route or portal.
- **Sites:** open-sky top layers on a lattice of every 4th column (2 m), with a centre normal within about 20° (`SITE_NORMAL_Y` 0.94) and a pad of radius `SPAWN_PAD` 1.5 m whose columns are all open-sky top layers of the same component within `PAD_RISE` 0.3 m of it (the standing capsule touches no wall, cover or edge: only open sky lies above a top surface), at least `LAVA_CLEARANCE` 4 m from every lava footprint. Sites at main radius + `MAIN_GAP` 2 m or more are preferred.
- **Order:** a random first site (preferred ones when any), then farthest-point order with a per-site jitter of up to 1.5 m (an integer hash of a salt drawn from the stream), in passes: preferred sites at `SPACING` 6 m, any at 6 m, then the same at `MIN_SPACING` 4.5 m, up to `SLOTS` = `Session.SPAWN_COUNT` (8). Slot k is the k-th choice, so the first n roster players (spawn index = roster order at match launch, compact) get the n most spread slots. Fewer slots than max(players, 2) rejects the candidate.
- **Record:** {`id` "spawn<k>", `slot` k, `position` (ground + `LIFT` 5 cm), `yaw` (Godot forward −Z toward the nearest main-area point), `refill` {center, size `REFILL_SIZE` 4 × 3 × 4 m, from 0.3 m below the pad to 2.7 m above it: the whole pad inside, the graybox arena's station size}, `view`} quantized like the terrain. `view`: the respawn countdown camera (GAME.md §11), 4.5 m behind and 2.5 m above the character, turned in 45° steps until no ground lies under it within 1 m and the line of sight to the chest is clear both ways; straight above (6 m) as the last resort. Purely seed-derived: nothing to replicate or recover beyond the definition.

**Measured (60-seed sweep per family, 8 players, default profile, development PC):** every arena generated; 8 slots in every arena except islands (8 in 54, 6 in 3, 5 in 2, 4 in 1, always at least the generation player count; 4 island candidates rejected and retried); temple retries 0 (a first top-surface-only grid lost hall floors under roofs and rejected about 10 % of temple candidates). Generation now costs 97–282 ms per arena on average by family (worst about 1.3 s, temple), the walk grid about twice the bare ray queries (the first version took up to 1.7 s per spawn stage before the per-face tables, precomputed lethal volumes and incremental farthest-point order): generation belongs in the loading phase (PBZ-088).

**Tests:** unit `test_gen_spawns`: walk grid on a synthetic layout (exact layer lists: a roof over a usable floor joined to the main area, nothing inside its pillar, no headroom under a low overhang, a 0.5 m step joined, a 1 m block apart, lava unusable); `SLOTS` equals `Session.SPAWN_COUNT`; per family 8 seeds over 2–8 players with lava more likely (0.6): slot count and naming, gentle ground under every slot, open sky above, a standing capsule clear at 0.3, 1.0 and 1.7 m, off and away from lava, inside the bounds (`MatchWorld.classify`), inside its own refill station with no overlapping stations, a clear respawn view, facing the main area, at least `MIN_SPACING` apart, and a walking route to the main area found by an independent search and re-checked step by step on the geometry (ground, headroom, no lethal volume, rises within `RISE`); the same request places the same slots. Terrain-only tests (`test_gen_topology`, `test_gen_hazards`, `test_arena_look`) run selection, topology and hazards only (`_terrain_generator`), keeping their time. Visual: `tools/arena_map.gd` contact sheet (open, islands, soft and rough mountains, temple, city; 5 seeds, 8 players) reviewed: slots spread around the edges, on island tops, mountain flanks, temple terraces and city streets, none on lava or roofs.

**Decisions:** PBZ-085:
- A layered walk grid over the exact triangles instead of a navigation mesh: headless, deterministic, cheap enough per candidate, and the same model serves reachability (PBZ-086) and objective and loot placement; the walking rules (`RISE`, `HEADROOM`) are conservative so a route the grid finds is walkable at every gravity.
- Spawns only on open-sky top surfaces: never under a roof or bridge (no trapped or hidden spawns, a clear respawn view), and the pad rule keeps the capsule clear of walls and edges without separate collision probes.
- Spawn order by farthest point from a random start rather than per-team or symmetric layouts: no strict fairness mandate (GAME.md §9.3), any player count gets the most spread prefix, and team changes keep their slot (owner decision, 2026-12-07).
- Refill stations are the spawn pad itself (4 × 4 m around the slot, like the graybox arena): touching it refills, no interaction (GAME.md §7.2); stations never overlap, so each player refills only at their own.

**Outstanding checks:** spawning and refill in generated arenas verified in the PBZ-088 e2e pair; the respawn view's presentation (PBZ-139); reachability beyond spawns and parkour tagging (PBZ-086); spawn spread, distances and fairness feel: HUMAN TEST REQUIRED.

## Reachability and route tags (PBZ-086)

**Purpose (PROCEDURAL_GENERATION.md §5 "Validate routes with actual baseline movement under the selected gravity", §8, §9 "Build a graph or equivalent validation model representing usable surfaces and movement transitions", GEN-05, GEN-11):** prove that every spawn exits to the main fighting area and that the usable arena is connected for starting players, reject arenas with traps, and tag every walkable region with the easiest movement that reaches it (accessibility tags for diagnostics and for objective and parkour loot placement, PBZ-10x). Tags are not gameplay restrictions.

**Code:** `game/generation/gen_reach.gd` (`GenReach`: movement model, transitions, route modes), `game/generation/stages/gen_reach_stage.gd` (`GenReachStage`, stage `reach`, no random stream; sixth in `ArenaGenerator.standard()`), `BalanceConfig.reach_movement()` (the movement values in the generation profile, `movement`), `GenContext.cache` (per-candidate derived data: the spawn stage's walk grid and the reach graph, never part of the definition; the pad stage, PBZ-096, and the platform stage, PBZ-097, read both), `GenWalkGrid.layer_edge` and `component_center` (computed while labelling); `tools/arena_map.gd --reach=1 [--gravity=<m>]` colours top surfaces by tag. The player probe's "reach model" lanes check the model against the real character.

**Regions and transitions:** regions are the walk grid's components of at least `MIN_CELLS` 4 usable layers (1 m²; smaller ones are cover tops, posts and slivers) plus the main component (the main region: where every spawn lies). Inside a region the player walks. Between regions, boundary points (layers with a 4-neighbour column holding no layer joined to them, thinned to one per region and 1 m square) are paired within `MAX_REACH` 8 m (spatial buckets of 2 m, nearest buckets first); a pair is a transition of the easiest mode whose ballistic reach covers its rise and horizontal distance at the arena's gravity, if a box-shaped flight path (up from the takeoff to head height above the higher end, across at chest height, down onto the landing) misses every terrain triangle. Per ordered region pair the easiest mode found is kept; up to 16 blocked paths per pair and 2 per point and target region are tried before giving up. PBZ-104: a landing under a ceiling lower than the flight's top, or a takeoff under one, is skipped before the path check and counts as no blocked path ("Routes through portals"). Falls count as transitions (no fall damage). PBZ-104: with portals, walking through a portal is a transition of mode walk ("Routes through portals").

**Movement model (`GenReach.mode_table`, `reach_of`):** from `movement` (move speed 8 m/s, base gravity 18 m/s², jump 8 m/s, dodge 9 m/s; maximum 3 jumps at 10.12 m/s and 3 dodges of 13.32 m/s) at gravity × the arena's multiplier: height = jumps × v² / 2g, usable to `HEIGHT_MARGIN` 0.85 of it; flight time = jumps × v / g + √(2 (height − rise) / g); reach = horizontal speed × flight × `DISTANCE_MARGIN` 0.75, at most 8 m. Modes: **baseline** one running jump at the gait (every player); **skilled** one running jump with one air dodge (momentum and timing, no upgrade); **upgrade** the purchasable maximum. At 1×: baseline climbs 1.51 m and clears 5.33 m on the flat; skilled clears 8 m (the search radius); upgrade climbs 7.25 m. At 2.5×: 0.60 m and 2.13 m; skilled 4.53 m; upgrade climbs 2.90 m. At 0.1× baseline climbs 15.1 m and clears 8 m. Verified against the real character (player probe, 60 fps): at 1× and 2.5× the baseline gap, the skilled gap and the baseline ledge at the model's distance are all cleared with room to spare (baseline gap 5.33 m: landed 7.08 m beyond the edge; ledge 1.51 m at 3.70 m: landed at 4.95 m; at 2.5× ledge 0.60 m at 1.48 m: landed at 2.02 m).

**Route modes and tags:** breadth-first searches from the main region per mode (easiest first) give each region the easiest mode there (`reach_mode`) and back (`return_mode`), where a route's mode is its hardest transition. Tag = walk (main region), otherwise the harder of the two, or none. A region is **escapable** with a route back at skilled or easier, or a void edge (a 4-neighbour column is empty: falling off is an environmental death and a respawn, never a trap).

**Stage checks (`GenReachStage`, rejections):** every spawn on a usable open-sky top layer of the main region within its refill station (`spawn_error`: an independent check of the spawn contract on the same model); no region of `TRAP_CELLS` 8 (2 m²) or more without an escape (a player dropped or knocked there could not return without an upgrade); the main region holds at least `MIN_MAIN_SHARE` 0.5 of the usable surface; more than `MAX_REGIONS` 2048 regions is too fragmented to validate. The arena gravity is the definition's `gravity` multiplier (selection stage, PBZ-093), so every arena is validated at its own gravity.

**Definition (`reach`):** {`gravity`, `regions`: [{`id` "r<k>", `tag` (walk, baseline, skilled, upgrade, none), `point` (the region's layer nearest its mean), `cells`}] for regions of at least `TAG_CELLS` 16 cells (4 m², at most 128, region order), `shares`: cumulative share of the usable surface {main, baseline, skilled, upgrade}}. Seed-derived like the rest of the definition; rebuilding it from the terrain, hazards, main area and spawns alone gives the same record. The terrain here is the one the stage saw, without the pieces added after it: pads and, since PBZ-100, portal frames ("Portals"). Arenas with portals also get a `routes` record of the finished arena (PBZ-104, "Routes through portals").

**Measured (16 seeds per family at 1×, development PC):** reach analysis 5–38 ms per arena (temple 26, city 38; the first version took up to 113 ms before boundary flags moved into the walk grid's labelling and the pair tables became flat arrays); regions per arena: 1 (irregular, donut, soft mountains: one walking component) to 23 (city); no trap at 1× or 0.1× gravity, one 2 m² city trap at 2.5× in 128 arenas; main share 0.73–1 (city lowest: roofs reachable only with upgrades). Tags at 1×: island stones and mesa tops baseline, most city roofs upgrade or none; at 2.5× stones become skilled or upgrade and tall roofs none. Full pipeline, 60 seeds per family over 2–8 players: all 480 generated; 5 rejected candidates (islands extent 3, soft mountains too flat 1, a 2 m² city trap 1: a niche beside a 1.6 m car, which the model's 1.51 m baseline climb cannot leave); 141–333 ms per arena on average by family (open 215, city 333), worst 1.34 s (temple, city).

**Tests:** unit `test_gen_reach`: model values (flat, dodge, ledge, drop, radius limits; 2.5× and 0.1×) and the purchasable maximum in the generation profile; a synthetic layout (20 m floor, 1.2 m and 3 m blocks, 12 m spire, islands across 2.5 m and 6 m gaps) tagged exactly at 1×, 2.5× and 0.1× gravity, every region escapable; a courtyard walled in 3 m high is upgrade-only and a trap; flight paths over open floor clear, through a wall blocked; the stage passes the open layout with its record, rejects the trap, a spawn without a walking exit and a cornered main area, and reads the arena gravity; 4 generated arenas per family pass, their record rebuilt from the definition alone is identical, listed regions valid, no trap, every spawn on the main region (2.5× traps reported). `player_probe` lanes "reach model × 1.0/2.5" (6 checks). Visual: `tools/arena_map.gd --reach=1` sheets at 1× and 2.5× (open, islands, rough mountains, temple, city; 5 seeds) reviewed.

**Decisions:** PBZ-086:
- Route validation on a region graph of the walk grid with a conservative ballistic model instead of simulating the character: headless and fast enough for every candidate, verified against the real character at the gravity extremes; the margins (0.85 height, 0.75 distance, box-shaped flight paths, cell-centre distances) leave room for imperfect players.
- Mandatory access stays walking (spawns in the main region, PBZ-085), so no required route depends on a jump; jumps only tag optional regions and decide whether a region traps.
- A void edge counts as an escape: falling off respawns the player, which the arena already allows everywhere; trap rejection targets enclosed pits and courtyards.
- The movement values the model assumes are part of the generation profile: retuning movement changes which candidate passes, so saved seeds then report other settings instead of silently differing.
- Tags for regions reachable only with upgrades or not at all are kept, not rejected: GAME.md asks for difficult optional spaces and no uniformly accessible maps.

**Outstanding checks:** objective and loot placement using the tags (PBZ-105 onward); routes through portals: PBZ-104 ("Routes through portals"); routes over moving platforms, pads and fans stay out of the model (their stages validate their own landings); in-game traversal feel and whether the tags match what players find hard: HUMAN TEST REQUIRED.

## Launch pads (PBZ-096)

**Purpose (PROCEDURAL_GENERATION.md §6 "Launch pads: propel players in configured direction; validate destinations for mandatory routes", GAME.md §9.2, GEN-08, MOV-10):** generated arenas get directional launch pads that throw players along a precomputed ballistic arc onto a validated landing area. The landing is preferably a roof, ledge or island, an otherwise harder route, and never a place without a way back. Pads use the `LaunchPad` physics of PBZ-022: the velocity is replaced once per entry, so the flight does not depend on how the player arrived.

**Code:**
- `game/generation/stages/gen_pad_stage.gd` (`GenPadStage`, stage `pads`, stream `pads`; seventh in `ArenaGenerator.standard()`, after reach). It provides `solve_launch`, `descent_time`, `flight_clear`, `landing_area_ok`, `landing_regions`, `landing_layer`, `pad_piece` and `pad_reach`.
- `FeatureKit` (`pad`, `pad_transform`, `flight_point`, `MAX_LAUNCH`).
- `GenFeatureStage.site_of` and `rect_level` (the shared site test, now public); `GeneratedArena._pad_node`.
- `GenStreams.NAMES` gains `pads`: one more independent stream, which shifts no other stream.

**Configuration** (generation profile, `BalanceConfig` group "Generation", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `pad_chance` | 0.35 | chance that an arena has launch pads at all |
| `pad_max_units` | 2 | most pads in one arena |
| `launch_pad_speed_range` | 12–22 m/s | launch speeds (BALANCE.md §3.2; now part of the generation profile as `pad_speed_range` and validated: finite, 0 < minimum ≤ maximum ≤ 100) |

**Placement (`GenPadStage`):**
- **Draws.** Whether there are pads, then 1 to min(1 + diameter / 40 m, `pad_max_units`). Each pad gets up to 16 sites on its own fork (`pad <n>`). A pad without a site and destination is skipped; the fallback places none.
- **Site.** The fan test (`rect_level`): level natural ground under the pad's reach plus 1 m, clear of lava, the other features, access points and raised pieces. It must also be on the main region, so everyone walks to it, 3 m beyond the pad's reach from every spawn and clear of earlier pads' landing areas.
- **Destination.** Per site, up to 12 points off the main region are tried first: a random point around a random eligible region's representative point. Eligible regions have at least 16 cells (4 m²) and a route back to the main region at SKILLED or easier (GenReach `return_mode`), so a pad never leads to a place that can only be left by dying. Then up to 12 points on the main region, 8–40 m away. A point needs:
  - a usable open-sky top layer;
  - 8–40 m horizontal distance;
  - a landing area of 1.5 m radius on the same component within 0.3 m of its height, open to the sky (`landing_area_ok`);
  - 2 m + the landing radius from lava, each feature's reach + 1.5 m + the landing radius, and 4 m from every spawn.
- **Launch.** `solve_launch` aims from the pad's top at the landing point under the arena's gravity (base × multiplier). The speed is 1.12 × the least speed that reaches it, raised to the range minimum and refused above the maximum. The flatter arc is tried first, then the steeper one. An arc lifting less than `LaunchPad.MIN_LIFT` is refused, so the pad never alters it at runtime. The velocity is quantized like every record value.
- **Flight check (`flight_clear`).** Segments every 0.5 m along the arc are checked against every terrain triangle: at the feet, chest and head on the centre line, and at the feet and chest half a trigger (0.8 m) to either side, because a character may enter the trigger anywhere. The check runs until the arc comes down to 0.4 m above the landing height (the flat landing area covers the rest). The head stays 5 m below the bounds' top (out of bounds is elimination), and the flight lasts at most 20 s.
- **Record and piece.**
  - Record {`id` "pad<k>", `kind` "pad", `center` (y = the pad's top), `size` (trigger 1.6 × 1.0 × 1.6 m), `yaw` (local −z toward the target), `launch` (world velocity), `target` (landing point at the feet), `region` (reach region id of the landing area)}.
  - Piece: a 2 m square, 0.1 m high box (a step; surface `metal`, material `accent`).
  - The pads' pieces are appended after the walk grid and reach graph were built from the terrain. A step-high box on main-region ground changes no region, and later placement stages keep clear of features.

**Runtime:**
- `GeneratedArena` builds one `LaunchPad` per record ("Pad_<id>"): the trigger box, direction = the record's launch in the pad's frame, speed = its length.
- The look (PBZ-180): a metal pad with a glowing core, chevrons ("Arrow") running toward the target and a pulsing target ring ("Landing") at the landing point.
- Entering the trigger replaces the velocity once per entry and emits `launched` (PBZ-022). The flight is predictable: a character entering anywhere in the trigger lands within the trigger's half side of the target.
- The host's existing pad search (`WorldSync._pad_launch_near`, `MovementEnvironment.pads_near` within `PAD_REACH`) allows the launch velocity. Pads are static map content with no state of their own to replicate or recover.

**Gravity:** pads follow the arena's gravity.
- At ×2.5 the 22 m/s maximum reaches only about 10 m, so pads are rare.
- At ×0.1 practically none generate. The 12 m/s minimum gives either an arc too flat to lift (below `MIN_LIFT`) or one rising far above the bounds' headroom. Jumps there already reach about 18 m, so pads are not needed.

**Measured:**
- Default profile, mixed families, seeds 1–150 (2–8 players): pads in 33 arenas (44 pads; arenas by gravity ×1 23, ×0.5 5, ×1.5 4, ×0.1 1, ×2.5 0). Other features in the same run: ice 35 arenas, water 9, wind 15, fans 23.
- Pads forced on, 12 seeds per family (mixed gravity): pads open 16, irregular 14, temple 13 (4 landing off the main region), city 12 (3 off it: roofs), donut 10, islands 2, rough mountains 1, soft mountains 0 (flat ground needed). Open, irregular and donut arenas are one walking surface, so their pads land across it. Forced on, 16 seeds per gravity: ×0.1 2 pads, ×0.5 15, ×1 16, ×1.5 10, ×2.5 4.
- Cost: the same 60 arenas with and without the pad stage, 15–34 ms more per arena on average. A first version scanning every walk-grid cell for landing candidates cost 50–75 ms; it was replaced by sampling.
- `tools/gen_sweep.gd --seeds=300` (default profile, mixed, PC also running a game): 300 generated, no fallback or failure, 4 rejected candidates (3 topology, 1 spawns); pad stage work 171 units per arena; time per arena mean 483 ms, 95th percentile 1.36 s, worst 3.82 s.

**Tests:**
- Unit `test_gen_pads`:
  - densities and the speed range are in the generation profile, and out-of-range values and an inverted range are refused;
  - the solver lands on its target within 1 cm for both arcs over five cases, including ×0.5, ×1.5 and ×0.1 gravity, within the range and the lift; unreachable and too-close targets are refused;
  - pads forced on, 5 arenas per family. Ids, pieces (a step at the record height), speed and lift hold. The quantized launch reaches the target within 5 cm. The flight is clear of the terrain without the pads' pieces. The pad stands on the main region; the landing area is level open ground with a way back. All clearances hold, and generation is deterministic. Totals: 32 pads over 40 arenas, 3 landing off the main region (33 and 1 at PBZ-097, 28 and 2 at PBZ-096: each task's new profile keys re-roll every seed's arena);
  - chance 0 places none;
  - 8 malformed records are refused;
  - built arena: one `LaunchPad` per record with the record's launch velocity, sampled at the pad and found by the host's pad search, a solid pad at the record height and the landing ring at the target.
- Probe `feature_probe` (regression `features_course`, timeout now 400 s): at ×1 (a city arena, landing on a ledge tagged baseline, 21.1 m/s), ×0.5 (19.7 m/s, 2.0 s flight) and ×2.5 (21.4 m/s, 0.4 s) the character walks onto the pad from behind and from the side. It is launched, the host's pad search finds the pad at the launch point, it stays in bounds and lands on its feet 0.18–0.28 m (behind) and 0.87–0.92 m (side) from the target at its height. At ×0.1 none are expected (see Gravity).

**Decisions:** PBZ-096:
- **After reach.** Pads are a stage after reach rather than part of the features stage, because their destinations are validated on the reach graph. A pad's landing region must have a way back without upgrades, so pads open optional routes without creating traps. Pads do not change region tags: they are optional, and mandatory routes stay proven without them.
- **Solved launch.** The launch velocity is solved for the arena's gravity (a configured direction per pad) rather than fixed per pad, so a pad always lands where it was validated.
- **Flatter arc first.** It means less time in the air. The trigger-wide side checks and the landing radius cover entry anywhere in the trigger.
- **Sampled destinations.** Destinations are sampled around region points and at random distances instead of scanning every walk-grid cell. The pad stage costs 15–34 ms per arena on average over 60 seeds (A/B with and without it, same arenas).
- **Densities.** The densities are provisional (BALANCE.md §9).

**Outstanding:**
- The pad look is done (PBZ-180); the launch sound (M09 audio).
- Feel of pads in play: HUMAN TEST REQUIRED.
- Real EOS: HUMAN TEST REQUIRED.

## Moving platforms (PBZ-097)

**Purpose (PROCEDURAL_GENERATION.md §6 "Moving platforms: predetermined paths and timing; synchronized movement and rider behavior", GAME.md §9.2, GEN-09, MOV-10):** generated arenas get platforms that shuttle on a fixed path between two docks across a gap: a void, a drop, the hole of a donut, the street between roofs. Their motion is a pure function of the arena clock, so every peer computes the same place without replicating anything. Riders are carried by the physics engine, the host accepts their rides, and every peer shows a rider moving with the platform.

**Code:**
- `game/generation/stages/gen_platform_stage.gd` (`GenPlatformStage`, stage `platforms`, stream `platforms`; eighth in `ArenaGenerator.standard()`, after pads). It provides `dock_layers`, `edge_toward`, `far_dock`, `dock_area_ok`, `end_gap`, `footprint_clear`, `path_clear`, `slab_reach`, `segment_distance` and `segments_distance`.
- `FeatureKit` (`platform`, `platform_period`, `platform_progress`, `platform_top`, `platform_velocity`, `platform_peak_speed`; limits `MAX_PLATFORM_SIDE`, `MAX_PLATFORM_THICKNESS`, `PLATFORM_PATH`, `PLATFORM_MOVE`, `MAX_PLATFORM_DWELL`, `MAX_PLATFORM_SPEED`).
- `game/environment/moving_platform.gd` (`MovingPlatform`, an `AnimatableBody3D`); `GeneratedArena._platform_nodes`, `moving_platform(index)`, `moving_platforms()` (`MatchWorld` returns none).
- The arena clock `MatchPhases.arena_ms()` (match.md "Arena clock"); the rider's state bytes 38–42 (player.md "Network synchronization"); the host's ride and carrier checks in `WorldSync` (movement.md "Moving platforms").
- `GenStreams.NAMES` gains `platforms`: one more independent stream, which shifts no other stream.

**Configuration** (generation profile, `BalanceConfig` group "Generation", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `platform_chance` | 0.4 | chance that an arena has moving platforms at all |
| `platform_max_units` | 2 | most platforms in one arena (0–16) |
| `moving_platform_speed_range` | 2–5 m/s | peak speed of a move (BALANCE.md §3.2; now part of the generation profile as `platform_speed_range` and validated: finite, 0 < minimum ≤ maximum ≤ 20) |
| `platform_dwell_seconds` | 1.5 s | rest at each dock (0–10) |

**Placement (`GenPlatformStage`):**
- **Draws.** Whether there are platforms, then 1 to min(1 + diameter / 40 m, `platform_max_units`). Each platform gets up to 40 near docks on its own fork (`platform <n>`), each tried in the 8 directions (axes and diagonals) from a random first one. A platform without a route is skipped; the fallback places none.
- **Slab.** A 3 m square, 0.4 m thick (`SIDE`, `THICKNESS`; surface `metal`, material `accent`), turned along its path. Its top is level with each dock.
- **Near dock.** A main-region layer (everyone walks to it) that is usable, the top of its column, open to the sky and on an edge toward the path (no joined layer in the next cell), with a level dock area of 1 m radius 1 m behind it, clear of lava, the features (other platforms' paths, pads and their landing areas) and the spawns.
- **Far dock.** The first such layer along the path 4–32 m away (`LENGTH`), within 3 m of the near dock's height (`MAX_RISE`), with its own dock area. It lies on the main region, or on another region of at least 16 cells left again without upgrades (a way back at SKILLED or easier, GenReach `return_mode`; `GenPadStage.landing_regions`): a platform never strands anyone. At most 3 far docks are checked per direction.
- **Ends.** The slab's near edge stops 0.6 m beyond the dock cell's centre (0.1–0.6 m from the ground's real edge). Where a ledge curves or runs at an angle it backs off in 0.15 m steps up to 1.2 m, until its footprint is clear (`end_gap`): a short step or hop at most.
- **Path (`path_clear`).** Every half cell along the path the swept footprint (slab + 0.3 m) must be clear in the walk grid (`footprint_clear`):
  - no usable layer within 2 m under the underside (a player standing below is never hit), no other layer within 0.15 m under it, and none up to 2.2 m over the top (rider headroom);
  - every column there empty or free across that whole band: the layer under the band has its ceiling above it. Pieces are solid from their top face down, so a column whose layers all lie above the band may hold it inside a building or under a roof, and is refused.

  Segments along the whole path at five offsets across the slab and four heights (underside, top, a rider's chest and head) must hit no terrain triangle.
- **Clearances.** The swept footprint keeps 4 m + the slab's reach from every spawn and 1.5 m from every feature's reach, other platforms' paths and pad flight lines (pad to landing point).
- **Timing.** A peak speed drawn from `moving_platform_speed_range` gives the move time with a cosine ease, π × length / (2 × speed). The platform rests `platform_dwell_seconds` at each end; a random offset in [0, period) spreads platforms over their cycle.
- **Record.** {`id` "plat<k>", `kind` "platform", `center` (path middle, top), `size`, `yaw` (local −z along the path), `from`, `to` (top centres at the docks), `move`, `dwell`, `offset` (s), `region` (reach region of the far dock)}. Platforms add no terrain pieces and change no region tags: they are optional routes, and mandatory routes stay proven without them.

**Motion (`FeatureKit`):** with period = 2 × (move + dwell) and u = (t + offset) mod period, the platform rests at `from` for the dwell, moves to `to` (progress 0.5 − 0.5 cos(π u / move)), rests, and moves back. `platform_velocity` is the exact derivative; the peak speed is in the middle of each move. Negative times work (the overview counts up to 0).

**Runtime:**
- `GeneratedArena` builds one `MovingPlatform` per record ("Platform_<id>" under "Platforms"): a box collider on the world layer and its slab mesh, with its origin at the top centre, and its glowing trim and hover thrusters ("Trim", PBZ-180).
- Every physics frame it moves to `platform_top(record, t)` at the arena clock t (`arena_seconds()`, or a test clock) and keeps that t (`last_t`). As a synchronised AnimatableBody3D it carries the characters standing on it and pushes those in its way.
- Paintballs hit it like any world surface; it is never damaged.
- Nothing about a platform is replicated or recovered: its place follows from the record and the arena clock, which holds during a recovery freeze and continues after a host change.

**Measured:**
- Platforms forced on (`platform_max_units` 3), 10 seeds per family (mixed gravity): 33 platforms in 80 arenas, by family: donut 8, temple 8, islands 7, city 6, open 2, irregular 2, soft and rough mountains 0 (no gaps between docks). A first version without the column-free rule found 39, among them one built inside a city block (found by the platform probe: the rider was pushed out of the stone).
- Unit test, forced on, 5 arenas per family: 18 platforms, 1 docking off the main region (15 before PBZ-098's new profile keys changed every seed's arena).
- `tools/gen_sweep.gd --seeds=300` (default profile, mixed, PC also running a game): 300 generated, no fallback or failure, 3 rejected candidates (2 topology, 1 spawns); platform stage work 554 units per arena; time per arena mean 482 ms (483 ms at PBZ-096), 95th percentile 1.33 s, worst 3.14 s.

**Tests:**
- Unit `test_gen_platforms`:
  - the chance, count, speed range and dwell are in the generation profile, and out-of-range values are refused;
  - motion: the rests at both docks, the middle of each move, the period and negative times; the velocity matches the numerical derivative at 8 times; the peak speed;
  - 12 malformed records are refused (bad ends, timing, offset, path length, speed, size, region);
  - platforms forced on, 5 arenas per family. Ids, size, length and rise, speed and dwell hold; each end has a dock (a usable open-sky top layer at its height 0.6–1.2 m + half the side beyond it) on the main region, or with a way back at the far end; the record's region; the path is clear (`path_clear` on the walk grid without pad pieces); the spawn and lava clearances hold; generation is deterministic;
  - chance 0 places none;
  - built arena: one solid `MovingPlatform` per record, found by index, at its record's place for the clock it follows, on the world layer, and `carries` accepts feet on the slab and refuses them beside or above it.
- `test_gen_streams` (14 names; 15 since PBZ-098).
- Probe `platform_probe` (regression `platforms_course`) with a scripted character at ×1 (a city), ×0.5, ×2.5 and ×0.1:
  - placed on the resting platform, it stands on it;
  - carried to the far dock: its offset from the slab drifts at most 0.07 m, it never leaves the slab, and every sampled state passes the host's platform allowance and ride check; a forged ride (an old arena time, a place off the slab) is refused;
  - a remote proxy fed the rider's encoded state keeps its place on the moving platform without new states (largest error 0.000 m);
  - it leaves at the far dock (a jump at ×1 and ×2.5, a walk at ×0.5 and ×0.1, where a full jump sails over the small dock area) and lands on the dock's ground;
  - a paintball dropped on the slab hits it like any world surface (a WORLD result on the platform's body at its top), and the platform keeps its record and its place;
  - a jump at the platform's peak speed keeps the platform's motion (0.00 m/s difference) and, at ×1 and above, lands back on it. In a long low-gravity flight the platform slows down under the jumper, as it should.
  36 checks, 0 failures.
- ENet pair `host_plat_gen`/`client_plat_gen` (regression `plat_gen`, ENet only also `plat_gen_impaired`): 4 runs, 2 of them under 80 ± 30 ms lag and 5 % loss, all PASS (seed 4114, a 4.3 m shuttle at ×1, 3.6 m/s peak). During a move a rider's drift equals its peer's largest platform step (0.075–0.237 m, movement.md "Moving platforms"), and it is at most 0.002 m once the platform rests; the other peer's proxy drifts 0.145–0.294 m during the move and at most 0.001 m at rest. Neither ever leaves the slab, and the host makes no correction and no recovery.

**Decisions:** PBZ-097:
- **A clock, not replication.** The platforms' motion is a function of a shared arena clock: the phase's elapsed time, held while frozen and continued by a new host. Nothing is sent per platform, a late or reconnecting peer computes the same place, and a host change cannot make one jump.
- **Native carrying.** Platforms are AnimatableBody3D bodies moved on physics frames, so the engine's own moving-platform support carries riders exactly (verified under Jolt) and adds the platform's velocity when they jump off. PBZ-023's explicit carry stays for characters standing on characters, whose proxies move on render frames.
- **Rider states relative to the platform.** A rider's state names the platform and the arena time it was simulated against, so remote peers show it where it stands on the slab, independent of interpolation delay and clock error.
- **Docks across gaps.** Straight shuttles between two docks across a gap, rather than loops or paths over open ground: a platform is a route, and its path never sweeps through anyone standing on the ground.
- **Free columns.** The path check requires every column under the swept footprint to be free across the slab's band (ceiling above it), because the walk grid records only top faces and the sweep segments could start and end inside one solid.
- **Densities.** Provisional (BALANCE.md §9).

**Outstanding:**
- The platform look is done (PBZ-180); the motion sound (M09 audio).
- Feel of platforms in play: HUMAN TEST REQUIRED.
- Real EOS: HUMAN TEST REQUIRED.

## Breaking and collapsing bridges (PBZ-098)

**Purpose (PROCEDURAL_GENERATION.md §6 "Breaking platforms: predetermined environmental trigger; not damaged by paintballs" and "Collapsing platforms: defined collapse behavior; recovery/reappearance only if configured", §15 "mutable collapse states", GAME.md §9.2, GEN-09):** generated arenas get bridges of stone tiles across a gap between two docks. A breaking ("step") bridge gives way tile by tile under the players who stand on it; a collapsing ("timer") bridge drops whole on a fixed schedule. Every tile shakes for a warning first and stands up again after a reset. Paintballs never damage a tile.

**Code:**
- `game/generation/stages/gen_collapse_stage.gd` (`GenCollapseStage`, stage `collapses`, stream `collapses`; ninth in `ArenaGenerator.standard()`, after platforms). It reuses the platform stage's docks, end gaps and swept checks; `GenPlatformStage.path_away` and `dock_clear` are public since PBZ-098 and also keep platforms clear of bridges.
- `FeatureKit`: `collapse`, `collapse_tile`, `collapse_tile_holds`, `collapse_state`, `collapse_over`, `sweep_ends`, `inset_ends`; enum `Collapse` (INTACT, WARNING, DOWN); limits `COLLAPSE_TRIGGERS`, `MAX_COLLAPSE_TILES` (32), `COLLAPSE_LENGTH`, `MAX_COLLAPSE_SLOPE`, `MAX_COLLAPSE_WARNING`, `MAX_COLLAPSE_RESET`, `MAX_COLLAPSE_TIME`, `MIN_COLLAPSE_UP`.
- `game/environment/collapse_bridge.gd` (`CollapseBridge`, a Node3D with one StaticBody3D per tile, group `collapse_bridges`, signal `tile_changed(tile, state, t)`); `GeneratedArena._bridge_nodes` ("Bridge_<id>" under "Bridges") and `collapse_bridges()` (`MatchWorld` returns none).
- `game/environment/collapses.gd` (autoload `Collapses`, a `GameSystem`, section `collapses`): the host's triggers of breaking tiles. F3 diagnostics show `Collapses.describe()`.
- Surface `crumble` (`game/surfaces/crumble.tres`, "Crumbling stone": concrete sounds, `stable` false: combat.md "Environmental attribution").
- `GenStreams.NAMES` gains `collapses`.

**Configuration** (generation profile, `BalanceConfig` group "Generation", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `collapse_chance` | 0.35 | chance that an arena has collapse bridges at all |
| `collapse_max_units` | 2 | most bridges in one arena (0–16) |
| `collapse_timer_share` | 0.4 | share of bridges that collapse on a schedule rather than under players |
| `collapse_up_range` | 6–14 s | a scheduled bridge's first warning and its stand between collapses (arena clock), drawn per bridge (0.5–600 s) |
| `collapse_warning_seconds` | 0.8 s | shaking before a tile gives way (0–10 s); in the profile as `collapse_warning` |
| `collapse_reset_seconds` | 8 s | until a fallen tile stands again (0 = never; 0–120 s); in the profile as `collapse_reset` |

**Placement (`GenCollapseStage`):**
- **Draws.** Whether there are bridges, then 1 to min(1 + diameter / 40 m, `collapse_max_units`). Each bridge has its own fork (`bridge <n>`). It draws whether the bridge is scheduled (`collapse_timer_share`), then the first warning and the stand of a scheduled one (`collapse_up_range`). It then tries up to 40 near docks, each in the 8 directions from a random first one. A bridge without a route is skipped; the fallback places none.
- **Docks and ends.** As a platform's (generation.md "Moving platforms": a main-region near dock on an edge, the first far dock 4–32 m along the line, on the main region or with a way back, the same end gaps). The bridge runs from edge to edge, at least 4 m + its width long. It rises at most 0.25 m per horizontal metre (`MAX_SLOPE`), so it is a walkable ramp whose tiles pitch with it.
- **Tiles.** 3 m wide and 0.4 m thick (a platform's slab). The length is divided into equal tiles of at most 2 m (`TILE_LENGTH`), at most 32 per bridge. The count uses the record's quantized ends (PBZ-105: before, a 24.0004 m span quantized to 24.00 m got 13 tiles of 1.846 m instead of 12 of 2 m, which `test_gen_collapses` refused on a re-rolled donut arena). One arena has at most 64 breaking tiles (`MAX_STEP_TILES` = `Collapses.MAX_TRIGGERS`: the host's triggers fit one packet).
- **Clearances.** The bridge must pass the platform stage's path check and clearances, measured on the volume a slab sweeps between centres half a width inside both edges (`FeatureKit.sweep_ends`): free columns, 2.2 m headroom, no usable ground within 2 m below, and clear of spawns, features, other platforms and bridges and pad flight lines.
- **Record.** {`id` "bridge<k>", `kind` "collapse", `center`, `size` (width, thickness, tile length), `yaw`, `from`, `to` (top centres of the near and far edges), `tiles`, `trigger` ("step" or "timer"), `warning`, `reset`, `first`, `up` (s; 0 for a breaking bridge), `region` (reach region of the far dock)}. Bridges add no terrain pieces and change no region tags: they are optional routes, so a mandatory route never depends on a tile that can give way (PROCEDURAL_GENERATION.md §8).

**States (`FeatureKit.collapse_state`, arena time t):**
- **Breaking tile, triggered at s:** INTACT before s, WARNING until s + warning, DOWN until s + warning + reset, then INTACT again. Once a trigger has run its course (`collapse_over`) it is forgotten, and the tile can be triggered again. With reset 0 the tile stays down.
- **Collapsing bridge:** INTACT until `first`, then a repeating cycle of WARNING (warning), DOWN (reset) and INTACT (`up`). With reset 0 it falls once and stays down.

**Runtime:**
- `CollapseBridge` builds one StaticBody3D per tile ("Tile<i>", world layer, surface `crumble`, material `rock`, metadata `feature_id` and `collapse_tile`) with its box collider and mesh. Each physics frame it updates every tile for the arena clock (`MatchPhases.arena_ms()`, or a test clock): a DOWN tile has no collision layer and a hidden mesh, and a WARNING mesh shakes (5 cm at 17 Hz). `tile_changed` reports each change.
- A breaking tile's trigger comes from `Collapses.trigger_seconds`, which only answers for the arena this peer holds (`MatchArena.local_serial`). A collapsing bridge needs nothing: every peer computes the same schedule from the record and the arena clock.
- Paintballs hit an intact tile like any world surface and never change it; they pass through a fallen one.
- A character on a falling tile simply falls: the host accepts the fall, with no special case (measured below: no correction).

**Triggers (`Collapses`; host-authoritative, PROCEDURAL_GENERATION.md §15):**
- **Detection.** Each physics frame of live play (combat or endless, not paused, the current arena's world) the host checks every intact breaking tile. A tile is triggered at the arena clock (ms) when a player stands on it: grounded, in play, alive, feet within 0.3 m beyond its sides and 0.3 m above its top. A remote player's grounded flag is the one in its reported state (`PlayerStateCodec`).
- **Clean-up.** Triggers that have run their course are forgotten.
- **Replication.** Each change goes to every client reliably (`GameSystem.publish`). The wire form is {`n` change serial, `a` arena serial, `k` tile keys (bridge × 32 + tile), `m` trigger times (arena ms)}, at most 64 triggers (under 700 bytes measured, within the 1170-byte packet).
- **Validation.** Types, ranges, unique keys and sizes are checked (`Collapses.validate`). A client ignores messages of an older arena or an older change. An arena change starts empty. An arena clock beyond the 32-bit range (an endless arena played for 24 days) triggers nothing.
- **Recovery (section `collapses`, after `session` and `match_arena`).** Trigger times are arena clock times, and the arena clock holds during a recovery freeze and continues under a new host. A new host therefore breaks and restores every tile at the same moment as before, and nothing is applied twice. It adopts the snapshot when it belongs to the current arena and is at least as new as its own replica.

**Measured:**
- Bridges forced on (`collapse_max_units` 3), 10 seeds per family (mixed gravity): 24 bridges in 80 arenas, 8 of them scheduled. Bridges appear only where two docks face each other across a gap, as for platforms.
- Unit test, forced on, 5 arenas per family: 16 bridges (8 scheduled), 154 tiles, none docking off the main region.
- `tools/gen_sweep.gd --seeds=300` (default profile, mixed gravity): 300 generated, no fallback or failure, 1 rejected candidate (topology). The collapse stage costs 408 work units per arena. Time per arena: mean 328 ms (482 ms at PBZ-097, measured while the PC also ran a game), 95th percentile 737 ms, worst 1.87 s.

**Tests:**
- Unit `test_gen_collapses`:
  - profile and validation: the chance, count, timer share, schedule range, warning and reset are in the generation profile, and out-of-range values are refused;
  - geometry and states: the tile transforms of a 10 m, 5-tile ramp, `collapse_tile_holds`, `sweep_ends`; the step and timer state sequences, and reset 0;
  - 15 malformed records are refused;
  - forced generation, 5 arenas per family: ids, size, tile count and length, slope, ends at docks (on the main region or with a way back), the swept path clear, the spawn and lava clearances, the breaking-tile budget; generation is deterministic; at least 5 bridges, some scheduled and some breaking;
  - chance 0 places none;
  - built arena: one tile body per tile; the states for a test clock and a test trigger (INTACT, WARNING, DOWN, DOWN, INTACT), with the collision following them (a ray hits an intact tile and misses a fallen one); `crumble` is not stable ground.
- Unit `test_collapses_state`:
  - detection: a trigger under standing feet, none twice, forgetting after the reset, a new trigger after that; refusal of NAN, negative and out-of-range clocks;
  - wire form round trip, and 9 hostile forms refused; 64 triggers serialize to under 700 bytes;
  - the client and host restore rules (older arena, late change, a new host's adoption, an arena change).
- `test_gen_streams` (15 names). `test_gen_features` and `test_gen_platforms` treat bridges as neighbours by their swept volume.
- Probe `collapse_probe` (regression `collapses_course`) with a scripted character, the probe acting as host. Breaking bridges at ×1 and ×0.5:
  - placed on the middle tile, the character stands on it and the host triggers that tile alone;
  - it stands through the 0.8 s warning, which is not stable ground;
  - the tile gives way and the character falls 1 m within 0.33 s (×1) or 0.47 s (×0.5), while the neighbouring tiles stay;
  - a paintball dropped on an intact tile is a WORLD hit on that tile, which stays intact; one dropped through the fallen tile passes it;
  - after the reset the tile is solid again, its trigger is forgotten, and the dock is stable ground;
  - walking across the whole bridge, the character reaches the far dock while every tile it crossed gives way behind it.

  A collapsing bridge at ×1: the character stands through the scheduled warning, nothing is triggered, the whole bridge drops at the scheduled time, and the character falls; the bridge stands again after the reset. 18 checks, 0 failures.
- ENet pair `host_bridge_gen`/`client_bridge_gen` (regression `bridge_gen`; ENet only also `bridge_gen_impaired`), with breaking bridges forced on both peers. The client is ready before the host places it on the middle tile. Then:
  - the host triggers that tile alone from the client's reported feet;
  - both peers hold the same trigger time;
  - both peers show WARNING, DOWN at the trigger + warning and INTACT at + reset, each within 0.15 s of the prediction;
  - the client's own character and its proxy on the host fall;
  - the host makes no correction and no recovery, and it forgets the trigger.

  2 runs, 1 under 80 ± 30 ms lag and 5 % loss, both PASS: seed 4107, a 7.3 m four-tile bridge at ×1; the peers' tile changes agreed within 13 ms.

**Decisions:** PBZ-098:
- **Bridges between docks, not loose platforms.** A collapse bridge spans the same kind of gap as a moving platform, so the same dock, end-gap and swept-volume checks prove it. An optional route that gives way never strands anyone: both docks keep a way back.
- **Triggers are the only state.** A scheduled bridge is a function of the arena clock, like a platform. A breaking tile needs one number, its trigger time on the arena clock, decided by the host from players' feet. Times rather than states make recovery exact: a new host restores and breaks tiles at the same moments, never twice.
- **Feet, not contacts.** The host triggers from each player's position and grounded flag, the same data it validates, rather than physics contacts that remote proxies do not produce.
- **Shake, not crack.** The warning is a visible shake of the cracked tile (cracks since PBZ-180), long enough to step off at walking speed: the probe crosses a whole bridge without falling.
- **Unstable ground.** Crumbling tiles never count as stable ground for fall attribution (BALANCE.md §7.1), because they can give way under a victim who was pushed onto them.
- **Densities and timings.** Provisional (BALANCE.md §9).

**Outstanding:**
- The bridge look (tile cracks, dust where a tile drops) is done (PBZ-180); crumbling sounds (M09 audio).
- Feel of the warning and the reset in play: HUMAN TEST REQUIRED.
- Real EOS: HUMAN TEST REQUIRED.

## Portals (PBZ-100)

**Purpose (PROCEDURAL_GENERATION.md §7 "Portals are arena features, not player abilities. Generate stable link pairs or a clearly specified deterministic network; support arenas with many interconnected portals", §6 "Portals", GAME.md §9.2 "Portals: transport players and projectiles with transformed direction and momentum", GEN-10):** generated arenas get linked portals: upright openings in frames, each leading to another portal. PBZ-100 adds the records, the link topology, the transform mathematics and their placement. Traversal of players (PBZ-101) and paintballs (PBZ-102), the views through portals (PBZ-103) and portal-heavy layouts with spawn-path validation (PBZ-104) build on them.

**Code:**
- `game/generation/portal_kit.gd` (`PortalKit`): frames, link transforms, yaw mapping, opening and crossing tests (PBZ-101: `body_fits`), frame boxes, footprint and reach, groups. Its constants are the opening (`WIDTH` 2.2 m, `HEIGHT` 3 m, `POCKET` 0.9 m), the frame (`POST`, `LINTEL`, `SLAB` 0.3 m, `LIP` 0.1 m, `EMBED` 0.05 m), the clear area in front (`FRONT` 3 m) and the record limits.
- `game/generation/portal_network.gd` (`PortalNetwork`): an arena's portals with their frames, inverse frames, exits and link transforms (and, PBZ-101, their inverses) computed once; `first_crossing`, `trace` (`MAX_HOPS` 4), `link`, `map_yaw`; PBZ-101: `opening_distance` and `explain` (the host's chain search, movement.md "Portal traversal").
- `game/generation/stages/gen_portal_stage.gd` (`GenPortalStage`, stage `portals`, stream `portals`; tenth in `ArenaGenerator.standard()`, after the collapse bridges).
- `FeatureKit`: kind `portal`, `portal()`, `_portal_error`, the topology check in `features_error`, `MAX_PORTALS` (24); `FeatureKit.reach` and `GenFeatureStage.site_reach`, `feature_pieces` know portals.
- `GenFeatureStage.rect_level` takes the footprint's middle (`offset`) and, with `natural` false, any level surface (`GenHazardStage.level_natural_ground`'s `natural`).
- `GeneratedArena.portals`, `_portal_nodes` ("Portal_<id>" under "Portals") and `portal_network()`; `MatchWorld.portal_network()` returns null (hand-made maps have none).
- `GenStreams.NAMES` gains `portals` (16 names).

**Configuration** (generation profile, `BalanceConfig` group "Generation", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `portal_chance` | 0.3 | chance that an arena has portals at all |
| `portal_max_groups` | 2 | most portal groups in one arena (0–8: eight rings of three fill `MAX_PORTALS`) |
| `portal_ring_share` | 0.25 | share of groups that are rings of three rather than pairs |

PBZ-104 adds `portal_heavy_chance` and `portal_heavy_groups` ("Routes through portals").

**Geometry (`PortalKit`):**
- **Frame.** Origin at the middle of the sill (the record's `center`, on the ground), basis `Basis(UP, yaw)`. Local +Z is the front: the side the opening faces and players enter from. The opening is the rectangle |x| ≤ width / 2, 0 ≤ y ≤ height of the plane z = 0.
- **Pocket.** Behind the opening a pocket `size.z` deep is closed by two posts, a lintel and a back slab (`frame_boxes`; terrain pieces, surface `metal`, material `accent`; PBZ-104: the slab rises half the lintel's height into it, so no two faces meet in one plane). It is reached only through the opening, so a body or a ball crosses the plane before it can touch the slab. The back of a portal is a solid wall.
- **One-sided.** Only a crossing from the front (local z > 0 before, z ≤ 0 after) through the opening is a traversal (`local_crossing`, `crossing`; an optional margin widens or narrows the opening).
- **Link transform** of an entry E to its exit X: T = frame(X) · HALF_TURN · frame(E)⁻¹, where HALF_TURN turns half a turn about +Y. T is rigid (a turn about the vertical and a translation):
  - speeds and the up direction are kept, so gravity pulls the same way after the exit;
  - points behind E's plane map in front of X's plane;
  - a body moving into E leaves X moving out of it;
  - its own right stays its right.

  `map_yaw` turns a facing like a velocity. Portals stand upright only, so characters stay upright through every traversal.
- **Footprint.** From the back of the slab to `FRONT` in front of the opening, between the outer faces of the posts (`footprint`). Its reach, 3.3 m, is the portal's reach for every clearance (`FeatureKit.reach`).

**Topology:** every portal leads to another (`link`) and is the exit of exactly one (`FeatureKit.features_error`: no self links, no missing or shared exits, at most 24 portals). The links therefore form disjoint cycles: pairs (A ↔ B) and rings (A → B → C → A). Through a ring a player who turns back sees and enters the next portal, not the one they came from. `PortalKit.groups` lists the cycles. Everything is seed-derived and immutable: the records are part of the definition and its signature, and `PortalNetwork.of(features)` rebuilds the same network on every peer. Nothing is replicated or recovered.

**Tracing (`PortalNetwork.trace(a, b, max_hops)`):**
- It follows a straight segment through the portals it crosses: the earliest crossing first (ties to the lower index).
- At each crossing the rest of the segment is carried through the link transform, which accumulates in `transform`.
- It returns the end point, the portals entered (`hops`), their entry points and (PBZ-101) `exit`, where the motion leaves the last exit.
- After a hop the motion starts on the exit's plane moving out of it, so it never re-enters the exit it just left unless it turns back.
- A further crossing beyond `max_hops` (default `MAX_HOPS` 4 per segment) stops at that opening (`stopped`). Callers give this an explicit meaning: a character waits at the last exit for the next step (PBZ-101, movement.md "Portal traversal"); paintballs PBZ-102.

**Placement (`GenPortalStage`):**
- **Draws.** Whether there are portals (`portal_chance`), then 1 to min(1 + diameter / 45 m, `portal_max_groups`) groups (PBZ-104: or, portal-heavy, half to all of min(1 + diameter / 20 m, `portal_heavy_groups`). Each group has its own fork (`group <n>`) and is a ring of three with `portal_ring_share`, otherwise a pair. Ids are "portal<k>" in placement order; a group's members are consecutive, each linking to the next and the last to the first.
- **Sites.** A random interior cell of the walk grid of the chosen region (usable, open sky, not at a ground edge: `candidate_layers`), with any yaw. The site needs:
  - level ground under the footprint and 1 m around it (`MARGIN`): any level surface, natural ground, floors and roofs alike (`rect_level` with `natural` false);
  - clearance from lava, other features (platform and bridge paths included), access points and raised pieces;
  - its reach + 4 m from every spawn (`SPAWN_GAP`), and its reach + half a trigger + 1.5 m from every launch pad's flight line (`FLIGHT_GAP`).
- **Regions.** The ground at the sill and 1.5 m in front of the opening must be usable ground of one reach region. The first member of a group stands on the main region, so everyone walks to it. The others stand on the main region or on a region with a way back without dying (`GenPadStage.landing_regions`: roofs, ledges, islands); for half of their tries they look off the main region first. Members of a group stand at least 12 m apart (`SEPARATION`).
- **Tries.** 40 per member (`TRIES`). A group whose members do not all find a site is tried again from a new first site, at most 3 times (`GROUP_TRIES`), then dropped whole: no portal without an exit. The fallback places none.
- **Record.** {`id`, `kind` "portal", `center` (middle of the sill), `size` (2.2, 3, 0.9), `yaw`, `link` (the exit's id), `region` (reach region "r<k>" of its ground)}.
- **Frames.** Appended to the terrain after every group is placed: four boxes each, sunk 5 cm into the ground. They come after the reach analysis, on level ground clear of access points, so the definition's `reach` record describes the terrain without them (like pads).
  - A frame's top (2.8 × 1.3 m, 3.3 m up) is walkable. Anyone on it can step off onto the clear, level 3 m in front of the opening, so it never traps anyone, by construction.
  - PBZ-104: the route stage validates the finished arena with its frames and portal transitions ("Routes through portals"). The reach model of PBZ-100 found no way down from a frame top (phantom floor under the lintel and too few tries per point); both are fixed.
- **Mountains.** The mountain families have practically no level ground of that size, so they get no portals (like moving platforms and bridges; PBZ-104 keeps it so, "Routes through portals").

**Arena:** `GeneratedArena.setup` builds `portals` (`PortalNetwork.of(features)`) and its `PortalViews` ("Portals"): each pocket is lined with a surface ("Portal_<id>", meta `feature_id`) showing the view through the portal or its group's colour ("Portal views (PBZ-103)" below). The frames are terrain (collision and look). Teardown frees everything with the arena.

**Measured:**
- Unit test, portals forced on (`portal_max_groups` 3, `portal_ring_share` 0.5), 5 arenas per family: 21 groups (10 rings), 52 portals, 2 off the main region; none on the mountain families.
- During development, with sites drawn from the arena's bounding box and natural ground only, 6 portals were placed in the same 40 arenas; walk-grid candidates, any level surface and group retries raised that to 52.
- `tools/gen_sweep.gd --seeds=300` (default profile, mixed gravity): 300 generated, no fallback or failure, 3 rejected candidates (topology 1, spawns 2). The portal stage costs 272 work units per arena (collapses 505, platforms 529). Time per arena: mean 446 ms (328 ms at PBZ-098), 95th percentile 1.09 s, worst 3.14 s, on the shared development PC under varying load.

**Tests:**
- Unit `test_portal_math`:
  - transforms: the link transform carries the entry's centre to the exit's and inward motion to outward motion. It keeps speeds, up and a body's right, and inverts its partner's (round trips of points and vectors). Facings turn like velocities.
  - crossings: from the front through the opening only, not from behind, beside, above, below, along the plane, from the plane or short of it; rotated portals alike; with a margin widening or narrowing the opening;
  - tracing: a segment through a pair ends beyond the exit with the link transform and never re-enters the exit it left. Two portals facing each other 4 m apart loop at most 4 hops per segment, then stop at the next opening. With a budget of 100, 8 hops end 2 m in front of the first portal (within the drift of the quantized half-turn yaw). The nearest of two openings is crossed first;
  - topology: a pair and a ring are valid networks with their groups; 12 malformed lists are refused (self link, missing or empty link, opening size, yaw, region, a portal the exit of two, too many portals).
- Unit `test_gen_portals`:
  - the profile keys, with out-of-range values refused;
  - forced generation, 5 arenas per family, checked by `_portals_problem`: ids, opening, frame pieces in the terrain, groups of 2 or 3 consecutive members with cyclic links, region tags matching the ground at the sill and in front (first member on the main region, the others with a way back), separation, level ground at the placement's own samples over the margin (every metre or less, PBZ-104) and under the footprint at 5 × 5 points, the spawn, lava, feature, flight-line and access-point clearances; generation is deterministic;
  - chance 0 and the fallback place none, and a hand-made map has no network;
  - built arena: the network (link transforms as computed) and one membrane per portal. Rays into each opening meet the back slab at the pocket's depth, and rays into a post meet the frame's front.
- `test_gen_streams` (16 names). The reach, feature, pad, platform and bridge checks rebuild the reach analysis from the terrain without the pieces placed after it (`_reach_terrain`: pads, portal frames). `test_gen_diagnostics` checks the fallback's diagnostics on the selection and veto stages alone, since the portal values gave seed 4242 a real reach rejection (the real pipeline's fallback keeps its own check).

**Decisions:** PBZ-100:
- **Upright, one-sided frames with a pocket.** Portals stand upright, so traversal turns only about the vertical, gravity keeps its direction and characters never land sideways. One side is the portal and the other a wall, so an opening is always read from its front. The pocket lets a body cross the plane before anything solid can touch it, so traversal never fights collision.
- **Cycles as the topology.** Directed links with one exit per portal and one entry per exit describe pairs and rings with one rule, and they extend to dense networks (PBZ-104) without new data.
- **Tracing in the shared model.** Players and paintballs will both trace their step segments through `PortalNetwork`, so their exits and hop budgets follow the same mathematics and termination rules.
- **Any level surface.** Unlike lava, a portal needs no natural ground: roofs, temple floors and city squares are fine sites.
- **Densities.** Provisional (BALANCE.md §9).

**Outstanding:**
- Traversal of players (PBZ-101, movement.md "Portal traversal") and paintballs (PBZ-102, combat.md "Portals"): implemented.
- Views through portals: implemented (PBZ-103, "Portal views"); the frames' glowing trim: PBZ-180.
- Portal-heavy layouts and spawn paths with portals: implemented (PBZ-104, "Routes through portals"); no plinths on slopes.
- Readability of the frames in play: HUMAN TEST REQUIRED.

## Portal views (PBZ-103)

**Purpose (GAME.md §9.2 "Players can see through portals ... Avoid ... excessive recursive rendering", PROCEDURAL_GENERATION.md §7 "Render the destination with appropriately transformed camera orientation; preserve visibility/readability and avoid rendering unlimited recursive views" and "Cap recursive render depth, visible portal camera count and render resolution through graphics settings. Lower quality may simplify presentation but cannot change authoritative gameplay paths or collision", GEN-10, PERF-02):** what a player sees in a portal's opening is the world beyond its exit, at a bounded cost chosen in the graphics settings.

**Code:** `game/arena/portal_views.gd` (`PortalViews`, the "Portals" node of `GeneratedArena`), `game/arena/portal_surface.gdshader`; `GraphicsSettings.PORTAL_VIEWS` and `portal_views()`; setting `graphics/portal_views` (settings_ui.md "Graphics"); `PlayerCamera.SELF_LAYER` (player.md); F3 `Portals:` line (`PortalViews.describe_current()`).

**Surfaces:** every pocket is lined with an inward box ("Portal_<id>", inset `INSET` 1 cm from the frame, no shadow, meta `feature_id`). Its shader carries each fragment's view ray to the opening plane, so whatever part of the lining a ray meets, it shows the point of the opening the ray passed. The surface shows:
- **a live view** to the local camera when the portal holds one this frame (`live`) and the camera's cull mask holds `LIVE_LAYER` (render layer 17; the player's camera has every layer by default, no mesh is on it);
- **otherwise its group's colour** with a slow swirl, flat on the opening. Portal cameras lack `LIVE_LAYER`, so a portal seen through a portal always shows this surface: views never recurse.
- A rim in the group's colour (`RIM` 0.12 m) and a light tint of a live view (`TINT` 12 %) keep every opening readable.
- Unshaded and without fog: the view carries the fog of its whole distance.

**Window views (`window_view`, `apply_window`):** the view camera stands at the eye carried through the link (`transforms[i] * eye`), with the exit's frame turned half a turn (facing out of the exit's front). Its off-axis frustum (`Camera3D.set_frustum`):
- the near plane lies exactly on the exit's opening (the eye's distance to the entry's opening; at least `MIN_NEAR` 2 cm), so everything behind the exit (its pocket, slab and any terrain) is clipped;
- the window is the opening (height = opening height, centre offset by the eye's position before the opening; width from the view's aspect, `window`).

So the image maps onto the opening one to one, exactly for any eye in front of it. Godot 4.7 has no oblique or custom projection; this construction needs neither. No view exists from behind an opening (its back is the frame's slab).

**Pass-through view:** while the eye is inside a pocket (the camera sits ahead of the body's centre, so it crosses the plane a frame before the body traverses), the portal's surface samples a full-screen view from the eye carried through the link, with the camera's own lens, at the screen position (`screen_mode`; no rim or tint). The view then continues seamlessly when the body passes. One extra SubViewport (`_pass`), sized to the screen × the level's share.

**Budget (`plan_views`, every frame after the camera moved, `PROCESS_PRIORITY` 1000):**
- Candidates are portals in front of the eye, in the camera frustum (bounding sphere of the opening; conservative) and at least `MIN_SCREEN_PX` 24 px tall on screen.
- They are ranked by height on screen. A portal holding a view counts `KEEP_BONUS` 1.25 × larger, so views do not flicker between rivals of similar size.
- Candidates are taken one at a time until the level's `views` are filled. A candidate is skipped when all five probe rays (`PROBES`, 5 cm in front of the opening) meet world geometry; rays are cast only for candidates examined.
- Each view renders at the smallest of `HEIGHT_STEPS` (128–1080 px) at least the opening's height on screen × the level's `scale`, up to the level's `height` cap. Its width follows the opening's shape, and it is resized only when the step changes.
- Idle views do not render (`UPDATE_DISABLED`); fewer views or "off" free them.

| Level | Views | Height cap | Scale | Preset |
| --- | --- | --- | --- | --- |
| off | 0 (surfaces only) | — | — | — |
| low | 1 | 384 px | 0.5 | Low |
| medium | 2 | 768 px | 0.75 | Medium (default) |
| high | 4 | 1080 px | 1.0 | High, Ultra |

**Portal camera environment:** the world's environment duplicated, with glow and colour adjustment off (the local view applies them once to the whole screen), screen-space AO and IL off (cost), and linear tone mapping at exposure 1 (the local view maps tones once). Positional shadow atlas 0 in views.

**Self in a view:** the local character's head is on `PlayerCamera.SELF_LAYER` (render layer 18) in first person (PBZ-133: with its world-view arms, gloves and marker; the view cameras leave the first-person view model's `VIEW_MODEL_LAYER`, render layer 16, out). The player's camera skips that layer; the view cameras show it and its shadow is unchanged, so players see their whole selves through portals. Their arms keep the first-person pose.

**Authority and replication:** presentation only. Every peer plans its own views from its own camera; nothing is networked, recovered or part of the signature. Lower levels change only what is drawn, never traversal, shots or collision.

**Cost (CPU, measured headless in the debug build on a PC under load, unit `test_portal_views`, `tools`-free):** 24 portals all on screen with four views: planning about 0.05 ms and the whole update 0.15–0.25 ms per frame. In the e2e arena (5 portals, one view): 0.10 ms. The cost of rendering the views themselves (each a full scene pass at its resolution, with directional shadows) is NOT RUN (headless only).

**Render load (PBZ-159, PERF-02; `render_load_probe`, regression `render_load`):**

- *Setup:* seeds 4100 and 868 (the slowest of the PBZ-157 sweep), 8 players, portals forced: 8 portals each. Seen through a 1920 × 1080 view (the owner's target) from 48 camera positions: four distances before every opening, inside every pocket and every spawn's countdown view, two frames each.
- *Bounds, at every level:* live views within the level's budget and their heights within its cap; at most one pass-through view; no view camera holds `LIVE_LAYER`, so no view recurses; "off" frees every SubViewport.
- *Planning:* 0.07–0.09 ms per frame on average, at most 0.22 ms (headless CPU, this PC: Intel i5-7600K).
- *Render targets each level asks for,* beyond the screen's own pass. The bound is every view at the cap in the widest opening's shape, plus the pass-through view at the level's share of the screen:

| Level | Extra scene passes | Pixels, worst seen | Bound |
| --- | --- | --- | --- |
| off | 0 | 0 | 0 |
| low | up to 2 (a view, the pass-through view) | 0.26 Mpx (13 % of 1920 × 1080) | 0.37 Mpx (18 %) |
| medium | up to 3 | 1.05 Mpx (51 %) | 1.91 Mpx (92 %) |
| high | up to 5 | 2.07 Mpx (100 %) | 5.50 Mpx (265 %) |

- *GPU:* at high the GPU may draw the scene up to six times a frame, each pass with its directional shadows. The GPU time of each level is NOT RUN (headless only): HUMAN TEST REQUIRED on the owner's PC at 1920 × 1080 (PLAYTEST.md).
- *If it proves too heavy:* the high level's cap or view count can be lowered, or shadows turned off in views; neither changes gameplay.
- *Traversal stays bounded separately:* `PortalNetwork.trace` crosses at most `MAX_HOPS` (4) openings per step, and paintballs through portal loops are bounded (combat.md "Paintballs through portals"). Under PBZ-158's eight-player load, 280 flights passed portals, none lost or duplicated.

**Tests:**
- Unit `test_portal_views`:
  - the surface shader compiles in the headless renderer with its parameters;
  - window views through a pair with a rotated and elevated exit, for five eyes (near, far, off-centre, above the opening, closer than the minimum near plane): 27 points beyond the exit per eye; every one seen through the opening (at least 60 in all) projects where the eye's ray through the entry's opening meets it (worst error below 0.001 of the view); points just behind the exit are outside the frustum and points just in front inside; no view from behind;
  - planning with three entries, their far exits and a pair behind the camera: the two largest openings get the medium level's views (3 tiny ones and 2 off-screen or behind ones none); a wall hiding the nearest moves its view to the next; one view stays with its holder against a slightly larger rival and moves to a 1.4 × larger one;
  - an eye inside a pocket gets the pass-through view (screen mode, camera at the eye carried through the link); "off" frees every view; render height steps and caps;
  - 24 portals give exactly four views at the high level (cost printed);
  - the presets set the level (Low → low, Ultra → high, a changed level makes the preset Custom); the first-person head is on the self layer with its shadow and back on layer 1 in world view; the layers are distinct from the terrain and door layers.
- `test_gen_portals`: the built arena holds one surface per portal.
- ENet pair `host_portal_gen`/`client_portal_gen` (C) (testing_diagnostics.md): standing 6 m before a portal, the host's own camera gets a live view whose camera stands at its eye carried through the link (within 5 cm; breathing moves the eye), and the camera skips the self layer and holds the live flag. Clean and under 80 ± 30 ms lag and 5 % loss.
- `portal_probe` 37/37 unchanged.

**Decisions:** PBZ-103:
- **Window views instead of screen-space views.** An off-axis camera whose near plane is the exit's opening clips behind the exit exactly (no oblique projection exists in Godot 4.7), and its texture is valid wherever the opening is seen from, so its resolution follows the opening's size on screen, not the screen's.
- **A lined pocket instead of a membrane.** The lining shows the projected view on whatever inner face a ray meets: the image stays correct while the camera's near plane cuts the opening plane, and the pass-through view covers the frame before the body traverses.
- **One level of views.** Deeper recursion would need a separate view per path (the same portal seen through two others needs two images), multiplying passes. Portals seen in a view show their coloured surface. This satisfies "avoid rendering unlimited recursive views" at every level.
- **Budget by screen height with hysteresis**, occlusion only for the candidates examined.
- **The head on its own layer** instead of shadow-only casting, so portal views show the whole local character.

**Outstanding:**
- GPU look and cost: views through rotated and elevated exits, the rim, the swirl surfaces, the pass-through moment, the self view, cost per level with several visible portals. NOT RUN (headless only; PBZ-159 measured the CPU side and the render targets each level asks for, "Render load"): HUMAN TEST REQUIRED.
- The frames' glowing trim in the group's colour is done (PBZ-180, "Portals/Trim_<id>"); its GPU look: HUMAN TEST REQUIRED.
- A player's body crossing the plane shows inside the opening until it traverses (the part past the plane is not drawn at the exit). Accepted: one frame or so.
- Readability and feel of portal views in play: HUMAN TEST REQUIRED.

## Routes through portals (PBZ-104)

**Purpose (PROCEDURAL_GENERATION.md §7 "support arenas with many interconnected portals. Validate ... sufficient clearance, readable entries and exits, and a safe route from each spawn", §9 "Account for chosen gravity, ... and portals where needed ... prove basic spawn exit and usable arena connectivity", §6 "Hazard density and combinations may be extreme, including portal-heavy maps", GEN-05, GEN-10):** some arenas get dense portal networks, and every arena with portals has its finished routes validated with the portals and their frames.

**Code:**
- `GenPortalStage`: the portal-heavy draw (`HEAVY_DIAMETER_PER_GROUP` 20 m).
- `game/generation/stages/gen_route_stage.gd` (`GenRouteStage`, stage `routes`, no random stream; last in `ArenaGenerator.standard()`).
- `GenWalkGrid.build(terrain, hazards, ctx, portals)` (`_close_pockets`); `GenReach.analyze(..., portals)` (`front_region`, `FRONT_MATCH`, `portal_edges`); `GenReachStage.evaluate` (the reach stage's analysis and checks, shared by both stages).
- `PortalKit.frame_boxes` (the slab's height, below).
- Tools: `tools/gen_sweep.gd --portals=on|heavy` forces portals (heavy: every arena with portals portal-heavy); `tools/arena_map.gd --reach=1` colours the routes model of arenas with portals.

**Configuration** (generation profile, `BalanceConfig` group "Generation", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `portal_heavy_chance` | 0.2 | chance that an arena with portals is portal-heavy |
| `portal_heavy_groups` | 6 | most groups in a portal-heavy arena (0–8: eight rings of three fill `MAX_PORTALS`) |

**Portal-heavy arenas:** after the `portal_chance` draw, an arena with portals is portal-heavy with `portal_heavy_chance`. It then targets half to all of min(1 + diameter / 20 m, `portal_heavy_groups`) groups (a 100 m arena: 3 to 6 groups, up to 18 portals) instead of 1 to min(1 + diameter / 45 m, `portal_max_groups`). Each group is still a pair or a ring of three, placed by the same rules (sites, regions, separation, clearances), so dense arenas get fewer groups where sites lack. The stage's note says "portal-heavy". The mountain families still get no portals (decision below).

**Routes model with portals:**
- **Walk grid.** With the arena's portal records, the floor under each lintel (the pocket and the 10 cm lip in front of the opening, within the opening's width) is unusable: walking into an opening leads through the portal, never onto that floor. A frame's top stays a small walkable region that players leave by stepping off.
- **Portal transitions.** Walking into a portal from the ground in front of it leads onto the ground in front of its exit. The ground in front is the usable top layer 1.5 m before the opening, level with the sill within 5 cm (`front_region`; the rule the portal stage places by). Each portal adds a transition of mode **walk** from its front region to its exit's front region (`portal_edges` counts them; none when both lie in one region).
- **Route modes.** The breadth-first searches start with walk (portal transitions only), so a region joined to the main region through portals both ways is tagged walk. A ring joins its regions one way each, and the cycle leads back.

**Route stage (`GenRouteStage`, last; arenas with portals only):** rebuilds the walk grid on the final terrain (pads and frames included) with the pockets closed, analyses it with the portal transitions and runs the reach stage's checks on it (`GenReachStage.evaluate`):
- every spawn on a usable open-sky top layer of the main region within its refill station: a frame that cuts a spawn's walking exit rejects the candidate even if a portal leads around it (spawn access never depends on a portal);
- no trap of 2 m² or more without an escape (frame tops and regions opened by portals included);
- main share at least 0.5 (regions joined through portals both ways count); at most 2048 regions.

Then per portal: usable ground in front of it ("portal<k> has no usable ground in front") on a region with a route there and back ("portal<k> stands off every route"). Arenas without portals: the note "routes: no portals", nothing added.

**Definition (`routes`, arenas with portals only):** the reach record's form on the final model, {`gravity`, `regions` (its own region numbers), `shares`}, plus `portals`: [{`id`, `region` (routes region "r<k>" of its front), `tag`}] in portal order. Rebuilding it from the definition alone gives the same record. The `reach` record keeps describing the terrain before pads and frames, which the features' `region` fields refer to. The graph and its grid stay in `ctx.cache["routes"]` and `["route_grid"]` for later stages (objectives and loot, PBZ-105 onward).

**Model defects found by the portal-heavy validation (fixed):**
- **Phantom floor inside the frame.** The back slab ended exactly at the lintel's underside. The walk grid's downward scan stepped past the slab's top, coplanar with that underside, and reported floor inside the slab under the lintel. The slab now rises half the lintel's height into it (`PortalKit.frame_boxes`), so no two faces of a frame meet in one plane across a column.
- **One level of a multi-level region hid the others.** `GenReach` tried landing candidates nearest bucket first and gave up on a target region after two blocked flight paths per point. When a region spans several levels, such as a roof joined by walking to the ground under it, a frame top on the roof spent its tries on the ground under the roof and found no way down. It now skips a candidate under a ceiling lower than the flight's top (head height above the higher end), and a takeoff under one, before any path check and without counting a blocked path. The ceiling makes that flight impossible whatever lies between.
- Before both fixes, 12 of 300 portal-heavy arenas had a candidate rejected for such a "trap", and frame tops never had a way down in the model (PBZ-100's note). Arenas without portals can now find transitions the old search missed, so their `reach` records may differ (seed-derived; the generator version stays 1 until the first distributed build, PBZ-079).

**Measured (development PC, shared with a running game):**
- `tools/gen_sweep.gd --seeds=300 --portals=heavy`: 300 generated, no fallback or failure, 2 rejected candidates (both topology: islands extent); the route stage costs 31 054 work units per accepted arena (spawns 53 828; budget 1 000 000); time per arena mean 631 ms, 95th percentile 1.80 s, worst 3.45 s (seed 203). Before the two model fixes below: 14 rejected candidates, 12 of them route-stage "traps" on frame tops, mean 795 ms.
- `tools/gen_sweep.gd --seeds=300` (default profile): 300 generated, no fallback or failure, 3 rejected candidates (topology, spawns, reach: one each); the route stage runs only for arenas with portals, 12 135 work units per accepted arena on average; time per arena mean 576 ms (446 ms at PBZ-100), 95th percentile 1.65 s, worst 3.64 s, on the shared PC under varying load.
- Unit test, portal-heavy forced, 2 arenas per family: 16 arenas: 15 groups (1 ring), 31 portals, 3 off the main region, at most 6 groups in one arena (the 4 mountain arenas get none); 15–19 s for the 16 arenas and their replays (debug build)

**Tests:**
- Unit `test_gen_portal_routes`:
  - the profile keys, with out-of-range values refused;
  - walk grid: the floor in the pocket is closed with the portals given (usable without them); the ground before the opening and the frame's top stay usable;
  - islands 16 m apart: unreached without portals; a pair makes the far island a walking route both ways (2 transitions; the fronts in the right regions); the frame top is escapable. The stage passes them and lists both portals on walking routes;
  - a ring of three islands: each a walking route both ways (3 transitions);
  - a courtyard walled in 12 m high: a trap for the reach stage, a walking route both ways with a portal inside;
  - rejections: a frame standing in the only passage between a spawn and the main area (the layout without it passes), a portal facing a wall 1 m away, portals on a 12 m block; without portals the stage adds nothing;
  - generated arenas, portals forced on and portal-heavy, 2 per family: generated without the fallback; the PBZ-100 rules hold (`_portals_problem`); every portal on a walking route; the `routes` record reproduced from the definition alone (`_routes_problem`); more groups than `portal_max_groups` allows; deterministic.
- `test_gen_portals`: its level-ground check now samples the margin at the placement rule's own points (`rect_level`: a lattice at most 1 m apart, edges included) and the footprint itself at 5 × 5 points. Before, it also probed margin points between the rule's samples; the heavy draw changed which arenas the test generates, and a donut arena's outer edge curved into the margin between samples, 1 m beside a post (the frame and its approach on level ground). The check now covers every point the rule guarantees.
- `test_gen_reach` (records rebuilt from the definitions), `test_gen_features`, `test_gen_pads`, `test_gen_platforms`, `test_gen_collapses`: unchanged, passing.
- ENet pair `portal_gen` (signatures of arenas with the `routes` record agree on both peers; traversal and the shot through the portal): PASS clean and under 80 ± 30 ms lag and 5 % loss (seed 4109, 3 portals). The `gen`, `plat_gen` and `bridge_gen` pairs PASS on the re-rolled arenas; `lava_gen` PASS clean and impaired after its placement fix (combat.md "Lethal hazards").

**Decisions:** PBZ-104:
- **A final route stage** rather than portals before the reach stage. Portal sites need the reach regions (members off the main region need a way back), and frames change the routes, so the finished arena is validated once more at the end, only when it has portals. Every earlier stage and record stays as it was.
- **Walking through a portal is the easiest transition** (mode walk: no jump, no timing), so regions joined both ways count as main for the share. Spawns still need a walking exit on the main region itself.
- **A separate `routes` record** rather than a rewritten `reach`: the final model's region numbers differ from those the features refer to.
- **Dense networks are more groups**, not a new topology: pairs and rings of three, up to 6 groups (18 of the 24 portals the records allow).
- **The mountain families keep no portals.** Frames need level ground. Plinths on slopes would make every site a jump-only step, and the mountains' theme is sliding and climbing. Portal-heavy layouts belong to the six families with level ground; revisit after playtests if wanted.

**Outstanding:**
- Portal-heavy arenas in play (readability, orientation, spawn pressure through portals): HUMAN TEST REQUIRED.
- Rendering cost with many portals in view: CPU side and render targets measured by PBZ-159 ("Portal views", "Render load"); GPU time HUMAN TEST REQUIRED (PERF-02).

## Objective zones (PBZ-105)

**Purpose (PROCEDURAL_GENERATION.md §3 step 6 and §10 "Select zero, one or multiple active scoring zones ... Generate zone transforms, volumes, activation/relocation schedule and IDs with the seed ... Avoid placing zones inside geometry or completely outside usable space; difficult optional zones are allowed", GAME.md §10, BALANCE.md §9, GEN-12, OBJ-01):** every arena draws its optional King of the Hill layout from the seed: none (combat only), one stationary hill, a hill relocating through several locations on a fixed schedule, or several simultaneous hills. Zones lie on usable ground, clear of lava, features and spawns. Combat scoring applies on every arena.

**Code:**
- `game/generation/objective_kit.gd` (`ObjectiveKit`): the record, `contains`, `active` (the schedule), `objectives_error`, `summary`.
- `game/generation/stages/gen_objective_stage.gd` (`GenObjectiveStage`, stage `objectives`, stream `objectives`; in `ArenaGenerator.standard()` after `routes`, before `loot`).
- `GeneratedArena`: the `objectives` record, the `Objectives` markers, `set_zone_active`, `describe()` (" · 2 hills"); `definition_error` checks the record.
- `GenSweep`: objective counts in sweep reports; `tools/arena_map.gd`: zones as gold rings (a sequential hill's later locations paler).
- In play (occupancy, contest, points, tinted markers): objectives.md (PBZ-106).

**Configuration** (generation profile, `BalanceConfig` group "Objectives", BALANCE.md §9, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `objective_mode_weights` | 35, 30, 20, 15 | weights of none, single, sequential, multiple (`BalanceIds.ObjectiveMode`) |
| `multiple_zone_count` | 2–3 | zones of a multiple draw (2 ≤ least ≤ most ≤ 8; the profile holds [least, most]: the canonical encoding has no Vector2i) |
| `sequential_zone_count` | 3 | locations of a sequential hill (2–8) |
| `sequential_zone_seconds` | 60 | seconds each location stays active (5–600) |
| `hill_radius` | 3.5 m | zone radius for two players |
| `hill_radius_per_player` | 0.1 m | added per player beyond two (eight players: 4.1 m) |
| `hill_min_radius` | 2.5 m | the smallest radius narrow ground may shrink zones to |
| `elevated_hill_chance` | 0.25 | chance that a zone seeks elevated ground |

**Record (`objectives`, every arena):** {`mode` (`ObjectiveKit.MODES`: "none", "single", "sequential", "multiple"), `period` (s per location of a sequential hill; 0 otherwise), `zones`: [{`id` "zone<k>", `center` (the ground point at the zone's middle), `radius`, `bottom`, `top` (world heights of the cylinder), `order` (k), `elevated`, `tag` (route difficulty of its ground: walk, baseline, skilled or upgrade)}]}. A zone is an upright cylinder: a position is inside when its horizontal distance to the centre is at most `radius` and its height lies within [`bottom`, `top`] (`ObjectiveKit.contains`). Activation is a pure function of the combat clock (`ObjectiveKit.active`): every zone is active all round, except a sequential hill's locations, which take turns: location `order` during [order × period, (order + 1) × period) of each cycle through all of them (3 × 60 s fills the 180 s round once). The occupancy and contest rules use it from PBZ-106, the runtime activation from PBZ-107. Definitions without the record (before PBZ-105) count as "none". `objectives_error` refuses unknown modes, a zone count or period that does not fit the mode (single: 1; sequential and multiple: 2–8; a period only for sequential), more than 8 zones, repeated ids or orders, a centre outside its cylinder or out of range, a radius over 20 m, a cylinder over 40 m high, and a tag "none".

**Stage (`GenObjectiveStage`):**
- **Draws first.** The mode, the zone count (multiple: within `multiple_zone_count`), each zone's elevated wish and a placement salt are drawn before anything is placed, so the stream's use does not depend on the terrain. A "none" draw writes `ObjectiveKit.none()` ("objectives: none (combat only)").
- **Ground.** The reach model of the finished arena: the routes model on arenas with portals (PBZ-104), the reach stage's otherwise. Sites are usable layers (under roofs too, where their headroom allows) of a region with a route there and back (tag below none) that is escapable, on a lattice of 4 cells (2 m), wider on huge arenas so at most about 3000 sites are considered. Each site has a free radius: the room clear of lava (1.5 m), of every feature's reach (1 m; moving platforms and bridges along their whole path) and of every spawn slot (3 m: no zone over a spawn or its refill station).
- **Radius.** `hill_radius` + `hill_radius_per_player` per player beyond two. Where the drawn zones do not all fit, smaller radii in 0.5 m steps down to `hill_min_radius`; every zone of an arena shares the radius that placed the most zones (the largest first).
- **Cover.** At least 60 % of the disc's cells must be standable: a usable layer of the site's own walking component within 1.5 m of the site's height. Cover or a small gap inside the disc is fine. The cylinder spans the standable ground from 0.5 m below its lowest to 3 m above its highest point, cut at the lowest ceiling over it but never lower than 1.9 m above the highest ground. So no zone stands inside geometry or outside usable space.
- **Choice.** Zone 0 is a random site of the main area when one fits (the main fight). Later zones are random sites at least 30 % of the arena's width from the earlier ones where possible (farther counts no more), always 2 × radius + 4 m apart. A zone wishing to be elevated takes a site raised above its surroundings when one fits: the ground 2 m lower, or void, on at least 6 of 8 points 3 m beyond the largest radius (a roof, a plateau, a peak). The others prefer ground with a basic route there and back (walk or baseline). Difficult zones (skilled or upgrade routes) remain possible where nothing else fits. One pass over the sites ranks the 16 best for the cover check; at most 48 sites per zone may fail it before the zone gives up at that radius.
- **Fewer zones than drawn.** The zones placed are kept: a sequential or multiple draw with one zone becomes a single hill, with none a combat-only arena; the note says "(drawn …)". Objectives never reject a candidate (except an exhausted work budget, like every stage).
- Note: "objectives: sequential, 3 zones of 3.7 m (1 elevated; walk,baseline,walk), 1309 sites".

**Arena markers:** `Objectives/Zone_<id>` per zone, in record order: a dashed gold ring projected on the ground over the disc (ground only), an unshaded wall around the cylinder without caps fading upward, and six lamps on the rim lit in the zone's tint (PBZ-180; hidden on a preview). A zone's marker is shown while it is active; at build time its activation at the combat phase's start (a sequential hill shows its first location). `set_zone_active(id, on)` switches it; at run time `show_zone(index, on, tint, preview)` shows, tints and previews it (objectives.md, PBZ-106 and PBZ-107). The HUD's objective status is PBZ-130.

**Measured (development PC, shared with a running game):**
- `tools/gen_sweep.gd --seeds=300` (default profile): 300 generated, no fallback or failure, 3 rejected candidates (all topology: islands extent); objectives none 95, single 92, sequential 65, multiple 48 (weights 35/30/20/15), 4 arenas with fewer zones than drawn; 402 zones, 62 elevated, 5 on skilled or upgrade routes; the stage costs 2 498 work units per accepted arena on average (spawns 54 357; budget 1 000 000); time per arena mean 400 ms, 95th percentile 1.14 s, worst 2.84 s (seed 237), on the shared PC under varying load. Timed apart on the five slowest seeds, the stage adds 0–120 ms (seed 294: 560 ms with it, 440 ms without; seeds 237 and 230 equal within noise).
- 40 seeds (4 players, scratch probe): none 10, single 15, sequential 9, multiple 6; one sequential draw on a 37.5 m island arena had no site (none); 57 zones, 14 elevated, tags walk 52, baseline 4, upgrade 1; at most 7 938 work units in the stage.
- Unit test, modes in turn, 2 arenas per family: 16 arenas (none 5, single 4, sequential 3, multiple 4), 24 zones, 6 elevated, 1 with fewer zones than drawn; 17.9 s with replays (debug build). Since PBZ-109's profile change (other arenas for the same seeds): none 5, single 4, sequential 4, multiple 3, 24 zones, 11 elevated, 1 on a skilled or upgrade route, 1 with fewer zones than drawn.

**Tests:**
- Unit `test_gen_objectives`:
  - the profile keys, out-of-range values refused;
  - `ObjectiveKit`: the cylinder's edges, the sequential schedule (−5 s and 0 s: location 0; 60 s and 119.9 s: 1; 125 s: 2; 180 s and 200 s: 0 again), other modes always active; valid records pass, nine malformed ones are refused; summaries;
  - controlled terrain (reach stage, then the objective stage): a single hill in the main area of a flat 40 m plate (radius 3.5 m, 4.1 m for eight players; an elevated wish with no raised ground still places it); a "none" draw writes the combat-only record; three simultaneous hills and a three-location sequential hill (60 s) around a lava pool with a spawn at the centre, apart and clear of both; an elevated wish takes a raised 7 m block 2.5 m high (a route harder than walking); a 10 m plate fits one of a multiple draw (a single hill, "(drawn multiple)"), a 3 m plate none ("none (drawn single)");
  - generated arenas, 2 per family, the modes drawn in turn (elevated chance 0.5): accepted without the fallback, valid records within the draw, each zone on the terrain at its centre with its cylinder around it, clear of lava, features and spawns, apart; deterministic (`_objectives_problem`);
  - the arena: a marker per zone (`arena_stats.zones`), a sequential hill shows only its first location and `set_zone_active` switches markers; a combat-only arena has none and no hill in `describe()`; a definition without `objectives` is accepted, a malformed record refused.
- ENet pair `lava_gen` (OBJ-01): objective weights forced to none on both peers; on the combat-only arena (no zone, no marker) the host's hits and credited lava death score, and the host leads the round (`ScoreLedger.leaders`, the settlement's own rule): PASS (seed 4106: host 21 points, client 0). The `gen`, `plat_gen`, `bridge_gen` and `portal_gen` pairs compare the signatures of arenas carrying objectives on both peers: all PASS (the `gen` cycle's arenas include a moving hill of 3 spots and a single hill).

**Decisions:** PBZ-105:
- **Objectives are optional and never reject an arena.** Geometry that fits fewer zones than drawn gets fewer zones ("conditional on compatible geometry", BALANCE.md §9); a combat-only arena is valid. "No accidental mandatory hill" (GEN-12) is read as: zones are drawn, never forced; no zone covers a spawn or its station; combat scores everywhere.
- **Moving means relocating.** The sequential hill is the moving hill: fixed locations active in turn on a schedule fixed by the seed (GAME.md §10 "predetermined/generated, not a spontaneous environmental event"); a zone gliding along a path is not generated.
- **The elevated hill is a wish per zone** (`elevated_hill_chance` 0.25, added): a provisional reading of PROCEDURAL_GENERATION.md §10's "elevated hill" variant, tunable like the other weights.
- **Last stage, on the finished arena**, using the routes model where portals exist, so zones on islands reached only through portals are possible; the zone stores only its route `tag`, not a region number (the two models number regions differently).
- **One radius per arena**, shrinking where ground is short: equal zones read and score alike.
- **The profile holds `multiple_zone_count` as [least, most]:** a `Vector2i` made the profile digest unencodable and every request invalid (found by the first sweep).

**Outstanding:**
- The HUD (PBZ-130), recovery of objective state (PBZ-114); the zone look is done (PBZ-180).
- Zones in play (readability of rings and walls, elevated and difficult zones, radius per player count): HUMAN TEST REQUIRED; the markers' GPU look NOT RUN (headless only).

## Loot (PBZ-109)

**Purpose (PROCEDURAL_GENERATION.md §3 step 7 and §11 "Generate loose pickups, chests, lockers and hidden stashes ... Some loot is obvious; some is hidden or on challenging parkour routes ... Do not place loot inside collision or unreachable areas unless intentionally discoverable", GAME.md §10, BALANCE.md §10.1, GEN-11, ECO-02):** every arena carries money to find, scaled by the player count: loose pickups, chests, lockers and hidden stashes, some in plain sight, some hidden with a subtle clue, some on parkour routes or raised ground. Nothing lies inside geometry, outside the arena or on ground without a way there and back; where the terrain does not fit, the arena gets less loot rather than loot in invalid places. Collecting it in play: objectives.md "Loot (PBZ-109)".

**Code:**
- `game/generation/loot_kit.gd` (`LootKit`): the record, `item`, `contains` (the pickup volume), `reward_of`, `total`, `counts`, `loot_error`.
- `game/generation/stages/gen_loot_stage.gd` (`GenLootStage`, stage `loot`, stream `loot`; last in `ArenaGenerator.standard()`, after `objectives`).
- `BalanceConfig.loot_budget_for` (the budget formula's one definition; `loot_budget` delegates to it).
- `GeneratedArena`: the `loot` record, the `Loot` nodes, `loot_record()`, `show_loot(index, on)`, `arena_stats.loot`; `definition_error` checks the record. `MatchWorld` (other maps): no loot.
- `GenSweep`: loot per kind, money placed against the budget, arenas where a planned special item found no site.

**Configuration** (generation profile, `BalanceConfig` group "Economy", BALANCE.md §10.1, provisional):

| Key | Default | Meaning |
| --- | --- | --- |
| `loot_budget_base`, `loot_budget_per_player`, `loot_budget_variation` | 80, 30, 0.25 | budget (base + per player × generation players) × (1 ± variation): two players 105–175, eight 240–400 |
| `loot_loose_value`, `loot_chest_value`, `loot_stash_value`, `loot_treasure_value` | 15, 40, 65, 100 | money per loose pickup, chest or locker, hidden stash, parkour treasure |
| `loot_treasure_chance` | 0.6 | chance of a parkour treasure (added) |
| `loot_max_stashes` | 2 | hidden stashes drawn from 0 to this (added) |
| `loot_max_chests` | 2 | chests or lockers drawn from 1 to this (added) |

Validation refuses a treasure chance outside 0–1, stashes or chests outside 0–8, a budget variation outside 0–0.9, a negative budget term and values outside 0–`LootKit.MAX_VALUE` (100 000).

**Record (`loot`, every arena):** {`budget` (the money aimed at), `items`: [{`id` "loot<k>" (k: its index and its claim bit in `Economy`), `kind` (`LootKit.KINDS`: "loose", "chest", "locker", "stash", "treasure"), `point` (the ground point it stands on, quantized like terrain pieces), `value` (money), `tag` (route difficulty of its ground: walk, baseline, skilled or upgrade)}]}, in placement order (treasure, stashes, chests and lockers, loose pickups). A locker is a chest's reward with another look (`reward_of`). Pickup volume: feet within 1 m of the point horizontally and from 0.5 m below to 1.6 m above it (`contains`). Definitions without the record (before PBZ-109) have no loot. `loot_error` refuses a budget or value outside 0–100 000, more than 64 items, an id that is not "loot<index>", an unknown kind, a nonfinite or out-of-range point, a non-integer value and a tag "none".

**Stage (`GenLootStage`):**
- **Draws first.** The budget (`loot_budget_for` with a drawn unit), then the plan: a treasure with `loot_treasure_chance`, 0 to `loot_max_stashes` stashes, 1 to `loot_max_chests` chests (each a locker with chance 0.4), then a placement salt. The plan is trimmed from its end (chests, then stashes, then the treasure) until its value fits the budget; the rest of the budget becomes loose pickups. The stream's use never depends on the terrain.
- **Sites.** The reach model of the finished arena (the routes model on arenas with portals, the reach stage's otherwise), on a lattice of 2 cells (1 m), wider on huge arenas so at most about 6000 cells are considered: every usable layer (under roofs too) of a region with a route there and back (tag below none) that is escapable, clear of lava (1.5 m), of every feature's reach (1 m; moving platforms and bridges along their whole path), of the spawn slots (3 m) and of the objective zones (1 m beyond their radius). Classes: easy (a walk or baseline route), hard (a skilled or upgrade route, or raised above its surroundings by the objective stage's test at 3 m: a roof, a plateau, a peak), covered (no open sky above: under a roof, an arch, an overhang), main area or outskirts.
- **Placement**, in plan order, each item at least 3 m from the others: the treasure on a hard site; a stash on a covered site, else on the outskirts; chests and lockers on easy ground, else anywhere; loose pickups on easy ground (every third anywhere, so some lie on parkour routes), else anywhere. Among a class's sites, the one farthest from the items so far (counted up to 12 m) plus a jitter below 4 m (from the salt, per site and item) wins: loot spreads over the arena, deterministically. A special item without a fitting site pays its value into the loose pickups ("(no site for …)" in the note); when sites run out the arena has less loot. At most 64 items.
- **Never rejects** a candidate (except an exhausted work budget, like every stage); an arena with no site has no loot.
- Note: "loot: 3 items worth 120 of 130 (0 treasure, 1 stash, 0 chest, 1 locker, 1 loose; 1498 sites, 3 hard, 0 covered)" (seed 5000, two players: the 10 left is less than a loose pickup).

**Arena:** `Loot/Loot_<id>` per item, in record order, without collision (models PBZ-180, `FeatureLooks.loot_model`): two turning gold coins (loose), a wooden chest with a round lid, gold bands and a lock, a metal locker with vents and a gold handle, a cloth pouch tied with a gold band and a faint gold light (the stash's subtle clue: 0.25 energy, 2 m) or a large golden chest with gems and a bright light (the treasure: 1.2 energy, 4 m). Lights cast no shadows. `show_loot(index, on)` hides a collected item (LootPickups).

**Measured (development PC, shared with a running game):**
- `tools/gen_sweep.gd --seeds=200` (default profile): 200 generated, no fallback or failure; every arena has loot; 1 643 items: loose 1 208, chest 113, locker 78, stash 154, treasure 90; 44 770 of a 46 160 budget placed (97.0 %); 43 arenas with a special item without a fitting site, its value paid out as loose pickups (in an 80-seed probe all 17 such items were treasures: arenas without raised or difficult ground). The stage costs 23 832 work units per accepted arena on average (spawns 50 349; budget 1 000 000); time per arena mean 394 ms, 95th percentile 1.08 s (the objective sweep of PBZ-105: 400 ms and 1.14 s on the same shared PC, so no measurable change).
- 24 seeds (scratch probe, 2–8 players): every arena with loot, 231 items (189 loose, 14 chest, 8 locker, 11 stash, 9 treasure), 5 330 of 5 469 placed.
- Layouts sent to clients (descriptor replication) carry the record: at most 64 small items.

**Tests:**
- Unit `test_gen_loot`:
  - the profile keys and the budget formula (two players 105/140/175 at the variation's ends and middle, eight 320), out-of-range and negative plans refused;
  - `LootKit`: the pickup volume's edges, rewards, totals, counts; twelve malformed records refused;
  - controlled terrain (reach stage, then the loot stage): on a 40 m plate with a raised 7 m block, a roof slab on pillars, a lava pool and a spawn, a full plan places the treasure on raised ground (the block or the roof top), the stash under the roof, chests and loose pickups on walking ground, every item at least 3 m apart and clear of the spawn, the lava and the hill, within the budget; deterministic; a flat plate has no hard site (the treasure's value becomes loose pickups); a 3 m plate around the spawn has no site and no loot;
  - 9 generated arenas (2, 4 and 8 players): valid records within the budget, items on usable ground apart and clear of lava, features, spawns and zones, deterministic; the arena's `Loot` nodes match the record and `show_loot` hides and shows them (`_loot_problem`).
- ENet pair `loot_gen` (objectives.md "Loot (PBZ-109)"): PASS clean and with 80 ± 30 ms lag and 5 % loss.

**Decisions:** PBZ-109:
- **The plan is drawn before the terrain is read** and placement uses a salted jitter, not the stream, so the stream's use is fixed by the profile and the loot never shifts other stages' draws.
- **Hidden means covered or on the outskirts with a faint light** (a subtle visual clue; PBZ-148: a faint twinkle heard close by, ArenaSounds); **parkour means a hard site**: a skilled or upgrade route or raised ground, the same classes the objective stage uses.
- **A treasure is a fifth kind** (`loot_treasure_value`, BALANCE.md §10.1's "large treasure"), drawn with `loot_treasure_chance` (added); chests and lockers share a value and differ in look only.
- **Less loot rather than loot in invalid places:** an unplaced special item's value moves to loose pickups on valid ground; when sites run out, the rest of the budget is dropped (BALANCE.md §10.1).
- **Loot keeps clear of spawns and hills** (3 m and 1 m beyond the radius): no money on a spawn pad or inside a scoring zone, so hills and loot stay separate strategies (GAME.md §10).
- **No respawn and no runtime state in the record:** what has been collected is the economy's claims bitset (PBZ-061); the record is seed data only.
- **New profile keys change every arena.** The loot keys enter the generation profile's digest, which is part of the request bytes keying every stream, so each seed now yields a different arena than before PBZ-109 (as with every generation task's new keys; the generator version stays 1 until the first distributed build). Seed numbers quoted in earlier sections describe the arenas of their time; the tests search their seeds afresh. The new arenas exposed an over-strict check in `test_gen_pads` (a circle around a moving platform's path middle instead of its swept path; corrected).

**Outstanding:**
- Done since: pickup effects and sounds and the stashes' audio clue (PBZ-148, ImpactEffects and ArenaSounds), the HUD's loot notices (PBZ-130), the loot models (PBZ-180).
- Covered sites are rare (none on many arenas), so most stashes lie on the outskirts: revisit after playtests if they are too easy to find.
- Loot placement in play (finding hidden stashes, parkour treasures worth the climb, the amount per player count): HUMAN TEST REQUIRED; the items' GPU look NOT RUN (headless only).

## Rejections, fallback and diagnostics (PBZ-087)

**Purpose (PROCEDURAL_GENERATION.md §2.3 "Generation guarantee", §3 steps 7–8, §16, GEN-04):** every request ends in a validated arena or a clean failure within a bounded time, the same way on every machine, and it is always possible to see why candidates were rejected, whether the fallback was used, how long it took and where the work went, for one arena (F3, F5, the log) and for thousands (seed sweeps).

**Code:** `game/generation/gen_result.gd` (`GenResult` diagnostics), `game/generation/arena_generator.gd` (work per candidate), `game/arena/gen_sweep.gd` (`GenSweep`, aggregation and timing; a diagnostic harness outside the generation code since PBZ-088), `tools/gen_sweep.gd` (headless sweep tool).

**Rejection and fallback (pipeline of PBZ-076, completed):** candidates 0 … `generation_attempts`−1 run on their own streams; a rejected candidate records `{attempt, fallback, stage, reason}` and nothing it built survives. Then the fallback of the same request: the same stages with `ctx.fallback` and the same validation, each choosing its simplest valid option: selection the most likely size class for the player count, its middle diameter and the grassland biome; topology the plain open family (a round flat floor); hazards none; spawns and reach as for any candidate (spawn slots with walking access and refill stations, reachability without traps). It is a full arena with the same signature and reproduction rules; its resolved descriptor records `fallback` and the number of candidates tried. Only when the fallback is rejected too does the request fail (`FAILED`, no definition, never another seed). Bounds: at most `generation_attempts` + 1 candidates of at most `generation_work_budget` work units each; every loop is finite.

**Diagnostics (`GenResult`):** `elapsed_usec`: the wall time of the `generate()`/`reproduce()` call, set by the caller that timed it (`ArenaLoader`, `GenSweep`; 0 = not timed), never part of the definition, the signature or determinism: code under `game/generation` reads no clock at all (`test_gen_streams`). `candidate_work`: the work units of each candidate run, in order (deterministic). `notice()`: the player-facing text for the result (`FALLBACK_NOTICE` "This seed's arena failed its checks, so its simpler fallback layout is used.", `FAILURE_NOTICE` "The arena could not be generated from this seed.", or "" for a generated arena); the host announces a fallback arena to every player in chat and every peer logs the summary (PBZ-088, PBZ-089). `rejections_by_stage()`: [[stage, count]] in first-seen order. `summary()`: one line, "seed 0000-0000-0001R · 4 players · candidate 2 (2 rejected: reach ×1, topology ×1) · work 412 k · 182 ms" (FALLBACK or "FAILED: <error>" instead of the candidate; the time only when the caller timed the call). `report()`: the summary, every rejection with its candidate and that candidate's work, the accepted candidate's stage notes and work per stage. `rejection_lines()` and `describe()` as before.

**Sweeps (`GenSweep.run(generator, first, count, low, high)`):** seeds first … first + count − 1, generation player counts cycling low … high; counts generated, fallback and failed arenas and rejected candidates; (PBZ-105) objective modes of the accepted arenas, those with fewer zones than drawn, and zones placed (elevated, on skilled or upgrade routes); rejections per stage and per reason kind (`reason_kind`: the reason with its numbers replaced by "#", so counts and coordinates do not split one cause: "trap region # (# m², (#, #, #))"), in first-seen order; up to 12 fallback and failed seeds with their last rejection or error; time per arena (mean, 95th percentile, worst and the slowest seeds); work per stage over accepted arenas. `report(label)` prints it. PBZ-157 options (reverse order, identity lines, reproduction, stage times, details): "Representative and adversarial seed sweep" below.

**Sweep tool:** `<godot> --headless --path . -s res://tools/gen_sweep.gd -- --provider=none --profile=dev9 [--seeds=1000] [--first-seed=1] [--families=all|open,city,…] [--players=2-8] [--gravity=<multiplier>] [--portals=on|heavy]`: the standard pipeline with the active profile (`all`: the profile's own topology weights, one mixed sweep; listed families are forced one at a time; `--gravity` forces one entry of the gravity table, PBZ-093; `--portals` forces portals into every arena, `heavy` portal-heavy ones, PBZ-104). Exit code 1 when an arena FAILED. PBZ-157 adds `--order`, `--reproduce`, `--force-fallback`, `--signatures`, `--compare`, `--stage-times` and `--details` ("Representative and adversarial seed sweep" below). Since PBZ-096 the tool first prints compile errors for autoload names (`Builds`, `WorldSync`) along the launch pad → surface library → player chain: a `-s` script is compiled before the autoloads exist. The sweep then runs and reports normally; the messages are harmless.

**Measured at PBZ-087 (development PC, default profile, `tools/gen_sweep.gd --seeds=1000`, seeds 1–1000, 2–8 players, mixed families; the stages of PBZ-094 to PBZ-109 came later, current figures in the PBZ-157 section):** 1000 arenas generated, no fallback, no failure; 5 rejected candidates in total (0.005 per arena), all "islands extent # m for a # m arena" (topology); time per arena mean 228 ms, 95th percentile 588 ms, worst 1.48 s (seeds 210, 244, 216 over 1.3 s); average work per accepted arena topology 12 813, hazards 54, spawns 50 929, reach 706 units (budget 1 000 000 per candidate). The fallback is the exception it is meant to be; generation still belongs in the loading phase, off the frame (PBZ-088).

**Tests:** unit `test_gen_diagnostics`: with a stage vetoing every candidate, the real pipeline's fallback for every generation player count 2–8 is the plain open grassland floor without lava, with enough spawn slots and a main region holding the whole usable surface, identical when repeated and reproduced from its resolved descriptor; a fallback's notice, summary (counts per stage), report and work per candidate, untimed by the generator; a failure's notice, summary and empty definition; a generated arena's summary (the time only when the caller timed the call) and report; a reproduction signature mismatch is a failure with its reason; a sweep's counts, per-stage and per-kind rejections, fallback seeds and report; reason kinds; a mixed sweep of the standard pipeline (8 arenas, none failed, time statistics, work per stage). `test_gen_stages` (forced exhaustion, fallback rejected, budgets) unchanged; `test_gen_streams` (no clock in generation code) passes again since PBZ-088.

**Decisions:** PBZ-087:
- The fallback stays the same stages with conservative choices instead of a hand-made arena: it is validated, signed and reproduced like any candidate, so a fallback arena can never be the one unvalidated layout; its plain open floor at the most likely size is the topology with the fewest ways to fail.
- Diagnostics measure but never decide: only work units (deterministic) bound a candidate; wall time is measured by the callers outside the generation code (the first PBZ-087 version timed candidates inside `ArenaGenerator`, which `test_gen_streams`' no-clock scan rightly refused; fixed in PBZ-088 by moving all timing to `ArenaLoader` and `GenSweep` and reporting work per candidate instead), so a slow machine can never produce a different arena.
- Sweep reasons are grouped by stage and by kind with numbers masked: a thousand trap rejections with different coordinates are one line, and a new reason stands out.

**Outstanding checks:** whether players notice or mind fallback arenas: HUMAN TEST REQUIRED. (The F5 summary and report: PBZ-153 and PBZ-154; the representative sweep: PBZ-157 below.)

## Representative and adversarial seed sweep (PBZ-157)

**Purpose (PROCEDURAL_GENERATION.md §16, TESTING.md GEN-01, GEN-04, PERF-07):** evidence over thousands of seeds that the same request resolves to the same arena in independent processes and in any order, that rejections are real contract violations and stay rare, that exhausting the candidates always ends in the validated fallback of the same seed, and how long generation and loading take for the worst accepted arenas.

**Code:** `game/arena/gen_sweep.gd` (`GenSweep` options: `reverse`, `signatures` with `signature_line` and `compare_lines`, `reproducer`, `stage_times` with `time_stages`, `details`; the first seed of each rejection kind; the generated arena with the most rejected candidates), `tools/gen_sweep.gd` (options below), `tests/probes/arena_load_probe.gd` (loading through `ArenaLoader`).

**Sweep tool options (PBZ-157):** `--order=reverse` (last seed first, each keeping its player count); `--reproduce=on` (every accepted arena rebuilt from its resolved descriptor on a second generator, as a client does, and its signature compared); `--force-fallback=on` (a first stage rejects every candidate that is not the fallback: forced exhaustion); `--signatures=<file>` (one identity line per arena, "family seed players status attempt signature", sorted); `--compare=<file>` (this sweep's identity lines against a file another process, order or machine wrote: same, different, only there, only here, with examples); `--stage-times=on` (wall time per stage, measured by wrappers of the same names outside the generation code; the arenas are unchanged); `--details=<n>` (the full report, every candidate and its rejection, of the first n arenas with rejections). Exit code 1 also for a failed reproduction or any comparison difference.

**Arena loading probe:** `<godot> --headless --path . res://tests/probes/arena_load_probe.tscn -- --profile=dev7 --provider=none --arenas=<seed>:<players>[,…]` loads each arena through the real `ArenaLoader` and reports generation time on the worker, the frames that ran meanwhile, node building time and the longest frame; it fails on a load error, on generation without frames, or on a frame of `MAX_FRAME_MS` (500 ms) or more.

**Results (development PC, default profile, 2026-12-09; the owner's game was running, so times are an upper envelope rather than a benchmark):**

| Run (`tools/gen_sweep.gd`) | Arenas | Generated / fallback / failed | Rejected candidates | Time per arena: mean · 95 % · worst | Identity |
| --- | --- | --- | --- | --- | --- |
| `--seeds=1000` (seeds 1–1000, 2–8 players, mixed) | 1000 | 1000 / 0 / 0 | 9 | 883 ms · 2.34 s · 8.70 s (seed 868) | written |
| same, `--order=reverse`, separate process | 1000 | 1000 / 0 / 0 | 9 (same seeds) | 735 ms · 2.07 s · 5.30 s | 1000 same, 0 different |
| `--seeds=500 --first-seed=4611686018427387904` (2^62) | 500 | 500 / 0 / 0 | 3 | 479 ms · 1.35 s · 2.87 s | written |
| same, reverse, separate process | 500 | 500 / 0 / 0 | 3 | | 500 same, 0 different |
| `--seeds=300 --first-seed=9223372036854774000 --reproduce=on` (near the largest seed) | 300 | 300 / 0 / 0 | 3 | 467 ms · 1.17 s · 3.01 s | 300 reproduced, 0 failed |
| `--families=<each of the 8> --seeds=60` | 480 | 480 / 0 / 0 | 1 (temple) | per family 285 (donut) – 649 ms (temple) mean; worst 2.90 s (temple) | |
| `--gravity=0.1` and `--gravity=2.5`, 150 each | 300 | 300 / 0 / 0 | 4 / 0 | 398 / 474 ms · 1.06 / 1.39 s · 1.90 / 2.17 s | |
| `--portals=heavy --seeds=200 --reproduce=on` | 200 | 200 / 0 / 0 | 1 | 513 ms · 1.30 s · 2.08 s | 200 reproduced, 0 failed |
| `--players=8-8` and `--players=2-2`, 200 each | 400 | 400 / 0 / 0 | 1 / 2 | 567 / 253 ms · 1.45 s / 630 ms · 1.96 / 1.42 s | |
| `--force-fallback=on --seeds=1000 --reproduce=on` | 1000 | 0 / 1000 / 0 | 8000 (forced) | 223 ms · 435 ms · 545 ms | 1000 reproduced, 0 failed |
| same, reverse, separate process | 1000 | 0 / 1000 / 0 | 8000 (forced) | | 1000 same, 0 different |

In all, 6 680 arenas: 4 680 through the standard pipeline (3 180 distinct seed and setting combinations) and 2 000 forced fallbacks. None failed and no standard arena needed the fallback. 1 500 reproductions on a second generator all matched, and 2 500 arenas were identical in a second process run in reverse order. Seeds 1–1000, 2^62 + 0–499 and 300 seeds within 1 808 of the largest cover the range players actually get (random 63-bit seeds, GenDescriptor.SEED_MAX).

**Investigation of the rejected candidates (24 in the 3 180 distinct arenas, 0.75 %, never more than one per arena; `--details=1` on the first seed of each kind):**
- *topology: islands extent # m for a # m arena* ×13 (seed 288, 2 players: 35.4 m for a 48 m arena; rejected after 5 work units): the scattered islands cover less than `EXTENT_RANGE` of the diameter. A correct rejection of an arena that would leave most of its stated size empty; it costs almost nothing.
- *topology: soft_mountains: too flat to slide* ×6 (seed 630, 8 players: 16 % of the surface at 10° or more): the soft mountain family promises slopes for crouch sliding ("Topologies": rejected rather than repaired, about 1 % of forced soft mountains). A correct rejection.
- *spawns: only # spawn sites for # players* ×3 (seed 133, 8 players: 7 sites, rough mountains): a candidate without a clear, refillable spawn for every player. A correct rejection.
- *reach: trap region # (# m²) without an escape* ×1 (seed 136, 4 players: a 2 m² pocket on a donut): the trap rule (2 m² and more) at its smallest. A correct rejection.
- *routes: spawn# has no walking exit to the main area* ×1 (forced temple, seed 20019, 6 players, candidate 0; the route stage runs only on arenas with portals): on the final model (pads and portal frames added, portal pockets closed) spawn 4 had lost the exit the reach stage had validated before; the route stage of PBZ-104 is the safety net for exactly this. A correct rejection.
Every next candidate was accepted. Each kind occurs at 0.41 % or less and costs one more candidate (a few hundred milliseconds), so no generator change is made; the islands and too-flat kinds could be avoided at their source if PBZ-162's weight tuning ever shows a need. No accepted arena was invalid: every accepted arena passed the validation stages (spawns, reach, routes) and every reproduction rebuilt the same signature.

**Generation time and loading (PERF-07):** a stage-timed sweep (`--seeds=200 --first-seed=801 --stage-times=on`: mean 431 ms) spends most time building walk grids: spawns 187 ms per arena, then loot 60, routes 27, topology 25, the other stages 20 or less. The slowest arena (seed 868, 8 players, with portals) took 2.5–8.7 s between runs with the owner's game running; alone with stage times 5.6 s, of which spawns 1.56 s and routes 1.50 s (one walk grid each over a large arena; the routes stage rebuilds it on the final terrain with pads and portal frames), portals 0.56 s. Generation runs on a worker thread within the 45 s loading wait (`arena_load_timeout_seconds`, GEN-17), and work units, not time, bound a candidate, so a slow machine builds the same arena later rather than a different one. `arena_load_probe --arenas=868:8,875:8,272:7`: generation 2.5, 1.5 and 2.8 s on the worker while 372, 226 and 408 frames ran; node building on the main thread 255, 107 and 273 ms, which are also the longest frames (bound 500 ms). Node building has grown from the 2–45 ms of PBZ-088 with the dressing and art passes; it happens once per arena behind the loading screen.

**Tests:** unit `test_gen_diagnostics` (PBZ-157 part): eight seeds in reverse order on a fresh, stage-timed generator, each accepted arena reproduced on another, give identity lines identical to the forward sweep's; a changed signature, a line only in the reference and one only here are found; the first seed of a rejection kind and its report line; stage times in pipeline order; a failed arena's line. Regression (`tests/run_regression.sh`): `seed_sweep` (100 seeds, reproduced) and `arena_load` (seeds 868, 875, 272). The sweeps above are the representative evidence; rerun them with the commands in the table after generation changes.

**Decisions:** PBZ-157:
- Identity is compared as text lines keyed by seed and player count (and family), written by one process and read by another, instead of an in-process repeat: a repeat in one process cannot catch state leaking between generations or a difference between processes; reverse order catches the first, a separate process the second, and the same file can be carried to another machine.
- Stage times are measured by wrapping stages from the diagnostic harness (outside `game/generation`, which reads no clock), so timing never touches what is generated; the unit test checks that a timed sweep's identities equal an untimed one's.
- No generator change for the rejection kinds found: each is a correct contract rejection at 0.41 % or less with a cheap retry; changing the families to avoid them would change every seed's arena for no player-visible gain.
- Times measured beside the owner's game are reported as ranges, not as a benchmark (TESTING.md: never claim a target without measurement under stated conditions).

**Outstanding checks:** identity on a second machine (the laptop): run the mixed sweep there with `--compare=<the desktop's file>` (HUMAN TEST REQUIRED, needs the second PC); node building time with a GPU and the rendering pipeline on the slowest arenas (HUMAN TEST REQUIRED); generation times on lower-spec hardware (PBZ-163).

## Play measures for tuning (PBZ-162)

**Purpose (BALANCE.md §9 and §12, PROCEDURAL_GENERATION.md §4.1, PERF-07):** measure what the generated arenas give players, to tune the size, gravity and feature weights from evidence. BALANCE.md §9 asks to "validate encounter frequency and refill travel time rather than simply enlarging bounds".

**Code:** `GenSweep.play_report(values, move_speed)`, printed by `tools/gen_sweep.gd` after each sweep's report. It works per generation player band (2, 3–4, 5–6, 7–8) and reports, as lowest · median · highest:
- size classes against their configured weights, and the diameter;
- for the spawn slots a match of that size uses (the first ones, the most spread), each spawn's nearest other spawn and the meeting time when two players walk towards each other at the base gait;
- the straight distance from each spawn to the main area, and the time at the gait (a refill trip runs the other way);
- loot money per player.

Then, over all bands: gravity multipliers against their weights, families, and the share of arenas with each feature or hazard kind.

**Measured (seeds 1–1000, 2–8 players, default profile, 2026-12-09):** 1000 generated, 0 fallback, 0 failed, 9 rejected candidates; time per arena {TIMES}.

| Players | Arenas | Small · medium · large · huge (weight) | Diameter (m) | Nearest other spawn (m) / meeting (s) | Spawn to main area (m) / at the gait (s) | Loot per player |
| --- | ---: | --- | --- | --- | --- | --- |
| 2 | 143 | 66 · 25 · 7 · 1 % (65 · 25 · 9 · 1) | 35 · 49 · 179 | 16 · 41 · 173 / 1.0 · 2.6 · 10.8 | 5 · 21 · 91 / 0.6 · 2.6 · 11.4 | 50 · 68 · 85 |
| 3–4 | 286 | 36 · 43 · 19 · 2 % (40 · 40 · 17 · 3) | 35 · 64 · 175 | 10 · 38 · 134 / 0.6 · 2.4 · 8.4 | 5 · 25 · 91 / 0.6 · 3.1 · 11.4 | 36 · 53 · 70 |
| 5–6 | 286 | 23 · 44 · 27 · 6 % (20 · 45 · 30 · 5) | 36 · 76 · 175 | 6 · 31 · 110 / 0.4 · 2.0 · 6.9 | 2 · 26 · 107 / 0.2 · 3.3 · 13.3 | 31 · 43 · 57 |
| 7–8 | 285 | 6 · 33 · 46 · 14 % (10 · 30 · 45 · 15) | 36 · 95 · 179 | 6 · 33 · 85 / 0.4 · 2.0 · 5.3 | 2 · 31 · 106 / 0.2 · 3.9 · 13.2 | 29 · 39 · 51 |

- *Gravity:* ×0.1 4.7 %, ×0.5 14.9 %, ×1 59.4 %, ×1.5 16.5 %, ×2.5 4.5 % (weights 5 · 15 · 60 · 15 · 5).
- *Families:* 11–14 % each.
- *Objective modes:* none 34.8 %, single 31.7 %, sequential 20.9 %, multiple 12.6 % (weights 35 · 30 · 20 · 15, "conditional on compatible geometry").
- *Loot:* 97.0 % of the budget placed; no arena without loot.
- *Arenas with each kind* (configured chance, then geometry permitting):

  | Kind | Arenas | Chance |
  | --- | ---: | ---: |
  | Fans | 22 % | 0.3 |
  | Ice | 21 % | 0.25 |
  | Pads | 19 % | 0.35 |
  | Portals | 16 % | 0.3 |
  | Platforms | 13 % | 0.4 |
  | Lava | 12 % | 0.35 |
  | Collapse bridges | 10 % | 0.35 |
  | Water | 9 % | 0.3 |
  | Wind | 6 % | 0.25 |

  Mountains take no lava, platforms, bridges or portals, and pads and fans are rare at the gravity extremes (sections above).

**Reading:**
- *Sizes and gravity:* follow their weights within sampling noise.
- *Size by group:* the median arena grows with the group (49 m for two players, 95 m for eight), while the median spawn spacing stays at 31–41 m. Two players meet in about 2.6 s of walking; eight players' nearest opponent is about 2 s away.
- *Refill trip:* the median from the fight is 2.6–3.9 s. The longest, 11–13 s, happen only in the rare huge arenas, which are 1–15 % by group and valid rare outcomes (PROCEDURAL_GENERATION.md §4.1).
- *Close spawns:* the 6 m nearest spawns occur only when five to eight players share a small arena. That is the generator's `SPACING`; spawn protection covers it.
- *Loot:* a smaller group earns more loot per player (68 against 39), which BALANCE.md §10.1 intends (budget 80 + 30 per player).
- *Conclusion:* nothing contradicts the intent, so no weight changes (decision below).

**Decisions:** PBZ-162: weights unchanged.
- The measures confirm the configured distributions and give no evidence of empty arenas, long refill trips at typical sizes or spawn crowding beyond the documented rare cases.
- What to watch in playtests, and which keys to adjust, is in progression.md "Balance evidence and tuning".

**Tests:** unit `test_balance_evidence` (play measures counted per band over the used slots, lowest · median · highest).

## Developer seed, inspection and connectivity tools (PBZ-154)
In developer mode the F5 menu (testing_diagnostics.md "Developer menu (F5) and inspection (F4)") holds the generation tools of PROCEDURAL_GENERATION.md §15 (DEV-03, GEN-05):
- *Arena Report* (`DevArenaTools.report`): bounds, the overview camera's circle against them, spawn slots, the reach and route records, portals' tags, hazards and features, objectives, loot by kind (hidden kinds included, developer view only) and the generation summary of the arena this PC plays.
- *Validate This Arena* (connectivity probe): `ArenaGenerator.reproduce` of the played descriptor in the background; every validation stage runs again, spawn routes and reachability included, and the signature must match.
- *Test a Seed*: `ArenaGenerator.generate` of any seed for the session's players in the background, with the generator's full report (rejected candidates with their stage and reason, fallback, stage notes, work).
- *Next Arena Seed* (shared, host-validated and announced): the host's next arena (`MatchArena._next_descriptor`) uses the chosen seed once, before a planned rotation or endless arena; the pending seed is DevControl state (replicated, recovered). `--arena-seed` (PBZ-088) remains the command-line way to fix a session's sequence.
These tools read the definition every peer already holds; nothing is regenerated in the played world and no generation input changes except through the shared action.

## Arena instantiation and teardown (PBZ-088)

**Purpose (PROCEDURAL_GENERATION.md §2.2, §3 step 9 and §15 "Generation runs in the loading phase", GAME.md §3, GEN-15):** every round's arena is generated from its descriptor and built into the match world on every peer, without freezing frames, and freeing it leaves nothing behind: no geometry, collision, hazards, stations or nodes of an old arena in the next.

**Code:** `game/arena/generated_arena.gd` (`GeneratedArena`, a `MatchWorld`; scene `res://world/generated/generated_arena.tscn` = `GeneratedArena.SCENE`, the project's `game/match_scene` since PBZ-088), `game/arena/arena_loader.gd` (`ArenaLoader`), `game/match/match_arena.gd` (the descriptor and match in the arena record, match.md "Arena lifecycle"), the world loaders `ui/app.gd` and the e2e harness; `MatchWorld.respawn_view`; `TerrainBuilder.RENDER_LAYER`.

**Building (`GeneratedArena.setup(descriptor, definition, summary)`, before the arena enters the tree):** `definition_error` first (biome, terrain via `TerrainKit.terrain_error`, hazards via `HazardKit.hazards_error`, finite positive bounds and gravity, 1–8 spawn records in slot order with position, yaw, view and refill box; nothing is built otherwise). Then the nodes, so `MatchWorld._ready` finds them like in a hand-made map:
| Node | Content |
| --- | --- |
| `Look` | `ArenaLook.build(biome, extent)`: environment, sun, outline (extent: the terrain's larger horizontal size) |
| `Terrain` | `TerrainBuilder.build(terrain, ArenaLook.materials(biome))`: meshes per material and chunk, one body per surface, one shape per piece |
| `Hazards` | one flat mesh per lava record (`Lava_<id>`, 2 cm above its surface, the footprint triangulated, a shared molten paint-lava shader, `FeatureLooks.lava_material`, no shadow, meta `hazard_id`); no collision (the ground below carries players; contact resolution PBZ-099) |
| `SpawnPoints` | `Spawn<k+1>` Marker3D per slot: position and yaw of the record (facing the main area) |
| `RefillZones` | `RefillZone<k+1>` Area3D per slot: group `refill_zone`, meta `spawn_slot` = k, the record's box (4 × 3 × 4 m); monitoring and monitorable off (refills are geometric checks, `MatchWorld.in_refill_zone`) |
| `Objectives` | PBZ-105: `Zone_<id>` per objective zone: a gold ring decal over its disc (ground only) and a faint wall around its cylinder, shown while the zone is active ("Objective zones") |
| `SpawnPads` | `Pad<k+1>` Decal per station: a soft cyan ring projected onto the ground only (`cull_mask` = `TerrainBuilder.RENDER_LAYER`, a render layer every terrain mesh also has), never onto characters; glowing while a player refills (PBZ-136) |
| `Stations` | `Station<k+1>` per slot: the gas rack beside the spawn (PBZ-180, `FeatureLooks.refill_station`), no collision |
| `Dressing` | the set dressing (PBZ-180, `ArenaDressing`: scatter, backdrop, void mist), no collision, outside the signature |
`playable_bounds` = the definition's bounds (the elimination boundary, PBZ-084), `gravity_multiplier` = its `gravity` (PBZ-093), `hazards` = the lethal records for the runtime, `spawn_views` = the respawn view positions; `respawn_view(k)` looks from the slot's view at the chest (`GenSpawnStage.VIEW_TARGET` 1.2 m above the ground; hand-made maps: 4.5 m behind and 2.5 m above the spawn, `MatchWorld.respawn_view`), for the countdown presentation (PBZ-139). `describe()` ("rocky temple · 76.5 m · seed 0000-0000-0080C"), `generation_summary` (`GenResult.summary()`), `build_usec`, meta `arena_stats`.

**Loading (`ArenaLoader`, a Node the world loader adds):** `start(record)` with an arena record (`MatchArena.current_arena()`: serial, round, scene, descriptor, match). With a descriptor: `ArenaGenerator.standard()` (created on the main thread) runs on a `WorkerThreadPool` task, reproducing a resolved descriptor or generating a request; the generator touches only its own data. When the task ends, the arena scene is instantiated and `setup` builds its nodes on the main thread. Without one: the scene is loaded with `ResourceLoader.load_threaded_request` (hand-made maps such as the graybox arena). `finished(world, error)` delivers the world (not yet in the tree) and the loader frees itself; errors: an invalid descriptor, a generated scene without one, a failed generation (`GenResult.FAILURE_NOTICE` with the reason), a definition that cannot be built, a missing scene. `cancel()` (a newer arena, the lobby, leaving): generation cannot be interrupted, so the loader stays until its task ends (bounded by the generation budget), waits for it, frees anything built and delivers nothing; leaving the tree (exit) waits for a running task. `generate_ms`, `build_ms`, `result` (the `GenResult`).

**World loaders:** App and the e2e harness build every world through `ArenaLoader`: a round change's arena (`MatchArena.arena_requested`) and the match load (Session LOADING: the current match's arena record, `MatchArena.match_arena()`, which only returns the record of `Session.match_id`; with a generated match scene and no record yet, the load waits for it (`arena_changed`); otherwise the match scene). The App logs "Arena built: <summary> · generation N ms (worker)[ · layout N ms] · nodes N ms." and, for a fallback arena, the fallback notice as a warning (the host announces it to every player, PBZ-089). An arena of the session is verified against the host's resolution, and its failures are reported and recovered by MatchArena ("Descriptor replication and signature verification" below). A hand-made match scene that cannot be loaded leaves the match with the error (inherited behaviour).

**Teardown:** dropping the world (`queue_free`, WorldSync detaches it) frees every node, mesh, shape and body of the arena; only the biome toon materials and the lava and pad materials are shared and kept (bounded by the number of biomes). An arena being generated is cancelled instead. Nothing generated is replicated or recovered beyond the arena record: every peer rebuilds the same arena from it.

**Measured (development PC, headless):** node building 2–34 ms per arena (open 22, irregular 2, donut 2, islands 8, soft mountains 13, rough mountains 28, temple 34, city 34; one seed each); in the e2e cycle generation on the worker 88–599 ms and nodes 12–45 ms per arena (two runs, host and client); the loader kept frames running (36 frames during a 228 ms generation).

**Tests:** unit `test_generated_arena`: one arena per family (forced topology weights) built from its definition: one shape per piece, the look of its biome, one lava surface per record, bounds and gravity; in the tree: every spawn marker at its record's position and yaw, ground under it (a ray hits the arena's own terrain at the slot), inside the bounds, its refill station around it and not 6 m away, its respawn view at the record looking at the chest; the ground under each lava pool is terrain collision; after teardown a ray at the old spawn hits nothing and WorldSync holds no world. Five builds and teardowns of one arena leave the object, node, resource and orphan counts unchanged (2368 objects, 40 nodes, 271 resources, 0 orphans after each). Incomplete definitions refused (no spawns, negative bounds, NaN gravity, a broken piece, missing records); the graybox arena's default respawn view. `ArenaLoader`: generation on a worker while frames run, the same signature as a direct generation; reproduction of a resolved descriptor; a hand-made scene; a broken descriptor and a generated scene without one refused; a cancelled load finishes in the background, delivers nothing and frees itself. Unit `test_match_arena`: the record with descriptor and match (valid and malformed forms, eight players and a resolved descriptor in one message), the developer seed sequence for the connected players, the current match's record only. ENet e2e pair `host_gen:client_gen` (regression `gen`): see testing_diagnostics.md.

**Decisions:** PBZ-088:
- Generation on a worker thread and node building on the main thread: the generator is pure data and safe off the main thread; physics shapes and nodes are created where the physics server expects them, and building takes tens of milliseconds, within a loading screen.
- Every peer generates the arena from the replicated request (deterministic: the e2e pair compares the signatures); PBZ-089 added the host's resolution, the client's verification and the layout transfer.
- The arena record carries the match id so a match load never builds the previous match's arena when its record arrives before or after the session's load message.
- Generated arenas became the project's match scene; the graybox arena stays a fixture for the measured gameplay tests (`--match-scene=res://world/graybox/graybox_arena.tscn`; the e2e gameplay roles set it).
- Lava surfaces and station pads got a simple development look here so arenas were playable; their finished art is PBZ-180 (presentation.md "Environment art").

**Sounds (PBZ-147):** `ArenaSounds` (the last child, "ArenaSounds") gives portals, lava, fans, wind zones and moving platforms a looping ambience emitter (at most 16) and collapsing tiles their crack and fall; built from the same records on every peer, cosmetic, outside the signature (audio.md "Environment sounds").

**Outstanding checks:** the GPU look of generated arenas (lava, pads, biomes in game) NOT RUN (headless only, see presentation.md); host migration on generated arenas: covered since PBZ-114 by the ENet group `genrec` (a transfer and a crash mid-map, a crash during the next arena's load; recovery.md "Generated arena state"); real EOS sessions on generated arenas, loading time on slower PCs and with eight players: HUMAN TEST REQUIRED.

## Descriptor replication and signature verification (PBZ-089)

**Purpose (PROCEDURAL_GENERATION.md §2.2 and §15, GAME.md §9.4, GEN-01, GEN-04, GEN-14, GEN-17):** the host's own generation decides every arena, and every client plays exactly that arena (the same resolved descriptor and signature) or none. A client whose generation differs receives the host's layout once. A load that still fails is reported explicitly and recovered by a reconnection that keeps the player's place, never by playing a different arena.

**Code:**
- `game/arena/arena_loader.gd` (`ArenaLoader`: verification stages and the `Arbiter` authority; MatchArena for an arena of the session, that is a record with a serial and a match id while in a session; any other record is a standalone load that builds what it generates).
- `game/match/match_arena.gd` (`host_resolved`, `resolution`, `progress`, layout transfer, `load_failed`).
- `game/arena/arena_layout.gd` (`ArenaLayout`: the layout's wire form).
- `GeneratedArena.from_layout`.
- The world loaders (`ui/app.gd`, the e2e harness).

**Sequence:**
1. **Request.** The host's new arena record carries the generation request (seed, players, generator version, profile), replicated at once. Every peer starts generating it immediately, so clients generate in parallel with the host.
2. **Host resolution.** The host's loader hands its result to `MatchArena.host_resolved(serial, result)`. A successful result of the current request becomes the record's descriptor (resolved: candidate, fallback flag, signature), replicated reliably (also to reconnecting players and in snapshots); the host then builds its arena. A fallback arena is announced to every player in chat: "This seed's arena failed its checks, so its simpler fallback layout is used (seed …)".
3. **Host failure.** Nobody can hold an arena before its resolution, so a seed the host cannot generate is replaced in place by a new random seed and regenerated. Every replacement is announced: "The arena of seed … could not be generated, so a new seed is used." After `MatchArena.MAX_REGENERATIONS` (3) new seeds the load fails, and the host returns everyone to the lobby with the error (`load_failed`). A host loader still holding an older request regenerates the current one.
4. **Client check.** After generating, a client waits for the resolution of its arena serial (stage CHECKING, at most `ArenaLoader.RESOLUTION_TIMEOUT_MSEC`, 60 s).
   - Same request: the client builds its own result only when its resolved descriptor bytes are identical to the host's (candidate, fallback flag and signature).
   - Different request (the host replaced the seed): it reproduces the resolved descriptor, at most `MAX_RESTARTS` (4) times.
   - Anything else (another candidate or signature, a local generation failure, a failed reproduction): it logs both identities ("candidate 0, signature …; the host's candidate 1, signature …") and requests the host's layout (stage TRANSFERRING).
5. **Layout transfer:** one request per load.
   - Host side: requests are rate-limited per player (3, then 1 every 10 s). The host answers with the current resolved arena's layout, taken from its loader's result or, for a new host, from its own world. It sends `SnapshotTransfer` chunks, 4 per frame (`LAYOUT_CHUNKS_PER_FRAME`), or a refusal with a reason.
   - Client reassembly: each request gets a fresh receiver, and a host change re-sends the request to the new host.
   - `ArenaLayout.decode` checks the layout:
     - sizes are bounded before anything is decompressed (at most 1 MiB encoded and 256 KB transferred);
     - only plain values are decoded, never objects;
     - the definition must pass `GeneratedArena.definition_error`;
     - its canonical signature must equal the resolution's.
   - The client then builds the arena from the resolved descriptor and the received definition (`from_layout`; F3 "built from the host's layout"), at most `LAYOUT_TIMEOUT_MSEC` (20 s) after the request.
6. **Client failure.** Any of these fails the load, through `MatchArena.load_failed`: no resolution in time, an invalid resolution, a refused, invalid or late layout, or a request that keeps changing.
   - The client reports its failed stage to the host, which logs it.
   - It shows a notice: "This PC could not load the arena (…). Reconnecting to the host."
   - After 0.25 s it reconnects through the recovery loop as a returning participant, keeping its place. The reconnected match load reproduces the arena from the resolved record.
   - A second failure of the same arena (match id and serial, remembered across the reconnection), or a failure during the match load (no reconnection is possible there: inherited rule), leaves instead: "This PC could not load the session's arena: …" (title "Arena not loaded"; Retry and Rejoin as usual). This rules out reconnection loops, endless loading and playing a different arena.
7. **Promotion while loading.** A client that becomes the host while checking or receiving decides the arena with its own result.
   - An unresolved request is resolved by it, so a migration during loading resumes the same descriptor.
   - A resolved arena is kept when its result matches. Otherwise a new arena replaces it for everyone, since the new host has nobody to receive a layout from.

**Per-player status:**
- Each peer reports its loading stage to the host (rate-limited): generating, checking, receiving the layout or failed (`ArenaLoader.Stage`).
- The stages are kept in the arena record (`p`, match.md); a player who has loaded has none.
- The loading line shows them: "waiting for Bob (receiving the layout), Ann (generating)". F3 shows "resolved" and the layout and new-seed counters.

**Measured (development PC):**
- Layouts: 1.4–18.4 KB compressed (3.9–166 KB encoded), at most 21 chunks, over 48 seeds (6 per topology family); temples and cities compress best, mountains least.
- Every encoded definition decoded to the same signature.
- In the e2e pair (two runs; arena 1 has a random replacement seed) the client received layouts of 3.5 to 7.9 KB within one second of its request.

**Test aids:** set only by tests, never by the game.
- `ArenaLoader.test_mismatch`: arena serials whose client check counts as a mismatch.
- `ArenaLoader.test_fail_generation`: the host's next generations fail.
- `MatchArena.test_refuse_layout`: the host refuses every layout request.

**Tests:**
- Unit `test_arena_layout`:
  - an arena survives encoding, chunking and decoding with its signature;
  - 11 hostile forms are refused (empty, header only, declared sizes 0, above the limit and above the content, truncated, garbage, oversized, a list, a non-arena dictionary, an encoded object);
  - another signature and no signature are refused, and an oversized definition is not encoded.
- Unit `test_arena_verification` (a scripted arbiter):
  - a client builds its own result once the identical resolution arrives, after waiting for it;
  - a mismatch builds the host's layout after one request;
  - a real signature mismatch with a refused layout fails through the arbiter;
  - a replaced request is reproduced;
  - the host's failed seed is replaced through `host_resolved`, and the host gives up when told;
  - a promoted client decides with its own result;
  - no resolution, no layout and an invalid resolution end with errors.
- Unit `test_arena_resolution` (MatchArena):
  - the host's result resolves the request, and a fallback is announced;
  - the host serves its layout in chunks, and refuses another arena or under the test refusal;
  - stages appear in the loading line;
  - a client verifies a received layout, and another arena's layout, a broken chunk and no host connection are errors;
  - the failure policy reconnects at most once and never during the match load;
  - a failed seed is replaced in place 3 times before the host gives up, and another request is regenerated;
  - a resolved arena the host cannot build is replaced by a new arena.
- Unit `test_match_arena`: the `p` wire form, 7 more malformed forms refused (29 in all), the largest record 1008 bytes.
- ENet e2e pairs `mis_gen` and `fail_gen` (testing_diagnostics.md).

**Decisions:** PBZ-089:
- **Generate in parallel, then verify.** Clients generate the request in parallel and compare the full resolved descriptor afterwards, instead of waiting for the host and then reproducing. In the normal case this adds no latency.
- **Seed replacement.** A failed host seed is replaced in place before resolution, because nobody can hold the arena yet. A resolved arena is replaced by a new arena serial.
- **Layout wire form.** `var_to_bytes` plus Zstandard in `SnapshotTransfer` chunks, rather than a custom format: only plain values are decoded, and the canonical signature verifies the result. Measured layouts need at most 21 chunks.
- **Failure recovery.** A failed client reconnects through the inherited recovery loop, once per arena. A failure during the match load leaves, following the inherited rule that there is no recovery during the match load.
- **Timeouts are constants.** The waits are technical network limits (like StateSync's acknowledgement timeout), not balance values.

**Outstanding checks:**
- The layout transfer over real EOS P2P, and a real mismatch between two different PCs: HUMAN TEST REQUIRED (playtest stage 2, desktop and laptop). The chunks are `SnapshotTransfer`'s, which already carry snapshots over EOS.
- Host migration during a generated arena's load: the new-host paths are unit-tested; PBZ-114's group `genrec` (D) crashes the host one frame after the next arena begins, while every peer is still generating it, and the new host resumes the same arena (recovery.md "Generated arena state").
- The loading screen's presentation of the stages (PBZ-147).

## Full arena lifecycle (PBZ-111)

**Purpose (GEN-14 "Reconnect/migration mid-map: same authoritative descriptor and signature, mutable platform/objective/loot state restored; no regeneration into different arena", GEN-15 "Repeated rounds/custom rotations/endless regenerate: old geometry, portals, effects, timers and state freed; correct next descriptor, no stale collisions or resources", PROCEDURAL_GENERATION.md §15):** the generated arena's systems (terrain, lava, launch pads, moving platforms, breaking bridges, portals, the hill, loot) work together through one combat round, a client's reconnection in the middle of it and the change to the next round's arena, and leave nothing behind.

**What holds the state** (each system registered its own section or derives its state from the record and the arena clock when it was built; this task integrates and verifies them together):

| State | Where | After a reconnection |
| --- | --- | --- |
| The arena (descriptor, signature) | MatchArena's arena record (PBZ-089) | the same resolved arena; the client keeps or rebuilds the same world, never another seed |
| Moving platforms | derived from the record and the arena clock (PBZ-097) | where the clock puts them |
| Breaking bridges | `Collapses` section: step triggers by arena time (PBZ-098) | the same triggers at the same arena times |
| Hill | `Objectives` section (PBZ-106, PBZ-107) and the scoring ledgers | the same status and points |
| Loot | the claims in the `economy` section (PBZ-061, PBZ-109, PBZ-110) | the same claims, collected items hidden |
| Deaths, respawns | the ledgers and `Respawns` (PBZ-053, PBZ-056) | the same counts |
| Portals, pads, lava | the record only (no mutable state) | rebuilt with the world when it is |

**Round change and lobby:** the previous world is freed (`queue_free`; its instance is gone), none of its collision remains at its spawns and bounds, no orphan nodes are added; the next arena's bridges, hill and loot start fresh (`Collapses.arena`, `Objectives.arena` and `Economy.loot_arena` are the new serial, no trigger, no claim, every item shown); the round's points restart while the cycle's are kept. Back in the lobby the world is gone, no collision or bridge trigger is left and no orphan node is added (measured: 43 nodes, 0 orphan nodes in the lobby after two generated rounds).

**Tests:**
- ENet `full_gen` (`bash tests/e2e/run_pair.sh <godot> <dir> host_full_gen:client_full_gen --provider=enet`, regression `full_gen`, ENet only also `full_gen_impaired`): on both peers every feature is forced (lava, pads, platforms, step bridges with triggered tiles down 60 s, portals; one hill); the first developer seed from 4100 whose two-player arena at gravity ×1 holds every kind (seed 4116: cloud islands 174 m, 2 lava pools, a pad, a moving platform, a step bridge, 4 portals, a hill, 2 items on walking ground; 1.9 s to generate). Round 1: (A) the host holds the hill alone: 2 occupancy points; (B) it collects an item; (C) the client dies in the lava, uncredited, and respawns; (D) the host steps on a bridge tile (trigger at 3274 ms) and steps off. The client sees the same arena and state live, then (E) its connection drops and comes back: the same seed and signature (the world kept), the trigger at the same arena time, the claim and hidden item, the host's points and occupancy, its own death, its platform where the arena clock puts it. Round 2 (seed 4117, snow temple): the previous world freed, no stale collision, orphan nodes 0 → 0; no trigger, a fresh hill, no claim and every item shown on both peers; the round's points 0, the cycle's kept. Back in the lobby: the world freed, no stale collision, no orphan node, no trigger. PASS clean and with 80 ± 30 ms lag and 5 % loss.
- Also covering GEN-14 and GEN-15 since M05: `fail_gen` (a client that cannot reproduce the arena reconnects and receives the resolved layout), `gen` and `rot_gen` (three-map cycles freeing each world without stale collision), `endless_gen` (endless regeneration), `bridge_gen`, `plat_gen`, `portal_gen`, `hill_gen`, `loot_rounds_gen`.
- Not covered here: a host change during live combat with all these features (PBZ-114's `genrec` covers it, recovery.md "Generated arena state"), several reconnections at once, eight players (HUMAN TEST REQUIRED with real EOS).

**Decisions:** PBZ-111:
- **One all-features arena rather than a new combination test per pair:** the existing pairs test each feature deeply; this one proves they coexist on one arena and recover and tear down together. Small two-player arenas rarely fit every feature, so the seed is searched (40 at most, 1–2 s each).
- **Triggered tiles stay down 60 s in this test** (`collapse_reset_seconds`, on both peers) so the trigger is still live when the reconnected client checks it; the default reset (8 s) is unchanged.
- **Orphan nodes are asserted not to grow** across a round change and the return to the lobby, measured 0 throughout: a leaked world removed from the tree without being freed would show there.

## Seed library (PBZ-090, PBZ-091)

**Purpose (GAME.md §9.4, PROCEDURAL_GENERATION.md §12, GEN-03):** this player's persistent library of saved arenas. It is local to the profile and never replicated: a host uses it to choose seeds and rotations (PBZ-092), and any player can save the arena they are on. PBZ-090 is the storage layer (schema, validation, compatibility, migration); PBZ-091 the operations (save, rename, favorite, delete, copy, export, import). The screens are PBZ-138 (seed controls on the loading screen and cinematic) and PBZ-141 (the seed library screen, the rotation editor, the endless configuration and Copy Seed / Save Seed after the round: presentation.md "Seed library and endless configuration screens").

**Code:** `game/seeds/seed_library.gd` (`SeedLibrary`; `SeedLibrary.shared()` is the profile's library, loaded on first use). It lives outside `game/generation` because it reads the clock (the generation folder must not; `test_gen_streams`).

**Storage (MFT conventions, settings_ui.md):**
- One file per profile: `seed_library.json` in the profile's data folder (`Profile.data_dir`, under `%APPDATA%\Sad Dev\PBZ`, development profiles under `dev_profiles/`).
- Plain JSON with no code and no secrets: `{format: "pbz-seed-library", schema: 1, entries: [...]}`. A file that is not a Painting Ball Z seed library is never read as one.
- Entry: `id` (12 random hex characters; 4–24 lowercase letters and digits accepted), `label` (chat text rules, tabs and line breaks become spaces, at most 40 characters; the seed text when empty), `token` (the canonical `PBZ-` token), `favorite`, `saved` (Unix seconds) and optional display `meta`.
- The token is the whole canonical descriptor (generation descriptor section): seed, generator version, generation profile id and digest, the original player count and, for an arena saved after generation, its resolution (candidate, fallback flag, signature). Reuse therefore never depends on the current roster or settings.
- `meta` keeps only known fields within ranges: `biome`, `family` (text, at most 32), `size` (0–100000), `gravity` (0–1000), `spawns` (whole number, 0–8). Anything else is dropped.
- Limits: `MAX_ENTRIES` (500) entries and `MAX_FILE_BYTES` (1 MiB) per file. A full library refuses new entries with a message; entries beyond the limit in a file are skipped.

**Compatibility (`compat`, `compat_text`; GAME.md §9.4, owner decision 2026-12-07):** an entry reproduces exactly (`EXACT`) only with the same generator version and generation profile and, for an entry saved from an arena (`meta.spawns`), a roster that fits its spawns. Otherwise the answer is `VERSION_DIFFERS`, `PARAMETERS_DIFFER` or `ROSTER_EXCEEDS`, each with the descriptor's text saying the arena would be a new generation from the same seed, not a reproduction. Older generator versions are identified as such, never claimed to match.

**Loading (`load_file`; never loses data silently, always ends):**
- A missing file is an empty library. If only the finished temporary file of an interrupted save exists, it is recovered.
- A file that exists but cannot be opened now (locked, no access) is left alone, and the library is read-only until the next load.
- An unreadable file is renamed to `seed_library.unreadable-<time>.json` and a new library starts. Unreadable means: not JSON, another format, larger than the limit, a malformed schema, an older schema with no migration path, or no entry list. The notice (`problem`) names the kept file. If it cannot be set aside, the library is read-only rather than overwriting it.
- Invalid entries (no usable id or token, not a dictionary), duplicate ids and entries beyond the limit are skipped and counted. Odd fields are normalized: a non-text label, a non-boolean favorite, a negative or non-finite time, invalid metadata. When anything was skipped, the original file is first copied to `seed_library.skipped-<time>.json`, and the notice says how many entries were left out.
- An older schema is migrated one step at a time (`migrations[schema]`: a Callable from one layout to the next; schema 1 is the first, so none exists yet). The original is copied to `seed_library.schema<N>-<time>.json` and the next save writes the current schema.
- A newer schema (saved by a newer Painting Ball Z) is read as far as its entries validate and is read-only: adding, removing and saving are refused with a message, and the file is never overwritten.
- If a copy of the original cannot be made, the library is read-only.

**Saving (`save_file`):** writes `seed_library.json.tmp`, then replaces the library file with it, so a crash leaves either the old file or the finished new one. Returns "" or the reason it could not save (read-only, a write error).

**Operations (PBZ-091):** each one changes the library and saves it at once. If the save fails, the change is undone and the reason returned, so memory and file never disagree. Every operation returns "" or a player-facing reason (read-only library, unknown entry, write error).
- `save_descriptor(descriptor, label, definition)`: saves the arena being played (its resolved descriptor; display metadata from its definition through `meta_of`: biome, topology family, diameter, gravity, spawn count) or a request. The same token is never saved twice: "Already saved as “…”." names the existing entry.
- `rename(id, label)`: the label is cleaned like any label and becomes the seed text when nothing is left. `set_favorite(id, on)`. `delete(id)`: the screens confirm first.
- `ordered_ids()`: display order, favorites first, then the newest (ties keep the saved order).
- **Copy:** `copy_text(descriptor)` is the token alone and `copy_to_clipboard(descriptor)` puts it on the clipboard. The token carries the whole descriptor, so a pasted copy reproduces exactly. A seed copy never contains anything else: no lobby code, no player data. It is separate from the masked lobby code's copy (`ui/lobby_code_field.gd`).
- **Export and import:** `export_text(ids)` gives one line per entry, its token then its label. `import_text(text, players)` adds every valid new line and saves once. It returns the added ids, the labels of entries already saved (duplicates are reported, never added twice, also within one paste), the errors per line and notes. `parse_import` reads without saving. Limits: `IMPORT_MAX_LINES` (100) lines and `IMPORT_MAX_CHARS` (32768) characters; tokens are bounded by `GenDescriptor.MAX_TOKEN_LENGTH`.
- **A bare seed** (a single line without a token: a seed code, a number or a phrase of at most 64 characters, `GenDescriptor.parse_seed`) becomes a request with this version's generation settings for the given player count (clamped to 2–8). Its note says so: it reproduces an arena only if that arena was made the same way (PROCEDURAL_GENERATION.md §12: bare seeds use explicitly shown current defaults and never claim a reproduction).

**Tests:**
- Unit `test_seed_library`:
  - entries survive a save and a fresh load exactly (labels, tokens with the whole descriptor, favorites, times, metadata), with labels and metadata cleaned and a duplicate id refused;
  - compatibility: exact for the saved arena with its spawn count and for a request, `ROSTER_EXCEEDS` for one more player, `VERSION_DIFFERS` and `PARAMETERS_DIFFER` with the "not a reproduction" text;
  - the file is versioned plain data, and an interrupted save is recovered from its temporary file;
  - 5 malformed entries are skipped and counted with the original kept, and odd fields are normalized;
  - 7 unreadable files (not JSON, another format, a list, a text schema, schema 0 without a migration, no entry list, over 1 MiB) are set aside and a new library is saved;
  - a newer schema is read-only and the file stays byte-identical;
  - an injected migration from schema 0 is applied, the original kept, and the save writes schema 1;
  - limits: a full library refuses entries, and a file's extra entries are skipped.
- Unit `test_seed_operations`:
  - the played arena is saved with its five metadata fields, a request without; the same token is refused with the existing label, and nothing to save is reported;
  - rename (cleaned; empty becomes the seed text) and favorite are in the file at once, and unknown ids are reported;
  - display order puts favorites first, then the newest; delete is saved, and deleting twice is reported;
  - a copy is the token alone and reproduces the exact descriptor;
  - export then import into another library round-trips tokens and labels in order, and importing the same text twice adds nothing and reports 4 duplicates;
  - a seed code, a number and a phrase become requests with this version's settings (player count clamped) and a note; importing a bare seed saves it with its note;
  - 7 invalid inputs are reported (empty, a damaged token with its checksum, an unknown line among tokens, an overlong phrase, too many lines, too much text, an overlong token), and valid lines next to an invalid one are still imported;
  - a failed save undoes save, rename, favorite, delete and import and reports each;
  - a read-only library refuses all five operations.

**Decisions:** PBZ-090:
- **JSON, not ConfigFile.** The library is a list of records, and JSON is readable when a player shares or inspects it. It follows the settings file's conventions: a version, migration, and the unreadable file kept.
- **The token is the stored identity.** No separate seed or version fields that could disagree with it: the descriptor already carries every generation input, versioned and checksummed.
- **Files are kept, never discarded.** Unreadable, newer and partly invalid files are kept (renamed, read-only or copied) rather than rewritten, so a newer Painting Ball Z or a hand edit never loses entries.

PBZ-091:
- **Save at once, undo on failure.** No separate save step for players to forget; a failed write leaves the library as it was.
- **Duplicates by token.** The same arena twice is refused with the existing label. A saved request and the saved arena it generated are different identities (the arena carries its resolution) and may both be kept.
- **Plain-text export.** One "token label" line per entry, so a list of seeds can be shared in any chat or text file and imported in one paste.

**Outstanding:**
- The screens: Copy seed and Save seed in the round's overview since PBZ-138 (presentation.md "Round intro"); since PBZ-141 the seed library screen (main menu, lobby, in-game menu), Copy Seed and Save Seed after the round and in the endless configuration (presentation.md "Seed library and endless configuration screens"). Clipboard use in a real window: HUMAN TEST REQUIRED (headless runs have no clipboard).
- The open-failure path (a locked file) is reviewed but not exercised automatically.

## Rotations (PBZ-092)

**Purpose (GAME.md §9.4, PROCEDURAL_GENERATION.md §12, GEN-03, GEN-15):** the host plays random seeds (the default), its own ordered list of saved arenas (custom), or saved arenas mixed with random maps. A saved arena keeps its terrain whatever the roster, reproduces exactly only when that is true, and is never silently replaced by a random map.

**Code:**
- `MatchOptions` (match.md "Lobby match configuration"): `rotation` (`RANDOM` 0, `CUSTOM` 1) and `slots`, the saved arenas' descriptor bytes in order (as saved: resolved or a request; an empty slot is a random map). `set_rotation(list)` makes the rotation `CUSTOM` when any slot is a saved arena, else `RANDOM`. A custom rotation with random slots is the mixed rotation. `slot_for(map)` and `rotation_text()`: "Random seeds", "Custom rotation (3 saved arenas)" or "Mixed rotation (2 saved, 1 random)".
- `MatchArena._rotation_request`, `_host_check_rotation` and `request_of` (the host's decision for each map).
- `SeedLibrary.rotation_slots(ids)` builds the slots from library entries (`RANDOM_SLOT` is a random map); `rotation_warnings(ids, roster)` lists the entries that would not reproduce exactly, for the configuration screen.

**Order and length (provisional UX policy, PROCEDURAL_GENERATION.md §12):**
- Every cycle plays the slots from the first, in order. Map k of a cycle (0-based) uses slot k mod the slot count, so a list shorter than the cycle repeats and each continued cycle starts again from the first slot.
- At most `MatchOptions.MAX_SLOTS` (10, one default cycle) slots, so the options stay within one packet: ten resolved descriptors measure 712 bytes on the wire (unit `test_match_rotation`).
- Duplicates are allowed: the host may repeat an arena on purpose.
- Endless arenas never use the rotation: the host chooses their seed (match.md "Endless regeneration (PBZ-071)"); a chosen saved descriptor follows the same rules as a rotation slot.
- A seed replaced after a failed generation (PBZ-089) is a random seed, announced as before.

**The host's decision for each map** (at the arena's creation, from the replicated options and the authoritative cycle index, so a new host decides the same way):
- **Random slot:** a random seed for the players present (as before).
- **Saved arena, same generator version and profile:** its exact request, with its original player count. The terrain never follows the roster. A saved resolved arena is then reproduced: the host's resolution equals the saved descriptor (signature included) and every client verifies it as usual (PBZ-089).
- **Saved arena of another generator version or profile:** a new generation from the same seed with this version's settings, for its original player count or the roster if larger. Announced to everyone: "Saved arena 0000-0000-008CW: made by another generator version: a new generation from the same seed, not a reproduction."
- **Too few spawns:** after generation, an arena with fewer spawns than the players present, generated for fewer players (a saved arena), is generated again in place from the same seed for the roster. Nobody holds an unresolved arena yet. Announced: "Saved arena … has 5 spawns for 6 players: a new generation from the same seed, not a reproduction." Bounded: the new request's player count is the roster's.
- **Generated differently:** a saved resolved arena whose generation here differs from its saved signature is kept, being a valid arena from the same request, and announced: "… did not reproduce exactly here: a new generation from the same seed, not a reproduction."
- F3 counts the saved arenas used and the new generations ("saved arenas 1 · new generations 1").

**Recovery:** the rotation is part of the `match_setup` section (version 2) and the cycle index of `GameState`, so reconnection, host transfer and migration continue the same rotation. A resolved arena stays in the arena record (match.md).

**Interface:** the lobby shows the rotation's text ("Map rotation: Mixed rotation (2 saved, 1 random)"). PBZ-141: the host builds the rotation on the seed library screen's Rotation page (lobby only), with a warning per map that would not reproduce exactly (presentation.md "Seed library and endless configuration screens").

**Tests:**
- Unit `test_match_rotation`:
  - random, custom and mixed rotations from slots, with their texts; each cycle loops over the slots; too many or invalid slots are refused;
  - 11 hostile option forms are refused (no, not a list, 11 or invalid slots, oversized bytes, kind and slots disagreeing), and ten resolved arenas fit one packet;
  - the host's maps:
    - a matching saved arena is its exact request with its own player count (4 with 3 present) and reproduces exactly;
    - another version gives a new generation of the same seed, announced;
    - a random slot gives a random seed for the roster;
    - a 2-player request with 2 spawns is regenerated in place for the 3 players, announced, and resolves normally;
    - the list loops into map 5, and a saved arena that generates differently is kept and announced;
  - library entries become slots in order, and non-exact entries are warned (too few spawns, another version).
- ENet e2e pair `rot_gen` (testing_diagnostics.md): a mixed rotation set in the lobby and seen by the client; map 1 the saved arena with its saved signature on both PCs, map 2 random, map 3 the other version's seed generated anew and announced to the client; the same arenas on both.

**Decisions:** PBZ-092:
- **Slots in the options.** The rotation is a list in the match options (empty = random), not a separate mode per kind: mixed is a custom list with random slots, so no inconsistent combinations exist.
- **Decide when the map starts.** The host decides at each map from the descriptor alone, and checks spawns after generation. Saving spawn counts on the wire would cost packet space and could disagree with the arena.
- **Restart each cycle.** Each cycle starts again from the first slot, so a continued cycle is predictable.

**Outstanding:**
- The rotation editor and its warnings: done in PBZ-141 (unit `test_seed_screens`).
- A rotation over real EOS: HUMAN TEST REQUIRED, with the other generated arenas (playtest stage 2).

## Gravity (PBZ-093)

**Purpose (PROCEDURAL_GENERATION.md §5, BALANCE.md §3.2, GAME.md §9, GEN-07, MOV-10):** every generated arena gets one gravity multiplier, drawn from the seed. It stays the same for the whole round and applies to players and paintballs alike. Routes are checked at that gravity. High gravity never blocks a way out, and low gravity never leaves a player floating above the arena forever.

**Code and configuration:**
- `GenSelectionStage` draws the multiplier on stream `gravity`, after size and biome.
- The table lives in `BalanceConfig`, group "Generation": `gravity_multipliers` 0.1, 0.5, 1, 1.5, 2.5 with `gravity_weights` 5, 15, 60, 15, 5 (BALANCE.md §3.2).
- Both values are part of `generation_values()` and so of the profile digest. Retuning the table changes the arena a seed produces, and saved seeds then report other settings.
- Runtime (PBZ-022, M03):
  - `GeneratedArena.setup` sets `MatchWorld.gravity_multiplier` from the definition's `gravity`.
  - `gravity_multiplier_value()` limits it to the range of the table.
  - Players: `MatchWorld._spawn_player` calls `refresh_movement_stats(levels, multiplier)`. `MovementStats` scales gravity and the slide acceleration; later purchases keep the multiplier.
  - Paintballs: `Ballistics.gravity(balance, multiplier)`, the projectile base gravity (12 m/s²) times the same multiplier.

**Behaviour:**
- The stage refuses a broken table:
  - "gravity configuration incomplete": empty, lengths differ, or no 1.0;
  - "no gravity has a positive weight".
- The band is a `weighted_index` on stream `gravity`. It has its own stream, so the table never moves a seed's size or biome.
- The reach stage (PBZ-086) validates every candidate at the drawn gravity, so the candidate a seed ends up with can differ from what it produced before this task.
- A retry draws the gravity again with the other choices (the attempt is part of the stream key). The fallback arena uses 1.0.
- Definition: `gravity`, the multiplier (float). It is in the signature, and `reach.gravity` repeats it.
- It shows in:
  - the selection note ("gravity ×0.5");
  - `GeneratedArena.describe()` (when not 1);
  - the F3 arena line (`MatchArena.describe()`: " · gravity ×N" once this PC plays the current arena);
  - the seed library's metadata (PBZ-091).
- Nothing else is replicated: clients generate the same definition from the descriptor or receive the host's layout, and recovery restores the arena identity.

**Extremes:**
- **At 0.1×** (players 1.8 m/s², paintballs 1.2 m/s²):
  - a standing jump peaks at 17.85 m and stays 8.92 s in the air (player probe, PBZ-022); the route model's baseline climbs 15.1 m;
  - above the bounds is open sky (PBZ-025), so gravity always brings a player back, at most at `max_safe_speed`;
  - falls end at the elimination floor 15 m below the lowest walkable surface: the longest fall from the top of the bounds (40 m of headroom above the terrain) in the unit test's arenas takes 8.9 s at 0.1×;
  - paintballs keep their 8 s lifetime, so a ball fired upward expires in the air instead of lingering.
- **At 2.5×:**
  - the apex is 0.78 m; the baseline climbs 0.60 m and clears 2.13 m;
  - every spawn stays in the walkable main region (PBZ-085/086), so leaving spawn never needs a jump;
  - the reach stage rejects candidates whose pits trap a player at that gravity.

**Measured (development PC, `tools/gen_sweep.gd --gravity=<multiplier>`, all eight families forced in turn, 2–8 players):**
- 0.1×: 320 arenas (40 per family, seeds 1–40), all generated, no fallback, no failure; 2 rejected candidates (islands extent 1, too few spawn sites 1).
- 2.5×: 320 arenas, all generated, no fallback, no failure; 5 rejected candidates (islands extent 3, soft mountains too flat 1, a city trap the reach stage found at that gravity 1).
- Time per arena 120–387 ms mean by family, worst 1.50 s (temple). Measured while the M05 ENet regression ran on the same PC, so it is an upper bound rather than a benchmark.

**Tests:**
- Unit `test_gen_gravity`:
  - the table is in the generation profile;
  - selection over 400 seeds: ×0.1 22 (20), ×0.5 63 (60), ×1 224 (240), ×1.5 68 (60), ×2.5 23 (20) (expected in brackets). It is deterministic, and with gravity forced to 1.0 the size and biome stay the same. The fallback uses 1.0, and a broken or all-zero table is refused;
  - at 0.1× and 2.5×, two arenas per family generate without fallback, with `gravity` and `reach.gravity` at the forced value;
  - a built arena reports the multiplier and its description names it. Movement stats, jump height and paintball gravity scale with it;
  - the longest fall from the top of the bounds to the elimination floor takes 8.9 s.
- `test_gen_reach`: the sweep rebuilds each record at the arena's own gravity.
- `player_probe` gravity lanes (PBZ-022).
- ENet e2e:
  - in the `gen` pair, every round start shows the world, the definition and the local player agreeing on gravity;
  - the identity rows of `mis_gen`, `rot_gen` and `endless_gen` carry the gravity (×N only when world, definition and player agree), and those rows are compared between the PCs. Measured: `gen` (seeds 4100–4102 at 2 players) all ×1; `rot_gen` map 3 (seed 4302 generated anew) ×0.1; `endless_gen` arena 5 (seed 4104) ×2.5; `mis_gen` arena 1 (the replacement seed, built from the host's layout) ×0.5. Each matched on both PCs.

**Decisions:** PBZ-093:
- **Own stream.** Gravity is drawn in the selection stage on its own stream, before the topology. Size and biome never depend on it, and later stages can read it (the reach stage already does).
- **Fixed per arena.** Gravity is constant for the arena: no change during a round, and no near-zero band beyond the table (BALANCE.md defers it until proven safe).
- **Escape does not depend on gravity.** Leaving spawn needs only walking (spawns in the main region), and edges over the void count as escapes, so jumps only tag optional regions. High gravity cannot close an exit. Low gravity cannot trap anyone: falls end at the floor 15 m below the lowest walkable surface, and above the bounds is open sky.
- **Generator version unchanged.** The generator version stays 1 even though seeds now produce other arenas. This was recorded at PBZ-079: the version first rises with the first distributed build. The gravity table joins the profile digest, so seeds saved before this task already count as another profile and are generated anew with an announcement (PBZ-092).

**Outstanding:**
- The overview shows the gravity since PBZ-138 ("Low · ×0.5"; presentation.md "Round intro").
- Feel of extreme gravity (jump, aim and knockback at 0.1× and 2.5×): HUMAN TEST REQUIRED.
- Real EOS: HUMAN TEST REQUIRED.

## Graybox development arena (PBZ-176)

**Purpose:** a static, measurable arena for movement, combat, equipment and match work before generated arenas exist (M05): slopes, gaps, heights, fixed spawn slots with refill zones and an open combat centre. It was the match scene until generated arenas replaced it (PBZ-088: `game/match_scene` = `res://world/generated/generated_arena.tscn`); it stays a movement, equipment and combat test fixture (`--match-scene=res://world/graybox/graybox_arena.tscn`; the e2e gameplay roles set it). Development presentation only: the measuring-grid materials and floating labels are not the final art (M08).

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
