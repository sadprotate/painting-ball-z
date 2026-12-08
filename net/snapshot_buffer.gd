class_name SnapshotBuffer
extends RefCounted
## Interpolation buffer for one remote entity (player or physics prop).
## States carry the sender's clock (ms). The receiver maps it to local time with the lowest
## observed (receive - send) offset over a sliding window, which removes jitter from relays and
## batching, then renders `delay_ms` in the past: interpolating between the two surrounding
## states, or extrapolating from the newest one for at most `max_extrapolation_ms`.
## Dictionaries must contain pos (Vector3) and may contain vel, yaw, pitch, rot (Quaternion).
## PBZ-097: `local` (Vector3, a rider's offset from its moving platform `ride`) is interpolated only
## between states on the same platform and extrapolated with `vel` (motion relative to the platform).
## PBZ-101: two states with different portal counters (`hop`) are not interpolated: the earlier one
## holds until halfway between them, then the later one (a player never slides across the arena).

var delay_ms := 100.0
var max_extrapolation_ms := 200.0
var _items: Array[Dictionary] = []  # {t, state}, oldest first
var _offsets: Array[float] = []
var _offset := INF
const WINDOW := 40
const MAX_ITEMS := 32


func clear() -> void:
	_items.clear()
	_offsets.clear()
	_offset = INF


func is_empty() -> bool:
	return _items.is_empty()


func push(source_ms: int, state: Dictionary, now_ms: int) -> void:
	var offset := float(now_ms - source_ms)
	_offsets.append(offset)
	if _offsets.size() > WINDOW:
		_offsets.remove_at(0)
	_offset = _offsets.min()
	if not _items.is_empty():
		var newest: int = _items[-1].t
		if source_ms <= newest:
			if source_ms < newest - 5000:
				clear()  # sender clock restarted
				_offsets.append(offset)
				_offset = offset
			else:
				return  # duplicate or out of order
	_items.append({t = source_ms, state = state})
	if _items.size() > MAX_ITEMS:
		_items.remove_at(0)


## Interpolated state at local time now_ms; {} if empty.
func sample(now_ms: int) -> Dictionary:
	if _items.is_empty():
		return {}
	var target := float(now_ms) - _offset - delay_ms
	# Keep _items[0] as the newest state at or before target.
	while _items.size() >= 2 and float(_items[1].t) <= target:
		_items.remove_at(0)
	var a: Dictionary = _items[0]
	if target <= float(a.t):
		return a.state
	if _items.size() == 1:
		return _extrapolate(a, target)
	var b: Dictionary = _items[1]
	if int((a.state as Dictionary).get("hop", 0)) != int((b.state as Dictionary).get("hop", 0)):
		return a.state if target < (float(a.t) + float(b.t)) * 0.5 else b.state
	var f := (target - float(a.t)) / maxf(1.0, float(b.t - a.t))
	return _lerp_states(a.state, b.state, f)


func newest() -> Dictionary:
	return {} if _items.is_empty() else _items[-1].state


func _extrapolate(item: Dictionary, target: float) -> Dictionary:
	var dt := clampf(target - float(item.t), 0.0, max_extrapolation_ms) / 1000.0
	var s: Dictionary = item.state.duplicate()
	if s.has("vel") and dt > 0.0:
		s.pos = s.pos + (s.vel as Vector3) * dt
		if s.has("local"):
			s.local = (s.local as Vector3) + (s.vel as Vector3) * dt
	if s.has("vel") and target - float(item.t) > max_extrapolation_ms:
		s.vel = Vector3.ZERO  # B06-W01: no more states (player away): stand still, no walking in place
	return s


static func _lerp_states(a: Dictionary, b: Dictionary, f: float) -> Dictionary:
	var s := a.duplicate()
	s.pos = (a.pos as Vector3).lerp(b.pos, f)
	if a.has("vel"):
		s.vel = (a.vel as Vector3).lerp(b.vel, f)
	if a.has("yaw"):
		s.yaw = lerp_angle(float(a.yaw), float(b.yaw), f)
	if a.has("pitch"):
		s.pitch = lerpf(float(a.pitch), float(b.pitch), f)
	if a.has("rot"):
		s.rot = (a.rot as Quaternion).slerp(b.rot, f)
	if a.has("local"):
		if b.has("local") and int(a.get("ride", 0)) == int(b.get("ride", 0)):
			s.local = (a.local as Vector3).lerp(b.local, f)
		else:
			s.erase("local")  # boarding or leaving: the world positions
	return s
