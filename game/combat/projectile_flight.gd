class_name ProjectileFlight
extends RefCounted
## PBZ-038 (GAME.md §4.1, CMB-08, combat.md "Projectile simulation"), host: one authoritative paintball
## in flight. Launched at host time `stamp` from the accepted origin with the host-derived launch
## velocity (no spread); advanced along the closed-form flight (Ballistics) in steps of at most
## MAX_STEP_MS, each step one swept ray against world geometry, so fast balls cannot tunnel and a
## request that arrives late is caught up exactly. The first step also hits from inside geometry (an
## origin inside a wall ends there, never behind it). The flight ends at the first world contact,
## when it leaves the arena (beside or below the playable bounds) or after the lifetime: one
## terminal result.
## PBZ-039 (CMB-09): each step also sweeps the ball (radius `radius`) through every other player's
## stickman volumes, posed `rewind_ms` before the step's middle (PoseHistory.sweep, lag
## compensation); the earlier contact along the step wins, the world on a tie, so a ball never
## reaches a player through a wall. Head sphere = HEAD, any other volume = BODY.
## `muzzle_blocked` keeps a shot from starting behind a wall.
## PBZ-048 (GAME.md §4.3, CMB-14): a ball can come back to its shooter (fired upwards and falling;
## through portals, PBZ-102). The shooter is tested on its own ball's time, not rewound: its pose
## history shares the ball's host-mapped clock and is held at the newest state, so the shooter is
## where the host last knew it. The ball arms against its shooter only after a whole step stays
## clear of it: no contact with its volumes and the step's end farther from its eye than its
## standing height (every volume of the stickman, arms included, lies within that reach). Its own
## body therefore never stops a shot it fires (from the eye, inside the head), downwards included.
## PBZ-102 (GAME.md §9.2, GEN-10, CMB-14; combat.md "Portals"): a step whose chord crosses a portal's
## opening (PortalNetwork.first_crossing) before any world or player contact carries the ball
## through: the flight continues from the crossing point carried through the link, its velocity
## turned with it, as a new leg (`origin`, `velocity`, `stamp` re-based at the crossing; gravity
## keeps its direction, so the leg is the link's image of the unpassed flight), and the rest of the
## step follows on the new leg. A traversal arms the ball against its shooter (it has left it), so
## a ball can come back through a portal and hit the one who fired it. Bounded: at most
## PortalNetwork.MAX_HOPS traversals in a row (each restarts the step at its exit; a step finishing
## without one ends the row) and MAX_FLIGHT_HOPS in one flight; the next one
## ends the flight at that opening as a miss (EXPIRED). The lifetime runs from the launch (`fired`).

enum Kind { WORLD, BODY, HEAD, OUT, EXPIRED }
const KIND_NAMES: Array[String] = ["world", "body", "head", "out", "expired"]
const MAX_STEP_MS := 1000.0 / 60.0
## PBZ-102: portal traversals of one flight at most.
const MAX_FLIGHT_HOPS := 32

var user := ""
var seq := 0
## The current leg: host time and place it starts at, its initial velocity (the launch until a
## portal re-bases it, PBZ-102).
var stamp := 0.0
var origin := Vector3.ZERO
var velocity := Vector3.ZERO
## PBZ-102: launch host time (ms; the lifetime and results count from it), portal traversals so
## far, and the portals it passes (null: the world's, `advance`).
var fired := 0.0
var hops := 0
var portals: PortalNetwork = null
var gravity := Vector3.ZERO
var lifetime_ms := 8000.0
## Targets are posed this much earlier than the step (the shooter's view delay at launch).
var rewind_ms := 0.0
var radius := 0.0
## PBZ-048: the ball has cleared its shooter and can now hit it.
var self_armed := false
## Host time (ms) evaluated so far.
var t := 0.0
var _started := false


static func launch(user_id: String, sequence: int, stamp_ms: float, from: Vector3, launch_velocity: Vector3, gravity_v: Vector3,
		lifetime_sec: float, rewind: float = 0.0, ball_radius: float = 0.0) -> ProjectileFlight:
	var f := ProjectileFlight.new()
	f.user = user_id
	f.seq = sequence
	f.stamp = stamp_ms
	f.fired = stamp_ms
	f.t = stamp_ms
	f.origin = from
	f.velocity = launch_velocity
	f.gravity = gravity_v
	f.lifetime_ms = maxf(0.0, lifetime_sec) * 1000.0
	f.rewind_ms = maxf(0.0, rewind)
	f.radius = maxf(0.0, ball_radius)
	return f


## PBZ-039: a shot may not start behind geometry. The origin must be visible (world rays) from at
## least one of the shooter's recent eye positions (the host's copy lags the owner by the network
## and interpolation delay, so several are offered); {} when one is clear or none is usable,
## otherwise the first eye's contact {point, normal, collider}.
static func muzzle_blocked(space: PhysicsDirectSpaceState3D, eyes: Array[Vector3], from: Vector3,
		mask: int = PlayerCharacter.WORLD_LAYER) -> Dictionary:
	if space == null or not from.is_finite():
		return {}
	var first := {}
	for eye in eyes:
		if not eye.is_finite():
			continue
		if eye.distance_squared_to(from) < 1e-8:
			return {}
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, from, mask))
		if hit.is_empty():
			return {}
		if first.is_empty():
			first = {point = hit.position, normal = hit.normal, collider = hit.get("collider")}
	return first


func position_at(ms: float) -> Vector3:
	return Ballistics.position_at(origin, velocity, gravity, (ms - stamp) * 0.001)


## PBZ-045: the ball's velocity at host time `ms` (the incoming direction of an impact).
func velocity_at(ms: float) -> Vector3:
	return Ballistics.velocity_at(velocity, gravity, (ms - stamp) * 0.001)


func end_time() -> float:
	return fired + lifetime_ms


## Advances to host time `to_ms`. {} while still flying, otherwise the terminal result:
## {kind (Kind), point, normal, time (host ms), collider (world hits); target (user id), part
## (volume name), index (player hits)}. `targets` maps user id -> PoseHistory (posed with `config`).
func advance(space: PhysicsDirectSpaceState3D, to_ms: float, world: MatchWorld, targets: Dictionary = {}, config: PlayerConfig = null,
		mask: int = PlayerCharacter.WORLD_LAYER) -> Dictionary:
	if not origin.is_finite() or not velocity.is_finite() or velocity == Vector3.ZERO:
		return _result(Kind.EXPIRED, origin, Vector3.ZERO, t)
	var end := minf(to_ms, end_time())
	var net := portals if portals != null else (world.portal_network() if world != null else null)
	var step_hops := 0
	while t < end:
		var t1 := minf(end, t + MAX_STEP_MS)
		if not t1 > t:
			return _result(Kind.EXPIRED, position_at(t), Vector3.ZERO, t)  # no progress (unusable times)
		var a := position_at(t)
		var b := position_at(t1)
		# PBZ-102: the first portal opening the step's chord crosses (fraction along it).
		var gate := net.first_crossing(a, b) if net != null and not net.is_empty() else {}
		var gate_fraction := float(gate.get("t", INF))
		var wall := {}
		var wall_fraction := INF
		if space != null:
			var query := PhysicsRayQueryParameters3D.create(a, b, mask)
			query.hit_from_inside = not _started
			wall = space.intersect_ray(query)
			if not wall.is_empty():
				var length := a.distance_to(b)
				wall_fraction = a.distance_to(wall.position) / length if length > 1e-6 else 0.0
		if not targets.is_empty() and config != null:
			var body := PoseHistory.sweep(targets, config, user, origin, velocity, gravity, stamp, t, t1, rewind_ms, radius)
			var own := _self_contact(targets.get(user) as PoseHistory, config, t, t1, b)
			if not own.is_empty() and (body.is_empty() or float(own.t) < float(body.t)):
				body = own
			if not body.is_empty() and float(body.t) < minf(wall_fraction, gate_fraction):
				var kind := Kind.HEAD if int(body.part) == StickmanHitboxes.Part.HEAD else Kind.BODY
				var result := _result(kind, body.point, body.normal, t + (t1 - t) * float(body.t))
				result.target = str(body.user)
				result.part = str(body.name)
				result.index = int(body.index)
				return result
		if not gate.is_empty() and gate_fraction < wall_fraction:
			# PBZ-102: through the portal; the rest of the step continues on the new leg.
			var at := a.lerp(b, gate_fraction)
			var tc := t + (t1 - t) * gate_fraction
			if hops >= MAX_FLIGHT_HOPS or step_hops >= PortalNetwork.MAX_HOPS:
				return _result(Kind.EXPIRED, at, Vector3.ZERO, tc)
			var link := net.link(int(gate.index))
			velocity = link.basis * velocity_at(tc)
			origin = link * at
			stamp = tc
			t = tc
			hops += 1
			step_hops += 1
			self_armed = true
			_started = true
			continue
		if not wall.is_empty():
			var result := _result(Kind.WORLD, wall.position, wall.normal, t + (t1 - t) * wall_fraction)
			result.collider = wall.get("collider")
			return result
		_started = true
		if world != null and world.classify(b) != MatchWorld.Zone.INSIDE:
			return _result(Kind.OUT, b, Vector3.ZERO, t1)
		t = t1
		step_hops = 0
	if t >= end_time():
		return _result(Kind.EXPIRED, position_at(t), Vector3.ZERO, t)
	return {}


## PBZ-048: the contact of this step with the shooter itself once the ball is armed; arms the ball
## (for the next step) when the step stayed clear of the shooter's volumes and its end `b` is
## beyond the shooter's reach. {} otherwise.
func _self_contact(history: PoseHistory, config: PlayerConfig, t0: float, t1: float, b: Vector3) -> Dictionary:
	if history == null or history.size() == 0:
		return {}
	var hit := PoseHistory.sweep({user: history}, config, "", origin, velocity, gravity, stamp, t0, t1, 0.0, radius)
	if self_armed:
		return hit
	if hit.is_empty() and b.distance_to(history.eye(t1, config)) > config.standing_height:
		self_armed = true
	return {}


func _result(kind: Kind, point: Vector3, normal: Vector3, time: float) -> Dictionary:
	t = time
	return {kind = kind, point = point, normal = normal, time = time}
