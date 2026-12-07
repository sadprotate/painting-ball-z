class_name ProceduralHumanoidRig
extends CharacterRig
## Default placeholder character: a humanoid made of primitive meshes (head, torso, upper/lower
## arms, hands, thighs, shins, feet) on a joint hierarchy, animated procedurally. Arms and legs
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


func _ready() -> void:
	_build()


func set_view_mode(local_first_person: bool) -> void:
	super.set_view_mode(local_first_person)
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if local_first_person \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for mesh in _head_meshes:
		mesh.cast_shadow = mode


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
	return Vector3(global_position.x, _head.global_position.y + head_radius * 2.1, global_position.z)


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
	var crouch := crouch_amount

	# Pelvis: height (crouch, walking bob, landing dip) and forward lean.
	var hip_y := lerpf(hip_height, crouch_hip_height, crouch)
	hip_y -= 0.03 * _move_blend * absf(cos(gait_phase))
	hip_y -= _land_strength * 0.14 * _envelope(_land_t, 0.05, 0.0, 0.3)
	hip_y += 0.08 * _air_blend
	_pelvis.position = Vector3(0.0, hip_y, 0.07 * crouch)
	var lean := deg_to_rad(24.0) * crouch + deg_to_rad(9.0) * _sprint_blend * _move_blend
	if not first_person:
		lean -= look_pitch * 0.2
	_spine.rotation.x = -lean
	var breath := sin(_breath) * (1.0 - _move_blend)
	_spine.scale = Vector3(1.0 + 0.008 * breath, 1.0 + 0.006 * breath, 1.0 + 0.02 * breath)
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
		var hip := _pelvis.position + Vector3(side * hip_half_width, -0.05, 0.0)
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
		var shoulder := chest * Vector3(side * shoulder_half_width, torso_length - 0.05, 0.0)
		var arm_phase := gait_phase + (PI if side < 0 else 0.0)
		var target: Vector3
		var pole: Vector3
		if first_person:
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
	_top = _material(top_material, TINTS[0]).duplicate()
	_bottom = _material(bottom_material, 0.3).duplicate()
	for material: Material in [_top, _bottom, skin_material]:
		_base_colors[material] = material_color(material)
	shoe_material = _material(shoe_material, 0.16)
	face_material = _material(face_material, 0.1)
	_pelvis = _joint(self, "Pelvis", Vector3(0.0, hip_height, 0.0))
	_add_mesh(_pelvis, _box(Vector3(0.34, 0.16, 0.2)), Vector3(0.0, -0.02, 0.0), _bottom)
	_spine = _joint(_pelvis, "Spine", Vector3.ZERO)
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
