MFT — Batch 02: First-Person Controller & Interactive World
Developer: PG
Batch: 02
Branch: MFT-02-PG
PRIMARY OBJECTIVE
Transform the validated MFT multiplayer foundation into a complete, reusable physical first-person multiplayer sandbox.
At the end of this batch, up to eight players must be able to enter the same environment, move naturally, see their own bodies, observe synchronized character animations, interact with physical objects, open and close doors, operate light switches, use flashlights and hear positional environmental and movement sounds.
MFT remains a reusable multiplayer FPS template, not a finished game.
Prioritize functionality, reliability, modularity, performance, maintainability and ease of customization. All models, animations, sounds and interfaces should be simple functional placeholders that future developers can easily replace.
Do not introduce Mimic-specific gameplay or artistic direction.
DEVELOPMENT WORKFLOW
Read CLAUDE.md in its entirety before beginning. Follow all existing permanent development, Git, testing, documentation and distribution instructions.
Batch 01 has been human-tested, approved and merged into main.
Real EOS connectivity has been validated between two separate Windows computers, including public/private lobbies, lobby codes, text chat, ready-up, match transitions and independent player identities.
Preserve the validated networking foundation.
Execute all tasks sequentially without requesting approval between ordinary implementation tasks.
For each task:

1. Read relevant feature documentation and source files.
2. Implement the requested functionality.
3. Perform focused tests of the changed functionality and directly affected dependencies.
4. Correct relevant failures using the existing three-attempt rule.
5. Update relevant categorized documentation and batch status.
6. Commit the completed implementation.
7. Continue to the next task.

Closely related subtasks may be implemented together.
Do not perform complete regression testing between individual tasks. Minimize repeated file reading, unnecessary screenshots, verbose reports and redundant tests.
Perform one proportionate general integration and regression test at the end of the batch.
The owner will perform practical multiplayer testing using a desktop and a lower-performance laptop.
TASK 01 — Project preparation and branch creation

* Verify the MFT working directory.
* Verify the installed Godot executable and version.
* Verify that main is clean and synchronized with origin/main.
* Confirm that Batch 01 has been merged.
* Create MFT-02-PG from the latest main.
* Do not overwrite, reset or discard an existing branch.
* Preserve the existing EOS configuration and working integration.
* Save this prompt in docs/batch02/PROMPT.md.
* Create docs/batch02/STATUS.md containing the complete task checklist.

All Batch 02 changes must occur on MFT-02-PG.
Do not commit or push directly to main.
TASK 02 — Preserve and refine the permanent roadmap
Review the existing roadmap in CLAUDE.md and preserve the established batch organization.
The owner has also saved a roadmap screenshot in the project folder as a visual reference.
The current roadmap is:

* Batch 00 — Development Workflow: completed and merged.
* Batch 01 — Multiplayer Foundation & Lobby System: completed and merged.
* Batch 02 — First-Person Controller & Interactive World: current batch.
* Batch 03 — Communication & Administration.
* Batch 04 — Multiplayer Reliability & Recovery.
* Batch 05 — Complete Settings & Template Customization.
* Batch 06 — Final Validation & Template Release.

Incorporate the following refinements into permanent project documentation:
Batch 02
Full-body first-person character, visible hands and feet, replaceable humanoid rig, character animations, movement, stamina, cameras, physical interactions, synchronized physics, metal and concrete surface definitions, positional audio, gameplay noise events, lighting, shadows, basic flashlight, out-of-bounds recovery and a lightweight testing environment.
Batch 03
Global lobby voice, proximity voice, in-game text chat, microphone capture, voice activation as the default transmission mode, configurable push-to-talk, microphone gain, activation thresholds, microphone testing, individual voice volumes, muting and speaking indicators.
Include dynamic microphone intensity affecting proximity hearing range, subject to actual SDK capabilities.
Include reusable per-speaker audio processing, configurable communication channels, playback from arbitrary 3D locations and support for future interactive communication devices.
Implement environmental and voice sound occlusion around walls, corners and closed doors.
Implement player administration, immediate host kick, vote kick, match timer, restart, add-time and return-to-lobby controls.
Batch 04
Late joining, reconnection, three-minute reserved player slots, world state restoration, manual and automatic host migration, latency-based successor selection, gameplay authority transfer and previous-host reconnection.
Batch 05
Complete FPS settings, full keyboard/mouse rebinding, sensitivity, independent X/Y inversion, FOV, camera effects, graphics, shadows, resolution, display modes, low-spec presets, accessibility, UI customization and centralized developer configuration.
Batch 06
Eight-player validation, network stress testing, performance optimization, portability, complete documentation, independent template duplication, clean distribution and MFT 1.0.0 release.
Permanent template boundaries
Do not implement the following in MFT:

* Health systems.
* Damage systems.
* Combat.
* Weapons.
* Death mechanics.
* Enemy AI.
* Inventory systems.
* Character classes.
* Sanity or infection.
* Game-specific objectives or progression.
* Floating player nameplates.
* Manual object reset controls.
* Game-specific artistic direction.

Future games will define these systems independently.
Out-of-bounds recovery is a technical safety mechanism, not a death or health mechanic.
Maintain the existing requirement for automatic Windows ZIP packaging and GitHub prerelease publication at the end of every implementation batch.
Do not implement later batches prematurely.
TASK 03 — Review existing player and network architecture
Review the player, session, transport and authority systems implemented during Batch 01.
Identify existing functionality that can be extended instead of rewritten.
Preserve:

* EOS initialization and authentication.
* Persistent player identity.
* Lobby and session management.
* Public/private lobby discovery.
* Automatic lobby browser refresh.
* Text chat.
* Network compatibility.
* Diagnostics.
* Error handling and session cleanup.
* Clean Windows runtime dependency distribution.

Establish an appropriate architecture for responsive networked player movement and host-authoritative physical interactions.
Keep networking provider-specific implementation isolated.
Prepare for future reconnection and gameplay authority migration without implementing those systems now.
Document significant architectural decisions and limitations.
TASK 04 — Reusable full-body player scene
Create a reusable 3D humanoid player scene.
Use a lightweight placeholder humanoid rig and simple replaceable materials.
The player must have recognizable:

* Head.
* Torso.
* Arms.
* Hands.
* Legs.
* Feet.

In first-person view, the player must naturally see their hands and arms.
When looking down, the player must be able to see their own torso, legs and feet.
Do not implement a floating camera with disconnected arms as the complete character representation.
Use an appropriate combination of body visibility, camera positioning and optional first-person-specific meshes to prevent camera clipping.
The local player's head or face must not obstruct the first-person camera.
Other players must see the complete humanoid character.
The character must cast appropriate physical shadows, including a recognizable full-body shadow visible to the local player.
The character model, rig, animations and materials must be easily replaceable by future developers.
Do not add floating player nameplates.
TASK 05 — Core player movement
Implement responsive first-person movement with:

* Forward and backward movement.
* Strafing.
* Diagonal movement normalization.
* Mouse look.
* Independent horizontal and vertical camera rotation.
* Configurable mouse sensitivity.
* Configurable camera pitch limits.
* Smooth acceleration and deceleration.
* Gravity.
* Ground detection.
* Appropriate slope handling.
* Stair traversal.
* Player collision.
* Wall collision.

Prevent unintended movement through solid geometry.
Use centralized configurable movement parameters.
Suggested initial values, adjustable as needed:

* Walking speed: approximately 3.5 metres per second.
* Sprinting speed: approximately 6 metres per second.
* Crouching speed: approximately 1.5 metres per second.

These are starting values, not fixed requirements.
Prioritize responsive movement and stable physics over realistic simulation complexity.
TASK 06 — Sprinting, jumping and crouching
Implement sprinting with:

* Increased movement speed.
* Appropriate movement animation.
* Stamina consumption.
* Distinct footstep timing and intensity.
* Automatic return to walking when stamina is exhausted.

Implement jumping with:

* Configurable jump strength.
* Gravity.
* Grounded jump validation.
* Airborne state.
* Landing detection.
* Appropriate animation and audio events.

Implement crouching with:

* Reduced movement speed.
* Smooth camera height transition.
* Reduced collision height.
* Crouching movement animation.
* Reduced movement noise.
* Correct interaction with low-clearance geometry.

Prevent players from standing up while an obstacle blocks the required standing height.
Ensure movement states transition correctly without conflicting inputs or invalid collision shapes.
TASK 07 — Character animations and physical presence
Implement functional replaceable animations or procedural placeholder animation systems for:

* Idle.
* Subtle idle breathing.
* Walking.
* Running.
* Crouching.
* Crouch walking.
* Jumping.
* Landing.
* Turning.
* Reaching toward an interactable object.
* Holding an object.
* Dropping an object.
* Throwing an object.

The first-person player should see natural arm movement while walking or running.
When carrying the beach ball, position the hands appropriately around the object.
Other players must see recognizable movement and interaction states rather than a rigid character sliding across the floor.
Use a maintainable animation architecture that future developers can replace with custom models and animation assets.
Avoid excessive time spent on visual refinement.
TASK 08 — First-person and third-person camera systems
Implement a configurable first-person camera and optional third-person camera.
Support switching between them through a dedicated input action.
First-person features:

* Visible hands and arms.
* Visible torso, legs and feet when looking down.
* Subtle hand sway responding to mouse movement.
* Walking camera bob.
* More pronounced sprinting movement.
* Smooth crouch transitions.
* Subtle landing feedback.
* Configurable field of view infrastructure.

Third-person features:

* Follow camera.
* Configurable camera distance.
* Smooth transitions.
* Camera collision with walls and solid objects.
* Complete visible player model.

Prevent unnecessary camera clipping, severe shaking and uncomfortable motion.
Keep hand sway, camera bob, breathing and landing effects independently configurable so they can later be adjusted or disabled through Batch 05 settings.
Camera perspective and visual effects are local player preferences and must not unnecessarily affect authoritative gameplay state.
TASK 09 — Stamina system
Implement a reusable stamina component.
Support:

* Configurable maximum stamina.
* Sprint stamina consumption.
* Regeneration rate.
* Regeneration delay.
* Exhaustion.
* Minimum stamina requirement to resume sprinting.
* Optional jump stamina consumption.

Suggested initial values:

* Maximum stamina: 100.
* Sprint consumption: 15 per second.
* Regeneration: 12 per second.

Use reasonable configurable defaults for remaining parameters.
At zero stamina, the player must stop sprinting but remain capable of normal movement.
Stamina must remain within valid limits.
Ensure appropriate authoritative validation of stamina-dependent gameplay.
Keep stamina independent of health, damage or death mechanics.
TASK 10 — Basic gameplay HUD
Create a deliberately bland, reusable HUD using the existing centralized UI theme.
Include:

* Functional stamina bar.
* Simple crosshair.
* Contextual interaction prompt.
* Existing diagnostic overlay access.

The stamina bar must accurately reflect the current player stamina.
The crosshair and interaction prompts must remain visible and readable at different resolutions.
Keep the HUD modular and easy to replace.
Do not add:

* Health bars.
* Damage indicators.
* Inventory slots.
* Weapon indicators.
* Sanity indicators.
* Game-specific objective tracking.

Maintain grayscale, square, functional styling.
TASK 11 — Multiplayer movement synchronization
Implement responsive multiplayer character synchronization.
Synchronize relevant:

* Position.
* Body orientation.
* Head orientation.
* Movement velocity.
* Walking state.
* Sprinting state.
* Crouching state.
* Jumping and airborne states.
* Landing.
* Relevant animation states.
* Held object state.
* Interaction events.

Use appropriate interpolation and network correction to minimize visible jitter.
Avoid transmitting unnecessary cosmetic information every frame.
Ensure the local player remains responsive without waiting for a full network round trip for every movement input.
Maintain appropriate host authority and validation of important gameplay actions.
Prevent unauthorized peers from controlling another player's character.
Handle player removal and session cleanup without leaving stale characters.
Test using multiple independently authenticated clients where feasible.
Do not implement host migration or reconnection yet.
TASK 12 — Spawn management and out-of-bounds recovery
Create a reusable spawn management system supporting eight player spawn points.
Assign valid spawn positions without unnecessary player overlap.
Implement authoritative out-of-bounds detection.
If a player falls below the map or reaches an invalid out-of-bounds position:

1. Detect the invalid position.
2. Safely release any held physical object according to the object ownership rules.
3. Return the player to their assigned valid spawn position, or an appropriate fallback spawn if necessary.
4. Reset movement velocity.
5. Reset invalid transient movement states.
6. Synchronize the corrected position across all connected peers.
7. Allow the player to continue normally.

Ensure the recovery mechanism cannot repeatedly trap the player in an invalid position.
Do not introduce health loss, death, damage, a death screen or a respawn countdown.
This is purely a reusable technical recovery mechanism.
TASK 13 — Reusable interaction system
Create a reusable interaction interface suitable for future games.
Support:

* Crosshair-based interaction detection.
* Configurable interaction distance.
* Valid line-of-sight checking.
* Contextual interaction prompts.
* Interact input action.
* Appropriate interaction state validation.
* Host validation for networked gameplay interactions.

Players should not be able to interact with objects through solid walls or from unreasonable distances.
Create reusable interactable scenes and components rather than hard-coding interaction logic into the test map.
The system must support future extensions such as terminals, switches, doors, equipment and other game-specific interactables.
Do not implement inventory or mission systems.
TASK 14 — Physical object ownership
Implement reusable authoritative networked physical object ownership.
The system must support:

* Available objects.
* Pickup requests.
* Exclusive holding ownership.
* Object carrying.
* Dropping.
* Throwing.
* Authoritative physics state.
* Ownership release.
* Safe cleanup when the holder disconnects or leaves.

Only one player may successfully acquire the same object at a time.
Resolve simultaneous pickup attempts consistently.
Validate interaction distance, ownership and requested actions.
Prevent unauthorized clients from manipulating objects held by another player.
Establish serializable object identity and state suitable for future world restoration.
TASK 15 — Networked beach ball
Create a simple lightweight beach ball as the primary physical object demonstration.
Implement:

* Picking up the ball.
* Carrying it in front of the character.
* Visible hand positioning.
* Dropping it naturally under gravity.
* Throwing it in the aimed direction.
* Configurable throwing force.
* Bouncing.
* Rolling.
* Collision with appropriate world geometry.
* Safe physical interaction with player collision.
* Synchronized movement and orientation.

The ball must appear consistently across connected clients.
Use appropriate interpolation or authoritative corrections to minimize visual instability.
The beach ball should produce recognizable physical sounds when picked up, dropped, thrown or colliding with surfaces.
Scale impact sounds appropriately with impact strength and prevent excessive repeated sounds from resting collisions.
If the holder leaves or disconnects, release the object safely.
Do not implement damage from ball impacts.
Do not add a manual reset button.
The ball remains where players leave it during the match.
TASK 16 — Reusable doors
Implement reusable interactive doors.
Include:

* Opening and closing.
* Configurable movement speed.
* Open and closed states.
* Smooth door movement.
* Appropriate collision changes.
* Interaction prompts.
* Distinct opening and closing sounds.
* Network synchronization.
* Authoritative interaction validation.

Use a simple placeholder door design.
The door system must be reusable in different rooms and future maps.
Ensure doors cannot easily trap players inside solid collision geometry while closing.
Expose the door's current state and physical obstruction so Batch 03 can use it for sound occlusion.
Do not implement locks, security credentials, hacking or game-specific access systems.
TASK 17 — Light switches and environmental lighting
Implement reusable physical light switches.
A player must be able to approach a switch and interact with it.
The switch should:

* Toggle its assigned light or group of lights.
* Play a simple clicking sound.
* Provide appropriate interaction feedback.
* Synchronize its state across players.
* Preserve authoritative light state.

Create a test room with a controllable ceiling light.
Include at least one additional directional or spotlight source for shadow testing.
Lights and switches must be easy to place and configure in future maps.
Do not implement power grids, electrical repair tasks, blackouts or game-specific lighting progression.
TASK 18 — Dynamic shadows
Implement and verify functional real-time shadows using the existing Godot renderer.
Verify that:

* Players cast shadows.
* The local player's body casts an appropriate shadow.
* Moving players produce changing shadows.
* The beach ball casts a physical shadow.
* Moving the ball changes its shadow.
* Opening and closing doors appropriately affects light obstruction.
* Turning a light off removes the associated illumination.
* Walls prevent unintended direct illumination of adjacent rooms.

Use reasonable lightweight lighting settings suitable for the testing environment.
Do not change the renderer without explicit approval.
Expose appropriate configuration infrastructure for future shadow quality and performance settings in Batch 05.
TASK 19 — Reusable player flashlight
Implement a basic toggleable player flashlight.
Requirements:

* Dedicated input action.
* Directional light beam.
* Orientation follows the player's aim.
* Appropriate wall and object obstruction.
* Dynamic shadow support where appropriate.
* Synchronized activation state.
* Synchronized relevant orientation.
* Other players can see the emitted light.
* Simple activation/deactivation sound.

The flashlight should demonstrate a reusable synchronized moving light source.
Do not implement batteries, inventory requirements, enemy interactions or sanity effects.
Keep flashlight parameters configurable by future developers.
TASK 20 — Expandable physical surface system
Implement an extensible surface definition architecture.
Create two initial surface types:

* Metal.
* Concrete.

Place both actual floor types in the testing environment.
The player controller must automatically detect the current surface and use the corresponding sound and gameplay noise definitions.
Surface definitions should support:

* Surface identifier.
* Footstep sound variations.
* Jump/landing sound references where appropriate.
* Object impact sound references.
* Audio intensity modifiers.
* Gameplay noise intensity modifiers.
* Optional appropriate physical material properties.

Use a centralized resource-based or similarly maintainable configuration.
Future developers must be able to add surfaces such as wood, carpet, grass, gravel or water without rewriting the player controller.
Do not hard-code surface-specific behavior throughout unrelated systems.
Handle unknown surfaces with a reasonable fallback.
TASK 21 — Generate original movement sounds
Generate simple original placeholder audio assets.
Include distinct variations for:

* Walking footsteps on metal.
* Walking footsteps on concrete.
* Sprinting footsteps.
* Crouching footsteps.
* Jumping.
* Landing.

Use appropriate pitch, cadence and volume differences.
Walking and running must sound noticeably different.
Crouching must be substantially quieter than walking.
Sprinting must produce louder and more frequent footsteps than walking.
A stationary player must not continuously generate footstep sounds.
Generate enough variations to avoid obviously repetitive playback.
Synchronize footstep timing appropriately with movement or animation events.
Keep sound assets lightweight and easily replaceable.
Preserve or extend the audio organization established in Batch 01.
Document any audio generation scripts or procedures used.
Do not spend excessive time producing polished sound design.
TASK 22 — Generate original interaction sounds
Generate simple original placeholder audio for:

* Door opening.
* Door closing.
* Light switch clicking.
* Flashlight activation and deactivation.
* Beach ball pickup.
* Beach ball dropping.
* Beach ball throwing.
* Beach ball bouncing and impacts.
* Generic physical interactions.

Use distinguishable impact sounds for metal and concrete where applicable.
Maintain the existing menu music, menu sounds and audio buses from Batch 01.
Do not replace functioning audio infrastructure unnecessarily.
TASK 23 — Positional environmental audio
Implement reusable 3D positional playback for player movement, physical interactions and environmental sound sources.
Sounds must originate from their actual world positions.
For example:

* Footsteps originate from the moving player.
* Ball impacts originate from the ball's collision position.
* Door sounds originate from the door.
* Switch sounds originate from the switch.

Use configurable distance attenuation and hearing ranges.
Other players must hear appropriate positional sounds generated by remote characters and objects.
Prevent duplicate playback caused by local prediction and synchronized network events triggering the same sound.
Respect existing Master, Effects and Ambience volume controls.
Create a simple environmental test sound emitter suitable for testing positional audio and future sound occlusion.
Advanced wall, corner and door sound occlusion will be implemented during Batch 03.
TASK 24 — Reusable gameplay noise infrastructure
Separate audible audio playback from gameplay noise generation.
Create a reusable gameplay noise event system that future AI systems can consume.
Relevant noise events should provide:

* Source position.
* Source player or object identity.
* Noise category.
* Intensity.
* Relevant timestamp.
* Surface information where applicable.

Generate appropriate gameplay noise from:

* Crouch walking.
* Walking.
* Sprinting.
* Jumping.
* Landing.
* Opening and closing doors.
* Object impacts.
* Other relevant physical interactions.

Suggested relative starting intensities:

* Standing still: 0%.
* Crouch walking: 20%.
* Walking: 50%.
* Sprinting: 100%.
* Landing: approximately 80%.

These are configurable starting values, not fixed gameplay balancing requirements.
Keep audible playback intensity and gameplay noise intensity independently configurable.
Changing personal volume, muting audio or changing the output device must not alter gameplay noise detectability.
Ensure relevant gameplay noise events are available to the authoritative system.
Do not implement AI listeners, enemy behavior or Mimic-specific mechanics.
Voice-generated noise will be integrated in Batch 03.
TASK 25 — Centralized input actions
Use Godot's Input Map and the existing settings architecture.
Establish centralized input actions using the following proposed defaults:

* Move forward: W.
* Move backward: S.
* Move left: A.
* Move right: D.
* Look: Mouse.
* Sprint: Left Shift.
* Crouch: Left Ctrl.
* Jump: Space.
* Interact/pick up: E.
* Throw held object: Left mouse button.
* Drop held object: G.
* Flashlight: F.
* Toggle first-person/third-person: V.
* Open/send text chat: Enter.
* Push-to-talk: T.
* Pause/cancel: Escape.
* Diagnostics: F3.

Preserve existing validated input actions where applicable.
Avoid hard-coded physical keys throughout unrelated gameplay systems.
Prepare the architecture for complete remapping in Batch 05.
Reserve the text chat and push-to-talk actions for Batch 03 integration.
Do not implement actual microphone capture or voice transmission in this batch.
Do not create nonfunctional voice settings or pretend voice communication is available.
TASK 26 — Input handling and existing gameplay menus
Integrate the player controller with the existing session and menu interfaces.
When opening the Escape menu:

* Release the mouse cursor.
* Disable local character movement and camera input.
* Prevent unwanted interactions.
* Prevent unwanted throwing or dropping.
* Preserve the ability to resume.
* Keep the lobby code visible and copyable.
* Preserve settings access.
* Preserve leave-match and exit-game functionality.

The multiplayer world must continue running while an individual player uses a menu.
Ensure the other connected players can continue moving and interacting.
Prepare input focus handling so text entry disables relevant gameplay shortcuts when in-game chat is completed in Batch 03.
Avoid stuck movement inputs when transitioning between gameplay, menus and text fields.
Preserve the existing confirmation dialogs, cancellation paths and cleanup behavior.
TASK 27 — Lightweight multiplayer testing map
Replace or expand the existing placeholder room into a compact, functional testing environment.
Use simple geometry, neutral materials and clearly identifiable test areas.
Do not create a detailed artistic environment or a spaceship-specific map.
Include:
Main arena

* Eight valid player spawn points.
* Enough space for players to move, sprint and test interactions.
* A beach ball.
* Metal floor section.
* Concrete floor section.
* Clearly distinguishable floor transitions.

Movement testing area

* Jumping obstacles.
* Stairs.
* Appropriate slope geometry.
* Low-clearance crouching area.
* Geometry that prevents standing while underneath it.

Interaction testing area

* Readable wall sign.
* Interactive door.
* Light switch.
* Beach ball interaction space.

Lighting testing area

* Controllable ceiling light.
* Additional directional or spotlight source.
* Objects and geometry that cast clear shadows.
* Dark room.
* Suitable space for flashlight testing.

Sound testing area

* Environmental positional sound emitter.
* Separate rooms.
* Solid walls.
* L-shaped corridor.
* Doors connecting appropriate spaces.
* Clear opportunities for testing distance attenuation now and sound occlusion in Batch 03.

Out-of-bounds recovery testing area
Provide a simple controlled location where a player can intentionally leave valid map boundaries and verify automatic return to their assigned spawn position.
Avoid unnecessarily exposing ordinary gameplay routes to accidental falls.
The testing map must remain lightweight enough for practical testing on the owner's lower-performance laptop.
Use modular scenes so future developers can remove the entire test map without losing the underlying reusable systems.
TASK 28 — Readable signs and test instructions
Create a reusable readable sign interaction.
The player should be able to approach a sign and interact to display its readable text.
Use a simple neutral interface.
Provide brief instructions in the testing environment describing relevant controls and available test mechanics.
Keep signs independent of the player controller and suitable for future games.
Do not implement story, quest or objective systems.
TASK 29 — Serializable player and world state
Ensure the systems implemented during Batch 02 expose maintainable serializable state suitable for later multiplayer recovery.
Relevant state includes:

* Stable player identity.
* Player position and orientation.
* Movement state.
* Stamina.
* Assigned spawn.
* Held object identity.
* Object ownership.
* Object position and orientation.
* Relevant object velocity.
* Door state.
* Light state.
* Flashlight state.

Keep local cosmetic preferences separate from authoritative gameplay state.
Use appropriate stable object identifiers rather than relying solely on temporary node references.
Prepare for Batch 04 without implementing reconnection, late joining or host migration.
Document state ownership and restoration entry points.
TASK 30 — Categorized implementation documentation
Maintain relevant feature documentation throughout implementation.
Update or create appropriate categories, respecting the existing documentation structure:

* docs/features/README.md
* docs/features/player.md
* docs/features/controls.md
* docs/features/interactions.md
* docs/features/audio.md
* docs/features/networking.md
* docs/features/sessions.md
* docs/features/settings_ui.md
* docs/features/testing_diagnostics.md

Create additional categories only when genuinely useful.
Document:

* Player scene architecture.
* Character rig and animation replacement procedure.
* First-person body visibility implementation.
* Movement configuration.
* Stamina configuration.
* Camera configuration.
* Input actions.
* Networked movement and authority.
* Physical object ownership.
* Adding reusable interactable objects.
* Adding doors and light switches.
* Adding or replacing flashlights.
* Adding new physical surfaces.
* Replacing generated sounds.
* Gameplay noise event interfaces.
* Testing map structure.
* Out-of-bounds recovery.
* Serializable player and world state.
* Relevant limitations and failed approaches.
* Targeted testing commands.

Keep documentation accurate, consolidated and concise.
Update relevant feature documentation alongside implementation rather than reconstructing everything at the end.
TASK 31 — Final integration and regression testing
After completing the implementation tasks, perform one proportionate general integration and regression test.
Verify all feasible Batch 02 acceptance requirements.
Include targeted verification of:

* Movement and collision.
* First-person body visibility.
* Character animation states.
* Camera transitions.
* Crouching obstruction handling.
* Stamina consumption and regeneration.
* Multiplayer movement synchronization.
* Spawn management.
* Out-of-bounds recovery.
* Physical object ownership.
* Simultaneous pickup handling.
* Drop and throw behavior.
* Door synchronization.
* Light synchronization.
* Flashlight synchronization.
* Metal/concrete surface detection.
* Footstep and interaction sounds.
* Gameplay noise events.
* Input handling while menus are open.
* Session cleanup.

Also verify that Batch 01's existing EOS authentication, lobby creation, discovery, joining, chat, readiness and match transitions have not regressed.
Use multiple independently authenticated clients where feasible.
Correct discovered implementation errors with targeted retesting.
Follow the permanent three-attempt rule.
Do not claim unperformed tests passed.
Do not substitute compilation checks for actual multiplayer functionality verification.
TASK 32 — Human multiplayer playtest checklist
Create docs/batch02/PLAYTEST.md containing concise, practical testing instructions.
The owner will use a desktop and laptop.
Include instructions and expected results for testing:
Connection and existing functionality

* Both computers authenticate successfully.
* Both computers can host and join.
* Existing lobby chat and ready-up still function.
* Both players enter the testing environment.

Player controller

* Walking and strafing.
* Sprinting.
* Jumping.
* Crouching.
* Stair traversal.
* Slope handling.
* Wall and player collision.
* Crouch obstruction detection.
* Visible first-person hands and arms.
* Visible torso, legs and feet when looking down.
* First-person/third-person switching.
* Camera collision.
* Stamina consumption and recovery.

Multiplayer character synchronization

* Both players see each other's movement.
* Walking, sprinting and crouching animations synchronize.
* Jumping and landing synchronize.
* Character orientation synchronizes.
* Movement remains reasonably smooth.

Beach ball and interactions

* Pick up and carry.
* Visible holding pose.
* Drop the ball.
* Throw the ball.
* Bounce and roll.
* Both players observe consistent ball positions.
* Simultaneous pickup attempts.
* Disconnect or leave while holding the ball.
* Readable sign.
* Door opening and closing.
* Light switch operation.

Lighting

* Both players see matching light states.
* Dynamic player shadows.
* Dynamic beach ball shadows.
* Wall and door light obstruction.
* Flashlight activation.
* Remote flashlight visibility.
* Flashlight orientation.

Audio

* Metal footsteps.
* Concrete footsteps.
* Audible distinction between walking, sprinting and crouching.
* Jumping and landing sounds.
* Ball sounds.
* Door sounds.
* Switch sounds.
* Positional environmental audio.
* Appropriate sound distance attenuation.
* No obvious duplicate sound playback.

Recovery and menus

* Out-of-bounds recovery to a valid spawn.
* Correct synchronized recovered position.
* Escape menu releases mouse cursor.
* Character input is disabled while using menus.
* Other players continue moving.
* Copy lobby code.
* Resume gameplay.
* Leave match.
* Exit game.
* Repeated host/join cycles.

Provide a concise method for reporting bugs and retrieving relevant diagnostics.
Record automated tests separately from outstanding human tests.
TASK 33 — Windows export and automatic GitHub prerelease
Follow the mandatory playtest release workflow established in CLAUDE.md.
After implementation, focused testing, final regression and necessary corrections:

1. Commit all completed changes to MFT-02-PG.
2. Push MFT-02-PG to GitHub.
3. Generate an up-to-date standalone Windows build.
4. Preserve the working EOS client configuration.
5. Preserve all required EOSG and Microsoft Visual C++ runtime dependencies established during Batch 01.
6. Verify that the build does not depend on developer-only software or files.
7. Package the complete standalone build into a ZIP.
8. Verify the ZIP contents and runtime dependencies.
9. Create a private-repository GitHub prerelease targeting the exact tested commit.
10. Attach the Windows ZIP.
11. Provide the owner with the GitHub release page link.

Use consistent batch-specific versioning and release naming.
Advance the application and network protocol versions as appropriate, ensuring incompatible builds cannot accidentally join each other.
Do not expose original developer credentials, authentication tokens or privileged credentials.
Never commit the owner's credential configuration or generated build artifacts.
The owner must be able to download the ZIP on both computers and test without manually requesting release packaging.
If later human testing reveals problems, correct them on MFT-02-PG and publish an updated playtest prerelease.
TASK 34 — Batch completion report
Provide a concise final report containing:

* Completed tasks.
* Incomplete or blocked tasks.
* Technical decisions.
* Tests actually performed.
* Test results.
* Outstanding human playtests.
* Known limitations.
* Player configuration locations.
* Camera and stamina configuration locations.
* Surface and audio configuration locations.
* Windows build location.
* GitHub prerelease link.
* Latest tested commit.
* Branch and push status.
* Relevant documentation locations.

Stop and wait for human playtest approval.
Do not create a pull request.
Do not merge into main without explicit authorization.
Do not delete the development branch.
Do not start Batch 03.
GLOBAL CONSTRAINTS

* Follow CLAUDE.md.
* Preserve all validated Batch 01 functionality.
* All implementation changes occur on MFT-02-PG.
* Never commit directly to main.
* Never discard unrelated user changes.
* Never expose EOS credentials.
* Do not unnecessarily replace the existing renderer or EOS integration.
* No unnecessary refactoring.
* No repeated complete regression tests between tasks.
* No unnecessary screenshots.
* No artistic polish.
* No floating player nameplates.
* No manual object reset controls.
* No health, damage, combat, weapons or death system.
* No inventory system.
* No enemy AI.
* No sanity or infection systems.
* No Mimic-specific gameplay.
* No actual voice communication implementation until Batch 03.
* No advanced audio occlusion implementation until Batch 03.
* No late joining, reconnection or host migration implementation until Batch 04.
* No complete settings interface expansion until Batch 05.
* No false claims about test results.
* Automatically publish the downloadable human playtest prerelease before handoff.

The objective is a complete, lightweight, reusable physical multiplayer first-person foundation that future games can extend without rewriting movement, cameras, animations, physics, interactions, surface detection, audio or lighting systems.


---

# Owner brief, 2026-12-03 — Batch 02 Human Playtest Approval and Final Corrections

MFT — Batch 02 Human Playtest Approval and Final Corrections
I have completed real multiplayer human playtesting between my desktop and laptop using the Batch 02 standalone Windows prerelease.
I approve the core functionality of Batch 02. Complete the following corrections before finalizing and merging the batch.
Continue working on MFT-02-PG. Follow all permanent CLAUDE.md instructions.
CONFIRMED HUMAN PLAYTEST RESULTS
The following functionality has been successfully tested:

* Standalone Windows build works on both computers.
* Player names persist between launches.
* Both desktop and laptop can host public multiplayer matches.
* Both computers can join each other's public matches.
* Real EOS multiplayer connectivity works.
* Character movement synchronization works.
* Walking, sprinting, jumping and crouching work well.
* Ascending stairs works well.
* Crouching through the tunnel works.
* First-person hands and legs are visible and acceptable for the template.
* First-person and third-person camera switching works on both computers.
* Stamina depletion and regeneration work.
* Beach ball pickup, carrying, dropping, throwing and bouncing work.
* Throwing responsiveness is acceptable.
* Both players attempted to pick up the same beach ball simultaneously on two occasions. Only one player acquired ownership each time.
* When a non-host player leaves while holding the beach ball, the ball drops correctly.
* Door operation and synchronization work.
* Doors correctly refuse to close when a player obstructs the doorway.
* Light switches and synchronization work.
* Dynamic shadows work.
* Flashlights work on both computers.
* Footstep surface detection works.
* Crouching, walking and sprinting produce distinguishable sound intensities.
* Sound attenuation over distance works.
* Readable signs work.
* Automatic out-of-bounds recovery works.
* The multiplayer world continues running while the Escape menu is open.

Performance observations:

* Desktop: 144 FPS, approximately 50 ms ping.
* Laptop: 60 FPS, approximately 39 ms ping.
* Both performance results are acceptable on the tested hardware.

Record these results accurately in STATUS.md and PLAYTEST.md.
Do not mark tests that were not explicitly confirmed as passed.
CORRECTION 01 — Smooth stair descent
Ascending stairs works correctly, but walking downstairs causes the character to repeatedly fall or bounce down individual steps.
Investigate and correct downward ground snapping, step-down handling or the equivalent movement logic.
Expected behavior:

* Smoothly walk down stairs.
* Maintain appropriate ground contact.
* Avoid repeated airborne and landing states during normal stair descent.
* Avoid unnecessary landing sounds on every step.
* Preserve normal jumping and falling.
* Preserve stair ascent, slope handling and multiplayer synchronization.

Perform focused movement regression tests.
CORRECTION 02 — Fully illuminated and completely dark rooms
The existing lighting room remains too visible when both lights are switched off.
Correct the lighting implementation so that the template can demonstrate complete environmental darkness.
Investigate:

* Ambient environmental lighting.
* Sky illumination.
* Indirect illumination.
* Exposure settings.
* Emissive materials.
* Light leakage through walls and doors.
* Other unintended illumination sources.

The lighting test room must demonstrate the following conditions:

1. All lights on: the room is fully illuminated and comfortably visible.
2. One light on: partial illumination with appropriate shadows.
3. All lights off, door closed and all flashlights off: the environment is completely dark.
4. All lights off and flashlight on: only the flashlight illuminates the environment.
5. Opening the door may allow appropriate external illumination into the room.

Add or reposition ceiling lights if necessary to properly illuminate the entire room when switched on.
The HUD must remain readable in darkness.
Do not simulate darkness using a black UI overlay. Implement actual environmental lighting behavior.
Preserve dynamic shadows, synchronized light states and flashlight functionality.
Keep the solution reusable for future games.
CORRECTION 03 — Third-person camera wall clipping
Human testing identified an asymmetric camera clipping issue.
When standing with the left shoulder against a wall and rotating the camera, the wall generally blocks the camera correctly.
When standing with the right shoulder against a wall and rotating the camera, certain angles allow the camera to see through or inside the wall.
Investigate third-person camera collision, camera near-plane clipping, collision margins and camera offsets.
Correct the issue for:

* Left-side wall proximity.
* Right-side wall proximity.
* Rotating against walls.
* Interior and exterior corners.
* Closed doors.
* Low ceilings.
* Other solid environmental geometry.

The third-person camera must not allow players to see through solid walls.
Preserve normal camera movement and first-person/third-person transitions.
Perform focused tests on both sides of the character and at multiple camera angles.
CORRECTION 04 — Private lobby P2P connection failure
During human testing:

* Laptop created a private lobby.
* Desktop attempted to join using the lobby code.
* The connection failed with a message indicating that a peer-to-peer connection could not be established and the host timed out.
* Retrying did not resolve the issue.
* Subsequent public lobby hosting initially appeared unreliable.
* After reopening the game, the laptop hosted a public lobby.
* The desktop discovered the lobby after manually refreshing.
* The desktop successfully joined and the multiplayer match worked normally.
* A Windows network access permission prompt appeared during the successful public connection and was accepted.

Private lobby joining by code worked during Batch 01 human testing.
Investigate this as a possible regression.
Review:

* Private lobby creation.
* Lobby-code resolution.
* EOS P2P connection establishment.
* Host/client handshake.
* Timeout handling.
* Connection state cleanup after failed attempts.
* Lobby cleanup after connection failures.
* Windows network permission interactions where relevant.
* Differences between public and private lobby connection paths.

Do not assume that the Windows permission prompt was definitively the cause.
Do not unnecessarily rewrite the existing validated EOS integration.
Preserve clear error messages and recovery paths.
Perform all feasible targeted tests. If two independent EOS identities are required to reproduce or verify the issue, explicitly document the outstanding human test.
CORRECTION 05 — Automatic lobby browser refresh
During human testing, the desktop did not discover the laptop's public lobby until the Refresh button was manually pressed.
Batch 01 already implemented:

* Automatic search when opening Join Game.
* Periodic automatic refresh approximately every five seconds.
* Prevention of overlapping search requests.
* Search backoff after errors.
* Automatic search cancellation when leaving the browser.

Verify that these features remain functional.
Investigate whether the observed behavior was caused by an actual regression, EOS indexing delay, failed connection cleanup or another condition.
Restore or correct the implementation only where necessary.
Retain the manual Refresh button.
Do not introduce excessive search requests.
CORRECTION 06 — Streamer-safe lobby code privacy
Lobby codes must not be unnecessarily exposed to viewers while a player is streaming or recording gameplay.
Currently, the lobby creation system message displays the lobby code in chat, and the code is visible at the top of the lobby interface.
Implement the following behavior:

* Hide lobby codes by default.
* Display a masked representation instead of the actual code.
* Provide a Show Code / Hide Code toggle.
* Retain the Copy Code button.
* Copy Code must copy the actual code even while it is hidden.
* Copy confirmation must not reveal the actual code.
* Remove the actual lobby code from lobby creation chat messages.
* Use a neutral message such as "Private lobby created" instead.
* Apply consistent code privacy behavior to public and private lobbies.
* Apply the same privacy behavior in the in-game Escape menu.
* Reset code visibility to hidden when entering a new lobby or opening a new session.
* Do not expose lobby codes through unnecessary on-screen notifications or error messages.

Ensure that copying and revealing the code remain straightforward.
The default experience should be streamer-safe without requiring a separate streamer mode.
Document this as a permanent reusable interface requirement.
BATCH 03 REQUIREMENT — Sound occlusion
Human testing confirmed that positional sounds attenuate correctly over distance, but walls and closed doors do not currently obstruct sound.
This is expected for Batch 02.
Do not implement advanced sound occlusion now.
Confirm that the Batch 03 roadmap explicitly includes:

* Sound obstruction through walls.
* Sound obstruction through closed doors.
* Sound propagation around corners.
* Configurable muffling and attenuation.
* Configurable complete sound obstruction where appropriate.
* Environmental sound occlusion.
* Player footsteps and physical interaction sound occlusion.
* Proximity voice occlusion.
* Correct changes when doors open or close.

Keep the reusable sound and door architecture compatible with these requirements.
FINAL TESTING
Complete focused testing of all corrections.
Perform one proportionate final integration and regression pass.
Preserve the validated Batch 01 and Batch 02 functionality.
Do not introduce unrelated features or refactoring.
Record all actual test results, known limitations and outstanding human verification requirements.
FINAL PLAYTEST RELEASE
Follow CLAUDE.md:

* Update relevant feature documentation.
* Update docs/batch02/STATUS.md.
* Update docs/batch02/PLAYTEST.md.
* Commit and push the corrections to MFT-02-PG.
* Export the updated Windows standalone build.
* Verify all runtime dependencies.
* Package the complete ZIP.
* Automatically publish an updated Batch 02 playtest prerelease targeting the exact tested commit.
* Provide the updated GitHub release link.

APPROVAL AND MERGE AUTHORIZATION
I approve the core Batch 02 functionality based on my human playtest.
I authorize creating the Batch 02 pull request and merging into main after the final corrections have been validated.
However, the private lobby connection failure must not be ignored. If you cannot sufficiently validate the private lobby correction using your available testing environment, publish the corrected prerelease and stop for a focused human retest before merging.
Also stop if any significant unresolved regression remains.
Once authorized conditions are satisfied:

* Create the pull request.
* Verify mergeability and applicable checks.
* Merge MFT-02-PG into main.
* Preserve the development branch.
* Switch to main.
* Pull the latest changes.
* Verify local main matches origin/main.
* Verify the working directory is clean.
* Record Batch 02 completion.

Provide a concise final report with corrections, actual test results, remaining limitations, release link, pull request link and merge commit if merged.
Do not start Batch 03.
I will provide a separate Batch 03 development prompt.


# Owner brief, 2026-12-03 — Batch 02 Final Human Approval and Merge

MFT — Batch 02 Final Human Approval and Merge
I have completed the Round 2 human playtest using my desktop and laptop.
I approve Batch 02. Complete the four final refinements below before merging.
Continue working on MFT-02-PG and follow all permanent CLAUDE.md instructions.
CONFIRMED ROUND 2 HUMAN PLAYTEST RESULTS

* Laptop successfully hosted a private lobby.
* Desktop successfully joined the laptop's private lobby using its code.
* Both players successfully readied up, started the match, moved and interacted.
* Desktop successfully hosted a private lobby.
* Laptop successfully joined the desktop's private lobby using its code.
* Both players successfully started the match.
* Entering an incorrect lobby code produces an appropriate error.
* Retrying with the correct code succeeds without restarting the application.
* Creating additional lobbies works.
* Automatic public lobby discovery works without pressing Refresh.
* A newly created public lobby appeared within approximately 15 seconds.
* Lobby codes are hidden by default in the lobby interface.
* The join-by-code field is masked.
* Copy Code correctly copies the real code while hidden.
* Walking downstairs is now smooth.
* Sprinting downstairs is now smooth.
* Ascending stairs and traversing ramps work correctly.
* Jumping and landing work correctly.
* Movement feels good.
* Stamina depletion, movement slowdown and regeneration work correctly.
* The room becomes completely dark when both ceiling lights are off.
* Turning on one ceiling light produces partial illumination.
* Turning on both lights produces appropriate illumination.
* Dynamic shadows work.
* Flashlight illumination works.
* Lighting changes synchronize between both computers.
* Third-person camera wall clipping appears resolved on both sides of the character.
* The third-person camera cannot see through closed doors.
* Switching back to first person works correctly.
* Approaching player footsteps sound good.

The private lobby connection issue is no longer a merge blocker.
Do not claim that the original connection failure's root cause was definitively established. The current build successfully passed real two-computer private lobby testing in both directions.
Record all confirmed human results accurately.
FINAL REFINEMENT 01 — Crosshair interaction alignment
Human testing identified that interacting with objects requires aiming slightly above their visible center.
This occurs with the beach ball and light switches.
Investigate:

* Interaction ray origin.
* Camera orientation.
* Crosshair screen position.
* Ray direction.
* Interaction collision shapes.
* Object interaction target offsets.
* Differences between first-person and third-person aiming.

Correct the interaction system so that aiming the center of the crosshair directly at the visible body of an interactable object permits interaction when within range and line of sight.
The interaction prompt must correspond accurately to the object the player is aiming at.
Apply the correction to the reusable interaction architecture rather than introducing separate arbitrary offsets for individual objects.
Verify:

* Beach ball.
* Light switches.
* Doors.
* Readable signs.
* First-person interaction.
* Third-person interaction.
* Interaction distance validation.
* Obstruction and line-of-sight validation.

Preserve authoritative interaction validation and exclusive object ownership.
FINAL REFINEMENT 02 — F3 lobby code privacy
Human testing confirmed that the lobby code is still visible in the F3 diagnostic overlay.
Correct this.

* Always mask or omit the actual lobby code in F3.
* Do not reveal the actual lobby code through diagnostic text, notifications or copy confirmations.
* Preserve all other useful diagnostics.
* Retain Show Code, Hide Code and Copy Code functionality in the lobby and Escape menu.
* Copy Code must continue copying the actual code while hidden.

There is no requirement to introduce interactive buttons into F3. Keep the diagnostic overlay simple.
Players can use the Escape menu to reveal or copy the code when necessary.
Preserve the permanent streamer-safe interface requirement.
FINAL REFINEMENT 03 — Reusable flashlight glare
When a player aims a flashlight directly toward another player's eyes or camera, the receiving player currently does not perceive a sufficiently bright light source.
Implement a lightweight, reusable flashlight glare effect.
Requirements:

* Make the active flashlight's light source visibly bright.
* Produce noticeable but comfortable directional glare when aimed toward another player's viewpoint.
* Scale the effect according to distance and relevant viewing angles.
* Prevent the effect through solid walls and closed doors.
* Remove the effect smoothly when the flashlight is switched off, obstructed or aimed elsewhere.
* Support multiple flashlight sources without producing excessive accumulated glare.
* Keep the effect lightweight enough for lower-performance computers.
* Expose configurable intensity, range and other relevant parameters.
* Allow future developers to disable or replace the effect.

Do not use rapid flashing or strobing.
Do not introduce combat, damage, blindness status effects or game-specific mechanics.
This is strictly a reusable visual lighting effect.
Preserve the existing synchronized flashlight state, orientation, environmental illumination and shadows.
Do not change the renderer merely to implement this effect.
FINAL REFINEMENT 04 — External illumination through open doors
The lighting room now correctly becomes completely dark when its interior lights are off.
However, opening the door while the interior lights are off does not allow noticeable external illumination into the room.
Correct the testing environment's lighting arrangement so that opening the door allows external light to enter and partially illuminate the interior.
Expected behavior:

1. Interior lights off, door closed and flashlights off: complete environmental darkness.
2. Interior lights off and door open: external illumination enters through the doorway.
3. Closing the door restores darkness.
4. Interior lights operate independently.
5. Flashlights continue working correctly.
6. Player and object shadows remain functional.
7. Both players observe consistent environmental lighting states.

Investigate the placement, range, direction and shadow settings of external light sources.
Use actual lighting and physical shadow obstruction.
Do not implement a hidden interior light that automatically switches on when the door opens.
Do not use a screen overlay to simulate environmental darkness.
Keep the solution reusable, performant and compatible with the existing renderer.
PRESERVE THE ROADMAP
Do not implement Batch 03 features now.
Wall, corner and closed-door sound occlusion remain scheduled for Batch 03, covering environmental sounds, footsteps, physical interactions and proximity voice.
Late joining, reconnection and host migration remain scheduled for Batch 04.
Complete graphics, audio and control customization remains scheduled for Batch 05.
Preserve all permanent template exclusions, including no health, damage, combat, death, inventory, enemy AI or game-specific mechanics.
FINAL TESTING AND RELEASE
Perform focused tests of the four refinements.
Perform one proportionate final integration and regression pass.
Preserve validated Batch 01 and Batch 02 functionality.
Update:

* docs/batch02/STATUS.md
* docs/batch02/PLAYTEST.md
* Relevant categorized feature documentation
* CLAUDE.md where permanent requirements need updating

Record confirmed human tests separately from automated tests and outstanding unverified items.
Commit and push the final corrections to MFT-02-PG.
Follow the mandatory distribution workflow:

* Export the updated Windows standalone build.
* Verify runtime dependencies.
* Package the complete Windows ZIP.
* Automatically publish a Round 3 GitHub prerelease targeting the exact tested commit.
* Provide the release link.
* Mark superseded builds appropriately while preserving development history.

FINAL MERGE AUTHORIZATION
I explicitly approve Batch 02 and authorize creating the pull request and merging MFT-02-PG into main after the four final refinements pass their focused tests and the regression pass.
No additional broad human playtest round is required before merging.
If a significant unresolved regression or implementation blocker remains, stop and report it before merging.
Do not claim the owner has human-tested the four new refinements.
After merging:

* Preserve the development branch.
* Switch to main.
* Pull the latest changes.
* Verify local main matches origin/main.
* Verify the working directory is clean.
* Mark Batch 02 completed in the permanent roadmap.

Provide a concise final report containing:

* Final corrections.
* Actual test results.
* Known limitations.
* Final Windows prerelease link.
* Pull request link.
* Tested commit.
* Merge commit.
* Clean and synchronized main confirmation.

Do not start Batch 03.
I will provide a separate comprehensive Batch 03 development prompt.

# Owner brief, 2026-12-03 — Batch 02 Final Human Acceptance and Closure

MFT — Batch 02 Final Human Acceptance and Closure
I have completed the final Round 3 human playtest using my desktop and laptop.
All four final refinements are approved:

* F1: Crosshair interaction alignment works significantly better for the beach ball, doors, switches and signs, including third-person interactions.
* F2: F3 no longer exposes the lobby code. Show Code and Copy Code work correctly.
* F3: Flashlight glare works during real two-computer EOS multiplayer testing.
* F4: External light enters the dark room through the open doorway. Closing the door restores complete darkness. Dynamic shadows remain functional.

Additional confirmations:

* Automatic lobby browser refresh works.
* Desktop hosting and laptop joining work.
* Ready-up and match transitions work.
* Environmental lighting synchronizes between both computers.
* Both players can use their flashlights simultaneously.

Observation: The laptop initially experienced intermittent EOS authentication timeouts of approximately 15 seconds. Authentication succeeded after several retries, and multiplayer subsequently worked correctly. The cause is unconfirmed. Record this observation for investigation during Batch 04.
Final documentation

* Record the confirmed human playtest results.
* Update docs/batch02/STATUS.md.
* Update docs/batch02/PLAYTEST.md.
* Confirm Batch 02 is marked completed and human-approved.
* Confirm the permanent roadmap is current.
* Do not mark unperformed individual tests as passed.

No gameplay changes or additional Windows build are required.
Git workflow and final closure
Follow all permanent CLAUDE.md instructions.

* Perform the documentation updates on MFT-02-PG using a normal fast-forward-safe Git workflow.
* Commit and push the documentation changes.
* Create a documentation-only pull request if necessary.
* I explicitly authorize merging these final documentation changes into main.
* Verify that all Batch 02 changes are merged.
* Verify that no Batch 02 pull requests remain open.
* Preserve the development branches and release tags for historical reference.
* Do not force-push or discard unrelated changes.
* Switch to main.
* Pull the latest changes from origin/main.
* Confirm local main and origin/main point to the same commit.
* Confirm the working directory is clean.
* Confirm there are no outstanding uncommitted changes or unfinished Git operations.

Final report
Confirm:

* Batch 02 fully completed.
* Human playtest approved.
* Documentation updated and merged.
* Current branch is main.
* Local and remote main are synchronized.
* Working directory is clean.
* No outstanding Batch 02 pull requests.
* No remaining Batch 02 blockers.
* Ready to begin Batch 03.

Do not create the Batch 03 branch yet.
Do not start Batch 03 implementation.
I will start a new Claude session and provide a separate comprehensive Batch 03 development prompt.
