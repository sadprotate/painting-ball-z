# PBZ-00 — Project initialization record (2026-12-07)

Preparation work done before the autonomous run, under the owner's initialization brief (`docs/run/PREPARATION_PROMPT.md`). It is **not** part of the roadmap run and does not count toward run progress (`docs/run/STATUS.md`: 0/177, 0.0%). Branch `PBZ-00-PG`, merged into `main` by the owner-authorized pull request after the final preparation checks (2026-12-07). The owner's design decisions (§8) were recorded afterwards on the same branch.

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
| EOS configuration unchanged | — | PASS: no Developer Portal access, no credential read, copied, printed or committed; PBZ had no credentials file at that point (copied later with owner authorization, §2.1) |

Not run at that point (and not claimed): real EOS sign-in, lobbies, code lookup and bucket separation for Painting Ball Z (no credentials file yet; sign-in and lobbies run later, §2.1); two-PC sessions; windowed UI probes (no visual change was made); the full e2e regression set (`tests/run_regression.sh`; PBZ-00 changed identity values and documents only, covered by the unit, compile and pair checks above).

**Side effect to report:** before the identity change, the baseline `--import` and `core_config_test` runs used MFT's data namespace (`%APPDATA%\Godot\app_userdata\MFT`). They added `logs\godot2026-12-07T09.39.55.log` and a new `logs\godot.log`, rotating MFT's previous `godot.log` to `godot2026-12-07T02.07.30.log`; because Godot keeps 20 log files, one or two of MFT's oldest logs were probably deleted. MFT's settings, EOS cache and identity were not touched, and nothing has been written there since the identity change. The folder was left as it is (removing files would be another change to MFT's local data). **Owner decision (2026-12-07):** the files stay as they are, MFT stays completely untouched from now on, and Painting Ball Z processes use only Painting Ball Z's own data directory (CLAUDE.md §9). Lesson recorded: in a derived project, change the data folder before the first Godot run.

### 2.1 Final preparation checks (2026-12-07, after the owner's approval of the final preparation)

| Check | Command (summary) | Result |
| --- | --- | --- |
| EOS credentials copy | copy of MFT's local `config/eos_credentials.cfg` into `config/`, byte comparison | PASS: identical; values never displayed, logged or committed; MFT's file unchanged (timestamp 2026-12-01 14:48:28, 322 bytes) |
| Credentials excluded from Git | `git check-ignore -v`, `git status --ignored`, `git log --all -- config/eos_credentials.cfg` | PASS: ignored by `.gitignore` rule `/config/eos_credentials.cfg`; not tracked; no commit ever touched it |
| No credential value in the repository or probe output | script comparing the file's values with every tracked file and both probe logs, printing counts only | PASS: 538 tracked files and 2 logs, 0 matches |
| Real EOS sign-in (Painting Ball Z identity) | `res://tests/probes/online_probe.tscn -- --profile=dev1` | PASS: READY, exit 0 |
| Real EOS lobbies, one identity | `res://tests/probes/eos_lobby_probe.tscn -- --profile=dev1` | PASS: 20 checks, exit 0 (public and private lobbies with the `PBZ` prefix and attributes, bucket search, code lookup, private lobby absent from search, ownership, epoch-1 re-host, recovery attributes, leave; networking.md) |
| Roadmap and ledger integrity | script over ROADMAP.md, TESTING.md and STATUS.md | PASS: 176 rows, 176 unique IDs, prior-task chain unbroken, milestone counts 12/15/23/23/20/19/12/20/8/12/12, all 144 TESTING.md IDs (with GEN-17) referenced and indexed, no unknown IDs; STATUS.md ledger has the same 176 tasks in the same order with the same acceptance references, all pending |
| No active issue-tracker requirement | `git grep -i` over the repository | PASS: mentions only in `docs/run/PREPARATION_PROMPT.md` (the owner's removal instruction) and `docs/archive/mft-1.1.0/v1.1.0/PROMPT.md` (history) |
| MFT and O.N.L.Y. untouched | `git --no-optional-locks` `rev-parse` and `status` (read-only), MFT log folder listing | PASS: MFT `209e019` `main` clean; O.N.L.Y. `d4da04a` `main` clean; newest MFT log still the 09:39 file from the reported incident |
| Progress | STATUS.md | 0/176, 0.0%, all pending |

Not run: unit and e2e suites (no code changed since §2), a signed-in export (PBZ-171), cross-game invisibility against a running MFT on real EOS (would require launching MFT), real EOS with two or more identities or PCs (NET-15 real part, NET-16).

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
| GAME.md §17 nameplate default (all vs teammates) open; MFT default is all, occluded, 25 m | Keep MFT default until decided | Decided by the owner on 2026-12-07: all players (§8) |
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
- EOS credentials file: provided 2026-12-07 (copied from MFT's local configuration with owner authorization). Real EOS with two or more identities still needs a second Windows account or a second PC.
- Second PC (desktop + laptop) and friends for the human playtest stages.
- Release access: decided 2026-12-07 (private repository and releases; verify actual repository access before publishing; the owner distributes builds).
- Concept art and logo direction: a `PBZ.png` exists on the owner's desktop outside the repository; no `Concept Art/` folder is in the repository. Nothing was imported; the owner adds visual reference materials before the run authorization.
- Godot 4.7.2 mono export templates, Python 3 and the Visual C++ runtime (verified present on this PC by the export).

### 4.10 Human-only validation
Movement feel, accuracy and fairness under latency, balance and economy pacing, visual quality and readability (auras, outlines, nameplates, paint), animated UI, music and sound quality, controller feel, real EOS sessions on two or more PCs, sessions with three to eight people, host migration with real players, low-spec laptop performance, physical monitors and DPI.

## 5. Decisions taken without explicit owner guidance
1. Added `product/executable_name` (exe `PBZ.exe` while the display name stays "Painting Ball Z"); export scripts follow it.
2. Kept network protocol 5 (identity alone does not change the wire format; the app ID already separates PBZ from MFT and O.N.L.Y.).
3. Archive layout `docs/archive/mft-1.1.0/` with `.gdignore`, plus a verbatim snapshot of MFT's feature documents; the active feature documents were adapted in place.
4. Did not read, copy or fingerprint MFT's local EOS credentials during the initialization; the owner then authorized the copy (2026-12-07, §2.1).
5. Removed `Roadmap.png` from the export exclude list (the image is archived where Godot ignores it).
6. Roadmap revision 2 (§4.1), proposed for approval; approved by the owner on 2026-12-07.
7. Proposed run branch `PBZ-01-PG` (initials PG from the MFT records) and release naming; the owner approved the branch and asked for Painting Ball Z-specific naming (tag `PBZ-v<version>-run<NN>-playtest[<N>]`, CLAUDE.md §7).
8. Parties kept (confirmed by the owner, 2026-12-07).
9. Demonstration content left in place until PBZ-010; useful recovery e2e roles to be ported, not deleted.
10. Saved the initialization brief verbatim (`PREPARATION_PROMPT.md`).
11. Left the two log files added to MFT's user-data folder in place (reported above; the owner confirmed on 2026-12-07).

## 6. Questions for the owner (answered 2026-12-07)
1. ~~Approve roadmap revision 2 (176 tasks; ROADMAP.md §16)?~~ Answered: approved.
2. ~~EOS credentials file?~~ Answered: copy MFT's local file without printing, logging or committing it, keep it out of Git, change nothing in MFT or the Developer Portal. Done (§2.1).
3. ~~Merge and run branch?~~ Answered: pull request and merge of `PBZ-00-PG` authorized after the final preparation checks; run branch `PBZ-01-PG`, not started until the master authorization.
4. ~~Release naming and access?~~ Answered: Painting Ball Z-specific naming with PBZ as the abbreviation; repository and playtest releases private; actual repository access verified before any build is published, nothing assumed from another project; the owner distributes builds privately (CLAUDE.md §7).
5. ~~Parties?~~ Answered: keep them; adapt where Painting Ball Z rules require during the run.
6. ~~Concept art and logo?~~ Answered: the owner adds visual reference materials before the run authorization; no artistic implementation before then.
7. ~~Announcer voices?~~ Answered: original synthetic voices acceptable; energetic, exaggerated, anime-inspired; original and replaceable through the audio library.
8. ~~GEN-17?~~ Answered: added (TESTING.md; ROADMAP.md PBZ-089, PBZ-179, PBZ-166).
9. ~~Performance target?~~ Answered: 1920 × 1080 at 60 FPS as the initial practical target, scalable graphics and lower-spec support through the inherited graphics configuration; never claimed without measuring and recording the hardware and conditions.
10. ~~MFT logs?~~ Answered: leave them; MFT stays completely untouched; Painting Ball Z processes use only Painting Ball Z's data directory.
11. ~~GAME.md §17 review?~~ Answered: decided on 2026-12-07 (§8); the specification documents were approved the same day.

## 7. Remaining design decisions (as presented for owner review)

The owner's answers are in §8; this section keeps the recommendations as they were presented. Provisional defaults from GAME.md §17 together with the written policy in BALANCE.md or PROCEDURAL_GENERATION.md, a recommendation and the main consequences. They are not owner decisions. Without an owner answer, the run applies the written default where one exists and the recommendation where the documents leave the point open, and records it (GAME.md §17). Recommendations marked **(changes a written default)** are applied only with the owner's yes. Settled on 2026-12-07 and not repeated here: parties, announcer voices, performance target, release naming and access, EOS credentials, GEN-17.

### GAME.md §17

1. **Changing targets mid-chain.** Default: a hit on a different enemy starts a new chain; progress on the previous target is lost (one active chain per shooter). Recommendation: accept. Consequences: rewards focusing one opponent; spraying a group never eliminates anyone; small per-shooter recovery state. The alternative (separate chains per target) is more forgiving but lets automatic fire build partial kills on everyone.
2. **Friendly and self impacts, shot order.** Default: no score, kill credit or aura; the impact interrupts the shooter's chain like a miss; knockback applies with the same formula as enemy impacts (BALANCE.md §4); each shooter's shots resolve in firing order. Recommendation: accept. Consequences: boosting a teammate costs your chain (a deliberate trade); knockback stays immediate, but a kill confirmation can wait until that shooter's earlier shots land or expire (bounded by projectile lifetime).
3. **Ring-out credit after recovery.** Default (BALANCE.md §7.1): the last opposing hitter keeps credit until the victim dies, the round resets or team relations change; no timeout and no stable-ground reset. Recommendation **(changes a written default)**: clear the credit once the victim has stood continuously on stable, non-hazard ground for a configurable time (initially 3 s); falls, portal loops and knockback chains never clear it. Consequences: no kill and bounty awarded for a fall minutes after a full recovery; costs one grounded timer per player in recovery state and a definition of stable ground (moving platforms count; collapsing and hazard surfaces do not). Keeping the default is simpler but credits stale kills.
4. **Team changes: spawn and win credit.** Default: switch any time through Tab; wallet and build kept; earned points stay with the old team; the original spawn is kept until the next map; round win and winner bonus go to the winning team's members at round end. Recommendation: accept, plus **(changes a written default)** refuse switches during the last 30 s of a round (configurable). Consequences: without the lock a player can join the leading team at the last second for its map win and winner bonus; with it, experimentation stays free. A switched player may respawn near the opposing team until the next map (three seconds of protection).
5. **Shared income.** Default (BALANCE.md §10.2, team mode only): loot and individual fighter income are split equally among current teammates, including disconnected players with valid reservations, not expired or kicked ones; the remainder rotates by stable ID; participation and winner bonuses stay individual. Recommendation: accept, and allow the documented equivalent (immediate fractional accrual) if round-end settlement by team snapshot proves fragile. Consequences: money is conserved exactly across migration (the rotation cursor is recovery state); a disconnected teammate keeps receiving shares during the three-minute reservation.
6. **Objective scoring with teammates.** Default: one scoring rate per uncontested team per zone, not multiplied by teammates; any enemy contests; in FFA more than one distinct player contests. Recommendation: accept. Consequences: stacking a zone adds safety, not points.
7. **Round and cycle ties.** Default: an exact round tie is a draw (no round win or winner bonus; participation paid); cycle winner by map wins, then cumulative score, then shared winners; no sudden death. Recommendation: accept. Consequences: draws are possible on low-scoring maps, deliberately without extra time.
8. **Spawn protection with objectives, loot and hazards.** Default (GAME.md §11): protected players cannot be knocked back or advance enemy counters and cannot exploit protection on contested objectives; the exact interaction is open. Recommendation: protection blocks only other players' effects; a protected player neither scores nor contests a zone (counts as absent) until protection ends, which firing does; loot can be collected; environmental hazards and kill volumes still apply, and such a death is uncredited. Consequences: one rule shared by all systems; no invulnerable zone blocking; a protected player who walks into a hazard dies.
9. **Aura tier label.** Default: the 35-unit tier is labelled "Unstoppable!"; Super God Man is final; no Super Strong Man 2. Recommendation: accept. Consequences: cosmetic text and one announcer line.
10. **Nameplate default.** Inherited setting (all, teammates, opponents, disabled), default all, hidden behind geometry, 25 m range. Recommendation: keep "all". Consequences: opponents identifiable only in line of sight (no wallhack); each player can change it.
11. **Paintball colour.** Default: projectiles and splats use the shooter's team colour (FFA: player colour). Recommendation: accept. Consequences: readable shot ownership; at most eight decal colours to batch; team colours must stay distinct from hazard and objective colours.
12. **Loot respawn.** GAME.md: large stashes one-time, small pickups optionally respawn; BALANCE.md initial policy: all loot one-time. Recommendation: all loot one-time. Consequences: no farming and simpler exactly-once accounting across migration; less loot late in a round.
13. **Announcer audience.** Default: ordinary calls local; Super Strong Man and above global; only the highest newly reached tier is announced. Recommendation: accept. Consequences: everyone learns when a large bounty exists, which supports the bounty mechanic.
14. **Dodge details.** Default: 2.0 s cooldown per charge, sequential recovery with a progress bar, landing does not refill dodges, idle dodge goes forward relative to the view. Recommendation: accept. Consequences: a standing dodge is a forward dash for mobility; backward would be the more defensive alternative.
15. **Seed compatibility.** Default: saved seeds store the generator version and every generation parameter, including the original player count; the same layout is reproduced whatever the current roster. Recommendation: reproduce exactly when version and parameters match; when the roster exceeds the layout's spawn capacity or the generator version differs, warn and offer a new generation from the same seed, labelled as not a reproduction. Consequences: honest reproducibility; seeds saved early in the run may stop reproducing after generator changes.
16. **Endless map changes.** Proposed convenience: in endless the host may pick new seeds (random or from the library) between maps while builds stay frozen. Recommendation: accept. Consequences: one host control on the continuation screen; no economy effect.
17. **Numeric balance.** Delegated tuning within BALANCE.md with recorded rationale. Recommendation: accept the delegation. Consequences: values may change during the run; confirmed rules never change.

### Other decisions across the active documents

18. **Approval of the reconciled GAME.md, PROCEDURAL_GENERATION.md, BALANCE.md and TESTING.md** (CLAUDE.md §12, third item). ROADMAP.md revision 2 is approved; the other specification documents still need the owner's explicit approval before the authorization.
19. **GEN-17 loading policy.** Recommendation: before the 20-second overview the host waits for every client's validated arena up to a configurable timeout (initially 45 s) with visible per-player status; after the timeout the round starts and a late client is handled like a reconnecting player (reserved place, joins once its arena validates); a signature mismatch triggers one authoritative layout transfer, then an explicit error and reconnection. Consequences: one slow computer never stalls the group indefinitely, but may miss the overview and the start of a round.
20. **Procedural details** (PROCEDURAL_GENERATION.md §17). Size bands, gravity distribution, hazard forces, portal budgets, seed rotation length and objective rates are routine defaults recorded during the run. Two touch rules: portal self-hits (recommendation: your own shot returning through a portal is a self-hit: knockback only, no score, chain interrupted) and generation fallback (recommendation: after the bounded attempts, a simple guaranteed-valid arena derived from the same seed, announced as a fallback).
21. **Optional fun awards** (GAME.md §14: best marksman, highest aura, most ring-outs). Not in the roadmap. Recommendation: leave them out of run 01 (no unapproved scope); the owner can add them later.
22. **First playtest version.** `config/version` is 0.0.1 and the owner confirms later numbers. Recommendation: deliver run 01 as 0.0.1 (tag `PBZ-v0.0.1-run01-playtest`) unless the owner names another version.
23. **Real EOS with several identities during the run.** It needs a second Windows account or the laptop. Recommendation: keep the real part of NET-15 and NET-16 as HUMAN TEST REQUIRED at delivery unless the owner provides one during the run. Consequences: none on implementation; real multiplayer evidence comes from the human playtest stages.
24. **Visual references and logo direction.** Decided: the owner adds them before the authorization; PBZ-124 onwards (art and interface) depend on them.

## 8. Owner design decisions (2026-12-07)

The owner reviewed the 24 recommendations of §7 and approved them, with three modifications and one clarification. Recorded in GAME.md §17 and the affected sections of GAME.md, BALANCE.md, PROCEDURAL_GENERATION.md and TESTING.md.

**Approved as recommended:**
- Items 1–3, 5–19, 22 and 23. This includes:
  - stable-ground attribution clearing after 3 s;
  - shared team income with individual wallets;
  - the tie rules and the spawn protection rule;
  - all-player nameplates, hidden behind geometry, 25 m;
  - team-coloured paintballs and one-time loot per round;
  - the announcer audience and the 2 s dodge recovery (a provisional balance value);
  - the seed compatibility rule, endless seed selection and delegated numerical balance;
  - the GEN-17 loading timeout and recovery;
  - version 0.0.1 for the first playtest build;
  - real multiplayer EOS validated in the final human testing.
- Item 20's deterministic fallback arena: approved. It is announced clearly and every client receives the same authoritative arena.

**Modified:**
- **Item 4, team switching:** no end-of-round restriction. Players may switch through the Tab scoreboard throughout the round.
  - Individual upgrades, equipment, money and player state are kept.
  - Previously earned team points stay with the original team.
  - A switch restores no ammunition, gas, health-equivalent state or dodge charges, does not change aura progression and does not teleport. Health-equivalent state means enemy hit chains against the player; they are kept while the attacker remains an opponent.
  - The player keeps the assigned spawn until the next arena.
- **Item 20, portal self-hits:** a player's paintball returning through a portal may hit that player.
  - It applies directional knockback.
  - It behaves like friendly fire: no elimination through consecutive hits, no score, no aura, and the accuracy chain is interrupted.
  - A player can knock themselves into a hazard or off the map.
- **Item 21, fun awards:** a lightweight awards section on the final scoreboard, using statistics the game already collects. Examples: most headshots, most ring-outs, most objective removals, highest aura reached, most treasure collected.
  - No achievements framework and no persistent account progression.
  - Integrated into the existing results task PBZ-140 rather than a new task.
  - Implementation note: the host computes the awards from the authoritative cycle statistics when the final scoreboard is built.
    - Ties are shared, and a zero value gives no award.
    - The awards are part of the recovered results state.
    - The two counters the scoreboard does not show yet (highest aura tier reached and treasure value collected) are added to the per-player cycle statistics by PBZ-140, when aura and loot exist.

**Clarification (GEN-17):** a player already admitted to the session whose arena loads late may recover and enter the current round. This is recovery of an existing participant, not permission for new players to join an active session; late joining stays disabled.

**Specification approval:** GAME.md, PROCEDURAL_GENERATION.md, BALANCE.md and TESTING.md are approved with these modifications (revision 2 of each). Together with ROADMAP.md revision 2 this completes the third item of the CLAUDE.md §12 checklist. Visual reference materials will be supplied separately before the run.

**Task inventory:** no task added or removed; the denominator stays 176 and the acceptance IDs stay 144. Three tasks were reworded (ROADMAP.md §16; STATUS.md "Scope changes"):
- PBZ-049 adds stable-ground attribution clearing.
- PBZ-110 drops the loot respawn policy.
- PBZ-140 adds the final awards section, with UI-11 extended accordingly.

New centralized initial values in BALANCE.md §2: stable-ground recovery 3 s, arena loading wait 45 s.

**Checks after recording (documentation only, no code changed):**
- Roadmap and ledger integrity: PASS. 176 tasks, unbroken chain, all 144 acceptance IDs referenced and indexed, and the STATUS.md ledger matches.
- Document link and path check: PASS (only known false positives such as setting keys).
- Credential-value scan of 538 tracked files: PASS, 0 matches.
- No active issue-tracker mention.
- Progress: 0/176.

**Still required before the run:** the owner's visual reference materials and the separate master authorization. Implementation progress stays 0/176 (0.0%).

## 9. Owner's final artistic direction (2026-12-07)

The owner confirmed the visual reference package complete: eight images in `concept_art/`, untracked until the run starts.
- The owner's direction is integrated in a new `ART_DIRECTION.md` (subordinate to GAME.md), created because a separate document keeps art guidance out of every gameplay task's reading.
- Brief summaries and pointers were added to GAME.md (§1, §5, §13, §14, §15, §18), CLAUDE.md (role, authority table, run start, screenshot rule, graybox rule, presentation rule, verified tools), TESTING.md (GEN-06, UI-01, UI-06, UI-09, REL-01) and README.md.
- The written specifications stay authoritative over the images. `ART_DIRECTION.md` §2 lists, image by image, what the illustrations show that must not be implemented: health, mask durability, armor, accuracy, mods, three-tier equipment ladders, seven-round cycle and "equip" toggles.

**Roadmap correction (documented, permitted by the owner):**
- Added PBZ-180, the environment art pass in M08 after PBZ-137. Without it, no task gave finished art to biome props, hazards, traversal elements, loot or objectives: PBZ-083 in M05 comes before the M06 mechanics exist.
- PBZ-138 now follows PBZ-180 and also covers the GEN-17 loading screen.
- Twelve existing task scopes were reworded instead of adding tasks: PBZ-001, 083, 124, 133, 134, 135, 138, 141, 147, 148, 149 and 164.
- Denominator 176 → 177 (roadmap revision 3); acceptance IDs unchanged at 144. Progress stays 0/177 (0.0%).

**Tools verified on this PC:**
- Blender 5.2.2 LTS, GIMP 2.10, FFmpeg 9.0.2, Python numpy and scipy, and the Windows speech voices David and Zira.
- Audacity is GUI-only. No fonts are in the repository; Python PIL is not installed.

**Production limitations:** `ART_DIRECTION.md` §15 records them:
- script-built art without an artist or image generator;
- keyframed animation without motion capture;
- synthesized music and sounds;
- unverified redistribution terms for Windows-voice output;
- no redistributable fonts;
- no downloads without permission;
- screenshot-limited visual review;
- the main performance costs.

**Run-start steps for the reference package:** `ART_DIRECTION.md` §16 and PBZ-001. Commit the images with `concept_art/.gdignore`, verify the references, record the package complete, and keep the images out of the export (REL-01).
