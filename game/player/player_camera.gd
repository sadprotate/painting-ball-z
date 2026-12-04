class_name PlayerCamera
extends Node3D
## Local-only camera rig of the controlled character. First person: the camera sits at the eyes,
## slightly in front of the head (pushed further forward when looking down so the torso, legs and
## feet are visible); the rig hides only the head and keeps its shadow. Third person: a spring
## arm keeps the camera out of walls; its shoulder offset is collision-checked from the head first
## (clear_offset), so the arm never starts inside a wall on either side. Effects (head bob, hand sway, breathing, landing dip, step
## smoothing) are presentation only. Player settings (Batch 05, docs/features/player.md "Camera
## settings"): camera/fov (vertical degrees, first person; the third-person view uses the same
## lens), camera/third_person_height / _angle / _distance, gameplay/head_bob (walk bob, breathing
## and the bob roll) and gameplay/screen_shake (landing dip and add_shake()). Developer defaults:
## CameraConfig (res://game/player/default_camera_config.tres) and game/third_person_enabled.

var player: PlayerCharacter
var config: CameraConfig
var camera: Camera3D
var third_person := false
## Camera-space offset for first-person hands (sway).
var hand_offset := Vector3.ZERO

var _arm: SpringArm3D
var _offset_query: PhysicsShapeQueryParameters3D
var _tp_blend := 0.0
var _land := 0.0
var _vertical_smooth := 0.0
var _breath := 0.0
var _look_motion := Vector2.ZERO
var _rig_first_person := true
var _shake := 0.0
var _shake_time := 0.0

## Motion blur hook (Batch 05 Task 11): Godot 4.7 Forward+ has no built-in motion blur, so MFT
## ships none and hides the Motion Blur setting. A game that adds an effect (e.g. a
## CompositorEffect) sets this to func(camera: Camera3D, enabled: bool); the setting then appears
## and the callable runs for the local camera at start and whenever the setting changes.
static var motion_blur_provider := Callable()
static var _active: PlayerCamera


## Developer switch game/third_person_enabled (project.godot): false makes the game first-person
## only (no Switch Camera action, third-person settings hidden).
static func third_person_enabled() -> bool:
	return bool(ProjectSettings.get_setting("game/third_person_enabled", true))


static func refresh_motion_blur() -> void:
	if is_instance_valid(_active) and motion_blur_provider.is_valid():
		motion_blur_provider.call(_active.camera, bool(Settings.get_setting("gameplay/motion_blur")))


func _ready() -> void:
	config = CameraConfig.load_default()
	third_person = bool(config.option("start_in_third_person")) and third_person_enabled()
	_tp_blend = 1.0 if third_person else 0.0
	_arm = SpringArm3D.new()
	_arm.collision_mask = PlayerCharacter.WORLD_LAYER
	var probe := SphereShape3D.new()
	probe.radius = float(config.option("collision_radius"))
	_arm.shape = probe
	_arm.margin = 0.05
	_arm.add_excluded_object(player.get_rid())
	add_child(_arm)
	_offset_query = PhysicsShapeQueryParameters3D.new()
	_offset_query.shape = probe
	_offset_query.collision_mask = PlayerCharacter.WORLD_LAYER
	_offset_query.exclude = [player.get_rid()]
	camera = Camera3D.new()
	camera.near = float(config.option("near_clip"))
	camera.fov = float(Settings.get_setting("camera/fov"))
	_arm.add_child(camera)
	camera.current = true
	player.landed.connect(_on_landed)
	_active = self
	refresh_motion_blur()


## Camera shake hook for games (explosions, impacts): strength 0..1 adds to the current shake,
## scaled by the player's Screen Shake Intensity (0 = never). MFT itself only uses the landing dip.
func add_shake(strength: float) -> void:
	_shake = clampf(_shake + strength * float(Settings.get_setting("gameplay/screen_shake")), 0.0, 1.0)


func view_transform() -> Transform3D:
	return camera.global_transform


func add_look_motion(pixels: Vector2) -> void:
	_look_motion += pixels


## Smooths sudden body height changes (stairs) so the view glides instead of snapping.
func absorb_vertical_jump(amount: float) -> void:
	_vertical_smooth -= amount


func update_camera(delta: float) -> void:
	var pitch := player.pitch
	_tp_blend = move_toward(_tp_blend, 1.0 if third_person else 0.0, delta * float(config.option("view_transition_speed")))
	var tp := smoothstep(0.0, 1.0, _tp_blend)
	var fp_rig := _tp_blend < 0.35
	if fp_rig != _rig_first_person:
		_rig_first_person = fp_rig
		player.rig.set_view_mode(fp_rig)

	var bob := Vector3.ZERO
	var moving := player.gait != PlayerCharacter.Gait.IDLE
	var bob_scale := float(Settings.get_setting("gameplay/head_bob"))
	if bool(config.option("head_bob")) and moving:
		var amount := float(config.option("bob_walk"))
		if player.gait == PlayerCharacter.Gait.SPRINT:
			amount = float(config.option("bob_sprint"))
		elif player.gait == PlayerCharacter.Gait.CROUCH:
			amount = float(config.option("bob_crouch"))
		bob.y = -amount * absf(cos(player.gait_phase))
		bob.x = amount * 0.5 * sin(player.gait_phase)
	_breath += delta * 1.6
	if bool(config.option("breathing")) and not moving:
		bob.y += float(config.option("breathing_amount")) * sin(_breath)
	_land = lerpf(_land, 0.0, 1.0 - exp(-7.0 * delta))
	_vertical_smooth = lerpf(_vertical_smooth, 0.0, 1.0 - exp(-14.0 * delta))
	bob *= (1.0 - tp) * bob_scale
	var shake := Vector3.ZERO
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 1.5)
		_shake_time += delta
		var amount := _shake * _shake * 0.06
		shake = Vector3(sin(_shake_time * 37.0), sin(_shake_time * 29.0 + 1.3), sin(_shake_time * 23.0 + 2.1)) * amount
	camera.fov = float(Settings.get_setting("camera/fov"))

	var eye: Vector3 = config.option("eye_offset")
	var push := 0.15 * maxf(0.0, -sin(pitch)) * (1.0 - tp)
	position = Vector3(bob.x, player.head.position.y + eye.y + bob.y + _land + _vertical_smooth, eye.z - push)
	rotation = Vector3(pitch + shake.x, shake.y, -bob.x * 0.6 + shake.z)
	var offset := config.option("third_person_offset") as Vector3
	offset.y = float(Settings.get_setting("camera/third_person_height"))
	_arm.position = clear_offset(offset * tp)
	_arm.spring_length = float(Settings.get_setting("camera/third_person_distance")) * tp
	# Camera Angle: tilts the arm (camera higher, looking down at the character for positive
	# values); the total view pitch stays within ±89° so the view never flips.
	var tilt := -deg_to_rad(float(Settings.get_setting("camera/third_person_angle")))
	_arm.rotation.x = (clampf(pitch + tilt, -deg_to_rad(89.0), deg_to_rad(89.0)) - pitch) * tp

	var sway_target := Vector3.ZERO
	if bool(config.option("hand_sway")):
		var limit := float(config.option("sway_amount"))
		sway_target = Vector3(clampf(-_look_motion.x * 0.0008, -limit, limit), clampf(_look_motion.y * 0.0008, -limit, limit), 0.0)
	_look_motion = Vector2.ZERO
	hand_offset = hand_offset.lerp(sway_target, 1.0 - exp(-9.0 * delta))


## The shoulder offset shortened so the arm's start is not inside geometry: a sphere (the arm's
## probe radius) is swept from the head pivot to the offset point, keeping the arm margin.
## Playtest C03: with the right shoulder against a wall the 0.4 m offset point lay behind the
## wall and the spring arm, starting there, put the camera on the wrong side of it.
## B06-W09: the sweep starts on the body's axis at this height, not at the pivot: the pivot sits
## eye_offset ahead of the body and can be closer to a wall than the probe radius, and a sweep that
## starts in contact reports no hit, so a high Camera Height while looking down put the arm (and
## the camera) behind the wall. The character's capsule keeps the axis clear.
func clear_offset(offset: Vector3) -> Vector3:
	if offset.length() < 0.001 or not is_inside_tree():
		return offset
	var axis := player.global_position
	var start := Vector3(axis.x, global_position.y, axis.z)
	var motion := global_transform * offset - start
	var length := motion.length()
	if length < 0.001:
		return offset
	_offset_query.transform = Transform3D(global_basis, start)
	_offset_query.motion = motion
	var fraction: float = get_world_3d().direct_space_state.cast_motion(_offset_query)[0]
	if fraction >= 1.0:
		return offset
	return global_transform.affine_inverse() * (start + motion * maxf(0.0, fraction - _arm.margin / length))


func _on_landed(strength: float) -> void:
	if bool(config.option("landing_effect")):
		_land = -float(config.option("landing_amount")) * strength * float(Settings.get_setting("gameplay/screen_shake"))
