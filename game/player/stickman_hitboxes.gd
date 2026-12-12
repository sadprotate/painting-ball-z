class_name StickmanHitboxes
extends RefCounted
## PBZ-027 (CMB-09, GAME.md §4.1/§13): the stickman's hit volumes and the swept test projectiles use
## against them. Movement collision stays the inherited capsule; these volumes only decide what a
## projectile hits and whether it is a headshot.
##
## A pose is a pure function of replicated state (feet transform with the body yaw, crouch amount,
## aim pitch) and StickmanProportions, so every peer computes the same volumes for the same state
## and a past state can be posed again. Volumes are capsules (segment + radius; a sphere when both
## ends meet): the head sphere (mask included, the largest), torso, upper arms, forearms, gloves,
## thighs, shins and boots. The marker is not a volume. Swept tests are analytic (segment against
## capsule), so a projectile of any speed cannot pass through a thin limb between two frames.

enum Part { HEAD, BODY }
## Batch 02: only invisible body projectile volumes; rig and movement collision are unchanged.
const BODY_WIDTH_SCALE := 1.25

const NAMES: Array[StringName] = [&"head", &"torso", &"upper_arm_r", &"forearm_r", &"glove_r",
	&"upper_arm_l", &"forearm_l", &"glove_l", &"thigh_r", &"shin_r", &"boot_r", &"thigh_l", &"shin_l", &"boot_l"]
## PBZ-158 (extent): poses sampled over the crouch amount and the aim pitch, and the margin added to
## what they reach (it covers the poses between the samples: unit test_pose_culling poses random
## ones against the bound).
const EXTENT_CROUCH_STEPS := 10
const EXTENT_PITCH_STEPS := 24
const EXTENT_MARGIN := 0.25

static var _extents := {}


## One posed set of volumes in global space. Index 0 is the head (it wins exact ties).
class Pose:
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	var radius := PackedFloat32Array()
	## Bounding sphere of every volume (early rejection of distant segments).
	var center := Vector3.ZERO
	var bound := 0.0

	func size() -> int:
		return a.size()

	func part(index: int) -> StickmanHitboxes.Part:
		return StickmanHitboxes.Part.HEAD if index == 0 else StickmanHitboxes.Part.BODY

	func _add(from: Vector3, to: Vector3, r: float) -> void:
		a.append(from)
		b.append(to)
		radius.append(r)


## Torso of the pose in rig space: Vector3(pelvis height, pelvis set back (+Z), shoulder height).
## Standing, the stick is upright; crouching lowers the shoulders with the head and, once the
## pelvis reaches crouch_pelvis_min, leans the torso forward (pelvis back) instead of sinking.
static func torso(p: StickmanProportions, standing_height: float, crouch_height: float, crouch: float) -> Vector3:
	var drop := clampf(crouch, 0.0, 1.0) * maxf(0.0, standing_height - crouch_height)
	var length := p.torso_length()
	var shoulder_y := p.shoulder_height - drop
	var pelvis_y := maxf(p.pelvis_height - drop, minf(p.crouch_pelvis_min, p.pelvis_height))
	var rise := clampf(shoulder_y - pelvis_y, 0.0, length)
	return Vector3(shoulder_y - rise, sqrt(maxf(0.0, length * length - rise * rise)), shoulder_y)


## Poses the volumes of a body whose feet are at `xform` (rotation = body yaw). `crouch` 0..1 is
## PlayerCharacter.crouch_amount, `pitch` the aim pitch in radians (positive up).
static func pose(p: StickmanProportions, xform: Transform3D, standing_height: float, crouch_height: float,
		crouch: float, pitch: float) -> Pose:
	var out := Pose.new()
	var t := torso(p, standing_height, crouch_height, crouch)
	var drop := clampf(crouch, 0.0, 1.0) * maxf(0.0, standing_height - crouch_height)
	var head := Vector3(0.0, p.head_center_height(standing_height) - drop, -p.head_forward)
	var pelvis := Vector3(0.0, t.x, t.y)
	var shoulders := Vector3(0.0, t.z, 0.0)
	out._add(head, head, p.head_radius)
	out._add(pelvis, shoulders, p.torso_radius)
	# Arms: the holding pose turns with the aim pitch about the shoulder line.
	var aim := Basis(Vector3.RIGHT, clampf(pitch if is_finite(pitch) else 0.0, -p.arm_pitch_limit, p.arm_pitch_limit))
	for side: int in [1, -1]:
		var shoulder := shoulders + Vector3(side * p.shoulder_half_width, 0.0, 0.0)
		var elbow := shoulders + aim * (p.right_elbow if side > 0 else p.left_elbow)
		var hand := shoulders + aim * (p.right_hand if side > 0 else p.left_hand)
		out._add(shoulder, elbow, p.arm_radius)
		out._add(elbow, hand, p.arm_radius)
		out._add(hand, hand, p.glove_radius)
	# Legs: hip to ankle with the knee bent forward (equal thigh and shin), boots on the ground.
	var segment := p.leg_segment()
	for side: int in [1, -1]:
		var hip := pelvis + Vector3(side * p.hip_half_width, 0.0, 0.0)
		var ankle := Vector3(side * p.hip_half_width, p.ankle_height, 0.0)
		var span := hip - ankle
		var d := span.length()
		var knee := (hip + ankle) * 0.5
		if d > 0.0001 and d < 2.0 * segment:
			var u := span / d
			knee += Vector3(0.0, u.z, -u.y) * sqrt(segment * segment - d * d * 0.25)
		out._add(hip, knee, p.leg_radius)
		out._add(knee, ankle, p.leg_radius)
		out._add(Vector3(side * p.hip_half_width, p.boot_radius, p.boot_heel), Vector3(side * p.hip_half_width, p.boot_radius, -p.boot_toe), p.boot_radius)
	# To global space and the bounding sphere.
	var low := Vector3.INF
	var high := -Vector3.INF
	for i in out.size():
		if i > 0:
			out.radius[i] *= BODY_WIDTH_SCALE
		out.a[i] = xform * out.a[i]
		out.b[i] = xform * out.b[i]
		var r := Vector3.ONE * out.radius[i]
		low = low.min(out.a[i] - r).min(out.b[i] - r)
		high = high.max(out.a[i] + r).max(out.b[i] + r)
	out.center = (low + high) * 0.5
	out.bound = (high - low).length() * 0.5
	return out


## PBZ-158: how far the volumes of any pose reach from the feet (any yaw, crouch and pitch; radii
## included): Vector3(horizontal distance from the vertical through the feet, lowest height, highest
## height) relative to the feet, with EXTENT_MARGIN. Cached per proportions and heights.
static func extent(p: StickmanProportions, standing_height: float, crouch_height: float) -> Vector3:
	var key := "%d %s %s" % [p.get_instance_id(), standing_height, crouch_height]
	var known: Variant = _extents.get(key)
	if known is Vector3:
		return known
	var reach := 0.0
	var low := INF
	var high := -INF
	for ci in EXTENT_CROUCH_STEPS + 1:
		for pi in EXTENT_PITCH_STEPS + 1:
			var pitch := lerpf(-p.arm_pitch_limit, p.arm_pitch_limit, float(pi) / EXTENT_PITCH_STEPS)
			var posed := pose(p, Transform3D.IDENTITY, standing_height, crouch_height, float(ci) / EXTENT_CROUCH_STEPS, pitch)
			for i in posed.size():
				var r := posed.radius[i]
				for e: Vector3 in [posed.a[i], posed.b[i]]:
					reach = maxf(reach, Vector2(e.x, e.z).length() + r)
					low = minf(low, e.y - r)
					high = maxf(high, e.y + r)
	var out := Vector3(reach + EXTENT_MARGIN, low - EXTENT_MARGIN, high + EXTENT_MARGIN)
	_extents[key] = out
	return out


## First volume a moving sphere of radius `extra` (the projectile; 0 for a ray) touches on the
## segment from → to. Returns {} or {index, part, name, t (0..1 along the segment), point (the
## sphere's centre at contact), normal}. A start already inside a volume hits it at t = 0.
static func intersect(pose_: Pose, from: Vector3, to: Vector3, extra: float = 0.0) -> Dictionary:
	if pose_ == null or not from.is_finite() or not to.is_finite():
		return {}
	var seg := to - from
	var length := seg.length()
	var dir := seg / length if length > 0.000001 else Vector3.FORWARD
	if _point_segment_distance(pose_.center, from, to) > pose_.bound + extra:
		return {}
	var best := INF
	var best_index := -1
	for i in pose_.size():
		var dist := capsule_entry(from, dir, length, pose_.a[i], pose_.b[i], pose_.radius[i] + extra)
		if dist >= 0.0 and dist < best:
			best = dist
			best_index = i
	if best_index < 0:
		return {}
	var point := from + dir * best
	var axis := closest_on_segment(point, pose_.a[best_index], pose_.b[best_index])
	var normal := point - axis
	normal = normal.normalized() if normal.length_squared() > 0.00000001 else -dir
	return {index = best_index, part = pose_.part(best_index), name = NAMES[best_index],
		t = best / length if length > 0.000001 else 0.0, point = point, normal = normal}


## Distance along the unit direction `dir` (at most `length`) at which the ray from `origin` first
## enters the capsule pa–pb of radius `r`; 0 if it starts inside; -1 if it does not enter.
static func capsule_entry(origin: Vector3, dir: Vector3, length: float, pa: Vector3, pb: Vector3, r: float) -> float:
	if _point_segment_distance(origin, pa, pb) <= r:
		return 0.0
	var best := INF
	var ba := pb - pa
	var baba := ba.dot(ba)
	if baba > 0.0000000001:
		# Lateral surface of the cylinder between the end caps.
		var oa := origin - pa
		var bard := ba.dot(dir)
		var baoa := ba.dot(oa)
		var a := baba - bard * bard
		if a > 0.0000000001:
			var b := baba * dir.dot(oa) - baoa * bard
			var c := baba * oa.dot(oa) - baoa * baoa - r * r * baba
			var h := b * b - a * c
			if h >= 0.0:
				var t := (-b - sqrt(h)) / a
				var y := baoa + t * bard
				if t >= 0.0 and y > 0.0 and y < baba:
					best = t
	# End spheres (the whole capsule for a sphere).
	for center: Vector3 in [pa, pb]:
		var oc := origin - center
		var half_b := oc.dot(dir)
		var h := half_b * half_b - (oc.dot(oc) - r * r)
		if h >= 0.0:
			var t := -half_b - sqrt(h)
			if t >= 0.0 and t < best:
				best = t
		if baba <= 0.0000000001:
			break
	return best if best <= length else -1.0


static func closest_on_segment(point: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 <= 0.0000000001:
		return a
	return a + ab * clampf((point - a).dot(ab) / len2, 0.0, 1.0)


static func _point_segment_distance(point: Vector3, a: Vector3, b: Vector3) -> float:
	return point.distance_to(closest_on_segment(point, a, b))
