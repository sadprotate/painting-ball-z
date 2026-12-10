class_name PoseHistory
extends RefCounted
## PBZ-178 (combat.md "Networked projectile model"), host: the recent hit-pose inputs of one player
## (feet position, body yaw, crouch amount, aim pitch) in host milliseconds, for lag-compensated
## hit tests: a paintball is tested against each target as the shooter saw it, `rewind` earlier.
## Remote players are recorded as the host's proxy shows them (that is the state of
## `interpolation_delay_ms` earlier in host-mapped time, exactly what every client's proxy shows),
## the host's own player at the current time. Bounded: CAPACITY samples (1.5 s at 60 Hz).

const CAPACITY := 90
## PBZ-101: consecutive samples further apart than CUT_SPEED_SHARE × max_safe_speed over their time
## plus CUT_SLACK (a portal traversal, a teleport) are a cut: never interpolated, the nearer holds.
const CUT_SPEED_SHARE := 1.5
const CUT_SLACK := 0.5

var _t := PackedFloat64Array()
var _pos := PackedVector3Array()
var _yaw := PackedFloat32Array()
var _crouch := PackedFloat32Array()
var _pitch := PackedFloat32Array()
## PBZ-158: the bounding box of the recorded feet positions (rebuilt after a change, on demand).
var _box := AABB()
var _box_ready := false


func size() -> int:
	return _t.size()


func clear() -> void:
	_box_ready = false
	_t.clear()
	_pos.clear()
	_yaw.clear()
	_crouch.clear()
	_pitch.clear()


func newest_time() -> float:
	return _t[-1] if not _t.is_empty() else -INF


func oldest_time() -> float:
	return _t[0] if not _t.is_empty() else INF


## Appends a sample at host time `t` (ms). Older or equal times are ignored, unusable values too;
## a time far behind the newest one means a new clock (host migration): the history restarts.
func record(t: float, pos: Vector3, yaw: float, crouch: float, pitch: float) -> void:
	if not is_finite(t) or not pos.is_finite() or not is_finite(yaw) or not is_finite(crouch) or not is_finite(pitch):
		return
	if not _t.is_empty() and t <= _t[-1]:
		if t < _t[-1] - 5000.0:
			clear()
		else:
			return
	_box_ready = false
	_t.append(t)
	_pos.append(pos)
	_yaw.append(yaw)
	_crouch.append(clampf(crouch, 0.0, 1.0))
	_pitch.append(pitch)
	if _t.size() > CAPACITY:
		_t.remove_at(0)
		_pos.remove_at(0)
		_yaw.remove_at(0)
		_crouch.remove_at(0)
		_pitch.remove_at(0)


## {pos, yaw, crouch, pitch} at host time `t`, interpolated between the surrounding samples and held
## at the oldest/newest one outside the history; {} when empty. Across a cut (PBZ-101) the nearer
## sample in time holds instead: no hit volume sweeps across the arena between two places.
func sample(t: float) -> Dictionary:
	if _t.is_empty():
		return {}
	if not is_finite(t) or t <= _t[0]:
		return _at(0)
	if t >= _t[-1]:
		return _at(_t.size() - 1)
	var hi := _t.bsearch(t, true)
	var lo := hi - 1
	var f := (t - _t[lo]) / maxf(0.001, _t[hi] - _t[lo])
	if _pos[lo].distance_to(_pos[hi]) > Balance.active().max_safe_speed * CUT_SPEED_SHARE * (_t[hi] - _t[lo]) / 1000.0 + CUT_SLACK:
		return _at(lo if f < 0.5 else hi)
	return {pos = _pos[lo].lerp(_pos[hi], f), yaw = lerp_angle(_yaw[lo], _yaw[hi], f),
		crouch = lerpf(_crouch[lo], _crouch[hi], f), pitch = lerpf(_pitch[lo], _pitch[hi], f)}


## PBZ-158: whether a sphere of `radius` moving from `a` to `b` may touch this player's volumes in any
## pose `sample` can give: every such pose stands on a recorded feet position or between two
## consecutive ones, so inside their bounding box, and its volumes stay within `extent`
## (StickmanHitboxes.extent) of its feet. False only when no pose of the history can be touched.
func may_touch(a: Vector3, b: Vector3, radius: float, extent: Vector3) -> bool:
	if _t.is_empty():
		return false
	if not _box_ready:
		_box = AABB(_pos[0], Vector3.ZERO)
		for i in range(1, _pos.size()):
			_box = _box.expand(_pos[i])
		_box_ready = true
	var side := extent.x + radius
	var box := AABB(_box.position + Vector3(-side, extent.y - radius, -side),
		_box.size + Vector3(2.0 * side, extent.z - extent.y + 2.0 * radius, 2.0 * side))
	return box.has_point(a) or box.has_point(b) or box.intersects_segment(a, b) != null


## The stickman hit volumes (StickmanHitboxes) at host time `t`; null when empty.
func pose(t: float, config: PlayerConfig) -> StickmanHitboxes.Pose:
	var s := sample(t)
	if s.is_empty():
		return null
	return StickmanHitboxes.pose(config.stickman(), Transform3D(Basis(Vector3.UP, float(s.yaw)), s.pos as Vector3),
		config.standing_height, config.crouch_height, float(s.crouch), float(s.pitch))


## PBZ-039: the eye (aim origin) at host time `t`: feet + the eye height for the crouch amount
## (PlayerCharacter head); Vector3.INF without samples.
func eye(t: float, config: PlayerConfig) -> Vector3:
	var s := sample(t)
	if s.is_empty():
		return Vector3.INF
	return (s.pos as Vector3) + Vector3.UP * lerpf(config.eye_height, config.crouch_eye_height, float(s.crouch))


func _at(i: int) -> Dictionary:
	return {pos = _pos[i], yaw = _yaw[i], crouch = _crouch[i], pitch = _pitch[i]}


## Lag-compensated sweep (PBZ-178, used by ProjectileFlight since PBZ-039): the first player volume crossed by the paintball
## launched at host time `launch_ms` from `origin` with `velocity` between host times t0 and t1,
## every target posed `rewind_ms` earlier than the middle of the step. `histories` maps user id →
## PoseHistory; the shooter is skipped. Returns the StickmanHitboxes hit plus `user` (and `fraction`
## along the step), or {}. PBZ-158: a player the step cannot reach in any recorded pose (may_touch)
## is not posed: the same results without posing everyone for every ball on every step.
static func sweep(histories: Dictionary, config: PlayerConfig, shooter: String, origin: Vector3, velocity: Vector3,
		gravity_v: Vector3, launch_ms: float, t0: float, t1: float, rewind_ms: float, radius: float = 0.0) -> Dictionary:
	var a := Ballistics.position_at(origin, velocity, gravity_v, (t0 - launch_ms) * 0.001)
	var b := Ballistics.position_at(origin, velocity, gravity_v, (t1 - launch_ms) * 0.001)
	var when := (t0 + t1) * 0.5 - maxf(0.0, rewind_ms)
	var extent := StickmanHitboxes.extent(config.stickman(), config.standing_height, config.crouch_height)
	var best := {}
	for user: String in histories:
		if user == shooter:
			continue
		var history := histories[user] as PoseHistory
		if not history.may_touch(a, b, radius, extent):
			continue
		var target := history.pose(when, config)
		if target == null:
			continue
		var hit := StickmanHitboxes.intersect(target, a, b, radius)
		if not hit.is_empty() and (best.is_empty() or float(hit.t) < float(best.t)):
			best = hit
			best.user = user
	return best
