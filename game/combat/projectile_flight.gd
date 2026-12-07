class_name ProjectileFlight
extends RefCounted
## PBZ-038 (GAME.md §4.1, CMB-08, combat.md "Projectile simulation"), host: one authoritative paintball
## in flight. Launched at host time `stamp` from the accepted origin with the host-derived launch
## velocity (no spread); advanced along the closed-form flight (Ballistics) in steps of at most
## MAX_STEP_MS, each step one swept ray against world geometry, so fast balls cannot tunnel and a
## request that arrives late is caught up exactly. The first step also hits from inside geometry (an
## origin inside a wall ends there, never behind it). The flight ends at the first world contact,
## when it leaves the arena (beside or below the playable bounds) or after the lifetime: one
## terminal result. Player volumes are added to the same steps by PBZ-039.

enum Kind { WORLD, BODY, HEAD, OUT, EXPIRED }
const KIND_NAMES: Array[String] = ["world", "body", "head", "out", "expired"]
const MAX_STEP_MS := 1000.0 / 60.0

var user := ""
var seq := 0
var stamp := 0.0
var origin := Vector3.ZERO
var velocity := Vector3.ZERO
var gravity := Vector3.ZERO
var lifetime_ms := 8000.0
## Host time (ms) evaluated so far.
var t := 0.0
var _started := false


static func launch(user_id: String, sequence: int, stamp_ms: float, from: Vector3, launch_velocity: Vector3, gravity_v: Vector3,
		lifetime_sec: float) -> ProjectileFlight:
	var f := ProjectileFlight.new()
	f.user = user_id
	f.seq = sequence
	f.stamp = stamp_ms
	f.t = stamp_ms
	f.origin = from
	f.velocity = launch_velocity
	f.gravity = gravity_v
	f.lifetime_ms = maxf(0.0, lifetime_sec) * 1000.0
	return f


func position_at(ms: float) -> Vector3:
	return Ballistics.position_at(origin, velocity, gravity, (ms - stamp) * 0.001)


func end_time() -> float:
	return stamp + lifetime_ms


## Advances to host time `to_ms`. {} while still flying, otherwise the terminal result:
## {kind (Kind), point, normal, time (host ms), collider (world hits)}.
func advance(space: PhysicsDirectSpaceState3D, to_ms: float, world: MatchWorld, mask: int = PlayerCharacter.WORLD_LAYER) -> Dictionary:
	if not origin.is_finite() or not velocity.is_finite() or velocity == Vector3.ZERO:
		return _result(Kind.EXPIRED, origin, Vector3.ZERO, t)
	var end := minf(to_ms, end_time())
	while t < end:
		var t1 := minf(end, t + MAX_STEP_MS)
		var a := position_at(t)
		var b := position_at(t1)
		if space != null:
			var query := PhysicsRayQueryParameters3D.create(a, b, mask)
			query.hit_from_inside = not _started
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				var length := a.distance_to(b)
				var fraction := a.distance_to(hit.position) / length if length > 1e-6 else 0.0
				var result := _result(Kind.WORLD, hit.position, hit.normal, t + (t1 - t) * fraction)
				result.collider = hit.get("collider")
				return result
		_started = true
		if world != null and world.classify(b) != MatchWorld.Zone.INSIDE:
			return _result(Kind.OUT, b, Vector3.ZERO, t1)
		t = t1
	if t >= end_time():
		return _result(Kind.EXPIRED, position_at(t), Vector3.ZERO, t)
	return {}


func _result(kind: Kind, point: Vector3, normal: Vector3, time: float) -> Dictionary:
	t = time
	return {kind = kind, point = point, normal = normal, time = time}
