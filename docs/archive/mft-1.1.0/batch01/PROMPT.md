# MFT — Batch 01: Multiplayer Foundation & Lobby System

Original brief as supplied by the developer (verbatim).

---

Developer: PG
Batch: 01
Branch: MFT-01-PG

## PRIMARY OBJECTIVE

Build the first functional version of MFT (Multiplayer First-person Template), a reusable Godot 3D multiplayer foundation for Windows PC supporting one to eight players through Epic Online Services (EOS).

At the end of this batch, the owner must be able to distribute a standalone Windows build to another computer, launch the application, choose a player name, host or join an online lobby, communicate through text, ready up and enter a basic placeholder 3D room.

MFT is a reusable technical template, not a finished game. Future games, including Mimic, will be developed from independent copies of this template.

Prioritize functionality, reliability, portability, maintainability and development efficiency. Do not spend time on artistic polish.

## DEVELOPMENT WORKFLOW

Read CLAUDE.md in its entirety before doing anything else. Follow its permanent instructions throughout the session.

Work through the following tasks sequentially, adjusting their order only when required by technical dependencies.

For each task:

1. Read only relevant feature documentation and code.
2. Implement the requested functionality.
3. Perform focused tests of the changed functionality and directly affected dependencies.
4. Fix relevant failures, respecting the existing three-attempt rule.
5. Update categorized implementation documentation and batch status.
6. Commit the completed task.
7. Proceed to the next task without waiting for approval.

Do not perform complete regression tests between individual tasks. Do not repeatedly test unchanged functionality. Minimize unnecessary screenshots, verbose reports, repeated file reading and token consumption.

Perform one proportionate general integration and regression test after the entire batch.

The owner and other human players will perform practical multiplayer testing.

## TASK 01 — Project preparation

* Verify that the working directory is the MFT project.
* Verify the documented Godot 4.7.2 Mono executable.
* Verify that main is clean and synchronized with origin/main.
* Confirm that Batch 00 has been merged.
* Create MFT-01-PG from the latest main.
* Do not overwrite or reset an existing branch.
* Save this brief in docs/batch01/PROMPT.md.
* Create docs/batch01/STATUS.md with the complete task checklist.
* Follow the established Git workflow.

## TASK 02 — Preserve the complete MFT roadmap and permanent requirements

Update CLAUDE.md to incorporate the latest permanent project requirements below. Preserve existing technical, testing, documentation and Git instructions.

The owner has also saved a screenshot named roadmap inside the MFT project folder. It is a visual reference for the development roadmap. Preserve it. The written roadmap and latest authorized instructions take precedence if differences exist.

### Master roadmap

**Batch 00 — Development Workflow (completed)**
GitHub repository, batch versioning, permanent instructions, documentation practices and development environment.

**Batch 01 — Multiplayer Foundation & Lobby System**
EOS integration, centralized game and credential configuration, authentication, persistent player identities, player names, main menu, lobby browser, public/private lobbies, lobby codes, ready-up, text chat, P2P transport, match lifecycle, cancellation, connection errors, basic diagnostics, foundational audio system, menu music, menu sounds and standalone Windows exports.

**Batch 02 — First-Person Controller & Interactive World**
Walking, sprinting, jumping, crouching, stamina, first-person and third-person cameras, synchronized player movement, animations, interactions, networked physics and a lightweight testing map.

The test map must include eight spawn points, a beach ball, pickup/carry/drop/throw functionality, readable wall signs, doors, light switches, real-time lights and dynamic shadows, movement obstacles, crouching areas, hallways, corners and separate rooms.

Implement basic generated player and interaction sounds: walking, running, crouching footsteps, jumping, landing, beach ball pickup/throw/bounce/impact, opening and closing doors, light switch clicks and generic interaction sounds.

Include authoritative out-of-bounds recovery to a valid spawn point. Reset movement velocity and synchronize the recovered position. Do not implement an unnecessary health or death system.

Do not implement floating player nameplates. Do not implement manual beach ball or object reset controls. Objects remain where players leave them during a match.

**Batch 03 — Communication & Administration**
Global lobby voice, proximity voice, directional 3D audio, configurable distance attenuation, environmental sounds, surface sounds, wall/corner/door occlusion, configurable muffling and full sound cutoff, microphone controls, speaking indicators, individual voice volumes and muting, lobby and in-game text chat.

Implement immediate host kick, host/player-initiated vote kick, configurable voting rules, voting cooldown, player management, match timer, add-time, restart and return-to-lobby functionality.

Use reusable spatial audio infrastructure for both player voices and environmental sounds. Prevent duplicate sound playback caused by overlapping local and network events.

**Batch 04 — Multiplayer Reliability & Recovery**
Configurable late joining, authoritative world snapshots, three-minute reconnection window, reserved player slots, player state restoration, graceful and unexpected host migration, manual host transfer, best-average-latency successor selection, deterministic tie-breaking, authority transfer, world state preservation and former-host reconnection as a regular player.

Preserve session timer, player states, object ownership and positions, doors, lights, moderation and administrative permissions where applicable.

**Batch 05 — Complete Settings & Template Customization**
Complete functional FPS settings, graphics and display options, audio buses and volume controls, keyboard/mouse bindings, sensitivity, independent X/Y inversion, cameras, accessibility, persistent preferences, low-spec preset and reusable neutral interfaces.

Complete the Escape menu with cursor release, resume, settings, player management, host administration, leave match, exit game and a selectable/copyable lobby code.

The multiplayer world must continue while an individual player uses menus.

Provide easy developer-only configuration for the game name, game version, network protocol version, studio name and EOS credentials.

**Batch 06 — Final Validation & Template Release**
Eight-player testing, artificial network latency/loss testing where feasible, performance testing, resource cleanup, optimization, complete regression tests, final documentation, standalone Windows exports, credential-free template distribution, independent project duplication, separate EOS product verification and release as MFT 1.0.0.

### Permanent design requirements

* All interfaces must be intentionally bland, neutral, grayscale and square.
* Use one centralized, replaceable UI theme.
* No decorative artwork, game-specific branding or animated backgrounds.
* Basic generated placeholder audio and neutral menu music are required.
* All audio assets must be easily replaceable.
* The template must support centralized product configuration.
* A developer must be able to change game identity and EOS credentials without modifying networking source code.
* Exported players must not manually supply EOS credentials.
* No infinite loading screens.
* Every asynchronous network operation must handle success, failure, timeout and cancellation.
* Every menu must provide an appropriate navigation or exit path.
* Leaving or cancelling a session must clean up underlying network resources.
* Player character input must be disabled while typing in chat or using menus.
* Menus must not pause the multiplayer world.
* Player names must remain separate from authenticated network identities.
* Player names appear in lobbies, chat, administration and diagnostics, but not as floating world nameplates.
* Preserve the full roadmap without implementing future batches prematurely.

## TASK 03 — EOS integration research and technical validation

Investigate available Godot EOS integrations and select a maintainable solution compatible with the installed Godot version and Windows.

Evaluate actual support for:

* EOS initialization and shutdown.
* Connect authentication.
* Device ID authentication.
* Persistent Product User IDs.
* Public and private lobbies.
* Lobby attributes and discovery.
* Peer-to-peer packet transport.
* Reliable and unreliable network messages.
* NAT traversal and relay connectivity.
* Multiple independently authenticated local instances.
* Lobby ownership transfer.
* Future gameplay authority migration.
* RTC voice services.
* Access to per-participant audio for future proximity voice, directional playback and occlusion.
* Windows exports and runtime dependencies.
* Licensing and redistribution requirements.

Verify actual extension APIs rather than assuming all EOS SDK functionality is exposed.

Document the selected integration, version, rationale, limitations and useful rejected approaches.

If an essential capability is unavailable, report the limitation and possible alternatives. Do not silently substitute another networking provider or pretend unsupported functionality works.

Raise any foundational incompatibility before building dependent systems.

## TASK 04 — Modular project architecture

Establish a reusable modular architecture separating:

* Product configuration.
* Networking provider.
* Authentication and player identity.
* Session and lobby management.
* Network transport.
* Settings.
* UI and navigation.
* Audio.
* Diagnostics.
* Testing infrastructure.
* Future gameplay systems.

Keep provider-specific code isolated to facilitate future Steamworks integration.

Keep stable player identity separate from transient peer IDs and host authority.

Design the architecture to accommodate later reconnection, authority migration and serializable world state.

Avoid unnecessary abstractions and speculative implementation.

## TASK 05 — Centralized product configuration

Create a clearly accessible authoritative configuration source for:

* Game name.
* Game version.
* Network protocol version.
* Developer/studio name.
* Default maximum player count, up to eight.
* Relevant reusable product settings.

Initial game name: MFT.

Use centralized values throughout window titles, main menus, loading screens, diagnostics, EOS initialization, build information and multiplayer compatibility checks.

Changing the game name or version must not require searching through unrelated source files.

Where Godot project or export metadata requires synchronization, provide a reliable mechanism instead of maintaining conflicting independent values.

Document the exact configuration location.

## TASK 06 — Centralized EOS credentials

The owner has created an independent EOS product:

* Organization: MFT.
* Product: MFT.
* Sandbox: Live.
* Deployment: Live Deployment.
* Client policy: MFT-Multiplayer.
* Client: MFT-GameClient.
* Authenticated user required.
* Lobby permissions enabled.
* Lobby conference voice permission enabled.
* No trusted-server privileges.

The owner intends to provide credentials in:
`C:\Users\orsin\OneDrive\Desktop\eos_credentials.txt`

This file contains:

* Product ID.
* Sandbox ID.
* Deployment ID.
* Client ID.
* Client Secret.

Verify whether the file exists. If not, request its location without asking the owner to paste credentials into chat.

Implement one centralized, easily editable EOS configuration containing all five values.

Create a committed example configuration containing placeholders only.

Exclude real credentials from Git before importing them.

Never expose credentials in logs, screenshots, documentation, commit messages, test output or reports.

The template must be shareable without the owner's credentials. Another developer must be able to replace all five values and use another EOS product without editing networking source code.

The standalone distributed build must automatically contain or load its required restricted game-client configuration without manual player setup.

Recognize that credentials distributed with a game may be extractable. Never distribute privileged server credentials or developer account authentication tokens.

## TASK 07 — EOS initialization

Integrate and initialize the selected EOS SDK or extension.

Implement:

* Configuration validation.
* SDK initialization and shutdown.
* Authentication/service status.
* Clear missing or invalid configuration errors.
* Safe resource cleanup.
* Retry and recovery paths.

Validate actual initialization against the configured MFT product.

## TASK 08 — Authentication and persistent identity

Prefer automatic EOS Device ID authentication if supported and appropriate.

Aim for a player experience that does not require Epic account creation, Epic Games Launcher installation or manual credential entry.

Implement stable authenticated player identities across application restarts.

Separate authenticated identity from:

* Display name.
* Transient peer ID.
* Lobby membership.
* Host authority.

Support distinct development identities for multiple local test instances without corrupting normal identity persistence.

Document the authentication approach and its limitations.

## TASK 09 — Player display name

Implement a simple editable player name.

* Accessible from the main menu.
* Saved locally between launches.
* Reasonable length and input validation.
* Synchronized to lobby roster and text chat.
* Independent of authenticated identity.

Do not implement floating nameplates.

## TASK 10 — Network transport and authority

Implement provider-independent multiplayer transport using real EOS peer-to-peer networking.

Establish basic host-authoritative connection architecture.

Support reliable messages and appropriate unreliable message capabilities for future gameplay synchronization.

Verify actual peer-to-peer communication between independently authenticated clients.

Do not treat lobby membership alone as proof of gameplay connectivity.

Design authority and transport interfaces to accommodate future host migration.

## TASK 11 — Centralized neutral UI theme

Create one reusable Godot UI theme.

Requirements:

* Neutral grayscale.
* Square buttons and panels.
* Standard readable fonts.
* No decorative artwork.
* No animated backgrounds.
* No game-specific branding.
* Functional layouts at different resolutions.

Future developers must be able to replace the theme and artwork without rewriting interface logic.

The application should deliberately look like a functional game awaiting artistic design.

## TASK 12 — Foundational audio system

Create a reusable centralized audio system that future games can expand.

Establish audio buses for:

* Master.
* Music.
* UI.
* Effects.
* Ambience.
* Voice.

Implement functional independent volume controls and local persistence.

Voice playback and microphone functionality belong to Batch 03; establish the audio architecture now without pretending voice chat is already functional.

Organize replaceable audio assets into categories such as:

* assets/audio/music/
* assets/audio/ui/
* assets/audio/player/
* assets/audio/interactions/
* assets/audio/environment/

Use centralized audio resource references or another straightforward replacement mechanism.

Generate original, simple placeholder sounds for:

* Menu button clicks.
* Menu selection.
* Confirmation.
* Back/cancel.
* Basic notifications.
* Connection errors.

Generate simple, neutral, unobtrusive looping menu music.

Use original generated assets rather than downloading copyrighted music or sound effects. Keep audio files lightweight. Document generation tools or scripts so assets can be regenerated.

Avoid excessive asset creation or artistic refinement.

Ensure menu music does not restart unnecessarily when navigating between menu screens.

Prevent duplicate audio playback.

Player footsteps, beach ball sounds, doors, switches and other physical action sounds will be implemented alongside those features in Batch 02.

## TASK 13 — Main menu

Implement a functional main menu containing:

* Game name.
* Game version.
* Editable player name.
* Host Game.
* Join Game.
* Settings.
* Exit Game.
* Authentication/connection status.

Implement menu sounds and neutral menu music using the centralized audio system.

Provide working basic settings appropriate to this batch, including supported volume controls.

Do not create nonfunctional settings pretending to work.

Include an exit confirmation dialog.

## TASK 14 — Public and private lobby creation

Implement player-hosted lobby creation.

Host configuration:

* Lobby name.
* Public/private visibility.
* Player capacity from one to eight.
* Allow late joining: Yes/No.

Store and synchronize the relevant configuration.

Late-join configuration may be established now, but actual in-progress joining and state restoration belong to Batch 04.

Do not advertise unfinished late-joining functionality as operational.

## TASK 15 — Lobby browser

Implement a public lobby browser displaying:

* Lobby name.
* Host display name.
* Current player count.
* Maximum capacity.
* Lobby/match status.
* Version compatibility.
* Ping where genuinely measurable.

Include refresh, join and back actions.

Handle empty results, search failures, full lobbies and lobbies that disappear during joining.

Private lobbies must not appear in ordinary public discovery.

## TASK 16 — Lobby codes

Implement convenient lobby codes for public and private sessions.

Requirements:

* Short, readable code.
* Selectable code text.
* Copy-to-clipboard button.
* Join-by-code input.
* Appropriate uniqueness and collision handling.
* Resolution to the actual EOS lobby.
* Invalid, expired and unavailable code handling.

Verify that the chosen EOS lobby configuration supports private code-based joining.

Do not assume a locally generated code alone can discover a private EOS lobby.

Keep the lobby code accessible during an active match. The basic in-game Escape menu must allow copying it.

## TASK 17 — Multiplayer lobby interface

Implement a reusable lobby interface displaying:

* Lobby name.
* Lobby code.
* Player count.
* Player roster.
* Player display names.
* Host identification.
* Ready/unready states.
* Relevant connection status.

Provide:

* Ready/unready.
* Settings access.
* Leave lobby.
* Host-only start button.
* Lobby-code copy button.
* Text chat interface.

Apply neutral UI styling and basic menu audio.

Host-only permissions must be enforced by the authoritative system, not merely hidden visually.

Reserve appropriate architecture for later player management and voice functionality without adding fake working controls.

## TASK 18 — Ready system and start conditions

Implement synchronized ready/unready status.

The host can start when all required connected players are ready, including the host.

Handle players joining or leaving while the lobby is waiting.

Support solo host testing.

Prevent regular clients from starting matches.

Ensure all connected participants receive the correct session transition.

## TASK 19 — Basic lobby text chat

Implement synchronized lobby text chat.

Include:

* Sender display name.
* Message input.
* Send action.
* Basic message history.
* Join and leave system messages.
* Reasonable message-length limits.
* Basic spam prevention.
* Safe text rendering.
* Basic notification sounds.

Keep text chat independent from future voice chat.

Route input correctly while typing.

Complete in-game text communication and moderation will follow in later batches.

## TASK 20 — Basic match lifecycle

Implement reusable session states for:

* Main menu.
* Lobby discovery.
* Joining.
* Waiting in lobby.
* Starting.
* Loading.
* Active match.
* Leaving.
* Returning to lobby or main menu.
* Connection failure.

Create a minimal placeholder 3D room using simple geometry and basic spawn markers.

Do not implement the complete character controller or interactive testing map yet.

Implement synchronized match-start transitions and player loading status.

Verify that connected participants enter the same match session.

Provide a basic in-game Escape menu:

* Resume.
* Settings.
* Selectable/copyable lobby code.
* Leave match to main menu.
* Exit game.

Release the cursor when opening the menu. Ensure the multiplayer session continues running.

Complete player management and host administration controls in their scheduled batches.

## TASK 21 — Navigation, cancellation and failure recovery

No player must become permanently trapped in a menu, loading screen or connection attempt.

Implement:

* Back from lobby browser.
* Cancel lobby search.
* Cancel joining.
* Cancel loading and safely disconnect where appropriate.
* Leave lobby.
* Leave match to main menu.
* Exit application.
* Retry after connection failure.
* Configurable finite connection timeouts.
* Clear error messages.
* Appropriate confirmation dialogs.

Handle:

* Invalid lobby codes.
* Full lobbies.
* Unavailable lobbies.
* EOS service failures.
* Failed authentication.
* Failed peer connections.
* Unexpected host departure.

For Batch 01, unexpected host loss may safely return remaining players to the main menu. Full host migration and recovery belong to Batch 04.

Cancellation must clean up partial network connections and safely handle late asynchronous callbacks.

Leaving must not leave stale lobby membership or active peer connections.

Opening menus must not pause the multiplayer world.

## TASK 22 — Multiplayer compatibility

Implement centralized application and network protocol versions.

Reject incompatible network versions with clear explanations.

Use appropriate lobby compatibility metadata and verify compatibility during actual connection handshakes.

Do not rely solely on lobby browser filtering.

Keep application version and network protocol version logically distinct.

## TASK 23 — Network diagnostics

Implement lightweight toggleable diagnostics with a convenient default key such as F3.

Display:

* FPS.
* Ping where measured.
* Connection status.
* Networking provider.
* Lobby code.
* Player count.
* Local authenticated player identifier.
* Local peer ID.
* Host identity.
* Current session state.

Implement concise logging for initialization, authentication, lobby creation/joining/leaving, transport connectivity, cancellation and errors.

Never log credentials or authentication tokens.

Display unavailable measurements honestly.

## TASK 24 — Multiple local instance testing

Establish a documented method for running multiple independent MFT instances on one computer.

Support:

* Distinct authenticated development identities.
* Isolated local settings and identity persistence where required.
* Protection against accidental reuse of the same active identity.
* Low-resource development testing.
* Clear launch instructions.

Investigate lightweight or headless clients where supported.

Separate public IP addresses should not be required unless an actual technical restriction demands it.

Do not claim that simulated clients replace real multi-device or eight-human testing.

## TASK 25 — Standalone Windows export

Prepare a standalone Windows test build containing the required EOS runtime dependencies and appropriate restricted client configuration.

The owner must be able to transfer the complete build to another compatible Windows computer and launch it without requiring:

* Godot.
* Claude Code.
* GitHub.
* An installed EOS SDK.
* A manually supplied credentials file.
* The owner's Epic developer account.

Document the exact export procedure and output location.

Exclude generated builds and temporary artifacts from Git.

If export templates or dependencies are missing, report the precise blocker and required setup.

## TASK 26 — Categorized implementation documentation

Maintain feature documentation throughout implementation, following CLAUDE.md.

Create or update relevant categories such as:

* docs/features/README.md
* docs/features/networking.md
* docs/features/sessions.md
* docs/features/settings_ui.md
* docs/features/communication.md
* docs/features/audio.md
* docs/features/testing_diagnostics.md

Consolidate related systems into categories instead of creating a separate Markdown file for every function or small feature.

Document:

* Current implementation and behavior.
* Relevant code and scene locations.
* Interfaces, functions, classes and signals.
* Configuration sources.
* Dependencies.
* Technical decisions and rationale.
* Known limitations.
* Failed approaches worth remembering.
* Targeted testing commands.
* EOS credential replacement procedure.
* Game name and version replacement procedure.
* Audio asset replacement procedure.
* UI theme replacement procedure.
* Multiple test-instance launch instructions.
* Windows export procedure.

Keep documentation concise and accurate. Update relevant documentation alongside each task rather than reconstructing everything at the end.

## TASK 27 — Final integration and regression test

After all implementation tasks are completed, perform one proportionate overall integration and regression test.

Verify all feasible Batch 01 acceptance criteria.

Perform real EOS connectivity tests where possible using independently authenticated clients.

Distinguish actual EOS networking from mocked or local-only networking.

Test the basic audio system and volume persistence.

Verify session navigation, cancellation and cleanup.

Fix regressions introduced by this batch with targeted retesting.

Follow the existing three-attempt rule.

Do not claim unperformed tests passed.

## TASK 28 — Human playtest and batch completion

Create docs/batch01/PLAYTEST.md with concise, reproducible human testing instructions.

The owner has a desktop and a low-performance laptop. Additional players may be available later.

Include exact instructions and expected results for:

1. Launching the standalone build on both computers.
2. Verifying distinct player identities.
3. Choosing and saving different player names.
4. Verifying menu music and interaction sounds.
5. Adjusting audio volume and verifying persistence.
6. Creating and discovering a public lobby.
7. Creating a private lobby.
8. Confirming private lobbies are absent from public discovery.
9. Joining by lobby code.
10. Copying and sharing the lobby code.
11. Sending text messages in both directions.
12. Ready/unready synchronization.
13. Starting a match.
14. Verifying actual P2P communication.
15. Opening the Escape menu and copying the lobby code.
16. Verifying that the session continues while a player uses the Escape menu.
17. Leaving a lobby.
18. Leaving a match.
19. Cancelling connection attempts.
20. Testing an invalid lobby code.
21. Testing connection failures and unexpected host departure.
22. Confirming safe return to the main menu.
23. Reviewing network diagnostics.

Include diagnostic information the owner should collect when a test fails.

Record automated results separately from outstanding human tests.

Commit all completed changes and push MFT-01-PG to GitHub.

Provide a concise final report containing:

* Completed and incomplete tasks.
* Tests actually performed.
* Test results.
* Outstanding human tests.
* Windows build location.
* Product and EOS configuration locations.
* Known limitations.
* External setup requirements.
* Technical decisions.
* Commit and push status.

Stop and wait for human playtest approval.

Do not create a pull request until the owner approves the batch.

Do not merge into main without explicit authorization.

Do not start Batch 02.

## GLOBAL CONSTRAINTS

* Preserve existing CLAUDE.md requirements.
* Never commit or push directly to main.
* Never commit EOS credentials.
* Never discard unrelated user changes.
* No unnecessary refactoring.
* No unnecessary screenshots.
* No repeated full-template testing between tasks.
* No unrelated gameplay implementation.
* No artistic polish.
* No Mimic-specific content.
* No floating player nameplates.
* No manual object reset controls.
* No false claims about test results.
* Do not prematurely implement future batches.

The objective is a reliable, reusable, easily configurable and deliberately neutral multiplayer foundation, built efficiently and ready for practical human testing.
