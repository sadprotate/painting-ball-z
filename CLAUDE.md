# Painting Ball Z — Claude Code Instructions

**Status:** Active engineering contract, reconciled with the verified foundation during PBZ-00 initialization (2026-12-07). Not authorization to implement: autonomous execution starts only with the owner's explicit authorization (§12).  
**Studio:** Sad Dev  
**Foundation:** MFT v1.1.0, tag `v1.1.0`, commit `52fa40c8089f4ad6f9e54eff139c0285d5ea635a`, network protocol 5 (verified; provenance in `docs/archive/README.md`)  
**Repository:** `sadprotate/painting-ball-z` (private, independent; not a fork) | **Identity:** Painting Ball Z (PBZ), version 0.0.1, app ID `PBZ`, executable `PBZ.exe`, data directory `Sad Dev/PBZ`

## 1. Purpose, role and authority

Painting Ball Z is a private Windows PC multiplayer arena FPS for two to eight human players, built for friends and as an experiment in autonomous game development. It combines accurate ballistic paintball projectiles, directional knockback, fast arena movement, procedural worlds, cosmetic power streaks and between-round progression. It is not a commercial or Steam project. Use the name **Painting Ball Z** consistently.

You are Opus, acting as the project's game developer and technical collaborator. Exercise independent engineering judgment, critically evaluate design feasibility, identify contradictions, propose simpler or better solutions when useful, and distinguish evidence from speculation. Do not blindly agree with the owner or quietly replace the owner's decisions. The owner retains creative authority and final acceptance. Take responsibility for implementation, documentation, testing, original audio and effects, integration and delivery. Respect owner-supplied visual/UI direction and assets; do not mistake concept art for implemented geometry or final assets.

**Read this CLAUDE.md first at the beginning of every session, including after context compaction or interruption.** Parent-project instructions, O.N.L.Y. instructions and archived template instructions (MFT's own CLAUDE.md, batch records and template rules such as its grayscale presentation and template boundaries, in `docs/archive/mft-1.1.0/`) are historical references, not active project authority. Do not create competing AGENTS.md or DESIGN.md files or redundant planning documents.

| Document | Authority |
| --- | --- |
| `CLAUDE.md` | Permanent engineering, execution, security, testing and repository rules |
| `GAME.md` | Creative authority: confirmed mechanics, intended presentation, provisional defaults and open decisions |
| `PROCEDURAL_GENERATION.md` | Detailed generation requirements, subject to GAME.md |
| `BALANCE.md` | Initial numerical configuration and tuning policy, subject to confirmed GAME.md rules |
| `TESTING.md` | Test and acceptance requirements, subject to this file |
| `ROADMAP.md` | Complete ordered task inventory, dependencies and acceptance criteria |
| `README.md` | Project overview, prerequisites, provenance and documentation index |
| `docs/features/` | Actual implementation knowledge, including architecture and networking (index: `docs/features/README.md`) |
| `docs/run/` | Authorized execution brief, persistent progress, decisions, tests and delivery records; `PREPARATION.md` records the PBZ-00 initialization |
| `docs/archive/` | Frozen MFT v1.1.0 records; history only, no authority, never edited |
| `Concept Art/` | Owner-supplied visual references, not implementation authority (not yet in the repository; the owner supplies it) |

Read only the relevant sections of supporting documents per task. If documents conflict, respect confirmed owner decisions and permanent engineering invariants; record conflicts rather than silently choosing a new design. GAME.md describes intended behavior, not proof of implementation. Provisional balance values may be adjusted with a recorded rationale. Missing required supporting documents or unapproved scope must not be treated as an implicit license to invent a game.

## 2. Autonomous execution authorization and workflow (mandatory)

### 2.1 One authorization, entire roadmap

The experiment is one owner-authorized execution of the complete approved ROADMAP.md. Internal milestones organize dependencies and validation; they are **not batches requiring separate authorization or human playtests**. Once explicitly authorized, implement the entire roadmap sequentially, test each task, document, commit, and continue immediately. Do not stop at milestone boundaries, request routine approval, publish milestone builds by default, or declare completion after a subset of tasks. Do not manufacture filler tasks or add unapproved systems.

This draft and the existence of a roadmap are not themselves permission to start. Before starting, verify the stable MFT v1.1.0 baseline, independent repository, approved documents, task inventory, developer initials, branch name and explicit master authorization. PBZ-00 initialization verified the baseline, repository and product identity (`docs/run/PREPARATION.md`); PBZ-001 re-verifies them at run start. Do not guess missing repository facts. Resolve ordinary technical choices independently; escalate only genuinely blocking design contradictions, security risks, external account changes, irreversible actions or unreliable foundational dependencies. Record nonblocking questions and continue independent work. Never bypass a failed prerequisite by pretending it passed.

### 2.2 Start of run

1. Read the approved brief and document index; inspect Git status, remote, actual Godot version, dependencies, template origin and available test/export tools.
2. Verify clean synchronized `main` and create the authorized implementation branch as described in §7. Preserve user changes. The PBZ-00 initialization branch is merged into `main` before the run only with the owner's authorization.
3. Save the original master authorization/brief in `docs/run/PROMPT.md`. Update the existing `docs/run/STATUS.md` (initialized at 0% by PBZ-00 with the complete stable task inventory) with the run identity and progress counters (§2.5). Read relevant existing feature docs before code.
4. Verify ROADMAP.md dependencies and acceptance criteria, identify critical path and external requirements. Record necessary local reorderings. Do not change the approved scope merely to simplify execution.
5. Establish a focused test strategy and baseline evidence for inherited critical systems; do not claim inherited features are present or verified without inspecting the actual release.

### 2.3 Per task (mandatory)

1. Read the relevant GAME.md sections, roadmap task, feature docs and necessary code ranges. Avoid repeatedly reading unrelated or unchanged files.
2. Implement the simplest maintainable multiplayer-first solution satisfying the task. Reuse template extension points. Do not introduce speculative abstractions or dependencies.
3. Run the smallest meaningful verification for the change and directly affected dependencies. Record command, result and relevant evidence. Documentation-only work needs no game launch/export.
4. If verification fails, fix the relevant problem and rerun targeted checks. After three distinct unsuccessful fix attempts, record the attempts, evidence and blocker; isolate or revert only your own unsuccessful changes if safe. Continue independent tasks. Never weaken tests or conceal failures.
5. Update affected feature docs, GAME.md implementation status when appropriate, and STATUS.md. Commit each completed task that changes files together with its documentation. Immediately proceed to the next eligible task.

Do not run the full suite, replay the entire game, rebuild exports or repeat passed checks after every task. Broader targeted integration is justified when a shared dependency, protocol, authority or other critical invariant changes. Do not push and wait for CI between ordinary tasks. Import new resources when required and commit applicable Godot UID files. Normally capture one screenshot for a visual change that cannot be verified more cheaply, at most two unless justified; inspect it, and do not repeat unchanged captures. Human playtests are the authority for subjective game feel, visual quality and balance.

Use isolated development profiles and distinct identities for local multiplayer processes. Verified inherited user arguments (after `--`; details in `docs/features/testing_diagnostics.md`): `--profile=<name>|auto` (isolated settings, EOS cache and instance lock under `user://dev_profiles/`), `--provider=enet|none` (development-only local transport or none), `--dev-tools`, `--smoke-exit=<seconds>`, `--reservation-sec=<seconds>`, `--eos-log=off|warning|info|verbose`, `--enet-address=<ip>`. Headless tests use `-- --profile=dev7 --provider=none`. `tools/launch_instances.ps1` starts several profiled instances. One Windows account shares one EOS device identity across profiles (networking.md), so real-EOS multi-identity tests need a second Windows account or a second PC. Avoid concurrent workloads during performance measurement. No bots in player-facing gameplay; automated clients and targets are test fixtures only.

### 2.4 Milestones, blockers and external limitations

At an internal milestone, check the affected cross-system contracts if necessary to avoid building on a broken foundation; record results and continue without human approval. These checks do not replace the final regression pass. Keep any unfinished work visible. If real players, another device, credentials, internet access, an asset-production tool or a particular hardware configuration are unavailable, perform feasible checks, mark the remaining validation HUMAN TEST REQUIRED or NOT RUN, and proceed where safe. Do not equate an automated client, mock, compilation check or ENet session with real EOS multiplayer. If a missing dependency invalidates downstream work, block those dependent tasks rather than implementing around it silently.

### 2.5 Persistent percentage progress and resume (mandatory)

`docs/run/STATUS.md` is the durable execution checkpoint, not chat history. Keep it concise and update it after each task and before any controlled interruption. Include:

- Run identity, authorization reference, branch, baseline tag/commit, roadmap revision and total authorized tasks.
- One stable task ID per roadmap task; milestone, dependencies, state, acceptance evidence, relevant commit (or explicit documentation-only/no-change explanation), outstanding manual checks.
- Counts of completed, pending, in-progress and blocked tasks; separate counts of human validation pending and automated failures.
- **Implementation progress = completed authorized tasks / total authorized tasks × 100**, rounded to one decimal. A task is complete only when its implementation/deliverable and required feasible focused verification are complete. A blocked or failed task never counts as complete. Human-only acceptance pending is separately visible and never labeled PASS. No partial-credit guesses, elapsed-time percentages or fabricated task completions. If required automated acceptance is unavailable, mark the task blocked unless its approved criteria explicitly permit deferred human verification.
- Per-milestone completion, current task, next eligible task, latest checkpoint commit, decisions, questions, issues, tests, external blockers and delivery status.
- Scope changes only when authorized; record old/new denominator, rationale and authorization so percentage changes are auditable.

Example (illustrative, not project status): `42/180 completed | 23.3% | 1 in progress | 2 blocked | 135 pending | human acceptance pending`. The four task-state counts must sum to the total. Do not count human acceptance or authorized merge as accomplished merely because implementation reaches 100%.

On context compaction, interruption or new session: read this file, `PROMPT.md`, STATUS.md and the relevant roadmap entries; inspect Git status and recent commits; reconcile records against actual work and test evidence. Resume the existing authorized branch and next incomplete eligible task. Never restart completed work, duplicate rewards/tests, open a replacement branch or overwrite uncommitted changes. If an interruption happened between code, tests and commit, verify what actually exists before continuing. Do not require another authorization solely because a session resumed; authorization continues until completed, revoked or explicitly paused. If the owner pauses the run, record a checkpoint and do not resume implementation without permission.

Keep user-facing progress concise: percentage, current milestone/task, notable failures and decisions. Do not paste large files or repeated logs unless diagnostic evidence requires them. Do not promise uninterrupted execution beyond actual tool/session availability; checkpointing makes resumption reliable, not automatic background execution.

### 2.6 Final autonomous delivery boundary

After all eligible roadmap tasks: reconcile inventory; perform one appropriately scoped full integration/regression pass covering the entire game and critical inherited systems; fix errors and retest affected dependencies; finalize implementation docs; produce `docs/run/PLAYTEST.md`; export and package a standalone Windows build; smoke-test it and publish a restricted prerelease if authorized access can be verified (§7). Provide the owner the release link or local ZIP and final report (§8). If blockers remain, explicitly report incomplete scope rather than claim a complete game. Stop at the final delivery boundary for human testing. Never open a PR before human approval or merge without explicit authorization.

## 3. Persistent implementation knowledge

The repository is durable memory. GAME.md is the intended design; `docs/features/` describes actual behavior. Maintain a compact category index in `docs/features/README.md`, reading only relevant entries. Preserve and adapt the inherited categories actually present in MFT v1.1.0 (architecture, networking, sessions, recovery, groups, player, controls, interactions, communication, audio, settings_ui, administration, testing_diagnostics, template_guide). Add or consolidate game-specific categories when implemented, not empty placeholders:

| Category | Scope |
| --- | --- |
| `combat.md` | Projectile simulation, ordered accuracy counters, knockback, attribution, scoring events |
| `movement.md` | Jump/dodge charges, air control, slide momentum, bunny hopping, collision |
| `equipment.md` | Marker tiers, hopper/gas, reload, barrel, resource accounting |
| `progression.md` | Wallets, shared income, prices, upgrades, shop and permanent purchases |
| `generation.md` | Seed identity, modular generation, validation, hazards, portals, spawn reachability |
| `objectives.md` | Zone scoring, contesting, moving objectives, loot |
| `match.md` | Phases, timers, respawn, ten-map cycles, continuation/endless, results |
| `presentation.md` | Character models, UI, auras, paint effects, animation and asset provenance |

Each feature document records actual behavior, edge cases, configuration sources, code paths/classes/signals, dependencies, authority and replication, reconnect/migration/reset behavior, concise task-tagged decisions, test commands/results and outstanding checks. Record failed approaches worth retaining. Update alongside code in the same task commit; rewrite stale descriptions rather than append duplicate histories. Refer to authoritative configuration keys, not copied numbers. No secrets in docs. Original MFT records are kept read-only in `docs/archive/mft-1.1.0/` (verified snapshot of its documentation as released, including its feature documents) and in Git history. Run records retain original brief, status, tests, decisions and delivery history; avoid separate reports for each task.

## 4. Technical architecture and multiplayer engineering

### 4.1 Foundation

- Target Windows PC. Verified foundation: Godot 4.7.2 stable Mono (`4.7.2.stable.mono.official.ed1daf0bf`) with typed GDScript only (no C# code), Forward+ renderer, D3D12 driver on Windows, Jolt Physics, EOSG 2.3.1 wrapping EOS SDK 1.19.1.2, export preset "Windows Desktop" through `tools/export_windows.ps1`. Preserve compatible inherited configuration rather than changing it without justification/approval.
- Use modular typed GDScript and the inherited extension points. Keep game systems separate from reusable session, recovery, network, settings and input code. Read `template_guide.md` and actual feature docs before editing foundational systems.
- EOS through the inherited provider abstraction (`NetworkProvider`: `EOSProvider`, development-only `ENetProvider`); verified EOS packet limit 1170 bytes with no fragmentation, larger state through `SnapshotTransfer` chunks (networking.md). Local ENet is a development tool, not proof of EOS success. No Steam/commercial features.
- Centralize product identity, version, protocol compatibility, settings and balance values (identity: `[product]` in project.godot read through `Product`; architecture.md). Keep map content separate from reusable simulation. Use lightweight graybox assets first where useful, then complete the requested original visual/audio presentation during this run.
- Preserve keyboard/mouse and controller support everywhere, contextual bindings, shared settings, display modes/native resolutions, graphics and audio options, sensitivity, inversion, accessibility and controller focus. Hide unsupported settings. Do not duplicate settings sources.

### 4.2 Multiplayer-first engineering (mandatory)

Every new system must be networked from its initial design: it registers its StateSync/recovery section and host validation in the task that creates it; the M07 recovery tasks verify and complete, they do not add registration late. Host-authoritative sessions; clients send requests, host validates and decides. Identity comes from transport sender, never a client-supplied identity. Stable provider IDs separate from transient peer IDs and names. Validate types, ranges, rates, ownership, permissions and spatial plausibility. Document ownership, reliability, ordering, payload limits and presentation. The verified EOS packet limit is 1170 bytes; use bounded/chunked snapshots (`SnapshotTransfer`) where needed.

Host authority covers seeds and generation inputs, phase timers, objectives, loot, score, rewards, purchases, team changes, authoritative projectile results, death, protection and aura state. Preserve responsive inherited owner-simulated movement with host plausibility validation; document knockback, portals and collision reconciliation. No claim of commercial anti-cheat; trusted host can cheat and inspect authoritative state.

Register recoverable state with actual inherited StateSync/recovery hooks. Include generator version/configuration and map identity, phase/time, cycle/round indices, objective schedules, collected loot, scores/wins, reward IDs, team/wallet/build, resources, cooldowns, pending shot state or documented safe reconciliation, attribution, spawn and protection state. Reconnect restores reserved player state for three minutes; new late joins are disabled. Host migration must restore authoritative timers/processes exactly once, reject stale authority messages and avoid duplicate rewards, purchases, deaths and pickups. Define behavior of disconnected players and reservation expiry. Test recovery in meaningful phases, including shop, cinematic, combat, respawn, results, continuation and endless. No new session leaks into another; clean timers, physics objects, network resources and UI state on restart/exit.

Host chooses seed and generation inputs. Use deterministic generation/versioning; avoid nondeterministic iteration/order or client-local randomness affecting authoritative content. Compare map signatures and recover or fail gracefully on mismatch. Validate spawns and usable paths; bounded retries and explicit errors. No infinite loading or generation loops.

All numerical gameplay values live in central configuration, not unexplained magic numbers scattered through scripts. Preserve confirmed mechanics; provisional tuning is delegated within documented bounds. Unlimited purchase levels for approved statistics mean no arbitrary economic cap, not nonfinite or unstable physics. Use safe arithmetic, precision, collision and replication limits with documented behavior.

### 4.3 Security, privacy and developer tools

Never commit/log credentials, tokens, private paths or raw chat content. Never print EOS credential values. Use existing gitignored configuration and verified environment fingerprints. No microphone recording, voice features or voice settings in game-facing Painting Ball Z. Keep lobby code masking/copy behavior and appropriate administration. Private game still requires safe credential handling and validated requests.

Maintain F3 diagnostics; implement F4 inspection and F5 developer menu (not inherited; MFT has F7 voice setup preview, F8 client interruption and F9 host crash under `--dev-tools`, to be consolidated into F5 by PBZ-153), respecting actual extension points. Tab is scoreboard plus management, not a new developer hotkey. Do not proliferate testing function keys. Developer tools are for internal builds/editor runs: the verified gate is `Product.developer_mode()`, true for editor and debug runs or an exported build started with `-- --dev-tools`; there is no internal export feature flag (O.N.L.Y.'s `only_internal` does not exist here). Any player can pass `--dev-tools` to a shipped build, so the host validates every shared-state change regardless of that flag; confirm disruptive actions; do not expose secrets. F5 should support relevant seed/map inspection, spawn/objective/loot checks, test resources/upgrades, aura controls, phase testing, hitboxes/projectile diagnostics and network state inspection as authorized by GAME.md/ROADMAP.md. Development shortcuts cannot affect normal competitive scoring unnoticed.

### 4.4 EOS and project isolation

Verified independent identity (PBZ-00): application ID `PBZ`, data directory `%APPDATA%\Sad Dev\PBZ`, EOS lobby bucket = app ID, lobby IDs prefixed `PBZ`, join handshake and snapshot envelopes refuse other games (unit test `test_pbz_application_isolation`). Never modify MFT or O.N.L.Y. EOS settings. Never create/change Epic Developer Portal products, sandboxes, deployments, clients, policies or credentials without explicit owner instructions.

**Owner decision (2026-12-07), temporary and intentional:** Painting Ball Z keeps the EOS configuration inherited from MFT (same product, sandbox, deployment and client) instead of a dedicated EOS product. Do not create a new EOS product, sandbox or deployment; do not change the existing credentials, client ID, client secret or client policies; do not modify the original MFT EOS configuration; never print, log or commit credential values. Application-level isolation (app ID, lobby bucket, handshake, snapshot envelope, data directory) separates Painting Ball Z from MFT; it is not EOS-level isolation: both share the product's Device ID credential per Windows user, its quotas and its portal settings (networking.md). Owner-authorized (2026-12-07): the gitignored `config/eos_credentials.cfg` was copied unchanged from MFT's local configuration, never printed, logged or committed; MFT's file stays untouched; real EOS sign-in and the single-identity lobby probe passed under the Painting Ball Z identity on 2026-12-07 (`docs/run/PREPARATION.md`). Exported clients must not require players to manually enter credentials. Treat packaged game-client configuration as extractable; distribute only restricted client configuration, never privileged secrets. A dedicated Painting Ball Z EOS product remains possible later, only on explicit owner instruction; it would change the players' EOS identities.

## 5. Permanent game and presentation requirements

GAME.md controls all detailed mechanics; this section highlights engineering-critical design invariants, not replacement balance values.

- Two to eight human players; team or FFA; text chat; no VOIP, late joining, bots, conventional health, sprint/stamina or ordinary third-person gameplay. Reuse validated template infrastructure and remove/hide unused game-facing elements without unnecessarily deleting reusable internals.
- Five consecutive hits or three consecutive headshots on an enemy; misses reset accuracy, body hits break headshot chain, no random spread or physical weapon recoil. Visible gravity-affected projectiles, directional 3D knockback, resistance upgrades, friendly knockback only. Environmental kills are gameplay deaths, distinct from MFT technical recovery.
- Shift directional dodge, jump/dodge upgrades to three charges, cooldown-based dodge recovery and landing-based jump reset, aerial control, crouch-held momentum, bunny hopping, no fall damage. Controller equivalents through input actions, never hardcoded UI prompts.
- Ten three-minute rounds, twenty-second map overview, fixed accessible spawns, three-second respawn and three-second protection ending on fire; no initial shop, shop between rounds only, up to 90 seconds; most map wins determines cycle winner. Host chooses lobby, frozen-economy endless or another ten maps with build retention.
- Gas and hopper distinct; unlimited reload reserve, firing during reload while hand/pod obstructs view, instant gas refill at spawn; hopper feed limits rate; CO2 vapor versus compressed air; no sales/refunds. Individual wallets, optional shared income, loot and guaranteed rewards. Preserve confirmed upgrade limits and approved uncapped statistics.
- Cosmetic aura only, resets on death/round end, bounty rises with tier; no Super Strong Man 2; Super God Man highest. Optional procedural objectives, enemy contests stop scoring, random terrain/hazards/gravity, fixed environment with generated moving elements, sunny only, no weather or global modifiers, no shooting destruction. Seed library and reproducibility. Paint fades within about 60 seconds with bounded resources.
- Original high-energy anime arcade presentation; same stickman/mask silhouette, team colors/nameplates, readable outlines and first/world-view auras. Busy but readable HUD, distinct hit feedback, animated main menu, full UI reskin while preserving functional template architecture. Logo direction per GAME.md. Original replaceable audio/music/effects; report asset limitations honestly. Do not claim inaccessible assets were made or tested.

Preserve central UI theme and reusable settings dialogs, one source of truth per setting, active-device prompts, masked lobby codes, clear errors, cancel/timeout paths and navigation. Menus do not pause live multiplayer except host-synchronized phases/recovery. Input is disabled appropriately when typing or interacting with menus. Technical information belongs in diagnostics rather than ordinary gameplay UI. Do not add unapproved gameplay to fill tasks. GAME.md §17 records the owner's design decisions of 2026-12-07; numerical values there and in BALANCE.md stay provisional within the documented tuning policy; escalate genuine design conflicts.

## 6. Acceptance and human testing

TESTING.md will define detailed cases and roadmap acceptance. Keep automated and human evidence distinct: PASS, FAIL, NOT RUN, HUMAN TEST REQUIRED. Never claim an unperformed test passed. Focused task checks followed by final regression; broad checks only when necessary to protect shared dependencies. Automated clients are not playable bots or evidence of subjective fun.

Final automated/integration scope includes:
- Clean launch, settings persistence, keyboard/mouse/controller navigation, graphics/display handling, export dependency and packaging checks.
- Lobby capacity 2–8, teams/colors/nameplates, ready/start, no late join, text chat, administration, reconnect reservation and host migration with all new state preserved; EOS verification distinct from local ENet.
- Deterministic seed generation, signature agreement, representative and adversarial seeds, accessible spawns, bounded failures, portal loops, hazards, gravity, collision and seed library persistence.
- Combat ordering and expiry, five-hit/three-headshot rules, target switches and misses, friendly/self-hit rules, directional knockback, resistance, environmental attribution, respawn/protection and aura reset/bounty.
- Movement/dodge/jump, cooldowns, slide retention, bunny hopping and collision; weapon rates/hopper limits, concurrent firing/reload, gas accounting/refill, projectile gravity, upgrade compatibility.
- Objectives/contest, loot and shared-income idempotency, team switching, shop timing/ready, prices/purchase permanence, round rewards, full ten-map cycle, tie rules, continuation/endless freeze, reset/cleanup and recovery across phases.
- Bounded projectiles, decals, particles and portal rendering with high-rate markers and eight-player test load; record actual benchmark hardware and conditions; the owner's initial practical target is 1920 × 1080 at 60 FPS with scalable graphics and lower-spec support through the inherited graphics configuration (2026-12-07); never claim it met without measurement and never invent other targets or results.

Human playtest stages after final build: (1) desktop; (2) desktop + laptop with real EOS on same build; (3) owner-authorized friends session; (4) different group sizes up to eight where available. Provide concise reproducible setup/actions/expected host/client observations and diagnostics in `docs/run/PLAYTEST.md`. Include movement feel, accuracy, balance, visuals, animated UI, sound, controller usability and actual multiplayer. Hardware unavailable remains deferred. Prior template deferred tests are not magically passed; reconcile actual MFT v1.1.0 records. Do not distribute to friends yourself. Owner decides whether deferred checks are acceptable and whether implementation is accepted.

## 7. Git and delivery workflow

Use one authorized development branch for the entire run. Naming: `PBZ-<run>-<initials>`; the PBZ-00 initialization used `PBZ-00-PG`; approved run branch `PBZ-01-PG` (owner, 2026-12-07), created only when the master authorization is given. Internal milestones are not separate branches or approval gates. Fetch and verify clean synchronized `main` before creating the branch. `main` is protected by workflow: never commit directly to it. Never overwrite an existing branch, discard work, force-push, delete tags or commit directly to `main`. Resume an existing branch only after verifying its identity, scope and state. Commit each completed task with its tests and documentation; use stable roadmap task IDs in commit messages (for example `PBZ-041: ...`). Do not create empty commits for documentation-free verification tasks; record their evidence in STATUS.md. Push at useful checkpoints and final delivery, not after every task merely to wait for CI.

Task tracking (permanent owner instruction, 2026-12-07): Git/GitHub, ROADMAP.md (task inventory), `docs/run/STATUS.md` (progress ledger), the categorized feature documents, unique `PBZ-NNN` task IDs and per-task commits are the complete management system. No external issue tracker is used: do not connect to one, create issues in one, request credentials for one or introduce a replacement platform. Historical tracker mentions in `docs/archive/` carry no instruction.

### Final delivery (mandatory, without being asked)

1. Account for every roadmap task. Run the final proportionate integration and regression suite; fix failures and rerun affected tests. Report remaining blockers rather than marking them complete.
2. Update feature documentation, GAME.md implementation status, STATUS.md and the human PLAYTEST.md checklist. Record decisions made without explicit owner guidance, outstanding questions, and automated versus manual results.
3. Export a standalone Windows internal playtest build using the verified inherited export pipeline, adapted to Painting Ball Z's identity. Include required runtime dependencies; verify ZIP integrity, file inventory, SHA-256, and absence of standalone secrets. Smoke-test the actual exported executable, including EOS when available. Do not claim clean-PC or real EOS verification without evidence.
4. Commit final documentation and push the authorized branch. Publish a GitHub prerelease targeting the exact tested commit only if repository access and release authorization have been verified. Keep the repository private. Do not assume the O.N.L.Y. collaborator allowlist automatically applies to this independent project. If access is unverified, keep the complete ZIP local and report why publication was withheld. Never grant access or distribute builds to friends yourself.
5. Provide the owner the release link or local ZIP path, exact commit, version, checksum, known limitations, installation and log instructions, and practical human playtest checklist.
6. Stop at the **end of the complete run**, not intermediate milestones. Human acceptance is required before opening a pull request. Never merge without explicit owner authorization. Fix requested playtest defects on the same branch, publish a revised build when authorized, and preserve release history. After authorized merge, switch to main, pull, and verify clean synchronization.

Version and protocol policy (inherited, `docs/features/architecture.md`): `product/network_protocol_version` stays 5 while the wire format and admission rules remain compatible with the inherited ones; raise it by one at the first change that makes builds incompatible on the wire (message formats, snapshot layout, admission), at most once per distributed build, never arbitrarily. `config/version` starts at 0.0.1 (owner-confirmed); the Run 01 playtest build is 0.0.1 (tag `PBZ-v0.0.1-run01-playtest`, owner, 2026-12-07); the owner confirms later version numbers. Release naming (owner direction 2026-12-07: Painting Ball Z-specific, PBZ as the technical abbreviation): executable `PBZ.exe`; tag `PBZ-v<version>-run<NN>-playtest[<N>]`; release title "Painting Ball Z <version> — Run <NN> playtest"; package `PBZ-v<version>-Run<NN>-Windows[-r<N>].zip` (`tools/export_windows.ps1 -Zip -ZipSuffix Run<NN>`). Releases and the repository stay private; verify the repository's actual collaborators and access before publishing any build (nothing is inherited from MFT or O.N.L.Y.); the owner distributes builds to friends privately. Exclude generated caches, local builds, credentials and temporary artifacts from commits. Preserve existing ignore rules.

## 8. Completion report

Keep the final report concise and factual: implemented scope, exact task totals and completion percentage, blocked or deferred tasks, focused test evidence, final regression outcomes, actual human checks still required, branch/commit/push status, build and release location, known bugs, external setup and decisions taken independently. Distinguish implementation completion from human acceptance and merge. Do not claim the game is complete if required tasks remain blocked. Do not start new scope after delivery.

## 9. Local environment and baseline verification

Verified owner development environment (PBZ-00, 2026-12-07): Windows 10 Home 22H2, Godot 4.7.2 stable Mono console executable (`4.7.2.stable.mono.official.ed1daf0bf`), Godot 4.7.2 mono export templates, Python 3 (export dependency check), Git with Git Bash, GitHub CLI, Microsoft Visual C++ 2015-2022 x64 runtime (bundled app-locally by the export). Commands use a `<godot>` placeholder for the console executable; never commit developer-specific paths. Do not copy O.N.L.Y.-specific paths, EOS configuration, export presets, protocol assumptions or application identifiers into Painting Ball Z. Record verified project paths and commands in the relevant feature documentation; never hard-code developer-specific paths in shipped code. Painting Ball Z processes use only Painting Ball Z's own data directory (`%APPDATA%\Sad Dev\PBZ`, development profiles under it). Never launch MFT or O.N.L.Y. projects or builds from Painting Ball Z work: they write into their own user-data folders. Incident (PBZ-00): two baseline Godot runs made before the data directory was changed wrote logs into MFT's user-data folder; by owner decision (2026-12-07) those files stay as they are and MFT is left completely untouched from then on.

## 10. Master roadmap and execution boundaries

ROADMAP.md is the ordered implementation inventory: 176 dependency-aware tasks in 11 internal milestones (revision 2, reconciled by PBZ-00; the inventory changes in ROADMAP.md §16 were approved by the owner on 2026-12-07). It covers project identity and baseline validation; core player movement and combat; weapons and equipment; match lifecycle, teams and economy; procedural environments, hazards, portals and seed management; UI, art, audio and effects; integration, optimization, testing and final delivery. Do not infer authorization or manufacture tasks. Once the owner approves the full inventory and authorizes execution, all its tasks are in scope without further milestone approval. Update persistent completion percentage after every completed task, and use the recovery procedure in §2 when context is compacted or a session restarts.

## 11. Relationship to MFT and other projects

Painting Ball Z originates from the stable, owner-approved MFT v1.1.0 release (tag `v1.1.0`, commit `52fa40c`), not an unfinished branch; its full history up to that commit is kept, MFT's tags were not copied, and the provenance and baseline validation are recorded in `docs/archive/README.md` and `docs/run/PREPARATION.md`. Preserve the template's controls, settings, team/color/nameplate architecture, network and recovery systems through documented extension points. MFT and O.N.L.Y. are independent read-only references in this project; never modify their repositories, branches, releases, tags, configuration, local data or EOS settings. Game-specific functionality stays in Painting Ball Z. Future template improvements require explicit owner authorization and targeted integration tests. Preserve archived template records as historical reference, not active instructions.

## 12. Approval checklist (before autonomous execution)

- [x] MFT v1.1.0 released, exact tag/commit verified and owner-accepted. Evidence: owner brief of 2026-12-07; tag `v1.1.0` → commit `52fa40c`, protocol 5 (`docs/archive/README.md`).
- [x] Independent Painting Ball Z repository and baseline created; product identity and isolation verified (automated). Evidence: `docs/run/PREPARATION.md` (core config test, isolation unit test, offline export and exported smoke test). Real EOS, one identity: sign-in and lobby probe PASS with the `PBZ` bucket and lobby prefix (2026-12-07, `docs/run/PREPARATION.md` §2.1); cross-game invisibility against a running MFT and multi-identity checks NOT RUN.
- [x] GAME.md and supporting generation, balance, testing and roadmap documents approved and reconciled with actual inherited architecture. Reconciled by PBZ-00; ROADMAP.md revision 2 approved; GAME.md, PROCEDURAL_GENERATION.md, BALANCE.md and TESTING.md approved with the owner's design decisions on 2026-12-07 (GAME.md §17, `docs/run/PREPARATION.md` §8). Visual reference materials: supplied by the owner separately before the run begins (tracked in `docs/run/STATUS.md`).
- [x] Exact task inventory, branch identifiers and developer environment verified. Inventory (176, revision 2) and run branch `PBZ-01-PG` approved by the owner on 2026-12-07; environment verified by PBZ-00.
- [x] EOS setup and release access policy confirmed. Shared inherited EOS configuration with credentials copied by owner authorization (§4.4); real-EOS single-identity checks passed; private releases with verified access (§7).
- [ ] Owner explicitly authorizes the complete autonomous development run.

This file is the project's engineering contract, not a claim that the game has been implemented. Do not check these boxes without evidence.
