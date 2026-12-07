# Painting Ball Z — Testing and Acceptance Specification

Revision 3 — approved by the owner on 2026-12-07 with the owner's design decisions and final artistic direction (GEN-06, UI-01, UI-06, UI-09 and REL-01 expectations). No tests are represented as executed by this document.

## 1. Authority and purpose

`GAME.md` defines intended behavior; `BALANCE.md` owns initial numeric defaults; `PROCEDURAL_GENERATION.md` defines generation and validation contracts; `CLAUDE.md` governs engineering, authorization, Git, delivery and reporting. This document defines evidence required to establish implementation correctness. `ROADMAP.md` will assign focused acceptance to individual tasks using the case IDs below. Existing MFT v1.1.0 tests and feature documentation must be inspected after the stable release is available; reuse their actual runners, fixtures and extension points rather than inventing parallel tooling. This specification is not authorization to start development.

The objective is one complete autonomous implementation run, followed by a human playtest. There are no mandatory human approval gates between internal milestones. Automated correctness, real-provider integration, hardware compatibility and subjective enjoyment are different kinds of evidence. Never treat one as proof of another.

## 2. Efficient testing policy (mandatory)

- Before each task, identify its acceptance assertions, affected dependencies and existing coverage. Run the smallest meaningful check after implementing it. Use parse/import checks for resource changes, deterministic unit tests for pure rules, scene/physics probes for physical behavior and multiple isolated instances for network contracts. Documentation-only changes need no engine launch.
- Prefer existing fast checks and reusable fixtures. Do not run the full suite, export, restart all clients, perform visual walkthroughs or repeat a passing unrelated check after each task. Broader integration checks are appropriate when a changed shared dependency could invalidate subsequent work.
- If a check fails, diagnose and fix the affected scope; rerun the failing check and directly affected dependencies. After three distinct unsuccessful fix attempts, record the evidence, approaches and blocker; continue independent tasks. Do not weaken assertions, hide errors or silently change confirmed mechanics to make a test pass.
- At internal milestones, verify cross-system contracts only where necessary to protect downstream work. Continue automatically; do not request ordinary milestone approval or publish milestone builds by default.
- At the end of the authorized roadmap, run one proportionate complete integration/regression pass, fix findings and rerun affected checks. A critical regression must be resolved or explicitly reported as a blocker. Do not repeat the whole suite for every subsequent minor fix.
- Capture visual evidence only when cheaper assertions are inadequate: normally one inspected screenshot, at most two per visual task unless justified. Keep screenshots/logs outside release assets and avoid redundant captures.
- Use isolated development profiles, distinct identities and deterministic fixtures. Use the verified inherited command-line flags and tools (below and `docs/features/testing_diagnostics.md`); do not assume O.N.L.Y. flags apply. Avoid concurrent benchmark workloads. Automated clients and test targets are not player-facing bots.

## 3. Evidence, progress and resumption

Use the existing `docs/run/STATUS.md` task ledger and categorized `docs/features/` records. Do not create a separate report per task. Each check records case ID, roadmap task ID, exact command or manual procedure, tested commit/configuration, relevant inputs (seed descriptor, player count, provider, build/profile), expected vs observed results, and evidence location when useful. Record elapsed time when relevant to performance. A documentation-only task may cite review evidence without an executable test.

| Result | Meaning |
| --- | --- |
| PASS | Executed with evidence and all relevant assertions satisfied |
| FAIL | Executed and one or more assertions failed |
| NOT RUN | Not executed; record why and what is needed |
| HUMAN TEST REQUIRED | Automated checks cannot establish the remaining acceptance; specify the human procedure |

Keep automated and human results separate even when associated with the same case. A passing local mock is not a passing EOS test. A successful compilation is not a successful gameplay test. A task with mandatory feasible automated checks failing or unavailable is blocked unless approved criteria explicitly permit deferral. Human-only deferred acceptance does not count as a human pass. Do not claim all tests passed if any required checks remain unperformed.

Progress is completed authorized tasks / total authorized tasks × 100, to one decimal, as defined in CLAUDE.md. Record blocked, pending, in-progress and completed counts, plus pending human checks. On resume reconcile ledger, commits, evidence and working tree; continue from next eligible task without redoing unaffected successful work. The final report must distinguish implementation progress, automated test coverage, human acceptance and merge status.

## 4. Baseline and test layers

| Layer | Purpose | Evidence |
| --- | --- | --- |
| Static/import | Syntax, typed scripts, resource references, export settings | Actual engine/tool exit status and errors |
| Pure rules | Scoring, counters, economy, deterministic generation, timers | Repeatable assertions with controlled clock/RNG |
| Scene/physics | Collision, movement, projectiles, portals, hazards, UI | Actual physics ticks and instantiated scenes, not just formulas |
| Local multiplayer | Authority, replication, recovery, event ordering | Isolated host/clients using verified local provider |
| Real EOS | Discovery, joins, migration and reconnect on actual transport | Provider/build/identity evidence on distinct devices where available |
| Export | Packaging, runtime dependencies, launch and cleanup | Actual Windows executable and ZIP checks |
| Human | Feel, readability, real hardware, balance and fun | Owner/friend observations and reproducible steps |

Baseline acceptance IDs:

| ID | Check | Expected evidence |
| --- | --- | --- |
| BASE-01 | Provenance | Stable MFT v1.1.0 tag/commit verified; independent repo, clean synchronized main, correct template origin |
| BASE-02 | Inherited inventory | Inspect actual team/color/nameplate, settings, input, sessions, recovery and test APIs; list deferred MFT tests, never assume passed |
| BASE-03 | Product isolation | Painting Ball Z application identity, settings/data and lobby compatibility separate from MFT and O.N.L.Y.; no unauthorized EOS portal changes |
| BASE-04 | Baseline smoke | Launch, main menu, host/join and clean exit in feasible verified development configuration |
| BASE-05 | Exclusions | No player-facing bots, VOIP, third-person play option, sprint/stamina, commercial integrations or obsolete demo arena in playable rotation |

Verified inherited test tooling (PBZ-00; `<godot>` is the Godot 4.7.2 mono console executable; wrap long runs in `timeout`):

| Purpose | Command |
|---|---|
| Product/config checks (no autoloads) | `<godot> --headless --path . -s res://tests/core_config_test.gd` |
| Unit tests (methods `test_*`) | `<godot> --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none [--only=<name>]` |
| Compile all scripts | `<godot> --headless --path . res://tests/probes/compile_probe.tscn -- --profile=dev7 --provider=none` |
| Two-instance sessions (local ENet) | `bash tests/e2e/run_pair.sh <godot> <dir> <roles> --provider=enet` |
| Multi-instance groups | `bash tests/e2e/run_group.sh <godot> <dir> <host_role> <client_roles> [args]` |
| Regression set | `bash tests/run_regression.sh` (see `docs/features/testing_diagnostics.md`) |
| Windows export and package | `powershell -ExecutionPolicy Bypass -File tools\export_windows.ps1 -Godot <godot> [-Zip -ZipSuffix <suffix>]` |
| Exported smoke test | `build\windows\PBZ.exe --headless -- --profile=dev7 --smoke-exit=3` |
| Several windowed instances | `tools\launch_instances.ps1 -Count <n> -Godot <godot> [-Enet]` |

Provider flags: `--provider=enet` (development-only local transport, not EOS) and `--provider=none`; `--profile=<name>` isolates settings, EOS cache and instance lock. Real-EOS probes (`eos_lobby_probe`, `eos_p2p_probe`, `browser_probe`) need the gitignored `config/eos_credentials.cfg`; it was copied from MFT's local configuration with owner authorization on 2026-12-07 (shared EOS product), and real EOS sign-in and the single-identity lobby probe passed under the Painting Ball Z identity on 2026-12-07 (`docs/run/PREPARATION.md`). Any baseline mismatch affecting later tasks is recorded and resolved before dependent implementation.

## 5. Combat, scoring and projectile tests

Use deterministic shot IDs, target life IDs and event clocks; then verify representative cases in real scenes with host/client observations. Assertions follow approved defaults for provisional details; update expectations when an authorized balance change occurs, never merely to hide a defect.

| ID | Stimulus | Expected result |
| --- | --- | --- |
| CMB-01 | Four consecutive body hits then fifth on same enemy | No early elimination; exactly one elimination on fifth |
| CMB-02 | Three consecutive headshots | One elimination on third; headshot bonus; each counts as one general hit |
| CMB-03 | Head, head, body, head, body | General counter 1–5; head counter 1,2,0,1,0; elimination at fifth only |
| CMB-04 | Four hits, miss, hit | Both counters reset on miss; new chain begins at one |
| CMB-05 | Switch target; friendly or self impact | Follow documented target-change/interruption policy; no enemy streak or points for friendly/self impact |
| CMB-06 | Earlier long-distance shot resolves after later close shot | Ordered per-shooter accounting; expiry resolves miss; no artificial consecutive chain |
| CMB-07 | Simultaneous shots at a dying target; repeated impact packet | One death, one credit; stale-life shots cannot eliminate respawned life |
| CMB-08 | Fire along crosshair at near and distant surfaces | Visible physical trajectory, no random spread, gravity arc, no shooting through cover, no physical recoil |
| CMB-09 | Fast projectiles against thin limbs, large mask/head and walls | Collision/tunneling handled; correct body/head classification and one terminal result per projectile |
| CMB-10 | Same hit repeated with unchanged upgrades | Constant base knockback independent of hit count and aura |
| CMB-11 | Shoot sideways, upward, downward | Impulse follows actual incoming projectile direction; physical response and client presentation agree |
| CMB-12 | Increase outgoing force and defender resistance | Correct configured force relationship, diminishing resistance, no ordinary immunity; attacker can counter resistance |
| CMB-13 | Friendly hits and teammate boosting | Physical knockback only, even after five hits/three heads; no points, cash or aura gain |
| CMB-14 | Portal self-hit | Directional self-knockback with the shared formula; treated like friendly fire: no elimination through consecutive self-hits, no score or aura, accuracy chain interrupted; a self-knockback into a hazard or off the arena is a death credited only under the last-opponent policy; no duplicate impact |
| CMB-15 | Enemy hit followed by prolonged fall or lethal hazard | Last eligible opposing hitter credited even after ten seconds; no short timeout; no double reward |
| CMB-16 | Unassisted fall, friendly-only fall, landing from height | No attacker credit for unassisted/friendly-only death; no ordinary fall damage; gameplay void death not technical teleport |
| CMB-17 | Victim recovers, changes life or teams | Attribution clears on respawn, on team-relationship invalidation and after the configured time continuously on stable, non-hazard ground (initially 3 s; a fall never clears it); no stale enemy credit after invalidation |
| CMB-18 | Knock enemy out of active scoring zone | Exactly one eligible removal; no credit for voluntary exit or zone relocation; boundary farming controls |
| CMB-19 | Multiple attackers and simultaneous objective/death events | Deterministic credit and configured bonuses, no double base elimination |
| CMB-20 | Sustained automatic fire and delayed/reordered traffic | Bounded pending-shot ledger, correct hit order, no lost or duplicated rewards; late events cannot mutate finalized round |

For CMB-08/09 test multiple gravity bands and barrel tiers. Run CMB-06/07/20 with scripted out-of-order results and actual network paths where feasible. Include hits on moving targets, portals, opposing directions and changing teams. Human testing must separately evaluate whether high-rate tracking is fun and attainable; do not change five-hit/three-headshot requirements without owner approval.

## 6. Movement and physics tests

| ID | Stimulus | Expected result |
| --- | --- | --- |
| MOV-01 | WASD/analog movement, diagonal input, look | Responsive motion; normalized diagonal; mouse/controller sensitivity and inversion respected |
| MOV-02 | Shift with each of eight directions; controller equivalent | Directional dodge matches input; one activation per press; no double-tap requirement |
| MOV-03 | One, two and three dodge charges | Correct purchased maximum; exhausted charge rejects activation; cooldown UI matches actual recovery |
| MOV-04 | Land while dodge is on cooldown | Jump resets; dodge does not instantly refill; approved cooldown ordering observed |
| MOV-05 | Single/double/triple jump, attempt fourth | Correct charge accounting; landing restores charges; wall/ceiling contact not false landing |
| MOV-06 | Steer, jump and dodge while airborne or knocked back | Independent abilities retain control; no artificial full movement lock |
| MOV-07 | Crouch downhill; remain crouched across level surface | Downhill acceleration and continued acquired momentum while held; no artificial slide decay |
| MOV-08 | Slide, jump, air dodge, land while crouching; release crouch | Momentum survives valid chain; release ends retention and returns normal movement behavior |
| MOV-09 | Bunny hop along valid terrain | Useful momentum preserved; no instability or unintended unlimited numerical acceleration |
| MOV-10 | Ice, water, wind, fans, pads, variable gravity | Defined environmental movement behavior; actual physics probes across extremes |
| MOV-11 | Players block bridge, stand on each other, boost teammate | Physical collision, displacement and cooperative traversal; no permanent spawn blockage |
| MOV-12 | Extremely high purchased speed/force/resistance | Finite values and stable collisions/network state; no NaN/overflow; safeguards documented, not arbitrary purchase caps |
| MOV-13 | Invalid/out-of-bounds states | Distinguish deliberate arena death from technical recovery; no infinite fall or stuck player |
| MOV-14 | Input rebinding and active-device switch during play | Contextual prompts and controls remain correct; no sprint/stamina bindings or accidental firing in menus |

Human feel checks: Quake/Unreal Tournament-like responsiveness, clean jump/dodge chains, slide retention, predictable landing, knockback recovery, controller comfort and collision fairness. Numerical assertions do not establish feel.

## 7. Equipment and resources

| ID | Stimulus | Expected result |
| --- | --- | --- |
| EQ-01 | Fresh session, first arena | Identical basic marker and equipment; no starting shop or pre-round purchase |
| EQ-02 | Hold fire across all configured marker/hopper combinations | Effective rate limited by marker and feeder; initial 1/s, gravity cap 5/s, provisional max 20/s; no unintended burst advantage |
| EQ-03 | Hopper capacities 50/100/200; reload | Unlimited reserve; base durations 1/1.5/2 seconds; reload upgrade modifies configured time |
| EQ-04 | Fire during reload, move/jump/dodge/slide | Fire continues while ammunition and gas available; no movement restriction; reload completes once, hand/pod obstructs view visually |
| EQ-05 | Empty hopper during reload; repeat reload input | No negative ammunition, firing resumes only with available paint; no duplicate completion or gas refill |
| EQ-06 | Gas capacities 50/100/200, hold trigger until empty | One gas and one paintball per valid shot; no firing without either; no client-created resources |
| EQ-07 | Enter fixed spawn refill zone, repeat enter/exit | Gas immediately restored to full, no timer; hopper not refilled by gas station unless explicitly specified |
| EQ-08 | Switch CO2 to compressed air through shop | Correct capacity and technology; CO2 vapor obstructs view, compressed air removes it; no accuracy spread |
| EQ-09 | All barrel tiers at equal aim and gravity | Longer barrel increases configured effective range/velocity, not random accuracy; visible matching equipment |
| EQ-10 | Death, new round, continuation, reconnect | Equipment upgrades persist as required; respawn refills paint/gas; no duplicate reload or purchase |
| EQ-11 | Invalid purchases, repeated requests, incompatible tier | Host rejects unauthorized, unaffordable or invalid upgrade; no wallet or equipment corruption |
| EQ-12 | Maximum fire rate, portal-heavy map and many clients | Bounded projectile lifetime/count, collision correctness, acceptable measured load; no leaked nodes |

## 8. Aura, objectives, economy and upgrades

| ID | Stimulus | Expected result |
| --- | --- | --- |
| SCORE-01 | Body/head hits, chains, kills, ring-outs, removals | Configured distinct points and statistics; cash separate from points |
| SCORE-02 | Cross every aura threshold | Correct ordered tiers, no Super Strong Man 2, highest Super God Man; visual/audio once per transition under configured policy |
| SCORE-03 | Miss, receive hit, leave objective | Aura persists, despite accuracy counter reset when applicable |
| SCORE-04 | Death or round end | Aura resets; higher-tier shutdown earns correct bonus once; no gameplay stat buff from aura |
| OBJ-01 | No objective generated | Combat scoring and round winner remain functional |
| OBJ-02 | One player, multiple teammates, one enemy, empty zone | One scoring rate per uncontested team per zone under default; any enemy contests; no points while contested/empty |
| OBJ-03 | FFA contest and simultaneous zones | Only uncontested occupancy earns score; independent zone timers and proper owner credit |
| OBJ-04 | Relocating/sequential objective | Host-synchronized schedule; no stale occupancy, false removal or duplicate scoring |
| ECO-01 | Finish first round with no earnings beyond participation | Guaranteed reward buys at least one initial upgrade; winner receives more |
| ECO-02 | Fighter reward, obvious/hidden/parkour loot | Correct configurable value/cap; walking over loot collects once; no manual open requirement |
| ECO-03 | Two players collect 800 and 200 with shared income | Each receives 500 in shared loot; separate wallets and upgrades |
| ECO-04 | Three teammates share 100; repeated rewards | 34/33/33 distributed deterministically with rotating remainder per policy; exact conservation |
| ECO-05 | Shared income off; direct participation/winner rewards | Individual loot stays with earner; direct per-player rewards not divided |
| ECO-06 | Team change, disconnect/reservation expiry during earnings | Event-time ownership and eligible recipient policy; no redistribution or duplicate payouts |
| ECO-07 | Simultaneous pickup or repeated purchase/reward message | One authoritative collection/settlement; no money creation or negative wallet |
| ECO-08 | Shop only after round; 90-second expiry or all ready | Correct host timer; ready-up starts early only under valid condition; no purchases in battle/initial lobby/endless |
| ECO-09 | Buy unlimited speed/knockback/resistance repeatedly | Progressive price, no artificial maximum purchase level, safe finite arithmetic and affordability checks |
| ECO-10 | Buy capped equipment/abilities and attempt excess or sell | Limits honored (three jumps/dodges, configured equipment caps); no selling/refunds/respec |
| ECO-11 | Migration during loot/purchase/round settlement | Exactly-once financial result, preserved wallets, tiers, remainder cursor and settlement state |
| ECO-12 | Endless or fresh session | No earning/spending in endless; build retained there; fresh session clears progression |

Record aggregate balance metrics only in development, with no chat content or secrets: score by source, rewards, upgrade uptake, elimination timing, gas refill frequency, contesting, ring-outs, aura levels, speed extrema and costs. Compare combat-only/objective-heavy maps, early/late rounds and individual/shared income. Balance values are provisional; human approval is required for fixed mechanic changes.

## 9. Procedural generation and seed acceptance

Use the generator contract and verification matrix in `PROCEDURAL_GENERATION.md` §16. Do not duplicate the bulk sweep in another runner. Headless generation verifies structural contracts; instantiated physics checks verify collision and traversal, and humans evaluate actual playability. Suggested final sweep: 1,000 deterministic seeds stratified across generation player counts 2–8, plus deliberately constructed rare/extreme fixtures. Persist failing descriptors and reproduction commands; rerun failed descriptors after fixes. Report sample sizes and coverage by feature, not just the total count.

| ID | Check | Expected result |
| --- | --- | --- |
| GEN-01 | Same descriptor in independent processes | Identical canonical arena definition/signature; no nondeterministic iteration or local RNG dependence |
| GEN-02 | Different seeds, 2–8 player configurations | Meaningful variation in size, topology, gravity, objectives, loot and environment; probabilistic player-count weighting allows rare extremes |
| GEN-03 | Save, copy, rename, favorite, delete, import and reuse | Persistent seed library; exact reproducible descriptor; generator-version/configuration compatibility and roster mismatch handled visibly (exact reproduction only when version and parameters match; otherwise a warned new generation labelled as not a reproduction) |
| GEN-04 | Invalid candidate, forced exhaustion | Bounded retries, deterministic validated fallback from the same seed, announced to every player and identical on every client; accurate resolved descriptor; no hang or invisible seed substitution |
| GEN-05 | All spawn slots in accepted arenas | Valid stable placement, accessible gas refill, baseline traversal route to main combat under selected gravity; fixed assignment throughout round |
| GEN-06 | Representative topology/biome fixtures | Open, donut, holes, floating islands, smooth/rough mountains, temples, cities, snowy/rocky/Earth-like environments; sunny only; no unapproved weather/modifiers/events; every biome uses finished stylized materials, props and set dressing, with no untextured placeholder or default-material geometry in generated arenas (ART_DIRECTION.md §6) |
| GEN-07 | Extreme low/high gravity | Player and projectile response follows configuration; valid baseline exits and finite elimination boundary |
| GEN-08 | Ice, water, wind, launch pads, fans | Physics effects and synchronization; no unintended destruction or impossible spawn trap |
| GEN-09 | Moving, breaking, collapsing platforms | Predetermined behavior, collision and timing agree across clients; no paintball destruction |
| GEN-10 | Portal pairs and dense connected networks | Correct view orientation, player/projectile exit transform and momentum; self-hit possible; bounded render recursion and teleport loops |
| GEN-11 | Optional parkour and loot | Advanced routes can reward upgrades; valid placement and collection; hidden clues and obvious rewards; no requirement for uniformly fair maps |
| GEN-12 | Zero/multiple/moving objectives | Valid initial locations, deterministic schedules and correct contesting; no accidental mandatory hill |
| GEN-13 | 360-degree map cinematic | Approximately 20 seconds, characteristics and copyable seed visible, synchronized countdown; no early input or scoring; 180-second play timer starts only when control begins |
| GEN-14 | Reconnect/migration mid-map | Same authoritative descriptor and signature, mutable platform/objective/loot state restored; no regeneration into different arena |
| GEN-15 | Repeated rounds/custom rotations/endless regenerate | Old geometry, portals, effects, timers and state freed; correct next descriptor, no stale collisions or resources |
| GEN-16 | Paint impacts under load | Non-destructive decals, configured fade to zero by about 60 seconds; bounded pool and quality settings; no gameplay effect from cosmetic eviction |
| GEN-17 | One or more clients slow to generate, load or validate the next arena; generation failure, signature mismatch or load timeout on a client; host loss while clients are loading | Host waits up to the configured timeout (initially 45 s) with visible per-player status; a slow client that completes in time starts in sync; after the timeout the round starts and the late, already admitted client recovers into the current round like a reconnecting participant (reserved place kept) once its arena validates, never as a new join; a signature mismatch triggers one authoritative layout transfer, then an explicit error and reconnection; no client ever plays a different arena, no round timer, scoring or reward starts before the barrier policy allows, no infinite loading, duplicated rewards or stale arena state; failures reported with useful diagnostics; migration during loading resumes the same descriptor (owner-approved case and policy, 2026-12-07) |

A generation sweep must distinguish candidate rejections from accepted invalid worlds: rejecting an invalid candidate is expected, accepting one violates the contract. Report retry/fallback rates and generation latency distributions; investigate excessive fallback use rather than presenting it as successful diversity. Use targeted extreme portal, gravity, high-density structure and spawn tests even if absent from the random sweep. Do not reject valid absurd or unequal arenas merely because they are difficult. The mandatory spawn escape contract is distinct from optional advanced parkour accessibility.

## 10. Session lifecycle and respawn

| ID | Stimulus | Expected result |
| --- | --- | --- |
| SES-01 | Ready all players in lobby | Direct transition into map introduction and first battle; no initial shop |
| SES-02 | Run a complete timed round | Host-authoritative 180 seconds of active gameplay, correct score winner, exactly-once reward settlement |
| SES-03 | Tie at round/cycle boundary | Approved BALANCE.md tie policy; no invented sudden death or duplicate winning bonuses |
| SES-04 | Die by direct elimination or environmental hazard | Three-second countdown at fixed spawn, blinking presentation; no control during respawn |
| SES-05 | Respawn, wait three seconds or fire early | Full hopper and gas; upgrades retained; aura and invalid chains reset; protection ends after three seconds or immediately on firing |
| SES-06 | Attacks during protection, reconnect during countdown | No unauthorized elimination or knockback from other players; a protected player neither scores nor contests a zone, may collect loot and still dies to environmental hazards (uncredited); countdown state restored without extra protection exploit |
| SES-07 | Complete ten maps with mixed scores/wins | Highest score wins each round; most map wins wins cycle; approved cumulative score tiebreak; correct statistics |
| SES-08 | Host selects another ten maps | Retain upgrades and unspent money, competitive earning and purchases resume; finalized prior cycle preserved; current cycle resets appropriately |
| SES-09 | Host selects endless arena | No timer, earning, spending or alteration of finalized competition; retained builds; combat and respawn remain functional |
| SES-10 | Change seed in endless arena | Host-only validated transition, retained frozen build/economy; no old-world leakage; seed library works |
| SES-11 | Return to lobby, restart or abandon | Correct cleanup and fresh-session reset; no carried wallet, upgrades, scores or stale timers |
| SES-12 | UI/menu opened during active round | World timer continues; local player input suppressed as appropriate; no unilateral pause |

Use an injectable test clock or accelerated development-only fixture for automated ten-map lifecycle coverage. Do not ship accelerated timers in ordinary gameplay or call a shortened fixture a real three-minute match. Verify real timing separately. Cover transitions with disconnected players, migration, simultaneous ready events and late packets. The final integration must exercise a complete ten-round flow, continuation and endless/return cleanup, rather than validating isolated screens only.

## 11. Multiplayer, recovery and security

Preserve verified MFT session and provider architecture. Use stable authenticated identities, host validation and recoverable state for every new subsystem. Test legal and invalid requests through actual message handlers, not only direct calls to successful internal methods.

| ID | Check | Expected result |
| --- | --- | --- |
| NET-01 | Public/private lobby and code join | Correct discovery and identity, capacity 2–8, masked/copyable codes, successful ready/start and cancellation |
| NET-02 | Attempt new join after session starts | Late join rejected across cinematic, battle, shop, results and continuation/endless as appropriate; valid reconnect distinct |
| NET-03 | Disconnect/reconnect within reserved three-minute window | Same stable identity/team, score/wins, wallet, equipment/upgrades, spawn and authoritative state restored; no repeated payouts |
| NET-04 | Reservation expires or player is kicked | Slot/state handled by inherited policy; stale/kicked reconnect rejected; no unauthorized access |
| NET-05 | Deliberate host transfer and unexpected host loss | Exactly one new authority, correct successor under inherited rules; old host traffic rejected; former host can reconnect if eligible |
| NET-06 | Migration during cinematic, active combat, death/respawn, shop | Timers, arena definition, player resources, pending shots/attribution and transactions preserved or resolved under documented policy |
| NET-07 | Migration at round settlement, results, continuation/endless | Exactly-once reward and transition; finalized results never duplicated or overwritten |
| NET-08 | Team switch via Tab at any time, including the last seconds of an active round | Color/nameplate/relationships updated; assigned spawn kept until the next arena; old team keeps past score; upgrades, equipment, wallet and player state kept; no teleport, no restored ammunition, gas or dodge charges, aura unchanged; only chains made invalid by the new relationship cleared; future income and round-end win credit follow the new team |
| NET-09 | Team switching with queued projectile or contested objective | Documented impact-time relationship and chain invalidation, correct scoring after switch |
| NET-10 | Simultaneous eight-player movement/combat/loot | Consistent state under supported load; no duplicate events, unstable collisions or runaway buffers |
| NET-11 | Malformed, replayed, excessive or unauthorized messages | Reject invalid types/ranges/rates/ownership/permissions; transport-derived identity; clients cannot mint money, force upgrades, score or host transitions |
| NET-12 | Latency, jitter, packet loss and reordering | No duplicate authoritative results; recovery/timeout paths work; record actual impairment settings and observed limitations |
| NET-13 | Text chat, moderation and controller administration | Lobby/game text chat works; inherited permitted moderation and host controls; no VOIP or microphone prompts |
| NET-14 | Network failure/cancel/retry and return to menu | Clear user-facing result, no infinite loading, resource cleanup and ability to retry |
| NET-15 | EOS isolation and incompatible versions | No accidental cross-game session connection; verify actual product/handshake/protocol strategy without exposing credentials |
| NET-16 | Real two-PC EOS session on same exported build | Discovery/code join, synchronized representative game, disconnect/rejoin and migration; actual evidence distinct from local provider |

Test migration both ways where possible, including former host returning as regular player. Verify peer-host trust limitations: host authority is not protection against a modified malicious host, and validation is not a claim of full anti-cheat. Do not introduce unrelated commercial anti-cheat or account systems. Use only approved development environments and credentials; never log tokens, chat content or raw secrets. Never modify external EOS accounts or access controls without authorization.

## 12. UI, audio, art and accessibility

| ID | Check | Expected result |
| --- | --- | --- |
| UI-01 | Main menu, lobby, settings, pause, shop, scoreboards | Cohesive original anime/arcade styling, animated main background, readable typography and usable controls; not neutral MFT visuals; covers every redesigned screen of ART_DIRECTION.md §7; no inherited template visuals in player-facing screens |
| UI-02 | Display modes and resolutions | Actual supported native resolution list including 2560×1440 when available; windowed/borderless/fullscreen, confirmation/revert, persistence and no clipping |
| UI-03 | Keyboard/mouse and controller navigation | All actions accessible, focus visible, rebindable contextual prompts correct; no dead-end dialogs or accidental game input |
| UI-04 | Busy arcade HUD at different resolutions | Timer, score, money, objective, ammo/gas, jump/dodge/cooldown, streak/aura, crosshair and feedback readable; no conventional health bar |
| UI-05 | Body/head/kill/ring-out/removal feedback at high rate | Distinct hitmarkers and audio; rapid events bounded/aggregated; no misleading duplicate notifications |
| UI-06 | Team colors, nameplates and outline | Verified MFT configuration with the approved default (all players, hidden behind geometry, 25 m); mask/stickman proportions following the character reference; colors remain recognizable under aura |
| UI-07 | Aura stages in first person and world view | Visible to local player and other clients; no extra gameplay power; local effects do not excessively obscure aim |
| UI-08 | Reload and CO2 effects | Intended partial visual obstruction; shooting remains possible; compressed air removes CO2 cloud, not unrelated effects |
| UI-09 | Audio library and phase music | Original replaceable music, energetic announcements and distinct arcade SFX; correct category/volume settings; no copied franchise music/assets; origin and licence of every asset recorded; no audio extracted from commercial games or anime |
| UI-10 | Menu transitions and repeated session phases | No duplicate music layers, stuck cues or orphaned UI; proper transitions; no microphone/VOIP controls |
| UI-11 | Seed, results and final awards interfaces | Copy/save/reuse works; controller accessible; correct round and extended totals; only host chooses post-cycle action; final awards section (for example most headshots, ring-outs, objective removals, highest aura, most treasure) computed by the host from authoritative cycle statistics, ties shared, no award for a zero value, identical on every client and after migration; no persistent progression |
| UI-12 | Settings persistence and graphics quality | Central source of truth, supported options only; separate device preferences; quality controls bound effects without changing game rules |

Automated UI assertions can verify node visibility, navigation, state and persistence. Inspect actual renders for clipping and presentation; human tests determine whether art, sound, feedback and busy HUD are enjoyable and legible. Simulated viewports are not evidence of physical 2K/4K monitor compatibility. Record missing hardware as deferred. Verify asset provenance and replacement paths; private intended use is not evidence of licensing rights. Follow owner-approved art direction without claiming legal clearance.

## 13. Performance and resource stability

Benchmark representative low/normal/high-load worlds with actual hardware, settings, resolution, provider, build commit and player count recorded. Owner's initial practical target (2026-12-07): 1920 × 1080 at 60 FPS, with scalable graphics settings and support for lower-spec computers through the inherited MFT graphics configuration and presets. Never claim the target is met without measuring it and recording the actual hardware, settings and conditions; invent no other targets or results. Establish measured baselines and report bottlenecks. Where possible compare the same scene before and after optimization. Use fixed seeds and repeatable actions. Separate headless server/host costs from rendering-client costs.

| ID | Scenario | Evidence |
| --- | --- | --- |
| PERF-01 | Eight active clients, max configured firing rate | Projectile count/lifetime, physics and network rates, frame-time distribution, memory, no authoritative loss or duplicated impacts |
| PERF-02 | Portal-heavy map, multiple visible surfaces | Bounded render recursion/targets and traversal loops; GPU/CPU cost by quality |
| PERF-03 | Dense maps, high-rate decals and aura effects | Bounded pools, fade/eviction, no collision impact; frame-time and memory measurements |
| PERF-04 | Ten rounds plus continuation and repeated endless regeneration | Node/resource/timer counts return toward expected baseline; no monotonically growing stale state |
| PERF-05 | Extreme speed, force, resistance, gravity and collisions | Finite calculations, stable simulation, no runaway network payload or unbounded pending-event ledger |
| PERF-06 | Low-spec preset and physical laptop | Usable observed performance and settings; actual hardware evidence; defer if unavailable |
| PERF-07 | Large seed sweep and worst accepted candidate | Bounded generation, retry counts, latency and fallback rates; no unresponsive loading |

Collect CPU/GPU frame times when supported, representative percentiles, peak/steady memory, active object counts, physics tick cost, packet sizes/rates and error counts. The verified inherited EOS packet limit is 1170 bytes without fragmentation (`docs/features/networking.md`). Do not optimize away gameplay effects or loosen acceptance merely to improve a benchmark. Test fixtures may accelerate workload creation but must identify synthetic results; eight automated clients are not eight human players. No production telemetry requirement is introduced.

## 14. Developer tools and export acceptance

| ID | Check | Expected result |
| --- | --- | --- |
| DEV-01 | F3 diagnostics | Relevant performance/network/provider data, no secrets or visible unmasked codes |
| DEV-02 | F4 inspection and F5 developer menu | Internal-only access and inherited permission rules; host validates shared-state controls; no new arbitrary F-key assignments |
| DEV-03 | Seed generation, grant cash/upgrade, force aura, skip phase, physics probes | Development fixtures reproducible, disruptive actions confirmed where applicable, no accidental enablement in ordinary play |
| DEV-04 | Automated targets and clients | Available only for testing; not playable bots or ordinary game modes |
| REL-01 | Standalone Windows export | Correct Painting Ball Z identity and runtime files, verified inherited export pipeline, required dependencies; the owner's reference images (`concept_art/`) are not in the export |
| REL-02 | Launch exported executable | Starts, menus functional, EOS sign-in when available, exits cleanly; record actual smoke evidence |
| REL-03 | Package complete build | ZIP integrity, expected contents and SHA-256; no standalone secrets; note extractable restricted packed client config if applicable |
| REL-04 | Restricted delivery | Exact tested commit, private repository access verified and release authorization confirmed before publication; otherwise local ZIP and reason |
| REL-05 | Clean-machine and physical device testing | Actual evidence if available; otherwise explicit human check, not inferred from dependency scan |

Use the inherited export pipeline (`tools/export_windows.ps1`, preset "Windows Desktop", `PBZ.exe`) and dev-tool gate (`Product.developer_mode()`: editor/debug runs or `-- --dev-tools`; no internal export feature flag) as verified by PBZ-00. Do not copy O.N.L.Y. product IDs, export filenames, collaborator allowlist or command paths without verification. No repository access grants or distribution to friends by Opus. The owner shares builds privately. See CLAUDE.md §7 for exact delivery sequence and authorization boundaries.

## 15. Final regression and human playtest

At the final autonomous boundary reconcile every roadmap task with its acceptance evidence, run the proportionate full integration/regression suite across all affected gameplay and critical inherited systems, then address defects with targeted reruns. Include baseline, combat, movement, equipment, scoring, generation, session, networking, UI, performance and packaging checks. Use reusable commands indexed by feature docs. Do not invent a fixed test runner before inspecting MFT. Report actual passed/failed/not-run counts and required human checks; if blockers remain, deliver only honestly labeled partial scope.

Produce `docs/run/PLAYTEST.md` only at the end of the run, adapted to the actual build and remaining human checks. It should be concise and practical, with exact setup, actions, expected host/client observations, and diagnostic information to collect. The following is the intended coverage, not a claim of execution:

| Stage | Human scenario | Expected observation |
| --- | --- | --- |
| 1 — Desktop | Launch/settings/menu, input rebinding, native display, controller, original audio and UI | Settings persist, navigation works, visuals readable; no unexpected prompts or stale UI |
| 1 — Desktop | Inspect representative seeds with internal tools | 360 preview, seed library, accessible spawns, varied geometry and valid parkour; no generation hang |
| 1 — Desktop | Test movement and equipment with approved development fixtures | Dodge/jump/slide/bunny-hop feel, accurate arcing projectiles, reload/cloud visibility and refill behavior |
| 2 — Desktop + laptop | Real EOS, both on same exported build; lobby/team/nameplates/chat | Join and ready, correct identities and colors, no late join, text only |
| 2 — Desktop + laptop | Hits, misses, three heads/five hits, friendly boosts, ring-outs, respawn | Accurate credit/counters, synchronized knockback, correct countdown/protection and no friendly direct kills |
| 2 — Desktop + laptop | Contest, shared loot, team switch, shop | Correct contesting, individual wallets, shared income, upgrades and ready-up; no duplicate payouts |
| 2 — Desktop + laptop | Terminate client, reconnect; terminate host, migrate, rejoin | Reserved state restored, one authority, arena/timer and upgrades preserved |
| 3 — Friends | Real 3–8 player session with original sound and arcade presentation | Enjoyable chaos, readable players/aura/HUD, responsive play, useful movement/equipment builds |
| 3 — Friends | Full ten-map session, compare individual/shared economy | Three-minute rounds, rewards, shop pacing, most round wins determines winner; balance feedback |
| 3 — Friends | Continue ten maps, endless arena, seed change, return to lobby | Correct retained/reset progression, no endless earning/spending, finalized results untouched |
| 4 — Coverage | Different group sizes and hardware, portal/low/high gravity/vertical seeds | Actual performance, responsiveness, usability, and subjective feedback; document unavailable combinations |

Record actual build tag/commit, machine and input device, player count, mode, seed descriptor, reproduction steps, F3 observations, relevant sanitized log locations and expected/actual behavior. Never request credential values or chat logs. Desktop-only fixture checks are not proof of two-PC EOS. Owner authorizes real friends testing after successful same-build two-PC EOS verification, consistent with CLAUDE.md. Subjective acceptance includes fun, perceived fairness, movement mastery, automatic-fire difficulty, audio comfort, visual quality and upgrade diversity. Record feedback without claiming unanimous approval or changing fixed rules without consent.

## 16. Delivery gate and open dependencies

The autonomous run ends with the completion report, updated feature docs and GAME.md implementation status, STATUS.md, PLAYTEST.md, tested Windows build and restricted prerelease or local ZIP. Report unresolved defects, unverified capabilities, balance decisions made independently, missing hardware/players and external setup. A 100% implementation counter is not human acceptance. Stop for owner testing; do not create PR before human approval or merge without explicit authorization. Requested corrections remain on the same branch and get targeted tests and a revised build under the established workflow.

Verified by PBZ-00: MFT v1.1.0 tag/commit, engine/provider APIs, test runners and commands, export preset and pipeline, repository, protocol 5 and application isolation (automated). Owner decisions (2026-12-07): repository and playtest releases stay private; actual repository access is verified before any build is published (no access is assumed from another project); the owner distributes builds privately; EOS credentials copied from MFT's local configuration (shared EOS product, CLAUDE.md §4.4). The reconciled specifications were approved by the owner on 2026-12-07 with the owner's design decisions (`docs/run/PREPARATION.md` §8); real EOS with several players stays a human test at delivery. Still pending: the inherited deferred human tests listed in `docs/run/PREPARATION.md`. Provisional scoring, price, gravity, cooldown, attribution, spawn-protection participation, team-change and tie policies are tested against the approved GAME.md/BALANCE.md defaults; record any final owner-approved or authorized tuning decisions. No tests have been run and no implementation is implied by this specification.
