# MFT — Batch 05: Complete Settings & Template Customization

Original brief from the owner (2026-12-04), saved verbatim.

---

MFT — Batch 05: Complete Settings & Template Customization
Developer: PG
Batch: 05
Development branch: MFT-05-PG
Target version: 0.0.5
PRIMARY OBJECTIVE
Complete the reusable MFT settings architecture, unify the settings interface, implement complete keyboard, mouse and controller input configuration, and simplify future game customization.
MFT is a reusable multiplayer first-person development template, not a finished game.
The objective is that future games created from MFT already have a complete, functional, clean and customizable settings system without requiring developers to rebuild it.
Prioritize:

* Clean and consistent interfaces.
* Functional settings.
* Reliable settings persistence.
* Complete input configuration.
* Controller compatibility.
* Reusable UI components.
* Centralized developer customization.
* Maintainability.
* Performance.
* Preservation of existing validated functionality.

Do not introduce unnecessary advanced features, artistic polish or game-specific mechanics.
DEVELOPMENT WORKFLOW
Read CLAUDE.md in its entirety before beginning.
Follow all permanent development, Git, testing, documentation and distribution instructions.
The following batches are completed, human-approved and merged:

* Batch 00 — Development Workflow.
* Batch 01 — Multiplayer Foundation & Lobby System.
* Batch 02 — First-Person Controller & Interactive World.
* Batch 03 — Communication & Administration.
* Batch 04 — Multiplayer Reliability & Recovery.

The latest confirmed main merge commit is 727225a.
Batch 04 successfully passed real two-computer EOS human testing, including late joining, world synchronization, voluntary host transfer, automatic host migration, crash recovery, reconnection, reserved player slot expiration and administrative controls.
Preserve all previously validated functionality.
Execute tasks sequentially without requesting approval between ordinary implementation tasks.
For each task:

1. Review relevant existing documentation and implementation.
2. Implement the requested functionality.
3. Perform focused tests of the changed functionality and directly affected dependencies.
4. Correct failures using the established three-attempt rule.
5. Update relevant categorized documentation and batch status.
6. Commit completed work.
7. Continue to the next task.

Closely related tasks may be grouped.
Do not perform a complete regression pass after every individual task.
Perform one proportionate final integration and regression pass after completing the batch.
Avoid unnecessary screenshots, redundant testing, repeated file reading, speculative refactoring and excessive reporting.
TASK 01 — Project preparation

* Verify the MFT working directory.
* Verify the existing Godot installation and version.
* Verify that the current branch is main.
* Verify that local main is clean and synchronized with origin/main.
* Confirm that Batch 04 is fully merged.
* Confirm that no unfinished Git operations or outstanding Batch 04 pull requests remain.
* Create MFT-05-PG from the latest clean main.
* Do not overwrite or reset an existing branch.
* Preserve all previous development branches and release tags.
* Preserve the working EOS configuration.
* Preserve the existing renderer.
* Save this prompt in docs/batch05/PROMPT.md.
* Create docs/batch05/STATUS.md containing the complete implementation checklist.

All Batch 05 development must occur on MFT-05-PG.
Never commit or push directly to main.
TASK 02 — Master roadmap correction
Preserve the existing seven-batch roadmap.
The roadmap remains:

* Batch 00 — Development Workflow: completed.
* Batch 01 — Multiplayer Foundation & Lobby System: completed.
* Batch 02 — First-Person Controller & Interactive World: completed.
* Batch 03 — Communication & Administration: completed.
* Batch 04 — Multiplayer Reliability & Recovery: completed.
* Batch 05 — Complete Settings & Template Customization: current batch.
* Batch 06 — Final Validation & Template Preparation.

Rename Batch 06 from Final Validation & Template Release to Final Validation & Template Preparation wherever relevant in the permanent documentation.
Do not add additional batches.
Do not create Batch 07 or Batch 08.
CLAUDE.md remains the authoritative master roadmap.
Final template release, systematic debugging, project-wide refactoring and eventual closure procedures will be separately determined by the owner.
Do not initiate those procedures during Batch 05.
Do not publish MFT 1.0.0.
TASK 03 — Review the existing settings architecture
Inspect the existing implementation of:

* Settings persistence.
* Settings menus.
* Audio settings.
* Voice settings.
* Input mappings.
* Mouse sensitivity.
* Axis inversion.
* Existing video and graphics settings.
* First-person camera.
* Third-person camera.
* Gameplay settings.
* Existing UI themes.
* Main menu.
* Lobby interface.
* Pause menu.
* Network diagnostics.
* Project configuration.
* EOS project configuration.

Identify which settings already work and which require implementation.
Preserve existing validated functionality.
Do not unnecessarily rewrite existing audio, voice, networking or character systems.
Extend and consolidate the existing architecture where practical.
Document important implementation limitations and decisions.
TASK 04 — Permanent settings and UI design principles
Add the following permanent requirements to CLAUDE.md:

* Clean, bland, neutral and consistent visual design.
* Readable text.
* Consistent menu dimensions.
* Consistent margins, alignment and spacing.
* Consistent navigation and button placement.
* Minimal necessary information.
* No duplicated settings.
* One setting, one location, one source of truth.
* No unsupported or nonfunctional settings.
* No unnecessary confirmation popups.
* No game-specific visual identity.
* Technical information belongs in F3 and logs.
* Settings must remain easily customizable by future game developers.
* Contextual input prompts must reflect the player's configured input bindings.

Preserve the permanent prohibition against automatic gameplay tutorial instructions.
Do not introduce artistic polish.
The template should remain visually simple and uniform.
TASK 05 — Unified reusable settings interface
Create or consolidate a single reusable settings interface accessible from:

* Main menu.
* Multiplayer lobby.
* In-game pause menu.

All three entry points must use the same settings architecture and UI component.
Do not maintain separate incompatible implementations.
The settings interface must contain exactly the following nine main categories:

1. Gameplay.
2. Camera.
3. Video.
4. Graphics.
5. Audio.
6. Voice.
7. Controls.
8. Keybinds.
9. Controller.

Use clear tab navigation or an equivalent consistent category navigation system.
Ensure all nine categories remain accessible without overcrowding.
Use appropriate scrolling for categories with many settings, particularly Keybinds and Controller.
Keep footer controls accessible and consistently positioned.
Preserve the same overall menu dimensions across categories where practical.
Avoid resizing the entire settings window unnecessarily when switching tabs.
TASK 06 — Settings persistence architecture
Create or consolidate a centralized settings management system.
Support:

* Default values.
* Current values.
* Saved values.
* Input validation.
* Supported value ranges.
* Automatic saving.
* Explicit saving.
* Per-category reset.
* Global reset.
* Versioned configuration.
* Safe handling of missing settings.
* Safe handling of invalid settings.
* Safe handling of obsolete settings.
* Future settings registration.

Preserve existing saved player preferences wherever compatible.
New settings must receive appropriate default values.
Settings must persist across:

* Main menu navigation.
* Lobby participation.
* Match loading.
* Match restarts.
* Returning to lobby.
* Late joining.
* Host migration.
* Reconnection.
* Application restart.

Local player settings must remain independent of host authority.
Do not unnecessarily synchronize private local preferences to other players.
Use a reliable writable user configuration location.
Avoid saving continuously on every rendered frame.
Use proportionate debouncing for frequently adjusted values.
TASK 07 — Explicit Save Settings button
Even though settings save automatically, the owner explicitly requires a visible Save Settings button.
Every settings category must have a consistent footer containing:

* Reset Defaults.
* Save Settings.
* Back.

Save Settings must perform an actual validation and persistence operation.
After successful saving, display concise inline feedback:
Settings saved successfully.
Display the feedback near the Save Settings button.
Do not display an intrusive popup requiring another click.
If saving fails, display a concise understandable error.
Do not falsely report that settings were saved if the write failed.
Automatic saving must remain functional.
Explicit saving provides additional confidence to players that their changes have been recorded.
TASK 08 — Reset and default behavior
Provide Reset Defaults for the currently selected settings category.
Provide a clearly accessible Reset All Settings action.
Resetting one category must not unnecessarily reset unrelated categories.
Reset All Settings requires confirmation.
Ensure defaults are defined centrally rather than duplicated throughout UI scripts.
Restore existing appropriate MFT defaults unless explicitly changed by this prompt.
Future developers must be able to modify default settings without editing every UI component.
Preserve safe keyboard and controller navigation after resetting input bindings.
TASK 09 — Gameplay settings category
Implement the following Gameplay settings:

* Show FPS.
* Show Ping.
* Screen Shake Intensity.
* Head Bob Intensity.
* Motion Blur.
* Show Crosshair.
* Sprint Behavior.
* Crouch Behavior.

Sprint Behavior:

* Hold.
* Toggle.

Crouch Behavior:

* Hold.
* Toggle.

Preserve Hold as the default for both unless the existing validated configuration specifies otherwise.
The Gameplay category must be easily expandable.
Future developers should be able to register game-specific gameplay settings without rewriting the entire settings system.
Examples might include enemy health bars, objective indicators or other game-specific options.
Do not implement those game-specific systems in MFT.
TASK 10 — Optional FPS and ping indicators
Implement independent Show FPS and Show Ping settings.
Both should be disabled by default.
When enabled, display small readable text in the top-left corner of the gameplay screen.
Example:
FPS: 144
Ping: 33 ms
Display actual measured values.
Do not fabricate network measurements.
If ping is unavailable, use an appropriate unavailable status.
Do not display misleading zero ping values.
The indicators must:

* Be unobtrusive.
* Use consistent text sizes.
* Avoid overlapping other HUD elements.
* Scale appropriately with resolution.
* Remain readable against different backgrounds.
* Update at a reasonable frequency.

FPS and ping indicators must operate independently.
Preserve the existing detailed F3 diagnostics overlay.
Do not replace F3 with the simplified gameplay indicators.
Preserve the prominent FPS, ping and packet-loss measurements already implemented at the top of F3.
TASK 11 — Gameplay visual comfort settings
Support configurable screen shake, head bob and motion blur.
Screen shake and head bob should use understandable intensity controls.
A value of zero must disable the corresponding effect.
Motion blur belongs in Gameplay, not Graphics.
Preserve existing effects and current behavior where applicable.
Do not introduce unnecessary camera motion or exaggerated effects just to demonstrate settings.
If an effect is not currently implemented or cannot be supported appropriately by the existing renderer:

* Provide an appropriate reusable configuration hook where practical.
* Hide the unsupported or inactive player-facing setting.
* Document how future games can implement and expose it.

Do not expose controls that have no effect.
Do not change the renderer solely to implement motion blur.
Keep accessibility and motion sensitivity in mind.
TASK 12 — Crosshair configuration
Implement the Show Crosshair setting.
The player must be able to enable or disable the existing crosshair.
Preserve accurate center-screen interaction targeting regardless of crosshair visibility.
Do not modify the validated interaction ray alignment unnecessarily.
Do not introduce advanced crosshair customization, colors, shapes or artistic options.
Keep the architecture extensible for future games.
TASK 13 — Sprint and crouch input behavior
Implement Hold and Toggle modes for sprint and crouch.
Ensure both modes work with:

* Keyboard and mouse.
* Compatible controllers.
* Rebound input actions.

Preserve existing stamina rules.
Handle switching between Hold and Toggle modes safely.
Prevent stuck sprinting or crouching when:

* Opening menus.
* Losing application focus.
* Changing settings.
* Disconnecting.
* Reconnecting.
* Migrating hosts.
* Restarting a match.

Do not introduce new movement mechanics.
TASK 14 — Dedicated Camera settings category
The owner explicitly approved a simple camera settings layout.
The Camera category must contain two clearly separated sections.
First Person

* Field of View.

Third Person

* Camera Height.
* Camera Angle.
* Camera Distance.

Display a clear visual divider between First Person and Third Person.
Do not add unnecessary camera settings.
Do not expose separate pitch and yaw configuration controls.
Do not add a separate third-person FOV setting.
Do not add shoulder-switching settings, horizontal offset settings or advanced cinematic camera controls.
Use clear, understandable labels.
Use suitable sliders with visible current values.
Preserve the existing first-person and third-person camera switching action.
Future developers must be able to disable third-person functionality and hide the corresponding settings.
TASK 15 — First-person field of view
Implement functional first-person FOV adjustment.
Choose reasonable minimum and maximum values.
Preserve the existing default FOV where practical.
Ensure:

* The setting applies correctly.
* The setting persists.
* The player's viewing angle updates appropriately.
* The setting does not alter movement speed.
* The setting does not alter authoritative gameplay.
* The interaction ray remains correctly aligned.
* The crosshair remains centered.
* Existing flashlight behavior remains correct.

Document whether FOV uses horizontal or vertical degrees and ensure the displayed value accurately reflects the selected convention.
Do not change the existing player camera architecture unnecessarily.
TASK 16 — Third-person camera customization
Implement the three approved third-person camera settings.
Camera Height
Controls the vertical positioning of the camera relative to the character.
Camera Angle
Controls the vertical viewing angle or tilt of the third-person camera using one simple understandable setting.
Do not expose separate technical pitch and yaw controls.
Camera Distance
Controls the distance of the camera behind the character.
Choose safe and useful adjustment ranges.
Preserve the existing default third-person camera behavior.
Ensure:

* Camera collision remains functional.
* The camera cannot be positioned through solid walls.
* Camera movement remains stable.
* Character movement remains correct.
* Interaction targeting remains accurate.
* First-person camera behavior is unaffected.
* Settings persist across application restarts.
* Camera settings remain local to each player.

Preserve appropriate camera behavior during crouching, jumping and movement.
Document any important implementation limitations.
TASK 17 — Video settings category
Implement the following Video settings:

* Display Mode.
* Monitor.
* Resolution.
* Refresh Rate, where supported.
* V-Sync.
* FPS Limit.
* Render Scale.
* Brightness, where appropriately supported.

Display Mode options:

* Windowed.
* Borderless.
* Fullscreen.

Populate monitor and resolution options from supported system capabilities where available.
Do not expose invalid or unsupported resolutions.
Use clear labels and readable selectors.
Preserve the existing renderer.
Do not introduce experimental rendering technologies.
TASK 18 — Safe display mode and resolution changes
Implement safe handling of changes to:

* Display mode.
* Resolution.
* Monitor selection.
* Refresh rate, where applicable.

For changes that could make the display unusable, provide a temporary confirmation dialog.
Recommended confirmation duration: 15 seconds.
Example:
Keep these display settings?
Keep Changes / Revert
If the player does not confirm before the countdown expires, restore the previous working display configuration.
The confirmation must remain usable with keyboard, mouse and controller.
Do not permanently save an unconfirmed display configuration.
Handle unavailable monitors and invalid saved resolutions safely when the game launches.
Ensure a player cannot become permanently trapped in an unusable display mode.
Do not modify Windows display settings globally beyond normal application display mode behavior.
TASK 19 — V-Sync and frame rate limits
Implement functional V-Sync configuration.
Implement a clear FPS Limit selector.
Suggested options:

* 30 FPS.
* 60 FPS.
* 120 FPS.
* 144 FPS.
* 165 FPS.
* 240 FPS.
* Unlimited.

Use additional supported options only if appropriate.
Ensure FPS limiting behaves correctly with V-Sync.
Explain any interaction between V-Sync and the selected FPS limit through concise UI text where necessary.
Do not misrepresent requested frame rate limits as guaranteed measured performance.
Preserve accurate FPS reporting.
TASK 20 — Render scale and brightness
Implement Render Scale using supported capabilities of the existing renderer.
Choose practical supported adjustment ranges.
Ensure lower render scale values reduce internal rendering resolution without making UI text unnecessarily blurry.
Keep UI rendering readable.
Implement Brightness only through an appropriate application-level rendering adjustment.
Do not change system-wide monitor brightness or Windows display configuration.
Do not undermine validated lighting or complete-darkness behavior.
If brightness cannot be implemented appropriately without compromising the template's rendering architecture, document the limitation and hide the setting.
Do not expose a nonfunctional control.
TASK 21 — Graphics settings category
Keep the Graphics category focused on basic useful settings.
Include the following where genuinely supported by the existing renderer:

* Overall Quality Preset.
* Shadow Quality.
* Texture Quality.
* Anti-Aliasing.
* Anisotropic Filtering.
* Ambient Occlusion.
* Bloom.

Do not include:

* Screen-space reflections.
* Volumetric fog.
* Ray tracing.
* DLSS.
* FSR integration.
* Advanced experimental rendering effects.
* Motion blur, which belongs in Gameplay.

Do not add complicated visual effects solely to populate the settings menu.
Do not change the renderer without explicit owner authorization.
Inspect which rendering capabilities are actually available.
Only expose functional supported options.
Document unsupported capabilities and provide reusable extension points where appropriate.
TASK 22 — Graphics quality presets
Implement supported graphics quality presets.
Suggested presets:

* Low.
* Medium.
* High.
* Ultra.
* Custom.

Use meaningful quality configurations appropriate for the existing renderer and test environment.
Do not fabricate differences between presets when the relevant rendering capabilities are unavailable.
Changing an individual graphics option should update the preset to Custom when it no longer matches a predefined preset.
Selecting a preset should update all settings controlled by that preset.
Keep preset definitions centralized and customizable.
Do not allow presets to unexpectedly modify unrelated gameplay, voice, audio or input preferences.
TASK 23 — Functional graphics adjustments
Implement the selected supported graphics adjustments.
Verify that each exposed control produces its intended rendering behavior.
For example:

* Shadow quality changes relevant shadow quality parameters.
* Supported anti-aliasing changes are applied.
* Anisotropic filtering changes appropriate texture filtering behavior.
* Ambient occlusion controls the supported ambient occlusion effect.
* Bloom controls the supported bloom effect.
* Texture quality controls meaningful supported texture quality behavior.

Do not merely save values without applying them.
Preserve the existing neutral visual appearance at default settings.
Preserve functional dynamic lighting, flashlights and shadows.
Do not artificially brighten dark areas.
Do not modify the test map artistically.
TASK 24 — Audio settings category
Implement or consolidate the following Audio settings:

* Output Device.
* Master Volume.
* Music Volume.
* Sound Effects Volume.
* Ambient Volume.
* UI Volume.
* Mute When Unfocused.

Use consistent volume sliders and visible values.
Preserve the existing audio architecture and validated sound propagation systems.
Use properly organized audio buses.
Ensure future game developers can register additional audio categories without rewriting the settings menu.
Do not introduce unnecessary audio effects.
TASK 25 — Audio routing and volume behavior
Verify correct audio routing for:

* Menu music.
* UI button sounds.
* Footsteps.
* Door sounds.
* Light switch sounds.
* Beach ball impacts.
* Environmental audio.
* Existing acoustic test sounds.
* Other existing world sound effects.

Master Volume must affect the complete intended audio output, including voice unless there is a documented architectural reason to handle it separately.
Individual category controls must affect only their intended categories.
Avoid applying the same volume multiplier multiple times.
Preserve existing proximity, occlusion and environmental acoustic behavior.
Ensure audio device changes are handled safely.
Handle unavailable previously selected output devices.
Provide sensible fallback to the default available device.
Mute When Unfocused must not alter network session authority.
Document its effect on voice playback and transmission.
Do not silently disable microphone transmission unless explicitly intended and documented.
TASK 26 — Voice settings category
Preserve the existing human-validated Batch 03 voice functionality.
Integrate the existing Voice settings into the unified settings interface.
Preserve:

* Microphone device selection.
* Voice output device selection.
* Voice activation.
* Push-to-talk.
* Microphone Off mode.
* Microphone gain.
* Voice activation threshold.
* Incoming voice volume.
* Microphone calibration.
* Live microphone input indicator.
* Local microphone testing and playback.
* Existing transmission indicators.

Do not rewrite the EOS RTC voice architecture.
Do not alter proximity voice behavior unnecessarily.
Do not alter intercom or radio functionality.
Do not alter the validated microphone lifecycle corrections unnecessarily.
Preserve secure certificate validation and the built-in Voice Chat Setup and Voice Chat Ready interfaces.
The objective is consistent presentation and integration, not replacement of validated voice systems.
TASK 27 — Voice settings and administrative restrictions
Ensure the unified settings interface respects existing administrative restrictions.
An administratively globally muted player must not bypass the restriction through:

* Voice activation.
* Push-to-talk.
* Microphone mode changes.
* Intercoms.
* Radios.
* Local recorder.
* Microphone test or other recording functionality where existing global mute rules prohibit it.

Preserve local incoming voice mute and individual player volume preferences.
Do not weaken any existing administrative mute enforcement.
Ensure voice settings remain correct after:

* Leaving a match.
* Rejoining.
* Host migration.
* Reconnection.
* Application restart.

Preserve existing local recording privacy behavior.
Do not upload or permanently retain microphone recordings.
TASK 28 — Controls settings category
Keep the Controls category simple.
Include:
Mouse Sensitivity

* Horizontal Sensitivity.
* Vertical Sensitivity.

Camera Input

* Invert X-axis.
* Invert Y-axis.

Do not add an unnecessary duplicate overall mouse sensitivity setting.
The owner explicitly approved independent horizontal and vertical sensitivity.
Use appropriate values and safe ranges.
Preserve existing default sensitivity behavior where practical.
TASK 29 — Universal axis inversion
Invert X-axis and Invert Y-axis must each have one setting and one source of truth.
Both settings belong exclusively in the Controls category.
They must apply to:

* Mouse horizontal and vertical camera movement.
* Controller horizontal and vertical camera movement.
* Applicable first-person camera movement.
* Applicable third-person camera movement.

Do not duplicate these settings inside the Controller category.
Do not invert character movement directions.
For example:

* Invert Y-axis changes vertical camera look behavior for both mouse and controller.
* Invert X-axis changes horizontal camera look behavior for both mouse and controller.
* Moving forward, backward, left or right remains unchanged.

Preserve separate sensitivity values for mouse and controller.
Use a shared camera input transformation where practical.
Ensure inversion is not accidentally applied twice.
TASK 30 — Complete input action registry
Inspect every existing player input action in the project.
Create or consolidate a reusable action registry defining:

* Stable action identifiers.
* Human-readable action names.
* Action categories.
* Default keyboard and mouse bindings.
* Default controller bindings.
* Input context.
* Rebinding eligibility.
* Optional secondary bindings.
* Conflict handling rules.

Do not rely exclusively on the example action lists in this prompt.
Every existing applicable player action must be represented.
Distinguish ordinary player actions from development-only commands.
Do not expose development fault-injection commands as ordinary release keybinds.
Future developers must be able to register additional actions without manually reconstructing the entire input settings interface.
TASK 31 — Keyboard and mouse keybinds category
Implement a complete Keybinds category.
Include every applicable existing keyboard and mouse action.
Expected actions include, where implemented:

* Move Forward.
* Move Backward.
* Move Left.
* Move Right.
* Jump.
* Sprint.
* Crouch.
* Interact.
* Grab.
* Drop.
* Throw.
* Flashlight.
* Switch Camera.
* Push-to-Talk.
* Text Chat.
* Player Stats & Management.
* Diagnostics.
* Pause Menu.
* Other existing gameplay or interface actions.

Where the existing architecture intentionally uses a shared contextual action, display that action appropriately rather than unnecessarily splitting it.
Preserve existing validated default bindings.
Provide keyboard and mouse button support.
Support primary and secondary keyboard/mouse bindings where appropriate.
Allow players to:

* Assign bindings.
* Replace bindings.
* Clear optional bindings.
* Reset bindings to defaults.

Keep the list clean and readable.
Use scrolling and consistent alignment.
TASK 32 — Keybind capture and conflict handling
When a player selects a keybind to change, provide concise feedback:
Press a key or mouse button...
Support cancellation.
Prevent captured inputs from simultaneously triggering gameplay actions.
Detect conflicting bindings.
Distinguish:

* Legitimate contextual action sharing.
* Conflicts between actions active in the same input context.
* Keyboard and mouse bindings.
* Controller bindings.

Provide understandable choices when resolving genuine conflicts.
Suggested choices:

* Replace.
* Cancel.

Do not unnecessarily prevent legitimate contextual use of the same input.
Protect essential menu navigation and recovery actions from becoming unusable.
Provide a safe way to restore default input bindings.
Ensure keybind changes persist across application restarts.
TASK 33 — Contextual interaction prompt integration
Update existing contextual interaction prompts to reflect configured inputs.
Examples:

* Press E.
* Hold E.
* Press X.
* Hold X.

Use the actual current binding rather than hard-coded key names.
Where appropriate, reflect the currently active input device.
Preserve existing interaction prompts and environmental test signs.
Do not introduce automatic gameplay tutorial instructions.
Do not display permanent lists of controls on the gameplay HUD.
Avoid rapidly flickering prompts when switching input devices.
Keep prompt presentation consistent and readable.
TASK 34 — Functional controller support
Implement actual reusable controller support.
Do not merely create a Controller settings category.
Support compatible controllers recognized by the engine.
Use Xbox-compatible controllers as the reference default layout.
Support PlayStation and other compatible gamepads where the existing engine and platform input mapping support them.
Implement:

* Analog character movement.
* Analog camera movement.
* Existing gameplay actions.
* Controller input rebinding.
* Controller detection.
* Hot-plugging.
* Switching between keyboard/mouse and controller.
* Controller menu navigation.
* Appropriate input device prompts.

Do not introduce advanced controller-specific features such as:

* Adaptive triggers.
* Gyroscope aiming.
* Specialized haptic feedback.
* Motion controls.

Do not claim compatibility with every physical controller model without actual validation.
Document supported engine-level mappings and actual tested hardware.
TASK 35 — Controller settings category
The Controller category must contain the following applicable settings.
General

* Controller detection or selection.
* Vibration, where supported and functional.

Camera Sensitivity

* Horizontal Sensitivity.
* Vertical Sensitivity.

Analog Deadzones

* Left Stick Deadzone.
* Right Stick Deadzone.

Controller Bindings

* Every applicable existing controller gameplay and interface action.

Do not include Invert X-axis or Invert Y-axis in this category.
Those settings are shared globally through Controls.
Do not duplicate keyboard and mouse bindings in the Controller category.
Keep the layout clean, readable and scrollable.
If vibration is not currently used by any functional system, provide a reusable configuration hook and hide the inactive player-facing control.
Do not add unnecessary vibration effects solely to populate the menu.
TASK 36 — Controller analog input behavior
Implement appropriate analog stick processing.
Left stick:

* Character movement.
* Appropriate analog magnitude.

Right stick:

* Horizontal camera movement.
* Vertical camera movement.

Apply separate controller sensitivity settings.
Apply configurable stick deadzones.
Avoid unwanted camera movement caused by ordinary stick drift.
Use appropriate frame-rate-independent camera processing.
Apply the universal X/Y inversion settings from Controls.
Ensure controller movement obeys existing movement speed, collision and stamina rules.
Do not allow diagonal movement to bypass normal movement limits.
Preserve movement and camera behavior when switching between mouse and controller.
TASK 37 — Default Xbox controller layout
Provide a complete functional default controller configuration based on an Xbox-style controller.
Proposed starting layout:

* Left Stick: Movement.
* Right Stick: Camera Movement.
* Left Stick Click / L3: Sprint.
* Right Stick Click / R3: Switch Camera.
* A: Jump.
* B: Crouch.
* X: Interact / Grab / Drop.
* Right Trigger / RT: Throw.
* Left Bumper / LB: Push-to-Talk.
* D-pad Up: Flashlight.
* D-pad Down: Diagnostics.
* D-pad Left: Text Chat.
* View: Player Stats & Management.
* Menu: Pause Menu.

The remaining available controller inputs may be assigned to other existing actions as appropriate.
These are proposed default bindings, not an exhaustive list of the existing action registry.
Inspect the actual project and ensure every applicable existing action has a usable controller binding or appropriate controller-accessible contextual action.
Resolve conflicts logically.
Do not introduce new gameplay mechanics merely to assign every physical button.
Preserve a usable default configuration that requires no manual setup before playing.
Document any deviations from the proposed layout.
TASK 38 — Complete controller rebinding
Allow players to customize all applicable controller action bindings.
Support:

* Controller buttons.
* Shoulder buttons.
* Analog triggers.
* Stick clicks.
* D-pad directions.
* Applicable analog axis assignments.

Provide appropriate capture feedback.
Example:
Press a controller button...
Prevent stick drift from accidentally assigning unwanted inputs.
Use appropriate capture thresholds for triggers and axes.
Detect genuine controller binding conflicts.
Allow cancellation and reset to defaults.
Keep controller bindings independent from keyboard and mouse bindings.
Changing a controller binding must not unexpectedly modify its keyboard equivalent.
Ensure all settings persist.
Preserve essential menu navigation.
TASK 39 — Controller menu navigation
Ensure compatible controllers can navigate:

* Main menu.
* Host Game menu.
* Join Game menu.
* Lobby interface.
* Settings interface.
* Settings tabs.
* Pause menu.
* Player Stats & Management.
* Confirmation dialogs.
* Recovery dialogs.
* Existing interaction menus.

Provide consistent focus behavior.
Suggested reference navigation:

* D-pad or left stick: Navigate.
* A: Confirm.
* B: Back or Cancel.
* Shoulder buttons: Change settings category where appropriate.

Ensure controller focus remains visible and readable.
Prevent game character movement while navigating menus.
Handle switching between mouse and controller navigation.
Avoid conflicting simultaneous UI and gameplay input.
For text entry, allow practical supported keyboard or system text-entry methods.
Do not claim fully keyboard-free text input if no suitable controller text-entry mechanism is implemented.
TASK 40 — Controller detection and hot-plugging
Handle compatible controller connection and disconnection while the game is running.
Support:

* Controller connected before launch.
* Controller connected after launch.
* Controller disconnected during gameplay.
* Controller reconnected.
* Switching to keyboard and mouse.
* Multiple detected controllers without unintended combined player control.

MFT remains one local player per game instance.
Do not introduce split-screen or local multiplayer.
Select the appropriate active controller.
Prevent stuck inputs following device disconnection.
Keep ordinary player notifications concise.
Do not display unnecessary technical device information.
TASK 41 — Shared UI theme and reusable components
Consolidate existing menu appearance into reusable UI theme resources and components where practical.
Centralize:

* Fonts.
* Font sizes.
* Text colors.
* Panel colors.
* Button appearance.
* Input appearance.
* Slider appearance.
* Toggle appearance.
* Spacing.
* Margins.
* Focus indicators.
* Disabled states.
* Confirmation dialog presentation.
* Save feedback presentation.

Keep the current MFT visual identity bland and neutral.
Do not introduce a new artistic theme.
Avoid unnecessarily rewriting unrelated interfaces.
Apply consistent shared styling to all settings categories and directly affected menus.
Future games must be able to customize visual appearance without manually editing dozens of independent UI scripts.
TASK 42 — Centralized template identity customization
Provide a centralized developer-facing configuration for commonly changed game identity values.
Support appropriate customization of:

* Game name.
* Game version.
* Game logo.
* Application icon.
* Menu background.
* UI theme.
* Default fonts.
* Default UI colors.

Preserve the existing MFT name and neutral appearance.
Do not introduce O.N.L.Y. branding or any other game-specific branding.
Avoid unnecessary duplication of identity values across menus and scripts.
Ensure application metadata and export metadata remain consistent where practical.
Keep network compatibility and protocol versioning distinct from ordinary display version text.
Document how developers update the relevant values.
TASK 43 — Centralized gameplay and session defaults
Provide or consolidate documented developer configuration for reusable template defaults.
Include appropriate existing settings such as:

* Maximum player capacity.
* Default lobby visibility.
* Default late joining preference.
* Reconnection reservation duration.
* Default gameplay settings.
* Default camera settings.
* Default video settings.
* Default graphics settings.
* Default audio settings.
* Default voice settings.
* Default input bindings.
* Default controller bindings.

Preserve the established maximum of eight players for the validated template.
Do not claim support for higher capacities without testing.
Preserve the existing default three-minute reconnection reservation.
Preserve validated host migration and session behavior.
Do not expose developer-only networking rules unnecessarily to ordinary player settings.
Document which configuration values are developer-controlled and which are player-controlled.
TASK 44 — EOS project customization
Review and document the process of configuring a new game with its own EOS project.
Centralize EOS project-specific configuration where appropriate.
Preserve the existing working MFT EOS configuration.
Do not rotate credentials unnecessarily.
Do not create another EOS project.
Do not modify the owner's Epic account.
Do not expose privileged credentials.
Do not commit authentication tokens or secrets.
Distinguish values intended for distribution with a game client from credentials that must remain private.
Document the appropriate process for replacing:

* Game identity.
* EOS product configuration.
* Sandbox configuration.
* Deployment configuration.
* Relevant client configuration.
* Other existing project-specific EOS values.

Preserve all validated authentication, lobbying, networking, voice communication and certificate repair behavior.
Do not replace the networking provider.
TASK 45 — Extensible settings registration
Allow future developers to register additional settings.
The architecture should support:

* Stable setting identifiers.
* Category assignment.
* Human-readable labels.
* Default values.
* Supported value ranges.
* Validation.
* Persistence.
* Application callbacks or equivalent application mechanisms.
* Visibility conditions.
* Reset behavior.

Future developers should be able to add settings such as:

* Game-specific gameplay options.
* Additional audio categories.
* Additional input actions.
* Additional rendering settings.
* Accessibility options.

Do not implement those game-specific features now.
Provide concise examples in developer documentation.
Avoid unnecessary framework complexity.
TASK 46 — Configurable settings and category visibility
Allow future game developers to hide individual settings or entire settings categories.
Examples:

* Hide third-person camera settings in a first-person-only game.
* Hide controller-specific settings if controller support is disabled.
* Hide an unsupported graphical effect.
* Hide an unused audio category.
* Add future gameplay options.

Hidden settings must not break navigation, persistence or validation.
Do not expose unsupported options merely because a configuration entry exists.
Keep visibility logic centralized where practical.
Preserve the current nine-category MFT structure unless a specific unsupported feature requires hiding an individual control.
TASK 47 — Settings during multiplayer and recovery
Ensure local settings remain functional during normal multiplayer participation.
Changing settings must not unnecessarily:

* Restart the match.
* Disconnect players.
* Reset authoritative world state.
* Modify another player's settings.
* Transfer host authority.
* Interrupt unrelated network systems.

Preserve local preferences during:

* Late joining.
* Match restart.
* Return to lobby.
* Unexpected connection interruption.
* Reconnection.
* Voluntary host transfer.
* Automatic host migration.
* Session termination.

Ensure opening the settings menu does not pause the multiplayer world for other players.
Preserve the separate synchronized gameplay recovery freeze implemented in Batch 04.
Controller and keyboard input must remain correctly gated while the local player is interacting with menus.
TASK 48 — Preserve outstanding Batch 06 requirements
Preserve all previously documented uncertainties, deferred tests and technical limitations.
These include:

* Automatic reconnection following temporary connection interruption without restarting the application.
* Reserved-player reconnection when ordinary late joining is disabled.
* Recovery involving three or more actual players.
* Group voice communication.
* Vote kicking and threshold behavior.
* Multi-player administrative state recovery.
* Host candidate selection based on average peer latency and connection reliability, with deterministic join-order fallback.
* Intermittent EOS authentication observations.
* Intermittent packet-loss observations.
* Remaining shutdown or resource cleanup warnings.
* Remaining visual verification of voice certificate setup dialogs.
* F8 developer simulation behavior on the owner's computers.
* Eight-player performance and stability.

Do not incorrectly mark deferred human tests as passed.
Do not reopen completed networking systems unnecessarily.
Do not spend excessive time investigating ordinary internet instability.
These requirements remain assigned to Batch 06 unless an actual directly related regression is discovered during Batch 05.
TASK 49 — Focused automated settings and input tests
Create and execute appropriate focused tests covering:

* Settings default initialization.
* Loading saved settings.
* Automatic settings persistence.
* Explicit settings saving.
* Save failure handling.
* Save feedback.
* Category reset.
* Global reset.
* Missing configuration values.
* Invalid configuration values.
* Configuration version handling.
* Settings category navigation.
* Shared settings interface entry points.
* FPS and ping indicator configuration.
* Sprint Hold and Toggle.
* Crouch Hold and Toggle.
* Crosshair visibility.
* First-person FOV.
* Third-person camera height.
* Third-person camera angle.
* Third-person camera distance.
* Camera collision preservation.
* Display mode changes.
* Resolution changes.
* Display confirmation and rollback.
* V-Sync.
* FPS limits.
* Supported graphics options.
* Graphics presets.
* Audio volume routing.
* Audio device handling.
* Existing voice settings.
* Mouse sensitivity.
* Universal X/Y inversion.
* Keyboard and mouse rebinding.
* Input conflict handling.
* Contextual input prompt updates.
* Controller action mappings.
* Analog movement.
* Analog camera input.
* Controller sensitivity.
* Deadzone processing.
* Controller rebinding.
* Controller menu navigation.
* Device detection and switching.
* Input gating during menus.
* Settings category visibility.
* Developer settings registration.
* Persistence during multiplayer recovery.

Use simulated input events where actual controller hardware is unavailable.
Distinguish simulated controller testing from real physical controller testing.
Do not claim actual Xbox or PlayStation hardware validation unless the corresponding hardware was genuinely tested.
TASK 50 — Final integration and regression pass
After completing implementation tasks, perform one proportionate final integration and regression pass.
Preserve previously validated functionality from Batches 01, 02, 03 and 04.
Pay particular attention to:

* EOS authentication.
* Public and private lobbies.
* Lobby browser refresh.
* Lobby creation.
* Late joining.
* World state synchronization.
* Reconnection.
* Reserved player slots.
* Host transfer.
* Host migration.
* Recovery gameplay freeze.
* Player identity.
* Administrative permissions.
* Kicked-player exclusion.
* Global mute.
* Voice activation.
* Push-to-talk.
* Proximity voice.
* Intercoms.
* Radio demonstration.
* Local recorder.
* Text chat.
* Player Stats & Management.
* Vote-kick logic.
* Movement.
* Sprinting.
* Crouching.
* Jumping.
* Stamina.
* First-person camera.
* Third-person camera.
* Crosshair alignment.
* Beach ball interactions.
* Networked object ownership.
* Doors.
* Light switches.
* Flashlights.
* Environmental acoustics.
* Secure certificate repair.
* Streamer-safe diagnostics.
* Restart Match.
* Return Everyone to Lobby.
* End Session.
* Application closure.

Do not repeat every historical human playtest.
Perform suitable automated regression coverage.
Use real EOS testing where feasible.
Distinguish local transport, simulated and real EOS results.
Follow the established three-attempt rule for unresolved implementation failures.
Do not ignore confirmed significant regressions.
TASK 51 — Categorized developer documentation
Update the relevant feature documentation throughout development.
Document:

* Unified settings architecture.
* Settings persistence.
* Automatic and explicit saving.
* Default value configuration.
* Settings registration.
* Settings visibility.
* Gameplay settings.
* Camera settings.
* Video settings.
* Graphics capabilities.
* Audio routing.
* Voice settings integration.
* Mouse sensitivity.
* Universal axis inversion.
* Keyboard and mouse action registration.
* Controller action registration.
* Default Xbox controller layout.
* Controller sensitivity and deadzones.
* Controller compatibility limitations.
* Input conflict handling.
* Contextual input prompts.
* Shared UI theme.
* Game identity configuration.
* EOS project customization.
* Session defaults.
* Future game customization.

Provide concise practical examples explaining how future games extend MFT.
Do not reconstruct all documentation only at the end of the batch.
Do not initiate a project-wide refactoring or final template cleanup.
Those procedures will be determined separately by the owner.
TASK 52 — Human playtest checklist
Create docs/batch05/PLAYTEST.md.
Keep the human checklist practical and concise.
Do not require the owner to repeat extensive previous batch testing.
Separate testing into three categories.
Part A — Desktop settings validation
Include:

* Settings interface accessible from the main menu.
* Settings interface accessible from the lobby.
* Settings interface accessible from gameplay.
* All nine settings categories.
* Consistent menu appearance.
* Explicit Save Settings feedback.
* Settings persistence after application restart.
* Reset Defaults.
* FPS and ping indicators.
* Sprint Hold and Toggle.
* Crouch Hold and Toggle.
* First-person FOV.
* Third-person height, angle and distance.
* Display configuration and safe rollback.
* Representative graphics settings.
* Audio volume settings.
* Existing voice settings.
* Mouse sensitivity.
* Universal axis inversion.
* Keyboard and mouse rebinding.
* Updated contextual interaction prompts.

Group closely related checks together.
Avoid an unnecessarily long checklist.
Part B — Controller validation
Where the owner has compatible physical controller hardware, include:

* Controller detection.
* Default Xbox-style controls.
* Movement.
* Camera movement.
* Jumping.
* Sprinting.
* Crouching.
* Interactions.
* Beach ball grabbing, dropping and throwing.
* Flashlight.
* Camera switching.
* Push-to-talk.
* Menu navigation.
* Controller rebinding.
* Controller sensitivity.
* Stick deadzones.
* Universal axis inversion.
* Switching between keyboard/mouse and controller.
* Controller disconnection and reconnection.

If physical hardware is unavailable, record the human hardware test as deferred.
Do not mark simulated input as physical controller validation.
Part C — Essential two-computer integration checks
Keep this section short.
Include:

* Desktop and laptop connectivity.
* Settings remain independent on both computers.
* Voice communication remains functional.
* Changing local settings does not disrupt the other player.
* Existing multiplayer recovery remains functional in a representative test.
* Normal session termination.

All remaining three-or-more-player tests remain assigned to Batch 06.
TASK 53 — Windows export and automatic GitHub prerelease
Follow the mandatory distribution workflow in CLAUDE.md.
After completing implementation, focused tests, final regression testing and necessary corrections:

1. Commit completed changes to MFT-05-PG.
2. Push MFT-05-PG to GitHub.
3. Export the standalone Windows build.
4. Preserve the existing renderer.
5. Preserve the working EOS configuration.
6. Preserve the validated Windows runtime dependency solution.
7. Preserve the validated certificate repair mechanism.
8. Verify required runtime dependencies.
9. Verify the game does not depend on developer-only software or local development files.
10. Package the complete Windows build into a ZIP.
11. Verify the ZIP contents.
12. Create a GitHub prerelease targeting the exact tested commit.
13. Attach the Windows ZIP.
14. Provide the release page link.

Use consistent Batch 05 versioning, expected to be v0.0.5.
Update the network protocol version only where required.
Prevent incompatible builds from connecting if protocol changes require it.
Keep the repository private.
Do not commit privileged credentials, local recordings, generated build artifacts or unnecessary raw diagnostic logs.
Automatically publish the downloadable Windows playtest prerelease without requiring a separate owner request.
If subsequent human testing identifies issues, correct them on MFT-05-PG and automatically publish an updated playtest prerelease.
Do not publish MFT 1.0.0.
TASK 54 — Batch completion report
Provide a concise final report containing:

* Completed tasks.
* Incomplete or blocked tasks.
* Unified settings interface implementation.
* Implemented settings categories.
* Supported and unsupported settings.
* Settings persistence behavior.
* Camera customization behavior.
* Keyboard and mouse input coverage.
* Controller input coverage.
* Default Xbox controller layout.
* Physical versus simulated controller testing.
* Template customization architecture.
* Relevant configuration locations.
* Actual automated test results.
* Known limitations.
* Outstanding human tests.
* Deferred Batch 06 requirements.
* Relevant documentation.
* Windows ZIP location.
* GitHub prerelease link.
* Exact tested commit.
* Branch and push status.

Explicitly identify decisions made without owner guidance.
Distinguish:

* Confirmed functionality.
* Unsupported capabilities.
* Confirmed implementation defects.
* Technical uncertainties.
* Automated validation.
* Human validation.
* Deferred testing.

Stop for human playtest approval.
Do not create a pull request.
Do not merge into main.
Do not delete the development branch.
Do not create MFT-06-PG.
Do not start Batch 06.
The owner will provide a separate correction, approval and merge prompt after human testing.
GLOBAL CONSTRAINTS

* Follow CLAUDE.md.
* Preserve the existing seven-batch roadmap.
* Rename Batch 06 to Final Validation & Template Preparation.
* Do not add additional roadmap batches.
* All implementation changes occur on MFT-05-PG.
* Never commit or push directly to main.
* Never force-push.
* Never discard unrelated user changes.
* Preserve development branches and release tags.
* Preserve all validated functionality from previous batches.
* Preserve the existing renderer.
* Preserve secure certificate verification.
* Preserve the built-in certificate repair mechanism.
* Preserve streamer-safe lobby code privacy.
* Keep all interfaces clean, bland, neutral and consistent.
* One setting, one location, one source of truth.
* No duplicated axis inversion settings.
* No unsupported or nonfunctional settings.
* Explicit Save Settings button and truthful save feedback.
* Same reusable settings interface across main menu, lobby and gameplay.
* Minimal ordinary gameplay HUD.
* Technical diagnostics belong in F3 and logs.
* No automatic gameplay tutorial instructions.
* No screen-space reflections.
* No volumetric fog.
* No unnecessary advanced graphics effects.
* No game-specific branding.
* No artistic polish.
* No split-screen or local multiplayer.
* No unnecessary networking rewrites.
* No excessive investigation of ordinary internet instability.
* No repeated full regression tests between individual tasks.
* No premature project-wide refactoring.
* No scoreboard or scoring system.
* No team or party system.
* No match timer or add-time controls.
* No health, damage, combat, weapons or death mechanics.
* No inventory or equipment systems.
* No handheld radio mechanics.
* No enemy AI.
* No sanity or infection systems.
* No voice cloning or impersonation.
* No permanent microphone recordings.
* No game-specific gameplay mechanics.
* No false claims about testing.
* Automatically publish the downloadable Batch 05 Windows prerelease.
* Wait for explicit human approval and merge authorization.
* Do not start Batch 06.
* Do not release MFT 1.0.0.

The objective is a complete, functional, clean and reusable settings and input foundation, allowing future MFT-based games to begin development without rebuilding essential menus, settings, input handling and template customization.
Keep the implementation practical, maintainable, extensible and consistent with the existing validated MFT architecture.

---

# Owner brief, 2026-12-04 — Batch 05 Human Approval and Final Closure

MFT — Batch 05 Human Approval and Final Closure
Continue working on MFT-05-PG.
Follow all permanent CLAUDE.md instructions.
The owner has completed the essential Batch 05 human playtest using the desktop, laptop and a physical controller.
All three human testing phases are approved.
No confirmed gameplay bugs or requested corrections were identified.
01 — Desktop settings validation
Record the following confirmed human results:

* Clean and readable settings interface.
* Owner approves the left-side navigation containing all nine settings categories.
* Explicit Save Settings button works.
* Settings saved successfully feedback works.
* Resolution change confirmation works.
* Fullscreen change confirmation works.
* Sprint Toggle behavior works.
* Crouch Toggle behavior works.
* Mouse sensitivity adjustment works.
* X-axis inversion works.
* Y-axis inversion works.
* Reset Defaults works.
* Settings persist after closing and restarting the application.
* Reset values persist after restarting the application.
* Field of view adjustment works.

The owner approves Part A overall.
Some individual observations were interrupted by the owner's microphone disconnecting from the conversation. Do not interpret this as an MFT microphone defect.
Do not mark individually unconfirmed settings tests as explicitly human-tested.
02 — Physical controller validation
Record the following successful physical controller tests:

* Left stick movement.
* Right stick camera movement.
* L3 sprint.
* A jump.
* B crouch.
* View/Select player management panel.
* D-pad Up flashlight.
* D-pad Down F3 diagnostics.
* Text chat interface access.
* X beach ball pickup.
* Beach ball throwing.
* Y beach ball drop.
* Third-person camera switching.
* Controller settings menu navigation.
* Universal X/Y axis inversion affects controller camera movement.
* Reset Defaults restores normal controller camera movement.
* Controller disconnection and reconnection.
* Controller connection notification.

The owner described controller menu navigation as very fluid.
Physical controller support is human-validated for the tested hardware.
Text chat requires a keyboard to type messages. The owner accepts this limitation.
Do not implement a virtual keyboard.
Do not claim physical validation of additional controller models that were not tested.
03 — Real two-computer EOS multiplayer validation
Record the following confirmed results:

* Desktop successfully hosts a public session.
* Laptop successfully joins.
* Two-way VOIP works.
* Both players successfully enter gameplay.
* Settings are accessible during gameplay.
* Changing desktop FOV does not affect laptop FOV.
* Changing desktop mouse sensitivity does not affect laptop sensitivity.
* Saving settings during gameplay works.
* Resetting controls during gameplay works.
* Multiplayer connectivity remains functional during local settings changes.
* VOIP remains functional after settings changes.
* End Session successfully concludes the multiplayer playtest.

The owner approves Part C.
04 — Outstanding validation
Preserve any individual checks that were not explicitly human-tested.
These may include:

* Automatic display rollback following confirmation timeout.
* Multiple monitor configurations.
* Individual graphics settings.
* Individual audio settings.
* Third-person camera adjustment ranges.
* Keyboard and mouse custom rebinding.
* Controller custom rebinding.
* Controller sensitivity and deadzone adjustments.
* Controller push-to-talk.
* Other individually unconfirmed settings checks.

Review the existing PLAYTEST.md checklist and distinguish confirmed results from overall acceptance.
Carry remaining individual checks into Batch 06 without unnecessarily reopening Batch 05.
Preserve all outstanding technical uncertainties and deferred validation from previous batches.
05 — No implementation corrections required
The owner is satisfied with the current implementation and visual presentation.
Do not introduce additional functionality.
Do not unnecessarily refactor existing systems.
Do not rebuild or republish an identical Windows artifact.
Preserve the existing v0.0.5 playtest release targeting commit 3771d9d.
If only documentation changes are made, no additional comprehensive regression pass is required.
If an actual significant implementation defect is discovered during closure, report it before merging.
06 — Documentation
Update:

* docs/batch05/STATUS.md
* docs/batch05/PLAYTEST.md
* Relevant categorized feature documentation.
* CLAUDE.md master roadmap.

Record the successful desktop, physical controller and two-computer human playtest.
Record accepted limitations and outstanding individual checks.
Keep automated, simulated and human validation results separate.
Mark Batch 05 completed and human-approved.
Preserve the authoritative seven-batch roadmap.
Batch 06 must remain named:
Final Validation & Template Preparation
Do not add additional roadmap batches.
07 — Merge authorization
I explicitly approve Batch 05 and authorize creating the pull request and merging MFT-05-PG into main.
Complete the established closure workflow:

* Commit final documentation changes.
* Push MFT-05-PG.
* Create the Batch 05 pull request.
* Merge into main.
* Preserve all previous development branches.
* Preserve all release tags.
* Verify that no Batch 05 pull requests remain open.
* Switch to main.
* Pull the latest changes.
* Verify local main matches origin/main.
* Verify the working directory is clean.
* Verify no unfinished Git operations remain.

Never force-push.
Never discard unrelated changes.
08 — Final closure report
Provide a concise report containing:

* Confirmed human validation.
* Automated testing results.
* Accepted limitations.
* Outstanding Batch 06 checks.
* Existing Windows release link.
* Exact tested commit.
* Pull request link.
* Merge commit.
* Current branch.
* Clean and synchronized main confirmation.

Stop after completing Batch 05 closure.
Do not create MFT-06-PG.
Do not start Batch 06.
Do not initiate systematic project-wide debugging or refactoring.
Do not publish MFT 1.0.0.
The owner will separately determine the final validation, template preparation, debugging, refactoring and eventual release procedures.
