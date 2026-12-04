# MFT — Batch 04: Multiplayer Reliability & Recovery

Original brief from the owner (2026-12-04), saved verbatim.

---

MFT — Batch 04: Multiplayer Reliability & Recovery
Developer: PG
Batch: 04
Development branch: MFT-04-PG
Target version: 0.0.4
PRIMARY OBJECTIVE
Extend the existing validated MFT multiplayer foundation with reliable late joining, world state synchronization, automatic reconnection, reserved player slots, voluntary host transfer and automatic host migration.
The objective is that losing a player or losing the host should no longer mean losing the entire game.
Preserve the current match, player states, world states, communication systems and administrative states whenever technically possible.
All new systems must remain reusable, configurable and independent of the gameplay rules of future games.
MFT is a multiplayer FPS development template, not a finished game.
Prioritize:

* Reliable multiplayer recovery.
* Consistent authoritative state.
* Reusable architecture.
* Clean and readable interfaces.
* Maintainability.
* Performance.
* Security.
* Accurate documentation.
* Ease of future game development.

DEVELOPMENT WORKFLOW
Read CLAUDE.md in its entirety before beginning.
Follow all permanent Git, development, testing, documentation and distribution instructions.
The following batches are completed, human-approved and merged:

* Batch 00 — Development Workflow.
* Batch 01 — Multiplayer Foundation & Lobby System.
* Batch 02 — First-Person Controller & Interactive World.
* Batch 03 — Communication & Administration.

The latest confirmed main merge commit is 62cbb88.
Batch 03 successfully passed real desktop and laptop multiplayer testing, including EOS voice communication and the built-in certificate repair mechanism.
Preserve all previously validated functionality.
Execute implementation tasks sequentially without requesting approval between ordinary tasks.
For each task:

1. Review relevant documentation and source files.
2. Implement the requested functionality.
3. Perform focused testing of the changed functionality and directly affected dependencies.
4. Correct relevant failures using the established three-attempt rule.
5. Update the relevant categorized documentation and batch status.
6. Commit the completed work.
7. Continue to the next task.

Closely related tasks may be grouped.
Do not perform complete regression testing after every individual task.
Perform one proportionate final integration and regression pass after completing the batch.
Minimize unnecessary screenshots, repeated file reading, excessive reporting, speculative refactoring and redundant testing.
If a requirement cannot be implemented because of an actual technical limitation, document the limitation accurately.
Do not substitute a nonfunctional demonstration or falsely report success.
TASK 01 — Project preparation and branch creation

* Verify the MFT working directory.
* Verify the existing Godot installation and version.
* Verify that the current branch is main.
* Verify that local main is clean and synchronized with origin/main.
* Confirm that Batch 03 is fully merged.
* Confirm that no outstanding Batch 03 pull requests or unfinished Git operations remain.
* Create MFT-04-PG from the latest clean main.
* Do not overwrite or reset an existing branch.
* Preserve all previous development branches and release tags.
* Preserve the working EOS configuration.
* Preserve the existing renderer.
* Save this prompt in docs/batch04/PROMPT.md.
* Create docs/batch04/STATUS.md with the complete implementation checklist.

All Batch 04 development must occur on MFT-04-PG.
Never commit or push directly to main.
TASK 02 — Permanent clean interface design requirements
Update CLAUDE.md with permanent interface design requirements applicable to MFT and all future development batches.
All interfaces must be:

* Clean.
* Neutral.
* Readable.
* Consistent.
* Minimal.
* Logically organized.
* Easily customizable.

Use consistent menu dimensions, margins, spacing, typography, button placement and navigation.
Display only the information necessary for the player's current action.
Avoid unnecessary technical information in ordinary menus and gameplay HUDs.
Place detailed technical diagnostics in F3 and diagnostic logs.
Use concise and understandable player-facing error messages.
Preserve contextual interaction prompts.
Do not introduce automatic gameplay tutorial instructions.
Do not introduce unnecessary popups or confirmations.
Use confirmation dialogs for genuinely disruptive or destructive administrative actions.
Avoid cluttered menus and excessive status information.
Do not introduce a specific game's visual identity.
Do not perform the entire Batch 05 settings overhaul now.
Apply these principles to all new Batch 04 interfaces and correct obvious inconsistencies directly related to this batch.
TASK 03 — Preserve the master roadmap
Maintain the established roadmap:

* Batch 00 — Development Workflow: completed.
* Batch 01 — Multiplayer Foundation & Lobby System: completed.
* Batch 02 — First-Person Controller & Interactive World: completed.
* Batch 03 — Communication & Administration: completed.
* Batch 04 — Multiplayer Reliability & Recovery: current batch.
* Batch 05 — Complete Settings & Template Customization.
* Batch 06 — Final Validation & Template Release.

Do not implement the complete Batch 05 settings overhaul.
Do not introduce game-specific mechanics.
Preserve all permanent MFT exclusions.
Maintain the mandatory automatic Windows ZIP and GitHub prerelease workflow.
TASK 04 — Research the existing multiplayer architecture
Before implementing recovery systems, inspect:

* Existing EOS lobby architecture.
* Existing EOS P2P transport.
* Installed EOS SDK and EOSG plugin versions.
* Current session lifecycle.
* Player identity handling.
* Lobby ownership handling.
* Current gameplay authority model.
* Godot multiplayer peer implementation.
* Existing player spawning and removal.
* Existing world state replication.
* Networked physics and object ownership.
* Administrative permissions.
* Session exclusion mechanisms.
* Voice room lifecycle.
* Existing connection timeout and retry mechanisms.

Investigate available EOS host migration functionality.
Determine whether the existing EOS integration supports:

* Automatic lobby ownership transfer.
* Explicit lobby ownership transfer.
* Lobby persistence after host departure.
* Reconnecting authenticated players.
* Joining active matches.
* Updating lobby attributes during migration.
* Preserving existing voice room membership.
* Reassigning gameplay networking authority.

Distinguish EOS lobby ownership from authoritative gameplay hosting.
Successful EOS lobby ownership migration alone does not constitute successful gameplay host migration.
Select an appropriate architecture that supports the actual requirements of this batch.
Prefer extending the existing validated architecture rather than unnecessarily replacing it.
Document:

* Selected architecture.
* Relevant EOS capabilities.
* Relevant plugin limitations.
* Important technical decisions.
* Expected recovery behavior.
* Known uncertainties.
* Security considerations.
* Potential limitations of unexpected host-loss recovery.

Do not spend excessive time researching unrelated networking technologies.
TASK 05 — Reusable multiplayer recovery state machine
Extend the existing session architecture with clearly defined recovery states.
Support appropriate states for:

* Normal lobby participation.
* Active gameplay.
* Late joining.
* Initial synchronization.
* Connection interruption.
* Reconnection.
* Host transfer.
* Host migration.
* World state restoration.
* Recovery completion.
* Recovery failure.
* Session termination.

Prevent conflicting state transitions.
Prevent duplicate session initialization.
Prevent players from simultaneously executing incompatible recovery operations.
Ensure recovery processes continue independently of ordinary gameplay input.
Use bounded operation timeouts and appropriate cancellation.
Keep recovery states reusable for future games.
TASK 06 — Configurable late joining
Implement the previously established Allow Late Joining lobby option.
The host must be able to enable or disable late joining during lobby creation.
Preserve the selected value throughout the session.
Late joining enabled
Eligible new players may join an active match.
Late joining disabled
New players cannot join once gameplay has started.
Reserved reconnecting players remain eligible to reconnect.
General requirements

* Preserve public and private lobby behavior.
* Private lobbies continue requiring the appropriate lobby code.
* Public active matches appear appropriately in the lobby browser.
* Display whether a match is waiting or in progress.
* Display whether late joining is permitted.
* Display available player capacity accurately.
* Account for reserved reconnection slots.
* Reject incompatible network protocol versions.
* Reject previously kicked or excluded players.
* Prevent unauthorized joining.

Keep the lobby browser clean and readable.
Do not expose unnecessary technical session details.
TASK 07 — Active lobby discovery and admission
Extend lobby discovery and admission logic to support active matches.
Ensure public active matches remain discoverable where permitted.
Validate joining eligibility authoritatively.
Do not rely solely on client-side lobby browser information.
Handle:

* Full matches.
* Reserved player slots.
* Late joining disabled.
* Invalid lobby codes.
* Closed sessions.
* Host migration in progress.
* Session exclusion.
* Incompatible game or protocol versions.
* Concurrent join attempts.

Prevent multiple simultaneous admission requests from exceeding player capacity.
Provide short and understandable rejection messages.
Preserve automatic lobby browser refresh and the manual Refresh button.
TASK 08 — Reusable world state registry
Create or extend an architecture through which networked systems can register the state required for synchronization and recovery.
Avoid hard-coding the complete world state exclusively into the player controller or one large session script.
Support registration of:

* Stable networked object identities.
* State serialization.
* State restoration.
* State validation.
* Ownership information.
* Relevant state versions.
* Optional lifecycle hooks.
* Dependencies between registered systems.

Future game developers must be able to register additional networked objects and gameplay systems.
Examples of future systems may include objectives, inventory, enemies and progression.
Do not implement those gameplay systems in MFT.
The registry is infrastructure only.
Document how future developers add new registered state.
TASK 09 — Authoritative world state snapshots
Implement reusable authoritative world state snapshots.
Snapshots must contain sufficient information to synchronize a late-joining player and restore a session following host migration.
Include relevant existing state for:

* Current match identity.
* Session state.
* Current host identity.
* Connected player roster.
* Reserved player identities.
* Player positions.
* Player rotations.
* Relevant movement states.
* Player stamina.
* Flashlight states.
* Networked object positions.
* Networked object rotations.
* Relevant physics velocities.
* Beach ball state.
* Held object ownership.
* Door states.
* Light switch states.
* Environmental lighting states.
* Administrative mute states.
* Session exclusion records.
* Late joining configuration.
* Other registered authoritative state.

Preserve relevant chat history where practical.
Do not include raw microphone audio.
Do not include local recordings.
Do not include unnecessary local player preferences or sensitive information.
Use an extensible snapshot format.
Include appropriate versioning and integrity validation.
TASK 10 — Snapshot distribution and consistency
Implement appropriate snapshot distribution and synchronization.
Support:

* Complete state snapshots when required.
* Relevant incremental updates where appropriate.
* Snapshot sequence numbers.
* State version validation.
* Identification of stale snapshots.
* Rejection of incompatible snapshots.
* Appropriate packet-size limits.
* Safe handling of fragmented or multi-part state transfers.
* Detection of incomplete transfers.
* Bounded retransmission or resynchronization.

Avoid unnecessarily transmitting the entire world state every frame.
Avoid excessive synchronization bursts.
Preserve normal movement, physics and voice responsiveness.
Choose a practical architecture appropriate for up to eight players.
TASK 11 — Late-joining player synchronization
When an eligible player joins an active match:

1. Authenticate and validate the joining player.
2. Establish the required multiplayer connection.
3. Reserve admission capacity.
4. Load the current gameplay environment.
5. Receive the appropriate authoritative world snapshot.
6. Restore registered networked state.
7. Receive relevant updates that occurred during synchronization.
8. Establish the player's current character and permissions.
9. Confirm synchronization completion.
10. Enable gameplay input.

Do not allow a new player to interact with an incomplete or inconsistent world.
The joining player must see the current match state rather than the original map state.
Verify that existing players correctly see the newly joined player.
Preserve existing participants and their current states.
Avoid restarting the match.
TASK 12 — Late-joining spawn handling
Provide reusable spawn handling for late-joining players.
Use the existing valid spawn architecture.
Ensure:

* Newly joined players spawn in a valid location.
* Players do not spawn inside solid geometry.
* Players do not overwrite an existing connected character.
* Spawn handling is authoritative.
* Spawn locations remain configurable.
* Future games can replace late-join spawning rules.

Do not introduce health, death or gameplay respawn mechanics.
Reconnect restoration is handled separately from new-player spawning.
TASK 13 — Synchronization and recovery interface
Create a clean reusable interface for joining, synchronization and recovery.
Use concise messages such as:

* Joining match...
* Synchronizing game state...
* Reconnecting...
* Transferring host...
* Recovering session...
* Unable to recover session.

Keep the design consistent with existing MFT menus.
Display progress only when it can be measured accurately.
Do not display fabricated percentages.
Detailed technical information belongs in F3 and logs.
Do not overwhelm ordinary players with network terminology.
Provide appropriate cancellation where safe.
Ensure interfaces cannot remain stuck indefinitely.
Restore normal gameplay and input after successful recovery.
TASK 14 — Synchronized gameplay freeze
Implement a reusable synchronized gameplay freeze for operations that require consistent world state.
Applicable situations may include:

* Host migration.
* Voluntary host transfer.
* Authoritative state restoration.
* Late-joining synchronization when necessary.
* Significant state recovery.

During an active synchronized freeze:

* Character movement pauses.
* Gameplay interactions are disabled.
* Stamina consumption stops.
* Relevant physics simulation pauses.
* Gameplay state remains consistent.
* Existing object ownership remains valid.
* Networking continues.
* Recovery operations continue.
* Relevant connection timers continue.
* Recovery UI remains responsive.
* Voice and text communication remain available where technically feasible.

Do not implement this using an unrestricted global engine pause that stops networking or recovery processing.
Distinguish local loading screens from shared gameplay freezes.
Existing players may continue playing during ordinary late joining if safe synchronization is possible.
If a shared pause is necessary, use it.
Do not allow an unresponsive joining player to freeze everyone indefinitely.
Use configurable bounded recovery timeouts.
Automatically resume gameplay once the required synchronized state is established.
TASK 15 — Unexpected player disconnection detection
Implement reliable detection and classification of player disconnections.
Distinguish:

* Intentional Leave Match.
* Normal application exit.
* Unexpected network interruption.
* Application crash.
* Connection timeout.
* Administrative kick.
* Host departure.
* Intentional session termination.

Use existing authoritative session information and appropriate EOS connection notifications.
Avoid classifying intentional departures as unexpected connection failures.
Avoid reserving slots for kicked players.
Prevent duplicate player-removal events.
Ensure voice and interaction resources are cleaned up appropriately.
TASK 16 — Configurable reconnection reservations
Implement reserved player slots following unexpected disconnection.
Default reservation duration: 180 seconds.
This is a configurable template default, not a permanent gameplay rule.
During an active reservation:

* Preserve the disconnected player's authenticated identity.
* Preserve relevant character state.
* Preserve the player's reserved capacity.
* Prevent another player from consuming the reserved slot.
* Allow the original authenticated player to reconnect.

The disconnected character should remain stationary during the reservation period by default.
Safely release any held physics objects.
Disable active character input and interactions.
Stop outgoing voice transmission.
Allow future developers to customize disconnected-character behavior.
When the reservation expires:

* Remove the disconnected character.
* Remove obsolete player state as appropriate.
* Release the reserved slot.
* Allow another eligible player to late join if late joining is enabled.

Intentional departures release capacity immediately.
Administrative kicks remove the player without creating a reconnect reservation.
TASK 17 — Stable reconnecting player identity
Identify reconnecting players using their authenticated stable player identity.
Do not identify a reconnecting player solely through:

* Display name.
* Network address.
* Temporary peer ID.
* User-supplied identity claims.

Validate reconnect requests against authoritative reservation records.
Prevent another player from claiming someone else's reserved character.
Support changes to temporary networking peer identifiers after reconnection.
Restore appropriate identity mappings for:

* Character ownership.
* Voice participant identity.
* Administrative state.
* Local mute preferences.
* Networked interactions.

Prevent duplicate characters or duplicate active identities.
TASK 18 — Automatic reconnection
When a player unexpectedly loses connection, attempt automatic reconnection.
Expected behavior:

1. Detect connection interruption.
2. Display a concise Reconnecting notification.
3. Preserve the reconnectable session information.
4. Attempt reconnection using bounded retries.
5. Validate the player's reserved identity.
6. Restore the multiplayer connection.
7. Synchronize the latest authoritative world state.
8. Restore the player's reserved character state.
9. Restore appropriate voice and administrative state.
10. Resume gameplay.

Use reasonable retry intervals and backoff.
Do not aggressively flood EOS services.
Allow cancellation.
If reconnection becomes impossible, return the player to the main menu with an understandable explanation.
Reconnect eligibility must remain independent of ordinary late joining.
A reserved player can reconnect even when late joining is disabled.
TASK 19 — Reconnection after application restart
Support recovery after an unexpected application closure or crash where technically feasible.
Preserve only the minimum necessary local reconnect information.
On a subsequent launch, determine whether a valid previous session can be recovered.
Provide a clean reconnect option when appropriate.
Avoid intrusive prompts for sessions that have already ended.
Do not store unnecessary sensitive session information.
Do not persist authentication secrets or raw tokens outside the existing approved architecture.
Validate reconnect eligibility with the current authoritative host.
If automatic recovery after a full application restart cannot be safely supported by the current EOS integration, document the limitation and implement the best supported recovery behavior.
Do not falsely report full crash recovery when only temporary connection interruption has been tested.
TASK 20 — Reconnection state restoration
Restore appropriate player state following successful reconnection.
Preserve:

* Player identity.
* Player name.
* Reserved character position.
* Character rotation.
* Stamina.
* Relevant movement state.
* Flashlight state where appropriate.
* Applicable administrative mute state.
* Other registered reconnectable state.

Synchronize the current world before enabling gameplay.
Do not restore stale object ownership if that object was safely released during disconnection.
Prevent state duplication.
Handle cases where the match was restarted while the player was disconnected.
Handle cases where the session returned to the lobby.
Handle cases where hosting responsibility changed during the disconnection.
TASK 21 — Session exclusion and reconnection security
Review the existing Batch 03 kicked-player exclusion mechanism.
Ensure that kicked players cannot bypass exclusion through:

* Late joining.
* Public lobby discovery.
* Private lobby codes.
* Automatic reconnection.
* Application restart using the same authenticated identity.
* Host migration.
* Voluntary host transfer.

Preserve exclusion records throughout the current session.
Do not introduce permanent account bans.
Do not expose exclusion administration to ordinary players.
Add focused tests using an otherwise joinable active match.
The previous human kick test confirmed successful removal but did not independently verify exclusion because late joining was unavailable.
Include this verification in the Batch 04 human playtest.
TASK 22 — Host candidate eligibility
Implement a reusable host candidate selection mechanism.
A candidate should be:

* Currently authenticated.
* Connected to the session.
* Eligible to assume authority.
* Using a compatible protocol version.
* Sufficiently synchronized.
* Not administratively excluded.
* Capable of participating in the required network architecture.

Do not select disconnected or reserved players.
Where practical, consider relevant connection quality measurements.
Use deterministic selection rules.
Document the selection architecture.
TASK 23 — Host connection quality assessment
Where supported, evaluate candidate connection quality to the remaining connected players.
Prefer the eligible candidate with the best overall connection quality, using average latency to remaining players as the primary proposed measurement.
Consider reliability information if it is available and meaningful.
Do not fabricate unavailable peer-to-peer latency measurements.
Do not assume that latency to the previous host accurately represents every possible replacement host's connectivity.
Use a deterministic fallback when direct measurements are unavailable or insufficient.
Avoid excessive probing traffic.
The fallback must produce a consistent result across participants.
Keep host candidate selection understandable and configurable.
Do not spend disproportionate time developing sophisticated host-selection optimization.
Reliable deterministic selection is more important than theoretically optimal selection.
TASK 24 — Voluntary host transfer
Allow the current host to deliberately transfer hosting responsibility to another eligible connected player.
Provide access through Player Stats & Management or the host administration interface.
Expected behavior:

1. Host selects an eligible player.
2. Host requests transfer.
3. Selected player receives a concise acceptance prompt.
4. Selected player accepts or declines.
5. If accepted, begin authoritative host transfer.
6. Synchronize required state.
7. Transfer lobby ownership and gameplay authority as required.
8. Update administrative permissions.
9. Restore normal gameplay.

If the selected player declines or becomes unavailable, retain the existing host.
The previous host becomes a regular player after successful transfer.
They may continue playing or leave.
Prevent unauthorized clients from transferring hosting authority.
Use appropriate bounded timeouts.
Keep the interface clean and simple.
TASK 25 — Graceful host departure
When the current host intentionally selects Leave Match, automatically transfer hosting responsibility to another eligible connected player.
Do not end the session for everyone merely because the current host leaves.
Use graceful migration when the existing host is still available to provide the latest authoritative state.
Normal application exit should attempt the same graceful migration where practical.
If no other eligible players remain, close the session appropriately.
Distinguish voluntary departure from explicit End Session.
Explicit End Session intentionally terminates the session for everyone and must not initiate host migration.
Provide clear concise interface behavior.
TASK 26 — Unexpected host loss detection
Implement reliable detection of unexpected host loss.
Applicable situations:

* Host application crash.
* Host network interruption.
* Host connection timeout.
* Unexpected process termination.

Avoid unnecessarily initiating migration during a brief recoverable network fluctuation.
Use appropriate connection monitoring and bounded detection thresholds.
Prevent different players from independently initiating incompatible migration operations.
Freeze gameplay when authoritative host state is unavailable.
Allow networking and recovery operations to continue.
TASK 27 — Automatic host migration
Implement automatic host migration following graceful or unexpected host departure.
Select an eligible replacement host using the established candidate selection mechanism.
Support:

* Lobby ownership transfer.
* Gameplay authority transfer.
* Network connection re-establishment.
* World state restoration.
* Player identity restoration.
* Object authority restoration.
* Administrative permission restoration.
* Voice communication recovery.
* Session continuation.

Preserve the existing match rather than restarting it.
Use a synchronized recovery freeze when necessary.
If the first candidate cannot assume hosting responsibility, attempt another eligible candidate using a bounded recovery strategy.
If no safe migration path exists, terminate the session cleanly with an understandable explanation.
Do not leave players in a permanently frozen or inconsistent session.
TASK 28 — Prevent split-brain authority
Ensure that only one authoritative gameplay host exists for a match.
Implement appropriate mechanisms for:

* Authoritative host identification.
* Migration generation or authority epoch.
* Rejecting messages from obsolete hosts.
* Rejecting stale authority claims.
* Rejecting incompatible recovery states.
* Consistent authority selection.
* Detecting conflicting migration outcomes.

Use EOS lobby ownership or another appropriate authoritative coordination mechanism where supported.
Do not rely exclusively on independent local assumptions.
If the architecture cannot safely resolve a network partition, prefer failing cleanly over allowing two conflicting authoritative worlds.
Document any consistency and availability trade-offs.
TASK 29 — Authoritative gameplay state restoration
During host migration, restore the current authoritative world state.
Preserve:

* Match identity.
* Existing player roster.
* Player positions and rotations.
* Player stamina.
* Relevant movement states.
* Beach ball state.
* Networked physics state.
* Object ownership.
* Door states.
* Light switches.
* Lighting states.
* Flashlights.
* Registered future gameplay state.

Do not reload the original default map state unless recovery is impossible and the session is explicitly terminated.
For unexpected host loss, restore the latest valid synchronized snapshot available to the new host.
A small amount of state rollback may be unavoidable if the previous host crashed before distributing its most recent changes.
Minimize rollback where practical.
Document the actual expected rollback behavior.
Do not claim perfect zero-loss migration unless it has genuinely been established.
TASK 30 — Networked object ownership migration
Transfer ownership and authority for existing networked objects safely.
Pay particular attention to the beach ball.
Handle:

* Ball resting in the world.
* Ball moving or bouncing.
* Ball held by a remaining player.
* Ball held by the departing host.
* Ball held by a disconnected player.
* Simultaneous ownership requests during recovery.

Prevent:

* Duplicate objects.
* Lost objects.
* Permanently locked objects.
* Conflicting ownership.
* Invalid physics authority.
* Obsolete owner references.

Preserve existing exclusive object ownership guarantees.
Use the reusable state registry so future games can register additional networked objects.
Do not introduce inventory or equipment systems.
TASK 31 — Lobby continuity during host migration
Preserve the existing lobby and session identity where supported.
Prefer retaining:

* Existing lobby identity.
* Public or private status.
* Lobby name.
* Lobby code.
* Late joining preference.
* Player capacity.
* Current participant roster.
* Reserved reconnection slots.
* Session exclusion records.

Update the authoritative host identification.
Ensure the lobby browser reflects the current session state.
Preserve streamer-safe lobby code privacy.
If the existing EOS integration requires recreation of the lobby or changes to its identifier during migration, document this limitation and implement the safest supported recovery mechanism.
Do not silently present a changed lobby code as though it were unchanged.
TASK 32 — Administrative state migration
Preserve session-level administrative state during host transfer and migration.
Include:

* Host identity.
* Host permissions.
* Administrative mute states.
* Kicked-player exclusion records.
* Reserved player slots.
* Relevant session configuration.

Only the new authoritative host may perform host-only actions after migration.
The previous host loses administrative authority.
An original host who reconnects becomes a regular player.
They do not automatically reclaim hosting privileges.
Prevent obsolete host messages from modifying the recovered session.
Preserve the permanent requirement that the current host cannot be vote-kicked.
TASK 33 — Active vote handling during recovery
Define safe handling of active vote-kick operations during host migration and other major recovery events.
The recommended default is to cancel an active vote when authoritative hosting changes.
Display a concise system message explaining the cancellation.
Avoid incorrectly applying an incomplete or stale vote after migration.
Preserve relevant cooldown or abuse-prevention state where practical.
Allow a new vote to be initiated after recovery according to the established rules.
Do not change the existing 50% approval threshold.
Document the selected behavior.
All real human vote-kick testing requiring three or more players remains deferred to Batch 06.
TASK 34 — Voice communication during recovery
Preserve and restore the validated Batch 03 voice communication architecture.
Handle voice lifecycle during:

* Late joining.
* Unexpected player disconnection.
* Reconnection.
* Voluntary host transfer.
* Graceful host migration.
* Unexpected host migration.
* Return to lobby.
* Session termination.

Ensure:

* Voice participants correspond to current authenticated identities.
* Global lobby voice functions when in the lobby.
* Proximity voice functions during gameplay.
* Microphone settings remain intact.
* Push-to-talk remains functional.
* Voice activation remains functional.
* Local mute preferences remain intact.
* Individual player volume preferences remain intact.
* Administrative mute states remain authoritative.
* Remote voice playback routes recover appropriately.
* Stale or duplicate audio playback streams are removed.

Keep voice available during recovery where technically feasible.
Do not allow voice recovery failure to corrupt gameplay recovery.
Report voice recovery failures separately and understandably.
Preserve the validated secure certificate repair mechanism.
Do not modify certificate validation or certificate repair unnecessarily.
TASK 35 — EOS RTC recovery limitations
Review the previously documented EOS RTC recovery limitation.
The existing plugin may not support independently restarting certain failed RTC voice connections.
Investigate appropriate supported recovery behavior within the existing architecture.
Where feasible, restore voice communication following:

* Connection interruption.
* Reconnection.
* Host migration.
* Lobby ownership transfer.

If voice recovery requires rejoining the EOS lobby or another supported session operation, ensure that operation does not unnecessarily destroy the recovered gameplay state.
Do not claim independent voice reconnection support if the plugin does not expose the required functionality.
Document limitations accurately.
Do not replace the entire voice architecture solely to eliminate a minor recovery limitation.
Prioritize reliable supported behavior.
TASK 36 — Intercom and radio state recovery
Preserve the existing remote voice routing architecture.
Ensure that recovery operations do not leave:

* Stuck intercom transmission.
* Stuck radio transmission.
* Obsolete remote playback sources.
* Invalid participant routing.
* Duplicate playback.
* Unauthorized transmission.

The owner has clarified that the North and South stationary radio demonstration devices were successfully tested during Batch 03.
Record basic paired radio communication as human-validated.
Do not implement additional walkie-talkies, handheld equipment, inventory or batteries.
Retain the existing devices and test map.
Verify that administrative global mute applies to intercom and radio transmission.
Include this specific verification in the Batch 04 human checklist.
TASK 37 — Local preferences and transient state
Preserve relevant local preferences throughout recovery operations.
Include:

* Player name.
* Microphone device preference.
* Output device preference.
* Voice transmission mode.
* Push-to-talk key.
* Microphone gain.
* Activation threshold.
* Incoming voice volume.
* Individual player volume preferences.
* Local mute preferences.
* Existing graphics and gameplay preferences.

Do not synchronize private local settings to other players unnecessarily.
Clear or safely restore transient states such as:

* Open interaction menus.
* Stuck input.
* Active intercom transmission.
* Active radio transmission.
* Temporary recorder activity.
* Incomplete interactions.

Do not permanently retain local microphone recordings.
TASK 38 — Recovery cancellation and failure handling
Implement clear bounded failure behavior.
Handle:

* Reconnection timeout.
* Reservation expiration.
* Session no longer exists.
* Host migration failure.
* No eligible replacement host.
* State synchronization failure.
* Invalid state snapshot.
* Incompatible network protocol.
* Player voluntarily cancels recovery.
* Administrative exclusion.

Display concise player-facing messages.
Place technical explanations in diagnostics.
Ensure the application remains usable after recovery failure.
Return to the appropriate menu when recovery cannot continue.
Do not require restarting the application merely because a recovery operation failed.
TASK 39 — Limited network reliability investigation
Review the previously documented intermittent packet loss and connection observations.
The owner has confirmed that their internet connection uses Wi-Fi and experiences occasional instability during ordinary gaming.
Do not spend excessive development time investigating the owner's internet connection.
Previously reported observations include:

* Intermittent 71–80% packet-loss measurements around match startup during automated testing.
* Intermittent laptop EOS authentication timeouts.
* Occasional shutdown object cleanup warnings.
* Previously observed timing-dependent test failures.

Perform a focused software-level review of:

* Packet-loss measurement accuracy.
* Startup synchronization bursts.
* Excessive packet transmission.
* Network packet-size limits.
* Connection timeout behavior.
* Obvious duplicate networking work.
* Obvious resource lifecycle errors.
* Recovery behavior under temporary connection interruption.

Correct clearly reproducible implementation defects.
If no reproducible software defect is identified after proportionate focused investigation, document the observation and move on.
Do not:

* Troubleshoot the owner's router.
* Change Wi-Fi configuration.
* Change Windows Firewall settings.
* Investigate the owner's ISP.
* Perform an unnecessary networking rewrite.
* Spend prolonged development time attempting to eliminate ordinary internet instability.

Extensive network stress testing and optimization remain scheduled for Batch 06.
Do not incorrectly attribute all automated packet-loss observations to the owner's Wi-Fi without evidence.
TASK 40 — Resource cleanup and shutdown
Review the previously documented shutdown and object cleanup observations.
Ensure appropriate cleanup of:

* Multiplayer peers.
* EOS connections.
* Lobby membership.
* Voice channels.
* Audio playback streams.
* Player objects.
* Held object ownership.
* Recovery operations.
* Reconnection timers.
* Migration state.
* Reserved player state.
* Network callbacks.

Correct clearly identified resource leaks and lifecycle defects.
Avoid speculative large-scale refactoring.
Document any unresolved intermittent warnings.
Do not claim an unresolved warning has been fixed merely because it did not occur during one subsequent test.
TASK 41 — Diagnostics and clean status presentation
Extend F3 with useful recovery diagnostics.
Preserve prominent FPS and ping at the top.
Include packet-loss information when genuinely available.
Add appropriate technical information for:

* Current session state.
* Current recovery state.
* Current authoritative host.
* Host migration generation.
* Reconnection attempts.
* Reserved player count.
* Reservation expiration.
* Snapshot sequence or version.
* Synchronization status.
* Relevant connection errors.
* Voice recovery state.

Keep ordinary player-facing interfaces simple.
Do not expose raw lobby codes.
Do not expose authentication tokens, privileged credentials or unnecessary sensitive identifiers.
Do not log raw voice content.
Avoid cluttering the gameplay HUD.
TASK 42 — Update Batch 03 human validation records
The owner has clarified additional Batch 03 results.
Record the following as human-validated:

* Basic North and South stationary radio communication.
* Host global mute and unmute.
* Remote voice routing.
* Individual incoming voice volume adjustment.
* Local mute and unmute.
* Immediate host kick.
* Restart Match.
* Return Everyone to Lobby.

The following specific checks remain outstanding:

* Global administrative mute enforcement through intercoms.
* Global administrative mute enforcement through radios.
* Kicked-player session exclusion in an otherwise joinable active match.
* Explicit End Session action returning everyone to the main menu.
* Visual verification of the simplified Voice Chat Setup and Voice Chat Ready interfaces.
* Visual verification of the improved F3 presentation.

Include these checks in the Batch 04 human playtest.
Do not rebuild existing systems merely because a specific human acceptance check remains outstanding.
All tests requiring three or more actual players remain scheduled for Batch 06.
Preserve all documented uncertainties and distinguish them from confirmed implementation blockers.
TASK 43 — Testing environment and development test tools
Preserve the existing MFT test environment.
Do not redesign the map unnecessarily.
Use the existing:

* Movement course.
* Beach ball.
* Doors.
* Light switches.
* Lighting room.
* Flashlights.
* Audio recording station.
* Acoustic testing areas.
* Intercoms.
* North and South radio demonstration devices.

Where appropriate, create development-only testing facilities for:

* Simulated connection interruption.
* Simulated host departure.
* Controlled snapshot restoration.
* Reconnection reservation expiration.
* Multiple simulated participants.
* Migration candidate selection.

Keep development-only fault injection tools separate from normal player administration.
Do not expose artificial networking failure controls in the ordinary release interface.
Provide clear test instructions.
Allow temporarily shortened reconnection reservation durations through an appropriate developer configuration so expiration tests do not unnecessarily consume several minutes.
Preserve 180 seconds as the normal configurable default.
TASK 44 — Focused automated recovery tests
Create and execute appropriate focused automated tests for:

* Late joining enabled.
* Late joining disabled.
* Public active-match admission.
* Private active-match admission.
* Full session rejection.
* Reserved slot accounting.
* Concurrent admission attempts.
* Stable player identity validation.
* Snapshot creation.
* Snapshot validation.
* Snapshot versioning.
* Snapshot restoration.
* Incomplete snapshot handling.
* Late-join state synchronization.
* Unexpected disconnect detection.
* Intentional departure handling.
* Reconnect eligibility.
* Reconnect reservation expiration.
* Character cleanup after expiration.
* Reconnection with late joining disabled.
* Kicked-player exclusion.
* Host candidate eligibility.
* Deterministic host selection.
* Voluntary host transfer.
* Graceful host departure.
* Unexpected host migration.
* Rejection of obsolete host authority.
* Prevention of duplicate authoritative state.
* Player state restoration.
* Physics ownership restoration.
* Administrative state restoration.
* Voice lifecycle recovery.
* Recovery cancellation.
* Recovery failure.
* Session termination.

Use actual EOS integration tests where feasible.
Distinguish real EOS tests from local transport and simulated tests.
Do not claim that local simulated host migration establishes production EOS host migration behavior.
TASK 45 — Final integration and regression testing
After completing the implementation tasks, perform one proportionate final integration and regression pass.
Verify all feasible Batch 04 requirements.
Preserve previously validated functionality from Batches 01, 02 and 03.
Pay particular attention to:

* EOS authentication.
* Public and private lobbies.
* Automatic lobby discovery.
* Lobby text chat.
* In-game text chat.
* Voice activation.
* Push-to-talk.
* Proximity voice.
* Universal sound propagation.
* Intercoms.
* Radio demonstration.
* Player Stats & Management.
* Local mute.
* Administrative mute.
* Immediate host kick.
* Restart Match.
* Return Everyone to Lobby.
* End Session.
* Movement.
* Stamina.
* Physics.
* Object ownership.
* Door interaction.
* Lighting.
* Flashlights.
* Crosshair alignment.
* Existing streamer-safe lobby code behavior.
* Secure certificate repair.

Use independently authenticated EOS clients where feasible.
Do not falsely report unperformed real multiplayer testing.
Follow the established three-attempt rule for unresolved implementation failures.
Document important technical uncertainties and actual limitations.
Do not block the entire batch solely because a real three-or-more-player human test must be deferred to Batch 06.
However, do not ignore a confirmed significant implementation defect.
TASK 46 — Categorized implementation documentation
Update relevant feature documentation throughout implementation.
Document:

* Late joining configuration.
* Active-match admission.
* World state registry.
* Snapshot architecture.
* Snapshot versioning.
* Adding future synchronized gameplay state.
* Late-join synchronization.
* Reconnection architecture.
* Stable reconnect identity.
* Reserved slot behavior.
* Reservation configuration.
* Disconnected character behavior.
* Host candidate selection.
* Voluntary host transfer.
* Graceful host migration.
* Unexpected host migration.
* Authoritative state restoration.
* Split-brain prevention.
* Object ownership migration.
* Lobby continuity.
* Administrative state migration.
* Voice recovery.
* Synchronized gameplay freeze.
* Recovery interface.
* Failure handling.
* Diagnostics.
* Security considerations.
* Performance considerations.
* Actual recovery limitations.

Provide clear instructions explaining how future games can extend these systems.
Keep documentation concise, accurate and consolidated.
Do not reconstruct all documentation only at the end of the batch.
TASK 47 — Human playtest checklist
Create docs/batch04/PLAYTEST.md.
Keep the human checklist practical and concise.
Separate testing into three categories.
Part A — Solo testing
Include only applicable checks such as:

* Clean menus and recovery interfaces.
* Late joining configuration.
* Reconnection configuration where exposed.
* Recovery interface cancellation.
* Relevant development test tools.
* F3 presentation.
* Existing gameplay functionality where directly affected.

Part B — Desktop and laptop testing
Include:

* Normal public and private lobby connectivity.
* Joining an active match when late joining is enabled.
* Rejection when late joining is disabled.
* Receiving the existing world state.
* Correct door and light states.
* Correct beach ball position and ownership.
* Correct existing player positions.
* Unexpected client disconnection.
* Automatic reconnection.
* Restoration of reserved player state.
* Reconnection with late joining disabled.
* Reservation expiration and slot release.
* Voluntary host transfer.
* Previous host becoming a regular player.
* Graceful host departure with automatic migration.
* Unexpected host loss with automatic migration.
* Match state preservation.
* Gameplay freeze and automatic resumption.
* Voice communication after recovery.
* Administrative permissions after migration.
* Original host reconnecting as a regular player.
* Global mute enforcement through intercoms and radios.
* Kicked-player exclusion with late joining enabled.
* Explicit End Session.
* Application closure.
* Acceptable FPS and latency.

Provide safe practical instructions for simulating disconnection or host loss.
Do not require permanent changes to the owner's Windows networking configuration.
Do not require disabling security software.
Avoid an unnecessarily long human checklist.
Part C — Group testing deferred to Batch 06
Include all checks requiring three or more actual players, such as:

* Multiple host candidates.
* Selection of the most suitable replacement host.
* Migration while several players are interacting.
* Late joining an active multi-player session.
* Simultaneous late joining requests.
* Multiple disconnected players.
* Multiple reserved slots.
* Reconnection while migration is occurring.
* Host migration with several remaining participants.
* Multiple consecutive host migrations.
* Group voice recovery.
* Group administrative state recovery.
* Vote kicking.
* Vote threshold and tie behavior.
* Eight-player capacity.
* Eight-player networking and voice performance.
* Network stress and stability.
* Repeated session recovery under adverse conditions.

Do not mark deferred group tests as human-passed.
Preserve automated and simulated coverage.
These group tests will be performed with the owner's friends before final MFT release acceptance.
TASK 48 — Windows export and automatic GitHub prerelease
Follow the mandatory distribution workflow established in CLAUDE.md.
After completing implementation, focused testing, final regression testing and necessary corrections:

1. Commit all completed changes to MFT-04-PG.
2. Push MFT-04-PG to GitHub.
3. Export the updated standalone Windows build.
4. Preserve the working EOS configuration.
5. Preserve the validated Windows runtime dependency solution.
6. Preserve the validated certificate repair mechanism.
7. Verify all required runtime dependencies.
8. Verify that the game does not depend on developer-only software or local development files.
9. Package the complete standalone Windows build into a ZIP.
10. Verify the ZIP contents.
11. Create a GitHub prerelease targeting the exact tested commit.
12. Attach the Windows ZIP.
13. Provide the release page link.

Use consistent Batch 04 versioning, expected to be v0.0.4.
Update the network protocol version where required.
Ensure incompatible builds cannot accidentally connect.
Keep the repository private.
Do not commit privileged credentials, authentication tokens, local microphone recordings or generated build artifacts.
Automatically publish the downloadable playtest release without requiring a separate owner request.
If subsequent human testing identifies problems, correct them on MFT-04-PG and automatically publish an updated playtest prerelease.
TASK 49 — Batch completion report
Provide a concise final report containing:

* Completed tasks.
* Incomplete or blocked tasks.
* Selected recovery architecture.
* Important technical decisions.
* EOS SDK or plugin limitations.
* Late joining capabilities.
* Snapshot and synchronization capabilities.
* Reconnection capabilities.
* Host transfer capabilities.
* Host migration capabilities.
* Expected state rollback limitations.
* Administrative state preservation.
* Voice recovery behavior.
* Actual tests performed.
* Actual test results.
* Outstanding human tests.
* Known uncertainties.
* Known limitations.
* Configuration locations.
* Relevant documentation.
* Windows build location.
* GitHub prerelease link.
* Exact tested commit.
* Branch and push status.

Explicitly identify decisions made without owner guidance.
Distinguish:

* Confirmed working functionality.
* Confirmed implementation defects.
* Technical uncertainties.
* Automated validation.
* Human validation.
* Deferred group testing.

Stop for human playtest approval.
Do not create a pull request.
Do not merge into main.
Do not delete the development branch.
Do not create MFT-05-PG.
Do not start Batch 05.
After human testing, the owner will provide a separate correction, approval and merge prompt.
GLOBAL CONSTRAINTS

* Follow CLAUDE.md.
* Preserve all validated functionality from Batches 01, 02 and 03.
* All implementation changes occur on MFT-04-PG.
* Never commit or push directly to main.
* Never force-push.
* Never discard unrelated user changes.
* Preserve development branches and release tags.
* Never expose privileged credentials.
* Preserve the existing renderer unless explicitly authorized otherwise.
* Preserve secure certificate verification.
* Preserve the built-in certificate repair mechanism.
* Preserve streamer-safe lobby code privacy.
* Clean, neutral, readable and consistent interfaces.
* Minimal ordinary gameplay HUD.
* Technical details belong in F3 and logs.
* No automatic gameplay tutorial instructions.
* No unnecessary refactoring.
* No repeated full regression tests between individual tasks.
* No excessive investigation of ordinary internet instability.
* No router, ISP or Windows network configuration changes.
* No artistic polish.
* No scoreboard.
* No scoring system.
* No team or party system.
* No match timer.
* No add-time controls.
* No health, damage, combat, weapons or death mechanics.
* No inventory system.
* No handheld radio equipment mechanics.
* No enemy AI.
* No sanity or infection systems.
* No voice cloning or impersonation.
* No permanent microphone recordings.
* No game-specific mechanics.
* No complete general settings overhaul until Batch 05.
* No false claims about automated or human test results.
* Automatically publish the downloadable Windows playtest prerelease.
* Wait for explicit human approval and merge authorization.

The objective is a dependable reusable multiplayer recovery foundation in which new players can join an active game, disconnected players can reconnect, and hosting responsibility can transfer without unnecessarily destroying the current match.
Keep the implementation practical, extensible, secure and suitable for future MFT-based games.
