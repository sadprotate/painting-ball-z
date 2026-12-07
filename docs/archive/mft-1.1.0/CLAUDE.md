# MFT — Claude Code Instructions

## 1. Purpose and scope

MFT (Multiplayer First-person Template) is a reusable Godot 3D multiplayer foundation for Windows PC, supporting solo testing and up to eight connected players. It is a technical template, not a finished game. Mimic and future games will be separate projects derived from MFT. Do not implement game-specific mechanics, story, enemies, difficulty, or content. Reusable party and team infrastructure, player skin colours, team and party text chat and player nameplates are part of the template since v1.1.0 (§5, §11). A future game may have its own GAME.md.

**Read this CLAUDE.md first at the start of every session, including resumed sessions, before inspecting code or other project documentation.** This is the single standing instruction and requirements file for MFT; other CLAUDE.md files that Claude Code loads from parent folders belong to other projects and do not apply. Follow its directions to load only relevant feature and batch records. Do not create AGENTS.md, DESIGN.md, GAME.md, or standalone root-level planning files for MFT. Create the feature and batch records described below as work progresses. The user's current task batch determines what to implement now; the full scope below is not an instruction to implement everything immediately.

## 2. Development workflow and efficiency (mandatory)

The user will provide substantial numbered development batches (`00`, `01`, `02`, …) split into smaller ordered tasks, each batch on its own branch under the Git workflow in §7. Work through the authorized batch sequentially, respecting dependencies. The priority is reliable progress with low token usage and minimal unnecessary testing.

At the beginning of a batch:
- Inspect the project and relevant existing code, installed Godot version, dependencies, and Git status. Avoid repeatedly reading unrelated files or rediscovering information already established.
- Identify the ordered tasks and their acceptance criteria. If the batch already supplies an order, follow it unless a dependency makes that impossible.
- Save the original batch brief in `docs/batch<NN>/PROMPT.md` (e.g. `docs/batch00/`) and maintain `STATUS.md` beside it, with one checkbox per task and sections for Decisions, Questions, Issues, and Check at the end. The batch number and developer initials come from the developer; ask if either is missing and never invent them. On resume, read these records and inspect Git status; do not restart completed work.
- Read relevant feature documentation before opening implementation files. Search for specific symbols and read only necessary code ranges; avoid rereading unchanged files. Group necessary design questions before starting. Resolve routine implementation choices independently; ask before irreversible or cross-system decisions. Defer nonblocking questions and continue independent tasks.

For each task:
1. Implement only the requested change using the simplest maintainable solution.
2. Run the smallest meaningful test that verifies that change. Include directly affected integration checks only when necessary. Use quick parse, startup, or targeted automated checks as appropriate.
3. If the focused test fails, fix the relevant problem and rerun that test. Avoid unrelated refactoring. After three distinct attempted fixes with targeted verification, record the failure, attempted approaches and blocker; move to independent tasks. Do not conceal failures or weaken tests to pass. If necessary, undo only your own isolated unsuccessful changes without discarding user work.
4. Update the affected feature docs and batch STATUS.md, recording what changed, tests and results, and remaining manual checks. Commit the task and its documentation together on the batch branch. Proceed immediately to the next task; do not stop for approval between ordinary tasks.

**Do not run the entire test suite, replay the entire template, rebuild all exports, or repeat already-passed acceptance tests after every task.** Broader checks are justified during a task only if a shared dependency, networking protocol, or critical invariant changed and the check is necessary to avoid building on a broken foundation.

Do not rerun a passing test unless relevant code has changed. Test direct callers and shared dependencies when affected; defer unrelated checks to the final pass. Run imports when needed for new scripts/resources and commit generated Godot UID files when applicable. Do not push and wait for CI between tasks. Screenshots are for visual changes that cannot be checked more cheaply: normally one after image, at most two per task unless justified in STATUS.md; inspect each image, and do not repeat unchanged captures. Leave most visual and experiential checks to humans. Allow simultaneous Godot instances for deliberate multiplayer testing, with distinct identities and isolated instance configuration where needed. Avoid concurrent workloads during performance benchmarks.

When a task needs real players, microphones, another device, external credentials, or internet conditions not available to Claude, perform the feasible focused checks, mark the remaining test as HUMAN TEST REQUIRED, and continue with independent tasks. Never treat a mock, compilation check, or single local client as proof of real multiplayer functionality. If an unverified dependency makes later work unreliable, report the blocker rather than pretending it works.

After completing the entire batch (mandatory, in this order; details in §7):
- Complete every assigned task with its focused tests.
- Perform one proportionate integration/regression pass covering changed systems and critical shared behavior; run a broader suite here if useful, not after each task.
- Fix implementation errors and regressions found, and retest the affected behavior. Do not repeatedly rerun unrelated tests.
- Update the feature documentation and save a concise completion report in STATUS.md and, when applicable, a practical human playtest checklist in `docs/batch<NN>/PLAYTEST.md`, only at the end of the batch. Include setup, actions, expected observations on host/client, and diagnostic information to collect. Distinguish desktop/laptop tests from tests needing more players.
- Export an up-to-date standalone Windows build, verify its runtime dependencies, and package the complete build folder into a ZIP.
- Push the batch branch, then automatically create a GitHub prerelease targeting the tested, pushed commit, attach the Windows ZIP, and give the owner the release link. The owner must never need to ask for a downloadable build.
- Stop at the batch boundary. Human multiplayer testing and approval occur before starting the next batch or opening a pull request. If human testing requires corrections, fix them on the same branch and publish an updated playtest prerelease.

Keep explanations, logs, and progress messages concise. Do not paste large files, verbose logs, or repeated summaries unless needed for diagnosis. Reuse existing tools, code, and tests; avoid unnecessary dependencies, abstractions, and speculative features. Efficiency must not come at the cost of correctness, security, or truthful test reporting.

## 3. Persistent implementation knowledge (mandatory)

Maintain short, categorized feature documents under `docs/features/` as features are implemented. The repository is the durable memory across Claude/Opus sessions. Keep an index in `docs/features/README.md` with one line per existing category and its purpose. Read the index and only the relevant category docs for the current task; do not import all documents into context automatically.

Suggested categories (create only when needed; consolidate related features):

| File | Scope |
| --- | --- |
| `networking.md` | EOS integration, authentication, transport, identity, provider abstraction |
| `sessions.md` | Lobby discovery, codes, readiness, match lifecycle, late joining, reconnect, host migration and state recovery |
| `groups.md` | Parties, teams, player skin colours and their lobby interface (v1.1.0) |
| `controls.md` | Keyboard, mouse, controllers if supported, bindings, sensitivity, inversion and input handling |
| `player.md` | Movement, stamina, cameras, player synchronization, animations, skin colour application and nameplates |
| `interactions.md` | Shared physics, pickup/throw, doors, lights, signs and object authority |
| `communication.md` | Voice and text, audio routing, proximity, occlusion, mute and microphone behavior |
| `audio.md` | Audio buses, volumes, centralized audio resources, generated placeholder sounds/music and their replacement |
| `settings_ui.md` | Menus, graphics/audio preferences, persistence and UI conventions |
| `administration.md` | Host permissions, kicks, voting, global mute and match controls |
| `testing_diagnostics.md` | Test map, test commands, diagnostics, multi-instance setup and human verification procedures |

These are category boundaries, not a mandate to create empty files. Keep related features together (for example, never create separate keyboard and mouse documents); split a category only if it becomes unwieldy and update the index. Do not imply controller support is required now merely because it belongs in controls.md if added later.

Each category document must describe the current implementation, including:
- Purpose, behavior, rules, edge cases and configuration sources.
- Relevant script/scene paths, classes, functions, signals, interfaces and dependencies; enough to locate code without rescanning the project.
- Important technical decisions, rationale, and compact dated or batch/task-tagged change history.
- Targeted test commands and names, expected results, known issues, and outstanding human checks.
- Failed approaches or provider limitations worth remembering, with evidence and alternatives when known.

Update the relevant category docs after every implemented task, in the same commit as the code when Git is available. Rewrite stale descriptions to reflect current behavior; keep decision history short rather than appending duplicate implementation descriptions. Refer to authoritative configuration keys instead of duplicating values. If documentation disagrees with code, investigate the affected scope and record unresolved discrepancies. Never store secrets or raw voice data in documentation.

Batch records preserve the original prompt, progress, decisions, unresolved issues and playtest results. On human feedback, fix on the same authorized branch, update category docs and STATUS.md, and revise PLAYTEST.md with only the necessary rechecks. Do not create additional reports for every task when STATUS.md and the feature docs suffice.

## 4. Technical architecture

- Use the installed Godot version; confirm actual engine and extension compatibility before integration. Target Windows PC. Preserve the existing project renderer unless a change is necessary and approved.
- Use modular, preferably typed GDScript with clear boundaries between networking, session/lobby management, player controller, interaction, voice/text chat, settings, UI, and test map.
- Use Epic Online Services (EOS) initially. Verify the actual Godot integration supports the necessary authentication, lobby, peer transport, and voice capabilities; do not assume SDK features are exposed by the extension. Isolate provider-specific code to facilitate future Steamworks integration. A local ENet test path may be added when requested or useful to an authorized task; do not confuse it with verified EOS networking.
- Use player-hosted, host-authoritative sessions. Keep stable player identities separate from transient peer IDs. Validate client requests and permissions on the host. Keep world state serializable and transferable from the beginning so late joining and host migration do not require a fundamental rewrite.
- Avoid hard-coded credentials, IDs, private paths, and secrets. Use documented local configuration and safe placeholders; never commit secrets. If external setup is required, give the user precise instructions and identify what remains unverified.
- Use lightweight placeholder assets, not production art. Keep gameplay parameters configurable and test-map code separate from reusable systems.

## 5. Template requirements

### Permanent design requirements
- All interfaces are intentionally bland, neutral, grayscale and square, using one centralized, replaceable UI theme. No decorative artwork, game-specific branding or animated backgrounds. Player and team skin colours (v1.1.0) appear only on the actual character model, never in the interface: no coloured buttons, swatches, icons, nameplates or team indicators; colour, team and party names are shown as grayscale text.
- Clean interface design (Batch 04): every interface is clean, neutral, readable, consistent, minimal, logically organized and easy to customize. Use consistent menu dimensions, margins, spacing, typography, button placement and navigation (the shared theme and screen/dialog helpers). Show only what the player needs for the current action; detailed technical information belongs in the F3 overlay and diagnostic logs, not in ordinary menus or the gameplay HUD. Player-facing errors are short and understandable. No unnecessary popups or confirmations; confirmation dialogs only for genuinely disruptive or destructive administrative actions. Avoid cluttered menus and excessive status text. Never introduce a specific game's visual identity.
- Settings and input design (Batch 05): one reusable settings interface (main menu, lobby and in-game menu open the same component) with a clean, bland, neutral, consistent look, readable text, consistent menu dimensions, margins, alignment, spacing, navigation and button placement, and only the information the player needs. One setting, one location, one source of truth: no duplicated settings, defaults defined centrally (the settings schema and the gameplay resources it reads), never in UI scripts. Never expose an unsupported or nonfunctional setting; hide it and document the extension point instead. No unnecessary confirmation popups (only for genuinely disruptive actions such as Reset All Settings or an unconfirmed display change). No game-specific visual identity and no artistic polish. Technical information belongs in F3 and the logs. Settings stay easy for future game developers to register, hide, re-default and restyle. Contextual input prompts always show the player's configured bindings for the active input device, never hard-coded key names. The prohibition of automatic gameplay tutorials (below) still applies.
- Basic generated placeholder audio and neutral menu music are required; every audio asset must be easily replaceable.
- Centralized product configuration: a developer changes game identity (name, version, network protocol version, studio) and EOS credentials without modifying networking source code. Exported players never supply EOS credentials manually.
- No infinite loading screens. Every asynchronous network operation handles success, failure, timeout and cancellation. Every menu has an appropriate navigation or exit path. Leaving or cancelling a session cleans up underlying network resources.
- Player character input is disabled while typing in chat or using menus. Menus never pause the multiplayer world.
- Player names stay separate from authenticated network identities. Names appear in lobbies, chat, administration, diagnostics and, since v1.1.0, on player nameplates (§5 "Player controller and synchronization"), which reuse the synchronized roster name. The earlier prohibition of nameplates was removed in v1.1.0.
- No automatic gameplay tutorials or control hints (e.g. a fading WASD/sprint key list) in the template HUD; future games add their own. Contextual interaction prompts, readable signs, chat, stamina, crosshair and diagnostics stay (Batch 03 round 3, UI-001).
- Streamer-safe lobby codes: every on-screen lobby code (lobby, in-game menus) is masked by default with a Show Code/Hide Code toggle and a Copy Code action that copies the real code without revealing it. Diagnostic overlays always mask it. Codes never appear in chat, notifications, copy confirmations or error messages. The reveal choice resets to hidden for every new lobby or session. Use the shared code display component for all future code displays.
- Preserve the full roadmap (§10) without implementing future batches prematurely.

### Permanent template boundaries
MFT never implements: health, damage, combat, weapons, death mechanics, enemy AI, inventory, character classes, sanity or infection, game-specific objectives or progression, manual object reset controls, game-specific artistic direction, match timers, match countdowns, match duration settings or add-time controls, scoring, kills, deaths, rankings or scoreboards, voice cloning, impersonation or game-specific voice transformation, and permanent microphone recordings. Future games define their own match rules, scoring, timers and communication restrictions. Since v1.1.0 MFT provides reusable party and team infrastructure, player skin colours and player nameplates; what teams mean in play (team scoring, friendly fire, team objectives, team-specific abilities, team spawning rules, victory or defeat conditions) stays game-specific. Nameplates identify players only: never health, armour, levels, ranks, damage or other combat information. No team, party or private voice channels. Out-of-bounds recovery is a technical safety mechanism, not a death or health mechanic. Gameplay noise events are infrastructure for future listeners; MFT ships no AI that consumes them.

### Menus and settings
- Main menu: Host Game, Join Game (browser/code), Settings, Exit. Lobby and in-game pause menus provide settings and appropriate leave/disconnect actions.
- Persist local preferences: resolution, window/fullscreen mode, VSync, FPS cap, graphics quality, shadows and other supported rendering settings; include a low-spec preset.
- Audio: master, music, sound effects, ambience, voice, microphone input/output selection where supported, microphone gain/test, push-to-talk/open mic and activation threshold.
- Controls: keyboard/mouse rebinding, horizontal and vertical sensitivity, independent X/Y inversion, FOV and optional camera effects. Support first-person and toggleable third-person camera.

### Online lobbies and session lifecycle
- Up to eight players; configurable capacity and late-join permission. Player-hosted public/private lobbies, public browser, unique join code, display names, roster, host indicator, ready/unready, leave and host kick.
- Host can start when the required players are ready. Support loading, active match, restart, return everyone to lobby and end session. No match timer (permanent boundary).
- Lobby voice and text chat available immediately upon joining, allowing microphone adjustment before a match. In-game text chat and proximity voice are supported.
- Parties and teams (v1.1.0, each can be disabled by developers): lobby parties (create, invite, accept/decline, leave, leader removal, leadership transfer when the leader disconnects, configurable capacity; limited to the current session, no cross-lobby matchmaking or persistent social system) and teams (up to ten, configurable names, capacities and skin colours; manual selection, optional automatic assignment that keeps parties together, optional balancing, optional host assignment; integrated with ready-up). Party and team membership are independent, host-authoritative, synchronized and preserved through match loading, return to lobby, late joining, reconnection and host migration.
- Late joiners receive current authoritative world/session state, not default initial state.
- Reserve disconnected players' identities and slots for three minutes; restore state when they reconnect within the window. Expired slots become available. Kicked players must not bypass removal through reconnection.

### Host migration
- Support both orderly host departure and unexpected host loss. Lobby ownership migration is distinct from migration of running game authority; implement and validate both.
- Select an eligible connected player with the best measured average latency to the other remaining peers; use deterministic tie-breaking and a documented fallback for missing measurements. Transfer session authority and administrative permissions without conflicting hosts.
- Preserve player states, object ownership/positions, doors, light switches and relevant world state. Resume from the latest recoverable authoritative snapshot; disclose any rollback or interruption rather than promising seamless or lossless failover without evidence.
- Original host may reconnect within the three-minute reservation window as a regular player. Ensure stale host messages cannot override the new authority.

### Player controller and synchronization
- Walking, sprinting, jumping, crouching, stamina consumption/regeneration, mouse look, collisions, first/third-person views and synchronized visible movement/animations.
- Configurable movement, stamina and interaction parameters. Interaction crosshair and readable-object interaction.
- Pick up, carry, drop and throw a networked physics object. Resolve competing pickup requests authoritatively; synchronize state for all clients, including late joiners.
- Player skin colours (v1.1.0): ten default selectable colours (configurable palette), optional duplicate prevention, optional team colour override; applied to the character model's own material instances, synchronized, and preserved through spawning, late joining, reconnection and migration. Developers can disable selection or keep the original neutral appearance.
- Player nameplates (v1.1.0, enabled by default, can be disabled entirely): the synchronized player name above other players' characters, grayscale, camera-facing, following posture, hidden behind walls and closed doors, beyond a maximum distance and for inactive characters; configurable visibility mode (all, teammates, opponents, disabled), distance, offset, text size, scaling/fading, occlusion and optional local display in third person. Evaluated locally from existing player state (no extra network traffic).

### Voice and text communication
- Text chat channels (lobby and gameplay): global, plus team and party text chat since v1.1.0 (each can be disabled; the host validates the channel and delivers team and party messages only to current members). No proximity text or private messages.
- Voice has no team, party or private channels: lobby voice stays global and in-game voice stays proximity; team and party membership never change voice behaviour.
- Global lobby voice; in-game directional proximity voice with distance attenuation and configurable range; dynamic speaking intensity (measured microphone level) changes the hearing distance within configured limits. Support reusable global, proximity and explicitly routed channels.
- Voice activation is the default transmission mode (after microphone notice/permission); configurable push-to-talk; microphone-disabled mode.
- Universal positional sound propagation for voices and world sounds: solid walls block direct sound, closed doors strongly muffle, open doors and accessible corners/openings let sound propagate. Verify actual behavior rather than assuming 3D distance attenuation alone provides occlusion.
- Reusable remote voice playback sources (voice played at arbitrary 3D positions); the test map has two intercoms, a simple walkie-talkie demonstration and a solo recording/playback station. Recordings are local, temporary, explicitly started and never transmitted or stored.
- Speaking indicators, local mute, individual voice volume, microphone test. Never clone, impersonate or transform voices, and never record other players.

### Administration
- Player Stats & Management interface (Tab, also from the Escape menu): roster, host, latency where measured, speaking/microphone state, individual voice volume, local mute, vote kick and host actions. Not a scoreboard.
- Host: immediate kick with session exclusion (by stable identity, no permanent bans), global mute of another player's outgoing voice, restart match, return everyone to lobby, end session, and transfer host permissions where supported (Batch 04).
- Vote kick by any player against a non-host player: 50% approval, ties pass (required Yes = ceil(connected players at initiation × threshold), frozen for the vote; the target cannot vote Yes); configurable threshold, minimum players (default 3), duration and cooldown. The host can never be vote-kicked.
- Enforce permissions on the authoritative host; vote-kick rules must be explicit and configurable. Preserve the relevant permissions and moderation state through migration.

### Testing map
- Small, lightweight 3D arena with eight spawn points and basic obstacles for movement/collision testing.
- One beach ball for shared physics, pickup, carry, drop and throwing.
- Wall sign readable through interaction.
- Door, light switch and lighting/shadow test area. All shared object and light states must synchronize.
- L-shaped corridor and walls/doors for proximity voice attenuation and occlusion tests.
- No game-specific content or objectives.

### Diagnostics and multiplayer test support
- Toggleable overlay: FPS, ping, connection status, provider, player count, lobby code, local player ID, host ID and per-peer latency where measurable. Packet loss only if measured; show unavailable values honestly.
- Concise network event logging for authentication, join/leave, state synchronization, reconnection, migration and errors; do not log secrets or voice content.
- Support distinct authenticated identities for multiple game instances. Investigate lightweight/headless test clients if appropriate and supported; separate public IP addresses are not inherently required. Keep the laptop's low-spec limitations in mind.

## 6. Acceptance and human testing

The following is the final template acceptance scope, not a checklist to rerun after every task. Select only the applicable subset during each batch.

- Godot startup and Windows export; persistent settings; low-spec operation.
- Real EOS authentication and desktop-to-laptop connection, public lobby discovery, private join code, capacity and ready/start flow.
- Synchronized player movement, ball ownership/physics, door interaction and light/shadow state.
- Global lobby voice, in-game proximity voice, actual microphone input, corner/wall/door occlusion, text and muting.
- Late joining, reconnect within three minutes, expired reservation behavior and kick/reconnect restrictions.
- Unexpected host loss, latency-based successor selection, state preservation and former-host reconnection. Test both host and client views and check for duplicate authority.
- Host permissions, global mute, kick and session exclusion, vote kick, restart, return to lobby and end session.
- Full eight-player session, including connection stability, synchronization, performance and communication.
- v1.1.0: parties, teams, skin colours on character models, team and party text chat, nameplates (visibility modes, occlusion, distance), and display settings on 1440p, 4K, ultrawide and multi-monitor setups.

Humans will perform practical multiplayer tests between batches, initially using a desktop and laptop. Multiple authenticated local instances can help test capacity and networking, but do not substitute for real multi-device or eight-human voice/playtesting. Claude should provide short reproducible steps, expected results, and diagnostic information to collect. Record automated and manual results separately as PASS, FAIL, NOT RUN, or HUMAN TEST REQUIRED. Never claim an unperformed test passed.

## 7. Batches, branches and Git workflow

Batch numbers have at least two digits (`00`, `01`, … `10`). Each batch has one branch, `MFT-<batch number>-<developer initials>` (e.g. `MFT-00-PG`, `MFT-01-PG`, `MFT-02-PG`), and one record folder, `docs/batch<NN>/` (PROMPT.md, STATUS.md, PLAYTEST.md); feature knowledge stays in `docs/features/` (§3). The developer supplies the batch number and initials; never invent them.

Permanent workflow:
1. Read this CLAUDE.md first when starting or resuming a session.
2. Before starting a new batch, verify that `main` is clean and synchronized with GitHub (fetch, then compare with `origin/main`). Do not discard changes or silently overwrite existing work; stop if unexpected changes or an unfinished prior batch make the base uncertain.
3. Create the batch branch from the latest `main`.
4. Never overwrite, reset or recreate an existing branch without permission. If the batch branch already exists, inspect it and resume only when its purpose and state are clear.
5. Never commit or push directly to `main`.
6. Complete tasks sequentially without requesting approval between tasks; ask only for the irreversible or cross-system decisions described in §2.
7. Test only the current task and its directly affected dependencies (§2).
8. Update the relevant categorized feature documentation (§3) and the batch STATUS.md.
9. Commit each completed task together with its documentation, using a concise batch/task identifier and title (e.g. `MFT-00 Task 3: Update CLAUDE.md workflow`).
10. After all tasks, perform one general integration and regression pass appropriate to the batch scope (§2), correct the implementation errors it finds and retest them.
11. Update the feature documentation and prepare the human playtest checklist (PLAYTEST.md) when applicable.
12. Commit and push the batch branch to GitHub.
13. Publish the playtest release automatically (see "Playtest releases" below) from the pushed, tested commit and give the owner the release link.
14. Stop and wait for the developer's approval of the batch or human playtest results. Never create a pull request before that approval.
15. If human testing requires corrections, fix them on the same branch, retest, update STATUS.md/PLAYTEST.md, push, and publish an updated playtest prerelease before asking for another test.
16. Once approved, create a pull request targeting `main`; report CI status if CI is configured.
17. Never merge a pull request without explicit authorization.
18. After an authorized merge, switch to `main`, pull the latest changes, verify that local `main` matches `origin/main` and that the working tree is clean.
19. Never force-push, discard uncommitted work or delete branches without explicit permission.

Exclude Godot generated caches, temporary builds, local secrets and credentials from commits. Preserve existing .gitignore rules and user changes.

### Playtest releases (every batch, without being asked)
- Export: `tools/export_windows.ps1` (validates credentials without printing them, syncs product metadata, exports, bundles the Visual C++ runtime, and runs `tools/check_dll_dependencies.py`, which must report every dependency available on clean Windows). Smoke-test the exported exe (it must sign in to EOS).
- Package the complete `build/windows/` folder as `MFT-v<version>-Batch<NN>-Windows[-r<N>].zip` (inside a top-level folder of the same name). Verify the file list, ZIP integrity, and that it holds no standalone credentials/config/key files: the only credentials allowed are the restricted game-client values packed inside `MFT.pck`.
- Create a GitHub **prerelease** targeting the exact tested commit on the batch branch: tag `v<version>-batch<NN>-playtest[<N>]`, title `MFT v<version> — Batch <NN> Playtest[ (r<N>)]`, notes with commit, file list, how to install/run, log-retrieval steps, known limits and the credentials note. Attach the ZIP, confirm the upload, and give the owner the release page link.
- Corrections after a playtest get a new tag and ZIP revision; mark a superseded broken prerelease as obsolete in its title/notes and keep its tag for history. Keep the repository private; never upload secrets beyond the packed game-client configuration.
- Record each release (tag, commit, ZIP) in the batch STATUS.md.

## 8. End-of-batch report

Keep the report concise: completed tasks, focused tests and results, final regression checks, branch, commit and push status, playtest prerelease link, unresolved issues, external setup requirements, and decisions made without explicit user guidance. Include exact human test steps and expected outcomes for changed multiplayer features. State what was not tested. Do not start additional work outside the authorized batch.

## 9. Local development environments

Developer-specific setups, recorded so sessions need not rediscover them. These are not required paths for other developers and must never appear in project code or configuration (§4).

**PG — Windows 10 (verified in batch 00, 2026-12-01)**
- Godot 4.7.2 stable Mono, not on PATH; call it by full path from `C:\Users\orsin\OneDrive\Desktop\godot\Godot_v4.7.2-stable_mono_win64\`.
- Command-line use (console output and exit codes): `Godot_v4.7.2-stable_mono_win64_console.exe`. Editor GUI: `Godot_v4.7.2-stable_mono_win64.exe`.
- Version check, expected `4.7.2.stable.mono.official.ed1daf0bf`, exit 0:
  - PowerShell: `& "C:\Users\orsin\OneDrive\Desktop\godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe" --version`
  - Git Bash: `"/c/Users/orsin/OneDrive/Desktop/godot/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe" --version`

## 10. Master roadmap

Batch scope as planned and delivered; all seven batches are complete (see the end of this section). `Roadmap.png` at the project root is the owner's visual reference; this written roadmap and the latest authorized batch brief take precedence where they differ.

- **00 — Development Workflow (completed).** GitHub repository, batch versioning, permanent instructions, documentation practices and development environment.
- **01 — Multiplayer Foundation & Lobby System (completed).** EOS integration, centralized game and credential configuration, authentication, persistent player identities, player names, main menu, lobby browser, public/private lobbies, lobby codes, ready-up, text chat, P2P transport, match lifecycle, cancellation, connection errors, basic diagnostics, foundational audio system, menu music, menu sounds and standalone Windows exports.
- **02 — First-Person Controller & Interactive World (completed).** Full-body first-person character with visible hands and feet, replaceable humanoid rig and character animations; walking, sprinting, jumping, crouching, stamina, first/third-person cameras; synchronized movement and animations; physical interactions and synchronized physics (beach ball pickup/carry/drop/throw); metal and concrete surface definitions; positional audio and gameplay noise events; doors, light switches, real-time lights, dynamic shadows and a basic flashlight; authoritative out-of-bounds recovery to a valid spawn point with velocity reset and synchronized position; a lightweight testing environment (eight spawn points, readable signs, movement obstacles, crouch areas, stairs, slopes, separate rooms, L-shaped corridor, dark room). Generated placeholder player and interaction sounds. No floating nameplates; no manual ball or object reset controls; objects stay where players leave them during a match.
- **03 — Communication & Administration (completed; human-approved 2026-12-03 on a desktop + laptop EOS playtest, including the built-in voice certificate repair).** Global text chat only (lobby and gameplay: Enter opens/sends, Escape cancels, fading HUD history). Global lobby voice and in-game proximity voice; microphone capture and device selection; voice activation as the default transmission mode, configurable push-to-talk (default T) and microphone-disabled mode; microphone gain, activation threshold, local microphone test, incoming voice volume. Dynamic speaking intensity affecting hearing distance (about 5/15/30 m for whisper/normal/shout, configurable and bounded) and voice gameplay noise events. Universal positional sound propagation and obstruction for voices and world sounds (confirmed by the Batch 02 playtest: distance attenuation works, walls and closed doors did not obstruct): solid walls block direct sound, closed doors strongly muffle, open doors and accessible corners/openings propagate, configurable materials and transmission, smooth door transitions, no duplicate playback. Reusable remote voice routing to arbitrary 3D playback sources with natural/intercom/walkie-talkie audio profiles; two hold-E test intercoms, a paired walkie-talkie demonstration and a solo recording/playback station (local, temporary). Administration: Player Stats & Management interface (Tab), individual voice volume, local mute, host global mute, immediate host kick with session exclusion, vote kick (50% approval, ties pass, host cannot be vote-kicked, configurable duration/cooldown/minimum players), restart match, return everyone to lobby and end session. No match timer or add-time controls. Human checks not performed in Batch 03 are carried into Batch 04 (below) and Batch 06.
- **04 — Multiplayer Reliability & Recovery (completed; human-approved 2026-12-04 on a desktop + laptop EOS playtest).** Late joining, reconnection, three-minute reserved player slots, world state restoration, manual and automatic host migration, gameplay authority transfer and previous-host reconnection as a regular player, preserving player states, object ownership/positions, doors, lights, moderation and admin permissions. Successor by deterministic join order (EOS lobby owner), accepted by the owner for now. Human-validated: late join and refusal, state synchronization, voluntary transfer, graceful and Task-Manager crash migration (about 10 s; about 20 s accepted), rejoin after restart, reservation expiry, global mute through intercoms/radios/recording, kicked-player exclusion, End Session, voice after recovery. Not human-tested, carried into Batch 06: see below. Intermittent laptop EOS sign-in timeouts: mitigated by automatic retries, cause unconfirmed (networking.md).
- **05 — Complete Settings & Template Customization (completed; human-approved 2026-12-04 on the desktop, a desktop + laptop EOS session and one physical controller).** Complete FPS settings, full keyboard/mouse rebinding, sensitivity, independent X/Y inversion, FOV, camera effects, graphics, shadows, resolution, display modes, low-spec presets, accessibility, UI customization and centralized developer configuration (game name, game version, network protocol version, studio name, EOS credentials). Complete Escape menu (cursor release, resume, settings, player management, host administration, leave match, exit game, selectable/copyable lobby code); the world keeps running while a player uses menus. Human-validated: the settings window and its nine-category navigation, Save Settings and feedback, resolution and fullscreen confirmations, Sprint/Crouch Toggle, mouse sensitivity, X/Y inversion, Reset Defaults, persistence after a restart, FOV; physical controller movement, camera, actions, menu navigation, shared inversion and hot-plugging on the tested hardware; local settings changes during a two-PC EOS match with voice. Accepted: typing in chat needs a keyboard (no on-screen keyboard); controllers validated only on the tested hardware. Individual checks not human-tested are carried into Batch 06 (below).
- **06 — Final Validation & Template Preparation (completed; human-approved 2026-12-05 on a desktop + laptop EOS playtest; merged into `main` and released as MFT 1.0.0, tag `v1.0.0`).** Systematic debugging with a bug register (70 confirmed defects, all resolved; none Critical or High), simulated stress, endurance and eight-player tests over local ENet, security and integrity review, performance comparison (no regression; no optimization needed), controlled refactoring, centralized identity and internal identifiers (`product/app_id`, data namespace, `product/template_origin`), EOS portability, the removable demonstration map validated in a disposable copy, the developer guide (`docs/features/template_guide.md`), validation build 0.0.6, then the official version 1.0.0 (briefs: `docs/batch06/PROMPT.md`). Human-validated in Batch 06 (two PCs over EOS): public lobbies hosted by each PC, browser refresh, voice modes, intercom, host global mute, chat, movement, objects, doors, lights, flashlight, session controls, voluntary transfer, crash recovery (about 10 s) and reserved rejoin. Deferred after 1.0.0 (owner-accepted, not passed; `docs/batch06/PLAYTEST.md` "Deferred after MFT 1.0.0"): real sessions with three to eight players (group voice, intercom/radio routing, vote kick, group migration, simultaneous interactions, eight-player performance), controlled packet-loss/latency simulation, higher refresh rates, remaining individual settings and controller checks, other controller models. Accepted limitations: join-order host selection (connection-quality selection not implemented: Decision D-13), a possible retry when joining during a takeover, EOS recovery timing as documented, peer-hosted trust limits, non-blocking exit warnings. Technical uncertainty: intermittent laptop sign-in timeouts (cause unconfirmed).

**The original roadmap is complete** (Batches 00–06; MFT 1.0.0 released 2026-12-05). There is no Batch 07 and no further roadmap batch: later work is template maintenance (§11).

## 11. Template maintenance after MFT 1.0.0 (permanent)

- MFT 1.0.0 (tag `v1.0.0`) is the first official stable template and the versioned foundation for future games. Later corrections and improvements are versioned maintenance work authorized by the owner, not roadmap batches: patch versions (1.0.1, 1.1.1) for compatible bug corrections, minor versions (1.1.0, 1.2.0) for backward-compatible template improvements, **2.0.0** for incompatible template changes. MFT 1.1.0 (tag `v1.1.0`) is the current template version. Keep the template version, a derived game's version, `product/network_protocol_version`, `product/app_id` and the EOS project separate (architecture.md "Versioning"); bump the protocol only under its compatibility rule.
- For maintenance work follow the owner's instructions for branch names, records and releases. The working rules of §2–§4 and the Git safety rules of §7 still apply: own branch, never commit or push directly to `main`, never force-push, merge only with explicit authorization, preserve all branches and tags. An official stable release is exported from the exact merged `main` commit it tags (`tools/export_windows.ps1 -Zip`, giving `MFT-v<version>-Windows.zip`) and published as a stable GitHub release.
- MFT is an independent reusable development template and stays independent of the games created from it. Each game has its own repository, identity, version, application ID, local data namespace, EOS project configuration, roadmap and release schedule, and may start from a specific stable MFT tag (`docs/features/template_guide.md`).
- Games never receive MFT updates automatically; reusable corrections or improvements may be ported into a game by hand when appropriate. Game-specific functionality (for example O.N.L.Y., Mimic or any other game) belongs in that game's repository and never in MFT. Work on a game happens in its own repository, never in this one.
- **MFT 1.1.0** (tag `v1.1.0`; branch `MFT-1.1.0-PG`, records `docs/v1.1.0/`: PROMPT.md, STATUS.md, TESTING.md, RELEASE_NOTES.md): parties, teams, player skin colours, team and party text chat, player nameplates and expanded display settings; network protocol 5. Authorized rule changes (owner, 2026-12-07): reusable party and team infrastructure, skin colours on character models, team and party text chat and nameplates are permitted; nameplates are no longer prohibited; no team, party or private voice; the interface stays grayscale; team mechanics, objectives, scoring and victory conditions stay game-specific. Maintenance releases keep their records in `docs/v<version>/`; historical `docs/batchNN/` records are never rewritten.
- MFT keeps its original demonstration environment. A derived project must remain able to remove the demonstration map and its demo-only assets without breaking the reusable infrastructure (architecture.md "Maps and demonstration content", "Template maintenance").
