# PBZ-00 — Project initialization record (2026-12-07)

Preparation work done before the autonomous run, under the owner's initialization brief (`docs/run/PREPARATION_PROMPT.md`). It is **not** part of the roadmap run and does not count toward run progress (`docs/run/STATUS.md`: 0/176, 0.0%). Branch `PBZ-00-PG`, not merged into `main`.

## 1. What was done

| Step | Result |
| --- | --- |
| Independent repository | Clone of MFT tag `v1.1.0` (annotated tag object `1fb690f…`, commit `52fa40c8089f4ad6f9e54eff139c0285d5ea635a`, protocol 5); MFT remote removed; private GitHub repository `sadprotate/painting-ball-z` (not a fork); `main` pushed with MFT's 164 commits, without MFT's tags |
| Product identity (commit `54854ce`) | `project.godot`: name Painting Ball Z, data folder `Sad Dev/PBZ`, version 0.0.1, `product/app_id=PBZ`, new `product/executable_name=PBZ`, `template_origin=MFT 1.1.0`, protocol 5 kept, Mono assembly name PBZ. `core/product.gd`: fallback name and `Product.executable_name()`. `export_presets.cfg`: `build/windows/PBZ.exe`, product/company/version metadata, `Roadmap.png` removed from the exclude list. `tools/export_windows.ps1` and `tools/launch_instances.ps1`: exe name from `product/executable_name`. Tests: `core_config_test.gd` identity checks, unit `test_pbz_application_isolation` |
| MFT documentation archived (commit `97cac80`) | MFT's `CLAUDE.md`, `README.md`, `Roadmap.png`, `docs/batch00`–`batch06`, `docs/v1.1.0` moved to `docs/archive/mft-1.1.0/`; verbatim snapshot of MFT's `docs/features/` in `docs/archive/mft-1.1.0/features/`; `docs/archive/.gdignore`; `docs/archive/README.md` with provenance; active feature docs repointed to the archive paths |
| Six documents integrated | Copied from PBZ Release (SHA-256 verified identical before editing), then reconciled in the repository copies only (below) |
| Feature documents | `architecture.md` and `networking.md` adapted (Painting Ball Z status, classification, integration rules, shared EOS configuration, isolation, planned extensions); index rewritten; `template_guide.md` creation-step status; Painting Ball Z notes in `groups`, `player`, `communication`, `controls`, `settings_ui`, `administration`, `testing_diagnostics`; MFT executable and data paths in examples replaced by Painting Ball Z's |
| Root `README.md` | New: overview, status, provenance, prerequisites, commands, documentation authority, project management |
| Run records | `docs/run/STATUS.md` (176-task ledger, 0.0%), this file, the verbatim brief |

### Changes to the six documents (reconciliation)

- **CLAUDE.md:** status and verified foundation header (tag, commit, protocol, repository, identity); authority table adds `docs/archive/` and the run records; §2 notes that PBZ-00 verified the baseline and created STATUS.md; verified command-line options replace "verify the flags"; §3 actual inherited categories (adds `groups`) and archive path; §4.1 verified engine, renderer, physics, EOSG/SDK versions and the 1170-byte packet limit; §4.2 rule that each system registers its recovery section and host validation when it is created; §4.3 verified developer gate (`Product.developer_mode()`, `--dev-tools`, no internal export feature flag, inherited F7–F9); §4.4 verified isolation and the owner's temporary shared-EOS decision; §7 "Git and delivery workflow" without any issue tracker, proposed branch and release naming, protocol policy; §9 verified environment; §10 176-task inventory; §11 provenance; §12 checklist marked with evidence where true.
- **ROADMAP.md:** revision 2, 176 tasks (§16 lists every change and its reason); tracker references removed; progress formula and examples use 176; all 143 TESTING.md cases referenced (SES-12 added to PBZ-127).
- **GAME.md:** foundation facts (released MFT v1.1.0 with teams, parties, colours and nameplates; verified identity; shared EOS decision); §17 nameplate defaults verified, Parties row added, technical-details row updated; §18 implementation status. No mechanic changed.
- **BALANCE.md:** inherited configuration pattern and world scale; reservation 180 s verified. Values remain provisional.
- **PROCEDURAL_GENERATION.md:** verified foundation, transport and storage facts; "exact MFT APIs" removed from pending decisions.
- **TESTING.md:** verified test commands table, provider flags, EOS packet limit, export and dev-tool gate; pending-verification paragraph replaced by the actual remaining items.

## 2. Validation (automated; this PC, Windows 10, Godot 4.7.2 stable mono console)

| Check | Command (summary) | Result |
| --- | --- | --- |
| Baseline import (before identity change) | `<godot> --headless --path . --import` | PASS: exit 0, no tracked file changed |
| Baseline config test (MFT identity) | `-s res://tests/core_config_test.gd` | PASS |
| Identity config test | `-s res://tests/core_config_test.gd` | PASS (24 checks): name, app ID, studio, 0.0.1 / 0.0.1.0, template origin, `PBZ` executable, protocol 5, data folder `Sad Dev/PBZ` and not MFT's or O.N.L.Y.'s, lobby ID `PBZ7K2QP9`, title "Painting Ball Z 0.0.1" |
| Application isolation | unit `--only=pbz_application_isolation` | PASS: PBZ hello admitted; MFT hello (protocol 5) refused as a different game; O.N.L.Y. hello (protocol 7) refused; MFT snapshot envelope rejected |
| Full unit suite | `res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none` | PASS: 52 tests, 0 failures |
| Compile all scripts | `res://tests/probes/compile_probe.tscn -- --profile=dev7 --provider=none` | PASS: 147 files, 0 failed |
| Session pair over local ENet | `tests/e2e/run_pair.sh <godot> <dir> client --provider=enet` | PASS: host and client RESULT PASS, both exit 0 (development transport, not EOS) |
| Offline export | `tools/export_windows.ps1 -AllowMissingCredentials` | PASS: exit 0; `PBZ.exe`, `PBZ.pck`, EOS and Visual C++ runtime DLLs; exe properties "Painting Ball Z", "Sad Dev", 0.0.1.0; "every dependency is available on clean Windows" |
| Exported smoke test | `build\windows\PBZ.exe --headless -- --profile=dev7 --smoke-exit=3` | PASS: exit 0; "Starting Painting Ball Z 0.0.1 · protocol 5 · Godot 4.7.2-stable (official) · from MFT 1.1.0."; expected readable "credentials file not found" error; clean shutdown |
| Roadmap consistency | script over ROADMAP.md | PASS: 176 rows, 176 unique IDs, prior-task chain consistent, every one of the 143 TESTING.md IDs referenced, no unknown IDs; milestone counts match §3 |
| No active issue-tracker requirement | repository-wide case-insensitive search | PASS: no mention in code, configuration, root documents or `docs/features/`; mentions remain only in `docs/archive/mft-1.1.0/v1.1.0/PROMPT.md` (historical) and `docs/run/PREPARATION_PROMPT.md` (the owner's verbatim instruction to remove it) |
| PBZ Release unchanged | SHA-256 of the six files before and after | PASS: 6/6 identical |
| MFT untouched | `git rev-parse HEAD`, `git status` (read-only), file timestamps | PASS: HEAD `209e019`, branch `main`, clean; credentials file timestamp unchanged (2026-12-01 14:48:28); no file changed during PBZ-00 (see side effect below for its user-data folder) |
| O.N.L.Y. untouched | same, read-only | PASS: HEAD `d4da04a`, `main`, clean; its latest changes are from 00:08 today, before PBZ-00 started; its data folder unchanged today |
| EOS configuration unchanged | — | PASS: no Developer Portal access, no credential read, copied, printed or committed; PBZ has no credentials file |

Not run (and not claimed): real EOS sign-in, lobbies, code lookup and bucket separation for Painting Ball Z (no credentials file); two-PC sessions; windowed UI probes (no visual change was made); the full e2e regression set (`tests/run_regression.sh`; PBZ-00 changed identity values and documents only, covered by the unit, compile and pair checks above).

**Side effect to report:** before the identity change, the baseline `--import` and `core_config_test` runs used MFT's data namespace (`%APPDATA%\Godot\app_userdata\MFT`). They added `logs\godot2026-12-07T09.39.55.log` and a new `logs\godot.log`, rotating MFT's previous `godot.log` to `godot2026-12-07T02.07.30.log`; because Godot keeps 20 log files, one or two of MFT's oldest logs were probably deleted. MFT's settings, EOS cache and identity were not touched, and nothing has been written there since the identity change. The folder was left as it is (removing files would be another change to MFT's local data); the owner decides whether to delete the two added logs. Lesson recorded: in a derived project, change the data folder before the first Godot run.

## 3. Inherited deferred human tests (not passed)

MFT v1.1.0 shipped with these human checks deferred to the next game (`docs/archive/mft-1.1.0/v1.1.0/TESTING.md`, `RELEASE_NOTES.md`, `docs/archive/mft-1.1.0/batch06/PLAYTEST.md` "Deferred after MFT 1.0.0"). They remain HUMAN TEST REQUIRED for Painting Ball Z and are covered by the final playtest stages:
- Real EOS sessions between computers with parties, teams, colours, team/party chat and nameplates; three to eight real players; eight-player performance on real hardware and networks.
- Physical monitors other than 1920 × 1080, DPI scaling above 100 %, mixed-DPI setups, monitor hot-plug; nameplate readability judged by people.
- Group vote kick and moderation, group host migration (three or more players, consecutive migrations, reconnecting during a migration, several reserved places).
- Voice-related deferred checks become moot when voice is removed (PBZ-009).

## 4. Critique of the design and roadmap

### 4.1 Inventory corrections (approved by the owner, 2026-12-07)
Summarized in ROADMAP.md §16: retire PBZ-002, PBZ-004, PBZ-007 (done by PBZ-00); add PBZ-176 graybox arena, PBZ-177 host lobby match configuration, PBZ-178 projectile network model, PBZ-179 per-round arena lifecycle; move PBZ-071 after PBZ-092; reword PBZ-003, PBZ-009, PBZ-010, PBZ-012, PBZ-026, PBZ-030, PBZ-033, PBZ-073, PBZ-112–115, PBZ-118, PBZ-127, PBZ-153. Denominator 175 → 176. No approved feature removed, no filler added. Considered and not added: a separate input-migration task (covered by rewording PBZ-009/010/030/033) and a separate ledger task (PBZ-003 kept, without the tracker).

### 4.2 Contradictions found and how they are resolved
| Conflict | Resolution | Owner approval? |
| --- | --- | --- |
| Inherited `sprint` on Left Shift and `throw` on the left mouse button vs Painting Ball Z dodge (Shift) and fire (left mouse) | Retire inherited actions (PBZ-009, PBZ-010), add `dodge`, `fire`, `reload` | No (routine) |
| MFT team mode is a project setting; GAME.md §3 has the host choose Team/FFA per lobby, capacity 2–8 | PBZ-177 | Yes (new task) |
| MFT team changes are lobby-only; GAME.md §12 allows Tab team switching during play | PBZ-073 lifts the rule for matches | No (approved mechanic) |
| MFT loads one map per match; Painting Ball Z needs a new arena every round | PBZ-179 | Yes (new task) |
| Draft CLAUDE.md forbade using MFT's EOS product for a distributed build; the owner now keeps the shared configuration | CLAUDE.md §4.4 records the owner decision as temporary | Decided by owner |
| ROADMAP M07 registered recovery state at the end; CLAUDE.md §4.2 requires it from each system's first design | M07 becomes verify-and-complete; PBZ-012 states the rule | No (consistency) |
| `online/default_late_join=true` vs no late join | PBZ-008 | No |
| MFT host global mute is voice-only; with voice removed, "retain moderation" needs a meaning for text chat | PBZ-009 decides (provisional: the mute flag also blocks text chat) | No (routine), reported |
| MFT allows lobby capacity 1; Painting Ball Z needs two to eight humans | PBZ-177: two-player start minimum, development-only solo override for testing | Covered by PBZ-177 |
| Parties exist in MFT but GAME.md never mentions them | Keep (no gameplay cost; team auto-assignment keeps parties together) unless the owner removes them | **Question** |
| Draft CLAUDE.md §4.3 asked for F4/F5 without knowing MFT has F7–F9 under `--dev-tools` | PBZ-153 consolidates into F5 | No |
| GAME.md §17 nameplate default (all vs teammates) open; MFT default is all, occluded, 25 m | Keep MFT default until decided | Open item in §17 |
| BALANCE.md movement values differ from MFT `PlayerConfig` (walk 3.5 vs 8 m/s, jump 5.6 vs 8 m/s, same gravity 18) | Not a contradiction: PBZ-011/014 replace the template values | No |

### 4.3 Multiplayer synchronization risks
- **Hit registration (highest risk).** Players are owner-simulated and shown to others about 100 ms in the past plus latency. Painting Ball Z projectiles travel visibly over time, so the usual hitscan lag compensation does not apply directly. Options: host simulation against its current view (simple, but shooters at 100–150 ms see misses); a bounded rewind of targets for the early part of each flight; or client-detected hits validated by the host (most responsive, easiest to abuse — acceptable risk among friends only if the owner agrees). PBZ-178 decides with measurements before PBZ-038–040; the CMB-06 ordering rule (earlier long shot resolves after later close shot) needs a per-shooter firing-order ledger independent of arrival order.
- **Knockback on owner-simulated bodies.** The host decides the impulse, the victim's own machine applies it about half a round trip later, others see it through interpolation. The host plausibility check (speed tolerance, excess-distance budget) must expect host-issued impulses or it will "correct" legitimate knockback (PBZ-024, PBZ-026). A modified client can ignore knockback; the host can only detect implausible positions.
- **Collisions with remote players.** Standing on teammates, blocking bridges and stacking (MOV-11) happen against interpolated remote proxies that lag about 100 ms; expect jitter for riders. Teammate boosting by friendly knockback is the robust path; PBZ-023 must define proxy collision and acceptable tolerances.
- **Bandwidth at maximum fire rate.** Eight players at 20 shots/s is 160 shots/s. Sending each projectile's state is impossible within budget; sending compact fire events (about 16–24 bytes) batched per tick, letting every client simulate the visual projectile and the host send terminal results, costs roughly 25–40 kB/s of host upload on top of MFT's measured 50 kB/s for eight players. Must stay below 1170 bytes per packet (PBZ-178, PBZ-119).
- **Shared clock.** Moving platforms, objective timers, respawn and protection need one host match clock that every peer can read (MFT estimates clock offsets for interpolation; a match clock is new work in PBZ-051). Riders on moving platforms need clients to simulate platform motion locally from that clock.
- **Migration with shots in flight.** Unresolved shots at a host change cannot be resumed reliably; proposed documented policy: cancel in-flight shots without counting a hit or a miss (chain unchanged), never award twice (event IDs + epoch). Decided in PBZ-040/PBZ-117.
- **Game timers during recovery freeze.** MFT freezes the session during migration; round, shop, respawn and protection timers must pause and resume from the snapshot, exactly once.

### 4.4 Procedural generation risks
- **Determinism across machines.** Godot math and Jolt physics are not guaranteed bit-identical across CPUs; generation must produce pure data (integer seeds, quantized coordinates, stable ordering) before building nodes, and the signature must cover that canonical data, not meshes. Fallback: send the authoritative layout through chunked `SnapshotTransfer` (tens of kilobytes at load time is feasible: ~900-byte chunks).
- **Reachability under variable gravity.** With jump speed 8 m/s, a jump rises 17.8 m at gravity ×0.1 (1.8 m/s²) and 0.7 m at ×2.5 (45 m/s²). Gap widths, step heights and spawn routes must be validated per arena gravity with basic movement only; arenas at ×0.1 also need ceilings or bounds so players do not float away. Prefer reachability by construction (modular connectors with known traversal) plus a graph check.
- **Per-round generation time.** Each round's arena must be generated on every peer before the cinematic; PBZ-179 needs a load barrier with timeout and a defined behaviour for a peer that fails (wait, retry, or continue without it until it loads).
- **Collision cost.** Prefer primitive shapes and `HeightMapShape3D` over large trimesh collisions; bounded node counts per biome.
- **Stable entity IDs.** Generated moving platforms, loot and objectives need deterministic `net_id`s for recovery.

### 4.5 Physics and performance risks
- **Uncapped upgrades.** Speed = 8 × (1 + 0.08 L) m/s; the next level costs ceil(100 × 1.5^L), so the economy bounds levels in practice (level 20 costs about 332,000; 64-bit integers would overflow only around L ≈ 94). Over continued cycles, speeds of 25–40 m/s plus launch pads, dodges and knockback are plausible: at 60 physics ticks per second that is up to about 0.7 m per tick, enough to tunnel through thin geometry or skip portal surfaces. Keep the economic levels uncapped but apply documented technical safety limits (maximum simulated speed, minimum wall thickness, continuous checks for projectiles and portals) as CLAUDE.md §4.2 allows; verify in PBZ-161.
- **Projectiles.** Up to about 160 new projectiles per second with flight times of several seconds means hundreds alive: simulate them as swept segments (ray casts per step), never as rigid bodies.
- **Paint decals.** 160 impacts per second with a 60-second fade could mean almost 10,000 decals; a fixed pool with oldest-first recycling is required (GEN-16, PBZ-137).
- **Portals.** Each visible portal view is an extra scene render (SubViewport); limit simultaneous live views and recursion depth, with a stylized fallback surface beyond that (PBZ-103, PERF-02).
- **Auras and particles** for eight players at once: bounded GPU particle budgets.

### 4.6 Host migration and reconnection requirements
Every new authoritative system needs a StateSync section with a version, capture/restore/validate, exactly-once semantics and stale-epoch rejection: phase and timers, round/cycle indices and results, descriptor and arena identity, dynamic platform phases, objective schedules and occupancy, loot availability and reward IDs, wallets and transactions, builds and purchases, team state, scoring ledgers and accuracy chains, aura tiers and bounties, respawn and protection timers, resources (hopper, gas, reload), pending shots or their documented cancellation, environmental attribution. The inherited reservation (180 s) and successor-by-join-order rules stay.

### 4.7 Complexity and reuse
- Reuse rather than rebuild: `WorldSync` request/validation pattern (fire, purchase, team switch requests), `StateSync` sections, `net_entity` for platforms, loot and objectives, `Groups` and `SkinPalette` for teams and colours, `PlayerManagementPanel` extensions for the Tab scoreboard, `Session` ping measurements for lag compensation, F3 overlay extension, the e2e harness for automated client fixtures (PBZ-013), `SnapshotTransfer` for layout fallback, `export_windows.ps1 -Zip` for delivery.
- The largest scope risks are presentation (M08) and audio (M09): original anime-arcade art, animation, auras, music and announcer lines produced by code and tools available here (procedural meshes, shaders, synthesized audio as MFT did). Quality is a human judgment; announcer voice lines need a voice source (Windows speech synthesis would work offline but sounds robotic) — owner question below.
- The interaction of portals, variable gravity, momentum and projectiles is the most complex system. Recommended simplification without removing anything: gravity stays a per-arena constant vector (no gravity change across portals), and portal transforms apply the same rotation to position, velocity and projectile direction.

### 4.8 Acceptance gaps
- SES-12 was unreferenced (now PBZ-127).
- No TESTING.md case covers a peer that fails or is slow to load the next arena (PBZ-179 uses SES-02, GEN-15, NET-06). Proposed for owner approval: an additional case "GEN-17 Slow or failed arena load on one peer: bounded wait, defined outcome, no desynchronized round".
- Performance acceptance has no numbers by design (CLAUDE.md: never invent FPS targets). The owner should state the target hardware (the laptop?) and an acceptable frame rate for PERF-06.

### 4.9 External dependencies
- EOS credentials file (owner) for every real-EOS check and for a signed-in export.
- Second PC (desktop + laptop) and friends for the human playtest stages.
- Release access policy for a private GitHub prerelease.
- Concept art and logo direction: a `PBZ.png` exists on the owner's desktop outside the repository; no `Concept Art/` folder is in the repository. Nothing was imported.
- Godot 4.7.2 mono export templates, Python 3 and the Visual C++ runtime (verified present on this PC by the export).

### 4.10 Human-only validation
Movement feel, accuracy and fairness under latency, balance and economy pacing, visual quality and readability (auras, outlines, nameplates, paint), animated UI, music and sound quality, controller feel, real EOS sessions on two or more PCs, sessions with three to eight people, host migration with real players, low-spec laptop performance, physical monitors and DPI.

## 5. Decisions taken without explicit owner guidance
1. Added `product/executable_name` (exe `PBZ.exe` while the display name stays "Painting Ball Z"); export scripts follow it.
2. Kept network protocol 5 (identity alone does not change the wire format; the app ID already separates PBZ from MFT and O.N.L.Y.).
3. Archive layout `docs/archive/mft-1.1.0/` with `.gdignore`, plus a verbatim snapshot of MFT's feature documents; the active feature documents were adapted in place.
4. Did not read, copy or fingerprint MFT's local EOS credentials; the owner decides how PBZ gets the file.
5. Removed `Roadmap.png` from the export exclude list (the image is archived where Godot ignores it).
6. Roadmap revision 2 (§4.1), proposed for approval; approved by the owner on 2026-12-07.
7. Proposed run branch `PBZ-01-PG` (initials PG from the MFT records) and release naming `v<version>-run<NN>-playtest[<N>]` / `PBZ-v<version>-Run<NN>-Windows[-r<N>].zip`.
8. Parties kept for now (question below).
9. Demonstration content left in place until PBZ-010; useful recovery e2e roles to be ported, not deleted.
10. Saved the initialization brief verbatim (`PREPARATION_PROMPT.md`).
11. Left the two log files added to MFT's user-data folder in place (reported above).

## 6. Questions for the owner
1. ~~Approve roadmap revision 2 (176 tasks; ROADMAP.md §16)?~~ Answered: approved, 2026-12-07.
2. EOS credentials: should PBZ get a copy of MFT's local `config/eos_credentials.cfg` (same values, consistent with the shared-configuration decision), or will you place the file yourself?
3. Merge `PBZ-00-PG` into `main` (needed so the run starts from a clean synchronized `main`)? Run branch name `PBZ-01-PG` and initials PG?
4. Release naming and access: who may download a private prerelease of the playtest build?
5. Keep MFT's parties in Painting Ball Z?
6. Concept art and logo: add them to the repository (for example `Concept Art/` and the `PBZ.png` logo direction)?
7. Announcer voice lines: is synthesized speech acceptable as a replaceable placeholder, or should announcements be text and sound effects only until you supply voice recordings?
8. Add the proposed acceptance case GEN-17 (slow or failed arena load)?
9. Target hardware and frame-rate expectation for performance checks (PERF-06)?
10. Delete the two log files PBZ-00 added to MFT's user-data folder?
11. Review the GAME.md §17 provisional defaults before authorizing the run, or accept them as recorded?
