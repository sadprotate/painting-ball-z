MFT — Batch 03: Communication & Administration
Developer: PG
Batch: 03
Branch: MFT-03-PG
PRIMARY OBJECTIVE
Transform the validated MFT physical multiplayer foundation into a reusable multiplayer FPS template with complete text communication, voice-over-IP communication, dynamic proximity voice, universal positional sound propagation, acoustic obstruction and multiplayer administration.
At the end of this batch, up to eight players must be able to communicate through text and microphone, hear voices and environmental sounds according to distance and physical obstructions, communicate through reusable remote audio sources, manage individual player audio preferences, initiate vote kicks and use appropriate host administration controls.
The template must also provide an audio recording station that allows the owner to perform meaningful solo microphone and acoustic testing.
MFT remains a reusable technical foundation, not a finished game.
Prioritize functionality, modularity, maintainability, performance, privacy, clear documentation and ease of future customization.
Do not implement game-specific communication mechanics, enemy AI, voice cloning, scoring, combat, inventory, health or death systems.
DEVELOPMENT WORKFLOW
Read CLAUDE.md in its entirety before beginning.
Follow all existing permanent Git, development, testing, documentation and distribution instructions.
Batch 00, Batch 01 and Batch 02 are completed, human-approved and merged.
The latest confirmed main commit is 2156942.
Batch 02 has successfully passed real multiplayer human testing between two separate Windows computers.
Preserve all validated networking, movement, character, physics, interaction, lighting and audio functionality.
Execute the implementation tasks sequentially without requesting approval between ordinary implementation tasks.
For each task:

1. Read relevant documentation and source files.
2. Implement the requested functionality.
3. Perform focused testing of the changed functionality and directly affected dependencies.
4. Correct relevant failures using the existing three-attempt rule.
5. Update relevant categorized documentation and batch status.
6. Commit the completed implementation.
7. Continue to the next task.

Closely related subtasks may be grouped.
Do not perform complete regression testing between every implementation task.
Minimize unnecessary screenshots, repeated file reading, redundant testing, verbose reporting and unrelated refactoring.
Perform one proportionate final integration and regression test at the end of the batch.
If an important technical limitation prevents a requirement from being implemented, document the limitation accurately. Do not substitute a nonfunctional demonstration or falsely claim success.
The owner will perform practical multiplayer testing using a desktop and lower-performance laptop.
TASK 01 — Project preparation and branch creation

* Verify the MFT working directory.
* Verify the existing Godot executable and version.
* Verify that the current branch is main.
* Verify that local main is clean and synchronized with origin/main.
* Confirm that Batch 02 and its final human acceptance documentation are merged.
* Confirm there are no outstanding Batch 02 pull requests or unfinished Git operations.
* Create MFT-03-PG from the latest main.
* Do not overwrite, reset or discard an existing branch.
* Preserve existing development branches and release tags.
* Preserve the existing EOS configuration and renderer.
* Save this prompt in docs/batch03/PROMPT.md.
* Create docs/batch03/STATUS.md containing the complete implementation checklist.

All Batch 03 changes must occur on MFT-03-PG.
Never commit or push directly to main.
TASK 02 — Update permanent requirements and preserve the roadmap
Review and preserve the established roadmap:

* Batch 00 — Development Workflow: completed.
* Batch 01 — Multiplayer Foundation & Lobby System: completed.
* Batch 02 — First-Person Controller & Interactive World: completed.
* Batch 03 — Communication & Administration: current batch.
* Batch 04 — Multiplayer Reliability & Recovery.
* Batch 05 — Complete Settings & Template Customization.
* Batch 06 — Final Validation & Template Release.

Update permanent documentation to reflect the following confirmed decisions.
Communication

* Global text chat only.
* Global lobby voice communication.
* In-game proximity voice communication.
* Voice activation as the default voice transmission mode.
* Configurable push-to-talk.
* Dynamic speaking intensity affecting hearing distance.
* Universal positional sound propagation and obstruction.
* Solid walls block direct sound.
* Closed doors strongly muffle sound.
* Open doors permit sound propagation.
* Sound can propagate around accessible corners and openings.
* Reusable remote voice playback sources.
* Two test intercoms.
* Simple walkie-talkie demonstration.
* Solo audio recording and playback station.

Administration

* Player Stats & Management interface accessed through Tab.
* Individual voice volume adjustment.
* Local player muting.
* Host-controlled global muting.
* Vote kicking with a 50% approval threshold.
* Immediate host kick.
* Session exclusion for kicked players.
* The host cannot be vote-kicked.
* Restart match.
* Return everyone to lobby.
* End session.

Permanent exclusions
Remove match timers and add-time functionality from the MFT roadmap.
Do not implement a match countdown, match duration setting or match timer.
Do not implement scoring, kills, deaths, rankings, team systems or party systems.
Future games will define their own match rules, scoring systems, timers and communication restrictions.
Preserve all existing permanent exclusions.
Maintain the automatic Windows ZIP and GitHub prerelease workflow.
TASK 03 — Research and select the voice architecture
Before implementing voice communication, inspect:

* Existing EOS integration.
* Installed EOS SDK and Godot extension versions.
* Existing EOS client policies and voice permissions.
* Available EOS voice APIs.
* Available microphone capture APIs.
* Available per-participant voice processing capabilities.
* Available decoded audio or PCM access.
* Available positional playback capabilities.
* Supported microphone and output device selection.
* Available voice channel and muting capabilities.
* Existing network transport and packet-size restrictions.
* Existing Godot audio buses and playback infrastructure.

Determine the most appropriate implementation architecture for the requirements in this prompt.
Prefer reusing EOS voice functionality where it can satisfy the required communication and audio-routing behavior.
Do not assume that the currently installed EOS wrapper exposes every required SDK capability.
The architecture must support:

* Global lobby voice.
* Proximity voice.
* Per-speaker volume.
* Dynamic speaking intensity.
* Spatial playback.
* Acoustic obstruction.
* Arbitrary remote playback positions.
* Basic per-source audio filtering.
* Local microphone recording and playback.
* Appropriate administrative moderation.

If the existing EOS voice integration cannot satisfy these requirements, investigate compatible alternatives.
Any alternative must preserve the validated EOS lobby and multiplayer transport foundation.
Avoid unnecessary third-party services, paid dependencies or complex external infrastructure.
Do not introduce additional cloud accounts, paid services or privileged credentials without owner approval.
Document:

* Selected architecture.
* Reasons for selection.
* Relevant SDK capabilities.
* Relevant limitations.
* Dependencies.
* Licensing considerations.
* Expected performance characteristics.
* Security and privacy considerations.

Do not spend the entire batch experimenting with unrelated voice technologies.
TASK 04 — Reusable communication architecture
Establish a modular communication system with clear separation between:

* Microphone capture.
* Voice activation.
* Push-to-talk.
* Voice transport.
* Participant identity.
* Communication channels.
* Audio decoding.
* Playback routing.
* Spatial audio.
* Acoustic processing.
* Voice settings.
* Gameplay noise events.
* Administrative moderation.

Support configurable global, proximity and explicitly routed communication channels.
Do not hard-code the entire communication system into the player controller.
Future developers must be able to:

* Disable text chat.
* Disable voice chat.
* Modify proximity ranges.
* Introduce additional communication channels.
* Route voice through game-specific devices.
* Apply audio effects.
* Introduce team or party communication later.
* Replace the transport implementation if required.

Do not implement team or party membership systems now.
Preserve stable authenticated player identities throughout the communication system.
TASK 05 — Global in-game text chat
Extend the existing Batch 01 lobby chat into gameplay.
Implement:

* Enter opens the chat input.
* Enter sends the current message.
* Escape cancels or closes the chat input.
* Recent messages appear in a simple HUD chat panel.
* Messages gradually fade when chat is inactive.
* Opening chat reveals recent message history.
* Scrollable message history.
* Sender identification using player names.
* Appropriate system messages.
* Configurable maximum message length.
* Configurable message rate limiting.
* Safe handling of invalid text and unsupported formatting.

Text chat is global during gameplay.
All connected players receive valid global chat messages regardless of physical location.
Do not implement proximity text, private messages, teams or party chat.
The chat interface must remain reusable and easy to disable.
Preserve streamer-safe lobby code privacy.
Do not expose lobby codes through automatic system messages.
TASK 06 — Chat input and gameplay focus management
Integrate text chat with the existing player controller and menu input system.
While typing:

* Disable character movement.
* Disable jumping and sprinting.
* Disable crouching shortcuts.
* Disable flashlight shortcuts.
* Disable object interactions.
* Disable throwing and dropping.
* Disable camera perspective changes.
* Prevent accidental push-to-talk activation through typing.
* Prevent unwanted camera movement where applicable.

Pressing Escape while typing should close chat before opening the Escape menu.
Submitting or cancelling chat must correctly restore gameplay input.
Prevent stuck movement keys when transitioning between gameplay, chat, menus and player management.
The multiplayer world must continue running while a player types.
Do not globally pause the game.
TASK 07 — Microphone capture and device management
Implement reliable microphone capture using the selected voice architecture.
Support:

* System-default microphone.
* Available microphone device enumeration.
* Microphone selection.
* Available audio output device enumeration.
* Output device selection where supported.
* Appropriate device-change handling.
* Microphone gain.
* Input signal level measurement.
* Microphone availability detection.
* Clear handling of denied microphone permission.
* Clear handling of disconnected microphones.
* Recovery from supported device changes.

The game must remain playable when no microphone is available.
Microphone initialization failures must not prevent ordinary lobby or gameplay functionality.
Do not transmit microphone audio without appropriate player notification and permission.
Do not continuously capture microphone audio when microphone transmission and microphone testing are both disabled.
TASK 08 — Voice transmission modes
Implement three selectable communication modes:

1. Voice activated.
2. Push-to-talk.
3. Microphone disabled.

Voice activation is the default mode after appropriate microphone permission and notification.
Voice activation
Support:

* Configurable activation threshold.
* Appropriate sensitivity.
* Smooth activation and deactivation.
* Short speech hold or hangover period.
* Prevention of rapid activation flickering.
* Reasonable handling of background noise.
* Prevention of clipping the beginning and end of ordinary speech where feasible.

Push-to-talk

* Default key: T.
* Allow the player to select a different push-to-talk key.
* Transmit while the selected key is held.
* Stop transmitting when the key is released.
* Prevent stuck transmission when changing menus, losing focus or leaving a session.

Microphone disabled
Prevent outgoing microphone transmission.
Incoming voice must remain independently configurable.
All voice transmission modes must support the global lobby and gameplay communication architecture.
Intercom and radio demonstration controls have their own explicit transmission behavior, defined later in this prompt.
TASK 09 — Functional voice settings
Extend the existing Audio settings menu with functional voice controls.
Include:

* Microphone input device.
* Audio output device where supported.
* Voice transmission mode.
* Push-to-talk key assignment.
* Microphone gain.
* Voice activation threshold.
* Incoming voice volume.
* Microphone input level indicator.
* Microphone test.
* Noise suppression where supported.
* Echo cancellation where supported.

Do not display nonfunctional settings.
If an option cannot be implemented with the selected architecture, document the limitation and omit or appropriately disable the option.
Microphone testing must be local.
Do not broadcast microphone test audio to the lobby or other players.
Persist voice preferences across application restarts.
Maintain the existing neutral MFT UI theme.
Do not implement the entire Batch 05 settings overhaul now.
TASK 10 — Global lobby voice communication
Implement global voice communication in the lobby.
All appropriately connected and unmuted lobby participants should be able to communicate regardless of their physical positions.
Support:

* Voice activation.
* Push-to-talk.
* Microphone-disabled mode.
* Individual player mute.
* Individual player volume.
* Incoming voice volume.
* Host-controlled global muting.
* Speaking indicators.

Correctly initialize voice when entering a lobby.
Correctly remove voice participants when they leave.
Prevent stale voice participants, duplicated audio and duplicated channel connections.
Lobby voice should not use gameplay distance attenuation or environmental acoustic obstruction.
Transition appropriately from global lobby voice to proximity gameplay voice when a match begins.
TASK 11 — In-game proximity voice
Implement positional proximity voice during gameplay.
Voice must originate from the speaking player's appropriate world position.
Support:

* 3D directional playback.
* Distance attenuation.
* Configurable minimum and maximum hearing ranges.
* Smooth changes in audible volume.
* Correct handling of moving speakers and listeners.
* Multiple simultaneous speakers.
* Individual player volume adjustment.
* Local and administrative muting.
* Appropriate voice playback cleanup when players leave.

A nearby speaking player should sound nearby.
A distant speaking player should sound distant.
Turning the listener's orientation should affect directional audio appropriately.
Use a lightweight architecture suitable for up to eight players.
Voice should not remain globally audible during gameplay unless an explicit remote communication route provides that behavior.
TASK 12 — Dynamic speaking intensity
Implement dynamic voice hearing distance based on measured microphone speaking intensity.
Quiet speech should travel a shorter distance than ordinary speech.
Loud speech should travel farther.
Use configurable initial ranges approximately equivalent to:

* Whispering: 5 metres.
* Normal conversation: 15 metres.
* Shouting: 30 metres.

These are suggested initial values, not fixed requirements.
Implement appropriate:

* Input-level measurement.
* Calibration.
* Noise floor handling.
* Signal smoothing.
* Minimum and maximum intensity limits.
* Configurable propagation curves.
* Stable transitions between speaking intensities.

Do not attempt to infer actual fear, emotions or psychological states from microphone input.
Microphone sensitivity differences must not create unlimited or unreasonable hearing ranges.
Avoid artificial amplification that bypasses configured gameplay limits.
Where the SDK uses automatic gain control or other processing, investigate how to obtain useful intensity measurements without undermining audio quality.
Keep incoming listener volume independent from gameplay speaking intensity.
Document any practical accuracy limitations.
TASK 13 — Voice gameplay noise events
Integrate microphone communication with the reusable gameplay noise infrastructure implemented in Batch 02.
Voice noise events should expose relevant:

* Speaking player identity.
* World position.
* Measured or calibrated speaking intensity.
* Noise category.
* Timestamp.
* Communication source information where appropriate.

Support future gameplay systems detecting nearby speech without requiring those systems to process raw microphone audio.
Do not implement AI listeners or enemy behavior.
Do not permanently store raw microphone audio or speech content.
Personal incoming voice volume and local muting must not silently change authoritative gameplay noise characteristics.
Administrative microphone muting must stop authorized outgoing voice communication and associated outgoing voice events.
Validate and bound remotely supplied intensity information where applicable.
TASK 14 — Universal acoustic architecture
Create a reusable acoustic processing system for all positional world sounds.
The system must not be restricted to VOIP.
Integrate the existing Batch 02 audio infrastructure rather than unnecessarily replacing it.
Support:

* Direct sound paths.
* Distance attenuation.
* Obstruction detection.
* Acoustic materials.
* Closed-door transmission.
* Open-door propagation.
* Indirect sound paths around accessible corners.
* Multiple room connections.
* Configurable attenuation.
* Configurable low-pass filtering or equivalent muffling.
* Smooth transitions between acoustic states.

Use a shared acoustic evaluation architecture where practical.
Potential implementations may use room/portal structures, acoustic graph traversal, raycasts, cached paths or another performant hybrid solution.
Choose an approach that is understandable, reusable and suitable for game developers.
Do not require an expensive full physical acoustic simulation.
Document how future developers configure new rooms, walls, doors and acoustic connections.
TASK 15 — Solid-wall sound obstruction
Solid walls must block direct sound transmission by default.
When a listener and sound source are separated by a solid wall, sound must not simply pass through the wall as though it were absent.
Support configurable acoustic transmission properties so future games can define:

* Fully blocking walls.
* Strongly attenuating walls.
* Thin partitions.
* Other material-specific behavior.

Distinguish direct obstruction from indirect sound paths.
If sound can reasonably travel through an open doorway or around an accessible corner, the acoustic system should evaluate that route rather than incorrectly treating all obstructed line-of-sight situations as complete silence.
When no valid sound propagation path exists, block the relevant positional sound.
Apply this behavior consistently to supported positional sound sources.
TASK 16 — Closed and open door acoustics
Integrate the reusable door system from Batch 02 with the acoustic propagation system.
Closed doors

* Strongly muffle sounds passing through the doorway.
* Reduce audible volume substantially.
* Apply appropriate high-frequency attenuation.
* Make ordinary speech barely audible under representative testing conditions.
* Allow configurable transmission values.
* Support fully sound-blocking doors if configured by future developers.

Open doors

* Permit sound to travel through the opening.
* Reduce or remove the associated door obstruction.
* Allow nearby sounds and voices to become noticeably clearer.

Door movement

* Update acoustic state as the door opens or closes.
* Use smooth audio transitions.
* Avoid clicks, abrupt volume jumps and unnecessary processing resets.
* Preserve existing synchronized door behavior.

The acoustic system must reflect the actual synchronized door state.
TASK 17 — Sound propagation around corners and between rooms
Implement indirect sound propagation through appropriate openings.
Example:
A player speaks around an L-shaped corridor. Another player cannot see them directly but can hear their voice traveling through the corridor.
Sound should become weaker according to:

* Total propagation path distance.
* Configurable obstruction transmission.
* Door state.
* Relevant acoustic material properties.
* Number or nature of indirect path segments.

Where feasible, indirect playback should provide a convincing indication of the direction from which sound reaches the listener.
Prevent sound from unrealistically traveling straight through a solid wall when the actual accessible route is significantly longer.
Cache and update propagation information at reasonable intervals.
Avoid unnecessary per-frame expensive path calculations for every sound source.
Document the performance and accuracy trade-offs.
TASK 18 — Integrate all positional sound sources
Apply the reusable acoustic system to existing and future positional world sounds.
Include:

* Proximity player voices.
* Walking footsteps.
* Sprinting footsteps.
* Crouching footsteps.
* Jumping and landing.
* Beach ball pickup, drop, throw and impacts.
* Door sounds.
* Switch sounds.
* Flashlight sounds.
* Generic interaction sounds.
* Environmental sound emitters.
* Remote intercom playback.
* Remote radio playback.
* Audio recording station playback.

Maintain the existing differences between metal and concrete surfaces.
Maintain the existing noise intensity differences between walking, sprinting and crouching.
Non-positional sounds are exempt, including:

* Menu music.
* Interface button sounds.
* Appropriate HUD notifications.
* Global lobby voice.

Prevent duplicate audio playback when a sound passes through the new architecture.
Keep the system extensible for future positional sound emitters.
TASK 19 — Reusable remote voice routing
Implement a reusable mechanism that separates a speaking player's physical position from the location of voice playback.
The system must support routing authorized microphone audio to arbitrary configured 3D playback sources.
For example:
A player speaks into a communication device in one room. The voice is played through a speaker in another room, regardless of the physical distance between the original speaker and the remote playback source.
Remote playback must support:

* Stable source identity.
* Authorized communication channel membership.
* Arbitrary 3D source positioning.
* Configurable playback volume.
* Configurable hearing range.
* Appropriate acoustic processing.
* Basic audio filtering.
* Multiple supported remote playback sources where appropriate.
* Correct cleanup when the source or speaker is removed.

Preserve the distinction between direct player voice and remotely routed voice.
Prevent unintended duplicated playback and audio feedback loops.
Do not implement voice cloning, character impersonation, identity deception or game-specific voice transformation.
Do not introduce actual radio equipment inventory mechanics.
TASK 20 — Basic communication audio profiles
Create simple reusable communication audio profiles.
Include:
Natural voice

* Ordinary clear microphone playback.
* Used for lobby voice and direct proximity voice.

Intercom

* Mild speaker coloration.
* Simple band-limited or static-like effect.
* Recognizable intercom sound.
* Intelligible speech.

Walkie-talkie

* Cleaner speech than the intercom profile.
* Subtle radio characteristics if appropriate.
* Intelligible voice communication.

Keep all audio processing lightweight and configurable.
These profiles demonstrate audio routing and filtering.
Do not implement voice-changing gameplay mechanics.
Do not add pitch transformation, voice cloning, synthetic identities or Mimic-specific deception.
Future developers should be able to replace or disable these audio profiles.
TASK 21 — Two test intercoms
Place two simple wall-mounted intercom devices in separate rooms of the MFT testing environment.
The devices must communicate through the reusable remote voice routing system.
Required interaction behavior

* Approach an intercom.
* Aim at the intercom using the crosshair.
* Display an appropriate interaction prompt.
* Press and HOLD E to transmit through the intercom.
* Speak while E remains held.
* Release E to stop transmitting immediately, allowing only ordinary buffered audio to finish.

Do not use a toggle interaction.
Do not require pressing E a second time to disconnect.
The receiving intercom automatically plays the transmitted voice through its physical 3D speaker.
No ringing, answering system or call acceptance interface is required.
Transmission through an intercom must not depend on the normal global push-to-talk key being held.
Holding E is the explicit transmission control for the intercom.
Respect microphone-disabled mode, permission state and host-controlled global muting.
Prevent unintended simultaneous direct and remote playback at the receiving device. The normal nearby voice route may remain available where appropriate, but duplicate audio must be avoided.
Stop intercom transmission if:

* E is released.
* The player moves outside the valid interaction range.
* The player loses valid interaction access.
* The player opens a blocking menu.
* The player leaves the session.
* The device becomes unavailable.

Provide a simple transmitting indicator.
Use the intercom audio profile.
Playback from the receiving intercom must obey distance attenuation and environmental acoustic obstruction.
A third player near the receiving speaker should be able to hear the transmitted voice.
No game-specific intercom progression or communication restrictions.
TASK 22 — Walkie-talkie demonstration
Create a simple paired radio communication demonstration.
Use lightweight placeholder devices or fixed test stations.
The purpose is to demonstrate cleaner remote voice communication compared with the intercom profile.
Support:

* Explicit transmission interaction.
* Communication between paired devices.
* Remote voice playback.
* Configurable radio audio profile.
* Appropriate transmission and receiving indicators.
* Correct acoustic processing at the playback position.

Use a simple hold-to-transmit interaction consistent with the intercom demonstration where practical.
Do not implement:

* Inventory.
* Equipping or dropping radio items.
* Batteries.
* Charging.
* Loot systems.
* Crafting.
* Progression.
* Complex frequency selection gameplay.

The demonstration must use the same reusable remote routing architecture as the intercoms.
Do not create an unrelated second voice networking system.
TASK 23 — Solo audio recording station
Create an interactive audio test station in the MFT test map.
This station must allow the owner to test microphone capture and playback without requiring a second player or computer.
Provide:

* Record.
* Stop.
* Play.
* Clear.
* Loop playback option.
* Recording duration indicator.
* Microphone activity or recording indicator.
* Clear status feedback.

Use an initial configurable maximum recording duration of approximately 30 seconds.
The station should record only the local player's microphone after the player explicitly activates recording.
Do not automatically record other players.
Do not automatically record lobby voice or incoming voice communication.
The recording should remain local and temporary.
Do not upload, transmit or permanently store the recording.
Clear recordings when leaving the session or closing the application.
Allow the player to explicitly clear a recording at any time.
Microphone recording must not unintentionally broadcast the recorded audio through the normal voice transmission channel.
Respect microphone permissions and microphone-disabled mode.
Reuse the selected microphone capture infrastructure where practical.
TASK 24 — Spatial playback and acoustic testing with the recorder
The audio recording station must play recorded audio through an actual positional 3D sound source.
Support continued or looped playback while the player moves away from the station.
The owner must be able to:

1. Record their own voice.
2. Stop recording.
3. Start playback.
4. Walk away and hear distance attenuation.
5. Walk around an open corner and hear indirect propagation.
6. Enter an adjacent room.
7. Close the door and hear strong muffling.
8. Open the door and hear clearer playback.
9. Move behind an acoustically blocking wall.
10. Return to the station and stop or clear playback.

Provide appropriate controls to prevent unintended indefinite playback.
The station must use the same universal acoustic system as normal positional voice and environmental sounds.
It must not bypass acoustic processing.
Document clearly that the recording station validates local capture, playback and acoustic processing, but does not independently prove that real network voice transmission works.
TASK 25 — Player Stats & Management interface
Create a neutral reusable Player Stats & Management interface.
Default access:

* Tab opens the interface.
* Tab or Escape closes the interface.
* Provide appropriate access through the Escape menu.

Use a simple toggle or equivalent reliable input behavior that permits clicking controls.
Release the mouse cursor when interaction with the interface is required.
Disable unwanted character movement and gameplay interactions while the interface has input focus.
The world must continue running.
Display:

* Connected player count.
* Maximum player count.
* Player names.
* Local player identification.
* Host identification.
* Available connection latency information.
* Speaking indicators.
* Microphone status where appropriate.
* Individual voice volume.
* Local mute state.
* Available vote-kick actions.
* Host administrative actions when authorized.

Use the existing player identity and networking systems.
Do not fabricate unavailable latency measurements.
Do not call this interface a scoreboard.
Do not display scores, kills, deaths, rankings or other game-specific statistics.
Future developers must be able to disable or extend the interface.
Maintain the existing neutral UI theme.
TASK 26 — Individual voice adjustment and local muting
Allow each player to independently manage the voice volume of every other player.
Support:

* Individual incoming voice volume.
* Local mute.
* Local unmute.
* Clear indication of current settings.
* Immediate appropriate audio response.

Local muting affects only the listener who selected it.
It must not prevent other players from hearing the muted participant.
Individual voice adjustment must apply appropriately to direct voice and voice routed through remote communication devices.
Prevent remote playback devices from unintentionally bypassing local mute preferences.
Keep settings associated with stable player identities where appropriate.
Personal listening preferences must not change gameplay noise intensity or authoritative player state.
TASK 27 — Host-controlled global muting
Allow the host to globally mute and unmute another participant's outgoing voice communication.
Global mute must apply to:

* Lobby voice.
* Proximity voice.
* Intercom transmission.
* Walkie-talkie transmission.
* Other supported outgoing voice channels.

Global mute is a session-level administrative action.
It does not modify the affected player's saved microphone preferences.
Do not implement global mute as a purely visual interface state.
Use appropriate authoritative enforcement supported by the selected voice architecture.
Where remote audio delivery is client-side, ensure legitimate clients consistently enforce authorized global mute state.
Clearly inform the affected participant that their outgoing voice is administratively muted.
Only the current host may issue or remove administrative mute state.
Ordinary players cannot globally mute other participants.
Prevent unauthorized network messages from changing another player's administrative status.
Document any transport-level enforcement limitations.
TASK 28 — Host immediate kick
Allow the host to immediately remove a selected non-host participant.
Provide an appropriate confirmation dialog.
When a player is kicked:

* End their gameplay participation.
* Remove them from the active session and lobby as appropriate.
* Remove their voice connections.
* Remove their character.
* Safely release held physical objects.
* Clean up pending interactions.
* Update the player roster.
* Display an appropriate system message.
* Return the kicked player to the main menu.
* Display a clear reason that they were removed by the host.

Prevent the kicked player from immediately rejoining the same session using its lobby code or public browser entry.
Use stable player identity for session-level exclusion where feasible.
Do not introduce permanent account bans.
Do not expose privileged moderation controls to ordinary players.
TASK 29 — Vote-kick initiation
Allow any eligible regular player to initiate a vote kick against another non-host participant.
The host may also initiate a vote if desired, although the host already has immediate kick authority.
The host cannot be selected as a vote-kick target.
This is a permanent template decision.
Players who do not wish to remain in a host's session can leave.
Implement:

* Target selection through Player Stats & Management.
* Confirmation before starting a vote.
* One active vote at a time.
* Clear vote notification.
* Target identification.
* Initiator identification.
* Yes and No choices.
* Configurable vote duration.
* Configurable cooldown.
* Appropriate cancellation when the target leaves.
* Appropriate handling when the initiator leaves.
* Protection against repeated votes and unauthorized vote requests.

Suggested configurable defaults:

* Vote duration: 30 seconds.
* Vote initiation cooldown: 60 seconds.

These are moderation timers, not match timers.
TASK 30 — Vote-kick threshold and resolution
Use a 50% approval threshold.
A tied vote passes.
For the initial template rule, calculate the required Yes votes from the connected player count at vote initiation, including the targeted player.
Required Yes votes = ceiling(total connected players multiplied by 0.50).
Examples:

* 3 connected players: 2 Yes votes required.
* 4 connected players: 2 Yes votes required.
* 5 connected players: 3 Yes votes required.
* 6 connected players: 3 Yes votes required.
* 7 connected players: 4 Yes votes required.
* 8 connected players: 4 Yes votes required.

For four connected players, a result of two Yes votes and two No votes passes.
The targeted player cannot contribute a Yes vote toward their own removal. Their opposition is accounted for as part of the total player count.
The initiator may automatically contribute one Yes vote.
Uncast votes do not count as Yes.
Allow voting only when at least three players are connected by default, avoiding unnecessary two-player vote-kick behavior. The host retains immediate kick authority in a two-player session.
Keep the approval threshold and minimum participant count configurable.
Freeze the initial required threshold for the duration of a vote so that participants leaving cannot artificially lower the approval requirement.
Resolve vote outcomes authoritatively.
Prevent duplicate votes, fabricated voters and unauthorized results.
A successful vote must use the same reliable participant removal and session exclusion mechanisms as a host kick.
If the target leaves before resolution, cancel the vote and perform appropriate cleanup.
Display clear vote-passed, vote-failed or vote-cancelled messages.
TASK 31 — Host administration interface
Provide a neutral host administration section accessible through the existing Escape menu and/or Player Stats & Management.
Include:

* Global mute/unmute.
* Immediate kick.
* Restart match.
* Return everyone to lobby.
* End session.

Only the current host may access authoritative session administration.
Provide appropriate confirmation dialogs for disruptive actions.
Prevent unauthorized clients from invoking host-only functionality through network messages.
Do not implement:

* Match countdowns.
* Match timer controls.
* Add-time controls.
* Score adjustment.
* Game-specific administrative powers.
* Health or damage controls.
* Enemy spawning.

TASK 32 — Restart match
Implement host-authoritative match restart.
Restart must retain the current connected participants while resetting relevant match state.
Reset:

* Player positions to valid spawn locations.
* Player movement velocities.
* Transient movement states.
* Stamina.
* Beach ball position and physics state.
* Held object ownership.
* Door states.
* Light states.
* Flashlight states where appropriate.
* Temporary test device states.
* Temporary recorder state where appropriate.
* Relevant interaction states.

The restart should be synchronized across connected players.
Preserve appropriate:

* Player identities.
* Saved player preferences.
* Session membership.
* Administrative mute state.
* Session-level kicked-player exclusion.

Ensure voice and communication state remain valid or are safely reinitialized.
This is a full match restart.
Do not add manual individual object reset controls.
Do not implement deaths, respawns as gameplay mechanics, scores or winners.
TASK 33 — Return everyone to lobby
Implement a host-authoritative Return Everyone to Lobby action.
Expected behavior:

* End the current gameplay instance.
* Preserve the existing lobby and its participants.
* Return all connected players to the lobby interface.
* Preserve appropriate lobby identity and lobby code.
* Reset readiness according to the existing lobby design.
* Remove obsolete gameplay objects and player instances.
* Clean up gameplay interactions.
* Transition from proximity voice back to global lobby voice.
* Allow the same group to ready up and start another match.
* Preserve appropriate local and administrative mute preferences.

Players must not need to individually return to the main menu and rejoin the lobby.
Prevent stale network objects, duplicated voice channels or inconsistent session state.
This is an intentional match lifecycle transition, not late joining or reconnection.
Preserve the existing public/private lobby behavior and streamer-safe lobby code privacy.
TASK 34 — End session
Implement an explicit host-authoritative End Session action.
Provide confirmation before ending the session.
When confirmed:

* End gameplay.
* Close the session and lobby.
* Remove connected participants appropriately.
* Return all players to the main menu.
* Close voice channels.
* Stop microphone transmission associated with the session.
* Clean up temporary recording data.
* Clean up networked player and world objects.
* Release held physical objects where necessary.
* Display an appropriate session-ended message.

The application must remain usable afterward.
Players must be able to host or join another lobby without restarting the application.
Do not implement host migration in this batch.
TASK 35 — Communication and administration lifecycle integration
Integrate all new systems with existing session transitions.
Verify correct behavior when:

* Entering a lobby.
* Joining another player.
* Starting a match.
* Leaving a match.
* A participant is kicked.
* A vote succeeds.
* Restarting a match.
* Returning everyone to lobby.
* Ending a session.
* Closing the application.
* Losing the microphone device.
* Changing microphone preferences.

Ensure:

* No stale voice participants.
* No duplicated playback routes.
* No stuck microphone transmission.
* No orphaned recording or intercom state.
* No stale administrative permissions.
* No stale active votes.
* No unauthorized audio playback.
* No unexpected gameplay input while using communication menus.

Prepare clean interfaces for Batch 04 reliability and host migration.
Do not implement reconnection, late joining or host migration now.
Preserve the documented Batch 04 investigation of intermittent laptop EOS authentication timeouts.
TASK 36 — Expand the existing testing environment
Preserve the existing Batch 02 movement, lighting, physics and interaction testing environment.
Expand the communication and acoustic testing area as needed.
Include:

* An unobstructed area suitable for voice range testing.
* A long enough distance-testing route to demonstrate whispering, ordinary speech and shouting ranges.
* Separate enclosed rooms.
* Solid sound-blocking walls.
* Doors that strongly muffle sound when closed.
* Open doorways.
* An L-shaped corridor.
* A route through which indirect sound can propagate.
* Two wall-mounted test intercoms in separate rooms.
* Paired walkie-talkie demonstration devices.
* An audio recording and playback station.
* Appropriate environmental sound emitters.

Place the recording station so that a solo player can conveniently test:

* Distance attenuation.
* Closed-door muffling.
* Open-door propagation.
* Corner propagation.
* Wall obstruction.

Preserve the functionality of existing:

* Beach ball.
* Movement course.
* Metal and concrete floor areas.
* Lighting room.
* Flashlights and glare.
* Dynamic shadows.
* Out-of-bounds recovery.
* Readable signs.

Use simple geometry and placeholder assets.
Keep the map lightweight enough for the owner's laptop.
Do not create a game-specific spaceship map.
TASK 37 — Test instructions and diagnostics
Update readable instructional signs throughout the map.
Include concise instructions for:

* Global text chat.
* Voice activation.
* Push-to-talk.
* Microphone settings.
* Player Stats & Management.
* Vote kicking.
* Host administration.
* Intercom hold-E transmission.
* Radio demonstration.
* Recording and playback.
* Acoustic testing.

Extend diagnostics with useful technical information where appropriate:

* Voice connection state.
* Microphone availability.
* Selected transmission mode.
* Local microphone activity.
* Active voice channel.
* Audio playback diagnostics.
* Relevant acoustic state.
* Administrative state where appropriate.
* Voice errors.

Do not expose raw lobby codes in F3.
Do not expose EOS credentials, authentication tokens or unnecessary sensitive identifiers.
Do not log or retain raw microphone recordings or private voice content.
Keep diagnostic information concise and useful for troubleshooting.
TASK 38 — Performance, privacy and robustness
Evaluate the cost of the new communication and acoustic systems.
Use appropriate techniques such as:

* Cached acoustic paths.
* Staggered obstruction queries.
* Bounded acoustic update rates.
* Efficient audio buffering.
* Reasonable voice bandwidth.
* Reusable audio playback resources.
* Limited simultaneous sound sources.
* Distance-based processing culling.
* Appropriate cleanup.

Avoid unnecessary allocations and expensive per-frame calculations.
Validate relevant network packet sizes.
Ensure voice traffic does not unnecessarily interfere with existing movement and physics synchronization.
Use reliable delivery where appropriate for administration and text communication.
Use an appropriate real-time voice transport for audio data.
Do not unnecessarily transmit audio to unauthorized participants.
Do not add permanent voice recording, speech transcription, voice profiling or external analytics.
Keep voice communication failures from crashing or blocking the game.
Maintain reasonable performance on lower-spec hardware.
TASK 39 — Categorized implementation documentation
Update relevant feature documentation throughout implementation.
Respect the existing documentation structure.
Document:

* Voice architecture and transport selection.
* Microphone capture and device management.
* Voice activation.
* Push-to-talk.
* Voice settings.
* Microphone calibration and intensity.
* Global lobby voice.
* Proximity voice.
* Text chat.
* Communication channels.
* Remote audio routing.
* Audio profiles.
* Acoustic propagation.
* Wall obstruction.
* Door muffling.
* Corner propagation.
* Acoustic material configuration.
* Adding new acoustic rooms and openings.
* Integrating future positional sound emitters.
* Adding new remote communication devices.
* Intercom implementation.
* Walkie-talkie demonstration.
* Audio recording station.
* Player Stats & Management.
* Local voice preferences.
* Administrative muting.
* Vote-kick rules.
* Host kicking and session exclusion.
* Match restart.
* Return to lobby.
* Session termination.
* Testing instructions.
* Known limitations.
* Security and privacy considerations.

Document how a future developer can disable or replace these systems.
Keep documentation accurate, concise and consolidated.
Update relevant documentation alongside implementation rather than reconstructing it entirely at the end.
TASK 40 — Final integration and regression testing
After completing the implementation tasks, perform one proportionate general integration and regression test.
Verify all feasible Batch 03 requirements.
Include targeted tests of:

* Global lobby text and voice architecture.
* In-game text chat.
* Input focus handling.
* Voice transmission modes.
* Microphone device handling.
* Voice settings persistence.
* Voice activation.
* Push-to-talk.
* Individual volume.
* Local mute.
* Global mute.
* Proximity attenuation.
* Dynamic speaking intensity.
* Voice gameplay noise events.
* Direct acoustic obstruction.
* Closed-door muffling.
* Open-door propagation.
* Corner propagation.
* Environmental sound processing.
* Remote audio routing.
* Intercom hold-E behavior.
* Radio demonstration.
* Recording and playback.
* Player Stats & Management.
* Vote-kick thresholds for supported player counts.
* Vote ties.
* Vote cooldowns.
* Host protection from vote kicking.
* Immediate host kick.
* Session exclusion.
* Match restart.
* Return everyone to lobby.
* End session.
* Session cleanup.

Verify that validated Batch 01 and Batch 02 functionality has not regressed.
Use multiple independently authenticated clients where feasible.
If actual microphone input, multiple independent EOS identities or physical audio perception cannot be tested in the available environment, document these as outstanding human tests.
Do not claim synthetic audio tests are equivalent to real microphone communication tests.
Do not claim local transport tests are equivalent to real two-computer EOS voice tests.
Do not claim automated acoustic calculations prove subjective audio quality.
Correct discovered errors using targeted retesting and the established three-attempt rule.
TASK 41 — Human multiplayer playtest checklist
Create docs/batch03/PLAYTEST.md.
Provide a practical, clearly organized checklist for the owner.
Divide testing into:
Part A — Solo audio and communication tests
Include:

* Microphone selection.
* Microphone input level.
* Voice settings.
* Local microphone testing.
* Recording voice.
* Stopping recording.
* Playback.
* Loop playback.
* Clearing a recording.
* Distance attenuation.
* Solid-wall obstruction.
* Closed-door muffling.
* Open-door propagation.
* Corner propagation.
* Metal and concrete footsteps.
* Environmental sound obstruction.
* Text chat input handling.
* Menu input handling.

Part B — Desktop and laptop multiplayer tests
Include:

* Real EOS connectivity.
* Global lobby voice.
* Proximity gameplay voice.
* Voice activation.
* Push-to-talk.
* Configurable push-to-talk key.
* Directional voice.
* Whispering versus ordinary speech versus shouting.
* Moving speakers and listeners.
* Local mute and unmute.
* Individual player volume.
* Host global mute and unmute.
* Voice through open and closed doors.
* Voice around corners.
* Environmental sound obstruction.
* In-game text chat using Enter.
* Intercom communication in both directions.
* Holding E transmits.
* Releasing E stops transmission.
* Walkie-talkie demonstration.
* Player Stats & Management.
* Immediate host kick.
* Kicked-player session exclusion.
* Match restart.
* Return everyone to lobby.
* Start another match with the same group.
* End session.
* Performance and audio quality.

Part C — Three or more player tests
Include:

* Vote-kick initiation.
* Yes and No votes.
* 50% approval behavior.
* Tie passing.
* Protection against kicking the host.
* Vote duration.
* Vote cooldown.
* One active vote at a time.
* Target departure.
* Successful vote removal.
* Local mute affecting only the selected listener.

Clearly identify tests that require more players than the owner's two available computers.
Where feasible, create automated or simulated tests for voting logic and administration.
Full eight-player human validation remains scheduled for Batch 06.
Provide practical instructions for collecting logs and reporting problems.
TASK 42 — Windows export and automatic GitHub prerelease
Follow the mandatory distribution workflow established in CLAUDE.md.
After implementation, focused testing, final regression testing and necessary corrections:

1. Commit all completed changes to MFT-03-PG.
2. Push MFT-03-PG to GitHub.
3. Generate an up-to-date standalone Windows build.
4. Preserve the existing working EOS configuration.
5. Include all required runtime and voice dependencies.
6. Preserve the Microsoft Visual C++ runtime portability correction from Batch 01.
7. Verify that the game does not require developer-only software or local files.
8. Verify runtime dependencies.
9. Package the complete standalone Windows build into a ZIP.
10. Verify the ZIP contents.
11. Create a GitHub prerelease targeting the exact tested commit.
12. Attach the Windows ZIP.
13. Provide the release page link.

Use consistent Batch 03 versioning, expected to be v0.0.3.
Update the network protocol version when required by incompatible communication or administrative changes.
Ensure incompatible builds cannot accidentally connect.
Keep the repository private.
Do not commit privileged credentials, authentication tokens, local recordings or generated build artifacts.
Do not include personal microphone recordings in the release.
The owner must be able to download the complete build on both computers without separately requesting release packaging.
If human testing reveals problems, correct them on MFT-03-PG and automatically publish an updated playtest prerelease.
TASK 43 — Batch completion report
Provide a concise final report containing:

* Completed tasks.
* Incomplete or blocked tasks.
* Selected voice architecture.
* Important technical decisions.
* SDK limitations.
* Voice routing capabilities.
* Acoustic propagation implementation.
* Administrative capabilities.
* Actual tests performed.
* Actual test results.
* Outstanding human tests.
* Known limitations.
* Microphone settings locations.
* Audio configuration locations.
* Acoustic configuration locations.
* Voice routing configuration locations.
* Vote-kick configuration locations.
* Relevant documentation.
* Windows build location.
* GitHub prerelease link.
* Latest tested commit.
* Branch and push status.

Explicitly identify any decisions made without owner guidance.
Stop for human playtest approval.
Do not create a pull request.
Do not merge into main.
Do not delete the development branch.
Do not create the Batch 04 branch.
Do not start Batch 04.
After human testing, the owner will provide a separate correction, approval and merge prompt.
GLOBAL CONSTRAINTS

* Follow CLAUDE.md.
* Preserve all validated Batch 01 and Batch 02 functionality.
* All implementation changes occur on MFT-03-PG.
* Never commit directly to main.
* Never force-push.
* Never discard unrelated user changes.
* Never expose privileged credentials.
* Preserve the existing renderer unless explicitly authorized otherwise.
* Preserve streamer-safe lobby code privacy.
* No unnecessary refactoring.
* No repeated full regression tests between individual tasks.
* No unnecessary screenshots.
* No artistic polish.
* No floating player nameplates.
* No scoreboard or scoring system.
* No team or party membership system.
* No match timer or add-time controls.
* No manual individual object reset controls.
* No health, damage, combat, weapons or death mechanics.
* No inventory system.
* No enemy AI.
* No sanity or infection systems.
* No voice cloning or impersonation.
* No game-specific voice transformation.
* No permanent microphone recordings.
* No automatic recording of other participants.
* No Mimic-specific gameplay.
* No late joining, reconnection or host migration until Batch 04.
* No complete general settings overhaul until Batch 05.
* No false claims about test results.
* Automatically publish the downloadable Windows playtest prerelease before handoff.
* Wait for explicit human approval and merge authorization.

The objective is a complete reusable multiplayer communication, acoustic and administration foundation that future games can extend without rewriting microphone capture, voice routing, positional audio, sound propagation, communication interfaces or session administration.


---

# Owner brief, 2026-12-03 — Batch 03 Solo Playtest Corrections

MFT — Batch 03: Solo Playtest Corrections
Batch 03 implementation is complete, but human multiplayer testing is still pending.
Read CLAUDE.md and the relevant Batch 03 documentation before beginning.
Continue working on the existing MFT-03-PG branch. Do not create another development branch. Verify the current Git state before making changes.
Confirmed solo playtest results
The following functionality has been successfully tested by the owner:

* Microphone detection and input level.
* Microphone gain and calibration.
* Local microphone testing.
* Microphone Off mode.
* Voice settings persistence after restarting.
* Recording station and playback.
* Good recorded audio quality.
* 30-second recording limit.
* Loop playback.
* Distance attenuation.
* Closed-door sound muffling.
* Sound propagation through open doors and around corners.
* Environmental sound obstruction.
* Metal and concrete footsteps.
* Existing interaction sounds.
* Tab player management interface.
* Solo match restart.
* Solo return to lobby.

Preserve all validated functionality.
CORRECTION 01 — Invisible in-game text chat
Confirmed human-tested bug.
Pressing Enter during gameplay appears to activate chat input, but neither the input field nor the messages are visible.
The owner can type messages and submit them. After returning to the lobby, the messages typed during gameplay appear in the lobby chat history.
Investigate the underlying cause, including HUD visibility, CanvasLayer ordering, layout, anchors, transparency, focus and chat panel lifecycle.
Expected behavior:

* Pressing Enter visibly opens the in-game chat input.
* The player can see the text being typed.
* Pressing Enter sends the message.
* Sent and received messages appear in the gameplay HUD.
* Recent messages gradually fade when chat is inactive.
* Reopening chat displays recent message history.
* Escape cancels or closes chat.
* Gameplay controls remain disabled while typing.
* Closing chat restores normal gameplay controls.
* Global chat works regardless of player distance.

Preserve the existing working lobby chat.
Perform focused tests, including actual graphical visibility. Do not rely exclusively on input-focus or message-delivery assertions.
CORRECTION 02 — Investigate push-to-talk
Potential bug requiring investigation.
The owner selected Push-to-Talk with T as the assigned key.
However:

* The microphone input meter continued responding without holding T.
* The local microphone test continued playing microphone audio without holding T.
* The recording station recorded speech without holding T.
* The owner could not confidently determine whether network transmission was actually gated by push-to-talk.

These observations do not independently prove that network push-to-talk is broken.
Distinguish between:

* Raw microphone capture.
* Microphone input level.
* Local microphone testing.
* Explicit local recording.
* Actual outgoing network voice transmission.

The microphone input meter, microphone test and explicitly activated recording station may operate independently of the ordinary network transmission mode.
However, actual network transmission must obey the selected communication mode.
Expected behavior:
Voice activated
Automatically transmit when the calibrated speaking threshold is reached.
Push-to-talk

* Do not transmit ordinary lobby or proximity voice unless the assigned key is held.
* Begin transmission when the key is held.
* Stop transmission when the key is released.
* Prevent stuck transmission when losing focus, opening menus or leaving a session.
* Apply changes to the selected transmission mode immediately.

Microphone Off
Prevent outgoing microphone communication.
Explicit communication devices
Preserve the existing hold-E intercom and radio transmission behavior, subject to microphone permissions and administrative muting.
Indicators
Clearly distinguish microphone input activity from actual outgoing voice transmission.
The transmitting indicator must not falsely indicate network transmission merely because the microphone detects sound.
Verify the implementation using focused tests and inspect the actual outgoing voice path.
Correct any confirmed transmission-gating bug.
If actual two-computer EOS voice testing cannot be performed, explicitly report that limitation. The owner will test push-to-talk during Part B.
Do not unnecessarily rewrite the existing voice architecture.
CORRECTION 03 — Uniform settings window dimensions
The settings window changes dimensions when switching between Audio and Voice.
Correct the existing settings layout so all currently implemented categories use consistent window dimensions, margins, alignment and navigation.
Use scrollable content where necessary.
Ensure all existing settings remain readable and accessible.
Do not implement the complete Gameplay, Video, Controls or Keybinds settings overhaul now. That remains scheduled for Batch 05.
CORRECTION 04 — Clear settings save feedback
The owner was unsure whether voice settings were being applied because there is no visible Save or Apply button.
Settings persistence was successfully confirmed after restarting the application.
Preserve the existing automatic saving and immediate application behavior if it is working correctly.
Add clear interface feedback indicating that settings are automatically applied and saved.
Clearly distinguish active settings from microphone testing and calibration states.
Do not introduce an unnecessary second settings persistence system.
The complete standardized settings interface remains scheduled for Batch 05.
TESTING AND DOCUMENTATION
Perform focused tests of the four corrections and one proportionate regression pass.
Preserve all validated Batch 01, Batch 02 and Batch 03 functionality.
Update:

* docs/batch03/STATUS.md
* docs/batch03/PLAYTEST.md
* Relevant categorized feature documentation

Record confirmed solo human test results accurately.
Part B — desktop and laptop testing — remains pending.
All human tests requiring three or more players are deferred to Batch 06, including real multiplayer vote-kick validation.
Preserve automated testing of those systems.
Do not mark deferred or unperformed human tests as passed.
UPDATED PLAYTEST RELEASE
Follow the mandatory CLAUDE.md distribution workflow.

* Commit and push corrections to MFT-03-PG.
* Export the updated standalone Windows build.
* Verify runtime dependencies.
* Package the complete Windows ZIP.
* Automatically publish a Batch 03 Round 2 GitHub prerelease.
* Target the exact tested commit.
* Mark the previous prerelease as superseded.
* Preserve development history and release tags.
* Provide the downloadable release link.

Report the confirmed causes, corrections, actual tests, remaining limitations and any decisions made without owner guidance.
Stop after publishing the updated playtest release.
Do not create a pull request.
Do not merge into main.
Do not delete the development branch.
Do not start Batch 04.
The owner will resume desktop and laptop human testing using the corrected build.


---

# Owner brief, 2026-12-03 — Batch 03 Round 2: Critical VOIP Failure

MFT — Batch 03 Round 2: Critical VOIP Failure
Read CLAUDE.md and the relevant Batch 03 implementation documentation.
Continue working on MFT-03-PG.
The owner has begun real two-computer EOS multiplayer testing using the Round 2 standalone Windows build.
A critical issue has been discovered. All remaining multiplayer testing is suspended until basic network voice communication works.
BUG-001 — Network VOIP produces no audible communication
Confirmed human playtest observations:

* Desktop and laptop successfully connect to the multiplayer session.
* Desktop microphone capture works.
* Desktop recording station records and plays back microphone audio.
* Laptop microphone capture works when using the Default input device.
* Laptop recording station records and plays back microphone audio.
* Both computers can capture and locally reproduce their own microphone audio.
* Neither player can hear the other player through network voice communication.
* Voice activation was tested without successful player-to-player communication.

Previous solo testing also confirmed that the outgoing transmission indicator responds correctly to the push-to-talk key.
The actual network voice pipeline remains unvalidated.
Treat this as a critical Batch 03 blocker.
Investigation requirements
Trace the complete real EOS voice pipeline from microphone capture to remote audio playback.
Investigate:

* EOS voice room initialization.
* Lobby voice room connection status.
* EOS voice permissions and client policy.
* Correct room membership for both independent EOS identities.
* Participant identity mapping.
* Outgoing microphone audio submission.
* Voice activation and transmission gating.
* Push-to-talk transmission gating.
* Audio format, sample rate and channel compatibility.
* EOS voice send and receive callbacks.
* Incoming decoded audio handling.
* Audio buffering and playback.
* Godot audio stream initialization.
* Incoming voice volume and mute states.
* Global lobby voice routing.
* Proximity voice routing.
* Acoustic processing potentially silencing valid voice sources.
* Voice lifecycle transitions between lobby and gameplay.

Determine the actual cause rather than assuming the microphone or Windows networking is responsible.
Verify requirements against the installed EOS SDK and EOSG extension implementation.
Do not unnecessarily replace the existing multiplayer transport or voice architecture.
Diagnostic improvements
If necessary, extend F3 diagnostics so the owner can distinguish:

* Voice room connection status.
* Number of connected voice participants.
* Microphone capture activity.
* Actual outgoing audio frame count.
* Actual incoming audio frame count.
* Remote playback activity.
* Voice routing state.
* Relevant EOS voice errors.

Use concise numerical counters and status indicators.
Do not log raw microphone audio, credentials or authentication tokens.
The diagnostics must work in the exported Windows build.
BUG-002 — Possible microphone device selection issue
The laptop initially experienced microphone capture difficulties.
Selecting the Default microphone device allowed successful recording and playback.
Investigate microphone device enumeration, selection, initialization and fallback behavior.
Verify that selecting a valid explicitly named microphone works correctly.
If a device cannot be opened, display a meaningful error and provide an appropriate fallback.
Do not claim a confirmed root cause without evidence.
UI-001 — Remove automatic gameplay control hints
The owner has requested removal of the automatic gameplay control instructions displayed at the bottom of the screen.
Remove the temporary WASD, sprint and similar tutorial hints, including their automatic fade-out behavior.
Preserve contextual interaction prompts, readable instructional signs, chat, stamina, crosshair and diagnostics.
MFT is a template. Future games will implement their own tutorials.
The complete controls and keybinds interface remains scheduled for Batch 05.
Record this as a permanent template design requirement.
Testing
Prioritize real EOS voice functionality.
Use multiple independently authenticated EOS identities if feasible.
Do not treat fake microphone tests, local ENet voice tests, successful room creation or outgoing audio submission alone as proof that remote EOS voice playback works.
Perform focused tests of the corrected network voice pipeline.
Preserve all previously validated functionality.
If independent EOS identities are unavailable, provide sufficient diagnostics for the owner to identify exactly where the pipeline fails during the next two-computer test.
Perform a proportionate regression pass.
Documentation and distribution
Update STATUS.md, PLAYTEST.md and the relevant communication documentation.
Record the critical network voice failure and the actual investigation results.
Commit and push the corrections to MFT-03-PG.
Export the standalone Windows build, verify dependencies, package the ZIP and automatically publish a Batch 03 Round 3 GitHub prerelease.
Mark Round 2 as superseded while preserving its release tag.
Provide the updated download link, tested commit, confirmed root cause if identified, actual test results and any remaining limitations.
Stop for focused human VOIP retesting.
Do not create a pull request.
Do not merge into main.
Do not start Batch 04.
Basic real two-computer voice communication must be validated before the remaining Batch 03 multiplayer tests resume.


---

# Owner brief, 2026-12-03 — Batch 03 Round 4: Critical VOIP and Microphone Corrections

(The two attached logs arrived as `godot DESKTOP.log` and `godot LAPTOP.log`; preserved outside the repository in `build/evidence/batch03-r3/`, which Git ignores.)

MFT — Batch 03 Round 4: Critical VOIP and Microphone Corrections
OBJECTIVE
Resolve the critical network voice communication failure discovered during real desktop and laptop human playtesting of Batch 03 Round 3.
Also investigate and correct microphone initialization, device switching and capture reliability problems.
Batch 03 cannot be approved until real player-to-player voice communication works.
All remaining multiplayer testing is suspended until this functionality is validated.
Read CLAUDE.md and the relevant Batch 03 documentation before beginning.
Continue working on the existing MFT-03-PG branch.
Do not create another development branch.
Preserve all previously validated functionality.
ATTACHED HUMAN PLAYTEST LOGS
I have attached two original log files:

* godot.log — Desktop, host.
* godot(1).log — Laptop, client.

Both logs are from the same Round 3 multiplayer session.
The laptop's system clock is incorrect. The difference in timestamps does not mean these are different sessions.
Matching lobby identifiers, player identities and match events confirm that these logs correspond to the same test.
IMPORTANT:
Before launching any new automated tests, preserve both attached logs and any remaining relevant local human playtest logs.
Do not overwrite the evidence with additional development test runs.
Do not commit raw logs containing lobby codes or unnecessary player identifiers to the repository.
Use these logs as the primary evidence for the investigation.
CONFIRMED HUMAN PLAYTEST OBSERVATIONS
The following occurred during Round 3 testing:

* Both computers successfully launched the standalone Windows build.
* Both computers authenticated to EOS.
* Voice Activation was selected on both computers.
* Both computers initially used the Default microphone.
* Both computers successfully captured and reproduced their own microphone audio during local microphone testing.
* Desktop hosted a public lobby.
* Laptop successfully discovered and joined the lobby.
* Windows network access permission was accepted on both computers.
* Both players readied up and entered the same multiplayer match.
* Neither player could hear the other through network voice communication.
* At one point, the desktop displayed that it was transmitting voice to the session, but the laptop received no audible voice.
* Subsequent changes between Default and explicitly selected microphones and output devices caused additional microphone difficulties.
* The desktop eventually stopped detecting audible microphone input despite the owner actively speaking.
* The gameplay HUD displayed "Microphone problem."
* Both computers were in the same match during the failed communication tests.
* The laptop was subsequently disconnected before the final desktop F3 screenshot was captured, explaining why that screenshot shows 1/8 players.

The owner has now closed both applications.
PRIORITY 01 — Critical EOS RTC client connection failure
The attached logs provide substantially more evidence than the previous Round 2 and Round 3 investigations.
Desktop host log findings

* EOS authentication succeeds.
* Public lobby creation succeeds.
* EOS RTC voice room connects.
* Voice room notifications register successfully.
* Host voice participant is registered.
* Laptop joins the gameplay lobby.
* P2P connection succeeds.
* Both players enter the match.
* Desktop submits a cumulative total of 5,289 outgoing audio frames.
* Zero refused outgoing frames are reported.
* Zero incoming audio frames are received.
* Zero other participants are reported in the voice room.
* The laptop player is repeatedly reported as not seen in the EOS voice room.

These observations occur while both players are connected to the same gameplay session.
The cumulative outgoing frame count does not independently establish that every submitted frame contained audible microphone audio or that another player received it.
Laptop client log findings

* EOS authentication succeeds.
* Public lobby discovery succeeds.
* Joining the same gameplay lobby succeeds.
* P2P connection to the host succeeds.
* The laptop enters the lobby and starts microphone capture.
* EOS RTC voice channel begins connecting.
* The voice channel remains in a connecting state.
* Receive notifications are not registered.
* The following error appears:

"The voice channel did not connect within 20 s; still retrying."

* The voice channel subsequently remains in a failed state.
* Zero outgoing voice frames are submitted.
* Zero incoming voice frames are received.
* The host is never seen in the laptop's voice room.
* Both players enter gameplay successfully despite the voice connection failure.
* Voice communication never recovers before the laptop exits.

Required investigation
The failure has now been localized to client RTC connection establishment or voice room membership.
The underlying cause remains unconfirmed.
Investigate:

* Host versus joining-client RTC initialization.
* EOS lobby creation and join configuration.
* Automatic RTC room joining behavior.
* Relevant EOS lobby RTC options and SDK API structures.
* Correct local Product User ID usage.
* Voice room identity consistency.
* RTC participant registration.
* RTC connection status notifications.
* RTC connection result codes and failure reasons.
* EOS voice permissions and client policy.
* EOSG wrapper behavior and limitations.
* Required SDK initialization order.
* RTC connection lifecycle.
* Connection retries.
* Whether the current retry implementation actually initiates another connection attempt.
* Whether retries only continue checking an already failed connection.
* Recovery from failed RTC room membership.
* EOS voice server connectivity.
* Differences between host and client initialization.
* Potential Windows networking restrictions.
* Potential system clock or clock synchronization issues.

The laptop's system clock is currently incorrect. Investigate whether this could affect RTC authentication, connection establishment or server communication. Do not assume that it is the cause.
Do not conclude that Windows networking, permissions or hardware is responsible without supporting evidence.
Inspect the installed EOS SDK and EOSG implementation and consult the relevant official technical documentation where necessary.
Prioritize fixing the existing architecture rather than replacing it speculatively.
PRIORITY 02 — Microphone lifecycle and device switching
The second problem concerns microphone capture reliability.
Both computers initially passed local microphone testing.
Both computers subsequently reported microphone silence warnings.
The desktop microphone eventually stopped delivering audible audio after several changes between Default and explicitly selected microphones and audio output devices.
Desktop hardware and settings
The desktop uses a PRO X Wireless Gaming Headset.
At the time of the final failure:

* Transmission mode: Voice Activation.
* Selected microphone: Microphone (PRO X Wireless Gaming Headset).
* Microphone gain: +9 dB.
* Activation threshold: -32 dB.
* Microphone input: -96 dB.
* Microphone sample rate: 48000 Hz.
* Master volume: 28%.
* Incoming voice volume: 80%.
* Outgoing voice: Not Transmitting.
* Microphone capture callbacks were active.

The owner was actively speaking while these diagnostics were displayed.
The explicit warning states that the selected microphone delivers only silence.
Required investigation
Investigate:

* Microphone device enumeration.
* Default Windows microphone resolution.
* Explicit microphone selection.
* Actual active microphone versus saved microphone preference.
* Audio device initialization order.
* Audio input stream lifecycle.
* Audio output device switching.
* Whether output device changes restart or invalidate microphone capture.
* Microphone capture resource ownership.
* Audio bus and capture effect initialization.
* Microphone test startup and shutdown.
* Calibration startup and shutdown.
* Recording station startup and shutdown.
* Normal network voice capture.
* Lobby-to-gameplay transitions.
* Device-change callbacks.
* Capture buffers containing only zero or near-zero samples.
* Microphone restart behavior.
* Device fallback behavior.
* Potential conflicts between multiple microphone consumers.

Pay particular attention to the attached logs.
When microphone preferences change, the subsequent capture-start messages sometimes report the opposite device category from the newly selected preference.
Determine whether this is:

* Incorrect diagnostic labeling.
* Stale saved settings.
* Incorrect initialization order.
* Actual use of the previous microphone device.
* Another lifecycle problem.

Do not assume which explanation is correct.
Verify that the selected microphone is actually applied before restarting capture.
A successful local microphone test followed by silent gameplay capture is not acceptable.
Correct confirmed implementation problems.
PRIORITY 03 — Audio device reliability requirements
Ensure that microphone and output device selection behave predictably.
Expected behavior:

* Selecting Default uses the appropriate Windows default device.
* Selecting a valid named microphone uses that microphone.
* Selecting a valid named output device routes playback to that device.
* Changing microphone selection applies immediately and safely.
* Changing output devices does not unexpectedly break microphone capture.
* Saved device preferences correspond to the actual active devices.
* Device changes do not create duplicate capture streams.
* Device changes do not leave stale capture resources.
* Local microphone testing does not break subsequent network transmission.
* Calibration does not break subsequent network transmission.
* Recorder usage does not break subsequent network transmission.
* Returning from Settings restores normal voice operation.
* Starting a match preserves functional microphone capture.
* Returning to the lobby preserves functional microphone capture.
* Leaving a session correctly releases session-specific audio resources.
* Rejoining or hosting a new session correctly initializes voice again.

If an explicitly selected device fails to initialize, provide a meaningful error and appropriate recovery or fallback.
Distinguish between a genuinely unavailable microphone and a working microphone that is simply receiving no speech.
Do not repeatedly restart a healthy microphone merely because the player is temporarily silent.
PRIORITY 04 — Verify the complete network voice pipeline
Once RTC membership and microphone reliability have been investigated, verify the complete real network audio pipeline.
The required pipeline is:

1. Physical microphone input.
2. Microphone capture.
3. Audio level measurement.
4. Voice activation or push-to-talk gating.
5. Outgoing audio submission.
6. EOS RTC room transmission.
7. Remote participant reception.
8. Incoming audio callbacks.
9. Participant identity mapping.
10. Audio buffering.
11. Remote playback routing.
12. Voice volume and mute processing.
13. Positional and acoustic processing where appropriate.
14. Audible output through the selected device.

Verify that:

* Both independent players join the same RTC room.
* Both players are recognized as voice participants.
* Actual non-silent audio is submitted.
* Audio reaches the other player.
* Incoming audio is assigned to the correct participant.
* Valid audio is played through the correct output device.
* Global lobby voice is not incorrectly subjected to proximity or acoustic obstruction.
* Nearby gameplay voice is audible.
* Voice activation functions correctly.
* Push-to-talk functions correctly.
* Microphone Off prevents outgoing transmission.
* Local microphone tests remain independent of network transmission.
* Existing local and administrative mute states are respected.

Do not treat successful EOS echo testing as proof of communication between two independent EOS players.
Do not treat successful outgoing audio submission as proof of remote reception.
Do not treat a nonzero received frame count as proof that incoming frames contain audible sound.
PRIORITY 05 — Improve diagnostic precision
Round 3 introduced useful F3 diagnostics and periodic voice logging.
Preserve and improve these diagnostics where necessary.
Clearly distinguish:

* Selected microphone preference.
* Actual active microphone.
* Selected output preference.
* Actual active output device.
* Microphone device availability.
* Microphone capture state.
* Microphone input level.
* Captured audio chunks.
* Captured chunks containing sound.
* Voice transmission mode.
* Transmission gating state.
* Outgoing frames submitted.
* Outgoing frames containing sound.
* Outgoing frames rejected.
* RTC connection state.
* RTC connection result or failure reason.
* Number of remote voice participants.
* Receive callback registration.
* Incoming audio frames.
* Incoming frames containing sound.
* Active remote playback streams.
* Audible playback routes.
* Actual output signal level.

Investigate whether more detailed EOS SDK logging can expose the actual RTC connection failure reason.
Make the diagnostic output useful for comparing host and client logs.
Ensure these diagnostics work in the standalone Windows build.
Do not log raw microphone audio, credentials, authentication tokens or unnecessary sensitive information.
Preserve streamer-safe lobby code privacy.
PRIORITY 06 — Previously validated functionality
The following areas have already passed human solo testing and must not regress:

* In-game chat visibility.
* Settings window dimensions.
* Automatic settings save feedback.
* Push-to-talk transmission indicator responding to T.
* Microphone Off mode.
* Local microphone testing.
* Recording station.
* Recording playback.
* Loop playback.
* Recording duration limit.
* Good recorded audio quality.
* Distance attenuation.
* Directional audio.
* Closed-door muffling.
* Open-door sound propagation.
* Corner propagation.
* Environmental acoustic obstruction.
* Metal and concrete footsteps.
* Existing interaction sounds.
* Player Stats & Management interface.
* Solo match restart.
* Solo return to lobby.

The automatic WASD, sprint and other gameplay tutorial hints have also been successfully removed.
Preserve their removal and the permanent CLAUDE.md requirement.
Do not introduce unrelated interface changes or features during this correction pass.
PRIORITY 07 — Testing strategy
Use the attached human playtest logs to guide focused investigation.
Where feasible, reproduce and validate actual EOS voice communication using two independently authenticated EOS identities.
Investigate whether a separate Windows user account or another appropriate development testing method can provide a second EOS identity.
Do not introduce additional external services, privileged credentials or paid dependencies without owner approval.
If two independent EOS identities remain unavailable, explicitly document that limitation.
Test as much of the real voice pipeline as possible.
Include focused tests for:

* Host RTC room initialization.
* Client RTC room initialization.
* RTC connection status handling.
* Failed RTC connection recovery.
* Actual retry behavior.
* Voice participant registration.
* Outgoing audio submission.
* Incoming audio callback handling.
* Remote participant identity mapping.
* Audio playback.
* Default microphone selection.
* Explicit named microphone selection.
* Output device switching.
* Microphone capture restart.
* Local microphone testing followed by normal gameplay.
* Calibration followed by normal gameplay.
* Recording station use followed by normal gameplay.
* Lobby-to-gameplay transitions.
* Return-to-lobby transitions.
* Session closure and recreation.

Preserve existing focused and automated tests.
Perform one proportionate final integration and regression pass after corrections.
Follow the existing three-attempt rule for unresolved implementation issues.
Do not falsely report that multiplayer voice has been fixed if only single-player EOS echo or local simulated voice tests have passed.
If the root cause cannot be fully confirmed, clearly explain what has been established, what remains uncertain and what diagnostic information the next human test must collect.
Avoid repeatedly publishing speculative fixes without obtaining new evidence.
DOCUMENTATION
Update:

* docs/batch03/STATUS.md
* docs/batch03/PLAYTEST.md
* Relevant communication documentation.
* Relevant networking documentation.
* Relevant audio documentation.
* Relevant troubleshooting and diagnostics documentation.

Record the confirmed findings from both human playtest logs.
Record the actual root cause if established.
Distinguish confirmed causes from hypotheses.
Preserve previously confirmed human test results.
All remaining two-computer multiplayer tests are suspended until basic voice communication works.
All tests requiring three or more real players remain deferred to Batch 06.
Do not mark unperformed or deferred human tests as passed.
ROUND 4 WINDOWS RELEASE
Follow the permanent CLAUDE.md distribution workflow.
After completing the investigation, corrections and focused testing:

1. Commit all changes to MFT-03-PG.
2. Push the branch to GitHub.
3. Export the standalone Windows build.
4. Verify all runtime dependencies.
5. Preserve the working EOS configuration.
6. Package the complete Windows ZIP.
7. Automatically publish the Batch 03 Round 4 GitHub prerelease.
8. Target the exact tested commit.
9. Mark Round 3 as superseded.
10. Preserve all previous release tags and development history.
11. Provide the updated downloadable release link.

Keep the repository private.
Do not commit privileged credentials, personal microphone recordings or unnecessary raw diagnostic logs.
FINAL REPORT
Provide a concise report containing:

* Findings from the desktop log.
* Findings from the laptop log.
* Confirmed RTC connection failure cause, if established.
* Confirmed microphone failure cause, if established.
* Implemented corrections.
* Actual tests performed.
* Actual test results.
* Remaining uncertainties.
* Known limitations.
* Decisions made without owner guidance.
* Updated Windows release link.
* Exact tested commit.
* Branch and push status.

Provide a short focused human retest procedure.
The next human test should initially verify only:

* Both computers connect to the same gameplay lobby.
* Both computers connect to the same EOS voice room.
* Both players appear as voice participants.
* Both players hear each other in the lobby.
* Both players hear each other when standing nearby in gameplay.
* Voice activation and push-to-talk work.
* Microphone capture remains functional after changing audio devices.

If voice still fails, provide precise instructions for obtaining the diagnostic evidence needed to isolate the remaining problem.
STOP CONDITIONS
Stop after publishing the corrected playtest build and reporting the results.
Do not create a pull request.
Do not merge into main.
Do not delete the development branch.
Do not start Batch 04.
Do not implement unrelated features.
Batch 03 remains blocked until the owner confirms successful real desktop-to-laptop voice communication.
The primary objective is reliable two-way player voice communication and reliable microphone capture, not merely passing simulated audio tests.

---

# Owner brief, 2026-12-03 — Batch 03 Round 5: Confirmed EOS SSL Certificate Failure

Attached: the laptop's round 4 voice self-test log (`godot laptop.log`, preserved outside the repository in `build/evidence/batch03-r4/`; not committed).

MFT — Batch 03 Round 5: Confirmed EOS SSL Certificate Failure
Continue on MFT-03-PG and follow CLAUDE.md.
The Round 4 investigation has successfully identified the immediate cause of the EOS voice connection failure.
I have attached the laptop's latest diagnostic log:
godot laptop.log
Preserve this log before running additional tests.
CONFIRMED HUMAN TEST RESULTS
Desktop EOS voice self-test: PASS.

* EOS authentication succeeds.
* Voice room connects.
* 150/150 synthetic audio frames accepted.
* Audio returns from Epic's voice server.
* Audible playback succeeds.

Laptop EOS voice self-test: FAIL.

* EOS authentication succeeds.
* Private test lobby creation succeeds.
* EOS initiates the RTC voice room connection.
* SSL certificate verification fails.
* WebSocket connection fails.
* Voice room never connects.

The laptop fails independently of the desktop and without requiring microphone input.
CONFIRMED ERROR
The laptop log repeatedly reports:
SSL error: unable to get local issuer certificate (preverify_ok=0;err=20;depth=2)
WebSocketConnectionError
WebSocket control channel error. Error="client connect failed"
ResultCode=[EOS_NoConnection]
Details=[Failed to initialize a websocket connection]
The affected EOS voice endpoint is:
signaling-service-prod.use1.live.rtcp.on.epicgames.com
The error occurs repeatedly during Epic's RTC connection attempts.
The laptop's clock is confirmed to be within five seconds of Epic's server time. Its different displayed time is due to its UTC-08:00 time zone.
Do not investigate clock synchronization as the primary cause.
IMPORTANT EXTERNAL FINDING
Another developer reported the exact same EOS voice certificate error:
https://forums.unrealengine.com/t/eos-sdk-missing-certificate-for-voice/2710680
The affected computers were missing:
Starfield Services Root Certificate Authority - G2
The developer reported that manually installing this certificate resolved voice connectivity.
However, upgrading EOS SDK versions alone did not resolve their problem, including testing SDK 1.19.0.3.
Additional relevant resources:
https://forums.unrealengine.com/t/rare-certificates-issues-on-eos-1-17-1-3/2858406
https://dev.epicgames.com/community/learning/knowledge-base/PWwWW/why-are-some-players-reporting-a-certificate-issue-when-connecting-to-epic-online-services
Investigate these reports and current official EOS documentation.
Do not assume that the exact missing certificate has already been confirmed on our laptop.
PRIORITY 01 — Identify the certificate dependency
Investigate:

* Exact EOS SDK version bundled with MFT.
* EOSG plugin version and SDK compatibility.
* EOS RTC certificate validation behavior.
* Windows trusted root certificate dependencies.
* AWS and Starfield certificate chains.
* Whether RTC uses the Windows certificate store or another trust store.
* Whether an outdated or incomplete certificate bundle is involved.
* Official EOS-supported solutions for freshly installed Windows computers.

Determine whether the reported Starfield G2 certificate issue explains our failure.
PRIORITY 02 — Find a secure distribution solution
MFT must be suitable for distribution to ordinary players.
The preferred solution should not require every player to manually troubleshoot their Windows certificates.
Investigate supported approaches, including:

* Compatible EOS SDK updates.
* Official EOS certificate initialization or provisioning mechanisms.
* Supported application-local certificate bundles.
* Official Windows certificate retrieval mechanisms.
* Appropriate installation prerequisites.
* Clear certificate failure detection and recovery instructions.

Prioritize supported, secure, maintainable solutions.
Do not:

* Disable SSL verification.
* Disable certificate validation.
* Ignore certificate errors.
* Install arbitrary or unverified certificates.
* Silently modify Windows trusted root certificates.
* Disable Windows Firewall.
* Require players to disable antivirus protection.
* Introduce insecure network connections.

Do not automatically change the developer computer's certificate store or Windows security settings without explicit owner approval.
If certificate installation is genuinely required, document the official source, verification method, security implications and required permissions before proceeding.
PRIORITY 03 — Certificate diagnostics
Provide a reliable diagnostic method that can determine whether the required certificate is present or trusted on an affected computer.
Prefer read-only diagnostics.
The exported Windows build should distinguish certificate verification failure from:

* General voice connection timeout.
* Firewall restrictions.
* Microphone failure.
* RTC room membership failure.
* Ordinary networking failure.

Preserve meaningful EOS certificate errors rather than allowing unrelated later warnings to replace the important failure reason.
Provide clear user-facing error messages.
PRIORITY 04 — Preserve validated functionality
Do not unnecessarily rewrite the microphone or voice architecture.
Preserve the Round 4 microphone lifecycle corrections.
Preserve all previously validated MFT functionality.
Investigate the previously documented acoustics script error if it can be corrected independently without introducing unrelated changes.
TESTING AND DISTRIBUTION
Perform focused testing of the identified solution.
Do not claim that the laptop certificate problem is resolved until the laptop passes the real EOS voice self-test.
If a supported application-side correction is available:

* Implement it.
* Perform focused tests.
* Perform one proportionate regression pass.
* Update relevant documentation.
* Commit and push to MFT-03-PG.
* Export the standalone Windows build.
* Verify dependencies.
* Automatically publish Round 5.
* Provide the release link and tested commit.

If no supported application-side correction can be established, stop and report the findings.
Provide the safest official procedure for diagnosing and correcting the affected laptop, together with a proposed long-term distribution strategy.
Do not publish another speculative build that provides no meaningful improvement.
Do not create a pull request.
Do not merge into main.
Do not start Batch 04.
Batch 03 remains blocked until reliable real two-computer voice communication is validated.
The objective is to resolve the confirmed certificate verification failure securely and establish a dependable distribution solution for future MFT-based games.
Report confirmed findings separately from assumptions and remaining uncertainties.

---

# Owner brief, 2026-12-03 — Batch 03 Final Corrections, Human Approval and Merge

MFT — Batch 03 Final Corrections, Human Approval and Merge
Continue working on MFT-03-PG.
Read and follow all permanent CLAUDE.md instructions.
Batch 03 Round 5 has successfully passed the owner's core human multiplayer playtest using two separate computers.
I approve Batch 03, subject to the final corrections and testing described below.
01 — Critical VOIP blocker resolved
The built-in certificate repair successfully resolved the laptop's EOS voice connection problem.
The owner confirmed:

* The laptop detected the certificate problem automatically.
* The game displayed an appropriate repair option.
* The repair requested explicit player consent.
* The repair successfully restored voice communication.
* No manual certificate installation was required.
* No PowerShell or CMD commands were required.
* No manual Windows Firewall configuration was required.
* Both computers successfully communicated through EOS voice.

Preserve the validated certificate repair mechanism and secure certificate verification.
02 — Confirmed human multiplayer playtest results
Record the following confirmed results:

* Desktop successfully hosted and laptop joined.
* Laptop successfully hosted and desktop joined.
* Global lobby voice works in both directions.
* In-game proximity voice works in both directions.
* Voice activation works on both computers.
* Push-to-talk works on both computers.
* Holding T permits voice transmission.
* Switching between voice activation and push-to-talk works.
* Switching microphone devices works.
* Default microphone selection works on both computers.
* Voice quality and perceived latency are acceptable.
* Distance-based voice attenuation works well.
* Whispering reduces hearing distance.
* Shouting increases hearing distance.
* Closed doors strongly muffle voices.
* Sound travels around corners.
* Intercom communication works.
* Global in-game text chat works.
* Individual incoming voice volume adjustment works.
* Local mute and unmute work in both directions.
* Host-controlled match restart works on both computers.
* Voice remains functional after restarting the match.
* Return Everyone to Lobby works.
* Global lobby voice resumes correctly.
* Starting another match works.
* Immediate host kick works.
* Voice works after reversing hosting roles.
* Application closure works.

Observed performance was approximately 144 FPS and 60 FPS across the two computers, with a reported ping of 33 ms.
Preserve all previously confirmed solo playtest results.
Do not mark individual tests that were not explicitly performed as human-passed.
03 — Final correction: Simplify the certificate repair interface
The existing certificate repair mechanism works correctly, but the player-facing interface is unnecessarily technical and visually cumbersome.
Improve the presentation without changing the validated repair mechanism.
Initial notification
Title:
Voice chat setup
Suggested text:
Voice chat requires a Windows security certificate that is currently missing. Allow Windows to retrieve the required certificate from Microsoft's trusted certificate service.
Actions:

* Enable Voice Chat
* Not Now

Keep the notification concise, readable and consistent with the existing neutral MFT interface.
Avoid displaying lengthy technical explanations in the normal lobby interface.
Successful repair
Title:
Voice chat ready
Suggested text:
The required security certificate is now available. Restart the game to enable voice communication.
Action:

* Restart Game

Failed repair
Provide:

* A concise explanation that voice chat setup could not be completed.
* Retry option.
* Continue Without Voice option.
* Optional technical details or troubleshooting information.

Keep detailed SSL, TLS, RTC, certificate chain and EOS diagnostic information in F3 and diagnostic logs.
Preserve:

* Explicit player consent.
* The existing Windows trusted certificate retrieval procedure.
* Full certificate validation.
* Secure network communication.
* The ability to play without voice communication.

Do not silently modify the Windows certificate store.
Do not disable certificate verification.
Do not modify Windows Firewall settings.
Do not describe the procedure as approving a game-specific certificate.
The objective is a cleaner player experience, not another rewrite of the certificate repair system.
04 — Final correction: FPS and ping visibility
Improve the top section of the F3 diagnostics overlay.
Display prominently:

* FPS.
* Ping in milliseconds.
* Packet loss, when available.

Place these measurements together at the top, immediately below the game version information.
Example:
FPS: 144 | Ping: 33 ms | Packet loss: 0%
Use actual measured values.
If a measurement is unavailable, display an appropriate unavailable status.
Preserve all existing technical diagnostics below this section.
Preserve streamer-safe lobby code privacy.
05 — Walkie-talkie demonstration
The owner successfully tested the intercoms but did not locate or test the paired radio demonstration.
Verify and document whether the radio demonstration is currently implemented and where its test devices are located.
Do not expand the radio implementation during this correction pass.
Do not add actual handheld walkie-talkies, inventory, equipment, batteries or game-specific radio mechanics.
The remote voice routing architecture has been human-validated through the intercoms.
Defer the radio demonstration's human testing to Batch 04.
Record this explicitly in STATUS.md, PLAYTEST.md and the relevant roadmap entry.
Do not mark the radio demonstration as human-passed.
This deferred test is not a Batch 03 merge blocker.
06 — Remaining human validation
The owner approves proceeding without another comprehensive Batch 03 human playtest.
Carry the following outstanding human checks into Batch 04:

* Paired radio communication demonstration.
* Host global mute and unmute.
* Administrative mute enforcement through remote communication devices.
* Kicked-player session exclusion.
* Explicit host End Session action.

The immediate host kick itself was successfully human-tested.
The attempted rejoin after being kicked was inconclusive because the match was already in progress and late joining is not implemented yet.
Preserve automated testing of all these systems.
All human tests requiring three or more players remain deferred to Batch 06, including:

* Vote-kick initiation and resolution.
* The 50% approval threshold.
* Tied votes.
* Multiple simultaneous speakers.
* Group moderation.
* Multi-player voice routing.
* Eight-player performance and stability.

Do not mark deferred human tests as passed.
07 — Focused testing and regression
Perform focused tests of the two final corrections:

1. Simplified certificate setup interface.
2. Prominent FPS, ping and packet loss diagnostics.

Verify that certificate repair functionality remains unchanged and secure.
Test the player-facing success, failure and cancellation states.
Do not modify trusted certificates on the developer computer solely to reproduce the missing-certificate condition.
Perform one proportionate final integration and regression pass.
Preserve all previously validated functionality from Batches 01, 02 and 03.
Review previously documented shutdown crashes, object cleanup warnings and other outstanding technical issues.
Do not silently remove unresolved issues from the documentation.
If any significant regression or implementation blocker remains, stop and report it before merging.
08 — Final documentation
Update:

* docs/batch03/STATUS.md
* docs/batch03/PLAYTEST.md
* Relevant categorized feature documentation.
* CLAUDE.md roadmap.

Record:

* Successful certificate repair on the laptop.
* Successful real two-computer EOS voice communication.
* Confirmed human playtest results.
* Final interface refinements.
* Remaining technical limitations.
* Outstanding checks deferred to Batch 04.
* Group testing deferred to Batch 06.

Keep automated results and human validation results separate.
Mark Batch 03 completed and human-approved.
09 — Final Windows release
Follow the mandatory CLAUDE.md distribution workflow.

* Commit the final corrections to MFT-03-PG.
* Push the branch to GitHub.
* Export the updated Windows standalone build.
* Verify runtime dependencies.
* Package the complete Windows ZIP.
* Publish Batch 03 Round 6 automatically.
* Target the exact tested commit.
* Mark Round 5 as superseded.
* Preserve previous release tags and development history.
* Provide the updated release link.

Keep the repository private.
Do not commit privileged credentials, personal recordings or unnecessary raw diagnostic logs.
10 — Final merge authorization
I explicitly approve Batch 03 and authorize creating the pull request and merging MFT-03-PG into main after the final corrections pass their focused tests and regression testing.
No additional comprehensive human playtest is required before merging.
Do not claim that the owner has human-tested the final interface corrections.
If significant regressions or unresolved implementation blockers are discovered, stop and report them before merging.
After merging:

* Preserve MFT-03-PG locally and on GitHub.
* Preserve all previous development branches.
* Preserve release tags.
* Verify that all Batch 03 changes are merged.
* Verify that no Batch 03 pull requests remain open.
* Switch to main.
* Pull the latest changes.
* Verify that local main matches origin/main.
* Verify that the working directory is clean.
* Verify that no unfinished merge, rebase or other Git operation remains.
* Confirm the permanent roadmap marks Batch 03 completed.

Do not force-push.
Do not discard unrelated changes.
11 — Final closure report
Provide a concise report containing:

* Final corrections.
* Confirmed human playtest results.
* Actual automated test results.
* Remaining limitations.
* Outstanding checks carried into Batch 04.
* Outstanding group tests carried into Batch 06.
* Final Windows prerelease link.
* Tested commit.
* Pull request link.
* Merge commit.
* Current branch.
* Clean and synchronized main confirmation.

Explicitly identify any decisions made without owner guidance.
Stop after completing Batch 03 closure.
Do not create MFT-04-PG.
Do not start Batch 04 implementation.
I will start a new Claude session and provide a separate Batch 04 development prompt.
