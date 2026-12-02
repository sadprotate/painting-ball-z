# Player character

Reusable networked first-person character (Batch 02). Gameplay values live in resources, not code.

## Scene architecture
`game/player/player.tscn` → `PlayerCharacter` (`game/player/player.gd`, `CharacterBody3D`, layer `player` (2), mask `world|player`):
- `Collision` — capsule (radius/height from `PlayerConfig`; height switches standing ↔ crouch, bottom stays at the feet).
- `Head` — eye position (height lerps with `crouch_amount`) and pitch. **Aim origin** for interaction, held objects and the flashlight; identical on every peer for the same state.
- `Rig` — instantiated at runtime from `PlayerConfig.rig_scene` (a `CharacterRig`).
- `CameraRig` — `PlayerCamera`, created only for the local player.

Modes: `setup(user_id, is_local, config)` before `add_child`. Local: reads `PlayerInput`, simulates movement in `_physics_process`, applies mouse look in `_process` (no physics-tick lag). Remote: proxy driven by network states (Task 11 section), keeps its collision.

Signals: `footstep(foot, gait)`, `jumped`, `landed(strength 0..1)`, `view_changed(first_person)`. Public state: `pitch`, `crouched`, `sprinting`, `grounded`, `flashlight_on`, counters `jump_count`/`land_count`/`action_seq` (wrap at 256), `gait` (`Gait.IDLE/WALK/SPRINT/CROUCH`), `gait_phase`, `crouch_amount`, `stamina` (`Stamina`), `hold_point`. Helpers: `aim_transform()`, `aim_forward()`, `get_hold_point()`, `can_stand()`, `start_action(name, point)`, `set_third_person(bool)`, `refresh_look_settings()`.

## Movement (`PlayerConfig`, `game/player/default_player_config.tres`)
Project setting `game/player_config` selects the resource. Groups: Movement (walk 3.5, sprint 6.0, crouch 1.5 m/s; ground acceleration 30 / deceleration 40 m/s², air 6; gravity 18; jump velocity 5.6 → ~0.9 m; coyote 0.12 s; jump buffer 0.12 s; max floor angle 46°; step height 0.35 m; floor snap 0.35 m), Body (radius 0.3, standing 1.8, crouch 1.15, eye 1.65 / 1.0, crouch transition speed), Look (sensitivity rad/px, pitch −85°..85°), Stamina, Footsteps (step length per gait, min step speed), Interaction, Flashlight.
- Input direction is normalized (diagonals are not faster); acceleration/deceleration via `move_toward`.
- Slopes: `floor_max_angle`, `floor_stop_on_slope`, `floor_constant_speed`, snap. Steeper surfaces are walls (the character slides off).
- Stairs: `_try_step_up()` — when a wall-like contact blocks the motion, test headroom (`step_height`), probe `radius + 0.12` ahead and down; if walkable ground is found, lift the body by the measured rise. Descending uses floor snap. The camera absorbs the rise (`PlayerCamera.absorb_vertical_jump`) so steps glide instead of snapping.
- Crouch (hold `crouch`): capsule shrinks immediately; standing up waits until `can_stand()` (a cached capsule shape query of the standing volume, excluding self) is free; jumping while crouched also requires headroom. Camera/rig height transition is smoothed (`crouch_transition_speed`).
- Sprint (hold `sprint`, forward or sideways input, not crouched) only while `stamina.can_sprint()`; exhaustion drops back to walking and movement continues.
- Jump: grounded or within coyote time; buffered presses; landing detected when becoming grounded with fall speed > 1.5 m/s, `strength = clamp((v − 1.5)/10, 0.05, 1)`.
- Footstep timing: `update_gait()` advances `gait_phase` by `speed / step_length(gait) · π` and emits `footstep` at each multiple of π (alternating feet). The same phase drives rig legs and head bob, so sounds, animation and camera stay in step. Below `min_step_speed` or airborne: no footsteps.

## Stamina (`game/player/stamina.gd`, `Stamina`)
Values from `PlayerConfig` Stamina group: max 100, sprint cost 15/s, regen 12/s after a 1.0 s delay, exhaustion at 0 until back to the resume threshold (25), optional jump cost (5; 0 disables; never blocks a jump). Value always within [0, max]. `can_sprint()`, `tick(delta, draining)`, `on_jump()`, `ratio()`, `to_dict()/from_dict()`. Independent of any health concept. The host runs its own copy per player to validate sprinting (Task 11).

## Character rig and animation (`game/player/rig/`)
- `CharacterRig` (`character_rig.gd`): the replaceable interface. Inputs written every frame by the player: `velocity_local`, `gait`, `gait_phase`, `crouch_amount`, `grounded`, `vertical_speed`, `look_pitch`, `yaw_rate`, `view_transform`, `hold_point`, `hold_radius`, `fp_hand_offset`, `first_person`. Methods: `update_pose(delta)`, `set_view_mode(local_first_person)`, `play_action(&"reach"|&"throw"|&"drop"|&"jump"|&"land", point, strength)`, `set_tint(index)`.
- `ProceduralHumanoidRig` (`procedural_humanoid_rig.gd/.tscn`): head (with a dark eye band showing the facing direction), neck, torso, pelvis, upper arms, forearms (sleeve), box hands with thumbs, thighs, shins, feet, built from primitive meshes in `_build()`. Two-bone IK (`_ik`) for arms and legs. Procedural states: idle + breathing (spine scale), walk/run (foot stride/lift, opposite arm swing, pelvis bob, sprint lean), crouch and crouch walk (pelvis down/back, knees forward, spine lean), airborne tuck, landing dip (strength), turning in place (stepping when yaw rate > 1.2 rad/s), reach (right hand to the target), hold (both hands on the object's sides), throw (wind-up and push), drop (hands down/out). Proportions, motion amounts and materials are exported; `set_tint` varies the shirt gray by roster order (grayscale only).
- **Replacing the character:** make a scene with your model (glTF + Skeleton3D + AnimationTree), root script `extends CharacterRig`, map the inputs to animation parameters in `update_pose`, hide head meshes (shadow only) in `set_view_mode(true)`, implement `play_action`, and assign it to `PlayerConfig.rig_scene`. Nothing else references the placeholder.

## First-person body visibility
- The full rig is always present. For the local first-person view, `set_view_mode(true)` sets the head, neck and eye band to `SHADOW_CASTING_SETTING_SHADOWS_ONLY`: they never block the camera but the full-body shadow (head included) stays visible. Every other part is visible to the local player.
- Arms in first person are the rig's own arms (attached at the shoulders, not a floating viewmodel) with IK hand targets in camera space (`fp_hand_position`, plus sway/bob), so hands sit in the lower corners of the view and swing while walking. Remote players and third person use natural hanging/swinging arms.
- Camera: `CameraConfig.eye_offset` keeps the camera 0.12 m in front of the head pivot; looking down pushes it up to 0.15 m further forward so the torso, legs and feet are visible instead of the inside of the chest. Near clip 0.05 m.
- Visual check (Batch 02, `tests/probes/character_shot.tscn`): level view shows both hands; at −62° pitch hands, knees, shins and feet are visible; at −75° the chest/shoulders too; the local shadow shows the whole body; another character is a complete humanoid; third person shows the full walking figure. Stance was straightened (shorter leg segments) after the first capture showed knees hiding the feet.

## Cameras (`game/player/player_camera.gd`, `PlayerCamera`; `CameraConfig` in `default_camera_config.tres`)
- First person ↔ third person: `toggle_view` action; smooth blend (`view_transition_speed`). Third person: `SpringArm3D` (sphere probe `collision_radius`, mask `world`, player excluded) at `third_person_offset`, length `third_person_distance`; complete model visible.
- Effects (each on/off + amount): `head_bob` (`bob_walk`, `bob_sprint`, `bob_crouch`, phase-locked to footsteps, slight roll), `hand_sway` (`sway_amount`, from mouse motion, applied to first-person hands only), `breathing` (`breathing_amount`, idle only), `landing_effect` (`landing_amount` × landing strength). FOV `fov` (75°), `near_clip`. Effects fade out in third person.
- Per-player overrides without code: `Settings` `[camera] <key>` (any CameraConfig property, e.g. `fov=90`, `head_bob=false`) and `[controls] look_sensitivity_x/_y`, `invert_x/_y`. Batch 05 adds the menu controls. Camera state never leaves the local machine.

## Tests
- `godot --headless --fixed-fps 60 --path . res://tests/probes/player_probe.tscn -- --profile=dev7 --provider=none` — generated course; 31 checks: grounded spawn, walk 3.50 m/s, footsteps while walking and none when still, diagonal 3.50 m/s, sprint 6.00 m/s, drain 15/s, exhaustion after 6.7 s, walking continues, regen delay and 12/s, no sprint below threshold, sprint resumes, jump height 0.92 m (theory 0.87, discrete step), landing event, no double jump, crouch 1.50 m/s, cannot stand/jump under a 1.35 m ceiling, stands when clear, climbs and descends 0.2 m stairs, walks up 30° and stays, cannot climb 60°, wall stops sprint, pitch limits. Batch 02: all PASS.
- `godot --path . --resolution 960x540 res://tests/probes/character_shot.tscn -- --profile=dev7 --provider=none --shot=<png> [--pitch=-62] [--tp] [--walk]` — visual capture (see above).
- Known noise: headless `--fixed-fps` runs print one Jolt warning "job system exceeded the maximum number of jobs" (harmless; not seen in normal runs so far).

## History
- Batch 02 T04–T09: player scene, procedural rig, movement, crouch/stairs/slopes, stamina, cameras and effects.
