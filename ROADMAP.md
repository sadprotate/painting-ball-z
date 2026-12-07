# Painting Ball Z — Master Implementation Roadmap

**Revision:** 3 — revision 2 (reconciled with the verified foundation during PBZ-00 initialization; inventory changes in §16 approved by the owner on 2026-12-07) plus the documented corrections for the owner's final artistic direction of the same day (§16: PBZ-180 added, art scopes reworded). Not authorization to implement.  
**Studio:** Sad Dev | **Foundation:** MFT v1.1.0, tag `v1.1.0`, commit `52fa40c8089f4ad6f9e54eff139c0285d5ea635a`, network protocol 5 (verified)  
**Execution model:** one authorized run, 177 implementation and verification tasks, 11 internal milestones.

## 1. Authority and execution contract

This inventory operationalizes GAME.md, CLAUDE.md, PROCEDURAL_GENERATION.md, BALANCE.md and TESTING.md. Confirmed game mechanics and engineering invariants take precedence over this plan; provisional values and policies stay provisional. Read the relevant source sections and full referenced acceptance cases before implementing each task. This roadmap is a proposal, not a claim that any functionality exists. Do not begin until the owner authorizes the complete run. The template baseline, independent repository and project identity were verified during PBZ-00 initialization (`docs/run/PREPARATION.md`); PBZ-001 re-verifies them at the start of the run.

Milestones are organizational only: no separate branches, mandatory approvals, milestone releases or human playtests. Follow CLAUDE.md for the smallest meaningful focused check per task, three distinct unsuccessful fixes before recording a blocker, documentation and individual commits. Never rerun unrelated tests merely to check a box. Test IDs below refer to TESTING.md; when a case spans multiple tasks, test only the portion implemented now and complete the cross-system assertion when all prerequisites exist. A human-only test may remain HUMAN TEST REQUIRED where allowed; do not report it passed. No new features simply to increase task count.

## 2. Dependencies and persistent progress

Tasks are listed in intended order. Each milestone depends on the relevant completed contracts in preceding milestones, not on unrelated cosmetic or external checks. Within a milestone, earlier tasks provide prerequisites for later tasks unless the implementation already supplies them; verify actual dependencies before coding. The explicit prerequisite column identifies the immediately preceding planned task as the default sequencing dependency, **not** a claim that every pair has a hard technical dependency. If blocked, record actual hard dependencies and continue independent tasks, with justified local reordering in STATUS.md. Interfaces for later systems may be introduced early but must not be claimed fully implemented until their integration task passes. Existing inherited functionality may satisfy a task through inspection and focused evidence rather than rebuilding it.

Maintain `docs/run/PROMPT.md`, `docs/run/STATUS.md`, and final `docs/run/PLAYTEST.md` as defined in CLAUDE.md. Use the IDs below in commit messages and in the STATUS.md ledger; Git/GitHub and these repository documents are the only task-tracking system (no external issue tracker). Task IDs are stable identifiers, not positions: the table order is the execution order, and retired IDs are never reused. Record task state, actual dependency exceptions, test evidence, commit, human checks, blocker and next eligible task. On resume, read CLAUDE.md and STATUS.md, verify branch and last checkpoint, and continue without restarting completed tasks.

Progress = completed authorized tasks / 177 × 100, rounded to one decimal; blocked, pending and in-progress tasks do not count. Counts must sum to the authorized denominator. Any authorized scope change records old/new denominator and reason. Human acceptance is tracked separately. Initial progress is 0.0%; no tasks have been executed here.

Example ledger fields: `ID | state | actual dependencies | evidence | commit | manual checks | notes`. Example progress: `0/177 complete | 0.0% | 0 active | 0 blocked | 177 pending`.

## 3. Milestone inventory


| Milestone | Scope | Tasks | Cumulative tasks |
|---|---|---:|---:|
| M01 | Foundation and run bootstrap | 12 | 12 |
| M02 | Movement and player representation | 15 | 27 |
| M03 | Weapons and combat primitives | 23 | 50 |
| M04 | Session lifecycle and economy | 23 | 73 |
| M05 | Procedural generation foundation | 20 | 93 |
| M06 | Hazards, portals and objectives | 19 | 112 |
| M07 | Multiplayer recovery and integration | 12 | 124 |
| M08 | Presentation, art and interface | 21 | 145 |
| M09 | Audio and effects | 8 | 153 |
| M10 | Developer tools and performance | 12 | 165 |
| M11 | Final integration and delivery | 12 | 177 |

Retired IDs (completed by PBZ-00 initialization before the run, not part of the denominator; evidence in `docs/run/PREPARATION.md`): PBZ-002, PBZ-004, PBZ-007. Added IDs: PBZ-176 to PBZ-179. Rationale in §16.

## 4. M01 — Foundation and run bootstrap

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-001 | Re-verify the PBZ-00 baseline (origin, identity, isolation tests, export), clean synchronized `main` and the authorized run branch; commit the owner's `concept_art/` reference package with a `.gdignore` (ART_DIRECTION.md §16) | Owner authorization + PBZ-00 baseline | BASE-01, BASE-02, BASE-03 |
| PBZ-003 | Record the master authorization in `docs/run/PROMPT.md`; initialize the run ledger and resume checkpoint in STATUS.md with the authorized denominator | PBZ-001 | BASE-01 |
| PBZ-005 | Verify EOS configuration fingerprint and isolation without changing external accounts (shared inherited EOS product, CLAUDE.md §4.4) | PBZ-003 | BASE-03, NET-15 |
| PBZ-006 | Smoke-test inherited menu, lobby, settings and development provider | PBZ-005 | BASE-04, NET-01 |
| PBZ-008 | Disable new late joins while retaining reserved reconnection | PBZ-006 | NET-02, NET-03 |
| PBZ-009 | Remove player-facing voice features, settings and the push-to-talk action; retain text chat and moderation | PBZ-008 | BASE-05, NET-13 |
| PBZ-010 | Remove third-person play, sprint and stamina and retire their input actions (sprint, toggle_view); isolate demo content (beach ball, flashlight, doors/switches, throw/drop actions) as test fixtures | PBZ-009 | BASE-05 |
| PBZ-011 | Define centralized balance resources, validation and stable configuration identifiers | PBZ-010 | MOV-12, EQ-11 |
| PBZ-012 | Define authoritative session/player/life identifiers and serializable state interfaces; each later authoritative system registers its StateSync section and host validation when it is implemented | PBZ-011 | NET-03, NET-05 |
| PBZ-177 | Host lobby match configuration: Team/FFA per lobby, capacity 2–8 with a two-player start minimum (development-only solo override), shared-income and rotation options as host-owned replicated settings locked at match start | PBZ-012 | SES-01, NET-01 |
| PBZ-013 | Establish isolated automated client and target fixtures (headless, development-gated), not playable bots | PBZ-177 | DEV-04 |
| PBZ-176 | Build a static graybox development arena (slopes, gaps, heights, fixed spawn slots, refill zone) as the match scene until generated arenas exist; keep it as a test fixture | PBZ-013 | MOV-07, MOV-09, EQ-07 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 5. M02 — Movement and player representation

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-014 | Adapt first-person movement and analog/keyboard controls, normalized diagonals | PBZ-176 | MOV-01 |
| PBZ-015 | Bind directional dodge and controller equivalent through inherited input system | PBZ-014 | MOV-02, MOV-14 |
| PBZ-016 | Implement dodge impulses, charge tiers and recharge state | PBZ-015 | MOV-03, MOV-04 |
| PBZ-017 | Implement jump charge tiers and landing reset | PBZ-016 | MOV-05 |
| PBZ-018 | Implement aerial steering and dodge/jump combination | PBZ-017 | MOV-06 |
| PBZ-019 | Implement crouch and downhill acceleration | PBZ-018 | MOV-07 |
| PBZ-020 | Preserve acquired crouch momentum across slopes, flat ground and airborne transitions; release ends retention | PBZ-019 | MOV-08 |
| PBZ-021 | Implement bunny-hop momentum retention | PBZ-020 | MOV-09 |
| PBZ-022 | Implement physics interfaces for per-map gravity and surface effects | PBZ-021 | MOV-10 |
| PBZ-023 | Implement player collision, stacking and obstruction | PBZ-022 | MOV-11 |
| PBZ-024 | Implement external directional impulse interface and safe numerical bounds | PBZ-023 | MOV-12 |
| PBZ-025 | Separate invalid-state recovery from gameplay void elimination | PBZ-024 | MOV-13 |
| PBZ-026 | Replicate movement, charges, crouch and impulse state using the verified MFT owner-simulated model; extend host plausibility validation for dodges, jumps, knockback, pads, portals, gravity and purchased speed | PBZ-025 | NET-10, NET-12 |
| PBZ-027 | Build original stickman collision rig with thin limbs and distinct head hitbox | PBZ-026 | CMB-09, UI-06 |
| PBZ-028 | Integrate team/FFA colors, nameplate policy and identity presentation | PBZ-027 | UI-06 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 6. M03 — Weapons and combat primitives

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-029 | Create marker, hopper, gas and barrel equipment data and starting loadout | PBZ-028 | EQ-01 |
| PBZ-030 | Implement host-validated firing cadence and automatic trigger; bind fire (mouse and controller) through the inherited input system | PBZ-029 | EQ-02 |
| PBZ-031 | Implement independent hopper feeding ceiling and capacity tiers | PBZ-030 | EQ-02, EQ-03 |
| PBZ-032 | Implement independent gas capacity and consumption | PBZ-031 | EQ-06 |
| PBZ-033 | Implement reload timing, repeat-input handling and unlimited reserve; bind reload (keyboard and controller) | PBZ-032 | EQ-03, EQ-05 |
| PBZ-034 | Support concurrent firing/reload with atomic ammunition accounting | PBZ-033 | EQ-04, EQ-05 |
| PBZ-035 | Implement instant gas refill zone and idempotent entry | PBZ-034 | EQ-07 |
| PBZ-036 | Implement CO2/compressed-air distinction and effect hook | PBZ-035 | EQ-08 |
| PBZ-037 | Implement barrel tier projectile velocity and range | PBZ-036 | EQ-09 |
| PBZ-178 | Decide and prototype the networked projectile model: fire requests, host-authoritative simulation, lag-compensated hit validation against owner-simulated players, client-side visual projectiles and a bandwidth budget for eight players at maximum fire rate; record it in combat.md | PBZ-037 | CMB-06, CMB-20, NET-12 |
| PBZ-038 | Implement crosshair-aligned visible ballistic projectile simulation, no spread or physical recoil | PBZ-178 | CMB-08 |
| PBZ-039 | Implement swept collision and body/head classification against players and geometry | PBZ-038 | CMB-09 |
| PBZ-040 | Implement authoritative per-shot terminal results and bounded firing-order ledger | PBZ-039 | CMB-06, CMB-20 |
| PBZ-041 | Implement five consecutive enemy hits elimination | PBZ-040 | CMB-01 |
| PBZ-042 | Implement three consecutive headshots and body interruption | PBZ-041 | CMB-02, CMB-03 |
| PBZ-043 | Implement miss, target-change and friendly/self interruption policies | PBZ-042 | CMB-04, CMB-05 |
| PBZ-044 | Implement unique life-bound death resolution and duplicate-impact rejection | PBZ-043 | CMB-07 |
| PBZ-045 | Apply constant directional knockback based on incoming trajectory | PBZ-044 | CMB-10, CMB-11 |
| PBZ-046 | Apply scalable outgoing force and diminishing resistance from configuration | PBZ-045 | CMB-12 |
| PBZ-047 | Implement friendly knockback only, no direct elimination or reward | PBZ-046 | CMB-13 |
| PBZ-048 | Implement self-hit knockback and no self-credit | PBZ-047 | CMB-14 |
| PBZ-049 | Implement enemy environmental attribution without short fall timeout, cleared after stable-ground recovery | PBZ-048 | CMB-15, CMB-16, CMB-17 |
| PBZ-050 | Implement combat scoring event interface with unique event identifiers | PBZ-049 | CMB-19, SCORE-01 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 7. M04 — Session lifecycle and economy

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-051 | Implement host-owned phase machine with round/cycle identities and timers | PBZ-050 | SES-01, SES-02 |
| PBZ-179 | Implement the per-round arena lifecycle: replace or reset the arena between rounds without leaving the match, peer load barrier with timeout, arena identity in snapshots and WorldSync entity re-registration | PBZ-051 | SES-02, GEN-15, GEN-17, NET-06 |
| PBZ-052 | Implement initial ready-to-battle flow without initial shopping | PBZ-179 | SES-01, EQ-01 |
| PBZ-053 | Implement death and three-second respawn countdown at fixed spawn | PBZ-052 | SES-04 |
| PBZ-054 | Implement full resource refill and life reset on respawn | PBZ-053 | EQ-10, SES-04 |
| PBZ-055 | Implement three-second protection ending on firing and validate protected interactions | PBZ-054 | SES-05, SES-06 |
| PBZ-056 | Implement per-player and team scoring ledgers | PBZ-055 | SCORE-01, SES-02 |
| PBZ-057 | Implement achievement and consecutive-hit feedback event stream | PBZ-056 | SCORE-01, UI-05 |
| PBZ-058 | Implement aura progression, cosmetic-only contract and shutdown bounty | PBZ-057 | SCORE-02, SCORE-03, SCORE-04 |
| PBZ-059 | Implement round score freeze and deterministic round/cycle ties | PBZ-058 | SES-03, CMB-19 |
| PBZ-060 | Implement minimum participation, fighter and winner rewards | PBZ-059 | ECO-01, ECO-02 |
| PBZ-061 | Implement individual wallet and atomic loot/reward accounting | PBZ-060 | ECO-07 |
| PBZ-062 | Implement optional shared team income and deterministic remainder allocation | PBZ-061 | ECO-03, ECO-04, ECO-05 |
| PBZ-063 | Implement capped upgrade catalogue and prerequisite validation | PBZ-062 | ECO-10, EQ-11 |
| PBZ-064 | Implement unlimited purchase levels and progressive pricing with safe arithmetic | PBZ-063 | ECO-09, MOV-12 |
| PBZ-065 | Apply purchased movement and equipment effects without resetting unrelated state | PBZ-064 | EQ-10, ECO-09 |
| PBZ-066 | Implement atomic purchase requests and reject selling/refunds | PBZ-065 | ECO-07, ECO-10 |
| PBZ-067 | Implement 90-second shop phase, ready-up and timeout | PBZ-066 | ECO-08 |
| PBZ-068 | Implement ten-round cycle scoreboard and most-wins determination | PBZ-067 | SES-07 |
| PBZ-069 | Implement host continuation choice and another ten rounds retaining build/wallet | PBZ-068 | SES-08 |
| PBZ-070 | Implement endless phase with economy frozen and no timer | PBZ-069 | SES-09, ECO-12 |
| PBZ-072 | Implement clean return to lobby/new session resets and cleanup | PBZ-070 | SES-11, ECO-12 |
| PBZ-073 | Implement host-validated team switching via scoreboard with accounting policy (lift the inherited lobby-only team rule for matches) | PBZ-072 | NET-08, NET-09, ECO-06 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 8. M05 — Procedural generation foundation

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-074 | Define canonical versioned generation descriptor, seed encoding and signatures | PBZ-073 | GEN-01, GEN-03 |
| PBZ-075 | Implement deterministic independent random streams and stable iteration order | PBZ-074 | GEN-01 |
| PBZ-076 | Implement generation stages and bounded retry/failure reporting | PBZ-075 | GEN-04 |
| PBZ-077 | Implement player-count-weighted size sampling and original biome selection | PBZ-076 | GEN-02, GEN-06 |
| PBZ-078 | Build modular terrain construction with consistent mesh and collision | PBZ-077 | GEN-06 |
| PBZ-079 | Implement open, irregular and donut arena topology | PBZ-078 | GEN-06 |
| PBZ-080 | Implement floating islands, gaps and bridges topology | PBZ-079 | GEN-06, GEN-11 |
| PBZ-081 | Implement smooth and rough mountains and vertical traversal topology | PBZ-080 | GEN-06, GEN-11 |
| PBZ-082 | Implement modular temple/city structures, cover and floor holes | PBZ-081 | GEN-06 |
| PBZ-083 | Implement sunny Earth-like, snow, rocky, alien and cloud visual profiles on a shared cel-shaded material, outline and sky/lighting foundation | PBZ-082 | GEN-06 |
| PBZ-084 | Implement deterministic terrain hazard/void boundary placement | PBZ-083 | GEN-05, CMB-16 |
| PBZ-085 | Implement fixed spawn slot placement, basic-movement access and refill stations | PBZ-084 | GEN-05, EQ-07 |
| PBZ-086 | Implement reachability validation and optional advanced parkour route tagging | PBZ-085 | GEN-05, GEN-11 |
| PBZ-087 | Implement candidate rejection, bounded fallback and useful diagnostics | PBZ-086 | GEN-04 |
| PBZ-088 | Implement arena instantiation and teardown using descriptor | PBZ-087 | GEN-15 |
| PBZ-089 | Implement host-selected descriptor replication and signature mismatch handling | PBZ-088 | GEN-01, GEN-14, GEN-17 |
| PBZ-090 | Implement persistent local seed library schema, version compatibility and migration | PBZ-089 | GEN-03 |
| PBZ-091 | Implement copy/import/save/rename/favorite/delete seed operations | PBZ-090 | GEN-03 |
| PBZ-092 | Implement random/custom/mixed rotations and compatible roster handling | PBZ-091 | GEN-03, GEN-15 |
| PBZ-071 | Implement host seed regeneration in endless while retaining builds (moved after PBZ-092: needs the generator, descriptor replication and rotations) | PBZ-092 | SES-10 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 9. M06 — Hazards, portals and objectives

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-093 | Implement variable gravity for players and projectiles including extreme profiles | PBZ-071 | GEN-07, MOV-10 |
| PBZ-094 | Implement ice friction and water movement zones | PBZ-093 | GEN-08, MOV-10 |
| PBZ-095 | Implement wind and fan force volumes | PBZ-094 | GEN-08, MOV-10 |
| PBZ-096 | Implement directional launch pads | PBZ-095 | GEN-08, MOV-10 |
| PBZ-097 | Implement moving platforms with rider motion and synchronized phase | PBZ-096 | GEN-09 |
| PBZ-098 | Implement breaking/collapsing platforms with deterministic triggers and recoverable state | PBZ-097 | GEN-09 |
| PBZ-099 | Implement lethal hazard resolution and enemy attribution integration | PBZ-098 | CMB-15, GEN-08 |
| PBZ-100 | Implement portal pairing/topology and transform mathematics | PBZ-099 | GEN-10 |
| PBZ-101 | Implement player portal traversal preserving transformed momentum | PBZ-100 | GEN-10 |
| PBZ-102 | Implement projectile portal traversal, self-hit and bounded recursion | PBZ-101 | GEN-10, CMB-14 |
| PBZ-103 | Implement visible portal surfaces with bounded rendering cost | PBZ-102 | GEN-10, PERF-02 |
| PBZ-104 | Integrate portal-heavy procedural layouts and validate usable spawn paths | PBZ-103 | GEN-05, GEN-10 |
| PBZ-105 | Implement no-objective, single and multiple objective generation | PBZ-104 | GEN-12, OBJ-01 |
| PBZ-106 | Implement occupancy and contest rules for teams and FFA | PBZ-105 | OBJ-02, OBJ-03 |
| PBZ-107 | Implement moving/sequential objective activation and timing | PBZ-106 | OBJ-04 |
| PBZ-108 | Implement enemy objective removal attribution and anti-duplicate boundaries | PBZ-107 | CMB-18 |
| PBZ-109 | Implement obvious/hidden/parkour loot generation and automatic pickup | PBZ-108 | GEN-11, ECO-02 |
| PBZ-110 | Integrate once-per-round loot collection (no loot respawn) and once-only rewards | PBZ-109 | ECO-07, GEN-11 |
| PBZ-111 | Integrate full arena generation, hazards, objectives and combat lifecycle | PBZ-110 | GEN-14, GEN-15 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 10. M07 — Multiplayer recovery and integration

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-112 | Verify and complete recovery registration of equipment, pending shots, life and movement state | PBZ-111 | NET-03, NET-06 |
| PBZ-113 | Verify and complete recovery registration of wallets, purchases, team state and scoring ledgers | PBZ-112 | NET-03, ECO-11 |
| PBZ-114 | Verify and complete recovery registration of descriptors, dynamic platforms, portals, loot and objectives | PBZ-113 | GEN-14, NET-06 |
| PBZ-115 | Verify and complete recovery registration of phase timers, shop ready state and round/cycle results | PBZ-114 | NET-06, NET-07 |
| PBZ-116 | Implement reservation expiry, disconnect body policy and kick exclusions | PBZ-115 | NET-04 |
| PBZ-117 | Restore new authority exactly once and reject stale host events | PBZ-116 | NET-05, NET-06, NET-07 |
| PBZ-118 | Audit and complete validation of client action identity, ranges, rates, phase and ownership | PBZ-117 | NET-11 |
| PBZ-119 | Verify packet budgets, ordering, latency and bounded queues with local fixtures | PBZ-118 | NET-12, CMB-20 |
| PBZ-120 | Verify recovery during settlement and prevent duplicate money, deaths or loot | PBZ-119 | ECO-11, CMB-19 |
| PBZ-121 | Verify team switches with pending projectiles, objective occupancy and fixed spawn policy | PBZ-120 | NET-09 |
| PBZ-122 | Verify cancellation, failure, timeout and cleanup across menu transitions | PBZ-121 | NET-14, SES-11 |
| PBZ-123 | Verify inherited chat, moderation, lobby code masking and controller administration | PBZ-122 | NET-13 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 11. M08 — Presentation, art and interface

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-124 | Create the in-game logo from the owner's supplied logo, the application icon and the anime-inspired shared UI theme and display typography | PBZ-123 | UI-01 |
| PBZ-125 | Build animated main-menu background and original visual identity | PBZ-124 | UI-01, UI-10 |
| PBZ-126 | Reskin main menu, host/join and lobby using inherited UI components | PBZ-125 | UI-01, UI-03 |
| PBZ-127 | Reskin settings and pause menus; hide unsupported settings; menus never pause the live match | PBZ-126 | UI-01, UI-12, SES-12 |
| PBZ-128 | Build scoreboard, team-change controls and administration integration | PBZ-127 | UI-01, NET-08 |
| PBZ-129 | Build categorized practical shop UI with component compatibility and purchase feedback | PBZ-128 | UI-01, ECO-08 |
| PBZ-130 | Build arcade HUD for score, timer, ammo, gas, jumps, dodge cooldown, money and objectives | PBZ-129 | UI-04 |
| PBZ-131 | Build hitmarkers, streak counters and combat announcements | PBZ-130 | UI-05 |
| PBZ-132 | Build all aura tiers with world and subtle first-person effects | PBZ-131 | UI-07 |
| PBZ-133 | Build the stickman character models (character sheet), mask and visibly distinct marker, hopper, tank and barrel tier models with team-colored presentation | PBZ-132 | UI-06 |
| PBZ-134 | Animate movement, jump, dodge, crouch/slide, firing, knockback and elimination in world and first-person views, with movement effects and visible equipment changes | PBZ-133 | UI-06, UI-08 |
| PBZ-135 | Animate one-handed reload (pouring paintballs from a pod into the hopper) with intentional view obstruction and continued firing | PBZ-134 | UI-08, EQ-04 |
| PBZ-136 | Implement CO2 cloud, compressed-air presentation and refill feedback | PBZ-135 | UI-08, EQ-08 |
| PBZ-137 | Implement visible projectile trails and optimized paint decals with fade/cleanup | PBZ-136 | GEN-16, PERF-03 |
| PBZ-180 | Build the environment art pass: stylized biome prop and set-dressing kits and finished visuals for hazards, launch pads, moving and collapsing platforms, portal frames, refill stations, loot containers and objective zones | PBZ-137 | GEN-06, GEN-08, PERF-03 |
| PBZ-138 | Implement the arena loading screen with per-player status, the 20-second 360-degree cinematic, map characteristics and seed controls | PBZ-180 | GEN-13, GEN-17 |
| PBZ-139 | Implement blinking spawn countdown and protection cues | PBZ-138 | SES-04, SES-05 |
| PBZ-140 | Build round results and ten-round final results with host choices and a lightweight final awards section from collected statistics | PBZ-139 | UI-11, SES-07 |
| PBZ-141 | Build seed library and endless arena configuration interfaces | PBZ-140 | UI-11, GEN-03 |
| PBZ-142 | Integrate controller navigation, contextual input labels and UI scaling | PBZ-141 | UI-02, UI-03, MOV-14 |
| PBZ-143 | Implement player outlines/glow and nameplate readability without wallhack presentation | PBZ-142 | UI-06 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 12. M09 — Audio and effects

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-144 | Create original replaceable menu/lobby music and combat tracks | PBZ-143 | UI-09 |
| PBZ-145 | Create original cinematic, shopping, victory and endless phase music | PBZ-144 | UI-09 |
| PBZ-146 | Create marker fire, reload, empty resource and refill sounds | PBZ-145 | UI-09, UI-08 |
| PBZ-147 | Create movement, landing, slide, dodge, portal and environmental hazard/traversal sounds | PBZ-146 | UI-09 |
| PBZ-148 | Create visual and audio effects for hits, headshots, deaths, ring-outs, objective removals and loot collection | PBZ-147 | UI-05, UI-09 |
| PBZ-149 | Create energetic original announcer lines, aura transformation audio and interface, purchase and countdown sounds | PBZ-148 | UI-05, UI-07, UI-09 |
| PBZ-150 | Integrate audio event routing, volume settings and high-rate voice limits (sound effects, not VOIP) | PBZ-149 | UI-09, UI-12 |
| PBZ-151 | Verify phase audio transitions and avoid duplicate events across recovery | PBZ-150 | UI-10, NET-06 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 13. M10 — Developer tools and performance

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-152 | Adapt F3 diagnostics for generation seed, authority and performance without secrets | PBZ-151 | DEV-01 |
| PBZ-153 | Implement authorized F4 inspection and F5 developer menu, consolidating the inherited F7/F8/F9 development keys | PBZ-152 | DEV-02 |
| PBZ-154 | Add seed generation, map/spawn inspection and connectivity probes | PBZ-153 | DEV-03, GEN-05 |
| PBZ-155 | Add test-only grants, upgrades, aura forcing and phase controls | PBZ-154 | DEV-03 |
| PBZ-156 | Add physics/hitbox/projectile diagnostics and automated target fixtures | PBZ-155 | DEV-03, DEV-04 |
| PBZ-157 | Run representative deterministic seed sweep and investigate failed candidates | PBZ-156 | PERF-07, GEN-01, GEN-04 |
| PBZ-158 | Profile maximum fire-rate load and bounded shot/decal resources | PBZ-157 | PERF-01, EQ-12, GEN-16 |
| PBZ-159 | Profile portal rendering and dense visual effects | PBZ-158 | PERF-02, PERF-03 |
| PBZ-160 | Profile repeated cycles and endless regeneration cleanup | PBZ-159 | PERF-04 |
| PBZ-161 | Verify extreme movement/force/resistance/gravity numerical stability | PBZ-160 | PERF-05, MOV-12 |
| PBZ-162 | Tune provisional balance and procedural weights using evidence, document human checks | PBZ-161 | ECO-01, PERF-07 |
| PBZ-163 | Verify low-spec preset and record physical hardware validation limits | PBZ-162 | PERF-06 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 14. M11 — Final integration and delivery

| Task ID | Deliverable | Prior task (planned order) | Focused acceptance references |
|---|---|---|---|
| PBZ-164 | Audit implemented features against GAME.md, ART_DIRECTION.md and exclusions (no template visuals in player-facing content); resolve missing scope | PBZ-163 | BASE-05 |
| PBZ-165 | Run final proportionate integration/regression across combat, movement and equipment | PBZ-164 | CMB-20, MOV-14, EQ-12 |
| PBZ-166 | Run final session/economy/objective and procedural integration coverage | PBZ-165 | SES-07, SES-08, SES-09, GEN-15, GEN-17, ECO-11 |
| PBZ-167 | Run final multiplayer recovery/security coverage with feasible clients | PBZ-166 | NET-05, NET-06, NET-07, NET-10, NET-11, NET-12 |
| PBZ-168 | Run final UI/audio/settings and resource stability checks | PBZ-167 | UI-01, UI-12, PERF-04 |
| PBZ-169 | Resolve regression defects and retest affected functionality; record remaining blockers | PBZ-168 | BASE-04 |
| PBZ-170 | Finalize actual feature documentation and concise human playtest checklist | PBZ-169 | NET-16, REL-05 |
| PBZ-171 | Export standalone internal Windows build using verified pipeline | PBZ-170 | REL-01 |
| PBZ-172 | Smoke-test exact exported executable and record EOS availability | PBZ-171 | REL-02, NET-16 |
| PBZ-173 | Package complete ZIP, checksum, dependencies and secret inventory | PBZ-172 | REL-03 |
| PBZ-174 | Finalize status, commit and push authorized branch; verify release access and publish or withhold | PBZ-173 | REL-04 |
| PBZ-175 | Deliver exact build/release evidence and acceptance report; stop before PR pending human approval | PBZ-174 | REL-04, REL-05 |

Milestone checkpoint: record completed tasks, focused evidence and any unresolved dependencies; perform only necessary cross-system checks and continue automatically.


## 15. Coverage and final gate

The inventory references all 144 acceptance IDs defined in TESTING.md (GEN-17 added by the owner on 2026-12-07). The referenced acceptance descriptions are authoritative; final regression selects meaningful combined tests rather than duplicating every check.

SES-12 is now referenced by PBZ-127; every TESTING.md case is referenced by at least one task.

Reconciled during PBZ-00 initialization: actual MFT v1.1.0 architecture and networking APIs (`docs/features/architecture.md`, `networking.md`), project identity, isolation, export identity and this inventory. Owner decisions of 2026-12-07: the inventory changes in §16 approved; run branch `PBZ-01-PG`; private releases with verified access; EOS credentials copied from MFT's local configuration (CLAUDE.md §4.4); GEN-17 added; GAME.md, PROCEDURAL_GENERATION.md, BALANCE.md and TESTING.md approved with the owner's design decisions (GAME.md §17, `docs/run/PREPARATION.md` §8). Owner's final artistic direction (2026-12-07): `ART_DIRECTION.md`; the visual reference package is complete (`concept_art/`, committed by PBZ-001). Still required before the run: the separate master authorization. Do not silently resolve owner decisions.

At delivery, report automated versus human evidence, remaining blockers and exact tested commit. Export and package the complete Windows build; publish only under verified access restrictions. No direct main commits, PR before human approval, or merge without explicit authorization. If an external dependency prevents delivery, report it truthfully rather than claiming completion. The human owner performs final real EOS and subjective playtesting.

## 16. Inventory reconciliation (revision 2, PBZ-00)

Approved by the owner on 2026-12-07. Denominator 175 → 176. The owner's design decisions of 2026-12-07 reworded PBZ-049, PBZ-110 and PBZ-140 without adding or removing tasks. The owner's final artistic direction of the same day added PBZ-180 and reworded art scopes as a documented correction (denominator 176 → 177; revision 3). Task IDs keep their original numbers; added tasks take new numbers, so IDs are not in table order.

| Change | Tasks | Rationale |
|---|---|---|
| Retired (done before the run) | PBZ-002, PBZ-004, PBZ-007 | The inherited inventory and reconciled architecture/networking documents, the independent product identity (name, version, app ID, data directory, compatibility identity) and the export identity were delivered and verified by PBZ-00 initialization. Keeping them would either count pre-run work as run progress or repeat it. PBZ-001 re-verifies them at run start |
| Reworded (external tracker mapping removed) | PBZ-003 | No external issue tracker; the run ledger lives in STATUS.md (owner instruction, 2026-12-07) |
| Added | PBZ-176 graybox arena | M02–M04 need a playable static arena long before generated arenas (M05). The inherited `world/test_map` is MFT demonstration content to be isolated by PBZ-010 |
| Added | PBZ-177 lobby match configuration | GAME.md §3 step 2 (host configures capacity 2–8, teams or FFA, rotation, shared income) had no task. MFT fixes team mode in project settings (`teams/enabled`) and allows capacity 1 |
| Added | PBZ-178 projectile network model | Highest technical risk: hit registration against owner-simulated movement, latency fairness and the 1170-byte EOS packet limit at high fire rates. Decide before PBZ-038–040 build on it |
| Added | PBZ-179 per-round arena lifecycle | MFT loads one map scene per match (`game/match_scene`); Painting Ball Z needs a different arena every round with a load barrier and entity re-registration. Needed before the ten-round cycle (PBZ-068) |
| Moved | PBZ-071 after PBZ-092 | Endless seed regeneration needs the generator, descriptor replication and rotations from M05 |
| Reworded scope | PBZ-009, PBZ-010, PBZ-030, PBZ-033 | Name the inherited input actions to retire (push_to_talk, sprint, toggle_view, throw, drop, flashlight) and the new bindings (fire, reload; dodge is PBZ-015). Inherited sprint uses Shift and throw uses the left mouse button, which Painting Ball Z needs for dodge and fire |
| Reworded scope | PBZ-012, PBZ-112–115, PBZ-118 | CLAUDE.md §4.2 requires each system to be networked and recoverable from its initial design; M07 verifies and completes rather than adding registration late |
| Reworded scope | PBZ-026 | The inherited host movement plausibility check (speed tolerance and excess budget) would reject dodges, knockback, pads, portals and purchased speed unless extended |
| Reworded scope | PBZ-073 | Inherited team changes are lobby-only |
| Reworded scope | PBZ-153 | Consolidate the inherited F7/F8/F9 development keys into F5 instead of adding more function keys |
| Coverage | PBZ-127 | SES-12 was unreferenced |
| Coverage (owner, 2026-12-07) | PBZ-089, PBZ-179, PBZ-166 | New acceptance case GEN-17: slow, failed or timed-out arena generation/loading on a client |
| Reworded scope (owner design decisions, 2026-12-07) | PBZ-049 | Fall attribution also clears after stable-ground recovery (BALANCE.md §7.1) |
| Reworded scope (owner design decisions, 2026-12-07) | PBZ-110 | All loot is one-time per round; no loot respawn policy to integrate |
| Added (owner art direction, 2026-12-07) | PBZ-180 environment art pass, M08 after PBZ-137 | Finished-looking generated arenas were not covered: PBZ-083 (M05) precedes the hazards, traversal elements, loot and objectives of M06, and no M08 task gave them or the biomes finished art. PBZ-138 now follows PBZ-180 so the cinematic shows the finished arenas |
| Reworded scope (owner art direction, 2026-12-07) | PBZ-001, PBZ-083, PBZ-124, PBZ-133, PBZ-134, PBZ-135, PBZ-138, PBZ-141, PBZ-147, PBZ-148, PBZ-149, PBZ-164 | Name the work the art direction requires inside existing tasks instead of adding tasks: reference package commit, cel-shaded foundation, logo/icon/typography, equipment tier models, full animation set, pod reload, loading screen (GEN-17), endless configuration, environment sounds, visual effects, interface sounds, final art audit |
| Reworded scope (owner design decisions, 2026-12-07) | PBZ-140 | Lightweight final awards section on the final scoreboard, from statistics already collected; integrated into the existing results task rather than a new task (UI-11) |

## Acceptance reference index

The following short labels assist navigation; consult the complete case and expected result in TESTING.md.

| Test ID | Scenario |
|---|---|
| BASE-01 | Provenance |
| BASE-02 | Inherited inventory |
| BASE-03 | Product isolation |
| BASE-04 | Baseline smoke |
| BASE-05 | Exclusions |
| CMB-01 | Four consecutive body hits then fifth on same enemy |
| CMB-02 | Three consecutive headshots |
| CMB-03 | Head, head, body, head, body |
| CMB-04 | Four hits, miss, hit |
| CMB-05 | Switch target; friendly or self impact |
| CMB-06 | Earlier long-distance shot resolves after later close shot |
| CMB-07 | Simultaneous shots at a dying target; repeated impact packet |
| CMB-08 | Fire along crosshair at near and distant surfaces |
| CMB-09 | Fast projectiles against thin limbs, large mask/head and walls |
| CMB-10 | Same hit repeated with unchanged upgrades |
| CMB-11 | Shoot sideways, upward, downward |
| CMB-12 | Increase outgoing force and defender resistance |
| CMB-13 | Friendly hits and teammate boosting |
| CMB-14 | Portal self-hit |
| CMB-15 | Enemy hit followed by prolonged fall or lethal hazard |
| CMB-16 | Unassisted fall, friendly-only fall, landing from height |
| CMB-17 | Victim recovers, changes life or teams |
| CMB-18 | Knock enemy out of active scoring zone |
| CMB-19 | Multiple attackers and simultaneous objective/death events |
| CMB-20 | Sustained automatic fire and delayed/reordered traffic |
| MOV-01 | WASD/analog movement, diagonal input, look |
| MOV-02 | Shift with each of eight directions; controller equivalent |
| MOV-03 | One, two and three dodge charges |
| MOV-04 | Land while dodge is on cooldown |
| MOV-05 | Single/double/triple jump, attempt fourth |
| MOV-06 | Steer, jump and dodge while airborne or knocked back |
| MOV-07 | Crouch downhill; remain crouched across level surface |
| MOV-08 | Slide, jump, air dodge, land while crouching; release crouch |
| MOV-09 | Bunny hop along valid terrain |
| MOV-10 | Ice, water, wind, fans, pads, variable gravity |
| MOV-11 | Players block bridge, stand on each other, boost teammate |
| MOV-12 | Extremely high purchased speed/force/resistance |
| MOV-13 | Invalid/out-of-bounds states |
| MOV-14 | Input rebinding and active-device switch during play |
| EQ-01 | Fresh session, first arena |
| EQ-02 | Hold fire across all configured marker/hopper combinations |
| EQ-03 | Hopper capacities 50/100/200; reload |
| EQ-04 | Fire during reload, move/jump/dodge/slide |
| EQ-05 | Empty hopper during reload; repeat reload input |
| EQ-06 | Gas capacities 50/100/200, hold trigger until empty |
| EQ-07 | Enter fixed spawn refill zone, repeat enter/exit |
| EQ-08 | Switch CO2 to compressed air through shop |
| EQ-09 | All barrel tiers at equal aim and gravity |
| EQ-10 | Death, new round, continuation, reconnect |
| EQ-11 | Invalid purchases, repeated requests, incompatible tier |
| EQ-12 | Maximum fire rate, portal-heavy map and many clients |
| SCORE-01 | Body/head hits, chains, kills, ring-outs, removals |
| SCORE-02 | Cross every aura threshold |
| SCORE-03 | Miss, receive hit, leave objective |
| SCORE-04 | Death or round end |
| OBJ-01 | No objective generated |
| OBJ-02 | One player, multiple teammates, one enemy, empty zone |
| OBJ-03 | FFA contest and simultaneous zones |
| OBJ-04 | Relocating/sequential objective |
| ECO-01 | Finish first round with no earnings beyond participation |
| ECO-02 | Fighter reward, obvious/hidden/parkour loot |
| ECO-03 | Two players collect 800 and 200 with shared income |
| ECO-04 | Three teammates share 100; repeated rewards |
| ECO-05 | Shared income off; direct participation/winner rewards |
| ECO-06 | Team change, disconnect/reservation expiry during earnings |
| ECO-07 | Simultaneous pickup or repeated purchase/reward message |
| ECO-08 | Shop only after round; 90-second expiry or all ready |
| ECO-09 | Buy unlimited speed/knockback/resistance repeatedly |
| ECO-10 | Buy capped equipment/abilities and attempt excess or sell |
| ECO-11 | Migration during loot/purchase/round settlement |
| ECO-12 | Endless or fresh session |
| GEN-01 | Same descriptor in independent processes |
| GEN-02 | Different seeds, 2–8 player configurations |
| GEN-03 | Save, copy, rename, favorite, delete, import and reuse |
| GEN-04 | Invalid candidate, forced exhaustion |
| GEN-05 | All spawn slots in accepted arenas |
| GEN-06 | Representative topology/biome fixtures |
| GEN-07 | Extreme low/high gravity |
| GEN-08 | Ice, water, wind, launch pads, fans |
| GEN-09 | Moving, breaking, collapsing platforms |
| GEN-10 | Portal pairs and dense connected networks |
| GEN-11 | Optional parkour and loot |
| GEN-12 | Zero/multiple/moving objectives |
| GEN-13 | 360-degree map cinematic |
| GEN-14 | Reconnect/migration mid-map |
| GEN-15 | Repeated rounds/custom rotations/endless regenerate |
| GEN-16 | Paint impacts under load |
| GEN-17 | Slow, failed or timed-out arena generation, loading or validation on a client |
| SES-01 | Ready all players in lobby |
| SES-02 | Run a complete timed round |
| SES-03 | Tie at round/cycle boundary |
| SES-04 | Die by direct elimination or environmental hazard |
| SES-05 | Respawn, wait three seconds or fire early |
| SES-06 | Attacks during protection, reconnect during countdown |
| SES-07 | Complete ten maps with mixed scores/wins |
| SES-08 | Host selects another ten maps |
| SES-09 | Host selects endless arena |
| SES-10 | Change seed in endless arena |
| SES-11 | Return to lobby, restart or abandon |
| SES-12 | UI/menu opened during active round |
| NET-01 | Public/private lobby and code join |
| NET-02 | Attempt new join after session starts |
| NET-03 | Disconnect/reconnect within reserved three-minute window |
| NET-04 | Reservation expires or player is kicked |
| NET-05 | Deliberate host transfer and unexpected host loss |
| NET-06 | Migration during cinematic, active combat, death/respawn, shop |
| NET-07 | Migration at round settlement, results, continuation/endless |
| NET-08 | Team switch via Tab, including active round |
| NET-09 | Team switching with queued projectile or contested objective |
| NET-10 | Simultaneous eight-player movement/combat/loot |
| NET-11 | Malformed, replayed, excessive or unauthorized messages |
| NET-12 | Latency, jitter, packet loss and reordering |
| NET-13 | Text chat, moderation and controller administration |
| NET-14 | Network failure/cancel/retry and return to menu |
| NET-15 | EOS isolation and incompatible versions |
| NET-16 | Real two-PC EOS session on same exported build |
| UI-01 | Main menu, lobby, settings, pause, shop, scoreboards |
| UI-02 | Display modes and resolutions |
| UI-03 | Keyboard/mouse and controller navigation |
| UI-04 | Busy arcade HUD at different resolutions |
| UI-05 | Body/head/kill/ring-out/removal feedback at high rate |
| UI-06 | Team colors, nameplates and outline |
| UI-07 | Aura stages in first person and world view |
| UI-08 | Reload and CO2 effects |
| UI-09 | Audio library and phase music |
| UI-10 | Menu transitions and repeated session phases |
| UI-11 | Seed, results and final awards interfaces |
| UI-12 | Settings persistence and graphics quality |
| PERF-01 | Eight active clients, max configured firing rate |
| PERF-02 | Portal-heavy map, multiple visible surfaces |
| PERF-03 | Dense maps, high-rate decals and aura effects |
| PERF-04 | Ten rounds plus continuation and repeated endless regeneration |
| PERF-05 | Extreme speed, force, resistance, gravity and collisions |
| PERF-06 | Low-spec preset and physical laptop |
| PERF-07 | Large seed sweep and worst accepted candidate |
| DEV-01 | F3 diagnostics |
| DEV-02 | F4 inspection and F5 developer menu |
| DEV-03 | Seed generation, grant cash/upgrade, force aura, skip phase, physics probes |
| DEV-04 | Automated targets and clients |
| REL-01 | Standalone Windows export |
| REL-02 | Launch exported executable |
| REL-03 | Package complete build |
| REL-04 | Restricted delivery |
| REL-05 | Clean-machine and physical device testing |
