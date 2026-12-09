class_name ProceduralHumanoidRig
extends CharacterRig
## Default placeholder character: a humanoid made of primitive meshes (head, torso, upper/lower
## arms, hands, thighs, shins, feet) on a joint hierarchy, animated procedurally. PBZ-027: with
## CharacterRig.proportions set (always in Painting Ball Z) it becomes the graybox stickman: the
## oversized head with mask and visor, thin stick torso and limbs, gloves and boots, the torso and
## crouch posture of StickmanHitboxes and the arms in the marker-holding pose, so the visible
## shapes match the hit volumes. PBZ-133: the final stickman of the character sheet (StickmanModel:
## masked head, gloves, boots; cel materials of CharacterLook) holding its marker (MarkerModel, built
## from the player's Loadout through set_equipment) in the world view; the local first-person view
## shows a view model (the marker and gloves in front of the camera, PlayerCamera.VIEW_MODEL_LAYER)
## while its world-view arms, gloves and marker move to SELF_LAYER like the head. PBZ-134: one-shot
## actions (play_action) for the jump tuck, the dodge lean with trailing legs, the firing kick, the
## hit flinch with flailing arms in a knocked flight, the equipment flourish and the first-person
## raise; the slide pose (CharacterRig.sliding) and the lowered first-person marker while respawning
## (CharacterRig.lowered); each also moves the first-person view model. Short and small so the drawn
## body stays near its hit volumes (docs/features/presentation.md "Animation"). Arms and legs
## use two-bone IK, so idle, breathing, walking, running, crouching, crouch walking, airborne,
## landing, turning in place, reaching, holding, throwing and dropping all come from the same
## few inputs (see CharacterRig). Proportions, motion amounts and materials are exported.
## Replace the whole scene to use a real model (docs/features/player.md).

@export_group("Proportions")
@export var hip_height := 0.94
@export var crouch_hip_height := 0.52
@export var hip_half_width := 0.1
@export var thigh_length := 0.43
@export var shin_length := 0.41
@export var ankle_height := 0.07
@export var torso_length := 0.5
@export var shoulder_half_width := 0.2
@export var upper_arm_length := 0.3
@export var forearm_length := 0.27
@export var neck_length := 0.1
@export var head_radius := 0.12

@export_group("Motion")
@export var stride_walk := 0.3
@export var stride_sprint := 0.45
@export var lift_walk := 0.12
@export var lift_sprint := 0.22
@export var arm_swing_walk := 0.14
@export var arm_swing_sprint := 0.3
@export var breathing_rate := 1.6
## First-person hand rest position in camera space (x is mirrored for the left hand).
@export var fp_hand_position := Vector3(0.19, -0.28, -0.38)

@export_group("Materials")
@export var skin_material: Material
@export var top_material: Material
@export var bottom_material: Material
@export var shoe_material: Material
@export var face_material: Material
## Parts that take the player's skin colour (groups.md): clothing top (torso, arms), bottom
## (pelvis, legs) and skin (head, neck, hands). Each rig uses its own copies of these materials.
@export_flags("Top", "Bottom", "Skin") var skin_color_parts := 3

const TINTS: PackedFloat32Array = [0.55, 0.42, 0.68, 0.34, 0.6, 0.47, 0.76, 0.28]
## PBZ-133: the marker's grip (its origin) from the right glove's centre, in the aim frame: inward,
## so both gloves close on it.
const MARKER_OFFSET := Vector3(-0.07, 0.0, 0.0)
## PBZ-133: the first-person view model's grip in camera space (lower right, clear of the crosshair).
const FP_GRIP := Vector3(0.21, -0.4, -0.36)
## PBZ-134: animation amounts. Spine lean (rad) of the slide (backwards), a dodge (into it) and a hit
## (away from it); the jump's knee tuck (m); the shot's kick of the hands (aim frame) and of the view
## model (camera space, m); how long a hit makes an airborne character flail (s); the first-person
## raise at a new life (s).
const SLIDE_LEAN := 0.3
const DODGE_LEAN := 0.16
const HIT_LEAN := 0.14
const JUMP_TUCK := 0.16
const FIRE_KICK := 0.03
const FP_KICK := 0.025
const FLAIL_SEC := 1.2
const RAISE_SEC := 0.35

var _pelvis: Node3D
var _spine: Node3D
var _neck: Node3D
var _head: Node3D
var _head_meshes: Array[GeometryInstance3D] = []
var _limbs := {}  # "arm_-1" -> [upper, lower, hand], "leg_1" -> [thigh, shin, foot]
var _top: Material
var _bottom: Material
var _base_colors := {}  # material -> its colour before any skin colour (neutral appearance)
var _shade := 0
var _skin_color: Variant = null

var _move_blend := 0.0
var _sprint_blend := 0.0
var _air_blend := 0.0
var _hold_blend := 0.0
var _last_hold := Vector3.ZERO
var _breath := 0.0
var _turn_phase := 0.0
var _turn_blend := 0.0
var _action := &""
var _action_t := 0.0
var _action_point := Vector3.ZERO
var _land_t := 10.0
var _land_strength := 0.0
# PBZ-133: the held marker (world view), the first-person view model and the world-view arm meshes.
var _marker: MarkerModel
var _fp_gear: Node3D
var _fp_marker: MarkerModel
var _arm_meshes: Array[GeometryInstance3D] = []
var _equipment: Loadout
# PBZ-134: seconds since each one-shot action (large = idle), the hit's push direction (rig space,
# horizontal) and the slide and lowering blends.
var _jump_t := 10.0
var _dodge_t := 10.0
var _fire_t := 10.0
var _hit_t := 10.0
var _hit_dir := Vector3.BACK
var _equip_t := 10.0
var _raise_t := 10.0
var _slide_blend := 0.0
var _lower_blend := 0.0
var _flail_blend := 0.0
var _anim_clock := 0.0


func _ready() -> void:
	if proportions:
		_adopt(proportions)
	_build()


## PBZ-027: takes the joint lengths from the stickman proportions.
func _adopt(p: StickmanProportions) -> void:
	hip_height = p.pelvis_height
	crouch_hip_height = p.crouch_pelvis_min
	hip_half_width = p.hip_half_width
	thigh_length = p.leg_segment()
	shin_length = p.leg_segment()
	ankle_height = p.ankle_height
	torso_length = p.torso_length()
	shoulder_half_width = p.shoulder_half_width
	# One length per bone for both arms: the longer side, so both hands reach their holding pose.
	upper_arm_length = maxf((p.right_elbow - Vector3(p.shoulder_half_width, 0.0, 0.0)).length(),
		(p.left_elbow + Vector3(p.shoulder_half_width, 0.0, 0.0)).length())
	forearm_length = maxf((p.right_hand - p.right_elbow).length(), (p.left_hand - p.left_elbow).length())
	neck_length = maxf(0.0, p.head_center_height(standing_height) - p.head_radius - p.shoulder_height)
	head_radius = p.head_radius


## First person (the local character): the head moves to PlayerCamera.SELF_LAYER, which the
## player's camera skips while other cameras (PBZ-103 portal views) show it; it always casts its
## shadow.
func set_view_mode(local_first_person: bool) -> void:
	super.set_view_mode(local_first_person)
	for mesh in _head_meshes:
		mesh.layers = PlayerCamera.SELF_LAYER if local_first_person else 1
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if proportions == null:
		return
	# PBZ-133: in first person the world-view arms and marker leave the player's camera (others,
	# portal views and shadows keep them); the view model takes their place.
	var layer := PlayerCamera.SELF_LAYER if local_first_person else 1
	for mesh in _arm_meshes:
		mesh.layers = layer
	if _marker != null:
		_marker.set_view(layer, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	if local_first_person and _fp_gear == null:
		_build_view_model()
	elif not local_first_person and _fp_gear != null:
		_fp_gear.queue_free()
		_fp_gear = null
		_fp_marker = null


## PBZ-133: shows the marker, hopper, tank and barrel of `loadout` (null: the starting set) on the
## world-view marker and the first-person view model.
func set_equipment(loadout: Loadout) -> void:
	_equipment = loadout
	var before := _marker.signature if _marker != null else ""
	if _marker != null:
		_marker.build(loadout, _top)
	if _fp_marker != null:
		_fp_marker.build(loadout, _top)
	if before != "" and _marker.signature != before:
		play_action(&"equip")  # PBZ-134: show the new equipment off


## PBZ-133: the muzzle as drawn: the view model's in first person, else the held marker's.
func muzzle_position() -> Variant:
	if _fp_marker != null and _fp_marker.is_inside_tree():
		return _fp_marker.to_global(_fp_marker.muzzle())
	if _marker != null and _marker.is_inside_tree():
		return _marker.to_global(_marker.muzzle())
	return null


func set_tint(index: int) -> void:
	_shade = index
	if _top and _skin_color == null:
		var g := TINTS[posmod(index, TINTS.size())]
		tint_material(_top, Color(g, g, g))


## Just above the skull, following crouching and leaning; horizontally centred on the character
## so the nameplate does not swing with the head (CharacterRig.nameplate_anchor).
func nameplate_anchor() -> Vector3:
	if _head == null:
		return super()
	var above := head_radius * (1.1 if proportions else 2.1)  # stickman: the head joint is the sphere's centre
	return Vector3(global_position.x, _head.global_position.y + above, global_position.z)


func set_skin_color(color: Variant) -> void:
	_skin_color = color if color is Color else null
	if _top == null:
		return
	for entry: Array in [[_top, 1], [_bottom, 2], [skin_material, 4]]:
		var material: Material = entry[0]
		if skin_color_parts & int(entry[1]):
			tint_material(material, _skin_color if _skin_color != null else _base_colors.get(material, Color.WHITE))
	if _skin_color == null:
		set_tint(_shade)


func play_action(action: StringName, point: Vector3 = Vector3.ZERO, strength: float = 1.0) -> void:
	match action:
		&"land":
			_land_t = 0.0
			_land_strength = clampf(strength, 0.0, 1.0)
		&"reach", &"throw", &"drop":
			_action = action
			_action_t = 0.0
			_action_point = point
		&"jump":
			_jump_t = 0.0
		&"dodge":
			_dodge_t = 0.0
		&"fire":
			_fire_t = 0.0
		&"hit":
			# Pushed away from the impact (horizontal, rig space); straight back without a point.
			var away := to_local(point) if point.is_finite() and point != Vector3.ZERO and is_inside_tree() else Vector3.FORWARD
			away = -Vector3(away.x, 0.0, away.z)
			_hit_dir = away.normalized() if away.length() > 0.01 else Vector3.BACK
			_hit_t = 0.0
		&"equip":
			_equip_t = 0.0
		&"raise":
			_raise_t = 0.0


func update_pose(delta: float) -> void:
	if _pelvis == null:
		return
	var horizontal := Vector3(velocity_local.x, 0.0, velocity_local.z)
	var speed := horizontal.length()
	var move_dir := horizontal / speed if speed > 0.05 else Vector3.FORWARD
	var moving := gait != PlayerCharacter.Gait.IDLE
	_move_blend = move_toward(_move_blend, clampf(speed / 3.0, 0.0, 1.0) if moving else 0.0, delta * 5.0)
	# PBZ-010: no sprint gait; the running pose blends in with horizontal speed (fast movement).
	_sprint_blend = move_toward(_sprint_blend, clampf((velocity_local.length() - 4.0) / 3.0, 0.0, 1.0), delta * 4.0)
	_air_blend = move_toward(_air_blend, 0.0 if grounded else 1.0, delta * 6.0)
	_hold_blend = move_toward(_hold_blend, 1.0 if hold_point != null else 0.0, delta * 7.0)
	if hold_point != null:
		_last_hold = hold_point
	_breath += delta * breathing_rate
	var turning := not moving and grounded and absf(yaw_rate) > 1.2
	_turn_blend = move_toward(_turn_blend, 1.0 if turning else 0.0, delta * 6.0)
	if turning:
		_turn_phase += minf(absf(yaw_rate), 6.0) * delta * 2.2
	_land_t += delta
	if _action != &"":
		_action_t += delta
		if _action_t > 0.6:
			_action = &""
	# PBZ-134: one-shot actions, slide, knocked flight and lowering.
	_anim_clock += delta
	_jump_t += delta
	_dodge_t += delta
	_fire_t += delta
	_hit_t += delta
	_equip_t += delta
	_raise_t += delta
	_slide_blend = move_toward(_slide_blend, 1.0 if sliding and grounded else 0.0, delta * 8.0)
	_lower_blend = move_toward(_lower_blend, 1.0 if lowered else 0.0, delta * 4.0)
	_flail_blend = move_toward(_flail_blend, 1.0 if not grounded and _hit_t < FLAIL_SEC else 0.0, delta * 6.0)
	var jump_w := _envelope(_jump_t, 0.08, 0.12, 0.3) * _air_blend
	var dodge_w := _envelope(_dodge_t, 0.05, 0.1, 0.25)
	var hit_w := _envelope(_hit_t, 0.04, 0.05, 0.3)
	var crouch := crouch_amount

	# Pelvis: height (crouch, walking bob, landing dip) and forward lean.
	var hip_y := lerpf(hip_height, crouch_hip_height, crouch)
	var pelvis_back := 0.07 * crouch
	var lean := deg_to_rad(24.0) * crouch + deg_to_rad(9.0) * _sprint_blend * _move_blend
	if proportions:
		# PBZ-027: the posture of the hit volumes (upright standing, forward lean when crouched).
		var torso := StickmanHitboxes.torso(proportions, standing_height, crouch_height, crouch)
		hip_y = torso.x
		pelvis_back = torso.y
		lean = atan2(torso.y, torso.z - torso.x)
	elif not first_person:
		lean -= look_pitch * 0.2
	hip_y -= 0.03 * _move_blend * absf(cos(gait_phase))
	hip_y -= _land_strength * 0.14 * _envelope(_land_t, 0.05, 0.0, 0.3)
	hip_y += 0.08 * _air_blend
	hip_y -= 0.04 * _slide_blend
	_pelvis.position = Vector3(0.0, hip_y, pelvis_back)
	# PBZ-134: the slide leans back, a dodge into its direction, a hit away from the impact.
	lean -= SLIDE_LEAN * _slide_blend
	_spine.rotation.x = -lean + DODGE_LEAN * dodge_w * move_dir.z + HIT_LEAN * hit_w * _hit_dir.z
	_spine.rotation.z = -DODGE_LEAN * dodge_w * move_dir.x - HIT_LEAN * hit_w * _hit_dir.x
	var breath := sin(_breath) * (1.0 - _move_blend)
	_spine.scale = Vector3(1.0 + 0.008 * breath, 1.0 + 0.006 * breath, 1.0 + 0.02 * breath)
	if proportions:
		_neck.rotation.x = lean  # the neck stays upright: the head sits above the shoulders
		_head.rotation.x = clampf(look_pitch, -1.3, 1.3)
	else:
		_head.rotation.x = clampf(look_pitch + lean, -1.3, 1.3)

	# Legs.
	var stride := lerpf(stride_walk, stride_sprint, _sprint_blend) * _move_blend * (1.0 - 0.35 * crouch)
	var lift := lerpf(lift_walk, lift_sprint, _sprint_blend) * _move_blend * (1.0 - 0.4 * crouch)
	for side: int in [-1, 1]:
		var phase := gait_phase + (0.0 if side < 0 else PI)
		var foot := Vector3(side * hip_half_width * (1.0 + 0.5 * crouch), ankle_height, -0.04 * crouch)
		foot += move_dir * (stride * cos(phase))
		foot.y += maxf(0.0, -sin(phase)) * lift
		foot.y += maxf(0.0, sin(_turn_phase + (0.0 if side < 0 else PI))) * 0.06 * _turn_blend
		foot = foot.lerp(Vector3(side * hip_half_width, hip_y - 0.62, 0.12), _air_blend)
		# PBZ-134: knees tucked after a jump, legs trailing a dodge, splayed in a knocked flight; in a
		# slide the right leg reaches ahead along the ground and the left folds under the body.
		foot.y += JUMP_TUCK * jump_w
		foot += (-move_dir * 0.22 + Vector3(0.0, 0.08, 0.0)) * dodge_w
		foot += Vector3(side * 0.12, 0.05 * sin(_anim_clock * 9.0 + side), 0.0) * _flail_blend
		var slide_foot := Vector3(side * hip_half_width, ankle_height, 0.0)
		slide_foot += move_dir * (0.5 if side > 0 else -0.12)
		slide_foot.y += 0.0 if side > 0 else 0.1
		foot = foot.lerp(slide_foot, _slide_blend)
		var hip := _pelvis.position + Vector3(side * hip_half_width, 0.0 if proportions else -0.05, 0.0)
		var bones: Array = _limbs["leg_%d" % side]
		var knee := _ik(hip, foot, thigh_length, shin_length, Vector3(side * 0.15, 0.0, -1.0))
		var ankle := _ik_end(hip, foot, thigh_length, shin_length)
		_place(bones[0], hip, knee, Vector3(0.0, 0.0, -1.0))
		_place(bones[1], knee, ankle, Vector3(0.0, 0.0, -1.0))
		(bones[2] as Node3D).position = ankle

	# Arms.
	var chest := _pelvis.transform * _spine.transform
	var view_local := global_transform.affine_inverse() * view_transform
	var swing := lerpf(arm_swing_walk, arm_swing_sprint, _sprint_blend) * _move_blend
	for side: int in [-1, 1]:
		var shoulder := chest * Vector3(side * shoulder_half_width, torso_length - (0.0 if proportions else 0.05), 0.0)
		var arm_phase := gait_phase + (PI if side < 0 else 0.0)
		var target: Vector3
		var pole: Vector3
		if proportions:
			# The marker-holding pose of the hit volumes, also in first person (PBZ-133: the player's
			# camera shows the view model instead of these arms).
			var pivot := chest * Vector3(0.0, torso_length, 0.0)
			var aim := Basis(Vector3.RIGHT, clampf(look_pitch, -proportions.arm_pitch_limit, proportions.arm_pitch_limit))
			target = pivot + aim * (proportions.right_hand if side > 0 else proportions.left_hand)
			target += move_dir * (0.25 * swing * cos(arm_phase))
			target.y += 0.01 * breath
			# PBZ-134: both hands kick back with a shot (the aim frame's +Z points at the body), lift
			# the marker to show new equipment off, are thrown out by a hit and windmill in a
			# knocked flight.
			target += aim * Vector3(0.0, 0.012, FIRE_KICK) * _envelope(_fire_t, 0.02, 0.0, 0.09)
			target += aim * Vector3(0.0, 0.08, -0.04) * _envelope(_equip_t, 0.25, 0.5, 0.3)
			target += Vector3(side * 0.1, 0.1, 0.0) * hit_w
			var wind := _anim_clock * 14.0 + (0.0 if side > 0 else PI)
			target += Vector3(side * 0.18, 0.2 + 0.12 * sin(wind), 0.12 * cos(wind)) * _flail_blend
			pole = aim * Vector3(side * 1.0, -0.6, 0.2)
		elif first_person:
			var local := Vector3(side * fp_hand_position.x, fp_hand_position.y, fp_hand_position.z)
			local += Vector3(side * fp_hand_offset.x, fp_hand_offset.y, fp_hand_offset.z)
			local += Vector3(0.0, 0.012 * sin(2.0 * arm_phase), 0.05 * cos(arm_phase)) * _move_blend
			target = view_local * local
			pole = view_local.basis * Vector3(side * 0.8, -1.0, 0.3)
		else:
			target = shoulder + Vector3(side * (0.06 + 0.18 * _air_blend), -0.55 + 0.14 * _sprint_blend + 0.2 * _air_blend, -0.15 * crouch - 0.08 * _sprint_blend)
			target += move_dir * (swing * cos(arm_phase))
			target.y += 0.01 * breath
			pole = Vector3(side * 0.4, -0.3, 1.0)
		if _hold_blend > 0.0:
			var right := view_transform.basis.x.normalized()
			var grip := to_local(_last_hold + right * side * (hold_radius + 0.02) + Vector3(0.0, -0.04, 0.0))
			target = target.lerp(grip, _hold_blend)
			pole = pole.lerp(Vector3(side, -0.7, 0.3), _hold_blend)
		target = _apply_action(side, target, shoulder, view_local)
		var bones: Array = _limbs["arm_%d" % side]
		var elbow := _ik(shoulder, target, upper_arm_length, forearm_length, pole)
		var wrist := _ik_end(shoulder, target, upper_arm_length, forearm_length)
		_place(bones[0], shoulder, elbow, pole)
		_place(bones[1], elbow, wrist, pole)
		_place(bones[2], wrist, wrist + (wrist - elbow).normalized() * 0.08, pole)
	_pose_equipment(view_local, move_dir, jump_w, dodge_w, hit_w)


## PBZ-133: the held marker follows the right glove with the aim; the first-person view model
## follows the camera (sway, walking bob) and drops out of view while an object is held. PBZ-134:
## the world marker turns to show new equipment off; the view model kicks back with each shot (only
## the model: the aim never moves), dips with jumps and landings, lags behind a dodge, tilts low in a
## slide, jolts with a hit, turns toward the camera to show new equipment, stays lowered while
## respawning and rises at the new life.
func _pose_equipment(view_local: Transform3D, move_dir: Vector3, jump_w: float, dodge_w: float, hit_w: float) -> void:
	var equip_w := _envelope(_equip_t, 0.25, 0.5, 0.3)
	if _marker != null:
		var aim := Basis(Vector3.RIGHT, clampf(look_pitch, -proportions.arm_pitch_limit, proportions.arm_pitch_limit))
		var grip := (_limbs["arm_1"][2] as Node3D).position
		var show := Basis(Vector3.UP, 0.6 * equip_w) * Basis(Vector3.BACK, 0.35 * equip_w)
		_marker.transform = Transform3D(aim * show, grip + aim * MARKER_OFFSET)
		_marker.visible = _hold_blend < 0.5
	if _fp_gear != null:
		var bob := Vector3(0.0, 0.008 * sin(2.0 * gait_phase), 0.015 * cos(gait_phase)) * _move_blend
		var away := maxf(maxf(_hold_blend, _lower_blend), 1.0 - smoothstep(0.0, RAISE_SEC, _raise_t))
		var lower := Vector3(0.0, -0.45, 0.1) * away
		var kick := _envelope(_fire_t, 0.02, 0.0, 0.09)
		var land := _land_strength * _envelope(_land_t, 0.05, 0.0, 0.3)
		var offset := Vector3(0.0, 0.006, FP_KICK) * kick
		offset.y -= 0.03 * jump_w + 0.04 * land + 0.03 * _slide_blend
		offset += Vector3(-move_dir.x * 0.06, 0.0, -move_dir.z * 0.04) * dodge_w
		offset += Vector3(_hit_dir.x * 0.03, 0.02, _hit_dir.z * 0.03) * hit_w + Vector3(-0.06, 0.04, 0.02) * equip_w
		var turn := Basis.from_euler(Vector3(0.05 * kick + 0.15 * equip_w, 0.5 * equip_w,
			0.12 * dodge_w * move_dir.x + 0.12 * _slide_blend + 0.08 * hit_w * _hit_dir.x + 0.3 * equip_w))
		_fp_gear.transform = view_local * Transform3D(turn, FP_GRIP + fp_hand_offset + bob + lower + offset)


func _apply_action(side: int, target: Vector3, shoulder: Vector3, view_local: Transform3D) -> Vector3:
	var t := _action_t
	match _action:
		&"reach":
			if side < 0 and _hold_blend < 0.5:
				return target
			var goal := to_local(_action_point)
			var dir := goal - shoulder
			var reach := minf(dir.length(), (upper_arm_length + forearm_length) * 0.95)
			return target.lerp(shoulder + dir.normalized() * reach, _envelope(t, 0.15, 0.1, 0.2))
		&"throw":
			var forward := -view_local.basis.z.normalized()
			var back := _envelope(t, 0.08, 0.0, 0.08)
			var push := _envelope(t - 0.08, 0.1, 0.06, 0.2)
			return target - forward * 0.12 * back + (forward * 0.35 + Vector3.UP * 0.08) * push
		&"drop":
			return target + Vector3(side * 0.12, -0.18, 0.0) * _envelope(t, 0.08, 0.07, 0.15)
	return target


## Smooth 0..1..0 weight: rises over attack, holds, falls over release.
static func _envelope(t: float, attack: float, hold: float, release: float) -> float:
	if t <= 0.0:
		return 0.0
	var w := 0.0
	if t < attack:
		w = t / attack
	elif t < attack + hold:
		w = 1.0
	elif t < attack + hold + release:
		w = 1.0 - (t - attack - hold) / release
	return smoothstep(0.0, 1.0, w)


## Two-bone IK: position of the middle joint (knee/elbow) bending towards pole.
static func _ik(root: Vector3, target: Vector3, a: float, b: float, pole: Vector3) -> Vector3:
	var to_target := target - root
	var d := clampf(to_target.length(), 0.001, a + b - 0.001)
	var dir := to_target.normalized() if to_target.length() > 0.0001 else Vector3.DOWN
	var cos_a := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var bend := pole - dir * pole.dot(dir)
	if bend.length() < 0.0001:
		bend = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.UP)
	return root + dir * (a * cos_a) + bend.normalized() * (a * sqrt(1.0 - cos_a * cos_a))


## End position of a two-bone chain (the target, pulled in when out of reach).
static func _ik_end(root: Vector3, target: Vector3, a: float, b: float) -> Vector3:
	var to_target := target - root
	var d := to_target.length()
	return target if d < a + b - 0.001 else root + to_target / maxf(d, 0.0001) * (a + b - 0.001)


## Orients a bone node so its -Z axis runs from `from` to `to`.
static func _place(bone: Node3D, from: Vector3, to: Vector3, up_hint: Vector3) -> void:
	var dir := to - from
	if dir.length_squared() < 0.000001:
		return
	var n := dir.normalized()
	var up := up_hint.normalized() if up_hint.length() > 0.0001 else Vector3.UP
	if absf(n.dot(up)) > 0.98:
		up = Vector3.UP if absf(n.y) < 0.9 else Vector3.BACK
	bone.transform = Transform3D(Basis.looking_at(n, up), from)


# --- Construction -------------------------------------------------------------------------

func _build() -> void:
	# Own copies of every material a skin colour may change (never the shared scene resources).
	skin_material = _material(skin_material, 0.72)
	if skin_color_parts & 4:
		skin_material = skin_material.duplicate()
	if proportions:
		# PBZ-133: cel materials (CharacterLook), the team colour on this rig's own copy.
		_top = CharacterLook.team(Color(TINTS[0], TINTS[0], TINTS[0]))
		_bottom = CharacterLook.team(Color(0.3, 0.3, 0.3))
	else:
		_top = _material(top_material, TINTS[0]).duplicate()
		_bottom = _material(bottom_material, 0.3).duplicate()
	for material: Material in [_top, _bottom, skin_material]:
		_base_colors[material] = material_color(material)
	shoe_material = _material(shoe_material, 0.16)
	face_material = _material(face_material, 0.1)
	_pelvis = _joint(self, "Pelvis", Vector3(0.0, hip_height, 0.0))
	_spine = _joint(_pelvis, "Spine", Vector3.ZERO)
	if proportions:
		_build_stickman_body()
		update_pose(0.0)
		return
	_add_mesh(_pelvis, _box(Vector3(0.34, 0.16, 0.2)), Vector3(0.0, -0.02, 0.0), _bottom)
	_add_mesh(_spine, _box(Vector3(0.38, torso_length, 0.22)), Vector3(0.0, torso_length * 0.5, 0.0), _top)
	_neck = _joint(_spine, "Neck", Vector3(0.0, torso_length, 0.0))
	var neck := CylinderMesh.new()
	neck.top_radius = 0.05
	neck.bottom_radius = 0.06
	neck.height = neck_length + 0.04
	_head_meshes.append(_add_mesh(_neck, neck, Vector3(0.0, neck_length * 0.5, 0.0), skin_material))
	_head = _joint(_neck, "Head", Vector3(0.0, neck_length, 0.0))
	var skull := SphereMesh.new()
	skull.radius = head_radius
	skull.height = head_radius * 2.1
	_head_meshes.append(_add_mesh(_head, skull, Vector3(0.0, head_radius, 0.0), skin_material))
	# A dark band across the eyes shows which way the character faces.
	_head_meshes.append(_add_mesh(_head, _box(Vector3(0.16, 0.035, 0.03)), Vector3(0.0, head_radius * 1.05, -head_radius * 0.92), face_material))
	for side: int in [-1, 1]:
		_limbs["arm_%d" % side] = [
			_bone("UpperArm", upper_arm_length, 0.052, _top),
			_bone("Forearm", forearm_length, 0.045, _top),
			_hand(),
		]
		var foot := _joint(self, "Foot", Vector3.ZERO)
		_add_mesh(foot, _box(Vector3(0.1, 0.07, 0.27)), Vector3(0.0, -0.035, -0.08), shoe_material)
		_limbs["leg_%d" % side] = [
			_bone("Thigh", thigh_length, 0.075, _bottom),
			_bone("Shin", shin_length, 0.058, _bottom),
			foot,
		]
	update_pose(0.0)


## PBZ-027: the stickman (StickmanProportions), same sizes as the hit volumes (StickmanHitboxes).
## PBZ-133: the final model of the character sheet: dark pelvis knot, team-coloured stick torso,
## dark neck and stick limbs, the masked team-coloured head (StickmanModel.build_head, joint at the
## sphere's centre, facing -Z), team gloves and boots with white soles, and the held marker.
func _build_stickman_body() -> void:
	var p := proportions
	var dark := CharacterLook.material("dark")
	_add_mesh(_pelvis, _sphere(p.torso_radius * 1.15), Vector3.ZERO, dark)
	_add_mesh(_spine, _stick(torso_length, p.torso_radius), Vector3(0.0, torso_length * 0.5, 0.0), _top)
	_neck = _joint(_spine, "Neck", Vector3(0.0, torso_length, 0.0))
	_head_meshes.append(_add_mesh(_neck, _stick(neck_length, p.torso_radius * 0.6), Vector3(0.0, neck_length * 0.5, 0.0), dark))
	_head = _joint(_neck, "Head", Vector3(0.0, neck_length + p.head_radius, 0.0))
	_head_meshes.append_array(StickmanModel.build_head(_head, p.head_radius, _top))
	for side: int in [-1, 1]:
		var hand := _joint(self, "Hand", Vector3.ZERO)
		_arm_meshes.append_array(StickmanModel.build_glove(hand, p.glove_radius, side, _top))
		_limbs["arm_%d" % side] = [_bone("UpperArm", upper_arm_length, p.arm_radius, dark), _bone("Forearm", forearm_length, p.arm_radius, dark), hand]
		for bone: Node3D in [_limbs["arm_%d" % side][0], _limbs["arm_%d" % side][1]]:
			for mesh in bone.get_children():
				_arm_meshes.append(mesh as GeometryInstance3D)
		var boot := _joint(self, "Foot", Vector3.ZERO)
		StickmanModel.build_boot(boot, p, ankle_height, _top)
		_limbs["leg_%d" % side] = [_bone("Thigh", thigh_length, p.leg_radius, dark), _bone("Shin", shin_length, p.leg_radius, dark), boot]
	_marker = MarkerModel.new()
	_marker.name = "Marker"
	add_child(_marker)
	_marker.build(_equipment, _top)


## PBZ-133: the first-person view model in camera space (its origin at FP_GRIP): the marker and
## both gloves on it, with forearms reaching off screen; only the player's camera shows it
## (VIEW_MODEL_LAYER) and it casts no shadow (the world-view arms keep theirs).
func _build_view_model() -> void:
	var p := proportions
	_fp_gear = Node3D.new()
	_fp_gear.name = "ViewModel"
	add_child(_fp_gear)
	_fp_marker = MarkerModel.new()
	_fp_marker.name = "Marker"
	_fp_gear.add_child(_fp_marker)
	_fp_marker.build(_equipment, _top)
	_fp_marker.set_view(PlayerCamera.VIEW_MODEL_LAYER, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var dark := CharacterLook.material("dark")
	for side: int in [1, -1]:
		var glove := Vector3(0.065, -0.005, 0.01) if side > 0 else MarkerModel.FORE + Vector3(-0.045, -0.035, 0.0)
		var elbow := glove + (Vector3(0.22, -0.5, 0.55) if side > 0 else Vector3(-0.3, -0.5, 0.45))
		var hand := Node3D.new()
		hand.name = "Glove_%d" % side
		_fp_gear.add_child(hand)
		_place(hand, glove, glove + (glove - elbow).normalized() * 0.08, Vector3.UP)
		StickmanModel.build_glove(hand, p.glove_radius, side, _top)
		var forearm := Node3D.new()
		forearm.name = "Forearm_%d" % side
		_fp_gear.add_child(forearm)
		var length := elbow.distance_to(glove)
		var stick := _add_mesh(forearm, _stick(length, p.arm_radius), Vector3(0.0, 0.0, -length * 0.5), dark)
		stick.rotation.x = -PI * 0.5
		_place(forearm, elbow, glove, Vector3.UP)
	for mesh in _fp_gear.find_children("*", "GeometryInstance3D", true, false):
		(mesh as GeometryInstance3D).layers = PlayerCamera.VIEW_MODEL_LAYER
		(mesh as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _stick(length: float, radius: float) -> CapsuleMesh:
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = length + 2.0 * radius
	capsule.radial_segments = 12
	capsule.rings = 4
	return capsule


func _sphere(radius: float) -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 24
	sphere.rings = 12
	return sphere


func _material(material: Material, gray: float) -> Material:
	if material:
		return material
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(gray, gray, gray)
	m.roughness = 0.85
	return m


func _joint(parent: Node3D, joint_name: String, position_: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = joint_name
	node.position = position_
	parent.add_child(node)
	return node


func _bone(bone_name: String, length: float, radius: float, material: Material) -> Node3D:
	var bone := _joint(self, bone_name, Vector3.ZERO)
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = maxf(length + radius, radius * 2.0)
	capsule.radial_segments = 10
	capsule.rings = 3
	var mesh := _add_mesh(bone, capsule, Vector3(0.0, 0.0, -length * 0.5), material)
	mesh.rotation.x = -PI * 0.5
	return bone


## Flat mitten-shaped hand in skin colour, distinct from the sleeve.
func _hand() -> Node3D:
	var hand := _joint(self, "Hand", Vector3.ZERO)
	_add_mesh(hand, _box(Vector3(0.085, 0.035, 0.11)), Vector3(0.0, 0.0, -0.04), skin_material)
	_add_mesh(hand, _box(Vector3(0.025, 0.025, 0.05)), Vector3(-0.045, 0.01, -0.02), skin_material)
	return hand


func _box(size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	return box


func _add_mesh(parent: Node3D, mesh: Mesh, position_: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = position_
	instance.material_override = material
	parent.add_child(instance)
	return instance
