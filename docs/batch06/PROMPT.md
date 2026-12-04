# Batch 06 — original brief (verbatim)

MFT — Batch 06: Final Validation & Template Preparation
Developer: PG
Batch: 06
Development branch: MFT-06-PG
Target validation version: 0.0.6
Future official template version: 1.0.0

PRIMARY OBJECTIVE
MFT has reached functional completion.
The owner is satisfied with the existing functionality, presentation, multiplayer architecture, settings, character controller and overall template.
The objective of Batch 06 is no longer feature development.
The objective is to systematically investigate the entire project, discover and correct defects, validate stability, review security, improve measurable performance, perform controlled refactoring and prepare MFT to become a reusable multiplayer game development template.
MFT will be used as the foundation for multiple independent games.
Future developers must be able to remove the existing demonstration environment, replace assets, change game identity, configure a different EOS project and begin developing a new game without rebuilding the existing infrastructure.
Prioritize:

* Stability.
* Reliability.
* Security.
* Correctness.
* Performance.
* Maintainability.
* Reusability.
* Clean project organization.
* Clear developer documentation.
* Preservation of accepted functionality.

FEATURE FREEZE
The owner considers the planned feature set complete.
Do not introduce new gameplay functionality.
Do not introduce unnecessary improvements to systems that already work.
Do not redesign the existing menus.
Do not introduce artistic polish.
Do not expand the scope of the template.
Only modify existing functionality when necessary to:

* Correct a confirmed defect.
* Resolve a significant security issue.
* Correct an existing requirement that is not functioning as intended.
* Eliminate a measurable performance problem.
* Improve maintainability without changing accepted behavior.
* Make the template easier to configure and reuse.

Document decisions and technical uncertainties.
Do not manufacture problems merely to justify changes.
If an existing system works correctly, preserve it.

HUMAN TESTING
The owner will independently perform real multiplayer testing with several players over the next few days.
Human group testing is not part of your current execution responsibilities.
Do not wait for those human testing results before performing the technical work described in this prompt.
The existing v0.0.5 build remains available for human multiplayer testing while Batch 06 development proceeds.
Any human-reported issues will be provided separately.
Preserve all outstanding human validation requirements.
Do not mark unperformed human tests as passed.
Do not claim simulated multiplayer testing is equivalent to actual human multiplayer testing.
Do not merge Batch 06 or officially release MFT 1.0.0 until the owner explicitly authorizes it.

DEVELOPMENT WORKFLOW
Read CLAUDE.md in its entirety.
Follow all permanent Git, documentation, testing, security and distribution instructions.
The following batches are completed, human-approved and merged:

* Batch 00 — Development Workflow.
* Batch 01 — Multiplayer Foundation & Lobby System.
* Batch 02 — First-Person Controller & Interactive World.
* Batch 03 — Communication & Administration.
* Batch 04 — Multiplayer Reliability & Recovery.
* Batch 05 — Complete Settings & Template Customization.

The latest confirmed main merge commit is a154aee.
The latest human-approved Windows playtest build is v0.0.5, targeting commit 3771d9d.
Execute the technical phases sequentially.
For each investigation or implementation task:

1. Review the relevant existing implementation and documentation.
2. Establish the actual behavior.
3. Identify confirmed defects or meaningful improvement opportunities.
4. Document findings.
5. Correct confirmed defects where appropriate.
6. Perform focused verification.
7. Update relevant documentation.
8. Commit logically related changes.
9. Continue to the next task.

Follow the established three-attempt rule.
Do not perform a complete regression pass after every individual correction.
Perform comprehensive regression testing at the major checkpoints defined below.
Avoid excessive reporting, redundant testing, unnecessary screenshots, repeated file reading and speculative refactoring.

PHASE A — BASELINE AND PROJECT PREPARATION

TASK 01 — Project preparation

* Verify the MFT working directory.
* Verify the existing Godot installation and version.
* Verify that the current branch is main.
* Verify that local main is clean and synchronized with origin/main.
* Confirm Batch 05 is fully merged.
* Confirm no outstanding pull requests or unfinished Git operations remain.
* Create MFT-06-PG from the latest clean main.
* Do not overwrite or reset an existing branch.
* Preserve every previous development branch and release tag.
* Preserve the existing renderer.
* Preserve the working EOS configuration.
* Save this prompt in docs/batch06/PROMPT.md.
* Create docs/batch06/STATUS.md containing the complete technical checklist.

All Batch 06 development must occur on MFT-06-PG.
Never commit or push directly to main.

TASK 02 — Preserve the authoritative roadmap
Maintain the existing seven-batch roadmap:

* Batch 00 — Development Workflow.
* Batch 01 — Multiplayer Foundation & Lobby System.
* Batch 02 — First-Person Controller & Interactive World.
* Batch 03 — Communication & Administration.
* Batch 04 — Multiplayer Reliability & Recovery.
* Batch 05 — Complete Settings & Template Customization.
* Batch 06 — Final Validation & Template Preparation.

Do not create additional roadmap batches.
CLAUDE.md remains the authoritative roadmap and permanent development instruction document.
Batch 06 prepares the template.
Official release and final project closure require separate owner authorization.

TASK 03 — Establish the original technical baseline
Before modifying application functionality, establish a reference baseline.
Record:

* Exact starting commit.
* Current application version.
* Current network protocol version.
* Godot version.
* Renderer.
* EOS SDK version.
* EOS plugin version.
* Existing automated test results.
* Existing runtime warnings.
* Existing known limitations.
* Existing unresolved technical uncertainties.
* Windows export behavior.
* Exported package size.
* Relevant dependency versions.

Run the existing automated test suite to establish the current actual result.
Do not assume historical test results still represent the current project.
Record any failures or intermittent results.
Preserve the original baseline for comparison after debugging and refactoring.

TASK 04 — Establish performance measurements
Collect practical baseline measurements where available.
Include representative measurements of:

* Idle main menu performance.
* Lobby performance.
* Single-player test map performance.
* Local multiplayer performance.
* Frame rate.
* Frame-time consistency.
* CPU usage.
* GPU usage.
* Memory consumption.
* Physics processing.
* Network traffic.
* Voice processing overhead.
* Scene loading duration.
* Match startup duration.
* Host migration recovery duration.

Record the test hardware, environment and conditions.
Do not fabricate unavailable measurements.
Do not treat measurements from one computer as universal performance guarantees.
Use comparable conditions for subsequent before-and-after measurements.

TASK 05 — Consolidate known limitations and outstanding checks
Review previous batch documentation and consolidate outstanding technical items.
Include:

* Temporary connection interruption without restarting the application.
* Reconnection when ordinary late joining is disabled.
* Multiple-player synchronization.
* Multiple-player host migration.
* Group voice communication.
* Vote-kick threshold and tie behavior.
* Session recovery with several connected players.
* Connection-quality-based host candidate selection.
* Intermittent EOS sign-in timeouts.
* Intermittent packet-loss observations.
* Previously documented resource cleanup warnings.
* F8 developer simulation uncertainty on owner hardware.
* Certificate setup interface visual checks.
* Outstanding individual video and graphics settings checks.
* Automatic display rollback.
* Multiple monitor behavior.
* Outstanding audio settings checks.
* Outstanding camera and gameplay settings checks.
* Keyboard and mouse rebinding.
* Controller rebinding.
* Controller sensitivity and deadzones.
* Controller push-to-talk.
* Input prompt switching.
* Multiple detected controllers.
* Settings persistence during multiplayer recovery.

Distinguish:

* Confirmed defects.
* Accepted limitations.
* Unconfirmed observations.
* Unperformed human tests.
* Previously resolved defects.

Do not reopen accepted limitations without a demonstrated reason.

PHASE B — SYSTEMATIC BUG DISCOVERY

TASK 06 — Create the technical bug register
Create docs/batch06/BUG_REGISTER.md.
Document every confirmed bug discovered during Batch 06, including defects corrected immediately.
Each entry must contain:

* Unique bug identifier.
* Affected system.
* Severity.
* Description.
* Reproduction steps.
* Expected behavior.
* Actual behavior.
* Relevant evidence.
* Confirmed or suspected root cause.
* Action taken.
* Verification method.
* Verification result.
* Current status.
* Relevant commit or test reference where practical.

Use appropriate severity classifications:

* Critical.
* High.
* Medium.
* Low.
* Cosmetic.

Use appropriate statuses:

* Open.
* Investigating.
* Resolved.
* Deferred.
* Accepted limitation.

Maintain a separate section for unconfirmed observations.
Do not label speculative concerns as confirmed bugs.
Update the register throughout Batch 06 rather than reconstructing it at the end.

TASK 07 — Independent source code audit
Review the complete project-owned application source code.
Approach the project critically rather than assuming that previous implementation decisions are correct.
Investigate:

* Incorrect assumptions.
* Invalid state transitions.
* Missing input validation.
* Unhandled errors.
* Race conditions.
* Stale references.
* Invalid object access.
* Duplicate initialization.
* Incomplete cleanup.
* Incorrect asynchronous behavior.
* Unbounded retry loops.
* Unbounded collections.
* Incorrect signal handling.
* Incorrect ownership handling.
* Inconsistent settings application.
* Unreachable or obsolete code.
* Fragile dependencies between systems.

Review third-party integration points, but do not unnecessarily modify third-party SDK or plugin internals.
Do not rely exclusively on existing automated tests.
Existing tests may reproduce the same assumptions as the implementation.
Create additional focused tests where meaningful gaps are identified.

TASK 08 — Authentication and application lifecycle investigation
Investigate existing EOS authentication behavior.
Test appropriate scenarios involving:

* Successful sign-in.
* Failed sign-in.
* Sign-in timeout.
* Automatic retry.
* Cancelled operations.
* Repeated application launches.
* Repeated application shutdown.
* Interrupted authentication.
* Missing or invalid configuration.
* Recovery following a failed authentication attempt.

Investigate the previously observed intermittent laptop sign-in timeout only at the software level.
Do not spend excessive time investigating ordinary internet instability.
Ensure the application remains usable after authentication failure.
Check that authentication state and callbacks are cleaned up correctly.
Preserve the existing validated EOS architecture.

TASK 09 — Lobby and admission investigation
Actively test the existing lobby system for defects.
Investigate:

* Public lobby creation.
* Private lobby creation.
* Lobby discovery.
* Automatic refresh.
* Invalid lobby codes.
* Stale lobby information.
* Full lobby admission.
* Reserved player slot accounting.
* Concurrent join attempts.
* Repeated join attempts.
* Incompatible protocol versions.
* Joining during match startup.
* Joining during session recovery.
* Joining an ended session.
* Late joining enabled.
* Late joining disabled.
* Kicked-player exclusion.

Ensure admission is validated authoritatively.
Look for duplicate player identities, incorrect capacity accounting and stale lobby entries.
Preserve existing public and private lobby behavior.

TASK 10 — Networking and synchronization investigation
Review and test existing networking infrastructure.
Investigate:

* Stale network messages.
* Duplicate messages.
* Invalid message content.
* Incorrect message ordering.
* Incomplete state transfers.
* Invalid snapshots.
* Snapshot version mismatches.
* Snapshot restoration.
* Concurrent world state updates.
* Unnecessary state transmission.
* Incorrect authority assumptions.
* State changes during synchronization.
* State changes during match restart.
* Network interruptions during late joining.
* Multiple simulated participants.

Verify that connected players converge toward the correct authoritative world state.
Do not confuse ordinary network latency with an implementation defect.
Do not rewrite the networking architecture unnecessarily.

TASK 11 — Reconnection and reservation investigation
Investigate:

* Temporary connection interruptions.
* Automatic reconnection.
* Application restart recovery.
* Reserved player identity validation.
* Multiple reserved slots.
* Reservation expiration.
* Duplicate reconnect attempts.
* Reconnection when late joining is disabled.
* Reconnection during host migration.
* Reconnection after match restart.
* Reconnection after returning to the lobby.
* Reconnection after session termination.
* Reconnection attempts by excluded players.

Verify that reserved capacity cannot be claimed by an unrelated authenticated identity.
Verify that expired reservations are cleaned up.
Verify that reconnecting players do not create duplicate characters.
Preserve the accepted default three-minute reservation duration.
Preserve developer configurability.

TASK 12 — Host migration investigation
Investigate both graceful and unexpected host migration.
Test appropriate scenarios involving:

* Voluntary host transfer.
* Recipient acceptance.
* Recipient decline.
* Recipient disconnection.
* Intentional host departure.
* Unexpected host process termination.
* Temporary host connection loss.
* Repeated host transfers.
* Multiple consecutive migrations.
* Host loss during synchronization.
* Host loss during player reconnection.
* Host loss during object interaction.
* Host loss during administrative operations.
* Host loss during an active vote.
* Failure to establish replacement authority.

Verify:

* Exactly one authoritative host.
* Correct administrative permissions.
* Correct gameplay authority.
* Correct world state restoration.
* Correct object ownership.
* Preservation of session exclusions.
* Preservation of reserved slots.
* Correct recovery interface behavior.
* Gameplay freeze during recovery.
* Automatic gameplay resumption.
* Correct voice recovery.

The owner accepts approximately 20 seconds of host migration recovery time for the current template.
Do not pursue unnecessary micro-optimizations to migration duration.
Preserve documented limitations concerning potential snapshot rollback after unexpected host loss.

TASK 13 — Host candidate selection review
The preferred final host selection behavior is:
Select an eligible replacement host with the lowest average measured latency to the remaining players, considering connection reliability where meaningful.
The current accepted implementation selects by deterministic join order because clients do not currently have sufficient peer-to-peer connection measurements.
Investigate whether accurate peer-to-peer connection quality assessment can be supported within the existing EOS architecture without substantial architectural changes.
If a reliable, proportionate and low-risk implementation is feasible, complete this previously established requirement.
Otherwise:

* Preserve deterministic join-order selection.
* Document the technical limitation.
* Explain what future work would be required.
* Retain join order as the fallback.

Do not fabricate latency measurements.
Do not use latency to the previous host as though it represented latency between every remaining player.
Do not introduce a significant network architecture rewrite solely to optimize host selection.
Preserving reliable host migration is more important than optimizing candidate selection.

TASK 14 — Character controller and camera investigation
Review and test:

* Walking.
* Sprinting.
* Jumping.
* Crouching.
* Stamina consumption.
* Hold and Toggle modes.
* Collision handling.
* Out-of-bounds recovery.
* First-person camera.
* Third-person camera.
* FOV adjustment.
* Camera height.
* Camera angle.
* Camera distance.
* Camera collision.
* Camera switching.
* Crosshair alignment.
* Interaction targeting.
* Flashlight positioning.

Investigate extreme supported configuration values and repeated transitions.
Look for stuck inputs, invalid camera states, collision failures and incorrect interaction targeting.
Preserve the existing accepted character controller behavior.
Do not introduce new movement mechanics.

TASK 15 — Physics and object ownership investigation
Investigate existing networked physics and interaction behavior.
Use the existing beach ball demonstration.
Test:

* Simultaneous pickup attempts.
* Pickup while another player owns the object.
* Repeated grabbing and dropping.
* Repeated throwing.
* Object collisions.
* Ownership transfer.
* Player disconnection while holding an object.
* Host disconnection while holding an object.
* Host migration while an object is moving.
* Late joining while an object is held.
* Match restart while an object is held.

Look for:

* Duplicate objects.
* Permanently locked objects.
* Invalid ownership.
* Conflicting physics authority.
* Lost objects.
* Invalid references.

The owner accepts the current held-object restoration behavior for the template.
Future games may define different rules for physical world objects, inventory and equipped items.
Do not introduce inventory or equipment functionality.

TASK 16 — World interactions and acoustic investigation
Review existing:

* Doors.
* Light switches.
* Lighting.
* Flashlights.
* Footsteps.
* Environmental sounds.
* Ball impact sounds.
* Acoustic test areas.
* Sound propagation.
* Closed-door muffling.
* Corner propagation.
* Distance attenuation.

Investigate synchronization and lifecycle issues.
Verify that accepted acoustic behavior remains correct after match restart, reconnection and host migration.
Do not redesign the demonstration environment.
Do not introduce additional artistic assets or sound effects.

TASK 17 — Voice communication investigation
Systematically investigate the existing voice architecture.
Test appropriate scenarios involving:

* Voice activation.
* Push-to-talk.
* Microphone Off.
* Input device switching.
* Output device switching.
* Default device selection.
* Microphone calibration.
* Input gain.
* Activation threshold.
* Individual voice volume.
* Local mute.
* Global administrative mute.
* Lobby voice.
* Gameplay proximity voice.
* Simultaneous simulated speakers.
* Voice channel transitions.
* Reconnection.
* Host migration.
* Repeated match restarts.
* Return to lobby.
* Session termination.

Look for:

* Stuck transmission.
* Duplicate playback.
* Obsolete voice streams.
* Incorrect participant identity mapping.
* Incorrect routing.
* Invalid microphone lifecycle transitions.
* Audio resource leaks.
* Voice activity continuing after session termination.

Preserve the previously validated microphone lifecycle corrections.
Do not rewrite the existing EOS voice architecture unnecessarily.

TASK 18 — Remote communication and recording investigation
Review and test the existing:

* Intercom demonstration.
* North and South radio demonstration.
* Local microphone recorder.
* Remote voice routing.

Investigate:

* Repeated transmission.
* Simultaneous transmission.
* Interrupted transmission.
* Disconnection during transmission.
* Host migration during transmission.
* Administrative mute enforcement.
* Invalid or obsolete playback sources.
* Recorder lifecycle.
* Recording duration limits.
* Clearing recordings.
* Loop playback.
* Session termination during recording.

Preserve the accepted administrative global mute behavior.
A globally muted player must not bypass restrictions through intercoms, radios or local recording.
Preserve the prohibition against uploading or permanently retaining microphone recordings.
Do not implement additional radio equipment or gameplay mechanics.

TASK 19 — Administration and vote-kick investigation
Investigate:

* Host-only administrative actions.
* Immediate kick.
* Kicked-player session exclusion.
* Host global mute.
* Host global unmute.
* Match restart.
* Return Everyone to Lobby.
* End Session.
* Administrative authority following host migration.
* Vote-kick initiation.
* Vote-kick participation.
* Vote threshold calculations.
* Tie behavior.
* Vote expiration.
* Vote cooldown.
* Player disconnection during voting.
* Host migration during voting.
* Duplicate vote attempts.

Preserve the established vote-kick rules.
Do not change the 50% approval threshold.
Preserve the requirement that the current host cannot be vote-kicked.
Use simulated participants for automated tests requiring three or more players.
Human group validation remains separate.

TASK 20 — Settings and configuration investigation
Review all nine settings categories:

* Gameplay.
* Camera.
* Video.
* Graphics.
* Audio.
* Voice.
* Controls.
* Keybinds.
* Controller.

Verify that every exposed setting performs its intended function.
Investigate:

* Invalid saved values.
* Missing configuration values.
* Corrupted configuration files.
* Unsupported settings.
* Configuration migration.
* Automatic saving.
* Explicit saving.
* Save failure handling.
* Reset Defaults.
* Reset All Settings.
* Persistence after restart.
* Persistence during multiplayer recovery.
* Category visibility.
* Default value registration.
* Independent local player preferences.

Verify that settings cannot unintentionally modify authoritative multiplayer state.
Preserve the clean unified settings interface.
Do not add new settings.
Keep unsupported or inactive settings hidden.

TASK 21 — Display and graphics investigation
Investigate existing supported video and graphics options.
Verify where technically feasible:

* Windowed mode.
* Borderless mode.
* Fullscreen mode.
* Resolution changes.
* Display confirmation.
* Automatic display rollback.
* Invalid saved resolutions.
* Unavailable monitor fallback.
* V-Sync.
* FPS limiting.
* Render scale.
* Supported graphics quality presets.
* Supported anti-aliasing.
* Supported shadow settings.
* Supported ambient occlusion.
* Supported bloom.

Use safe application-level testing.
Do not modify system-wide Windows settings unnecessarily.
Do not claim multiple monitor hardware validation if unavailable.
Preserve the existing renderer.
Do not enable previously excluded graphical effects.

TASK 22 — Input and controller investigation
Review and test:

* Keyboard input.
* Mouse input.
* Primary and secondary bindings.
* Keybind capture.
* Conflict detection.
* Contextual action sharing.
* Controller bindings.
* Analog movement.
* Analog camera movement.
* Stick deadzones.
* Controller sensitivity.
* Universal axis inversion.
* Controller connection and disconnection.
* Multiple detected controllers.
* Input device switching.
* Contextual prompt switching.
* Menu navigation.
* Input cancellation.
* Input gating.
* Focus loss.
* Stuck input prevention.

Use simulated input where physical hardware is unavailable.
Preserve the existing default Xbox-style reference layout.
Preserve the accepted requirement that text chat requires a keyboard for typing.
Do not add a virtual keyboard.
Do not claim additional physical controller validation without testing actual hardware.

TASK 23 — UI usability and consistency investigation
Review existing interfaces for functional usability defects.
Include:

* Main menu.
* Host Game.
* Join Game.
* Lobby.
* Settings.
* Pause menu.
* Player Stats & Management.
* Recovery interface.
* Confirmation dialogs.
* Voice certificate setup.
* Contextual interaction prompts.
* F3 diagnostics.

Look for:

* Unreachable controls.
* Overlapping elements.
* Incorrect focus behavior.
* Broken navigation.
* Unreadable text.
* Inconsistent state presentation.
* Incorrect button actions.
* Stuck dialogs.
* Invalid scroll behavior.
* Resolution-dependent clipping.
* Incorrect controller navigation.

The owner approves the existing neutral and clean appearance.
Do not redesign the interfaces.
Correct genuine usability defects only.

TASK 24 — Resource lifecycle and shutdown investigation
Investigate previously documented resource cleanup observations.
Review:

* Scene creation and destruction.
* Player object lifecycle.
* Multiplayer peer lifecycle.
* EOS callbacks.
* Lobby membership.
* Voice channels.
* Audio playback streams.
* Recording resources.
* Networked physics objects.
* Timers.
* Reconnection reservations.
* Migration state.
* UI connections.
* Signal subscriptions.
* Application shutdown.

Look for memory leaks, orphaned objects, invalid references and incomplete cleanup.
Distinguish test-harness resource leaks from actual application resource leaks.
Do not claim an intermittent issue is fixed merely because it did not reproduce once.
Document remaining uncertainties accurately.

PHASE C — STRESS AND ENDURANCE TESTING

TASK 25 — Repeated operation testing
Test whether existing systems continue functioning after repeated use.
Suggested targets:

* 20 lobby creation and termination cycles.
* 20 match restart cycles.
* 20 player joining and leaving cycles.
* 10 voluntary host transfers.
* 10 simulated unexpected host migrations.
* 20 voice mode or microphone configuration changes.
* 50 representative settings operations.

These are proposed practical targets, not rigid quotas.
Adjust them according to execution time, available resources and technical feasibility.
Use representative operations rather than repeating expensive tests unnecessarily.
Monitor relevant errors, memory consumption and resource lifecycle behavior.
Document actual completed iterations.

TASK 26 — Multi-instance endurance testing
Conduct an extended automated multi-instance session where technically feasible.
Suggested duration: approximately 30 minutes.
Exercise representative existing functionality during the session.
Include:

* Movement.
* Object interaction.
* State synchronization.
* Lobby transitions.
* Session recovery.
* Administrative operations.
* Voice lifecycle operations where supported.

Observe whether performance or stability degrades over time.
Monitor:

* Process memory.
* Relevant object counts.
* Runtime warnings.
* CPU usage.
* Network activity.
* Unexpected disconnections.
* State consistency.

Use shorter or longer test durations when justified.
Do not wait indefinitely for a test that has stopped progressing.

TASK 27 — Maximum-capacity simulated multiplayer
Where practical, test up to eight simulated participants using the existing local test infrastructure.
Investigate:

* Session capacity.
* Multiple simultaneous joins.
* World state synchronization.
* Simultaneous interactions.
* Host candidate selection.
* Multiple reserved slots.
* Host migration.
* Vote kicking.
* Administrative state.
* Resource consumption.

Clearly distinguish:

* Local ENet tests.
* Simulated participants.
* Real EOS tests.
* Actual human multiplayer tests.

Do not claim that a local eight-instance test establishes eight-player production EOS performance.
The owner will perform real group validation separately.

TASK 28 — Controlled adverse network conditions
Use existing supported development fault-injection facilities where practical.
Investigate representative conditions involving:

* Temporary disconnection.
* Delayed messages.
* Packet loss.
* Interrupted synchronization.
* Host loss.
* Failed recovery operations.

Use controlled local test conditions.
Do not modify the owner's router, ISP, Wi-Fi settings or Windows Firewall.
Do not interfere with unrelated network traffic.
Do not perform excessive investigation of ordinary internet instability.
Correct reproducible software defects.
Document observations that cannot be attributed to a confirmed implementation problem.

PHASE D — SECURITY AND INTEGRITY REVIEW

TASK 29 — Multiplayer authority and authorization review
Review multiplayer authority boundaries.
Verify that ordinary clients cannot perform unauthorized host-only actions.
Investigate:

* Unauthorized kick requests.
* Unauthorized global mute requests.
* Unauthorized restart requests.
* Unauthorized session termination.
* Unauthorized host transfer.
* Invalid ownership claims.
* Invalid state updates.
* Obsolete host messages.
* Duplicate authority claims.
* Invalid reservation claims.

Use controlled tests against the owner's MFT project and authorized test environment only.
Do not test unrelated services or other users' systems.
Preserve the existing peer-hosted architecture.
Document trust assumptions and limitations of peer-hosted games.

TASK 30 — Network input validation review
Review handling of untrusted network input.
Investigate appropriate validation of:

* Player identities.
* Message types.
* Message sizes.
* String lengths.
* Numeric ranges.
* Object identifiers.
* Player identifiers.
* Snapshot versions.
* Snapshot contents.
* Ownership claims.
* Administrative commands.
* Session admission requests.

Look for malformed input causing crashes, invalid state or unauthorized behavior.
Review reasonable rate and resource limits.
Correct meaningful confirmed security and stability defects.
Avoid creating an unnecessarily complex security framework.

TASK 31 — Credentials and sensitive information review
Review project configuration, exported files and diagnostic output for sensitive information exposure.
Investigate:

* EOS project configuration.
* Privileged credentials.
* Authentication tokens.
* Local secrets.
* Configuration files.
* Build scripts.
* Exported artifacts.
* Diagnostic logs.
* Lobby codes.
* Local recordings.

Distinguish ordinary distributed client configuration from privileged secrets that must remain private.
Do not rotate credentials without owner authorization.
Do not expose credentials in reports.
Do not rewrite Git history.
If a potentially exposed privileged credential is discovered, document the issue without reproducing the secret and notify the owner.
Preserve the existing private repository.

TASK 32 — Certificate security review
Review the existing validated voice certificate repair mechanism.
Verify that:

* Certificate validation remains enabled.
* Secure connection failures are handled appropriately.
* Explicit player consent is preserved.
* Windows retrieves trusted certificates through the approved existing mechanism.
* The game does not silently weaken security settings.
* Technical diagnostics do not unnecessarily expose sensitive information.
* Failure and cancellation states remain usable.

Do not disable TLS validation.
Do not install certificates manually for testing.
Do not modify Windows trusted certificate stores merely to reproduce an error.
Preserve the previously human-validated repair behavior.

TASK 33 — Dependency review
Review existing project dependencies and third-party integrations.
Identify:

* Unused dependencies.
* Unsupported dependencies.
* Relevant known security advisories.
* Unnecessary runtime requirements.
* License or redistribution considerations.
* Obsolete temporary development dependencies.

Do not upgrade dependencies solely because newer versions exist.
Avoid changing the EOS SDK, EOS plugin, Godot version or renderer without a demonstrated reason.
If an important upgrade appears necessary, document its justification, compatibility implications and regression risk.
Do not introduce high-risk changes unnecessarily during final template preparation.

PHASE E — BUG CORRECTION AND STABILIZATION

TASK 34 — Classify all technical findings
Review the complete bug register.
Apply the following priorities:
Critical
Defects involving serious security failures, unrecoverable session corruption, significant data loss or application instability.
Must be corrected before technical acceptance.
High
Defects that prevent important accepted functionality from working reliably.
Must be corrected before technical acceptance.
Medium
Confirmed functional defects that materially affect normal use.
Correct where appropriate and proportionate.
Low
Minor defects with limited impact.
Correct when the solution is practical and low-risk.
Cosmetic
Leave unchanged unless the issue materially affects readability or usability.
Unconfirmed observations
Investigate proportionately.
Do not perform speculative rewrites.
Document unresolved observations.
Accepted limitations
Preserve and document.
Do not reopen merely because an alternative implementation might be possible.

TASK 35 — Correct confirmed defects
Correct confirmed defects in logically related groups.
For every correction:

* Identify the affected system.
* Establish the expected behavior.
* Document the reproduction where practical.
* Correct the underlying cause.
* Perform a focused verification.
* Add or extend regression coverage where appropriate.
* Update the bug register.
* Commit the correction.

Do not hide defects by simply disabling warnings or weakening test assertions.
Do not remove existing functionality to make a failing test pass unless explicitly authorized.
Follow the established three-attempt rule.
Report significant unresolved blockers.

TASK 36 — Establish the debugged baseline
After correcting confirmed defects, perform an integration checkpoint.
Run the existing automated suite and newly added regression tests.
Confirm that no significant regression was introduced during bug correction.
Record:

* Exact tested commit.
* Actual test results.
* Resolved defects.
* Remaining limitations.
* Remaining uncertainties.
* Relevant performance measurements.

This checkpoint represents the debugged baseline before controlled refactoring.
Keep this checkpoint identifiable in Git history.
Do not mix all bug corrections and structural refactoring into one large commit.

PHASE F — PERFORMANCE REVIEW AND OPTIMIZATION

TASK 37 — Identify measurable inefficiencies
Review performance using practical profiling and measurement.
Investigate:

* Unnecessary per-frame processing.
* Repeated calculations.
* Excessive physics updates.
* Excessive network messages.
* Redundant state synchronization.
* Unnecessary memory allocations.
* Unnecessary audio processing.
* Duplicate UI updates.
* Repeated configuration writes.
* Unnecessary resource loading.
* Excessive diagnostic output.
* Resources remaining loaded after session termination.

Identify actual meaningful inefficiencies.
Do not perform speculative optimization.
Do not optimize code merely because an alternative appears theoretically faster.

TASK 38 — Apply proportionate optimization
Correct measurable inefficiencies where the benefit justifies the implementation risk.
Preserve:

* Gameplay behavior.
* Physics behavior.
* Network synchronization.
* Voice quality.
* Acoustic behavior.
* Recovery reliability.
* UI responsiveness.
* Code readability.

Use comparable before-and-after measurements where practical.
Document:

* Original measurement.
* Optimization performed.
* Resulting measurement.
* Relevant test conditions.
* Any trade-offs.

Do not falsely claim performance improvements without evidence.
Do not sacrifice maintainability for negligible gains.

PHASE G — CONTROLLED REFACTORING AND CLEANUP

TASK 39 — Establish refactoring boundaries
Before structural changes, identify appropriate refactoring opportunities.
Prioritize changes that clearly improve:

* Readability.
* Maintainability.
* Reusability.
* Configuration.
* Separation of responsibilities.
* Removal of obsolete code.
* Project organization.

Preserve the debugged baseline.
Do not rewrite complete systems solely to impose a different architectural preference.
Pay particular attention to protecting the validated networking, voice and migration implementations.
Document the planned refactoring groups.

TASK 40 — Code cleanup
Review project-owned code for:

* Unused functions.
* Unused variables.
* Unreachable code.
* Obsolete temporary implementations.
* Unnecessary duplicate logic.
* Redundant scripts.
* Outdated comments.
* Inconsistent naming.
* Obsolete compatibility workarounds.

Before removing code, verify whether it is used through:

* Scene references.
* Signals.
* Dynamic loading.
* Resource paths.
* Reflection or dynamic method calls.
* Autoloads.
* Export scripts.
* Test infrastructure.

Do not delete functional extension points merely because the current demonstration does not use them.
Preserve intentional future-game infrastructure.
Perform targeted tests after each logically related cleanup group.

TASK 41 — Responsibility separation
Improve separation between reusable infrastructure and game-specific demonstration behavior.
Where appropriate, separate responsibilities involving:

* Application lifecycle.
* Session management.
* Multiplayer transport.
* World synchronization.
* Character controller.
* Interaction infrastructure.
* Voice communication.
* Audio propagation.
* Administration.
* Settings.
* Input handling.
* UI.
* Developer configuration.
* Demonstration objects.

Do not over-engineer the project.
Avoid creating unnecessary abstraction layers.
Preserve existing functional interfaces wherever practical.
Do not perform a large architectural rewrite.

TASK 42 — Project and folder organization
Review the existing Godot project organization.
The objective is a clean and understandable folder structure that future developers and AI coding agents can navigate easily.
Clearly identify locations for:

* Reusable application infrastructure.
* Multiplayer systems.
* Player systems.
* Communication systems.
* UI components.
* Configuration resources.
* Reusable assets.
* Game maps.
* Demonstration content.
* Automated tests.
* Development utilities.
* Documentation.
* Export utilities.

A possible organization is:

* core/
* multiplayer/
* player/
* communication/
* ui/
* config/
* assets/
* maps/
* demo/
* tests/
* docs/

This is a suggested organizational concept, not a mandatory folder naming scheme.
If the existing organization already satisfies these requirements, preserve it.
Avoid unnecessary file movement solely to match these example names.
When moving Godot resources, preserve resource references, UIDs, scene dependencies, import behavior and export behavior.
Verify that no scene or resource references are broken.

TASK 43 — Asset library organization
Organize existing assets so future game developers can easily identify, replace and remove them.
Clearly distinguish:
Reusable template assets
Assets required by reusable infrastructure, such as:

* Player controller resources.
* Shared UI resources.
* Default fonts.
* Essential application icons.
* Reusable audio resources.
* Other infrastructure dependencies.

Demonstration-specific assets
Assets used only by the existing test environment, including applicable:

* Test map geometry.
* Beach ball demonstration assets.
* Demonstration signs.
* Test station assets.
* Demonstration-only models.
* Demonstration-only materials.
* Demonstration-only sounds.
* Other test environment resources.

Make the distinction clear through folder organization, documentation or an appropriate combination.
Do not duplicate assets unnecessarily.
Verify asset dependencies before moving or removing resources.
Preserve applicable license information and attribution.

TASK 44 — Removable demonstration environment
The owner requires that the current test map can be removed when creating a new game from MFT.
Preserve the demonstration map in the original MFT repository.
However, organize the project so future developers can replace or remove the demonstration map and its exclusively associated assets without breaking the reusable template infrastructure.
The demonstration environment must not be an unavoidable dependency of:

* EOS authentication.
* Main menu.
* Lobby system.
* Multiplayer transport.
* Session management.
* Character controller.
* Settings.
* Input handling.
* Voice communication.
* Acoustic infrastructure.
* Host migration.
* Reconnection.
* World state synchronization.
* Administrative systems.

Separate reusable systems from demonstration-specific scene references.
Provide a clear configurable mechanism for selecting the active game environment.
Document required map integration points.
Examples may include:

* Spawn points.
* Networked object registration.
* Acoustic registration.
* World state registration.
* Session lifecycle hooks.

Do not delete the original test map.
Do not remove the existing demonstration functionality from MFT.
Preserve the ability to run automated and human validation using the existing test environment.

TASK 45 — Diagnostics cleanup
Review existing diagnostic output.
Preserve useful diagnostics, including:

* F3.
* FPS.
* Ping.
* Packet loss.
* Network state.
* Recovery state.
* Voice state.
* Relevant errors.
* Certificate diagnostics.

Remove or reduce:

* Obsolete temporary print statements.
* Excessive repetitive logging.
* Unnecessary per-frame logging.
* Redundant messages.
* Obsolete development diagnostics.

Keep ordinary player-facing messages concise.
Preserve streamer-safe lobby code handling.
Avoid recording unnecessary sensitive information.
Do not remove useful diagnostics merely to produce cleaner-looking logs.

TASK 46 — Developer testing infrastructure cleanup
Review automated tests and developer-only utilities.
Preserve useful:

* Automated regression tests.
* Multi-instance tests.
* Input simulation tests.
* Voice tests.
* Recovery tests.
* F7, F8 and F9 developer testing capabilities.
* Fault-injection utilities.
* Build verification scripts.
* Export verification scripts.

Remove obsolete temporary test artifacts only after confirming they are unnecessary.
Clearly separate developer tools from normal player-facing functionality.
Ensure developer fault-injection controls cannot be accidentally activated in ordinary gameplay without the intended development configuration.
Document how to use the existing tools.
Future games created from MFT should retain access to useful technical testing infrastructure.

PHASE H — TEMPLATE IDENTITY AND VERSIONING

TASK 47 — Centralized game identity
The owner requires that changing the game name should be one simple developer operation.
Create or verify a centralized authoritative game identity configuration.
Changing the configured game name must propagate consistently throughout application-owned identity presentation.
Where applicable, include:

* Main menu title.
* Window title.
* Loading interfaces.
* Settings interfaces.
* Diagnostic headers.
* Application metadata.
* Export metadata.
* Executable naming.
* Windows ZIP naming.
* Relevant application-owned user-facing messages.

Avoid duplicated hard-coded MFT identity strings in reusable application code.
Use the appropriate Godot project configuration or centralized developer configuration as the source of truth.
Where Godot project metadata or export presets require synchronization, provide a documented reliable mechanism to synchronize them.
Do not require developers to manually search through numerous files to rename a game.
Preserve legitimate historical MFT references in documentation, development history and template provenance.
Do not perform indiscriminate global text replacement.

TASK 48 — Separate identity from internal identifiers
Distinguish the following values:

* Public game name.
* Game version.
* Template origin version.
* Internal application identifier.
* Save-data location or namespace.
* Network protocol version.
* EOS product configuration.
* EOS sandbox configuration.
* EOS deployment configuration.
* Relevant client configuration.

Changing the public display name must not accidentally:

* Delete saved settings.
* Change authenticated player identity.
* Modify EOS credentials.
* Break network compatibility.
* Change protocol semantics.
* Disconnect unrelated sessions.

When creating a separate new game, developers must be able to configure its own internal identity, local data namespace and EOS project.
Document these distinctions clearly.

TASK 49 — Semantic versioning preparation
Prepare the project for consistent semantic versioning.
The future official template version will be:
MFT 1.0.0
Use the following versioning conventions:

* Major version: significant incompatible template changes.
* Minor version: backward-compatible template functionality.
* Patch version: fixes and compatible corrections.

Keep the current Batch 06 validation build at v0.0.6.
Do not officially assign or publish the stable MFT 1.0.0 release yet.
The owner will authorize the final version after technical and human acceptance.
Ensure games created from MFT can maintain independent version numbers.
For example:

* Template origin: MFT 1.0.0.
* New game name: Example Game.
* New game version: 0.0.1.
* Network protocol: independently managed.
* EOS project: independent configuration.

Preserve template provenance without forcing future games to display the MFT version to ordinary players.
Do not automatically update existing games when MFT receives future changes.
Future games are independent projects.

TASK 50 — Centralized developer configuration review
Verify that commonly changed developer values are centralized and documented.
Include:

* Game identity.
* Game version.
* Application icon.
* Game logo.
* Menu background.
* UI theme.
* Fonts.
* Default settings.
* Default keybinds.
* Default controller bindings.
* Maximum player capacity.
* Default lobby visibility.
* Default late joining.
* Reconnection reservation duration.
* Active map selection.
* Relevant session recovery configuration.
* EOS project configuration.
* Settings category visibility.

Correct unnecessary configuration duplication where practical.
Preserve the validated maximum capacity of eight players.
Do not claim higher supported capacity without validation.
Keep developer configuration separate from ordinary player preferences.

TASK 51 — EOS project portability
Verify that future games can use their own EOS project configuration.
Review the existing process for replacing:

* Product configuration.
* Sandbox configuration.
* Deployment configuration.
* Relevant client configuration.
* Other required project-specific values.

Ensure the existing MFT EOS configuration remains unchanged and functional.
Do not create a new EOS project.
Do not change or rotate existing credentials.
Do not modify the owner's Epic account.
Do not expose privileged credentials.
Document the complete developer process for configuring a separate game's EOS project.
Distinguish configuration changes that can be verified locally from those requiring a separately configured live EOS product.

PHASE I — TEMPLATE REUSABILITY VALIDATION

TASK 52 — Create an isolated temporary template copy
Create an isolated temporary copy of the relevant project files to verify template reusability.
Do not modify the original MFT repository for this test.
Do not create a permanent new game repository.
Do not introduce another production game.
Do not modify the owner's existing EOS configuration.
Ensure the temporary copy is clearly identifiable as a disposable validation environment.
Use an isolated local application-data namespace where practical to avoid interfering with MFT settings.

TASK 53 — Verify game identity replacement
In the temporary copy:

* Change the game name through the centralized configuration.
* Change the game version.
* Apply a basic alternative UI identity using existing supported configuration.
* Verify window title.
* Verify menu title.
* Verify diagnostics.
* Verify application-owned identity presentation.
* Verify export naming and metadata where supported.

Confirm that developers do not need to manually edit numerous unrelated scripts to rename the application.
Record any remaining manual steps.
Correct unnecessary identity duplication in the original template where appropriate.

TASK 54 — Verify demonstration map replacement and removal
In the isolated temporary copy:

* Create a minimal empty test environment.
* Include only the essential required environment integration points.
* Configure it as the active game environment.
* Remove the original demonstration map from the temporary copy.
* Remove exclusively demonstration-specific assets where safely identifiable.

Verify that the remaining project still supports applicable:

* Application startup.
* Main menu.
* Settings.
* Input handling.
* Player controller.
* Local test session initialization.
* Basic multiplayer infrastructure.
* Required scene loading.
* Windows export.

The objective is to demonstrate that the original test map is not a hard dependency of the reusable template.
Do not recreate the original demonstration map in the replacement environment.
Do not add new gameplay features.
Correct unintended demonstration dependencies in the original template where necessary.
Preserve the original MFT demonstration environment.

TASK 55 — Verify extension mechanisms
Verify representative developer customization mechanisms in the isolated temporary project or controlled tests.
Include where practical:

* Adding a simple registered setting.
* Adding a simple input action.
* Registering a networked object.
* Registering additional synchronized state.
* Changing default player settings.
* Changing session configuration.
* Hiding an unused settings category.
* Changing the shared UI theme.

Use minimal temporary validation examples.
Do not introduce those temporary example features into the production MFT project.
The objective is to prove that existing extension points are usable.

TASK 56 — Verify temporary project export
Export the isolated temporary project where technically feasible.
Verify:

* Correct game name.
* Correct configured version.
* Appropriate executable naming.
* Correct runtime dependencies.
* Successful application startup.
* Functional menus.
* Functional settings.
* Valid environment loading.

Where a safe local test configuration exists, verify basic multiplayer functionality.
Do not connect a separately named game to the production MFT EOS deployment merely to claim independent EOS portability.
Actual testing against a separate live EOS product requires appropriate independent configuration and credentials.
Document this limitation if unavailable.
After recording the result, clean up only the temporary validation files created for this task.
Do not delete or modify unrelated user files.

PHASE J — FINAL DEVELOPER DOCUMENTATION

TASK 57 — Developer quick-start guide
Create or consolidate a concise developer guide explaining how to start a new game from MFT.
The guide should explain:

1. Copy or clone the accepted template into a separate project.
2. Configure the new game identity.
3. Configure the new game version.
4. Configure a unique internal application identity and data namespace.
5. Configure the new game's EOS project.
6. Customize the UI theme, logo and menu background.
7. Replace or remove the demonstration map.
8. Identify and remove exclusively demonstration-specific assets.
9. Configure the new game environment.
10. Preserve the required reusable infrastructure.
11. Register new gameplay systems.
12. Export and test the new game.

Keep the process practical.
Avoid unnecessary developer complexity.

TASK 58 — Project structure and asset documentation
Document the final project organization.
Explain:

* Where reusable infrastructure resides.
* Where shared assets reside.
* Where map content resides.
* Where demonstration assets reside.
* Which demonstration content can be removed.
* Which resources must be preserved.
* Where developer configuration resides.
* Where testing tools reside.
* Where relevant export utilities reside.

Provide clear instructions for replacing the test map.
Document important dependency relationships.
Future AI agents should be able to locate relevant systems without repeatedly reading the entire repository.

TASK 59 — System extension documentation
Consolidate documentation explaining how future game developers can extend:

* Multiplayer session configuration.
* Character controller.
* Networked object registration.
* World state synchronization.
* Late joining.
* Reconnection.
* Host migration.
* Gameplay settings.
* Audio categories.
* Voice communication.
* Acoustic environments.
* Keyboard and mouse actions.
* Controller actions.
* UI themes.
* Administrative functionality.

Provide concise examples where helpful.
Do not implement game-specific systems.
Preserve relevant architectural decisions and security constraints.

TASK 60 — Documentation cleanup and consistency
Review existing project documentation for:

* Outdated instructions.
* Incorrect references.
* Obsolete paths.
* Duplicate explanations.
* Incorrect configuration examples.
* Contradictory requirements.
* Previously resolved issues still described as active.
* Unverified claims.

Preserve historical development and test records.
Do not rewrite historical results to make them appear more successful.
Keep CLAUDE.md as the authoritative permanent development instruction document.
Retain the existing seven-batch roadmap.
Separate permanent template documentation from historical batch-specific development records.
Keep the documentation concise and suitable for future AI-assisted game development.

PHASE K — FINAL AUTOMATED REGRESSION AND TECHNICAL ACCEPTANCE

TASK 61 — Refactoring verification checkpoint
After completing controlled refactoring, compare the project against the debugged baseline.
Verify that structural changes did not alter accepted functionality.
Check:

* Scene references.
* Resource loading.
* Autoload initialization.
* Input mappings.
* Configuration loading.
* UI behavior.
* Multiplayer behavior.
* Voice communication.
* Recovery.
* Object ownership.
* Export behavior.

Correct regressions introduced by refactoring.
Do not accept a regression merely because the new structure is cleaner.
Preserve functionality over preferred code organization.

TASK 62 — Comprehensive final automated regression
Perform one comprehensive final automated regression pass after all corrections and refactoring are complete.
Cover the established functionality from Batches 01–05 and all newly added Batch 06 technical tests.
Include:

* Authentication.
* Public and private lobbies.
* Lobby browser.
* Lobby admission.
* Player identity.
* Movement.
* Physics.
* Interactions.
* Doors and lighting.
* Cameras.
* Settings.
* Keyboard and mouse input.
* Controller input.
* Text chat.
* Voice communication.
* Proximity audio.
* Intercoms.
* Radios.
* Recording.
* Administrative controls.
* Vote-kick logic.
* Session exclusion.
* Late joining.
* World state synchronization.
* Reconnection.
* Reservation expiration.
* Host transfer.
* Host migration.
* Recovery gameplay freeze.
* Session termination.
* Application shutdown.
* Certificate validation.
* Certificate repair flow.
* Developer configuration.
* Template customization.

Run real EOS tests where technically feasible.
Distinguish actual EOS tests, local transport tests, simulated inputs and human validation.
Report actual test results.
Do not weaken tests merely to obtain passing results.

TASK 63 — Final performance comparison
Compare final measurable performance against the original baseline.
Use comparable test conditions where practical.
Report relevant changes involving:

* Frame rate.
* Frame-time consistency.
* CPU usage.
* GPU usage.
* Memory consumption.
* Network traffic.
* Voice processing.
* Scene loading.
* Recovery duration.
* Resource cleanup.
* Export package size.

Identify any significant regression.
Correct reproducible regressions introduced during Batch 06.
Document measurements that cannot be compared reliably.
Do not claim universal performance guarantees.

TASK 64 — Final security and stability review
Review the completed bug register and security findings.
Verify:

* No unresolved known critical defects.
* No unresolved known high-severity defects that prevent technical acceptance.
* No known unauthorized host command bypass.
* No known session exclusion bypass.
* No confirmed significant resource leaks left unaddressed.
* No newly introduced significant performance regressions.
* Secure certificate verification remains enabled.
* Sensitive information is handled appropriately.
* Exported dependencies are appropriate.
* Accepted limitations are documented.

If a significant unresolved blocker remains, report it clearly.
Do not falsely declare complete technical acceptance.
Do not claim the application is guaranteed bug-free or secure against every possible attack.

TASK 65 — Preserve outstanding human validation
Maintain docs/batch06/PLAYTEST.md or the appropriate existing human validation record.
Preserve outstanding checks from previous batches.
The owner will independently conduct group testing.
Do not create an unnecessarily extensive new human testing workload.
Provide a concise final targeted checklist focusing on:

* Systems affected by confirmed bug corrections.
* Systems affected by meaningful refactoring.
* Remaining essential unperformed human checks.
* Real multiplayer behavior that cannot be established through automated testing.

Keep previously completed human tests marked accurately.
Do not mark unperformed checks as passed.
Technical completion and human acceptance remain distinct.

PHASE L — DISTRIBUTION AND TECHNICAL REPORT

TASK 66 — Windows export verification
Follow the established Windows distribution workflow.
Export the final Batch 06 validation build.
Verify:

* Successful export.
* Correct application identity.
* Correct version.
* Correct executable naming.
* Required runtime dependencies.
* Working EOS configuration.
* Working application startup.
* Functional menus.
* Appropriate developer tool restrictions.
* No unintended local development dependencies.
* No unnecessary standalone credential files.
* No local recordings.
* No temporary validation project files.

Preserve the validated Windows runtime dependency solution.
Preserve the existing renderer.

TASK 67 — Automatic GitHub validation prerelease
After completing technical work and verification:

1. Commit completed changes to MFT-06-PG.
2. Push MFT-06-PG to GitHub.
3. Export the tested Windows build.
4. Verify required dependencies.
5. Package the complete standalone Windows build into a ZIP.
6. Verify the ZIP contents.
7. Record the artifact SHA-256.
8. Create a GitHub prerelease targeting the exact tested commit.
9. Attach the Windows ZIP.
10. Provide the release page link.

Use consistent Batch 06 validation versioning, expected to be v0.0.6.
Update the network protocol version only when compatibility changes genuinely require it.
Preserve previous development branches and release tags.
Keep the repository private.
Do not commit generated build artifacts or privileged credentials.
Automatically publish the validation build without requiring another owner request.
Do not publish MFT 1.0.0.

TASK 68 — Final technical completion report
Provide a concise but complete technical report containing:
Baseline

* Starting commit.
* Original automated results.
* Original performance observations.

Bug discovery

* Total confirmed defects discovered.
* Defects categorized by severity.
* Resolved defects.
* Unresolved defects.
* Accepted limitations.
* Unconfirmed observations.

Testing

* Actual tests performed.
* Actual test results.
* Stress test iteration counts.
* Endurance test duration.
* Maximum simulated participant count.
* Real EOS testing performed.
* Remaining human validation.

Security

* Security review findings.
* Corrected security defects.
* Remaining security limitations.
* Dependency observations.

Performance

* Relevant before-and-after measurements.
* Confirmed optimizations.
* Remaining performance limitations.

Refactoring

* Code cleanup performed.
* Structural changes.
* Removed obsolete code or resources.
* Preserved functionality.
* Relevant regression results.

Template preparation

* Final project organization.
* Asset organization.
* Demonstration map removability.
* Centralized game identity.
* Versioning architecture.
* EOS configuration portability.
* Developer configuration.
* Isolated template copy validation.
* Developer documentation.

Distribution

* Windows ZIP.
* GitHub prerelease link.
* Exact tested commit.
* Artifact SHA-256.
* Branch status.
* Push status.

Decisions
Explicitly identify important decisions made without owner guidance.
Clearly distinguish:

* Confirmed functionality.
* Confirmed defects.
* Resolved defects.
* Accepted limitations.
* Technical uncertainties.
* Automated validation.
* Simulated validation.
* Real EOS validation.
* Human validation.

TASK 69 — Stop for owner acceptance
After completing the technical work, publishing the v0.0.6 validation build and providing the report:
STOP.
Do not create a pull request.
Do not merge into main.
Do not delete the development branch.
Do not delete previous development branches.
Do not delete release tags.
Do not create additional roadmap batches.
Do not assign the official stable MFT 1.0.0 version.
Do not publish the official MFT 1.0.0 release.
Do not initiate final project closure.
The owner will provide the separate human multiplayer testing results.
Any remaining corrections and final acceptance requirements will be determined after reviewing the technical report and human testing results.
Official MFT 1.0.0 release and final project closure require explicit separate authorization.

GLOBAL CONSTRAINTS

* Follow CLAUDE.md.
* Preserve the authoritative seven-batch roadmap.
* Batch 06 remains Final Validation & Template Preparation.
* Feature freeze is active.
* All development changes occur on MFT-06-PG.
* Never commit or push directly to main.
* Never force-push.
* Never discard unrelated user changes.
* Preserve all development branches and release tags.
* Preserve all previously accepted functionality.
* Document every confirmed discovered defect.
* Distinguish defects from uncertainties and accepted limitations.
* Correct genuine defects rather than manufacturing problems.
* No new gameplay features.
* No unnecessary interface redesign.
* No artistic polish.
* No game-specific branding.
* No unnecessary architectural rewrites.
* No complete networking rewrite.
* No unnecessary voice architecture rewrite.
* No unauthorized renderer changes.
* No speculative optimization.
* No unnecessary dependency upgrades.
* Preserve secure certificate verification.
* Preserve the validated certificate repair mechanism.
* Preserve recording privacy.
* Preserve streamer-safe lobby code handling.
* No unauthorized credential changes.
* No exposure of privileged credentials.
* No external security testing against unrelated systems.
* No router, ISP or Windows network configuration changes.
* No excessive investigation of ordinary internet instability.
* No repeated full regression testing after every small correction.
* Preserve useful developer testing tools.
* Preserve the original demonstration map.
* Make demonstration content removable in derived game projects.
* Centralize game identity.
* Preserve independent game versioning.
* Prepare for MFT 1.0.0 without officially releasing it.
* Keep future games independent from automatic MFT updates.
* Preserve automated and human validation distinctions.
* Automatically publish the v0.0.6 Windows validation prerelease.
* Wait for explicit owner acceptance and merge authorization.

The final objective is a stable, systematically debugged, security-reviewed, maintainable, clean, documented and independently reusable multiplayer game development template.
MFT should become a foundation from which future games can be created without rebuilding networking, communication, character controls, settings, input, multiplayer recovery or session infrastructure.
Do not make MFT bigger.
Make what already exists reliable, clean and reusable.
