class_name PlayerCamera
extends Node3D
## Local-only first-person camera rig of the controlled character (Painting Ball Z is first-person
## only; PBZ-010 removed the inherited third-person camera). The camera sits at the eyes, slightly
## in front of the head (pushed further forward when looking down so the torso, legs and feet are
## visible); the head is on SELF_LAYER, which this camera skips (shadow kept; PBZ-103: portal
## views show it). Effects (head bob, hand sway,
## breathing, landing dip, step smoothing) are presentation only. Player settings
## (docs/features/player.md "Camera settings"): camera/fov (vertical degrees), gameplay/head_bob
## (walk bob, breathing and the bob roll) and gameplay/screen_shake (landing dip and add_shake()).
## Developer defaults: CameraConfig (res://game/player/default_camera_config.tres).

## PBZ-103: render layer of the local character's head in first person: the player's own camera
## skips it (the view starts inside the head), every other camera (portal views, PortalViews) shows
## it, and it keeps casting its shadow.
const SELF_LAYER := 1 << 17
## PBZ-133: render layer of the first-person view model (the marker and gloves in front of the
## camera, ProceduralHumanoidRig): only this camera shows it; every other camera (portal views,
## later cinematic cameras) must leave it out and sees the world-view arms and marker instead.
const VIEW_MODEL_LAYER := 1 << 15

var player: PlayerCharacter
var config: CameraConfig
var camera: Camera3D
## Camera-space offset for first-person hands (sway).
var hand_offset := Vector3.ZERO

var _land := 0.0
var _vertical_smooth := 0.0
var _breath := 0.0
var _look_motion := Vector2.ZERO
var _shake := 0.0
var _shake_time := 0.0

## Motion blur hook (Batch 05 Task 11): Godot 4.7 Forward+ has no built-in motion blur, so MFT
## ships none and hides the Motion Blur setting. A game that adds an effect (e.g. a
## CompositorEffect) sets this to func(camera: Camera3D, enabled: bool); the setting then appears
## and the callable runs for the local camera at start and whenever the setting changes.
static var motion_blur_provider := Callable()
static var _active: PlayerCamera


static func refresh_motion_blur() -> void:
	if is_instance_valid(_active) and motion_blur_provider.is_valid():
		motion_blur_provider.call(_active.camera, bool(Settings.get_setting("gameplay/motion_blur")))


func _ready() -> void:
	config = CameraConfig.load_default()
	camera = Camera3D.new()
	camera.near = float(config.option("near_clip"))
	camera.fov = float(Settings.get_setting("camera/fov"))
	camera.cull_mask &= ~SELF_LAYER
	add_child(camera)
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
	var bob := Vector3.ZERO
	var moving := player.gait != PlayerCharacter.Gait.IDLE
	var bob_scale := float(Settings.get_setting("gameplay/head_bob"))
	if bool(config.option("head_bob")) and moving:
		var amount := float(config.option("bob_walk"))
		if player.gait == PlayerCharacter.Gait.CROUCH:
			amount = float(config.option("bob_crouch"))
		bob.y = -amount * absf(cos(player.gait_phase))
		bob.x = amount * 0.5 * sin(player.gait_phase)
	_breath += delta * 1.6
	if bool(config.option("breathing")) and not moving:
		bob.y += float(config.option("breathing_amount")) * sin(_breath)
	_land = lerpf(_land, 0.0, 1.0 - exp(-7.0 * delta))
	_vertical_smooth = lerpf(_vertical_smooth, 0.0, 1.0 - exp(-14.0 * delta))
	bob *= bob_scale
	var shake := Vector3.ZERO
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 1.5)
		_shake_time += delta
		var amount := _shake * _shake * 0.06
		shake = Vector3(sin(_shake_time * 37.0), sin(_shake_time * 29.0 + 1.3), sin(_shake_time * 23.0 + 2.1)) * amount
	camera.fov = float(Settings.get_setting("camera/fov"))

	var eye: Vector3 = config.option("eye_offset")
	var push := 0.15 * maxf(0.0, -sin(pitch))
	position = Vector3(bob.x, player.head.position.y + eye.y + bob.y + _land + _vertical_smooth, eye.z - push)
	rotation = Vector3(pitch + shake.x, shake.y, -bob.x * 0.6 + shake.z)

	var sway_target := Vector3.ZERO
	if bool(config.option("hand_sway")):
		var limit := float(config.option("sway_amount"))
		sway_target = Vector3(clampf(-_look_motion.x * 0.0008, -limit, limit), clampf(_look_motion.y * 0.0008, -limit, limit), 0.0)
	_look_motion = Vector2.ZERO
	hand_offset = hand_offset.lerp(sway_target, 1.0 - exp(-9.0 * delta))


func _on_landed(strength: float) -> void:
	if bool(config.option("landing_effect")):
		_land = -float(config.option("landing_amount")) * strength * float(Settings.get_setting("gameplay/screen_shake"))
