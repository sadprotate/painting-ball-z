# Painting Ball Z — Balance and Initial Gameplay Configuration

Revision 2 — 2026-12-07  
Status: approved by the owner on 2026-12-07 with the owner's design decisions (policies settled; numerical values provisional and tuneable); not implemented or playtested.  
Authority: GAME.md controls creative requirements; CLAUDE.md controls engineering; PROCEDURAL_GENERATION.md controls generator contracts. This document supplies initial numerical configuration and the routine policy choices approved by the owner on 2026-12-07; numerical values stay provisional and tuneable. It must not override confirmed rules. All money below is fictional in-game currency.

## 1. Balance philosophy and configuration ownership

Painting Ball Z is a private, friends-first, two-to-eight-player arcade arena game. Preserve its intentionally chaotic procedural variety, fast movement, visible ballistic projectiles, unusual builds and spectacular cosmetic auras. Do not turn it into a conventional health-based shooter, a ranked competitive service or a persistent progression economy. Fairness is not required for every generated encounter; reliable spawn access and functional gameplay are required.

Numbers marked **Fixed** reflect established owner decisions. Numbers marked **Initial** are proposed values for the first implementation; tune them with evidence without changing the underlying mechanic. A **Policy** is a proposed resolution of an open design detail, not a claim of owner approval. Where an initial value is inconsistent with the verified MFT controller scale or engine behavior, measure, adapt and document the replacement. No hidden independent balancing constants in UI, network handlers or individual weapon scenes.

Use one authoritative gameplay configuration registry or typed resources, consistent with verified MFT conventions (inherited pattern: typed `Resource` configurations such as `PlayerConfig`, developer values in project.godot read through `Product`; `docs/features/architecture.md`). Store time in seconds, distance in meters (verified world scale: 1 unit = 1 m; the inherited player capsule is 1.8 m tall, radius 0.3 m), velocity in m/s, gravity in m/s², force effects as velocity changes, and score/money as nonnegative integer quantities except where fractional accrual is explicitly required. Distinguish base values, purchased levels, derived values and technical limits. Display derived values in the shop and use the same definitions for tests. Host owns the active balance configuration; clients must agree on its compatibility identity. Do not expose these internal knobs as ordinary lobby settings unless specified in GAME.md. Debug overrides belong in authorized developer tools and do not silently modify normal defaults.

## 2. Session timing and fixed rules

| Parameter | Value | Status |
|---|---:|---|
| Minimum / maximum human players | 2 / 8 | Fixed |
| Maps per cycle | 10 | Fixed |
| Live round | 180 s | Fixed |
| Arena cinematic | 20 s | Fixed |
| Start countdown | 3 s | Initial |
| Shopping maximum | 90 s | Fixed working design |
| Round results display | 8 s | Initial (PBZ-051: not specified before; frozen round result between the round and the shop) |
| Initial shopping | None | Fixed |
| Initial wallet | 0 spendable before round one | Policy consistent with no initial shop |
| Respawn countdown | 3 s | Fixed (`respawn_seconds`, applied by PBZ-053) |
| Spawn protection after respawn | 3 s, ends upon firing | Fixed (`protection_seconds`, applied by PBZ-055) |
| Fall attribution: stable-ground recovery time | 3 s | Initial (owner-approved policy, §7.1) |
| Arena loading wait before the overview (GEN-17) | 45 s | Initial (owner-approved policy; `arena_load_timeout_seconds`, applied by PBZ-179: late loaders join when ready) |
| Reconnection reservation | 180 s | Inherited; verified in MFT 1.1.0 (`online/reservation_sec`) |
| Paint decal lifetime | 60 s | Fixed approximate target |
| Endless arena timer / economy | None / frozen | Fixed |

First round starts with identical builds. Grant guaranteed income after the first round, not through a preliminary shopping screen. Ready-up can shorten shopping. Excluding loading and results screens, a ten-round cycle with nine full shops, twenty-second cinematics and three-second countdowns takes 47 min 20 s; with all shops skipped it takes 33 min 50 s. A continuation shop after map ten is additional. Host selects next action. Endless mode may maintain informal feedback and score counters but must not modify finalized results or wallets. No new late joins; reconnect is not a late join.

## 3. Movement and physics

The initial numbers below are a coherent prototype, not measured facts. Preserve inherited input/settings/rebinding and controller support. No sprint, stamina, random weapon spread, physical recoil or fall damage.

| Parameter | Initial value | Purpose |
|---|---:|---|
| Normal horizontal speed | 8 m/s | Responsive arena movement |
| Ground acceleration | 55 m/s² | Quick directional response |
| Ground braking | 65 m/s² | Precise control near edges |
| Base air acceleration | 18 m/s² | Steering and aerial recovery |
| Base gravity | 18 m/s² | Arena-style jump arc |
| Jump launch vertical speed | 8 m/s | Approx. 1.78 m rise at normal gravity without other forces |
| Base crouch ordinary speed | 5 m/s | Non-slide movement |
| Dodge horizontal impulse | 9 m/s | Directional burst, additive subject to safe simulation |
| Dodge cooldown per charge | 2.0 s | Sequential recovery |
| Minimum interval between dodge activations | 0.12 s | Input and collision stability |
| Dodge burst duration | 0.2 s | Braking and ordinary control do not cancel the impulse during the burst (implementation value added by PBZ-016, provisional) |
| Knockback burst duration | 0.25 s | Ground braking pauses after an external impulse so grounded knockback travels; input still steers (implementation value added by PBZ-024, provisional) |
| Downhill acceleration factor | 1.0 × gravity projected onto slope | Momentum from terrain |
| Slide activation minimum slope | 8 degrees | Avoid accidental acceleration on nearly flat surfaces |
| Ordinary bunny-hop retention | 0.95 × prior horizontal speed at eligible landing | Reward timing, not unbounded energy creation |
| Bunny-hop window | 0.12 s after landing | A jump within it is an eligible hop; later, ordinary braking applies (implementation value added by PBZ-021, provisional) |
| Ice friction factor | 0.18 × normal braking | Reduced traction |
| Water movement factor | 0.65 × ordinary movement | Distinct traversal feel |
| Water drag | 3 /s on speed above the water gait | Momentum carried into water fades within about a second (implementation value added by PBZ-022, provisional) |
| Water sink speed | 4 m/s maximum fall speed in water | Readable entry and exit; the ground jump works in water so deep water never traps (implementation value added by PBZ-022, provisional) |

Use normalized movement direction including diagonals. Controller analog movement and dodge selection must remain consistent with keyboard equivalents. Idle dodge direction is forward relative to view (owner-approved, 2026-12-07). Jump and dodge each start with one charge and have independent maxima of three. Landing restores jump charges; it does not refill dodge charges. Sequential dodge recovery regenerates one charge every configured interval until full; show progress for the next charge. Additional jumps use the purchased vertical jump speed and do not refill other charges. No automatic dodge on key hold unless an explicitly rebindable input convention demands it; initial default is one dodge per press.

### 3.1 Crouch momentum

On eligible downhill terrain, crouch enables slope acceleration. Preserve acquired horizontal momentum indefinitely while crouch is held, including across flat ground and aerial movement, except for actual collisions, environmental forces, deliberate steering and technical stability protections. Do not multiply crouched speed by a decay factor each frame or on each jump. Ordinary bunny-hop retention applies only outside this protected crouch behavior. Releasing crouch restores ordinary acceleration/braking; avoid instantaneous discontinuities that cause collision errors. No charge or stamina cost for sliding. Test jump-crouch-land-slide-jump-dodge combinations in every gravity band. Do not use artificial speed caps to erase legitimate movement builds; use a documented finite engine-safety envelope validated under stress.

### 3.2 Gravity and environment

| Gravity multiplier | Initial probability | Gravity at base 18 m/s² |
|---:|---:|---:|
| 0.1 | 5% | 1.8 |
| 0.5 | 15% | 9 |
| 1.0 | 60% | 18 |
| 1.5 | 15% | 27 |
| 2.5 | 5% | 45 |

Use the same map multiplier for player and projectile gravity. Projectile base gravity may be configured separately for arcade trajectory readability (see §5). No random global modifiers other than approved gravity/environmental behavior. No weather or spontaneous mid-round environmental events. Rare near-zero gravity beyond this table is deferred until proven safe; never generate a world from which players cannot leave spawn using basic abilities. Initial launch pads provide 12–22 m/s directional launch velocity; fans/wind provide 3–10 m/s² acceleration while inside their volumes. Moving platform speed 2–5 m/s; collapsing platform warning 0.8 s and optional reset 8 s if configured. These are initial ranges, not a mandate for every map. Lava and out-of-bounds cause elimination, not damage. Validate mandatory routes against actual movement and gravity.

## 4. Knockback, resistance and unbounded purchasing

Base impact velocity change: **10 m/s** (Batch 02: doubled from 5 m/s), in the normalized actual incoming projectile direction in three dimensions. The direction uses velocity at impact, including downward arc or transformed portal trajectory. Do not substitute camera facing or horizontal-only direction. No escalating force from successive hits, headshots or aura tiers.

For outgoing knockback level A and defender resistance level R, initially use:

```text
outgoing_factor(A) = 1 + 0.25 * A
resistance_factor(R) = 1 / (1 + 0.25 * R)
impact_delta_v = base_impact_delta_v * outgoing_factor(A) * resistance_factor(R)
```

Levels begin at zero. Equal outgoing and resistance levels cancel in this illustrative curve. Resistance never becomes exactly immune in gameplay; further levels give diminishing absolute reductions. Same formula for friendly boosting and self-impact (using shooter's outgoing and struck player's resistance), unless owner approves a different rule. Spawn protection supersedes impact from other players. Owner decision (2026-12-07): protection blocks only other players' effects; until it ends a protected player neither scores nor contests an objective zone (counts as absent), may collect loot, and remains subject to environmental hazards and kill volumes (such a death is uncredited). A self-hit, including one returning through a portal, applies directional knockback with this formula and follows the friendly-impact rules of §7. Movement input remains available during knockback. Do not award enemy score for friendly/self impacts. At extreme levels, use finite arithmetic and a documented physics safety envelope; expose a diagnostic if an actual impulse is clamped. No arbitrary purchase-level ceiling on movement speed, outgoing knockback or resistance. A technical limit is not permission to silently accept paid upgrades that no longer produce meaningful effects; report representational saturation and reject unrepresentable transactions without charging.

| Attacker level | Defender level | Effective impact relative to base |
|---:|---:|---:|
| 0 | 0 | 100% |
| 4 | 0 | 200% |
| 0 | 4 | 50% |
| 4 | 4 | 100% |
| 8 | 4 | 150% |

Base speed upgrade initial formula: 8 × (1 + 0.08 × level) m/s. This is independent of crouch-acquired momentum. No cap on purchases, finite validated values only.

## 5. Marker, hopper, tank and barrel

### 5.1 Marker firing tiers

| Tier | Shots/s | Interval s | Cost from previous tier (Initial) |
|---:|---:|---:|---:|
| 0 | 1 | 1.000 | Starting |
| 1 | 3 | 0.333 | 120 |
| 2 | 5 | 0.200 | 200 |
| 3 | 8 | 0.125 | 320 |
| 4 | 10 | 0.100 | 480 |
| 5 | 15 | 0.0667 | 720 |
| 6 | 20 | 0.050 | 1080 |

Starting one shot/s is fixed; intermediate tiers and maximum 20/s are the established proposed progression. Fire automatically while held. Effective rate = min(marker rate, hopper feed rate). Host enforces rate with stable timing; do not quantize 20/s into a slower rate due to render FPS. A valid trigger press that does not produce a projectile due to empty resources or cooldown is not a missed shot. Every emitted shot consumes one paintball and one gas unit; no physical recoil. Maximum eight players firing at 20/s produces 160 projectiles/s, before decorative effects. Pool visuals and bound active projectiles without silently deleting valid hits.

### 5.2 Hopper

| Capacity | Base reload duration (Fixed) | Upgrade price from prior capacity (Initial) |
|---:|---:|---:|
| 50 | 1.0 s | Starting |
| 100 | 1.5 s | 90 |
| 200 | 2.0 s | 160 |

Gravity feed 5/s; electric feed 20/s (initial maximum). Electric conversion costs 220 and retains existing capacity. Capacity can be increased before or after conversion. No separate purchasable spare ammunition. Reload on R or controller binding; unlimited reserve. Refill at animation completion, not at start. Shooting continues during reload while ammo and gas remain. One reload at a time; repeated presses do not duplicate ammo or reset progress. Reload visual obstruction is intentional, not spread. Initial reload visual should cover a peripheral part of aiming view and remain readable; scale duration with reload upgrade. Death/round reset cancels pending reload. Reload while full may be ignored without resource change.

### 5.3 Propellant

| Capacity in shots | Price from prior capacity (Initial) |
|---:|---:|
| 50 | Starting |
| 100 | 100 |
| 200 | 180 |

CO2 is starting type; compressed air conversion costs 200 and preserves capacity. No pressure simulation. Initial CO2 vapor puff lasts 0.35 s, pooling overlapping emissions with bounded intensity; at rapid fire it obscures the muzzle-side view but never alters the aiming vector. Compressed air produces no obstructive CO2 cloud. Spawn refill instantly restores gas to maximum when touched, not hopper ammo. No refill delay or interaction key. Respawn and next round start restore both resources. A full 50/100/200-shot tank at 20/s lasts 2.5/5/10 s of uninterrupted fire; this is intended to make gas logistics matter. Test whether actual map sizes and gas station routes make high-rate markers enjoyable; tune cost and range before considering any owner-approved resource rule change.

### 5.4 Barrel and projectiles

| Tier | Initial launch speed m/s | Cost from previous tier |
|---|---:|---:|
| Stock | 24 | Starting |
| Extended | 30 | 80 |
| Long | 38 | 140 |
| Advanced | 48 | 230 |
| Extreme-range | 60 | 360 |

Projectile base gravity = 9 m/s² (Batch 02: 25% below 12 m/s²), multiplied by the arena gravity factor. Use actual ballistic travel, not hitscan or random spread. Longer barrels increase launch velocity and effective range. Example stock horizontal shot from height 1.5 m reaches flat ground after about 0.577 s and travels 13.86 m at normal gravity; extreme barrel travels 34.64 m at the same angle/height. Aimed arcs extend these ranges. Aim and muzzle collision must be intuitive and prevent wall bypass. Use swept collision suitable for thin stickman bodies; collision proxies derived from the character model, with body capsule radii multiplied by 1.25 (Batch 02); head radius and visible proportions are unchanged. Initial projectile lifetime 8 s; validate extreme low gravity, long-range shots and portal traversal before choosing final limit. Bounds expiration resolves as a miss. No damage to scenery. Paintballs match shooter color as proposed in GAME.md.

## 6. Character upgrade catalogue and prices

All prices are Initial; costs are integer fictional money. For a repeatable uncapped stat, next purchase at current level L costs ceil(base_price × 1.5^L), with level 0 price equal to base price. Use checked arithmetic or a safe exact recurrence with documented rounding; do not accept negative, overflowed or nonfinite prices. No selling, refunds, respecs or shared upgrade inventory.

| Upgrade | Base price | Effect per level / tier | Max level |
|---|---:|---|---|
| Movement speed | 100 | +8% of base speed | Uncapped |
| Outgoing knockback | 100 | +25% of base impulse | Uncapped |
| Knockback resistance | 100 | Formula §4 | Uncapped |
| Jump height | 110 | +15% of base height (vertical speed × sqrt(1 + 0.15L)) | 4 |
| Jump charges | 180 / 320 | Double / triple jump | 2 purchases |
| Dodge charges | 180 / 320 | Double / triple dodge | 2 purchases |
| Dodge distance | 100 | +12% of base dodge impulse | 4 |
| Dodge cooldown | 110 | 2.0 × 0.85^L seconds | 4 |
| Air control | 80 | +15% of base air acceleration | 4 |
| Slide acceleration | 90 | +10% of base slope factor | 4 |
| Reload speed | 80 | duration / (1 + 0.20L) | 4 |

For finite repeated stats use the same 1.5 price multiplier unless explicit tier prices are supplied. Jump/dodge charge purchases are sequential and cannot skip tiers. Max reload speed at level 4 gives durations approximately 0.56/0.83/1.11 s for 50/100/200. Max cooldown level 4 gives approximately 1.04 s per charge. No accuracy or stamina upgrades, no aura power bonuses. No upgrade restores ammo, position or aura during live rounds; shopping only, next round starts full. Shop displays current and next values, prices, effective firing rate, bottlenecks and limits.

Example uncapped purchase prices: 100, 150, 225, 338, 507, 760 (depending on exact rounding rule; use direct ceil formula as authority, which yields 100, 150, 225, 338, 507, 760). Total cost of first six levels: 2080. Calculate prices from configuration, never copy the example into code. A player who chooses one extreme build should sacrifice breadth of equipment improvements. The economy is the primary natural restriction, not arbitrary level caps.

## 7. Scoring and consecutive-shot accounting

Score is separate from money and aura progress. Initial values aim to keep combat-only maps viable while making objective occupation worthwhile. All points are additive unless a row is explicitly exclusive. Host records one score event per authoritative outcome, tied to stable actor, victim life, shot/event and round identifiers.

| Event | Score | Notes |
|---|---:|---|
| Valid enemy hit | 1 | Includes headshot |
| Headshot | +2 | Total 3 for a head hit |
| Double hit | +2 | Once crossing 2 in one chain |
| Triple hit | +3 | Once crossing 3 in one chain |
| Double headshot | +3 | Once crossing 2 consecutive heads |
| Direct elimination | 15 | Five consecutive hits or three consecutive heads |
| Environmental elimination / ring-out | 20 | Alternative to direct elimination, not both |
| Objective removal | 8 | Valid enemy knockback exit |
| Double kill | +5 | Second elimination within 5 s of prior credited elimination |
| Triple kill | +10 | Third within chain, once per chain |
| Shutdown | Tier bounty in §8 | Add to one valid enemy elimination |
| Uncontested objective | 1 per second | Per zone per player/side, not multiplied by teammates |
| Loot | 0 | Money only |
| Friendly / self-hit | 0 | No score, kill credit or aura |

Five consecutive hits on same enemy or three consecutive headshots eliminate (Fixed). Headshots advance both counters; body interrupts head counter only. A missed projectile resets both. Owner-approved policy (2026-12-07): hitting a different enemy starts a new target chain; a friendly or self impact (including a self-hit returning through a portal) interrupts the chain and gives no elimination, score or aura. Resolve each emitted projectile in firing order, not arbitrary arrival order. Do not hold unresolved chains forever: bound by projectile lifetime and round/life validity. Host applies physical impact immediately when valid; score and elimination chain processing follows deterministic resolution order. Test delayed outcomes, portals, simultaneous shots and target respawn; do not retroactively kill a new life. Once a kill is credited, close that chain and do not award a second kill for the same life. Multi-kill chain resets after five seconds without credited elimination or on death/round end; fourth and subsequent kills earn their ordinary points and aura but not repeated double/triple bonus. Optional announcements do not imply additional points.

### 7.1 Environmental attribution and removals

Owner-approved policy (2026-12-07): the last valid opposing hitter is retained until victim death, round reset, invalidation by team relationship change, or the victim standing continuously on stable, non-hazard ground for the configured recovery time (§2; moving platforms count as stable ground, collapsing and hazard surfaces do not). Falls, portal traversal and knockback chains never clear it; no five/ten-second fall timeout. A friendly or self-hit does not replace the last opposing attacker. If an immediately attributable friendly/self boost alone causes a fall, do not grant the friendly/self actor credit; where a prior opponent exists, follow last-opponent policy. Environmental hazards use identical attribution. Death without eligible opponent is uncredited. No negative score for accidental death initially.

For objective removal, initial policy: award once per genuine exit from a currently active zone due to an enemy hit within 2 s of exit, while the victim had occupied it for at least 0.5 s; use displacement direction and occupancy state to distinguish voluntary exits where feasible. No removal from objective relocation, ordinary departure or death alone; a knockback exit followed by a later ring-out may award both. Debounce same attacker/victim/zone pair for 2 s to avoid boundary jitter. These short windows apply to removal only, never environmental kill attribution.

Removals (PBZ-108; objectives.md "Removals"): as above, judged by the host on the arena clock from the victim's last enemy push (the knockback actually sent), which must land while the victim is inside; a push pointing more than `removal_max_push_angle` (120°, provisional) away from the exit's outward direction marks a voluntary exit; a credited push is consumed. Measured in the ENet removal duel: one 8-point removal for a Knockback 2 shot pushing the client 1.6 m out of the hill (it survives); none for a walk-out after an inward push or unhit.

## 8. Aura progression and bounty

Aura is cosmetic, independent of accuracy chains and spendable money. No combat advantage. Earn life-local aura progress from valid combat achievements; reset on death or round end, never on misses or being hit. Do not award aura for objective occupancy alone, loot or friendly boosts. Initial increments:

| Event | Aura units |
|---|---:|
| Enemy hit | 1 |
| Headshot bonus | +1 |
| Double / triple hit milestone | +1 / +2 |
| Direct or environmental elimination | +4 |
| Objective removal | +3 |
| Double / triple kill bonus | +2 / +3 |

| Tier | Threshold (life total) | Shutdown score bonus |
|---|---:|---:|
| Normal | 0 | 0 |
| Impressive! | 5 | 3 |
| Fantastic! | 12 | 6 |
| Majestic! | 22 | 10 |
| Unstoppable! | 35 | 15 |
| Super Strong Man! | 50 | 22 |
| Super Strong Man 3! | 75 | 32 |
| Super God Man! | 110 | 50 |

Applied by PBZ-058 (`Auras`, BalanceConfig `aura_*`; docs/features/match.md "Power aura and bounty"). The double headshot milestone earns no aura units (not listed above).

No Super Strong Man 2. No further mechanical tier after Super God Man; retain its visual state until reset. Capture victim tier before reset to compute bounty once; no bounty on uncredited deaths. Do not recursively award aura from shutdown score itself. Owner-approved (2026-12-07): major aura tiers (Super Strong Man and above) are announced globally, ordinary calls locally. If one event crosses several thresholds, show highest newly reached tier and avoid queueing every lower announcement. Team color must remain readable. First-person aura is visible but does not obstruct crosshair beyond subtle peripheral effects. No strobing requirement; honor inherited camera/accessibility settings where applicable.

## 9. Objectives and generation weights

Initial selection weights, conditional on compatible geometry: no objectives 35%, one stationary hill 30%, sequential/moving hill 20%, multiple simultaneous hills 15%. Multiple mode initially 2–3 zones, sequential mode 3 locations activated for 60 s each. Initial hill radius 3.5 m; scale for intended surface and player count without allowing inaccessible volumes. Main fighting access from spawn is mandatory; optional scoring routes may be difficult. Occupancy accrues one point/s per uncontested side per active zone, using host time and deterministic fractional accumulation. Any enemy contests regardless of number; teammates do not multiply income. FFA multiple distinct players contest. No score during pre-round, dead state, migration freeze or finalized phase. Policy: spawn-protected players cannot earn or contest objective points until protection ends but may collect loot (owner decision of 2026-12-07, GAME.md §11 and §4 above; reconciled by PBZ-055); display restriction and ensure firing ends protection immediately. Revisit this policy if it makes early objective access frustrating.

Objective generation (PBZ-105, provisional; generation.md "Objective zones"): the weights above per arena; the zone radius grows by 0.1 m per player beyond two (`hill_radius_per_player`: 4.1 m for eight) and shrinks in 0.5 m steps to 2.5 m (`hill_min_radius`) where ground is short; each zone seeks raised ground with chance 0.25 (`elevated_hill_chance`); a sequential hill's locations take turns for `sequential_zone_seconds` each. Ground too short for the draw gives fewer zones, a single hill or none. Measured over 300 default seeds: none 95, single 92, sequential 65 and multiple 48 arenas, 4 of them with fewer zones than drawn; 402 zones, 62 elevated.

Occupancy (PBZ-106; objectives.md): as above, one `score_objective_second` award per 1000 ms an uncontested side holds an active zone; the held time is kept per zone and side for the whole arena (the host's arena clock in whole milliseconds, at most one second per step), and the award rotates among the side's occupants. Dead, spawn-protected and away players neither score nor contest. Measured in the ENet hill duel: 3 points for 3 s alone, none in 2.5 s contested, every held millisecond counted once (3015 ms counted over 3000 ms of arena clock).

Relocation (PBZ-107; objectives.md "Relocation"): a moving hill's turns are whole milliseconds of the arena clock; a side's partial second follows the hill to its next location. Its next location shows as a faint preview for `relocation_warning_seconds` (10 s, provisional; 0 shows none) before each move, with a "moves in N s" countdown and a notice. Measured in the ENet moving-hill duel: awards for the old zone until the move and the new one after it, every held millisecond counted once (10121 ms counted over 10112 ms; 10156 over 10141 with 80 ± 30 ms lag and 5 % loss).

Initial lethal-surface density (PBZ-084, provisional): an arena has lava with chance 0.35, then at most 4 pools (fewer where the terrain has no suitable flat ground), together at most 10% of the arena's disc (`lava_chance`, `lava_max_pools`; generation.md "Hazards and the void boundary"). Tune with playtests; the generator may select none.

Initial ice and water density (PBZ-094, provisional): ice sheets with chance 0.25 (0.7 in the snow biome), at most 3 per arena; walk-in water basins with chance 0.3, at most 2, outside the main area; both only where there is level natural ground (`ice_chance`, `ice_snow_chance`, `ice_max_patches`, `water_chance`, `water_max_pools`; generation.md "Ice and water"). Movement on them uses §3 (ice friction, water factor and drag).

Initial wind and fan density (PBZ-095, provisional): wind zones with chance 0.25, at most 2 per arena, strength in the lower 60 % of the fan/wind range (3–7.2 m/s²); fans with chance 0.3, at most 3, strength 0.45–0.6 × the arena's gravity clamped to the range, and no fans where that range would lift standing players or barely help (default: none at ×0.1 and ×2.5 gravity) (`wind_chance`, `wind_max_zones`, `fan_chance`, `fan_max_units`; generation.md "Wind and fans").

Batch 02 launch strength: runtime upward velocity is at least sqrt(2 × 18 × 15.24) = 23.423 m/s, targeting 15.24 m (50 ft) rise at normal gravity. The default straight-up pad previously launched at 16 m/s. Environmental gravity still modifies the flight. Approved generated pad placement, stored directions, 12–22 m/s directional speeds and map generation remain unchanged; runtime horizontal velocity is retained. Generated landing previews describe the original trajectory and are not a guarantee for the stronger launch.

Initial launch pad density (PBZ-096, provisional): pads with chance 0.35, at most 2 per arena, each launching at 1.12 × the least speed reaching its validated landing area within the 12–22 m/s range (rare at ×2.5 gravity, practically none at ×0.1) (`pad_chance`, `pad_max_units`; generation.md "Launch pads").

Initial moving platform density (PBZ-097, provisional): moving platforms with chance 0.4, at most 2 per arena (fewer where no two docks face each other across a clear gap: none on the mountain families), each a 3 m square shuttling 4–32 m between two docks at a peak speed drawn from the 2–5 m/s range above (cosine ease) and resting 1.5 s at each dock (`platform_chance`, `platform_max_units`, `platform_dwell_seconds`, `moving_platform_speed_range`; generation.md "Moving platforms").

Initial collapse bridge density and timing (PBZ-098, provisional): bridges of 3 m wide stone tiles (at most 2 m each) across a gap between two docks with chance 0.35, at most 2 per arena (where two docks face each other, as for platforms); 40 % collapse whole on a schedule (first warning and the stand between collapses drawn from 6–14 s of arena time), the others break tile by tile under players; every tile shakes 0.8 s before it gives way and stands again after 8 s (`collapse_chance`, `collapse_max_units`, `collapse_timer_share`, `collapse_up_range`, `collapse_warning_seconds`, `collapse_reset_seconds`; generation.md "Breaking and collapsing bridges"). Crumbling tiles are not stable ground for §7.1.

Initial portal density (PBZ-100, provisional): portals with chance 0.3, at most 2 groups per arena, each a pair or, with share 0.25, a ring of three; openings 2.2 × 3 m in upright frames on level ground with 3 m clear in front, the members of a group at least 12 m apart (none on the mountain families) (`portal_chance`, `portal_max_groups`, `portal_ring_share`; generation.md "Portals"). Portal-heavy arenas (PBZ-104, provisional): an arena with portals is portal-heavy with chance 0.2 and then targets half to all of min(1 + diameter / 20 m, 6) groups (`portal_heavy_chance`, `portal_heavy_groups`; generation.md "Routes through portals"). Hop budgets of traversal (engineering bounds, not tuning values): a player or paintball passes at most 4 portals per physics step (`PortalNetwork.MAX_HOPS`; a player waits at the last exit, a ball ends as a miss), and a paintball at most 32 in one flight (`ProjectileFlight.MAX_FLIGHT_HOPS`; movement.md "Portal traversal", combat.md "Portals"). View budgets per graphics level: generation.md "Portal views".

Route validation (PBZ-086) assumes the movement values of §3 and the purchasable maxima of §5 (`BalanceConfig.reach_movement()`, part of the generation profile): retuning them changes which arenas pass and the profile digest of saved seeds. Its safety margins are generator constants (generation.md "Reachability and route tags").

Reuse the proposed size weights in PROCEDURAL_GENERATION.md §4.1, not an independent duplicate configuration. Initial effective traversal diameters: small 35–55 m, medium 55–85 m, large 85–125 m, huge 125–180 m, adapted for vertical/interior/floating topology. These are trial ranges, not hard geometric dimensions. Validate encounter frequency and refill travel time rather than simply enlarging bounds. Sunny only. No special world modifiers, bots, weather or paintball destruction.

## 10. Economy and reward model

### 10.1 Round income

| Source | Initial value | Eligibility |
|---|---:|---|
| Participation | 120 per player | Eligible participant at round settlement, including reserved reconnecting player |
| Winner bonus | 80 per player | Winning player or each eligible winning team member |
| Fighter performance | floor(eligible combat score / 20), capped at 40 | Individual combat events only, excludes zone score and loot |
| Loose money pickup | 15 | Collector or shared team recipients |
| Visible chest / locker | 40 | Same |
| Hidden stash | 65 | Same |
| Difficult parkour treasure | 100 | Same |

First guaranteed 120 allows at least one basic upgrade. The winning player receives at least 200; fighter income is deliberately small relative to guaranteed income and loot. Initial per-map total generated loot budget: 80 + 30 × generation player count, with reasonable random variation (±25%), using the listed denominations and coherent reachable placements. For two players this is roughly 140; eight players roughly 320. Large treasures and loose pickups are one-time per round (owner decision, 2026-12-07); nothing respawns within a round and there is no repeatable farming. The generator may produce less loot or no loot if placement is unsuitable; don't put it in invalid geometry to meet a budget. Budget and reward values should be centralized and tuneable. Implementation (PBZ-109; generation.md "Loot"): each arena draws a plan before placing anything: a parkour treasure (`loot_treasure_value` 100) with chance 0.6 on raised ground or a skilled route, 0–2 hidden stashes (65) under cover or on the outskirts, 1–2 chests or lockers (40) on walking ground, trimmed to fit the budget; loose pickups (15) fill the rest. Measured over 200 seeds: 97 % of the budget placed, about 8 items per arena; a special item without a fitting site becomes loose pickups. Collection is by walking over the item, decided by the host, the first player by stable id winning simultaneous contact. No income for friendly/self hits, uncredited deaths, or endless arena. No cash award per raw hit beyond fighter score conversion, reducing runaway automatic-fire income.

Illustrative ten-round player totals before purchases: minimum 1200; winning every round adds 800; fighter performance adds at most 400; loot varies. A player with 1200 can buy several moderate upgrades, but cannot buy every equipment path. Continued cycles allow deeper specialization. Prices and income should be reviewed after observed two-, four- and eight-player games, not optimized exclusively for perfect aim simulations.

### 10.2 Shared income and team switching

Optional lobby rule. When off, individual earnings go to the earner. When on, distribute loot and individual fighter income equally among eligible current teammates (including earner); each has personal wallet and independent purchases. Participation/winner bonuses remain direct per-player, not split. Owner-approved policy (2026-12-07): include disconnected players with valid reserved slots; exclude expired/kicked slots. Divide integer rewards via quotient and remainder; assign remainder deterministically with a rotating stable-ID cursor per team to avoid systematic advantage. Preserve cursor through migration. No creation/loss of money.

Example: two players collect 800 and 200: each receives 500 shared loot. For three players collecting a 100-value chest, receive 34/33/33 in rotating order. Team change applies only to future earnings; never redistribute existing wallets or upgrades. Fighter reward uses team membership at event time: accumulate eligible combat points by recipient-team snapshot, then settle capped individual fighter payout proportionately across those buckets at round end, distributing with captured eligible recipients; use deterministic rounding and avoid repeated payout. If implementation complexity outweighs benefit, propose an equivalent immediate fractional accrual method without changing ownership or cap. Do not allow switching to duplicate participation/winner payouts. No shared equipment inventory.

Owner decision for team switches (2026-12-07): players may switch through the Tab scoreboard at any time during a round and between rounds, with no end-of-round restriction (friends-first, even if it permits tactical advantages). Keep individual upgrades, equipment, wallet and player state; keep the assigned spawn and refill location until the next arena; switch colors/relationships immediately; previous team scores stay with the previous team. A switch never restores ammunition, gas, dodge charges or other player state, never changes aura progression and never teleports; accuracy chains held by players who remain opponents are kept, and only chains made invalid by the new relationship are cleared. Winner reward and team round victory belong to eligible players on the winning team at round end; personal statistics retain own actions. Host validates capacity. Record the exact final policy and test switches during active scoring, queued projectiles and reconnect. Existing projectiles retain shooter identity; determine friendly/enemy relation at impact and resolve accuracy accounting consistently. Clear invalid target chains/attribution when relationships change, not aura.

### 10.3 Results and ties

Round winner is highest map score. Cycle winner is most round wins; use cumulative score as tiebreaker. Owner-approved policy (2026-12-07): exact round score ties are draws (no round win or winner bonus; participation still awarded); exact cycle ties after cumulative score are shared winners. No sudden death or extra timed round by default. Team score and wins are keyed by stable team identity, not color display text or current member list. Preserve finalized records across switches and continuation. Display per-cycle and extended totals separately. Reward settlement is idempotent and survives host migration; no shopping until settlement committed. On abandoned session, never carry wallets into fresh game.

## 11. Presentation and performance defaults

Arcade HUD: current round/time, score, streak/accuracy indicators, power tier, hopper/gas, jump/dodge charges, cooldown, money, objectives, hitmarkers and announcements. No health bar. Body/head/kill/ring-out/removal feedback distinct and readable; team outlines/glow and nameplates follow verified MFT behavior and GAME.md. Initial hitmarker duration 0.15 s; major announcement 1.5 s; merge repeated rapid events into counters instead of flooding text/audio. Initial decal hold 30 s then fade to zero by 60 s. Proposed active decal budgets by graphics quality: low 256, medium 512, high 1024; evict oldest/farthest as needed, without affecting projectile collision. Decorative effects are not authoritative gameplay. Audio assets original and replaceable; avoid relying on network-synchronized decorative particles. No VOIP.

## 12. Validation and tuning protocol

Use targeted automated checks after changed tasks and one proportionate final regression per CLAUDE.md. No full suite per small tuning change. Required balance checks:

- Fixed rules: five consecutive hits, three consecutive heads, miss reset, body interruption, constant base knockback, three-second respawn/protection, no stamina/recoil/spread/fall damage, no aura power bonuses.
- Weapon tiers: all rate/feeding combinations, continuous fire, resource depletion, reload during fire, reload speed, exact instant gas refill, death/round reset and projectile arcs in all gravity bands.
- Physics: diagonal normalization, jump/dodge recovery, maintained crouch momentum, bunny hopping, three-dimensional/friendly/self knockback, resistance never grants ordinary immunity, high-level arithmetic and collision stability.
- Scoring: overlapping hits, target switches, delayed projectiles, same-life deduplication, environmental attribution on long falls, removal debouncing, contested zones, all aura tiers/bounties, round ties and cycle winner.
- Economy: minimum reward buys at least one initial upgrade; winners earn more; cap fighter payout; shared 2/3/4+ member distributions conserve currency; no pre-round/live/endless purchases; purchase validation; no selling; continuation and reconnect/migration exactly-once settlement.
- Procedural: baseline spawn reachability, gravity impacts, size distribution, loot budget/placement and seed reproducibility; use generator verification requirements rather than an extra redundant sweep.
- Performance: eight clients or feasible automated equivalents at maximum configured rate; bounded paint/portal/projectile resources; report real hardware and actual results. Human test remains required for responsiveness, fun, controller feel, reload/cloud obstruction, build variety and encounter pacing.

Collect aggregate non-sensitive metrics in development: points by source, reward distributions, win count versus income, upgrade uptake, time to first elimination, gas refill frequency/travel time, objective occupancy/contesting, ring-out rate, aura tier frequency, player speed extremes and frame/network costs. No chat contents or secrets in telemetry. Compare combat-only and objective maps, early and late rounds, individual and shared economies. Tune initial values with documented rationale. Never silently relax confirmed elimination or resource rules to make a test pass. Any owner-required change to a fixed mechanic requires explicit approval; provisional values may be tuned under roadmap authorization.

## 13. Open decisions and implementation status

The owner approved the policies above on 2026-12-07 (`docs/run/PREPARATION.md` §8): target switching, self/friendly streak interruption including portal self-hits, stable-ground attribution clearing, team switching without an end-of-round restriction, shared income recipients, exact ties, spawn protection with objectives, loot and hazards, aura thresholds and the Unstoppable label, one-time loot, idle dodge, recharge order, paint color, announcement audience and the all-player nameplate default. Numerical values remain provisional and tuneable under §12. Exact physics stability envelopes, collision dimensions, network timing and rendering costs require implementation measurements. No commercial balancing certification is implied. The MFT 1.1.0 baseline, APIs, runtime and EOS integration were verified by PBZ-00 (automated checks and single-identity real EOS, `docs/run/PREPARATION.md`); real EOS with several players remains to be tested.

Implementation status: **not implemented**. All numerical tables are design configuration proposals, not measured results. Update implementation feature documents with actual resource paths, defaults, test results and deviations; maintain this specification as the intended balance reference. Do not mark any automated or human test passed without execution.
