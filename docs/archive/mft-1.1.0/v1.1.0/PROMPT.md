# MFT v1.1.0 — original brief (verbatim)

Template maintenance release (CLAUDE.md §11: a backward-compatible template improvement, 1.1.0). Branch `MFT-1.1.0-PG` from `main` @ `d825d0a` (tag `v1.0.0`). Developer: PG. Records: `docs/v1.1.0/`.

Owner decisions before the brief (2026-12-07): the "no team or party systems" boundary is lifted for v1.1.0 ("Yes, lift it"); branch name `MFT-1.1.0-PG` ("Use MFT-1.1.0-PG").

---

MFT v1.1.0 — Complete Multiplayer Template Expansion
Proceed autonomously with the complete implementation, validation, merge and release of MFT v1.1.0.
This release introduces three major feature groups:

1. Party, team and player skin color systems.
2. Expanded resolution and display settings.
3. Player nameplates.

The completed template will immediately serve as the foundation for another multiplayer game.
1. Repository and development rules

* Work on the existing branch `MFT-1.1.0-PG`.
* Preserve the existing v1.0.0 release and tag.
* Follow the established MFT development methodology.
* Follow the v1.0.0 documentation structure.
* Create separate development and testing records for v1.1.0.
* Increase the network protocol from 4 to 5.
* Update the application version to 1.1.0.
* Preserve all previously validated functionality unless explicitly modified by these instructions.
* Keep all new systems modular, configurable and reusable.
* Maintain the existing grayscale interface.
* Do not introduce game-specific mechanics.
* Do not modify O.N.L.Y. or any unrelated project.

2. Mandatory CLAUDE.md rule updates
Before implementation, read and review the entirety of CLAUDE.md.
The original MFT rules explicitly prohibit player nameplates. This restriction is no longer applicable starting with MFT v1.1.0.
Review and update every relevant section of CLAUDE.md to reflect the following authorized changes:

* Reusable party infrastructure is permitted.
* Reusable team infrastructure is permitted.
* Player skin color customization is permitted.
* Team and party text chat are permitted.
* Player nameplates are permitted and are now part of the template.
* Nameplates must be configurable and can be disabled by future game developers.
* Team and party VOIP channels must not be implemented.
* Existing proximity VOIP must remain functional and unchanged.
* The grayscale interface remains mandatory.
* Selected player and team colors affect the actual player model, not the interface.
* Game-specific team mechanics, objectives, scoring and victory conditions remain outside the template's scope.

Remove or revise any contradictory rules in CLAUDE.md and other applicable documentation.
These are authorized architectural changes to the template.
Do not modify historical v1.0.0 development records.
3. Party system
Implement a reusable lobby-based party system.
Requirements:

* Players can create parties within the lobby.
* Players can invite other lobby members.
* Players can accept or decline invitations.
* Players can leave their party.
* Party leaders can remove members.
* Party leadership transfers when the leader disconnects.
* Party membership is displayed using grayscale interface elements and text.
* Party membership is synchronized across clients.
* Party membership supports reconnection and host migration.
* Developers can enable or disable the party system.
* Developers can configure party capacity.
* Party membership is independent of gameplay team membership.
* Automatic team assignment should keep party members together whenever team capacity and balancing rules permit.

Parties remain limited to the current multiplayer lobby.
Do not implement cross-lobby matchmaking, external social systems or persistent parties across unrelated multiplayer sessions.
4. Team system
Implement a reusable team management system.
Requirements:

* Players can select their team directly in the multiplayer lobby.
* Developers can enable or disable teams.
* Support configurable team counts, up to 10 teams.
* Support configurable team names.
* Support configurable team capacities.
* Support configurable team skin colors.
* Support manual team selection.
* Support optional automatic team assignment.
* Support optional automatic team balancing.
* Support optional host-controlled team assignment.
* Prevent players from joining full teams.
* Prevent invalid or unauthorized team changes.
* Synchronize team membership across all clients.
* Preserve team assignments when loading into a match.
* Support late joining, reconnection and host migration.
* Handle team assignments correctly when returning to the lobby.
* Integrate team selection with the existing ready-up system.
* Support cooperative, competitive and free-for-all configurations.

The template must provide team infrastructure only.
Do not implement:

* Team scoring.
* Friendly fire rules.
* Team objectives.
* Team-specific abilities.
* Game-specific team spawning rules.
* Victory or defeat conditions.

These mechanics belong to individual games developed from MFT.
5. Player skin color system
Implement ten default selectable player skin colors:

1. Red
2. Blue
3. Green
4. Yellow
5. Orange
6. Purple
7. Pink
8. Cyan
9. White
10. Black

The selected color must change the actual appearance of the player model.
If a player selects blue, their player model must appear blue when entering the game. Every other connected player must see that player as blue.
Requirements:

* Players can select their color directly in the lobby.
* Display color names using the existing grayscale interface.
* Do not introduce colored buttons, color swatches, colored icons, colored nameplates or colored team indicators.
* The actual player model is the only visual representation of the selected color.
* Apply the selected color to the appropriate player model materials.
* Preserve existing textures, shading, lighting and animations.
* Use independent material instances or equivalent techniques.
* Prevent one player's color selection from affecting another player's model.
* Synchronize selected colors across all clients.
* Apply the correct color when spawning.
* Apply the correct color when joining an existing match.
* Preserve selected colors during reconnection and host migration.
* Developers can enable or disable player color selection.
* Developers can configure whether duplicate colors are permitted.
* Developers can configure whether team colors override individual player colors.

Free-for-all configuration
Players independently select their own skin colors.
Team-based configuration
When team color override is enabled, players receive the skin color associated with their assigned team.
For example:

* Team 1: blue player models.
* Team 2: red player models.
* Team 3: green player models.

Changing teams updates the player's assigned skin color.
The entire interface, including nameplates, must remain grayscale.
6. Player nameplate system
Implement a complete, reusable player nameplate system.
Nameplates are now an official feature of MFT starting with v1.1.0.
Default behavior

* Display each player's registered multiplayer name above their character's head.
* Display nameplates for other players.
* Do not display the local player's own nameplate during normal gameplay.
* Nameplates must face the viewing camera.
* Nameplates must follow the associated player model correctly.
* Nameplates must remain readable while players move, jump, sprint and crouch.
* Nameplate positioning must adapt correctly to player posture.
* Nameplates must remain visually stable during network interpolation.
* Use grayscale text with appropriate contrast.
* Maintain a clean, minimal visual appearance.
* Do not display team or player skin colors on nameplates.

Visibility and occlusion

* Nameplates must not be visible through walls, closed doors or solid obstacles by default.
* Provide a configurable maximum visibility distance.
* Hide nameplates when players exceed the configured visibility distance.
* Prevent nameplates from becoming excessively large or unreadable at different distances.
* Avoid displaying nameplates when their associated character is not visible or active.
* Support configurable distance-based scaling or fading where appropriate.
* Ensure visibility checks do not create unnecessary performance overhead.

Team integration
Provide configurable nameplate visibility modes:

* All players.
* Teammates only.
* Opposing players only.
* Disabled.

The default MFT configuration should display all visible players' nameplates.
Team visibility restrictions should only apply when the team system is enabled.
Nameplate appearance must remain grayscale regardless of team membership.
Player and team identification through color must come exclusively from the actual player model.
Multiplayer integration
Ensure nameplates work correctly with:

* Player spawning.
* Player movement.
* Sprinting.
* Jumping.
* Crouching.
* First-person mode.
* Third-person mode, where applicable.
* Late joining.
* Reconnection.
* Host migration.
* Team changes.
* Player disconnection.
* Player removal.
* Returning to the lobby.
* Existing player identity synchronization.

Reuse the existing synchronized multiplayer player name rather than introducing an independent duplicate identity system.
Ensure duplicate or orphaned nameplates cannot remain after disconnects, reconnections or scene transitions.
Validate and safely display player names. Long names and special characters must not break the interface.
Developer configuration
Expose documented configuration options for:

* Enable or disable nameplates globally.
* Maximum visibility distance.
* Nameplate visibility mode.
* Vertical offset.
* Text size.
* Distance-based scaling or fading.
* Enable or disable environmental occlusion.
* Optional visibility of the local player's nameplate in third-person mode.

Future game developers must be able to disable the entire nameplate system without removing networking functionality or rewriting player controllers.
Keep the implementation independent from game-specific health, combat and scoring systems.
Do not implement health bars, armor bars, player levels, rank icons, damage indicators or other combat-related information above players.
The nameplate system is for player identification only.
7. Text chat and VOIP
Preserve the existing global text chat system.
Implement configurable text communication channels:

* Global text chat.
* Team text chat.
* Party text chat.

Requirements:

* Developers can enable or disable team and party text chat independently.
* Team messages are delivered only to members of the sender's team.
* Party messages are delivered only to members of the sender's party.
* Global messages remain available to everyone.
* Channel selection and message identification remain grayscale.
* Validate channel permissions through authoritative multiplayer logic.
* Prevent unauthorized access to team or party messages.
* Support reconnection and host migration.
* Handle team and party membership changes correctly.

Voice communication

* Preserve existing proximity VOIP.
* Preserve voice occlusion.
* Preserve push-to-talk functionality.
* Preserve existing voice settings.
* Do not implement team VOIP.
* Do not implement party VOIP.
* Do not implement additional private voice communication channels.
* Team and party membership must not modify existing proximity VOIP behavior.

The new communication channels are text-only.
8. Expanded resolution and display settings
Replace the existing restrictive resolution selection system with a comprehensive and flexible display configuration system.
During a recent multiplayer playtest, a player using a 2560 × 1440 monitor could not select their native resolution.
Resolve this limitation properly rather than simply adding two additional hardcoded resolutions.
Support all practical resolutions and aspect ratios that the hardware, operating system and Godot implementation can accommodate.
Examples include, but are not limited to:

* 1024 × 768
* 1280 × 720
* 1280 × 800
* 1366 × 768
* 1600 × 900
* 1680 × 1050
* 1920 × 1080
* 1920 × 1200
* 2560 × 1080
* 2560 × 1440
* 2560 × 1600
* 3440 × 1440
* 3840 × 1600
* 3840 × 2160
* 5120 × 1440
* 5120 × 2160
* 7680 × 4320

This list is illustrative and must not become the sole hardcoded list of supported resolutions.
Display configuration requirements

* Detect the current monitor's resolution.
* Automatically include the detected native or desktop resolution in the settings, as supported by the available APIs.
* Support multiple monitors.
* Allow monitor selection.
* Update available resolution options when the selected monitor changes.
* Support windowed mode.
* Support fullscreen mode.
* Support borderless fullscreen mode.
* Support custom windowed dimensions where appropriate.
* Support standard, ultrawide and super-ultrawide aspect ratios.
* Persist display preferences between application sessions.
* Restore saved display preferences when launching the game.
* Handle disconnected or changed monitors safely.
* Handle unavailable saved resolutions safely.
* Provide a reliable fallback configuration.

Investigate the APIs available in the project's current Godot version and operating system.
Do not assume Godot exposes complete hardware display mode enumeration. Implement appropriate supported detection methods and fallbacks.
Clearly distinguish between physical monitor resolution, desktop resolution, window dimensions and internal rendering resolution where applicable.
Do not introduce unsupported operating system display changes.
Display confirmation
Implement a 15-second confirmation countdown for potentially disruptive display configuration changes.

* Apply the requested configuration.
* Allow the player to confirm or revert.
* Automatically restore the previous working configuration if the player does not confirm.
* Do not persist unconfirmed configurations.

UI compatibility
Validate the following across different resolutions and aspect ratios:

* Main menu.
* Settings menu.
* Lobby browser.
* Multiplayer lobby.
* Party selection.
* Team selection.
* Skin color selection.
* Text chat.
* Pause menu.
* Loading screen.
* HUD.
* Player nameplates.
* Diagnostic overlay.
* Existing confirmation dialogs.

Prevent clipping, overlapping, inaccessible controls, unintended stretching and incorrect positioning.
Maintain the existing grayscale interface style.
Display settings must remain entirely local and must never affect other connected players.
9. Developer configuration
Expose clear and documented configuration options for all newly implemented systems.
Party configuration

* Enable or disable parties.
* Enable or disable party text chat.
* Party capacity.

Team configuration

* Enable or disable teams.
* Number of teams.
* Team names.
* Team capacities.
* Team skin colors.
* Manual team selection.
* Automatic team assignment.
* Automatic team balancing.
* Host-controlled assignment.
* Enable or disable team text chat.

Player appearance configuration

* Enable or disable player color selection.
* Available player colors.
* Allow or prevent duplicate colors.
* Enable or disable team color override.

Nameplate configuration

* Enable or disable nameplates.
* Visibility mode.
* Maximum visibility distance.
* Vertical offset.
* Text size.
* Distance scaling or fading.
* Environmental occlusion.
* Optional local-player visibility in third-person mode.

All systems must be configurable without requiring developers to rewrite the underlying multiplayer infrastructure.
Preserve the original team-free and nameplate-free MFT behavior as an available configuration.
Document how to configure MFT for:

1. Cooperative multiplayer games.
2. Free-for-all multiplayer games.
3. Team-based multiplayer games.
4. Games that do not require party or team systems.
5. Games that require anonymous player appearances without nameplates.

10. Multiplayer architecture and synchronization
Integrate all new systems into the existing multiplayer architecture.
The host must remain authoritative over relevant multiplayer state.
Validate client requests before accepting changes.
Ensure correct synchronization and state reconstruction for:

* Player identities.
* Party membership.
* Party leadership.
* Party invitations.
* Team membership.
* Team configuration.
* Player skin colors.
* Team color overrides.
* Text chat permissions.
* Ready states.
* Nameplate identity and relevant visibility configuration.

Avoid unnecessary network traffic for nameplate rendering. Nameplate positioning, camera orientation, distance checks and environmental visibility should be evaluated locally using existing synchronized player state.
Validate integration with all existing systems:

* Epic Online Services.
* Public lobbies.
* Private lobbies.
* Lobby codes.
* Lobby browser.
* Ready-up system.
* Match loading.
* Player spawning.
* Player movement.
* Player synchronization.
* Late joining.
* Reconnection.
* Host migration.
* Host administration.
* Host kick.
* Vote kick.
* Global text chat.
* Proximity VOIP.
* Pause menu.
* Returning to the lobby.
* Disconnect handling.

Increase the network protocol from 4 to 5.
Ensure incompatible protocol versions cannot incorrectly connect or corrupt multiplayer state.
Preserve existing EOS configuration and project separation.
11. Development execution
Create a complete structured implementation batch following the established MFT development methodology.
Execute the entire batch autonomously.
You are authorized to make reasonable implementation decisions within the defined scope without requesting individual approvals.

* Create and maintain development records.
* Follow existing architectural conventions.
* Implement all required functionality.
* Perform appropriate targeted testing.
* Avoid unnecessary full regression testing after every individual task.
* Perform comprehensive regression testing after the complete implementation.
* Investigate and resolve discovered bugs.
* Fix visible interface issues.
* Fix nameplate visibility and positioning issues.
* Fix discovered multiplayer synchronization issues.
* Fix discovered networking regressions.
* Remove temporary debugging artifacts.
* Remove unused implementation code.
* Ensure no credentials or sensitive information are introduced into Git.

Do not stop after preparing a plan.
Do not stop after implementing only part of the batch.
Proceed through implementation, testing, correction, documentation and release.
12. Testing and validation
Perform all testing available within your execution environment.
Include, where technically possible:
General validation

* Automated tests.
* Headless Godot validation.
* Project startup validation.
* Script parsing and compilation.
* Scene loading.
* Runtime error inspection.
* Existing functionality regression testing.

Party, team and color validation

* Party creation and invitations.
* Party membership changes.
* Party leadership transfer.
* Team selection.
* Team capacity enforcement.
* Team balancing.
* Team color overrides.
* Player skin color synchronization.
* Material isolation.
* Text chat channel permissions.
* Host authority.
* Reconnection.
* Host migration.

Nameplate validation

* Correct player names.
* Correct positioning above player models.
* Camera-facing behavior.
* Movement synchronization.
* Sprinting.
* Jumping.
* Crouching.
* Environmental occlusion.
* Maximum visibility distance.
* Distance scaling.
* Grayscale appearance.
* All-player visibility mode.
* Teammates-only visibility mode.
* Opposing-player visibility mode.
* Disabled visibility mode.
* Late joining.
* Reconnection.
* Host migration.
* Player disconnection.
* Scene transition cleanup.
* Long player names.
* Performance with eight connected players, where testing permits.

Display validation

* Resolution detection.
* Resolution selection.
* 2560 × 1440 support.
* 3840 × 2160 support.
* Ultrawide compatibility.
* Windowed mode.
* Fullscreen mode.
* Borderless fullscreen mode.
* Monitor selection.
* Settings persistence.
* Confirmation countdown.
* Automatic rollback.
* Invalid saved configuration recovery.
* UI scaling.
* Nameplate readability at different resolutions.

Perform visual inspection where your available tools permit it.
Do not claim that a visual test passed if visual inspection was unavailable.
Do not claim that physical multi-monitor, multi-computer or hardware-specific tests passed unless those tests were actually performed.
Clearly distinguish:

* Tests performed and passed.
* Tests performed and failed.
* Tests that could not be performed.
* Tests deferred to future game development.

Fix all discovered release-blocking bugs before merging.
Manual testing by Patrick is not required before merging this release.
Additional real-world multiplayer testing will take place during development of the next game built from this template.
13. Documentation
Follow the documentation structure established for MFT v1.0.0.
Maintain separate v1.1.0 development records.
Update all relevant documentation, including where applicable:

* CLAUDE.md.
* Template guide.
* Architecture documentation.
* Networking documentation.
* Configuration documentation.
* Development records.
* Testing records.
* Release notes.
* Version information.
* Network protocol documentation.

Document how future developers can enable, disable and configure every new system.
Explicitly document that the previous prohibition against nameplates has been removed starting with v1.1.0.
Ensure documentation accurately represents the implemented functionality and known limitations.
Preserve historical v1.0.0 records.
14. Merge and release authorization
This release does not require separate manual playtest approval before merging.
If all available required tests pass, no known release-blocking bugs remain, and the implementation satisfies the defined requirements, you are authorized to proceed directly with the release.
Follow the established GitHub and Jira workflow:

1. Complete implementation.
2. Complete available validation.
3. Resolve discovered release-blocking bugs.
4. Finalize documentation.
5. Commit all completed work.
6. Push the development branch.
7. Create the pull request.
8. Review the complete changeset.
9. Merge into main.
10. Synchronize local main with remote main.
11. Verify the final merged project.
12. Create and push the `v1.1.0` release tag.
13. Publish the GitHub release with appropriate release notes.
14. Update relevant Jira development records and issue statuses.
15. Verify that the repository is clean and ready to be cloned into a new game.

Do not modify, delete or replace the existing v1.0.0 tag or release.
Do not merge or publish the release if known release-blocking bugs remain.
Environmental limitations preventing physical hardware or multi-computer validation are acceptable provided they are documented accurately and all available required validation passes.
15. Final completion report
Provide a comprehensive final report containing:

* Total development task count.
* Completed task count.
* Implemented features.
* Automated validation results.
* Regression test results.
* Visual validation results, where available.
* Nameplate validation results.
* Bugs discovered and resolved.
* Known limitations.
* Deferred manual tests.
* Modified files.
* CLAUDE.md rule changes.
* Documentation updates.
* Final Git status.
* Pull request number.
* Final merge commit.
* Release tag.
* Network protocol version.
* GitHub release status.
* Jira completion status.
* Confirmation that local and remote main are synchronized.
* Confirmation that the repository is ready to serve as the foundation for another game.

Expected final state

* MFT v1.1.0 released.
* Network protocol 5.
* Clean main branch.
* Local and remote repositories synchronized.
* Existing v1.0.0 release preserved.
* Party infrastructure implemented.
* Team infrastructure implemented.
* Ten configurable player skin colors implemented.
* Global, team and party text chat supported.
* Existing proximity VOIP preserved.
* Expanded resolution and display settings implemented.
* Configurable player nameplates implemented and enabled by default.
* Grayscale interface preserved.
* CLAUDE.md updated to authorize the new functionality.
* Documentation complete.
* Template ready to clone into another game.

Proceed autonomously with the entire implementation, testing, merge and release process without requesting further approval unless an actual release-blocking issue prevents completion.
