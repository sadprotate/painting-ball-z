# Painting Ball Z — Game Design Specification

**Studio:** Sad Dev  
**Document status:** Revision 3, approved by the owner on 2026-12-07: the owner's design decisions (§17) and final artistic direction (§13, `ART_DIRECTION.md`); foundation facts reconciled during PBZ-00 initialization  
**Platform:** Windows PC  
**Audience:** Private multiplayer sessions with friends  
**Technical foundation:** MFT (Multiplayer First-person Template) v1.1.0, released: tag `v1.1.0`, commit `52fa40c`, network protocol 5 (verified)  
**Players:** 2–8 human players  
**Perspective:** First-person arena FPS

## 1. Authority, scope and design intent

This document defines the intended game, not the current implementation. It is the creative authority for Painting Ball Z. CLAUDE.md defines engineering and execution rules; ART_DIRECTION.md details the intended artistic presentation under this document; the roadmap defines implementation order; feature documentation describes actual implemented behavior. Do not silently replace confirmed mechanics with conventional shooter defaults. Later owner decisions in this document supersede earlier brainstorming. Numerical values marked provisional are starting points, not immutable design requirements. Resolve routine implementation choices independently and record them; escalate genuine contradictions or blocking design decisions under CLAUDE.md. Do not add unapproved major gameplay systems.

Painting Ball Z is a fast, colorful, absurd, competitive paintball arena game inspired by the movement of Unreal Tournament and Quake and the exaggerated energy of shonen anime. Players shoot visible paintballs to displace opponents, disrupt objectives and eliminate them through consecutive accuracy or environmental hazards. Procedural arenas vary radically in geometry, gravity, objectives and traversal opportunities. Players develop their own builds across ten short rounds, using money earned through combat, placement and exploration. Friends should be able to laugh at spectacular failures, impossible-looking saves and exaggerated power auras.

This is also an experiment in autonomous game development. Once the new project and documents are approved, Opus receives one authorization for the complete roadmap, not separate human-approved batches. It performs focused verification per task, maintains persistent progress (including percentage complete), commits and documents work, resumes from records after interruption or context compaction, and completes final regression and a playable Windows build before human acceptance. Engineering details belong in CLAUDE.md and the roadmap. The intended game remains the same regardless of execution strategy.

### Design pillars

- **Skill:** projectile leading, consecutive accuracy, directional dodges, jumps, slide momentum and aerial control.
- **Chaos:** knockback, unpredictable geometry, variable gravity, portals and environmental eliminations.
- **Progression:** permanent-for-session equipment and character choices, with distinct builds emerging organically rather than predefined classes.
- **Replayability:** reproducible procedural seeds; no requirement to hand-author a catalogue of playable maps.
- **Personality:** energetic original anime presentation, colorful stickmen, dramatic announcements and visible power auras that do not improve combat stats.
- **Friends first:** private recreational competition, not esports balance or a commercial release. Absurd or asymmetrical arenas are acceptable; broken spawns and broken network state are not.

## 2. Foundation and exclusions

Painting Ball Z was created on 2026-12-07 as an independent repository from the owner-approved stable MFT v1.1.0 release (tag `v1.1.0`, commit `52fa40c`). MFT v1.1.0 includes team support, parties, team colors and nameplates; the inherited capabilities are documented in `docs/features/` and must be read there rather than assumed. Preserve MFT's architecture and extension points rather than building redundant systems. Never modify MFT or O.N.L.Y. as part of Painting Ball Z development.

Reuse the existing Godot, networking, EOS, lobby, settings, controls, controller support, text chat, administration, recovery, diagnostics and export infrastructure. Preserve keyboard/mouse and controller support throughout menus and gameplay; contextual prompts show active-device bindings and respect rebinding. Inherited resolution, display, graphics, audio, sensitivity and accessibility functionality remains functional. Adapt the shared UI theme rather than duplicating settings implementations. Give the new project its own identity, local data folder and compatible network isolation: app ID `PBZ`, data folder `Sad Dev/PBZ`, executable `PBZ.exe` (implemented and verified by PBZ-00). By owner decision the inherited MFT EOS configuration is kept temporarily, with application-level isolation (CLAUDE.md §4.4, `docs/features/networking.md`). Never change external EOS configuration without authorization.

Remove or disable game-facing third-person gameplay, sprinting, stamina, voice chat in lobby and match, late joining and template demonstration content. Retain reusable infrastructure where appropriate rather than deleting unrelated validated code. No bots, single-player campaign, commercial distribution, Steam integration, persistent account progression, real-money purchases, conventional health pool, destructible scenery, randomized weapon spread, fall damage, weather system, special world-wide gameplay modifiers or mid-round environmental events. A private game may still use public/private lobby capabilities inherited from MFT if configured by the owner; private distribution is the intent.

## 3. Session lifecycle

1. Launch to animated main menu: Host Game, Join Game, Settings, Exit.
2. Host configures lobby, capacity (2–8), teams or free-for-all, map rotation (random or custom seeds), optional shared team income. Players join, select teams where applicable, chat and ready up using inherited controls.
3. Start directly into first arena preparation and cinematic. **No initial shop and no initial upgrades.** Everyone starts with the same basic equipment and movement. First spendable reward is available after round one; no pre-round-one purchasing.
4. Generate and validate the selected arena. All peers load the same arena and synchronize readiness before the cinematic and countdown.
5. Show a 20-second 360-degree cinematic orbit of the generated map, characteristics and seed. Follow with a short synchronized countdown (proposed 3 seconds); no movement or shooting until start.
6. Run a 180-second round. Combat scoring always applies; optional objectives and loot depend on generation. Death leads to respawn, not elimination from the round.
7. Freeze round scoring at the authoritative end, display results and award income exactly once. Highest score wins the map (individual in FFA, team in team play).
8. Between rounds, shop for up to 90 seconds. Ready-up from every eligible connected participant may advance early. At timeout proceed with whatever purchases were completed. No buying during live rounds.
9. Repeat through ten maps. At the end, show the cycle scoreboard. Most maps won determines the cycle winner; cumulative points are the proposed tiebreaker. If still tied, see open decisions.
10. Host selects Return to Lobby, Endless Arena, or Continue Another Ten Maps. No vote required.

### 3.1 Continuation and reset

| Option | Build and money | Competition |
|---|---|---|
| Return to lobby / start fresh | Reset for a new session | New ten-map cycle from equal starting conditions |
| Endless arena | Retain build and unspent money; freeze economy | No timer, no earning, no spending, no alteration to completed competitive results |
| Another ten maps | Retain all purchased upgrades and unspent money | Continue normal rewards, purchases and three-minute rounds for another cycle |

Repeated continuation is allowed without a predetermined number of cycles. Display individual cycle results and, preferably, extended-session totals separately. Preserve previous finalized results. Allow an ordinary shopping opportunity after the tenth round if continuing, so its reward is usable in the next round; no shopping or spending in endless mode. The host can select a random seed or a saved/entered seed for endless mode; provide regeneration without discarding builds as a proposed convenience. Endless play is a sandbox for testing completed builds and laughing with friends. Return to lobby when finished. No progression outside the active session.

## 4. Combat and scoring primitives

### 4.1 Projectile accuracy and simulation

Paintballs are visible simulated projectiles with travel time and gravity. They launch along the crosshair aiming direction with no random spread; players lead targets and compensate for arcs at range. Camera-to-muzzle handling must preserve intuitive aim without permitting shots through intervening geometry. Use collision detection suitable for fast projectiles and high firing rates. Each shot has a stable shooter identity and resolves at most once for hit/streak accounting. Paintballs and their splats use the shooter's team color (FFA: player color) (owner decision, 2026-12-07). No physical weapon recoil; optional visual firing feedback must not alter projectile accuracy or player movement.

### 4.2 Consecutive-hit elimination

There is no traditional health bar or accumulated damage pool. An attacker eliminates an enemy with five consecutive successful hits on that target, or three consecutive headshots on that target. A headshot counts toward both counters. A body hit continues the general hit counter but resets the consecutive headshot counter. A missed shot completely resets consecutive accuracy counters. E.g., head/head/body/head gives 4 total consecutive hits and 1 current consecutive headshot (best consecutive headshot chain was 2); head/head/body/head/body gives a normal elimination. Head/head/head gives a headshot elimination. A headshot gives bonus points but does not inherently increase knockback or count as two hits.

Owner decision (2026-12-07): hitting another target interrupts the prior target's chain; a friendly hit or self-hit is not a successful enemy hit and interrupts accuracy. Resolve shots in firing order per attacker (including delayed projectile outcomes) so differing travel times do not produce artificial streaks; time out or resolve expired projectiles as misses. On elimination, invalidate the chain against that life, preventing simultaneous projectiles from awarding multiple kills. Do not reset another attacker's aura merely because a shot misses. Clear invalid chains on death, round reset and target life changes. Exact network ordering and pending-shot limits belong in technical documentation.

### 4.3 Knockback

Every valid player impact applies physical knockback in the actual incoming projectile direction, including upward or downward components. Consecutive hits do not amplify base knockback. Outgoing knockback increases through purchased upgrades; incoming knockback decreases through resistance upgrades. Resistance uses progressive reduction, never absolute immunity. A sufficiently strong attacker can counter a tanky defender. No automatic aura-based power bonus. Use centralized configurable force values and stable host-validated physics. Preserve player agency and aerial recovery while knocked back; do not artificially stop all movement.

Friendly fire is enabled for physical knockback only: teammates cannot directly eliminate each other through consecutive hits and receive no points, money or aura credit for friendly impacts. Friendly boosting (including upwards) is intentionally allowed. A friendly boost can indirectly cause a fall; handle such a death without awarding the friendly attacker a kill. Portals may cause a player to shoot themselves. Owner decision (2026-12-07): a self-hit applies directional knockback and behaves like friendly fire: no elimination through consecutive hits, no score, no aura progression, and the accuracy chain is interrupted. A player can knock themselves into an environmental hazard or off the arena. Players physically collide with each other, enabling body blocking, bridge defense and cooperative traversal. Collision should not permit permanent spawn obstruction or unstable interpenetration.

### 4.4 Environmental deaths and objective removals

Falling beyond the playable arena or contacting lethal hazards eliminates and respawns the player. No fall damage for landing from any height on valid terrain. Credit an environmental elimination to the last opposing player who hit the victim, even if the fall itself takes ten seconds or more; no fixed short attribution timeout. Clear attribution when the victim respawns. Owner decision (2026-12-07): attribution also clears once the victim has stood continuously on stable, non-hazard ground for the configured recovery time (initially 3 s, BALANCE.md §7.1); a fall never clears it. Never award friendly or self kills. Unassisted environmental deaths award no attacker points. Environmental eliminations must be gameplay deaths, not silently replaced by MFT's technical out-of-bounds teleport safety behavior. Keep technical recovery for invalid/stuck states distinct from deliberate arena falls.

Removing an enemy from an objective through knockback awards removal credit even if the opponent survives. Only genuine enemy displacement from an active zone should count; ordinary departures or objective relocation do not count. Define deterministic attribution and prevent duplicate credits for one exit; avoid excessive farming through repeatedly touching the boundary. These implementation details should not suppress legitimate removals.

### 4.5 Scoring and achievements

Combat points and spendable money are separate. Points determine map winners; money funds upgrades. Award points for successful hits, headshots, consecutive-hit achievements, kills, ring-outs, objective removals, shutdowns and scoring-zone occupancy where present. Numerical weights are provisional and must be calibrated across combat-only and objective-heavy maps. Avoid double-counting a single death while allowing explicitly defined bonus events. Host owns scores, event credit and round results. Record kill, headshot, removal, ring-out and streak statistics for scoreboards.

Potential announcements include Double Hit, Triple Hit, Headshot, consecutive headshots, Removal, successive removals, Ring Out, Kill, Double Kill, Triple Kill, Revenge and Shutdown. Additional achievements (e.g. aerial or long shots) are optional and must not create new combat rules. Multi-kill timing and event weights are provisional. Streak and scoring feedback should be readable even under sustained automatic fire.

## 5. Power aura and bounty

The overall power streak is independent of the consecutive-accuracy chain. Earn streak progress through combat achievements and objective disruption; balance thresholds centrally. Progress persists for the player's current life even after misses, receiving hits or being removed from objectives. Reset on death or round end only. No movement, resistance, firing, jump, knockback or other gameplay-stat bonus from the aura. Higher aura levels make the player visually conspicuous and worth more shutdown points when eliminated by an opponent.

Confirmed progression order (the Unstoppable intermediate label was approved by the owner on 2026-12-07):

| Order | Announcement | Visual direction (provisional) |
|---|---|---|
| 0 | Normal | No aura |
| 1 | Impressive! | Subtle glow |
| 2 | Fantastic! | Energy particles |
| 3 | Majestic! | Stronger energy flames |
| 4 | Unstoppable! | Intense pulsing energy |
| 5 | Super Strong Man! | Dramatic power-up |
| 6 | Super Strong Man 3! | Large aura, lightning |
| 7 | Super God Man! | Maximum aura and spectacular effects |

**Do not include Super Strong Man 2.** Super God Man is the highest tier. Exact thresholds, colors and bounty awards are balancing/artistic choices. Preserve team-color readability despite the aura. Show the aura around the world character to others and subtle first-person effects to the local player. Do not excessively block first-person vision. Energetic announcements and visual effects should be synchronized with achieved tiers. Ordinary announcements are local; major power-ups (Super Strong Man and above) are announced to everyone (owner decision, 2026-12-07). Each stage is more spectacular than the last (`concept_art/Power-up.png`, ART_DIRECTION.md §10).

## 6. Character movement

Fast responsive arena FPS controls, based on the inherited MFT controller architecture. No sprint, no stamina. Normal movement is already fast. Preserve mouse look, controller look, rebindable inputs and applicable settings.

| Action | Default keyboard/mouse | Controller |
|---|---|---|
| Move | WASD | Left stick |
| Look/aim | Mouse | Right stick |
| Jump | Space | Inherited/adapted binding |
| Dodge | Shift + movement direction | Dedicated rebindable action using current stick direction |
| Crouch/slide | Ctrl | Inherited/adapted binding |
| Fire | Primary mouse button | Trigger |
| Reload hopper | R | Rebindable equivalent |
| Scoreboard/team management | Tab | Equivalent menu binding |
| Chat/settings/pause | Inherited bindings | Inherited/adapted equivalents |

### 6.1 Dodging and jumping

Shift activates a dodge in the current movement direction, including diagonal directions. No double-tap required. Normalize diagonal input so it does not create an unintended speed advantage. Allow ground and aerial dodges. Each activation consumes one charge; successive presses can use remaining charges in different directions. Start with one dodge; purchases unlock double and triple dodge, maximum three. Recover charges through time-based cooldown, shown as a recovery bar. Landing does not itself instantly refill dodge charges. Exact cooldown, sequential versus parallel recharge and no-input behavior were decided by the owner on 2026-12-07: sequential recharge and forward dodge if no direction is held (recharge timing stays a provisional balance value). Use controller analog input consistently.

Start with a single jump; purchases unlock double and triple jumps, maximum three. Touching valid ground restores jump availability. Dodges and jumps are independent; a fully upgraded player can combine them in the air. Aerial control allows steering and recovery from incoming knockback. No fall damage. Bunny hopping preserves useful momentum; implement a predictable Quake-like feel. Technical velocity safeguards may prevent physics failure but must not defeat the intended movement design.

### 6.2 Sliding and momentum

Crouching while descending a hill produces sliding acceleration. A player may jump, crouch in the air, land on a slope and gain momentum. While crouch remains held, retain gained momentum indefinitely on ordinary surfaces, including through jump and dodge chains; do not apply ordinary gradual slide friction that arbitrarily cancels it. Releasing crouch returns movement to ordinary behavior. Collisions, hazards, gravity and deliberate directional changes may legitimately affect velocity; avoid generating energy from collision bugs. Ice, water, wind and platforms modify movement as specified by the environment. No stamina cost. Shooting is permitted during movement, sliding, jumping and dodging.

## 7. Equipment and resource model

Every player starts with the same basic marker. Upgrade this marker and its components; no separate weapon classes or loadout archetypes. Hold fire for automatic repeated shots at the effective rate. Each shot consumes one paintball from the hopper and one unit of propellant. No detailed gas pressure simulation.

| Component | Starting configuration | Progression |
|---|---|---|
| Marker | 1 shot/sec | Proposed tiers 1, 3, 5, 8, 10, 15, 20 shots/sec; final maximum provisionally 20 |
| Hopper | Gravity-fed, 50 paintballs | Gravity or electric, each 50/100/200 capacity |
| Gas tank | CO2, 50 shots | CO2 or compressed air, each 50/100/200 shots |
| Barrel | Basic/short | Increasing barrel length, projectile velocity and range; finite tiers |

Gravity-fed hopper supports at most five paintballs per second. Electric hopper supports the highest marker firing rate (proposed 20/sec). Effective firing rate is limited by the slower marker/hopper component. The shop must clearly indicate any bottleneck. Upgrading capacity and feed technology are separate choices. A longer barrel increases range and projectile velocity as a deliberate game mechanic, not a realism simulation. No accuracy upgrades or random spread. Proposed barrel tiers: stock, extended, long, advanced, extreme-range; exact velocities configurable.

CO2 creates a visible vapor cloud near the muzzle that temporarily obscures the shooter's view, especially during rapid firing. Compressed air removes this disadvantage. Visual obstruction does not change projectile accuracy. Tanks and hoppers visibly change with equipment upgrades where practical.

### 7.1 Hopper reloading

Players have unlimited reserve paintballs; there is no finite backpack/pod inventory. Press R (or controller equivalent) to refill the hopper through a one-handed pod-pouring animation. Base reload durations: 50-capacity = 1 second; 100 = 1.5 seconds; 200 = 2 seconds. Faster reload is a finite purchasable character upgrade. The hand and pod temporarily obscure part of the view; movement continues normally. Players **can shoot while reloading** if there are paintballs and gas available. Refill the hopper at the completion of the reload, with host-authoritative resource accounting; do not create extra shots or gas. No manual reload requirement for the gas tank. If the hopper is empty the player cannot fire until ammunition is restored.

### 7.2 Gas refilling and respawn

Gas is finite between refills. When empty, firing stops until gas is restored. Touching the refill zone at the player's designated spawn instantly restores gas to 100%; no interaction key, waiting or refill animation requirement. Hopper ammunition is refilled using the manual reload action, not automatically by gas stations. Respawning restores both gas and hopper to full. Show resources separately in the HUD. Refill stations remain at fixed spawn locations during each round.

## 8. Upgrades, economy and shops

Money is earned from guaranteed participation rewards, higher rewards for winners, fighter performance as configured, and exploration loot. This creates useful alternatives when a dominant player controls a scoring zone. Everyone receives a minimum payout; a winner receives more. No purchases before the first arena. No mid-round purchases. Individual upgrades are permanent for the session, with no selling, refunds or respecs. Unspent money carries across rounds and continued cycles. Returning to a fresh session resets builds and money.

### 8.1 Upgrade catalogue

| Upgrade | Limit / effect |
|---|---|
| Base movement speed | No purchasing level cap |
| Outgoing knockback | No purchasing level cap |
| Knockback resistance | No purchasing level cap; diminishing reduction, never immunity |
| Jump height | Finite configurable levels |
| Jump charges | Maximum 3 |
| Dodge charges | Maximum 3 |
| Dodge distance | Finite configurable levels |
| Dodge cooldown | Finite reduction, positive minimum cooldown |
| Air control | Finite configurable levels |
| Slide acceleration / momentum handling | Finite upgrade path if useful; base crouch retention remains intact |
| Reload speed | Finite configurable levels |
| Marker firing rate | Finite tiers up to proposed 20/sec |
| Hopper | 50/100/200; gravity/electric |
| Gas tank | 50/100/200; CO2/compressed air |
| Barrel | Finite range/velocity tiers |

No stamina, sprint, accuracy/spread or aura power upgrades. Do not introduce unrelated abilities or weapon types. Uncapped stats permit repeated purchases for as long as money allows, not numeric overflow, infinite velocity or engine failure. Use progressively increasing prices, particularly for uncapped stats. Proposed starting model: cost increases geometrically (e.g. 1.5x per level); outgoing force scales upward and resistance divides incoming force by a growing positive factor. Exact curves and costs belong in BALANCE.md and centralized configuration. Do not treat earlier illustrative prices or percentages as confirmed.

### 8.2 Shared team income

Optional lobby setting, applicable to team mode only. Disabled: each player retains their own earnings. Enabled: individual earned money (e.g. loot, individual combat income) is distributed equally among current eligible teammates, including the collector. Each player keeps a separate wallet and independently purchases their own upgrades. No shared upgrade inventory or spending from another player's wallet. Example: two teammates collect $800 and $200 respectively; shared loot income gives $500 to each. For three or more players, divide equally and handle integer remainders deterministically without creating or losing currency. Owner decision (2026-12-07): guaranteed participation and team victory rewards are granted directly to each eligible member, not divided again; shares include disconnected teammates with a valid reservation (not expired or kicked slots); after a team change only future earnings follow the new team (BALANCE.md §10.2); do not duplicate rewards. Host validates purchases and credits atomically.

### 8.3 Shop interface

Practical categorized panels or another simple, readable approach chosen by Opus. Display balance, available upgrades, current/next stat, tier, price, dependencies, capacity/feed limitations and purchase availability. Preview changes before purchase; do not silently spend money. Show the 90-second timer and Ready action. Respect keyboard, mouse and controller. A player who runs out of money can ready immediately. No need for a complicated visual skill tree.

## 9. Procedural arenas

Every competitive round generates an arena from a selected seed or a reproducible random seed. Maps should be varied, original, puzzle-like, occasionally unfair or absurd and enjoyable to explore. No requirement for symmetry or evenly distributed loot. A flat map with no hills can focus on combat; a donut with numerous holes emphasizes ring-outs; a vertical floating-island puzzle can emphasize advanced movement. Maps may range from a tiny interior temple to a huge open alien world.

### 9.1 Generation dimensions

Generate coherent combinations of biome, terrain shape, size, elevation, surface types, structures, cover, gaps, hazards, objective count and type, loot and gravity. Player count (2–8) weights map size but does not dictate it; two players usually receive small arenas but can occasionally receive large ones, and eight can receive small ones. Biomes include snowy, rocky, Earth-like grasslands, alien planets, sunny cloud worlds, floating motes of land, ancient temples and cities. Original anime-inspired modular terrain and props; no franchise-specific locations or characters. Sunny lighting only, including snowy environments; no weather or day/night cycle. Gravity varies from extremely low to extreme high. Exact multipliers and generation weights are provisional. Gravity influences players and paintballs; near-zero gravity must not trap players indefinitely.

Examples of topology: flat/open battleground, circular or donut-shaped terrain with central void, numerous holes in floors, narrow bridges, isolated islands, soft smooth mountains for sliding, rough mountains for climbing/parkour, rooftops, interiors and elevated platforms. Allow difficult traversal and optional routes needing movement upgrades. Guarantee usable main fighting area accessible from every spawn with basic movement; do not force all players to have advanced upgrades just to leave spawn. Primary objectives may be difficult; proposed accessibility baseline is at least one viable scoring or combat route for starting players. Optional treasure and secondary objectives may require parkour or upgrades.

### 9.2 Environmental features

| Feature | Behavior |
|---|---|
| Ice | Reduced friction |
| Water | Alters movement |
| Wind | Directional force on players |
| Fans | Local airflow / launch opportunities |
| Launch pads | Propel players |
| Moving platforms | Predetermined moving traversal surfaces |
| Breaking/collapsing platforms | Predetermined environmental behavior, not destroyed by paintballs |
| Portals | Transport players and projectiles with transformed direction and momentum |
| Floating islands | Traversal challenges and falling hazards |
| Holes, cliffs, floor gaps | Environmental death when beyond boundary |
| Soft/rough mountains | Sliding routes or challenging parkour |
| Lava and other lethal surfaces | Environmental elimination with attacker attribution |

Portal-heavy or all-portal maps are intentionally possible. Players can see through portals, shoot through them, and even hit themselves after a projectile traverses a connection. Preserve direction and appropriate velocity across linked portals. Avoid infinite teleport loops, immediate re-entry bugs and excessive recursive rendering. Portals are generated world features, not player abilities. No random special modifiers (e.g. giant heads, global speed boosts, super knockback) and no spontaneous environmental events (e.g. changing gravity mid-round, sinking island or relocating portal). Generated moving/collapsing features and moving objectives are allowed; their behavior is established at generation. Scenery is not destructible by paintballs.

### 9.3 Spawn contract

Select spawn locations when the round is generated. They remain fixed for respawns within that round, with gas refill zones. Each spawn must be stable, free of invalid geometry and lethal hazards, and have an accessible exit into the main combat area using base movement. Do not generate spawns trapped beneath rocks, on inaccessible isolated platforms or inside collision. Players may be lucky or unlucky regarding location, proximity to loot and terrain; no strict fairness mandate. Validate minimum connectivity and allow deterministic bounded regeneration/fallback when a seed fails structural checks. A player who changes team keeps the designated spawn until the next arena (owner decision, 2026-12-07).

### 9.4 Determinism and seed library

Host selects the authoritative seed and generation configuration. Same seed plus generator version and generation-affecting parameters must reproduce the same geometry, biome, gravity, initial objectives, loot, hazards, portal connections and spawn layout. Separate deterministic random streams for subsystems where useful. Stable ordering, no client-local random divergence. Dynamic gameplay is not replayed merely by entering a seed. Validate a generated arena before activation, with deterministic fallback and clear reporting (owner decision, 2026-12-07: a fallback arena is announced clearly to every player and all clients receive the same authoritative arena); avoid infinite generation loops. Clients verify matching generation result or use the authoritative representation; never start on mismatched arenas.

Provide persistent local seed management integrated with MFT settings/storage conventions: save, name/rename, favorite, delete, copy, import and reuse. Store seed, generator version and all generation-affecting parameters including player-count configuration when relevant. Include a portable representation or clear version/parameter metadata so a shared seed reproduces correctly. Reusing a saved seed must not silently change its terrain due to a new player count. Owner decision (2026-12-07): a saved seed reproduces exactly only when the generator version and parameters match; when the roster exceeds the layout's spawn capacity or the version differs, warn and offer a new generation from the same seed, labelled as not a reproduction. Older incompatible generator versions should be identified, not silently claimed to match. Expose seed copying/saving at least during cinematic and post-round; convenient access from pause menu, lobby, main menu or endless configuration is desirable. Host can construct a custom seed rotation rather than random maps, and enter a seed for endless mode. Random remains the default. Mixed rotations are optional, not a mandatory extra mode.

### 9.5 Cinematic

Twenty-second automatic orbit around the arena, framing generated bounds and providing a broad view of geometry. Display round number, generated map name (optional), size, biome, gravity, objective characteristics, notable hazards, seed and copy/save actions. Do not expose every hidden treasure location through labels. Follow with a short synchronized countdown; 180-second gameplay timer starts when control is restored. All players observe the same round state. Prevent shooting, movement and scoring before start. No infinite loading screen if generation fails.

## 10. Objectives and loot

Combat scoring is active on every map. Procedural generation may produce no scoring objective, one zone, multiple zones, stationary zones or relocating/sequential zones. A combat-only map is valid. Other coherent objective variants may be added only within the approved concept (e.g. elevated hill, multiple simultaneous hills or moving hill); do not invent unrelated competitive modes without approval. Objective relocation schedule is predetermined/generated, not a spontaneous environmental event. Display active zones clearly in-world and in the HUD.

King of the Hill: a player in an uncontested active zone earns score over time. In team mode, multiple teammates may occupy a zone; if any opposing player enters, scoring stops for everyone there, regardless of numerical superiority. In FFA, two or more distinct players contest. Empty zones do not score. Owner decision (2026-12-07): one normal scoring rate per uncontested team per zone, not multiplied by teammate count; a spawn-protected player neither scores nor contests. Removing enemies by knockback is an intended tactic. Exact scoring rates and relocation intervals configurable.

Loot provides money rather than automatically deciding the round winner. Include loose pickups, chests, lockers and hidden stashes. Walk over loot to collect automatically; no mandatory interaction button. Some are obvious; others are hidden or have subtle visual/audio clues. Place some on challenging parkour routes and elevated positions. Loot gives struggling fighters an alternate progression strategy. Host awards each pickup once according to its generated identity and sharing policy; prevent duplicate collections during simultaneous contact or reconnect. Owner decision (2026-12-07): all loot, large or small, is collected once per round; nothing respawns within a round. No loot earning in endless mode.

## 11. Death, respawn and player state

On elimination, show the player's fixed spawn location with their character blinking and a visible three-second countdown (3, 2, 1; optional GO). No normal third-person gameplay or killcam. During countdown the character is not an active target/obstacle or scoring participant. After three seconds restore control, full hopper and gas, and grant three seconds of invulnerability; protection ends immediately when the player fires. Owner decision (2026-12-07): protection blocks only other players' effects: protected players cannot be knocked back by others or advance enemy hit counters; until protection ends a protected player neither scores nor contests an objective zone, may collect loot, and remains subject to environmental hazards (such a death is uncredited). Clearly show protection status. Preserve purchased upgrades, wallet and round statistics. Reset aura and accuracy state on death. Respawn at the fixed assigned point, not a randomly selected new spawn. Prevent duplicate deaths/rewards from late network events.

## 12. Multiplayer and state management

2–8 human players, friends-first. Team or free-for-all. Team colors and nameplates use the updated MFT infrastructure; verify inherited nameplate behavior and visibility options rather than assume teammate-only. No bots or late joining into an active session. Reconnection is distinct from late joining and uses MFT's three-minute reservation by stable player identity. A player already admitted to the session whose arena loads late recovers into the current round the same way (owner decision, 2026-12-07; GEN-17); this is recovery of an existing participant, never a new join. Preserve money, purchased upgrades, scores, wins, team, equipment and relevant player/match state. Continue to support host migration and authority transfer. Disconnected players, reserved slots and recovery timers follow inherited mechanisms; document any gameplay-specific edge cases. Never give a reconnecting player extra money, upgrades, loot or round wins because of replayed events.

Team changes are allowed through the Tab scoreboard because friends are free to experiment. Owner decision (2026-12-07): permitted at any time during play and between rounds, with no end-of-round restriction; keep individual upgrades, equipment, wallet and player state; already-earned team points stay with the original team; future earnings and combat count for the new team. Update color, nameplate/team relationship, friendly-fire policy and shared income recipients atomically. Switching never restores ammunition, gas, dodge charges or health-equivalent state (enemy hit chains against the player are kept while the attacker remains an opponent), never changes aura progression and never teleports; the player keeps the assigned spawn until the next arena; round win and winner bonus go to the players on the winning team at round end. Respect valid team capacities and prevent creating invalid session configurations. Free-for-all uses unique readable player colors where possible.

Retain inherited host administration and relevant kick/vote-kick/recovery tools. Tab becomes the scoreboard plus accessible player/team management; do not lose administrative actions. Host selects post-ten-round flow. No voice chat, microphone controls or voice-dependent mechanics in this game; retain lobby and in-game text chat. Menus do not pause live multiplayer gameplay, except explicitly synchronized match phase transitions and inherited recovery behavior.

All new systems must be multiplayer-first. Host is authoritative for generation, match phase/timers, scores, money, purchases, loot, projectile outcomes, death, spawn protection, aura, team relations and results. Use inherited movement simulation/validation appropriately for responsive gameplay. Serialize/register state with MFT recovery/StateSync and restore host-only processes after migration. Include generator identity, map state, round/cycle state, objective schedules, collected loot, player progression, resources, cooldowns, respawn state, scores and finalized reward IDs. Respect stable player IDs, transport validation, payload limits and stale-authority rejection. Exact networking implementation belongs in feature documentation. This is a trusted-friends peer-hosted game, not a promise of commercial anti-cheat.

## 13. Art direction and characters

Original colorful, exaggerated anime-inspired presentation with strong outlines, vivid sunny environments, cel-shaded or similarly stylized materials, fast speed lines, paint impacts and readable silhouettes. Reference the owner-approved concept image of red and blue stickmen fighting above a floating donut arena (`concept_art/PBZ.png`) as an artistic guide, not exact map geometry or required asset reproduction. The game is Painting Ball Z (not Paintball Z). Logo direction: PAINTING in yellow, BALL in red, oversized stylized red Z, thick dark outlines and energetic lettering, using the supplied reference for color and composition. Create the actual game artwork and typography; do not assume permission to redistribute franchise assets, music, characters or logos. Private use is the intended distribution context.

**Owner's final artistic direction (2026-12-07; details in `ART_DIRECTION.md`):** the eight images in `concept_art/` are the complete visual reference package and are artistic inspiration only; when they contradict the written specifications, the specifications win (no health, armor, mask durability or accuracy upgrades, no changed tiers, capacities, round counts, scoring or controls). Opus is responsible for the complete artistic production: models, materials, textures, shaders, animations, environments, interfaces, effects, music, sounds and announcer voices, with creative freedom for routine artistic decisions. The intended look is colorful anime-inspired 3D with cel-shaded materials, stylized outlines, bright saturated environments, exaggerated arcade effects, expressive animation and energetic typography; it must look like Painting Ball Z, not a modified MFT demonstration, and generic template visuals or graybox are never the final presentation. Characters follow the character sheet (thin stick bodies, oversized round heads, paintball masks, team colors, large markers) and are animated for movement, jumping, dodging, crouching, sliding, shooting, reloading (first-person: pouring paintballs from a pod into the hopper while still able to shoot), knockback and elimination. Equipment tiers defined by BALANCE.md are visually distinguishable. Procedural arenas use reusable stylized modular kits and must look finished.

All players use the same stickman body and mask style: thin torso, arms and legs, large round head with protective paintball mask and proportionally large paintball marker (hopper, barrel, gas tank). Team/player color differentiates characters. No predefined classes or cosmetic customization requirement. Nameplates are present via MFT; the default shows all players, hidden behind geometry, within 25 m (owner decision, 2026-12-07). Subtle colored outline/glow improves readability, without mandatory through-wall visibility (proposed default: visible silhouettes only). Auras intensify around the world model; first-person effects visible too. Head is the largest target; collision and headshot hitboxes should correspond to visible shapes. Animate movement, dodges, jumps, crouch/slide, firing, one-handed reloading, knockback, elimination and blinking spawn state. Keep readable silhouettes and functional first-person hands/weapon.

### 13.1 Paint and performance

Impact splatters are colorful and visible on scenery, and preferably characters where feasible. Fade/disappear within approximately 60 seconds; proposed full visibility for ~30 seconds then fade. Do not destroy structures. Use pooling, limits, distance/quality controls and cleanup so high-rate guns and eight players do not degrade performance unboundedly. Respect inherited graphics settings. Cosmetic effects are not authoritative hit detection and must not affect scoring.

## 14. UI, menus and HUD

Replace the neutral MFT visual presentation across main menu, lobby, settings, dialogs, shop, scoreboard and HUD with a cohesive, colorful anime arcade style. Preserve underlying shared UI architecture, settings sources and navigation behavior. Use original bold typography, angular/sweeping panel shapes, paint motifs, strong outlines, animated accents, glow and energetic transitions. Do not simply change the title on the stock template. Main menu must have a moving background; Opus may choose an animated arena panorama, rotating worlds or staged combat as long as menus stay readable and performance remains acceptable. No copyrighted music/art copied from existing media. Main menu actions remain Host, Join, Settings, Exit. Preserve accessible navigation, controller focus, configurable graphics, audio and input settings and appropriate confirmation of disruptive actions. Owner direction (2026-12-07): redesign every screen listed in ART_DIRECTION.md §7, including host and join, team selection, loading screens, the pre-round cinematic, pause, seed library, round and final results and endless configuration; the upgrade shop layout is a free practical choice; the supplied logo is the branding reference and the main-menu background shows actual visible movement.

HUD deliberately feels busy and arcade-like but remains readable during rapid combat. Include round/cycle progress, timer, personal/team score, objective status, crosshair, hitmarkers, consecutive hit/headshot count, streak announcements, power aura status, hopper ammo, gas, jump charges, dodge charges and cooldown, money and relevant warnings. No conventional health bar or stamina bar. Seed accessible in appropriate menus. Body hit, headshot, elimination, ring-out and objective removal receive distinct visual and sound feedback. Proposed colors: white body hitmarker, gold headshot, red elimination; avoid relying solely on color. Show when firing is blocked by gas or empty hopper and when hopper limits marker rate in shop. Announcements should not obscure aiming for excessive periods. Team outlines and aura effects should remain distinguishable.

Tab scoreboard displays names, team/color, score, kills, ring-outs, headshots, removals and map wins, plus management/team switch controls and other relevant statistics. Post-round screen shows placements, winner, earned money and transition to shop. Final scoreboard orders by maps won, with cumulative points as tiebreaker (owner-approved); display extended-cycle totals separately. Host options after ten maps: lobby, endless, continue. Owner decision (2026-12-07): the final scoreboard includes a lightweight awards section computed from statistics the game already collects, for example most headshots, most ring-outs, most objective removals, highest aura reached and most treasure collected. Awards are recognition only, not victory rules; no achievements framework or persistent account progression.

## 15. Audio and effects

Opus is responsible for creating original sound, music and effects. Energetic anime-inspired rock/electronic music; distinct tracks or variations for menu, lobby, cinematic, combat, shopping, victory/results and endless if practical. Use existing replaceable audio library architecture. Original energetic announcer with exaggerated streak, elimination and aura calls; no direct reproduction of franchise audio or impersonation requirement. **Owner decision (2026-12-07):** original synthetic announcer voices are acceptable; the delivery is energetic, exaggerated and anime-inspired; assets stay original and replaceable through the audio library. Ordinary calls are local and major aura calls (Super Strong Man and above) global (owner decision, 2026-12-07); prevent overlapping announcements from becoming unintelligible. Audio settings inherited from MFT remain functional. No voice communication.

Provide satisfying original arcade sounds/effects for shots, impacts, headshots, elimination, objective removals, ring-outs, gas exhaustion/refill, hopper reload, jump/dodge/slide, portals, hazards, loot pickup, purchases, UI navigation, countdown, round end and power transformations. CO2 vapor, reload occlusion, paint decals, speed effects, portal rendering and auras are integral visual features. Audio and visual feedback are not a substitute for authoritative simulation. Owner direction (2026-12-07): Opus is responsible for the complete audio production; create or obtain appropriately licensed music, paintball, movement, environment and interface sounds, victory cues and announcer voices; never use audio extracted from commercial games or anime (ART_DIRECTION.md §11 and §15). If genuine audio assets cannot be generated with available tools, use original replaceable procedural/placeholder audio and explicitly report limitations; do not claim unavailable assets were produced.

## 16. Developer support and acceptance intent

Reuse existing F3 diagnostics and compatible F4 inspection/F5 developer menu patterns if available from MFT; do not assume O.N.L.Y.-specific code is in the template. Add game-specific developer controls under one menu rather than proliferating function keys. Proposed controls: enter/generate seeds, inspect generated map and spawns, validate connectivity, grant test money, select upgrades, force aura tier, inspect projectiles/hitboxes, adjust or inspect physics values, jump to match phase, inspect objective/loot state and network synchronization. Developer state-changing controls must be host-validated and clearly separate from ordinary gameplay. No playable AI bots; automated clients/test targets are permitted as engineering fixtures only. Diagnostics must not expose secrets.

Automated acceptance should include deterministic seed replay across peers, a wide range of player counts and generated maps, invalid-seed recovery, spawn reachability, collision and portal cases, projectile ordering and missed-shot resets, friendly fire, self-hit policy, upward knockback, resistance scaling, cooldowns, slide momentum, jump reset, gas/paint accounting and concurrent reload/fire, objective contesting, loot and economy idempotency, team switches, round rewards and transitions, full ten-map cycle, continuation, endless freeze, reconnect and host migration during all meaningful phases, settings and controller navigation, and Windows export. Test high-rate weapons and eight-player effects for bounded resource usage. Exact test commands and implementation acceptance criteria belong in TESTING.md and the roadmap. Real multiplayer, movement feel, visual quality, controller feel, audio and balance require human validation; never report automation as proof of subjective quality or real EOS multiplayer when only local tests ran.

## 17. Design decisions and provisional values

The owner reviewed the provisional defaults on 2026-12-07 and decided them as recorded below (rationale and consequences: `docs/run/PREPARATION.md` §7 and §8). Numerical values remain provisional and tuneable within BALANCE.md.

| Item | Decision (owner, 2026-12-07) |
|---|---|
| Changing targets mid-accuracy chain | A hit on a different enemy starts a new chain; the previous target's chain resets |
| Friendly/self impact and missed-shot ordering | No elimination, score or aura credit; the impact interrupts the shooter's chain; knockback uses the shared formula; shots resolve in firing order per shooter |
| Portal self-hits | Possible; directional self-knockback; treated like friendly fire (no elimination through consecutive hits, no score, no aura, chain interrupted); a player can knock themselves into a hazard or off the arena |
| Ring-out attribution after full recovery | Clears at respawn, on team-relationship invalidation and after the configured time continuously on stable, non-hazard ground (initially 3 s); a fall never clears it; no short fall timeout |
| Team changes | Through Tab at any time during play and between rounds, no end-of-round restriction; individual upgrades, equipment, wallet and player state kept; past points stay with the previous team; no restored ammunition, gas, dodge charges or health-equivalent state, no aura change, no teleport; assigned spawn kept until the next arena; round win and winner bonus go to the winning team's members at round end |
| Shared economy | Team-mode option: loot and individual fighter income split equally among current teammates, including reserved disconnected players (not expired or kicked), with a rotating remainder; participation and winner rewards stay individual; separate wallets |
| KOTH teammates | One scoring rate per uncontested team per zone; any enemy contests; in FFA more than one distinct player contests |
| Round/cycle ties | An exact round tie is a draw (no round win or winner bonus; participation paid); cycle by map wins, then cumulative points, then shared winners; no sudden death |
| Spawn protection | Three seconds or until fire; blocks only other players' effects; a protected player neither scores nor contests zones, may collect loot, and still dies to hazards (uncredited) |
| Aura tiers | "Unstoppable!" intermediate label approved; Super God Man is final; no Super Strong Man 2 |
| Nameplates | Inherited MFT nameplates with the default "all players", hidden behind geometry, 25 m range; each player can change the setting |
| Paintball color | Shooter's team color (FFA: player color) |
| Loot respawn | None: all loot is collected once per round |
| Announcer audience | Ordinary calls local; Super Strong Man and above global; only the highest newly reached tier is announced |
| Dodge recovery | Cooldown bar; 2.0 s per charge, sequential (provisional balance value); landing does not refill dodges; idle dodge goes forward relative to the view |
| Seed compatibility | Exact reproduction only when the generator version and parameters match; otherwise (roster above the layout's spawn capacity, different version) warn and offer a new generation from the same seed, labelled as not a reproduction |
| Generation fallback | Deterministic fallback derived from the same seed after bounded attempts, announced clearly to every player; all clients receive the same authoritative arena |
| Arena loading (GEN-17) | The host waits up to a configured timeout (initially 45 s) with visible per-player status; then the round starts and a late, already admitted player recovers into the current round like a reconnecting participant; never a new join |
| Endless regeneration | The host may choose new seeds (random or from the library) between endless maps while builds stay frozen |
| Final awards | Lightweight awards section on the final scoreboard from statistics already collected (for example most headshots, ring-outs, objective removals, highest aura reached, most treasure collected); no achievements framework or persistent progression |
| Numeric balance | Delegated to Opus within BALANCE.md with recorded rationale: scoring weights, rewards, upgrade costs, force, velocities, gravity bounds, movement speeds, cooldowns, capacities beyond confirmed values, map generation weights and effect budgets |
| Parties | **Owner decision (2026-12-07):** keep the inherited MFT parties (lobby groups that stay together for team assignment); adapt them where Painting Ball Z rules require during the run |
| Technical details | Verified by PBZ-00: tag `v1.1.0`, commit `52fa40c`, protocol 5, app ID `PBZ`, data folder `Sad Dev/PBZ`; APIs in `docs/features/`. EOS: shared inherited configuration (owner decision, temporary) with application-level isolation; credentials copied with owner authorization, real-EOS sign-in and single-identity lobby checks pass (2026-12-07); real EOS with several players is a human test at delivery |

No new major mechanic should be added merely to fill the roadmap. Routine tuning is delegated to Opus, with decisions recorded. Remaining technical choices (PROCEDURAL_GENERATION.md §17) are settled during the run and recorded.

## 18. Implementation status

As of PBZ-00 initialization (2026-12-07): the Painting Ball Z repository exists, created from the released MFT v1.1.0, with its own product identity and these design documents integrated. No Painting Ball Z gameplay is implemented; the roadmap run has not started (`docs/run/STATUS.md`). The owner's complete visual reference package (eight images in `concept_art/`, 2026-12-07) is committed at the start of the run and excluded from builds; ART_DIRECTION.md holds the artistic direction. No artistic implementation starts before the master authorization.

| System | Status |
|---|---|
| MFT baseline/team colors/nameplates | Inherited from released MFT v1.1.0; automated baseline checks pass (`docs/run/PREPARATION.md`). Adapted by PBZ-028: Red Team and Blue Team, team colour on the character and nameplate in team play, own colours in FFA, nameplate default all players/hidden behind geometry/25 m with a player setting (automated tests; look and readability: human playtest) |
| Independent project identity and repository | Implemented by PBZ-00 (repository, name, version 0.0.1, app ID, data folder, executable); automated isolation tests pass; real-EOS isolation not run |
| Combat, movement and weapons | Movement implemented with automated verification (M02, PBZ-014 to PBZ-026: speeds, dodges and charges, jump charges, air control, slides, crouch momentum, bunny hopping, gravity and environment effects, player collision and stacking, knockback impulses with safety envelope, void elimination versus technical recovery, host validation and replication; ENet soaks up to eight players with simulated latency and loss). Stickman hit volumes with head/body classification (PBZ-027). Equipment data and starting loadout derived from host-authoritative, replicated per-player builds (PBZ-029). Automatic fire with host-validated cadence (PBZ-030); hopper capacity tiers and host-authoritative paintball accounting with owner prediction (PBZ-031); gas tank capacities and consumption (PBZ-032); reload with unlimited reserve, one reload per press and firing during it (PBZ-033); concurrent fire, reload, movement and refills with atomic ammunition accounting (PBZ-034); instant gas refill at the player's own spawn zone (PBZ-035); CO2 vapour obstruction (pooled, bounded, presentation only; placeholder first-person cloud) and compressed air without vapour (PBZ-036); barrel tiers set the launch speed and effective range through one closed-form ballistic model, without spread (PBZ-037); networked projectile model decided and prototyped: host authority, shot broadcast, lag-compensation history, bandwidth budget (PBZ-178); visible gravity-affected paintballs along the crosshair, simulated by the host against world geometry and the arena bounds with one terminal result per shot (PBZ-038); swept hits on players with head/body classification through lag compensation, never through walls, muzzle guard against wall bypass (PBZ-039); one authoritative result per shot, released per shooter in firing order through a bounded ledger and delivered to the players (PBZ-040); five consecutive enemy hits eliminate (host chains in firing order, one announced event, PBZ-041; the victim returns to its spawn at once until the death state, PBZ-053), and so do three consecutive headshots, a body hit resetting the headshot run (PBZ-042); misses, friendly hits and self-hits interrupt the chain and a hit on another enemy starts a new one (PBZ-043); each death is bound to one life, shots fired at an earlier life never count and simultaneous final shots give one death (PBZ-044); every enemy impact pushes the target by the constant base impact along the ball's incoming 3D direction (PBZ-045), scaled by the attacker's purchased Knockback and diminished by the target's Resistance, never to immunity (PBZ-046); teammates' impacts push with the same formula, upward boosts included, but never count for chains, eliminations or rewards (PBZ-047); a ball that comes back to its shooter (fired upwards and falling; portals later) hits it once clear of its reach and pushes it the same way, without chain, elimination or reward (PBZ-048); falling out of the arena is credited to the last opposing hitter of that life however long the fall, cleared by 3 s on stable ground, a team change or death, otherwise uncredited, and announced once (PBZ-049); the host records one score event per enemy hit and per credited elimination with configured points, multi-kill bonuses and unique ids (PBZ-050; ledgers and feedback: M04). Movement feel and real-EOS multiplayer: human playtest |
| Economy, upgrades, rounds and objectives | Match phases implemented with automated verification (PBZ-051: host-owned loading, overview, countdown, 180 s combat, results, shop and cycle results with round and cycle ids, exact host timers that pause during a host change, no initial shop, movement and firing only in live play; PBZ-052: every match launch starts everyone from the starting build) and a per-round arena lifecycle (PBZ-179: a new arena every round behind a load barrier with a 45 s timeout; late loaders join when ready); death and a 3 s respawn countdown at the fixed spawn (PBZ-053: no control, not a target or obstacle, blinking, the next life at the respawn); a new life with full hopper, gas, dodge and jump charges and the purchased build kept (PBZ-054); 3 s spawn protection after every respawn (PBZ-055: ended by the player's accepted shot or a death; other players' hits never count or push; a hazard death while protected is uncredited). Objective restrictions for protected players come with the objectives; per-player and per-team scoring ledgers for the round and the cycle (PBZ-056: points and kill, ring-out, headshot, removal, death and streak statistics, each event counted once, team points kept by the team they were earned for); hit and achievement feedback (PBZ-057: distinct placeholder hitmarkers and sounds for body hits, headshots, kills, ring-outs and removals, the consecutive-hit counter, point pop-ups and bounded announcements including double/triple hit and kill, double headshot and revenge; final art and announcer voices later); the cosmetic power aura (PBZ-058: eight tiers from combat achievements of the current life, reset on death and at the round's end, own tier-ups announced to the player and Super Strong Man! and above to everyone, a placeholder world glow and first-person edge glow, no gameplay effect) and the shutdown bounty of the victim's tier on a credited elimination; the round's scores frozen at its end and settled once (PBZ-059: the highest score wins the map, an exact tie is a draw, the cycle leader by map wins then points with exact ties shared, no sudden death); per-player wallets with the round's guaranteed income paid once at its settlement (PBZ-060: participation for everyone, reserved players included, a winner bonus for the winning player or team members, a capped fighter reward from combat points; participation and winner never shared) with atomic, audited accounting and once-only loot claims (PBZ-061: no wallet below zero, no money created or lost, a second pickup or repeated message refused) and optional shared team income (PBZ-062: loot and fighter income divided equally among current teammates, the remainder rotating, fighter income per team at event time); capped upgrade limits and sequential purchase validation (PBZ-063: one level at a time, skipped tiers and stale requests refused, no cross-upgrade prerequisites); uncapped statistics with exact progressive prices and safe extreme values (PBZ-064); purchased effects applied at once without resetting position, charges, ammunition or reloads (PBZ-065); host-decided purchase requests in the shop phase, atomic with the build, no selling or refunds (PBZ-066); a 90 s shop that ends early once every connected player is ready (PBZ-067; the Ready button comes with the shop UI); the cycle's result finalized once after its last map, placements by map wins then cumulative points with exact ties shared, and session totals (PBZ-068; placeholder scoreboard until the results screens); the host's continuation into another cycle through a shop, builds and wallets kept (PBZ-069; placeholder "Next Cycle" host button); the clean return to the lobby and fresh match launches (PBZ-072); team switching through Tab during a match, relationship-only, with event-time scoring and income (PBZ-073); the endless arena without a timer, economy frozen and results kept (PBZ-070; seed choice and regeneration with the generator, PBZ-071); generated loot, shop, objectives: not implemented |
| Procedural worlds and seed library | In progress (M05): canonical encoding, signatures and the versioned generation descriptor with its portable seed token (PBZ-074) named deterministic random streams with stable ordering (PBZ-075) the staged generation pipeline with bounded retries, fallback and reproduction (PBZ-076) player-count-weighted size and biome selection (PBZ-077) modular terrain pieces with matching mesh and collision (PBZ-078) open, irregular and donut topologies (PBZ-079) floating islands with bridges and stepping-stone routes (PBZ-080), soft (slideable) and rough (mesas and spires) mountains (PBZ-081) modular temples and cities with cover, perforated floors and holes (PBZ-082) the void death boundary with optional lava pools (PBZ-084) fixed spawn slots with walking access, refill stations and respawn views (PBZ-085) reachability validation with trap rejection and route tags (PBZ-086) and candidate rejection with the validated fallback, generation diagnostics and seed sweeps (PBZ-087) generated arenas built and torn down every round from the host's descriptor (PBZ-088; generated arenas are the match scene) and the host-resolved descriptor replicated to every client, with signature verification, one layout transfer on a mismatch, new seeds for failed host generations, per-player loading stages and an explicit error with reconnection (PBZ-089) the persistent seed library file with validation, compatibility, migration and read-only protection of newer files (PBZ-090) and its operations: save, rename, favorite, delete, copy, export and import with bare seeds labelled as new generations (PBZ-091) and random, custom and mixed rotations of saved arenas that reproduce exactly when version, profile and spawns allow and are otherwise generated anew from the same seed with an announcement (PBZ-092) and the endless arena's seed choice with new endless arenas while builds and money stay frozen (PBZ-071) implemented with automated verification; the seed library and endless configuration screens not yet implemented |
| Multiplayer progression/recovery extensions | Designed; not implemented/verified |
| Presentation, assets, UI and audio | In progress: shared rendering foundation (toon material, outline pass with its quality setting, stylized sky, sun, ambient tint, fog and grading) and the grassland, snow, rocky, alien and cloud biome looks implemented with automated verification (PBZ-083; in-game render review pending); characters, interface, effects and audio not yet implemented |
| Developer tools, regression, Windows build | Inherited F3 diagnostics, development tools and export pipeline verified (offline export and exported smoke test); Painting Ball Z F4/F5, regression and playtest build planned |
| Human multiplayer acceptance | Not run |

Update this section when designed features become real. Keep current technical behavior in categorized feature docs, not in speculative design text. Track roadmap completion in a persistent execution record with exact task counts, percentage, current task, dependencies, blockers, test status and commit references; percentages represent actual completed acceptance work, not elapsed time or estimates of subjective polish. Resume from that record after interruption. Human acceptance and authorized merge are separate from autonomous implementation completion.
