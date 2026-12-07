# Painting Ball Z — Procedural Generation Specification

**Revision:** 2 — approved by the owner on 2026-12-07 with the owner's design decisions; not implemented  
**Authority:** GAME.md §§9–11, 13 and 17; CLAUDE.md §§1, 4 and 6.  
**Target:** private Windows multiplayer, 2–8 human players, inherited MFT v1.1.0 (tag `v1.1.0`, commit `52fa40c`, verified by PBZ-00; generator integration planned).

This document specifies what the generator must produce and how it must be validated. It does not authorize changes to confirmed gameplay, claim existing code, or prescribe unverified MFT APIs. Numerical examples and suggested implementation choices are provisional; centralize actual values in the project's configuration and reconcile them with BALANCE.md. Record decisions and tests in the appropriate feature documentation. No independent human approval gate between generator tasks during the authorized autonomous run.

## 1. Design contract

Every competitive round is a new seeded arena unless the host selects a saved rotation. A seed controls more than visual appearance: topology, gravity, traversal, hazard placement, scoring opportunities and treasure can all differ. Favor combinations that create distinct movement and combat puzzles rather than ten fixed maps with shuffled decorations.

- Randomness may produce easy, difficult, unfair, unusual or absurd arenas. Symmetry, equal distance to objectives, equal loot access and equivalent tactical positions are not mandatory.
- Every assigned spawn must be safe, stable, unobstructed and connected to the main fighting area using the starting movement abilities. No purchased upgrade or teammate assistance is required to leave spawn.
- Combat scoring always works; a map with no hill is valid. Objectives and loot are independent generation dimensions.
- Support small interiors, broad outdoor battlegrounds, donut-shaped arenas, perforated floors, mountainous worlds and networks of floating islands. Mix geometry and biome where coherent.
- Use original colorful anime-inspired assets, sunny conditions, readable silhouettes and visible surfaces. No weather, day/night cycle, spontaneous world events, special global gameplay modifiers or paintball-destructible scenery.
- Existing moving, breaking and collapsing platforms, portal links and scheduled moving objectives are allowed. Their rules are defined when the arena is generated, rather than invented mid-round.
- Playability, reproducibility, finite generation and safe multiplayer lifecycle are mandatory even when competitive fairness is not.

## 2. Inputs, outputs and reproducibility

### 2.1 Authoritative generation request

The host selects the request once per round, before cinematic activation. Define a serializable, versioned generation descriptor. Suggested fields (names and data formats are implementation choices):

| Field | Purpose |
| --- | --- |
| seed | Canonical reproducible random input; support safe copy/import without precision loss |
| generator_version | Compatibility identity for generation algorithm, schema and relevant asset catalogue |
| generation_player_count | Original 2–8 player size-weighting input, not current connected count |
| generation_profile | Explicit configuration or immutable profile identity containing all generation-affecting values |
| requested_overrides | Only supported, validated generation parameters, if exposed |
| resolved_attempt | Deterministic retry/fallback identity if the initial candidate was invalid |
| arena_signature | Canonical digest of the resolved authoritative layout |

Actual roster, team memberships, current builds, gameplay timer and current player positions are runtime state, not implicit random inputs. A reconnect or host migration must never regenerate a different map. Avoid dependencies on local time, graphics quality, machine speed, peer join order, locale, unordered container traversal or scene loading order. If any new field affects geometry or content placement, include it in the versioned descriptor.

### 2.2 Arena definition

Produce a data-first arena definition before spawning presentation nodes. The definition should identify playable bounds, environmental death boundaries, terrain pieces and collision, materials/surface types, structures, gravity, spawn candidates and refill volumes, objective locations and schedules, loot identities and values or value categories, hazard definitions, moving platform paths, portal pairs and camera bounds. Use stable unique IDs for anything replicated, collectible, interactive or referenced by recovery. Distinguish presentation-only decoration from authoritative collision and gameplay volumes.

Clients either build from identical deterministic data and verify a canonical signature, or receive an authoritative layout representation. Choose the approach after inspecting MFT transport and recovery capabilities (verified: 1170-byte EOS packets without fragmentation, chunked `SnapshotTransfer` for larger state, StateSync sections, one map scene per match in MFT's `MatchWorld`; `docs/features/networking.md` and `architecture.md`). A shared seed alone is not proof of equality. Do not hash transient node IDs, arbitrary floating point serialization or visual-only quality settings; define stable ordering, coordinate quantization where appropriate and canonical encoding. Version incompatible changes rather than claiming old seeds still reproduce. Dynamic matches are not replays: a saved seed reproduces initial arena content, not historical player actions.

### 2.3 Random streams and retry policy

Suggested approach: derive named random streams from the canonical seed and version for size, biome, topology, structures, hazards, spawns, objectives, loot and cosmetic decoration. Use stable iteration and explicit tie-breaks. This reduces accidental changes in one subsystem when another adds a random draw. Never rely on a platform-dependent hash or default global RNG for authoritative results. Document RNG and serialization choices and include known-answer fixtures.

Use bounded deterministic candidate attempts; validate each candidate before committing it. Record rejection reasons and retry index. A simple guaranteed-valid generated fallback is acceptable if it obeys the spawn and gameplay contracts; report fallback clearly and preserve its identity when saving. Owner decision (2026-12-07): the fallback is deterministic and derived from the same seed, it is announced clearly to every player, and every client receives the same authoritative arena. If fallback also fails, stop generation cleanly, return to a recoverable session state and report the error. Never silently substitute a different seed or leave clients on an infinite loading screen. Proposed initial budget: up to 8 candidate attempts plus one validated fallback; tune after profiling.

## 3. Generation pipeline

A modular implementation should follow dependency order, without forcing a particular class structure:

1. Resolve and validate the host request; select biome, size, topology and gravity from configured weighted distributions.
2. Build terrain skeleton and structural geometry; define bounds and basic traversal graph.
3. Add coherent terrain detail, structures, cover, holes and elevation; assign collision and surface types.
4. Place environmental features and their deterministic paths, links or triggers; account for occupied volumes and traversal effects.
5. Select and validate spawn/refill candidates and routes to the main fighting area. Reject or repair invalid placements deterministically.
6. Generate optional objectives and schedules; check scoring volumes, visibility and reachable opportunities.
7. Generate obvious, hidden and parkour loot; assign stable IDs and initial collection state.
8. Validate the whole arena, including interactions between systems; create canonical signature and camera framing data.
9. Instantiate authoritative gameplay objects and matching client presentation; confirm readiness/signature before proceeding.
10. Run synchronized cinematic and countdown, then activate the round. Dispose of the prior arena and reset all round-specific state.

Repairs must be deterministic and included in the resolved definition. A post-validation decorative pass may add noncolliding visual detail, but must not alter paths, visibility-critical geometry or spawn safety without revalidation. Keep generator logic testable without rendering; expensive art creation and scene instantiation should not be necessary for large seed sweeps.

## 4. Arena size, topology and biome

### 4.1 Size weighting

Player count influences probability, not a hard minimum or maximum. The following initial distribution is a proposal, not a locked balancing decision:

| Generation players | Small | Medium | Large | Huge |
| --- | ---: | ---: | ---: | ---: |
| 2 | 65% | 25% | 9% | 1% |
| 3–4 | 40% | 40% | 17% | 3% |
| 5–6 | 20% | 45% | 30% | 5% |
| 7–8 | 10% | 30% | 45% | 15% |

Define physical size ranges after measuring base movement, dodge distance, projectile range and typical encounter frequency. Size may represent usable interior floor area, vertical extent or network of islands rather than a square bounding box. A small eight-player temple and a huge two-player world are valid rare outcomes. Avoid needless empty geometry or unreachable distant scenery that consumes simulation resources. No fixed numeric dimensions are approved yet.

### 4.2 Topology catalogue

| Topology | Generation characteristics |
| --- | --- |
| Open battlefield | Broad connected terrain, optional cover, few/no holes; combat-only maps valid |
| Ring/donut | Central void, varying ring widths, optional radial bridges and raised segments |
| Perforated floor | Distributed holes, safe spawn exits, narrow and broad traversal paths |
| Floating landmasses | Island groups, jumps, bridges, launch routes or portal connections |
| Soft mountains | Continuous smooth slopes that support crouched downhill acceleration |
| Rough mountains | Terraces, irregular rock formations, ledges and vertical parkour |
| Temple/interior | Modular halls, pillars, stairways, chambers and readable entrances |
| City | Streets, roofs, ramps, bridges, buildings and interior shortcuts |
| Hybrid | Coherent combination of any of the above; avoid fixed maps disguised as random |

These are reusable generation families, not required mutually exclusive modes. Vary density, slopes, elevation, gaps, obstacle placement and connectivity. Ensure collision corresponds to visible terrain. Avoid microscopic gaps, invisible walls, accidental collision seams and geometry that traps players. Terrain deliberately designed as difficult is distinct from broken traversal.

### 4.3 Biomes and art

Include sunny snowy worlds, rocky worlds, Earth-like grasslands, original alien planets, bright cloud worlds, floating islands, temples and cities. Keep biome selection independent from topology where feasible. A snowy donut, rocky floating world or temple on an alien planet are valid combinations. Use original modular meshes/materials with stylized readable shapes, colorful lighting and contrast for team-colored players, paintballs, objectives and loot. Avoid copying franchise-specific locations, characters or assets. Sunny lighting is the only weather condition; do not add a weather system. Background clouds, planets and distant scenery may be noninteractive visual features. Provide appropriate collision only for actual playable objects.

## 5. Gravity and movement compatibility

Gravity is chosen for each arena and stays constant throughout its round. It affects player movement and ballistic paintball trajectories. Do not add random global speed, knockback or jump modifiers. Environmental forces are local features, not world modifiers.

Proposed initial gravity multipliers relative to configured base gravity: 0.1, 0.5, 1.0, 1.5 and 2.5. Rare near-zero gravity may be supported only if escape, recovery and elimination remain reliable. These multipliers and probabilities are not confirmed numerical values. Verify how the inherited player controller and physics apply gravity, and use a consistent authoritative configuration rather than separate unrelated projectile and player settings.

Validate routes with actual baseline movement under the selected gravity. Include single jump and dodge, aerial steering, downhill crouched momentum and bunny hopping. Double/triple jump and dodge may unlock optional advanced routes, but cannot be mandatory for leaving spawn. Preserve the confirmed crouch momentum behavior: acquired downhill momentum persists while crouch is held, including through jumps/dodges; release returns to normal movement behavior. Do not introduce fall damage. Falling beyond playable boundaries results in environmental elimination, not automatic teleportation that bypasses scoring. Keep technical recovery for invalid engine states separate from intended environmental deaths. High gravity must not make necessary exits impossible; extremely low gravity must not trap a player above the arena forever. Test landing detection, moving platforms, collision at high speed and reliable boundary crossing.

## 6. Hazards and interactive environment

| Feature | Required behavior / validation |
| --- | --- |
| Ice | Reduce ground friction; preserve readable controls and interaction with crouch momentum |
| Water | Alter movement; clearly delimit water volume; do not invent unrelated drowning mechanics |
| Wind | Directional force on players; visible/audio indication; deterministic placement |
| Fans | Local airflow or launch force; readable approach and exit; avoid trapping players |
| Launch pads | Propel players in configured direction; validate destinations for mandatory routes |
| Moving platforms | Predetermined paths and timing; synchronized movement and rider behavior |
| Breaking platforms | Predetermined environmental trigger; not damaged by paintballs |
| Collapsing platforms | Defined collapse behavior; recovery/reappearance only if configured |
| Portals | Linked traversal for players and projectiles; see through; preserve transformed momentum |
| Floating islands, holes, cliffs | Intentional falling risks; clear environmental death boundary |
| Lava / lethal surfaces | Environmental elimination, no extra unapproved damage system |

Hazard density and combinations may be extreme, including portal-heavy maps. The generator may select none. Each hazard has stable ID, initial parameters and clear collision/trigger semantics. Continuous forces and platform state must not be applied twice after reconnection or migration. Define whether a feature is purely seed-derived or has mutable authoritative state. For moving paths, derive transforms from the synchronized phase clock when practical; for triggered collapses, replicate trigger state and timing. Never invent mid-round gravity changes, sinking islands, relocating portals or spontaneous events. Environmental movement predetermined at generation remains allowed.

Environmental elimination uses the last opposing attacker attribution described by GAME.md. A long fall does not time out the attacker's credit. Friendly hits apply knockback only and never reward teammates for harming allies. Self-hits through portals must be possible. Owner decision (2026-12-07): a self-hit applies directional knockback and is treated like friendly fire (no elimination, score or aura; the accuracy chain is interrupted), so a player may knock themselves into a hazard or off the arena; attribution clears after the configured stable-ground recovery time (BALANCE.md §7.1). Do not let environmental processing duplicate a death or reward. Spawn protection does not protect against hazards; a hazard death during protection is uncredited (owner decision, 2026-12-07).

## 7. Portal subsystem

Portals are arena features, not player abilities. Generate stable link pairs or a clearly specified deterministic network; support arenas with many interconnected portals. Validate unique IDs, valid destination transforms, sufficient clearance, readable entries and exits, and a safe route from each spawn. Portals may create tactical surprises, including a projectile emerging behind its shooter.

- Players can see through connected portals. Render the destination with appropriately transformed camera orientation; preserve visibility/readability and avoid rendering unlimited recursive views.
- Traverse players and paintballs through the linked transform. Transform position, orientation and velocity consistently in the destination frame; preserve momentum magnitude unless a confirmed physics rule requires otherwise. Continue ballistic simulation with arena gravity after exit.
- Retain original projectile owner, shot identity and firing sequence through traversal; a teleport is not a new shot. Host determines actual hit and applies normal friendly/enemy/self rules. Handle shots crossing a portal and a collision during the same simulation interval deterministically.
- Prevent immediate re-entry, endless teleport loops and repeated collision events. Use bounded per-step traversal and lifetime/hop budgets with explicit termination semantics. The actual limits are provisional; do not allow valid ordinary portal paths to fail arbitrarily.
- Use continuous/swept collision or equivalent robust logic for fast shots and high-speed player traversal. Check destination clearance and avoid placing players inside geometry or other players without a documented resolution rule.
- Synchronize authoritative traversal and reconcile client prediction using actual inherited networking hooks. Avoid duplicate teleport/knockback events when packets are delayed or reordered.
- Cap recursive render depth, visible portal camera count and render resolution through graphics settings. Lower quality may simplify presentation but cannot change authoritative gameplay paths or collision.

Test paired, chained, rotated, elevated and closely spaced portals; simultaneous players, projectiles, reverse entry, self-hit paths, friendly boosts, fast movement, blocked exits, bounded loops, disconnect/reconnect and host loss. Verify visually that what a player sees through an entry corresponds to the actual destination and shot path. Real human portal combat remains a playtest requirement.

## 8. Spawn and refill contract

Spawn positions are selected at generation, assigned by host and fixed for the round. Each player respawns at their assigned location and refills gas at their spawn location. A player who changes team keeps the assigned spawn until the next arena (owner decision, 2026-12-07). Do not infer or implement mid-round teleport/refill exploits as a consequence of switching teams. Provide enough usable spawn candidates for the supported configuration; if a saved arena cannot support the requested roster, warn/reject rather than silently changing its geometry.

Mandatory checks for every assigned spawn:

- Valid supported ground or stable platform, adequate standing capsule clearance, no overlap with solid geometry, lethal surfaces or falling void.
- Accessible exit to a meaningful common fighting area using base abilities, selected gravity and actual collision. No dependency on upgrades, teammate boosts or precise exploit movement.
- Refill volume reachable and usable; entering it restores gas to full immediately, not hopper ammunition or aura. Respawn separately refills both gas and hopper as confirmed in GAME.md.
- Spawn area does not become inevitably inaccessible due to a collapsing platform or moving object. If a path uses moving geometry, ensure reliable traversal at relevant phases; prefer stable basic exits.
- Camera/countdown placement valid; character can respawn repeatedly without persistent geometry overlap. Resolve simultaneous respawn occupancy without changing the designated location silently.

No mandate for equal travel time, visibility, loot access or distance to opponents. A player may be lucky or unlucky. Spawn protection and player collision rules belong to GAME.md; validate their integration rather than adding permanent safe zones or alternate spawn mechanics.

## 9. Traversal puzzles and reachability

Build a graph or equivalent validation model representing usable surfaces and movement transitions. A walking navigation mesh alone cannot validate a jump/dodge/portal arena. Use conservative clearance, distance, height, slope and trajectory checks based on configured movement; supplement approximations with physics probes on representative routes. Account for chosen gravity, moving platforms, fans, launch pads and portals where needed. Do not require the validator to solve every optional puzzle, but prove basic spawn exit and usable arena connectivity. Reject disconnected spawn islands without viable routes.

Suggested accessibility tags: baseline (single jump/dodge), skilled baseline (momentum, air steering or timing), upgrade-dependent (double/triple jump/dodge), optional cooperative boost. These tags help placement and diagnostics; they are not new gameplay restrictions. Optional loot and secondary scoring opportunities may reward advanced builds. At least one viable scoring or combat route for starting players is the proposed baseline from GAME.md, not a requirement to make all hills accessible to all builds. Body blocking and friendly knockback boosting remain intentional player strategies. Avoid designing mandatory exits that depend on a teammate moving out of a permanently blocked spot; ordinary temporary player obstruction is permitted.

## 10. Objective generation

Combat is always enabled. Select zero, one or multiple active scoring zones; optional variants include stationary hill, moving/sequential hill, elevated hill and multiple simultaneous hills. No unrelated game modes without owner approval. Generate zone transforms, volumes, activation/relocation schedule and IDs with the seed. Moving objective schedule is established before the round; host owns activation state and timing. Avoid placing zones inside geometry or completely outside usable space; difficult optional zones are allowed. Clearly mark zones in-world and HUD without revealing hidden treasures.

Uncontested occupancy earns points. In teams, teammates may share a zone; any opposing player contests it and stops income regardless of numbers. In FFA, more than one distinct player contests. Empty zones do not score. Owner-approved: one scoring rate per team per uncontested zone, not multiplied by player count; a spawn-protected player neither scores nor contests. Exact rate, simultaneous zone count and relocation interval are balance items. Track entry/exit and objective removals on host; distinguish actual knockback removal from voluntary movement, relocation and death according to the final scoring policy. Never grant duplicate points on migration or delayed contact. Test team occupation, FFA, overlap, relocation, no-objective maps and simultaneous transitions.

## 11. Loot placement and collection

Generate loose money pickups, chests, lockers and hidden stashes; some immediately obvious, others concealed with subtle glow/audio clues or placed on challenging parkour routes. All are collected by walking over them; no mandatory interaction button. Loot is money, not automatically round score. Ensure placement volumes intersect an intended reachable surface or route; do not hide pickups inside solid geometry or permanently outside the arena. Optional upgrade-dependent loot is permitted and supports alternative progression for players losing combat.

Host validates collection and grants each collectible identity at most once per availability cycle. Persist collected state across reconnect and migration. If shared team income is enabled, apply the approved distribution policy once per reward; individual wallets and upgrades remain independent. Owner decision (2026-12-07): every collectible, large or small, is granted once per round; nothing respawns within a round. No earnings or purchases in endless arena; loot must not alter frozen wallets. Decide presentation of disabled loot consistently (e.g. omit collectible reward objects while preserving the generated terrain and seed identity). Do not let cosmetic settings reveal hidden loot differently through missing collision or clues.

## 12. Seed library and custom rotations

Provide persistent local storage using verified MFT conventions (per-profile `user://` data under the `Sad Dev/PBZ` data folder; `docs/features/settings_ui.md`). Save, rename, favorite, delete, copy, import and reuse entries. Include user label, canonical descriptor, generator compatibility version, relevant generation profile and original player-count input, resolved identity and optional display metadata. Prefer a portable versioned textual token or equivalent documented representation; bare numeric seed entry may use explicitly shown current defaults but must not claim to reproduce a differently configured arena. Validate imported data length, schema, values and supported versions; handle duplicates, malformed entries and incompatible versions clearly. No executable content or secrets in seed data.

- Expose copy/save during the 20-second cinematic and post-round; convenient access from pause, lobby, main menu and endless configuration is desirable as described in GAME.md.
- Host can enter a seed or assemble an ordered custom rotation from saved entries. Random default remains available; mixed rotations are optional.
- Define rotation exhaustion/length handling and duplicates explicitly; never silently replace a requested saved seed with a random map. Exact policy is a provisional UX choice to document.
- Saved layout remains the same if roster size changes. Separate original generation count from current roster; validate assignment compatibility. Warn if insufficient spawn capacity or incompatible generator version; permit reuse only when truthful about reproduction. Owner-approved rule (2026-12-07): reproduce exactly when the generator version and parameters match; when the roster exceeds the layout's spawn capacity or the version differs, warn and offer a new generation from the same seed, labelled as not a reproduction.
- Endless arena supports random or entered seed with existing builds and no timer/economy. Changing arena there must not reset builds or reopen finalized competitive scores; host authority governs transitions. Continued ten-round cycles retain builds/wallets and follow chosen rotation policy.
- Keep seed copy distinct from private lobby code handling. No seed operation transmits credentials or reveals masked lobby codes.

Seed library tests: round-trip export/import, persistence after restart, exact regeneration across independent instances, renamed/favorited/deleted entries, duplicate handling, invalid input, incompatible versions, changed roster, deterministic fallback, custom rotation, endless replacement and host migration.

## 13. Round introduction and activation

After authoritative layout validation and peer readiness, show a synchronized 20-second cinematic with automatic 360-degree orbit around generated bounds. Frame geometry based on map scale, interior/exterior and vertical extent; avoid clipping into terrain or losing the entire arena from view. Show round number, biome, size, gravity, objective characteristics, hazards and copyable/saveable seed. Generated name is optional. Do not label every hidden treasure. Use original colorful anime-themed presentation and controller-accessible UI. A short synchronized countdown follows; the actual 180-second round starts only when control is restored. Disable movement, shooting, scoring and collectible rewards during pre-round. Handle late loading without a permanent wait; no new late joins. Owner-approved loading policy (GEN-17, 2026-12-07): the host waits for every admitted client's validated arena up to a configured timeout (initially 45 s, BALANCE.md §2) with visible per-player status; after the timeout the round starts and a late client recovers into the current round like a reconnecting participant (keeping its reserved place) once its arena validates; a signature mismatch triggers one authoritative layout transfer, then an explicit error and reconnection. This is recovery of an existing participant, never a new join. Existing reconnect/migration behavior must restore the same phase and remaining time, not restart the cinematic or round unnecessarily. Exact countdown and failure timeout are provisional; use centralized values.

## 14. Networking, recovery and lifecycle

Follow CLAUDE.md multiplayer-first requirements. Host selects seeds, validates layout, assigns spawns, controls phase timers and owns objective/loot/hazard results. Clients do not choose authoritative placement or award themselves rewards. Inspect actual MFT v1.1.0 recovery, provider abstraction and snapshot APIs before implementing; do not assume O.N.L.Y. implementations exist in the template.

Persist or reconstruct all required state: canonical descriptor and signature, arena ID, phase clock and cycle/round index, spawn assignments, active objectives and score ticks, loot availability and reward transaction IDs, moving platform paths/phase, mutable collapse states, portal definitions, relevant projectile/attribution state, player builds/wallets/resources/protection, and pending transitions. Separate seed-derived immutable data from mutable state to reduce payload. Use bounded/chunked messages and actual transport limits, not one oversized layout RPC. Verify matching arena before activating gameplay; recover from mismatch via authoritative representation or fail gracefully. A mismatching client cannot participate in a different geometry instance.

No new late joins; reconnect within inherited three-minute reservation and host migration restore the existing arena. Authority changes must not restart generation, reroll loot, replay rewards or reset phase timers. Reject stale authority messages and duplicate transactions. Handle host loss during generation, readiness, cinematic, combat, shop, scoreboard, continuation and endless arena. If generation was not committed, successor may deterministically finish the same request; if committed, preserve the resolved descriptor and mutable state. Document exact state transition and fallback policy. Clean old map nodes, physics bodies, portals, decals, timers, signals and pending packets on transitions; use arena identity to reject stale events. Retain player progression only where session rules permit.

## 15. Paint, performance and diagnostics

Paintballs do not destroy geometry. Spawn team-colored impact splatters and gradually fade them within approximately 60 seconds. Exact fade start is provisional. Use pooled decals or equivalent bounded reusable rendering, quality/distance limits and deterministic cleanup. Visual decals need not be authoritative if they have no gameplay effect; never replicate every decorative particle as gameplay state. Preserve projectile visibility at high fire rates and collision correctness independent of graphics quality.

Build scalable terrain and prop instantiation, shared materials/meshes, reasonable collision complexity, bounded portal views and bounded dynamic objects. Avoid allocating a new persistent object for every paintball impact. Profile generation, scene load, frame time, memory, physics and network payload separately. Use reproducible seeds, counts and graphics settings. No unsupported hardware performance claim; establish budgets after measuring actual desktop/laptop and eight-player workloads. Low-spec graphics options must not alter authoritative terrain, hitboxes, portal destinations or loot availability.

F3 diagnostics: arena seed/version/signature or compact identifier, generation status/attempt, phase, gravity, performance counters and mismatch indicators; never expose credentials. F5 developer menu: generate/enter seed, inspect bounds, spawn routes, hazards, portals, objectives and loot, validate layout, display failure reasons, inspect camera bounds, regenerate in an authorized test context. F4 inspection as inherited or implemented per CLAUDE.md. Shared-state tools host-validated and restricted to internal development. No new developer function keys. Debug overlays may expose hidden loot only in authorized testing context; normal gameplay must not reveal it through diagnostics.

## 16. Verification and acceptance matrix

Use the smallest meaningful focused test per task. Do not run a full seed sweep or multiplayer regression after every minor change. Maintain fixtures and commands in actual feature docs; final broader regression covers all changed systems. Suggested initial large sweep: 1,000 deterministic seeds distributed across 2–8 generation-player configurations; increase or stratify if coverage is insufficient, rather than treating a count as proof of correctness. Targeted extreme cases must be tested explicitly, because rare combinations may not occur in a random sweep.

| Check | Required evidence |
| --- | --- |
| Determinism | Same descriptor across independent processes yields identical canonical definition/signature; different seeds show meaningful variation |
| Version/seed persistence | Save/import/reuse, incompatible version warning, roster mismatch handling, fallback identity preserved |
| Candidate validation | Bounded retries; invalid geometry/spawn rejected; fallback validated; no hang |
| Spawn | All assigned spawns clear, stable, refill reachable and baseline exit to combat under selected gravity |
| Topology | Open, donut, perforated, islands, soft/rough mountains, temple, city and combinations actually generated |
| Distribution | Player-count weighting allows rare small/large extremes; no accidental fixed arena rotation |
| Gravity | Low/high/near-zero if supported; correct player/projectile behavior and environmental death |
| Traversal | Baseline exits; optional advanced parkour; crouch momentum and launch/portal routes |
| Hazards | Ice, water, wind, fans, pads, moving/breaking/collapsing platforms, lava and gaps; correct attribution |
| Portals | Correct view and transformed motion; projectile ownership; self-hit; bounded loops and rendering |
| Objectives | Zero/one/multiple, stationary/moving, team contest and FFA contest, stable schedules |
| Loot | Obvious/hidden/parkour, auto collection, no duplicate rewards, correct sharing, endless no economy |
| Cinematic | 360 orbit ~20s, metadata/seed, no early control, 180s round starts after countdown |
| Recovery | Reconnect and migration preserve arena/signature, mutable state, timer and rewards; reject stale events |
| Cleanup | Repeated rounds and endless regeneration free old geometry, effects, timers and network state |
| Performance | Measured high-density worlds, portal-heavy seeds, fast projectiles, paint fade and low-spec settings |
| Input | Keyboard/mouse and controller access to seed library, cinematic actions and host rotation configuration |

Use headless structural checks for bulk generation and targeted physics/scene tests for real collisions. Test representative full matches with multiple isolated clients and actual provider where available. ENet/local tests do not establish real EOS behavior. Record PASS, FAIL, NOT RUN or HUMAN TEST REQUIRED, actual commands, seed descriptors, observed signatures and reproduction steps. Final human tests should cover a normal open arena, high-risk holes, a vertical parkour map, low/high gravity, portal-heavy map, team contest, shared loot, controller, spawn refill and repeated regeneration. Humans assess fun, perceived fairness, clarity, movement feel and cinematic readability; automated assertions cannot certify these.

## 17. Remaining decisions and numerical ownership

Confirmed mechanics are not adjustable without owner authorization. Provisional values may be selected and tuned by Opus with rationale and tests, consistent with GAME.md and CLAUDE.md. Keep values centralized and aligned with BALANCE.md. Do not duplicate competing defaults.

Pending technical decisions: deterministic representation and signature implementation; physical size bands and generation weights; gravity distribution; hazard density/forces and platform trigger timings; portal hop/render budgets; fallback attempt budget; seed rotation length/exhaustion UX; objective rates/relocation; performance budgets. Settled by the owner on 2026-12-07: deterministic announced fallback, spawn kept on team change, protection does not cover hazards, attribution clearing after stable-ground recovery, portal self-hits treated like friendly fire, one-time loot, seed compatibility and the GEN-17 loading policy. These are not permission to invent new game modes or contradict owner decisions. Resolve routine engineering choices independently, record open design conflicts, and defer nonblocking dependent tasks according to CLAUDE.md.

## 18. Implementation status

All requirements in this document are planned. No generator, portal, seed library, validation suite or multiplayer integration is claimed implemented. The MFT v1.1.0 baseline and inherited technical documents were verified by PBZ-00 (`docs/features/`); reread the relevant feature documents before coding. Record implemented behavior in `docs/features/` and update GAME.md implementation status; track actual completed tasks and percentage in `docs/run/STATUS.md`. This specification is a supporting design document, not an execution progress record.
