# Painting Ball Z — Run status (authoritative progress record)

Durable execution checkpoint for the autonomous roadmap run (CLAUDE.md §2.5). Update it after every task and before any controlled interruption. Git, ROADMAP.md and this file are the complete task-tracking system; no external issue tracker is used.

## Run identity

| Item | Value |
| --- | --- |
| Run | **Autonomous Run 01 — in progress** (started 2026-12-07) |
| Authorization reference | Owner's master authorization for Autonomous Run 01 (2026-12-07), saved verbatim in `docs/run/PROMPT.md` |
| Run branch | `PBZ-01-PG`, created 2026-12-07 from clean synchronized `main` at `f4b4fd0` |
| Baseline | MFT v1.1.0, tag `v1.1.0`, commit `52fa40c8089f4ad6f9e54eff139c0285d5ea635a`, protocol 5; plus the PBZ-00 initialization (merged into `main`: PRs #1–#3, last merge `f4b4fd0`) |
| Roadmap revision | 3 (ROADMAP.md §16) |
| Total authorized tasks | 177 |
| Product | Painting Ball Z 0.0.1, app ID `PBZ`, protocol 5 |
| Visual reference package | `concept_art/`: eight images, complete (owner, 2026-12-07); committed by PBZ-001 with `concept_art/.gdignore` (never imported or exported) |
| Ledger tool | `python tools/run_ledger.py set <ID> <state> --evidence ...` then `fill-commits` after the task commit; it recomputes every counter below from the ledger |

## Progress

`36/177 completed | 20.3% | 0 in progress | 0 blocked | 141 pending | human validation pending: 23 tasks`

Implementation progress = completed tasks / total authorized tasks × 100, rounded to one decimal. A task counts only when its deliverable and its required feasible focused verification are complete. The four state counts always sum to the total.

| Count | Value | Notes |
| --- | ---: | --- |
| Total authorized tasks | 177 | |
| Completed | 36 | |
| In progress | 0 | |
| Blocked | 0 | Includes failed tasks |
| — of which failed | 0 | Required automated acceptance failed after three distinct fix attempts; never counted as complete |
| Pending (remaining) | 141 | Includes deferred tasks |
| — of which deferred | 0 | Postponed behind a recorded hard dependency or local reordering |
| Human validation pending | 23 | Tasks whose automated part is complete but whose human-only acceptance is outstanding (separate from completion; never PASS) |
| Automated test failures open | 0 | |
| Overall completion | 20.3% | |

| Item | Value |
| --- | --- |
| Current milestone | M01 |
| Current task | PBZ-178 |
| Last completed task | PBZ-037 |
| Next eligible task | PBZ-178 |
| Latest checkpoint commit | `571fb82` (M01 checkpoint, Milestones "M01") |
| Delivery status | Not started (no playtest build, no release) |

## Milestones

| Milestone | Scope | Tasks | Completed | Progress |
| --- | --- | ---: | ---: | ---: |
| M01 | Foundation and run bootstrap | 12 | 12 | 100.0% |
| M02 | Movement and player representation | 15 | 15 | 100.0% |
| M03 | Weapons and combat primitives | 23 | 9 | 39.1% |
| M04 | Session lifecycle and economy | 23 | 0 | 0.0% |
| M05 | Procedural generation foundation | 20 | 0 | 0.0% |
| M06 | Hazards, portals and objectives | 19 | 0 | 0.0% |
| M07 | Multiplayer recovery and integration | 12 | 0 | 0.0% |
| M08 | Presentation, art and interface | 21 | 0 | 0.0% |
| M09 | Audio and effects | 8 | 0 | 0.0% |
| M10 | Developer tools and performance | 12 | 0 | 0.0% |
| M11 | Final integration and delivery | 12 | 0 | 0.0% |
| **Total** | | **177** | **36** | **20.3%** |

Milestone checkpoints (cross-system contracts, CLAUDE.md §2.4; not the final regression):
- **M01 (2026-12-07):** full ENet regression (`bash tests/run_regression.sh <godot> <dir> enet`, 29 entries) on the M01 tree plus PBZ-014: 28 PASS; `automation` FAIL — the first client's 20 s join timeout fired 1–2 ms after it was armed (no network fault). Cause: in Godot 4.7.2 an `ignore_time_scale` SceneTreeTimer subtracts a raw frame step that can far exceed the real time since its creation (reproduced in this project: 0.5 s timer fired after 106 ms in the first frame; scaled timers correct). Fix: `AsyncOp` uses a scaled timer and checks real elapsed time, re-arming on the next frame if a timer fires early (logged), unit `test_async_op_timeout`; automation group then 3/3 PASS, unit 66/0. EOS paths NOT RUN (ENet checkpoint).
- **Correction (PBZ-025, 2026-12-07):** the M01 entry above counted `test_map` as PASS, but the fixture map probe's movement-course checks have failed since PBZ-014 (bisected in a worktree: `7dfb4f5` 0 failures, `738783a` 6 failures): its timed walks assumed the inherited walk speed and overshot at the 8 m/s gait with momentum-keeping air control. The probe now walks until positions are reached and steers in the air like a player (same assertions); `map_probe` 0 failures. Found by the PBZ-025 full regression.
- **M02 (2026-12-07):** cross-system checks on the PBZ-028 tree: full ENet regression 30/30 after one test adaptation (`groups`, above), including the new `movement` soak; owner-simulated movement with every Painting Ball Z mechanic, impulses, carriers, void elimination and the jump mirror validated by the host without false corrections in 8-player soaks (plain and with simulated latency/loss); hit volumes match the visible stickman (player probe); team colours and nameplates consistent across peers through recovery and migration. GAME.md §18 updated (movement implemented with automated verification; identity adapted). Human checks for M02 remain in the ledger (movement feel, knockback readability, real EOS).

## Task ledger

States: `pending`, `in progress`, `completed`, `blocked` (reason required; `failed` when automated acceptance failed). Evidence = command and result or document reference; Commit = task commit, or "no change" with the reason. Task order is execution order; IDs are stable identifiers (ROADMAP.md §2).

| ID | Milestone | Prior task | Acceptance | State | Evidence | Commit | Manual checks |
| --- | --- | --- | --- | --- | --- | --- | --- |
| PBZ-001 | M01 | Owner authorization + PBZ-00 baseline | BASE-01, BASE-02, BASE-03 | completed | BASE-01: branch from synced main f4b4fd0, MFT 52fa40c ancestor; BASE-02/03: core_config_test PASS, unit pbz_application_isolation PASS; export_windows.ps1 Export OK + DLL check PASS, PBZ.exe smoke exit 0, no concept_art in PBZ.pck; concept_art/ + .gdignore committed | `2eea2a1` | — |
| PBZ-003 | M01 | PBZ-001 | BASE-01 | completed | BASE-01: master brief saved verbatim in docs/run/PROMPT.md; run identity, ledger tool and resume checkpoint initialized (177 tasks) | `07c833b` | — |
| PBZ-005 | M01 | PBZ-003 | BASE-03, NET-15 | completed | BASE-03/NET-15: credentials fingerprint (322 B, sha256 043c37bfdaaa, 5 keys non-empty, gitignored, no history); real-EOS eos_lobby_probe PASS 20 checks (PBZ bucket/prefix); no external account change | `18b481a` | NET-15 real cross-game/multi-identity part: HUMAN TEST REQUIRED at delivery |
| PBZ-006 | M01 | PBZ-005 | BASE-04, NET-01 | completed | BASE-04/NET-01 (ENet, development provider): compile_probe 147 files 0 failed; unit 52 tests 0 failures; settings set/check PASS; run_pair session_ui (client, with app: menu, host, join, lobby, ready, start, leave) PASS; run_pair gameplay_ui (host_play:client_play) PASS | no change (verification only) | — |
| PBZ-008 | M01 | PBZ-006 | NET-02, NET-03 | completed | NET-02/NET-03: unit test_pbz_no_late_join + test_admission_rules PASS; compile 147/0; run_pair client --e2e-with-app PASS (ENet); recovery group ported in PBZ-009 (late joins refused) PASS; NET-02 across cinematic/shop/results phases re-verified in PBZ-116/PBZ-167 | `fa128bd` | — |
| PBZ-009 | M01 | PBZ-008 | BASE-05, NET-13 | completed | BASE-05/NET-13: voice_enabled=false (no RTC room/transport/mic), push_to_talk removed, Voice settings hidden, voice UI/F7/--voice-selftest gated; unit 53/0, compile 147/0, settings probe set/check PASS; ENet admin, recovery (ported), vote, devkeys, gameplay_ui PASS | `f5ffee8` | — |
| PBZ-010 | M01 | PBZ-009 | BASE-05 | completed | BASE-05: sprint/stamina/third-person/toggle_view/throw/drop/flashlight actions and settings removed, protocol 6; demo map isolated in tests/fixtures (not exported); compile 146/0, unit 53/0, core config, player/map/acoustics probes PASS; ENet objects, gameplay_ui, admin pairs and recovery, capacity, migration groups PASS | `d1141d1` | — |
| PBZ-011 | M01 | PBZ-010 | MOV-12, EQ-11 | completed | MOV-12/EQ-11 foundation: BalanceConfig (all BALANCE.md values, derived formulas, price formula, purchase refusals, safety envelope, validation), stable BalanceIds, fingerprint in handshake/F3/log; unit 57/0 (4 balance tests), compile 151/0, core config PASS, ENet gameplay pair PASS | `372cd94` | — |
| PBZ-012 | M01 | PBZ-011 | NET-03, NET-05 | completed | NET-03/NET-05 foundation: GameIds (cycle/round/round serial/lives/event serial, composite keys), GameSystem base (StateSync section, replication, request identity, rate budget), GameState autoload, Wire validators; unit 60/0, compile 155/0; ENet migration group (ids through transfer and crash) and recovery group PASS | `4b19b53` | — |
| PBZ-177 | M01 | PBZ-012 | SES-01, NET-01 | completed | SES-01/NET-01: MatchOptions (Team/FFA, shared income, rotation, dev solo; validated wire form) and MatchSetup GameSystem (host-only, lobby-only, unready on change, Groups session override, section after groups); 2-player start minimum via Session.start_checks, capacity clamp 2-8, lobby Match row; unit 62/0, compile 157/0; ENet session/gameplay/admin pairs and migration group PASS; ui_layout 133/0 | `26d348d` | Lobby controls (mouse/controller), real EOS FFA lobby |
| PBZ-013 | M01 | PBZ-177 | DEV-04 | completed | DEV-04: AutoDriver (seeded pure patterns through scripted PlayerInput on real headless client instances) and TestTarget (passive body/head shapes, deterministic motion, hit records), development-gated, not exported, isolated from shipped code; unit 63/0, compile 160/0; ENet host_auto + 3 automated clients PASS | `f20bbfb` | — |
| PBZ-176 | M01 | PBZ-013 | MOV-07, MOV-09, EQ-07 | completed | Graybox arena (world/graybox, builder tools/build_graybox_arena.gd) as game/match_scene: slopes 10-40°, 20° slide to 6 m deck, heights 0.5-4 m, gaps 2-6 m, bhop lane, 8 fixed spawn slots with refill zones; arena_probe 31/31; ENet play pairs (app and headless) and automation group on the arena; test-map roles via dev-only override; export contains the arena, smoke PASS | `7dfb4f5` | Arena feel and readability (human playtest) |
| PBZ-014 | M02 | PBZ-176 | MOV-01 | completed | MOV-01 values from BalanceConfig via MovementStats (levels, gravity multiplier, hostile inputs ignored); player probe 0 failures (walk/diagonal 8.00 m/s, half stick 4.00, full speed 0.150 s, jump 1.85 m, crouch 5.00, course); unit 64/0, compile 170/0; ENet play pairs with and without app PASS (host speed-hack correction at 8 m/s) | `738783a` | Movement feel at 8 m/s (human playtest) |
| PBZ-015 | M02 | PBZ-014 | MOV-02, MOV-14 | completed | MOV-02/MOV-14: dodge action Shift (either) + LB, registered (Movement, rebindable, no conflicts); PlayerInput one activation per press, blocked while gameplay input is blocked; direction = normalized move (8 keyboard directions, stick angle) or forward when idle; PlayerCharacter emits dodge_requested(world dir, view-yaw horizontal); unit test_dodge_input PASS, unit 66/0, player probe dodge request PASS, compile 170/0 | `e7b9f5b` | Controller dodge on LB and Shift dodge feel (human playtest) |
| PBZ-016 | M02 | PBZ-015 | MOV-03, MOV-04 | completed | MOV-03/MOV-04: dodge impulse (cancel opposing, +9 m/s, 0.2 s burst), 1-3 charges from purchases, sequential recovery per cooldown, 0.12 s minimum interval, landing never refills; host mirrors charges and grants per-dodge credit, unpaid dodges corrected; dodge counter in state byte 31; capture/restore of charges. Unit 67/0 (test_dodge_charges, codec), player probe 0 failures (11 dodge checks), ENet play pairs with/without app (legit dodge accepted, forced dodges corrected), recovery and migration groups | `dfc9558` | Dodge distance/feel and recovery-bar match (HUD in M08; human playtest) |
| PBZ-017 | M02 | PBZ-016 | MOV-05 | completed | MOV-05: jump_charges 1-3 from Extra Jump levels; ground jump (floor/coyote) + air jumps restored only on valid floor; walking off loses the ground jump; air jump uses purchased jump speed and keeps crouch. Unit test_jump_charges, full unit 68/0; player probe 0 failures (3 jumps + 4th refused, landing restores, ledge, single-jump, wall contact); ENet play pair PASS | `1f585a0` | Multi-jump feel (human playtest) |
| PBZ-018 | M02 | PBZ-017 | MOV-06 | completed | MOV-06: air steering (Quake-style projection, no air braking, no speed creation above max(previous, gait)), dodge burst steers instead of locking, jumps and dodges combine in the air; host horizontal speed envelope (paid dodges raise it, ground braking floor, safety cap) replaces the gait-only distance budget (PBZ-026 core brought forward). Unit test_air_control/test_dodge_charges; player probe 0 failures; arena probe 31/0; ENet play pairs with/without app (air dodge 7.75 m accepted, forced dodges and speed hack corrected), automation and capacity groups | `f89a45c` | Air control and knockback-recovery feel (human playtest) |
| PBZ-019 | M02 | PBZ-018 | MOV-07 | completed | MOV-07: crouched on >= 8° downhill floor (not moving uphill) accelerates by slope_factor x gravity x sin(slope), steering without braking; host allows the slope gain only where its own floor ray sees a slope. Unit test_slide_acceleration, 70/0; player probe 0 failures (30° 11.10 vs 11.17 m/s, 15° 4.66 m/s after 1 s, 5° none, standing no slide, uphill crouch gait); arena probe 32/0 (host floor ray); ENet play pair | `d21c9fa` | Slide feel on generated terrain (human playtest) |
| PBZ-020 | M02 | PBZ-019 | MOV-08 | completed | MOV-08: crouch held + speed above crouch gait keeps momentum indefinitely on flat ground (no slide friction), slopes accelerate/decelerate, air keeps it, a jump keeps a held/toggled crouch, release returns to ordinary braking. Player probe 0 failures (11.70 -> 11.70 m/s over 1.5 s; release 0.00 after 0.5 s; slide-jump-air dodge-land chain 16.53 kept); unit 70/0; ENet play pair | `5fb8ea4` | Slide chain feel, Toggle crouch through jumps (human playtest) |
| PBZ-021 | M02 | PBZ-020 | MOV-09 | completed | MOV-09: landing faster than the gait outside crouch retention opens a 0.12 s window (no braking, speed capped at 0.95 x landing speed); timely or buffered jumps keep 95 % per hop, never gain, hopping from the gait stays at the gait, late jumps brake. Host braking floor waits for window + 0.1 s. Unit 71/0; player probe 0 failures; arena 32/0; ENet play pair | `9118f8d` | Hop timing feel and window length (human playtest) |
| PBZ-022 | M02 | PBZ-021 | MOV-10 | completed | MOV-10: MatchWorld gravity multiplier (limited to the balance table) applied to players; ice surface (slippery, 0.18 traction), WaterVolume (0.65 gait/accel/braking, drag, sink limit, swim jump), ForceVolume wind/fan (3-10 m/s2), LaunchPad (12-22 m/s, min lift); host samples the same environment (braking floor scale, airflow gain, rise envelope, pad search). Player probe 0 failures incl. gravity x0.1/1/2.5; arena probe 36/0; unit 72/0; ENet play pair (pad flight, no correction); ENet automation group 4/4 | `f41e1c2` | Ice/water/wind/fan/pad feel and readability (human playtest) |
| PBZ-023 | M02 | PBZ-022 | MOV-11 | completed | unit test_player_carry (73/0); player_probe contact checks (block, head stand/lift, carry walk + 17 m/s burst, boost, jump/stand under rider, separation); arena 36/0; ENet pair ride with dodge offset 0.00 no correction; capacity soak 4 PASS | `297e4e2` | Stacking, boosting and body-block feel; collision fairness under real latency (human playtest, real EOS) |
| PBZ-024 | M02 | PBZ-023 | MOV-12 | completed | unit test_impulse_bounds + test_impulse_credit + codec byte 37 (75/0); player_probe impulse checks (push, recovery, lift, air, clamps 60/100 m/s with diagnostics, 10 cm wall/slab at 100 m/s, nonfinite, absurd speed level); arena 36/0; ENet pair 11 impulses acknowledged no correction; automation group + capacity soak PASS | `07f0e1d` | Knockback feel and readability, grounded push distance (human playtest); real EOS latency |
| PBZ-025 | M02 | PBZ-024 | MOV-13 | completed | unit test_void_vs_recovery (76/0); player_probe embedding checks; ENet pair: host-only block -> technical recovery 'stuck in geometry' (no elimination), fall -> void elimination on both sides; full ENet regression 28/29 + test_map fixed (pre-existing since PBZ-014, bisected), map_probe 0 failures | `bdc780d` | Void/ring-out boundaries and notices in real arenas (human playtest) |
| PBZ-026 | M02 | PBZ-025 | NET-10, NET-12 | completed | NET-10/NET-12: host jump mirror with verified ground contact (footprint query), rise envelope only from paid jumps/impulses/pads/standing climbs; slide flag; dev-only --net-impair (lag, jitter, loss, reordering; peer-bound). Unit test_jump_accounting + test_net_impairment (78/0); player_probe footprint; ENet pair fly hack corrected, legit flows uncorrected, impaired pairs PASS; movement soak 8 players 60 s and 8 players 40 s at 80±30 ms/5 % and 4 players at 150±60 ms/10 %: 0 corrections/recoveries/pending, 56 views agree; full ENet regression 30/30 | `bcfe480` | Movement and knockback sync over real EOS between computers, 2-8 players (human playtest); real internet latency |
| PBZ-027 | M02 | PBZ-026 | CMB-09, UI-06 | completed | CMB-09/UI-06: StickmanProportions (head r 0.32 largest, thin limbs, gloves, boots) shared by StickmanHitboxes (14 analytic capsules from replicated transform/crouch/pitch; swept sphere test, head/body classification, no tunnelling) and the graybox stickman rig. Unit test_stickman_hitboxes (79/0); player_probe visible vs hit volumes <= 0.008 m standing/aimed/crouched; arena 36/0; ENet app pair PASS; capture reviewed | `0070a83` | Headshot balance with the 0.64 m head and hit fairness under real latency (human playtest); final character model PBZ-133 |
| PBZ-028 | M02 | PBZ-027 | UI-06 | completed | UI-06: Red Team/Blue Team with team colour override on characters and nameplates, FFA own colours, nameplate default all/hidden behind geometry/25 m plus player setting gameplay/nameplates (live). Unit test_pbz_identity_config + test_nameplates (80/0); full ENet regression 30/30 (groups role adapted to exercise own colours); capture of red/blue stickmen reviewed. M02 checkpoint recorded | `531c3be` | Team colour and nameplate readability in real arenas and under auras; nameplate setting use (human playtest) |
| PBZ-029 | M03 | PBZ-028 | EQ-01 | completed | EQ-01: Loadout derived from per-player upgrade levels (starting marker 1/s, gravity hopper 50, CO2 50, stock barrel; effective rate = min(marker, feed); tiers clamped); Builds autoload: host-authoritative, sanitized, per-player replication, recovery section builds. Unit test_loadout + test_builds (82/0); ENet impaired 4-player soak with replicated builds PASS; migration group with builds through transfer and host crash PASS; ENet play pair PASS | `bd2590d` | None |
| PBZ-030 | M03 | PBZ-029 | EQ-02 | completed | EQ-02: fire action (LMB/RT, held) through the input registry; MarkerTrigger automatic fire at the loadout's effective rate stamped in host time (HostClock from heartbeat pings); Markers host validation (ShotClock: order, clock window, spacing >= interval; aim/origin plausibility; flood budget), refusals reported; section markers. Unit 87/0 (5 new tests); ENet fire pair PASS plain and impaired (80+-30 ms, 5 % loss): exact spacing at 1/5/20 shots/s, tapping not faster, 9 forged requests refused; app pair PASS | `013f675` | Trigger feel with mouse and controller; real-EOS latency (human playtest) |
| PBZ-031 | M03 | PBZ-030 | EQ-02, EQ-03 | completed | EQ-02/EQ-03: hopper capacity 50/100/200 independent of the feed ceiling; MarkerAmmo on host (authoritative, EMPTY refusal) and owner (prediction with pending log, acknowledgements and replay); refills at match start, respawn, capacity change; section marker_ammo. Unit 89/0 (42 combinations, ammo model/replay); ENet fire pair exactly 50/100/200 shots, no correction, empty forged shot refused, PASS plain and impaired; migration group ammo through transfer and crash PASS | `0f6dc30` | None |
| PBZ-032 | M03 | PBZ-031 | EQ-06 | completed | EQ-06: gas tank 50/100/200 by build in MarkerAmmo; one paintball and one gas per shot, no shot without either (EMPTY/NO_GAS), host-authoritative with owner prediction; capacity changes and respawn fill both. Unit 89/0; ENet fire pair gas50/gas100 exact counts and leftovers, forged NO_GAS refused, plain and impaired PASS; migration PASS | `022565c` | None |
| PBZ-033 | M03 | PBZ-032 | EQ-03, EQ-05 | completed | EQ-03/EQ-05: reload (R / controller Y, Combat) with unlimited reserve; durations 1/1.5/2 s by hopper, shortened by Reload Speed; one reload at a time (repeat presses and full hopper ignored), firing continues during it, gas untouched, refill cancels; completion applied lazily at event stamps on owner and host; host checks reload requests (sequence, clock window, back-dating bounded by RTT + margin); recovery carries time left. Unit 90/0; ENet fire pair reload phase PASS plain and impaired; migration PASS | `a655308` | Reload feel and pod animation (human playtest, presentation in art tasks) |
| PBZ-034 | M03 | PBZ-033 | EQ-04, EQ-05 | completed | EQ-04/EQ-05: one accounting function (Markers.apply_event) for host authority, owner prediction (on a copy, kept only for sent events) and replay; refill is a cut in host time (in-flight earlier events refused BEFORE_REFILL, left out of replay); firing, reloading and movement combine freely. Unit 92/0 incl. 200-session interleaving fuzz and refill cut; ENet fire pair (move/dodge/jump during reload, refill race) PASS plain and impaired; migration PASS | `5dbb424` | None |
| PBZ-035 | M03 | PBZ-034 | EQ-07 | completed | EQ-07: touching the own spawn refill zone restores gas to full at once (no key/wait), hopper and reload untouched; owner-detected, host-validated gas event in the ammunition log (zone + tolerance, NOT_IN_ZONE), applied in sequence order; full tank sends nothing (idempotent), topped up while inside; MatchWorld zone queries. Unit 93/0; arena_probe 37/0; ENet fire pair gas zone PASS plain and impaired; migration PASS | `b23b82c` | Refill feel at spawn (human playtest) |
| PBZ-036 | M03 | PBZ-035 | EQ-08 | completed | EQ-08: CO2 shots emit pooled, bounded vapour puffs (VaporCloud, presentation only, aim never reads it); compressed air emits none and the conversion keeps capacity and current ammunition; placeholder first-person cloud (PBZ-136 final); F3 propellant/vapour. Unit 94/0; ENet fire pair (air phase, vapour peaks, no spread) PASS plain and impaired; screenshot reviewed | `8bd8757` | Vapour obstruction feel (human playtest) |
| PBZ-037 | M03 | PBZ-036 | EQ-09 | completed | EQ-09: barrel tiers set launch speed 24-60 m/s along the exact aim (no spread) and effective range 12-30 m through one closed-form Ballistics model (constant gravity x arena multiplier); host derives the shot velocity from its build copy. Unit 95/0 (monotonic range per tier at all gravities/elevations, BALANCE.md examples); ENet fire pair barrel phase 60 m/s identical velocities PASS plain and impaired | (this commit) | Visible barrel length per tier (PBZ-133); range feel (human playtest) |
| PBZ-178 | M03 | PBZ-037 | CMB-06, CMB-20, NET-12 | pending | — | — | — |
| PBZ-038 | M03 | PBZ-178 | CMB-08 | pending | — | — | — |
| PBZ-039 | M03 | PBZ-038 | CMB-09 | pending | — | — | — |
| PBZ-040 | M03 | PBZ-039 | CMB-06, CMB-20 | pending | — | — | — |
| PBZ-041 | M03 | PBZ-040 | CMB-01 | pending | — | — | — |
| PBZ-042 | M03 | PBZ-041 | CMB-02, CMB-03 | pending | — | — | — |
| PBZ-043 | M03 | PBZ-042 | CMB-04, CMB-05 | pending | — | — | — |
| PBZ-044 | M03 | PBZ-043 | CMB-07 | pending | — | — | — |
| PBZ-045 | M03 | PBZ-044 | CMB-10, CMB-11 | pending | — | — | — |
| PBZ-046 | M03 | PBZ-045 | CMB-12 | pending | — | — | — |
| PBZ-047 | M03 | PBZ-046 | CMB-13 | pending | — | — | — |
| PBZ-048 | M03 | PBZ-047 | CMB-14 | pending | — | — | — |
| PBZ-049 | M03 | PBZ-048 | CMB-15, CMB-16, CMB-17 | pending | — | — | — |
| PBZ-050 | M03 | PBZ-049 | CMB-19, SCORE-01 | pending | — | — | — |
| PBZ-051 | M04 | PBZ-050 | SES-01, SES-02 | pending | — | — | — |
| PBZ-179 | M04 | PBZ-051 | SES-02, GEN-15, GEN-17, NET-06 | pending | — | — | — |
| PBZ-052 | M04 | PBZ-179 | SES-01, EQ-01 | pending | — | — | — |
| PBZ-053 | M04 | PBZ-052 | SES-04 | pending | — | — | — |
| PBZ-054 | M04 | PBZ-053 | EQ-10, SES-04 | pending | — | — | — |
| PBZ-055 | M04 | PBZ-054 | SES-05, SES-06 | pending | — | — | — |
| PBZ-056 | M04 | PBZ-055 | SCORE-01, SES-02 | pending | — | — | — |
| PBZ-057 | M04 | PBZ-056 | SCORE-01, UI-05 | pending | — | — | — |
| PBZ-058 | M04 | PBZ-057 | SCORE-02, SCORE-03, SCORE-04 | pending | — | — | — |
| PBZ-059 | M04 | PBZ-058 | SES-03, CMB-19 | pending | — | — | — |
| PBZ-060 | M04 | PBZ-059 | ECO-01, ECO-02 | pending | — | — | — |
| PBZ-061 | M04 | PBZ-060 | ECO-07 | pending | — | — | — |
| PBZ-062 | M04 | PBZ-061 | ECO-03, ECO-04, ECO-05 | pending | — | — | — |
| PBZ-063 | M04 | PBZ-062 | ECO-10, EQ-11 | pending | — | — | — |
| PBZ-064 | M04 | PBZ-063 | ECO-09, MOV-12 | pending | — | — | — |
| PBZ-065 | M04 | PBZ-064 | EQ-10, ECO-09 | pending | — | — | — |
| PBZ-066 | M04 | PBZ-065 | ECO-07, ECO-10 | pending | — | — | — |
| PBZ-067 | M04 | PBZ-066 | ECO-08 | pending | — | — | — |
| PBZ-068 | M04 | PBZ-067 | SES-07 | pending | — | — | — |
| PBZ-069 | M04 | PBZ-068 | SES-08 | pending | — | — | — |
| PBZ-070 | M04 | PBZ-069 | SES-09, ECO-12 | pending | — | — | — |
| PBZ-072 | M04 | PBZ-070 | SES-11, ECO-12 | pending | — | — | — |
| PBZ-073 | M04 | PBZ-072 | NET-08, NET-09, ECO-06 | pending | — | — | — |
| PBZ-074 | M05 | PBZ-073 | GEN-01, GEN-03 | pending | — | — | — |
| PBZ-075 | M05 | PBZ-074 | GEN-01 | pending | — | — | — |
| PBZ-076 | M05 | PBZ-075 | GEN-04 | pending | — | — | — |
| PBZ-077 | M05 | PBZ-076 | GEN-02, GEN-06 | pending | — | — | — |
| PBZ-078 | M05 | PBZ-077 | GEN-06 | pending | — | — | — |
| PBZ-079 | M05 | PBZ-078 | GEN-06 | pending | — | — | — |
| PBZ-080 | M05 | PBZ-079 | GEN-06, GEN-11 | pending | — | — | — |
| PBZ-081 | M05 | PBZ-080 | GEN-06, GEN-11 | pending | — | — | — |
| PBZ-082 | M05 | PBZ-081 | GEN-06 | pending | — | — | — |
| PBZ-083 | M05 | PBZ-082 | GEN-06 | pending | — | — | — |
| PBZ-084 | M05 | PBZ-083 | GEN-05, CMB-16 | pending | — | — | — |
| PBZ-085 | M05 | PBZ-084 | GEN-05, EQ-07 | pending | — | — | — |
| PBZ-086 | M05 | PBZ-085 | GEN-05, GEN-11 | pending | — | — | — |
| PBZ-087 | M05 | PBZ-086 | GEN-04 | pending | — | — | — |
| PBZ-088 | M05 | PBZ-087 | GEN-15 | pending | — | — | — |
| PBZ-089 | M05 | PBZ-088 | GEN-01, GEN-14, GEN-17 | pending | — | — | — |
| PBZ-090 | M05 | PBZ-089 | GEN-03 | pending | — | — | — |
| PBZ-091 | M05 | PBZ-090 | GEN-03 | pending | — | — | — |
| PBZ-092 | M05 | PBZ-091 | GEN-03, GEN-15 | pending | — | — | — |
| PBZ-071 | M05 | PBZ-092 | SES-10 | pending | — | — | — |
| PBZ-093 | M06 | PBZ-071 | GEN-07, MOV-10 | pending | — | — | — |
| PBZ-094 | M06 | PBZ-093 | GEN-08, MOV-10 | pending | — | — | — |
| PBZ-095 | M06 | PBZ-094 | GEN-08, MOV-10 | pending | — | — | — |
| PBZ-096 | M06 | PBZ-095 | GEN-08, MOV-10 | pending | — | — | — |
| PBZ-097 | M06 | PBZ-096 | GEN-09 | pending | — | — | — |
| PBZ-098 | M06 | PBZ-097 | GEN-09 | pending | — | — | — |
| PBZ-099 | M06 | PBZ-098 | CMB-15, GEN-08 | pending | — | — | — |
| PBZ-100 | M06 | PBZ-099 | GEN-10 | pending | — | — | — |
| PBZ-101 | M06 | PBZ-100 | GEN-10 | pending | — | — | — |
| PBZ-102 | M06 | PBZ-101 | GEN-10, CMB-14 | pending | — | — | — |
| PBZ-103 | M06 | PBZ-102 | GEN-10, PERF-02 | pending | — | — | — |
| PBZ-104 | M06 | PBZ-103 | GEN-05, GEN-10 | pending | — | — | — |
| PBZ-105 | M06 | PBZ-104 | GEN-12, OBJ-01 | pending | — | — | — |
| PBZ-106 | M06 | PBZ-105 | OBJ-02, OBJ-03 | pending | — | — | — |
| PBZ-107 | M06 | PBZ-106 | OBJ-04 | pending | — | — | — |
| PBZ-108 | M06 | PBZ-107 | CMB-18 | pending | — | — | — |
| PBZ-109 | M06 | PBZ-108 | GEN-11, ECO-02 | pending | — | — | — |
| PBZ-110 | M06 | PBZ-109 | ECO-07, GEN-11 | pending | — | — | — |
| PBZ-111 | M06 | PBZ-110 | GEN-14, GEN-15 | pending | — | — | — |
| PBZ-112 | M07 | PBZ-111 | NET-03, NET-06 | pending | — | — | — |
| PBZ-113 | M07 | PBZ-112 | NET-03, ECO-11 | pending | — | — | — |
| PBZ-114 | M07 | PBZ-113 | GEN-14, NET-06 | pending | — | — | — |
| PBZ-115 | M07 | PBZ-114 | NET-06, NET-07 | pending | — | — | — |
| PBZ-116 | M07 | PBZ-115 | NET-04 | pending | — | — | — |
| PBZ-117 | M07 | PBZ-116 | NET-05, NET-06, NET-07 | pending | — | — | — |
| PBZ-118 | M07 | PBZ-117 | NET-11 | pending | — | — | — |
| PBZ-119 | M07 | PBZ-118 | NET-12, CMB-20 | pending | — | — | — |
| PBZ-120 | M07 | PBZ-119 | ECO-11, CMB-19 | pending | — | — | — |
| PBZ-121 | M07 | PBZ-120 | NET-09 | pending | — | — | — |
| PBZ-122 | M07 | PBZ-121 | NET-14, SES-11 | pending | — | — | — |
| PBZ-123 | M07 | PBZ-122 | NET-13 | pending | — | — | — |
| PBZ-124 | M08 | PBZ-123 | UI-01 | pending | — | — | — |
| PBZ-125 | M08 | PBZ-124 | UI-01, UI-10 | pending | — | — | — |
| PBZ-126 | M08 | PBZ-125 | UI-01, UI-03 | pending | — | — | — |
| PBZ-127 | M08 | PBZ-126 | UI-01, UI-12, SES-12 | pending | — | — | — |
| PBZ-128 | M08 | PBZ-127 | UI-01, NET-08 | pending | — | — | — |
| PBZ-129 | M08 | PBZ-128 | UI-01, ECO-08 | pending | — | — | — |
| PBZ-130 | M08 | PBZ-129 | UI-04 | pending | — | — | — |
| PBZ-131 | M08 | PBZ-130 | UI-05 | pending | — | — | — |
| PBZ-132 | M08 | PBZ-131 | UI-07 | pending | — | — | — |
| PBZ-133 | M08 | PBZ-132 | UI-06 | pending | — | — | — |
| PBZ-134 | M08 | PBZ-133 | UI-06, UI-08 | pending | — | — | — |
| PBZ-135 | M08 | PBZ-134 | UI-08, EQ-04 | pending | — | — | — |
| PBZ-136 | M08 | PBZ-135 | UI-08, EQ-08 | pending | — | — | — |
| PBZ-137 | M08 | PBZ-136 | GEN-16, PERF-03 | pending | — | — | — |
| PBZ-180 | M08 | PBZ-137 | GEN-06, GEN-08, PERF-03 | pending | — | — | — |
| PBZ-138 | M08 | PBZ-180 | GEN-13, GEN-17 | pending | — | — | — |
| PBZ-139 | M08 | PBZ-138 | SES-04, SES-05 | pending | — | — | — |
| PBZ-140 | M08 | PBZ-139 | UI-11, SES-07 | pending | — | — | — |
| PBZ-141 | M08 | PBZ-140 | UI-11, GEN-03 | pending | — | — | — |
| PBZ-142 | M08 | PBZ-141 | UI-02, UI-03, MOV-14 | pending | — | — | — |
| PBZ-143 | M08 | PBZ-142 | UI-06 | pending | — | — | — |
| PBZ-144 | M09 | PBZ-143 | UI-09 | pending | — | — | — |
| PBZ-145 | M09 | PBZ-144 | UI-09 | pending | — | — | — |
| PBZ-146 | M09 | PBZ-145 | UI-09, UI-08 | pending | — | — | — |
| PBZ-147 | M09 | PBZ-146 | UI-09 | pending | — | — | — |
| PBZ-148 | M09 | PBZ-147 | UI-05, UI-09 | pending | — | — | — |
| PBZ-149 | M09 | PBZ-148 | UI-05, UI-07, UI-09 | pending | — | — | — |
| PBZ-150 | M09 | PBZ-149 | UI-09, UI-12 | pending | — | — | — |
| PBZ-151 | M09 | PBZ-150 | UI-10, NET-06 | pending | — | — | — |
| PBZ-152 | M10 | PBZ-151 | DEV-01 | pending | — | — | — |
| PBZ-153 | M10 | PBZ-152 | DEV-02 | pending | — | — | — |
| PBZ-154 | M10 | PBZ-153 | DEV-03, GEN-05 | pending | — | — | — |
| PBZ-155 | M10 | PBZ-154 | DEV-03 | pending | — | — | — |
| PBZ-156 | M10 | PBZ-155 | DEV-03, DEV-04 | pending | — | — | — |
| PBZ-157 | M10 | PBZ-156 | PERF-07, GEN-01, GEN-04 | pending | — | — | — |
| PBZ-158 | M10 | PBZ-157 | PERF-01, EQ-12, GEN-16 | pending | — | — | — |
| PBZ-159 | M10 | PBZ-158 | PERF-02, PERF-03 | pending | — | — | — |
| PBZ-160 | M10 | PBZ-159 | PERF-04 | pending | — | — | — |
| PBZ-161 | M10 | PBZ-160 | PERF-05, MOV-12 | pending | — | — | — |
| PBZ-162 | M10 | PBZ-161 | ECO-01, PERF-07 | pending | — | — | — |
| PBZ-163 | M10 | PBZ-162 | PERF-06 | pending | — | — | — |
| PBZ-164 | M11 | PBZ-163 | BASE-05 | pending | — | — | — |
| PBZ-165 | M11 | PBZ-164 | CMB-20, MOV-14, EQ-12 | pending | — | — | — |
| PBZ-166 | M11 | PBZ-165 | SES-07, SES-08, SES-09, GEN-15, GEN-17, ECO-11 | pending | — | — | — |
| PBZ-167 | M11 | PBZ-166 | NET-05, NET-06, NET-07, NET-10, NET-11, NET-12 | pending | — | — | — |
| PBZ-168 | M11 | PBZ-167 | UI-01, UI-12, PERF-04 | pending | — | — | — |
| PBZ-169 | M11 | PBZ-168 | BASE-04 | pending | — | — | — |
| PBZ-170 | M11 | PBZ-169 | NET-16, REL-05 | pending | — | — | — |
| PBZ-171 | M11 | PBZ-170 | REL-01 | pending | — | — | — |
| PBZ-172 | M11 | PBZ-171 | REL-02, NET-16 | pending | — | — | — |
| PBZ-173 | M11 | PBZ-172 | REL-03 | pending | — | — | — |
| PBZ-174 | M11 | PBZ-173 | REL-04 | pending | — | — | — |
| PBZ-175 | M11 | PBZ-174 | REL-04, REL-05 | pending | — | — | — |

Retired IDs (completed by PBZ-00 before the run, outside the denominator): PBZ-002 (inherited inventory, architecture/networking reconciliation), PBZ-004 (product identity), PBZ-007 (export identity). Evidence: `docs/run/PREPARATION.md`.

## Scope changes

| Date | Old → new denominator | Change | Reason | Authorization |
| --- | --- | --- | --- | --- |
| 2026-12-07 | 175 → 176 | Retired PBZ-002, PBZ-004, PBZ-007; added PBZ-176 to PBZ-179; moved PBZ-071 after PBZ-092; reworded scopes (ROADMAP.md §16) | PBZ-00 reconciliation with the verified MFT v1.1.0 architecture | Approved by the owner, 2026-12-07 ("Approve revision 2") |
| 2026-12-07 | 176 → 176 (unchanged) | Reworded PBZ-049 (stable-ground attribution clearing), PBZ-110 (one-time loot, no respawn) and PBZ-140 (lightweight final awards section); no task added or removed (ROADMAP.md §16) | Owner design decisions on the remaining GAME.md §17 defaults | Owner design approval, 2026-12-07 (`docs/run/PREPARATION.md` §8) |
| 2026-12-07 | 176 → 177 | Added PBZ-180 (environment art pass, M08); reworded PBZ-001, PBZ-083, PBZ-124, PBZ-133, PBZ-134, PBZ-135, PBZ-138 (now after PBZ-180, adds GEN-17), PBZ-141, PBZ-147, PBZ-148, PBZ-149, PBZ-164 (ROADMAP.md §16) | Owner's final artistic direction: finished generated environments and complete art, interface, effects and audio coverage | Owner art direction, 2026-12-07 (documented correction permitted by the owner; `docs/run/PREPARATION.md` §9) |

## Focused test results

PBZ-00 initialization checks (not run progress): `docs/run/PREPARATION.md` "Validation". `<godot>` = Godot 4.7.2 mono console.

| Task | Case | Command | Result |
| --- | --- | --- | --- |
| PBZ-001 | BASE-01 | `git fetch`; `main` = `origin/main` = `f4b4fd0`; `git merge-base --is-ancestor 52fa40c HEAD` | PASS |
| PBZ-001 | BASE-03 | `<godot> --headless --path . -s res://tests/core_config_test.gd` | PASS |
| PBZ-001 | BASE-03 | unit `--only=pbz_application_isolation` | PASS (1 test, 0 failures) |
| PBZ-001 | BASE-01/REL-01 | `tools\export_windows.ps1 -Godot <godot>` (signed-in build, credentials never printed) | PASS: Export OK, every dependency available on clean Windows; `PBZ.pck` contains no `concept_art` entry |
| PBZ-001 | REL-02 | `build\windows\PBZ.exe --headless -- --profile=dev7 --smoke-exit=3` | PASS: exit 0, "Starting Painting Ball Z 0.0.1 · protocol 5" |
| PBZ-005 | NET-15 | `<godot> --headless --path . res://tests/probes/eos_lobby_probe.tscn -- --profile=dev1` (real EOS, one identity) | PASS: 20 checks |
| PBZ-006 | BASE-04 | compile probe; unit tests; settings probe `--set`/`--check` (dev6) | PASS: 147 files 0 failed; 52 tests 0 failures; settings persisted |
| PBZ-006 | BASE-04/NET-01 | `bash tests/e2e/run_pair.sh <godot> <dir> client --provider=enet --e2e-with-app`; `... host_play:client_play --provider=enet --e2e-with-app` | PASS (ENet development transport, not EOS) |
| PBZ-008 | NET-02/NET-03 | unit `--only=pbz_no_late_join`, `--only=admission_rules`; `run_pair.sh ... client --provider=enet --e2e-with-app` | PASS |
| PBZ-009 | BASE-05/NET-13 | unit (53), compile (147), settings probe `--set`/`--check` dev6 | PASS: 0 failures; push_to_talk absent, settings persisted |
| PBZ-009 | NET-13/NET-02 | ENet `run_pair.sh` admin, gameplay_ui (`--e2e-with-app`), devkeys (`--dev-tools`); `run_group.sh` vote, recovery (`client_recover,client_cancel_recover --reservation-sec=30`) | PASS (ENet, not EOS); admin client: no voice transport, no microphone request |
| PBZ-010 | BASE-05 | compile (146, roots incl. `tests/fixtures`), unit (53), core config (protocol 6), `player_probe`, `map_probe`, `acoustics_probe` (fixture map) | PASS: 0 failures; no sprint/stamina/third-person paths left |
| PBZ-010 | BASE-05/NET-02/NET-03 | ENet `run_pair.sh` objects, gameplay_ui (`--e2e-with-app`), admin; `run_group.sh` recovery, capacity (host + 3), migration (`--reservation-sec=8`) | PASS (ENet, not EOS); migration first failed on a leftover voice step (made conditional on `voice_enabled`, rerun PASS) |
| PBZ-011 | MOV-12/EQ-11 (foundation) | unit (57, incl. `test_balance_fixed_rules`, `_formulas`, `_extremes_and_refusals`, `_validation_and_identity`), compile (151), core config; ENet `host_play:client_play --e2e-with-app` | PASS; full MOV-12 stress (PBZ-026) and EQ-11 shop requests (M04) verified by their tasks |
| PBZ-012 | NET-03/NET-05 (identifiers) | unit (60, incl. `test_game_ids`, `test_game_state_system`, `test_wire_validators`), compile (155); ENet migration group (transfer, follower replication, successor crash: round/lives/event serial kept, event ids skip ahead) and recovery group | PASS (ENet, not EOS); first migration run failed on a test race (follower checked after the successor's next round), sequenced with a mark, rerun PASS |
| PBZ-177 | SES-01, NET-01 (lobby match configuration) | unit (62, incl. `test_match_options_wire`, `test_match_setup_host`), compile (157); ENet session pair (lone host refused, FFA set/normalized/replicated, client refused, locked in match), gameplay pair with app, admin pair, migration group (options through transfer and crash migration); windowed `ui_layout_probe` (133 screens, lobby row at every aspect) | PASS (ENet, not EOS); lobby controls with mouse/controller and a real EOS FFA lobby: HUMAN TEST REQUIRED |
| PBZ-013 | DEV-04 (automated clients and targets) | unit (63, `test_automation_fixtures`: pattern determinism and bounds, release-build refusal, scripted-input driving, target motion/velocity/head and body rays, hit records, no shipped script names the fixtures, export excludes `tests/`), compile (160); ENet group `host_auto client_auto×3` (each client's character travels ≥ 3 m in the host's view through the ordinary sync; strafing target matches its pattern; rays find body and head) | PASS (ENet, synthetic clients). First group run: target position one tick behind (`sync_to_physics`) → turned off, rerun PASS. One later run: all three clients reported an ENet connect timeout within the same second as connecting; immediate rerun PASS, not reproduced (watch in the final regression) |
| PBZ-176 | MOV-07, MOV-09, EQ-07 (arena geometry; behaviour tested by those tasks) | `arena_probe` 31/31 (bounds, 8 spawn slots on ground/clear/facing centre/in refill zone, slopes 10/20/30/40/20/20° measured by rays, heights, gaps 2–6 m, base-movement access from every spawn); ENet `host_play:client_play` with and without the app on the arena (log: `Loading the match scene res://world/graybox/graybox_arena.tscn`), automation group (2 clients), objects/admin pairs and migration group on the test map through the override; windowed `input_gate_probe` 43/43 (test-map signs; its stale push-to-talk/microphone checks from before PBZ-009 now gated on `Product.voice_enabled()`, plus a no-Voice-tab check); `map_probe` 0 failures; unit 63/0, compile 169/0; export to scratch: `PBZ.pck` contains `world/graybox/graybox_arena` and no `tests/` fixtures or `concept_art/`, exported `--smoke-exit` exit 0; one arena screenshot reviewed | PASS (ENet, not EOS). First probe run: walk limit too short at inherited speed (10 s) → 20 s / 10 m centre area; the input-gate probe had 9 stale voice failures since PBZ-009 (never rerun then), fixed here |
| PBZ-014 | MOV-01 (values, diagonal, analog, look) | `player_probe` (walk and diagonal 8.00 m/s, half stick 4.00 m/s, full speed after 0.150 s vs 0.145 s expected, footsteps ≈ 6.7 in 2 s, jump 1.85 m vs 1.78 m within discrete-step tolerance, single jump, crouch 5.00 m/s, low ceiling, stairs, 30° walkable, 60° not, wall; course walks distance-based), unit `test_movement_stats` (64/0), compile 170/0; ENet `host_play:client_play` with and without the app (host speed-hack correction with the new limits) | PASS (ENet, not EOS). First probe runs: course walks overshot at 8 m/s → distance-based walks; slope check measured while braking → settles 20 frames. Found before the pair: the host check's local `stats` shadowed the sync counters (`stats.corrections`) → renamed `move` |
| PBZ-015 | MOV-02, MOV-14 (input part) | unit `test_dodge_input` (Shift and LB defaults, Movement group, no conflicting bindings, no sprint action; eight keyboard directions of length 1, stick angle at partial deflection, forward below 0.1 deflection; one activation per press; press ignored while gameplay input is blocked; world direction under view yaw), `player_probe` "dodge request" (right with input, forward when idle), unit 66/0, compile 170/0 | PASS (headless). Active-device switching and rebinding stay covered by the inherited controls tests; human check of LB/Shift feel pending |
| PBZ-016 | MOV-03, MOV-04, MOV-06 (dodge part) | unit `test_dodge_charges` + `test_player_state_codec` (67/0); `player_probe`: impulse 9.00 m/s from standstill, exhausted charge refused, distance 2.65 m, recovery 2.03 s, straight = diagonal 9.92 m/s, minimum interval, three charges and fourth refused, sequential recovery 2.00 s apart, air dodge, landing does not refill; ENet `host_play:client_play` with and without the app (dodge replicated without correction; three dodges forced past one charge corrected, then the inherited speed hack); recovery and migration groups (snapshot carries charges) | PASS (ENet, not EOS). Recovery-bar HUD comes with M08 |
| PBZ-017 | MOV-05 | unit `test_jump_charges` (68/0 full); `player_probe`: triple jump on the ground, three jumps and a fourth refused (peak 4.67 m), landing restores 3, walking off the 1 m landing leaves 2 (one air jump, vy 7.40 after 3 frames), single-jump build cannot jump after walking off, wall contact in the air never restores; ENet `host_play:client_play` | PASS (headless/ENet) |
| PBZ-018 | MOV-06 | unit `test_air_control` (steering keeps/turns/slows momentum, never creates speed above the gait, analog target; host envelope rules) and updated `test_dodge_charges`; `player_probe`: air momentum 8.00 → 8.00 m/s without input, opposing input 5.00 m/s, ground braking after landing, jump → dodge → air jump → dodge → steer in one arc (+2 jumps, +2 dodges); `arena_probe` 31/0; ENet `host_play:client_play` with and without the app (air dodge 7.75 m accepted, ground dodge accepted, forced dodges and speed hack corrected), automation group (3 clients), capacity group (3 clients, 60 s soak) | PASS (ENet, not EOS) |
| PBZ-019 | MOV-07 (downhill part) | unit `test_slide_acceleration` (70/0 full); `player_probe` with new 5°/15° lanes: standing on 30° does not slide, crouched slide down 30° 11.10 m/s at the bottom (expected 11.17), 15° 4.66 m/s after 1 s (expected 4.66), 5° none, crouch-walking uphill not a slide; `arena_probe` 32/0 (host floor ray on flat floor and every slope); ENet `host_play:client_play` | PASS (headless/ENet) |
| PBZ-020 | MOV-07 (flat part), MOV-08 | `player_probe`: slide momentum kept on flat ground with crouch held (11.70 → 11.70 m/s over 1.5 s), release ends retention (0.00 m/s after 0.5 s), slide → jump (crouch held) → air dodge → land crouched keeps 16.53 m/s over 0.5 s, release after the chain brakes; unit 70/0; ENet `host_play:client_play` | PASS (headless/ENet) |
| PBZ-021 | MOV-09 | unit `test_bunny_hop`; `player_probe`: timely hops keep 95 % per hop (15.92 → 12.96 m/s over five hops), twelve hops holding forward decay 5 % per hop (17.00 → 9.19), hopping from the gait stays at 8.00 m/s, a late jump after the window has braked (0.00 m/s); unit 71/0; arena probe 32/0; ENet `host_play:client_play` PASS | PASS (headless/ENet) |
| PBZ-022 | MOV-10 | unit `test_environment_interfaces`; `player_probe`: ice stop 2.67 m from 8 m/s (expected 2.74, concrete 0.49), water gait 5.20 m/s, crouched dodge in water 8.45 → 4.41 after 0.5 s (expected 4.41), three swim jumps, sink limited to 4.00 m/s, wind 7.33 m/s after 0.92 s airborne (standing 0.13), fan apex 4.07 m (expected 4.00), one pad launch, landing −14.49 m (expected −14.40), gravity × 0.1/1/2.5 apex 17.85/1.85/0.78 m and air time 8.92/0.92/0.38 s; `arena_probe` 36/0 (graybox features, sampling, host pad search, pad walk-on); unit 72/0; ENet `host_play:client_play` PASS (pad flight 6.6 m, no correction); ENet automation group 4/4 PASS | PASS (headless/ENet) |
| PBZ-023 | MOV-11 | unit `test_player_carry`; `player_probe` with a proxy-driven second character: blocks at 0.601 m, stands on a crouched head (1.15 m) and is lifted to 1.80 m, carried 4 m walking (offset unchanged) and through a 17 m/s burst moved on process frames (drift 0.01 m), boost from the apex 5.42 m (expected 5.36), jumps 1.85 m and stands up under a rider, overlap separates to 0.60 m; unit 73/0; arena 36/0; ENet `host_play:client_play`: client placed on the host's head rides a walk with a dodge, offset 0.00 m, no correction (first ENet runs failed: rider pumped off the round head → flat head plate); ENet capacity soak (4 instances, 60 s) | PASS (headless/ENet) |
| PBZ-024 | MOV-12 | unit `test_impulse_bounds` (BALANCE.md §4 table, invalid directions, finite and inside the envelope at levels up to 2·10⁹, resistance never immune, absurd speed levels finite), `test_impulse_credit` (credit once in order, unchanged/unknown ack, wrap, expiry), codec byte 37; unit 75/0; `player_probe`: grounded push 1.49 m, input recovery, upward 2.86 m, downward stays grounded, air push kept 6.00 m/s, extreme impulses clamped 60 → 100 m/s with diagnostics, 100 m/s into a 10 cm wall and onto a 10 cm slab without passing, nonfinite ignored, 500 m/s limited, absurd speed level 100 m/s; arena 36/0; ENet `host_play:client_play`: 11 host impulses (one 4/7 m/s, ten alternating 5 m/s at 20/s) applied and acknowledged, none pending, no correction; automation group and capacity soak (4 instances) | PASS (headless/ENet) |
| PBZ-025 | MOV-13 | unit `test_void_vs_recovery` (zones: inside, below, beside, open sky, nonfinite, beyond 10 km; props box unchanged; stuck and malformed-state timers); unit 76/0; `player_probe` embedding checks (floor, 30° slope, stair step, against a wall, crouched under the low ceiling not embedded; inside a wall and a 10 cm wall embedded); ENet `host_play:client_play`: block only on the host where the client stands → technical recovery "stuck in geometry" after 1.5 s on both sides (recoveries +1, no elimination), then a fall below the arena → void elimination on both sides (`player_eliminated(void)`, void eliminations +1, recoveries unchanged), back at spawn; full ENet regression (29 entries): 28 PASS, `test_map` FAIL → bisected to PBZ-014 (pre-existing, see M01 correction), map probe adapted, 0 failures | PASS (headless/ENet) |
| PBZ-026 | NET-10, NET-12 | unit `test_jump_accounting` (refill on verified contact, coyote lapse, paid/unpaid jumps, forced counters, wrap, first state), `test_net_impairment` (delay, jitter, loss and reordering of unreliable messages only, reliable order, bounded queue, off by default), codec slide flag; unit 78/0, compile 180/0; `player_probe` host ground footprint; ENet `host_play:client_play`: six forced air jumps (fly hack) corrected, legitimate pads/air dodges/carries/11 knockbacks uncorrected, also impaired 80±30 ms/5 % and 150±60 ms/10 %; movement soak (`host_move` + `client_move`, Move Speed 3, Extra Jump 2, Dodge Charges 2, knockback every 0.5 s): 4 players 20 s, 8 players 60 s (120 knockbacks), 8 players 40 s at 80±30 ms/5 % (two runs), 4 players 30 s at 150±60 ms/10 %: 0 corrections, 0 recoveries, 0 pending impulses, all views at rest agree (56 views, worst 0.000 m); first impaired 8-player run: one client exit 139 during the teardown host change (see Known issues); full ENet regression 30/30 PASS (adds the `movement` entry: 4 players, 30 s, 80±30 ms, 5 %) | PASS (ENet, one PC; real EOS between computers HUMAN TEST REQUIRED) |
| PBZ-027 | CMB-09, UI-06 | unit `test_stickman_hitboxes` (head largest, volumes span ground to standing height, head edge ±1 cm, torso/thin arm/shin/glove classification, 1000 m/s step through a 3.5 cm shin, misses between legs and over head, first volume wins, start inside, crouch drop and lean, arms follow pitch to the limit, yaw/position, determinism, invalid input); unit 79/0, compile 183/0; `player_probe` visible stickman vs hit volumes (head 0.003, hands 0.008, ankles 0.001 m; aimed 0.007 m; crouched 0.004 m), 0 failures; arena probe 36/0; ENet `host_play:client_play --e2e-with-app` PASS; `character_shot --tp` capture reviewed | PASS (subjective look and headshot balance: human playtest) |
| PBZ-028 | UI-06 | unit `test_pbz_identity_config` (Red Team/Blue Team colours, override, eight sheet colours, nameplate defaults all/25 m/occlusion, player setting applied at once and at next load), `test_nameplates` (player-coloured text, team colour, neutral white, dark lightened); unit 80/0, compile 183/0; full ENet regression 29/30 first run: `groups` FAIL (inherited own-colour test vs the new team-colour override) → role sets the override off on its host; rerun PASS (30/30); recovery/migration/capacity PASS with the override on; review capture red/blue stickmen | PASS (readability on real arenas and under auras: human playtest) |
| PBZ-029 | EQ-01 | unit `test_loadout` (starting loadout 1/s, gravity 50, CO2 50, 1 s reload, 24 m/s; feed bottleneck; full upgrades; min(marker, feed); invalid levels clamp; round trip), `test_builds` (sanitize caps/uncapped/unknown/zero, encoding, section validation, host-only changes, signals, reset, clients ignore snapshot copies, new host restores); unit 82/0, compile 185/0; ENet 4-player impaired soak (80±30 ms, 5 % loss) with builds set through `Builds` on the host and derived identically on every client: PASS twice (0 corrections); migration group: build set by the original host kept through transfer, build changed by the successor kept through its crash and the migration back, follower's own loadout follows: PASS; ENet `host_play:client_play` PASS | PASS (no human-only check; shop presentation of the bottleneck comes with PBZ-063+) |
| PBZ-030 | EQ-02 | unit `test_fire_input`, `test_host_clock`, `test_marker_trigger` (exact spacing/counts at 1–20 shots/s and 15–144 fps; first tap-test run failed on a 1e-13 float comparison in the test → tolerance), `test_shot_clock` (jitter + 600 ms stall accepted; 100 back-dated requests within the rate bound), `test_markers_host`; unit 87/0, compile 189/0; ENet `host_fire:client_fire` PASS (host and client: 1/s 3 shots, gravity 5/s 10, electric 20/s 40–41, tap 3, all accepted, stamps exactly one interval apart; 9 forged requests refused and reported, 2 valid accepted) and PASS with `--net-impair=80,30,0.05`; settings probes, ENet `host_play:client_play --e2e-with-app` PASS; regression gains `firing` and `firing_impaired` | PASS (trigger feel with mouse and controller, real-EOS latency: human playtest) |
| PBZ-031 | EQ-02, EQ-03 | unit `test_hopper_combinations` (42 marker x feed x capacity combinations: min rate, feed-limited flag, exact capacity at exact spacing; first run FAIL: test window too short for 100 shots at 1/s -> widened), `test_marker_ammo` (model, wire, acknowledgement + replay, refusal given back, stale versions, refills, new epoch, section); unit 89/0, compile 190/0; ENet fire pair with hopper phases: 50/100/200 shots exactly for host and client, no correction, forged shot from an empty hopper refused EMPTY (first run FAIL: refills counted as corrections -> refill flag on acknowledgements); PASS plain and impaired 80+-30 ms/5 %; migration group: hopper 17 through transfer, 23 through successor crash, follower prediction follows: PASS | PASS |
| PBZ-032 | EQ-06 | unit `test_marker_ammo` (gas per shot, no paintball without gas or the reverse, 50/100/200 tanks, wire format, restore), `test_hopper_combinations` (first run after the change FAIL: default 50 tank limited the 100/200 hoppers -> tanks as large in that test); unit 89/0, compile 190/0; ENet fire pair `gas50`/`gas100` (200 hopper): exactly 50/100 shots, [150,200,0,50] and [100,200,0,100] left on host and client, no correction, forged shot refused NO_GAS; PASS plain and impaired; migration group PASS | PASS |
| PBZ-033 | EQ-03, EQ-05 | unit `test_marker_reload` (durations 1/1.5/2 s and upgrade, repeat press, full hopper, fire during reload, completion once, gas untouched, empty never negative, unlimited reserve, refill cancels, wire/section, owner = host replay, bindings), `test_shot_clock` events, `test_markers_host` reload; unit 90/0, compile 190/0; ENet fire pair reload phase (first run: e2e parse error in a test lambda, fixed): 50 shots then one reload per 4 presses, refill 1013-1014 ms after the press, nothing fired while empty, 10 shots during the second reload, host = owner [45,50,124,200,-1], no refusal/correction; PASS plain and impaired; migration group PASS | PASS |
| PBZ-034 | EQ-04, EQ-05 | unit `test_ammo_interleavings` (200 seeded sessions x 300 steps; first run FAIL: run 3 step 280 prediction corrected, the owner applied a reload completion for an unsent event -> predict on a copy; then PASS), `test_refill_cut`; unit 92/0, compile 190/0; ENet fire pair: fire during the second reload while walking 5.1-5.3 m, dodging and jumping; refill race 40 shots, all accepted or BEFORE_REFILL, no correction, host = client; PASS plain and impaired (one in-flight shot refused BEFORE_REFILL); migration group PASS; e2e cleanup: a stray duplicated comment line from PBZ-033 removed | PASS |
| PBZ-035 | EQ-07 | unit `test_gas_refill` (full at once, hopper/reload untouched, full tank sends nothing, sequence order, before a respawn, replay = host, not in play refused); unit 93/0, compile 190/0; `arena_probe` 37/0 (refill zone queries for all 8 spawns); ENet fire pair: players leave their spawn zones first, gas zone phase: entry refills at once (gas 200, hopper 30 kept), re-entry with full tank no refill, firing inside topped up (7 refills), host = owner [15,50,195,200], refills accepted = made, no refusal/correction; PASS plain and impaired; migration group PASS | PASS |
| PBZ-036 | EQ-08 | unit `test_vapor_cloud` (first run FAIL: the test sampled exactly at 10.0 + 0.35 s, where floating-point age is just under the duration -> sample 1 ms later; then PASS: one puff 0.3 gone after 0.35 s, 1/5/20 per s pooled up to the bound, 32-puff bound, compressed air keeps capacity/rate/velocity and emits nothing, conversion on the host keeps the ammunition); unit 94/0, compile 191/0; ENet fire pair with the new `air` phase: vapour peak 0.300 at 1/s, 0.43 at 5/s, 1.000 at 20/s CO2, 0.000 at 20/s compressed air (host and client), identical accepted shot directions per player and phase (no spread); PASS plain and impaired (80 ± 30 ms, 5 % loss); screenshot `--shot-match --shot-fire`: placeholder vapour obstructs the lower right, crosshair clear | PASS |
| PBZ-037 | EQ-09 | unit `test_ballistics` (first run FAIL: the closed-form check integrated 2400 single-precision steps and drifted past 1 mm -> 240 steps, 5 mm/1 mm; then PASS: per-tier speeds 24-60 m/s along the exact aim, level shot from 1.5 m 0.5 s and 12/15/19/24/30 m, range strictly increasing with the tier for all arena gravities and -10 to 30 degrees, lifetime bound, invalid input, loadout effective range); unit 95/0, compile 192/0; ENet fire pair `barrel` phase: every accepted shot of both players at 60 m/s with identical velocity, other phases 24 m/s; PASS plain and impaired | PASS |

## Technical decisions

Run decisions are recorded here with their task ID; feature-level detail goes into the feature documents. Pre-run decisions taken by PBZ-00 without explicit owner guidance: `docs/run/PREPARATION.md` "Decisions".

| Task | Decision | Basis |
| --- | --- | --- |
| PBZ-003 | Open-licensed fonts may be downloaded and used; announcer voices must be lawfully redistributable for the private build (otherwise own synthesis); the cleaned supplied logo is the in-game logo | Owner master authorization (`docs/run/PROMPT.md`), superseding the ART_DIRECTION.md §15 defaults |
| PBZ-003 | Commits normally carry one task; when two tasks change the same code inseparably they share one commit whose subject names both IDs, and the ledger records it | CLAUDE.md §2.3 (task commits), practical granularity |
| PBZ-009 | Voice is disabled by the inherited switch and kept as internal code (not deleted); no text-chat mute replaces the voice-only host mute; kick, vote kick and chat rate limits are the text moderation | CLAUDE.md §4.3, roadmap PBZ-009 scope, no unapproved systems |
| PBZ-009 | The recovery e2e group is ported to the no-late-join rule instead of being dropped (late-join role replaced by a Leave-during-reconnection client; reservation 30 s in the regression script) | CLAUDE.md §2.3 (never weaken tests), PBZ-008 rule |
| PBZ-010 | Network protocol 5 → 6 (teleport RPC loses its stamina argument, player-state byte 31 reserved, FLAG_SPRINT gone); no further raise before the Run 01 build is distributed | CLAUDE.md §7 version policy (at most once per distributed build) |
| PBZ-010 | Demo map moved to `tests/fixtures/test_map/` (excluded from export) and kept as `game/match_scene` until the PBZ-176 graybox arena; props/doors/switches/lamps/signs/flashlight/voice-device scripts stay in `game/` as fixture-only systems; `throw`/`drop`/`flashlight` actions removed but still settable by scripted test input so the recovery, migration and authorization e2e roles keep running; demo `ball_*` sounds stay until the audio production replaces the library | CLAUDE.md §2.3 (never weaken tests), §5 (remove game-facing demo content without deleting reusable internals) |
| PBZ-010 | Third-person review captures (`--shot-tp`, `character_shot --tp`) become an external art-review camera, not a player view | ART_DIRECTION self-critique needs full-body captures; GAME.md: no third-person gameplay |
| PBZ-011 | `BalanceConfig` script defaults are the single source (resource file stores no overrides); fixed owner rules enforced by unit tests, not by `validate()`, so developer tools can shorten phases; safety envelope 100 m/s speed, 60 m/s impact, money limit 10⁹ (provisional until PBZ-026); balance fingerprint added to the join handshake under protocol 6 | BALANCE.md §1, §4, §6; CLAUDE.md §4.2 (central configuration), §7 version policy |
| PBZ-012 | `GameSystem` base class (section registration, host replication, request identity, rate budget, reset) for every Painting Ball Z system; `GameState` autoload owns round/life/event ids; clients ignore snapshot copies and use replication; a new host skips event ids ahead by 2²⁰ instead of replicating every event | CLAUDE.md §4.2 (networked and recoverable from the first design), ROADMAP §16 reworded PBZ-012 |
| PBZ-177 | Lobby options in a `GameSystem` (`MatchSetup`, section `match_setup` after `groups`) with no session protocol change; FFA is a per-session override of the inherited Groups `teams/enabled` setting; every option change unreadies all players; solo start only with developer mode on the host (`--solo-start` or the lobby option; probes set `MatchSetup.solo_cli`); shared income stored now, applied by M04 wallets | GAME.md §3, BALANCE.md §2/§10.2, ROADMAP §16 (PBZ-177) |
| PBZ-013 | Automated clients are real headless instances (own profile and identity) that join through the normal session path and drive only their own character through scripted `PlayerInput` (`AutoDriver`, pure seeded patterns); test targets are passive local `AnimatableBody3D`s with `hit_part` body/head shapes on the player layer, not networked; both live in `tests/fixtures/automation/` (not exported) and refuse without developer mode | TESTING.md DEV-04, GAME.md §16 (no bots) |
| PBZ-176 | Graybox arena generated by `tools/build_graybox_arena.gd` into `world/graybox/` (exported match scene until PBZ-179, then a fixture); measurable feature metadata (`slope_deg`, `height_m`, `gap_before_m`, `spawn_slot`); spawn slots alternate west/east; entity-heavy e2e roles keep the inherited test map through the development-only `Session.match_scene_override` / `--match-scene=` instead of being ported now | ROADMAP PBZ-176, architecture.md maps section |
| PBZ-014 | Movement numbers leave `PlayerConfig` for `BalanceConfig`, resolved per character by `MovementStats` (levels, arena gravity multiplier) and used by both the owner's simulation and the host check; a movement-speed upgrade scales crouch speed, acceleration and braking by the same factor (constant responsiveness); footstep lengths 2.4/1.4 m for the faster gait | CLAUDE.md §4.2 (central configuration), BALANCE.md §3/§5 |
| PBZ-015 | Controller dodge on LB (L3 would fight left-stick steering; LB/RB still page menu categories, which never run during gameplay input); Shift on either side; the dodge direction is horizontal in the view-yaw frame (looking up or down never tilts it); one activation per press, no hold repeat | GAME.md §6/§6.1, BALANCE.md §3 (idle forward, one per press) |
| PBZ-016 | Dodge = cancel velocity opposing the direction, then add the impulse (always moves the way it points, keeps momentum otherwise); 0.2 s burst without ordinary braking (`dodge_burst_seconds`, new provisional BALANCE.md row) since 65 m/s² braking would erase 9 m/s in 0.14 s; refused presses dropped; host mirrors the charges (fractional pool) and grants per-dodge distance credit instead of trusting a client charge count; state byte 31 (reserved since PBZ-010) carries the dodge counter, so protocol 6 stays | GAME.md §6.1, BALANCE.md §3, CLAUDE.md §4.2 (host validation), §7 version policy |
| PBZ-017 | Ground jump + (charges − 1) air jumps, restored only by `is_on_floor()`; leaving the ground without jumping spends the ground jump when coyote time ends; air jumps set vertical speed to the purchased jump speed unless rising faster and keep the crouch | GAME.md §6.1, BALANCE.md §3/§5 |
| PBZ-018 | Air control = Quake-style projection capped at max(previous horizontal speed, gait): keeps momentum, steers, slows on opposing input, never creates speed (bunny hopping keeps but cannot grow speed through air strafing); a dodge burst on the ground steers instead of locking. Local reordering: the core of PBZ-026's host check (horizontal speed envelope: paid dodges raise it, grounded standing speed must brake at ≥ 50 % of the braking rate, safety cap) moved into PBZ-018 because momentum-keeping air control broke the inherited gait-only distance budget; PBZ-026 still adds jumps, impulses, pads, portals and gravity | GAME.md §6.1, BALANCE.md §3, CLAUDE.md §2.2 (recorded local reordering), §4.2 |
| PBZ-019 | Slide = crouch held + floor ≥ 8° + not moving uphill; slope gravity added to the horizontal speed (floor_constant_speed makes it the along-surface speed); host grants slope gain only where its own floor ray finds the slope | GAME.md §6.2, BALANCE.md §3.1 |
| PBZ-020 | Crouch momentum = crouch held and speed above the crouch gait + 0.25 m/s → steering without friction (no decay factor, BALANCE.md §3.1); a ground jump no longer ends a toggled crouch (inherited `end_toggle` removed) so chains work in both crouch modes | GAME.md §6.2, BALANCE.md §3.1, controls.md |
| PBZ-021 | Bunny-hop retention = 0.12 s landing window (new provisional `bunny_hop_window_seconds`) capping speed at 0.95 × landing speed without braking; the host braking floor waits for the window + 0.1 s grace (`WorldSync.braking_applies`) | GAME.md §6.2, BALANCE.md §3.1, movement.md |
| PBZ-022 | Environment = static map content queried by the moving character (layer 5 point query; host samples previous and claimed positions); ice scales acceleration and braking; water scales gait/accelerations/braking, drains extra speed (new provisional `water_drag` 3 /s), limits sinking (new `water_sink_speed` 4 m/s) and allows swim jumps; airflow vertical only in the air or above gravity; pads replace velocity and always lift (≥ 0.25); host rise envelope `vcap` and pad search only for out-of-envelope states; arena gravity limited to the balance table; player side of PBZ-093–096 brought forward | GAME.md §9, BALANCE.md §3.2, movement.md |
| PBZ-023 | Player contacts in the owner simulation: explicit carry of riders (carrier feet + body height, move_and_collide; players excluded from native moving platforms), flat head plate (cylinder 0.9 r × 4 cm) for stable standing on heads, characters resting on a head pass through for the one below (jump/stand-up), deterministic overlap separation (3 m/s, user-id order), jump off a carrier keeps its horizontal velocity; host carrier allowance with 0.3 s lag slack | GAME.md §5, movement.md |
| PBZ-024 | External impulses: host `WorldSync.apply_impulse` → reliable `_rpc_impulse(seq, Δv)`; the owner applies (additive, clamped to max_impact_delta_v and max_safe_speed with diagnostics) and acknowledges in player-state byte 37 (38 bytes, protocol 6 unchanged within this build); the host credits each impulse once on acknowledgement (exact, unforgeable; no time window); knockback ground burst 0.25 s (provisional, BALANCE.md) instead of an artificial upward component; ground jump uses max(vertical speed, jump speed); safety envelope enforced every frame in the owner simulation | GAME.md §4.3, BALANCE.md §4, movement.md |
| PBZ-025 | Void (below or beside `playable_bounds`) is a gameplay elimination with its own signal, counter, log and HUD notice; above is open sky; technical recovery only for invalid positions, a body embedded in world geometry for 1.5 s (host shape query of a shrunken capsule) or 1 s of malformed states; interim immediate respawn until PBZ-044/049/053; sealed hollow cavities left to generation validation | GAME.md §4.3, movement.md |
| PBZ-026 | Host mirrors jump charges (refill only on a ground contact it verifies with a footprint query; landings between states via the landing counter); only paid jumps, impulses, pads and standing climbs raise the rise envelope; step slack only while standing; slide flag in the former sprint bit; development-only `--net-impair` in WorldSync's send path (messages bound to their peer); portal validation moved to PBZ-101 where portals first exist (local reordering) |
| PBZ-027 | One `StickmanProportions` source for hit volumes and the visible character (head 0.64 m across, thin limbs, gloves, boots); analytic capsule volumes posed from replicated state (transform, crouch, pitch), never from animation: same on every peer, rewindable, no tunnelling; head = head sphere only, marker not a volume; placeholder rig rebuilt as the graybox stickman now so hitboxes follow the visible shapes; `combat.md` created |
| PBZ-028 | Two default teams named and coloured Red/Blue after the character sheet, team colour override on (character, nameplate, later paint); FFA own colours; nameplate text in the player's colour lightened 35 %; player setting `gameplay/nameplates` with the project default; nameplate nodes created whenever the game has nameplates so the setting applies live; auras must never recolour the stickman (constraint for PBZ-058/PBZ-132) |
| PBZ-029 | Builds are stored as upgrade levels (one source for movement, equipment, shop, recovery); `Loadout` is derived, never replicated; per-player build messages instead of `GameSystem` whole-state replication (eight complete builds could exceed one 1170-byte EOS packet); host-only snapshot restore with resend, like `Groups`; builds of players who leave the roster are dropped (no late join) |
| PBZ-030 | Shots stamped in host time from a client estimate of the host clock (heartbeat pings + host-measured round trip; no new messages) and judged on stamp spacing, not arrival times (jitter/stalls never refuse legitimate fire; no burst beats the rate); owner fires immediately, host refuses (no correction until ammunition exists); fire = left mouse / right trigger, Combat group, held input waits for release on resume; shot tolerances in `[online]`; cadence not recovered across host changes (fresh ShotClocks, documented) |
| PBZ-031 | One `MarkerAmmo` model on host and owner; owner predicts with a pending-event log, host acknowledges (at once after refusals/refills, else every 500 ms while firing) and the owner replays unprocessed events; refill-type acknowledgements are not corrections; hoppers refill at match start, respawn (void elimination) and capacity changes; new section `marker_ammo` (new host only) and the envelope is not marked per shot (at most one hopper given back after an unexpected host loss, documented) |
| PBZ-032 | Gas lives in the same `MarkerAmmo` as the hopper (one acknowledgement/recovery entry, both always consistent); EMPTY reported before NO_GAS; any capacity change of hopper or tank fills both |
| PBZ-033 | Reload completion applied lazily at event stamps on owner and host (no completion message); reload R / controller Y (X stays Interact); a back-dated reload start is bounded by the sender's round trip + `reload_age_margin_ms` (250), not the 1 s shot window; a refill cancels a running reload |
| PBZ-034 | One accounting function (`Markers.apply_event`) for host, owner prediction and replay; the owner predicts on a copy and keeps it only for sent events; a refill is a cut in host time: earlier-stamped events refused BEFORE_REFILL and left out of the replay |
| PBZ-035 | Gas refill is an owner-detected, host-validated event of the ammunition log (zone grown by the shot-origin tolerance on the host), not a host-side cut; touching keeps the tank topped up while inside (at most every 100 ms); only the player's own spawn zone; zones queried geometrically from map content (`refill_zone` group, `spawn_slot`) |
| PBZ-036 | CO2 vapour is a local presentation model (`VaporCloud`) fed once per shot, pooled and bounded (`co2_puff_intensity` 0.3, `co2_cloud_max` 1.0), never read by aim or authority and not replicated; first-person obstruction is a HUD placeholder until PBZ-136; converting to compressed air keeps the current ammunition (capacity unchanged) |
| PBZ-037 | One closed-form ballistic model (`Ballistics`: constant gravity × arena multiplier, no drag) for authority and presentation; the host derives the launch velocity from its copy of the build (requests carry no speed); effective range = level shot from `range_reference_height` 1.5 m over level ground; visible barrel length per tier belongs to the equipment models (PBZ-133) |

## Outstanding questions

The PBZ-00 owner questions were answered on 2026-12-07 (`docs/run/PREPARATION.md` §6), and the owner decided the remaining design defaults the same day (`docs/run/PREPARATION.md` §8, GAME.md §17). Nonblocking questions raised during the run are added here and the run continues.

## Known issues, blockers and external dependencies

| Item | Affects | Status |
| --- | --- | --- |
| `config/eos_credentials.cfg` (shared inherited EOS configuration by owner decision) | PBZ-005, real-EOS checks (NET-15, NET-16), signed-in exports (PBZ-171 to PBZ-173) | Resolved 2026-12-07: copied from MFT's local configuration with owner authorization, gitignored, never printed or committed; real-EOS sign-in and the single-identity lobby probe pass |
| Real EOS with two or more identities (second Windows account or second PC) | NET-15 (real part), NET-16 | External; owner-approved (2026-12-07): HUMAN TEST REQUIRED at delivery (final human multiplayer testing) unless the owner provides a second account or PC during the run |
| Run branch name | Run start | Resolved 2026-12-07: `PBZ-01-PG` |
| `PBZ-00-PG` merged into `main` | PBZ-001 (clean synchronized `main`) | Resolved 2026-12-07: owner-authorized pull request |
| Release access policy | PBZ-174 | Resolved 2026-12-07: repository and releases private; verify the repository's actual access before publishing (nothing assumed from other projects); the owner distributes builds |
| Visual reference materials and logo direction | PBZ-001, PBZ-124 onwards | Resolved 2026-12-07: complete package of eight images in `concept_art/`, committed by PBZ-001 with `concept_art/.gdignore` (verified absent from the export); artistic direction in `ART_DIRECTION.md` |
| Announcer voice source and fonts (ART_DIRECTION.md §15) | PBZ-124, PBZ-149 | Resolved by the master authorization (2026-12-07): open-licensed fonts allowed; announcer voices only if lawfully redistributable, else own synthesis |
| Review of the remaining GAME.md §17 defaults and approval of the reconciled specification documents | Run start (CLAUDE.md §12) | Resolved 2026-12-07: recommendations approved with three modifications (no end-of-round team-switch restriction, portal self-hits treated like friendly fire, lightweight final awards); GAME.md, PROCEDURAL_GENERATION.md, BALANCE.md and TESTING.md approved (`docs/run/PREPARATION.md` §8) |
| Master authorization of the complete run | Run start | Resolved 2026-12-07: master authorization for Autonomous Run 01 (`docs/run/PROMPT.md`) |
| Real players and second PC for human playtests | Human acceptance | Owner, after delivery |
| Exported build cannot start a match (match scene is the non-exported test fixture) | Exports between PBZ-010 and PBZ-176 | Resolved by PBZ-176: `game/match_scene` is the exported graybox arena; export verified to contain `world/graybox/graybox_arena` and no `tests/` fixtures, exported smoke start/exit PASS (a match start in an exported build is part of the delivery smoke test, PBZ-172) |
| Early `AsyncOp` timeouts in headless e2e clients (join failed "timed out" within 2 ms; automation group, twice) | Every network operation with a timeout (`AsyncOp`) | Resolved at the M01 checkpoint: scaled timer plus real-time guard (see Milestones); the inherited short `ignore_time_scale` delays in `eos_provider.gd`, `session.gd` and `session_recovery.gd` are cosmetic waits and stay unchanged |
| Client exit 139 (segfault) once during a test teardown host change: the host left after the impaired 8-player soak, a client reconnecting to the new host (which was itself quitting) crashed after "Attempt 1 failed" (PBZ-026) | Recovery when a new host disappears during the takeover | Mitigated: the same run showed delayed impaired messages sent to the next host's connection ("unknown peer ID 1"); delayed messages are now bound to their peer. Not reproduced in two reruns or the regression; the MFT records note a similar one-off client segfault (Batch 03); watch in later group runs |

## Human validation pending

None from the run yet. Inherited MFT checks that are still not passed (real EOS with three to eight players, physical monitors and DPI, group host migration and others) are listed in `docs/run/PREPARATION.md` and are never reported as passed.

## Resumption instructions

After context compaction, interruption or a new session:
1. Read `CLAUDE.md`, then `docs/run/PROMPT.md` and this file; then only the ROADMAP.md entries and feature documents relevant to the next task.
2. Run `git status`, `git branch --show-current` and `git log --oneline -15`; confirm the run branch and that its last commits match the ledger.
3. Reconcile: a task whose code exists without its commit, tests or ledger entry is still in progress; verify what actually exists before continuing. Never redo completed tasks or repeat passed checks, never open a replacement branch, never overwrite uncommitted changes.
4. Continue with the next eligible task in table order. Authorization continues until the run is complete, revoked or explicitly paused; a resumed session needs no new authorization.
5. If the owner paused the run, record the checkpoint here and do not resume without permission.
