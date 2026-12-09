class_name PaintballView
extends MultiMeshInstance3D
## PBZ-038 (GAME.md §4.1, CMB-08, combat.md "Projectile simulation"), every peer: the visible paintballs.
## One MultiMesh draws every ball in flight in its shooter's colour (team colour, FFA player colour,
## Groups.skin_color; PAINT_DEFAULT without colours). A ball follows the same closed-form flight as
## the host's projectile (Ballistics, host time), so all peers show it at the same place; it starts
## at the muzzle and converges onto the true path within CONVERGE_SEC (the shot leaves along the
## crosshair from the eye, the marker is below and to the right). Balls end locally at world
## geometry (swept rays on physics frames), outside the arena or after the lifetime; the host's
## terminal results end them too (PBZ-040: `end_ball` by "user/seq16" key: hits on players, shots
## stopped by the muzzle guard or voided), and a key already ended is never drawn again (a result can
## arrive before the unreliable shot broadcast). Presentation only; bounded to MAX_BALLS (the oldest
## ball is dropped first). PBZ-137: trails behind the balls and splats where they land.
## PBZ-102: a ball passes portals like the host's flight (ProjectileFlight): a step crossing an
## opening before any world contact continues from the exit as a new leg (its muzzle offset gone),
## at most PortalNetwork.MAX_HOPS in a row (no free step between them) and
## ProjectileFlight.MAX_FLIGHT_HOPS per ball.
## PBZ-137 (GEN-16; presentation.md "Paint trails and splats"): each ball draws a streak behind it
## (`Trails`, a second MultiMesh with paint_trail.gdshader) from where it was TRAIL_MS earlier on its
## current leg (never across a portal or behind the muzzle) to the ball, at most MAX_TRAIL_M long;
## a ball ending on world geometry reports `landed` (Projectiles leaves a splat, PaintMarks).

const MAX_BALLS := 768
const VISUAL_RADIUS := 0.025  # a real paintball is 0.0086 m: enlarged to stay readable at range
const CONVERGE_SEC := 0.1
const MAX_STEP_MS := 1000.0 / 30.0
const PAINT_DEFAULT := Color(1.0, 0.82, 0.18)
## Host milliseconds beyond this are unusable (no clock yet): a step would no longer advance them.
const MAX_STAMP := 1.0e12
## Ended keys remembered so a late broadcast does not draw an ended shot.
const MAX_ENDED_KEYS := 512
## PBZ-137: the trail spans this much of the flight behind the ball (ms), at most MAX_TRAIL_M (m), in
## the ball's colour at TRAIL_ALPHA.
const TRAIL_MS := 40.0
const MAX_TRAIL_M := 1.6
const TRAIL_ALPHA := 0.8

## PBZ-137: a ball ended on world geometry at `point` with the surface `normal` (`collider`: what it
## hit), in `color`; `key` its shot.
signal landed(point: Vector3, normal: Vector3, color: Color, key: String, collider: Object)

## Balls added and ended at world geometry since the view was made (tests, diagnostics).
var added := 0
var ended_on_world := 0
var ended_by_result := 0
var lifetime_ms := 8000.0
var world: MatchWorld

## PBZ-102: the portals balls pass (null: the world's).
var portals: PortalNetwork = null
## PBZ-137: the streaks behind the balls.
var trails: MultiMeshInstance3D

var _stamp := PackedFloat64Array()  # the current leg's start (PBZ-102: re-based at a portal)
var _fired := PackedFloat64Array()  # launch host ms (the lifetime counts from it)
var _hops := PackedInt32Array()
var _t := PackedFloat64Array()  # host ms checked for collisions so far
var _origin := PackedVector3Array()
var _velocity := PackedVector3Array()
var _gravity := PackedVector3Array()
var _offset := PackedVector3Array()
var _color := PackedColorArray()
var _key := PackedStringArray()
var _ended := {}  # keys ended by results
var _ended_order := PackedStringArray()


func _init() -> void:
	name = "Paintballs"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sphere := SphereMesh.new()
	sphere.radius = VISUAL_RADIUS
	sphere.height = VISUAL_RADIUS * 2.0
	sphere.radial_segments = 10
	sphere.rings = 5
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	sphere.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = sphere
	multimesh.instance_count = MAX_BALLS
	multimesh.visible_instance_count = 0
	trails = MultiMeshInstance3D.new()
	trails.name = "Trails"
	trails.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var streak := ShaderMaterial.new()
	streak.shader = preload("res://game/combat/paint_trail.gdshader")
	quad.material = streak
	trails.multimesh = MultiMesh.new()
	trails.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	trails.multimesh.use_colors = true
	trails.multimesh.mesh = quad
	trails.multimesh.instance_count = MAX_BALLS
	trails.multimesh.visible_instance_count = 0
	add_child(trails)


func count() -> int:
	return _stamp.size()


## Adds a ball launched at host time `stamp` (ms); `muzzle_offset` = muzzle − origin at launch;
## `key` ("user/seq16") lets a result end it.
func add_ball(stamp: float, origin: Vector3, velocity: Vector3, gravity: Vector3, muzzle_offset: Vector3, color: Color,
		key: String = "") -> void:
	if not origin.is_finite() or not velocity.is_finite() or velocity == Vector3.ZERO or not is_finite(stamp) or absf(stamp) > MAX_STAMP:
		return
	if key != "" and _ended.has(key):
		return
	if _stamp.size() >= MAX_BALLS:
		_remove(0)
	_stamp.append(stamp)
	_fired.append(stamp)
	_hops.append(0)
	_t.append(stamp)
	_origin.append(origin)
	_velocity.append(velocity)
	_gravity.append(gravity)
	_offset.append(muzzle_offset if muzzle_offset.is_finite() and muzzle_offset.length() < 2.0 else Vector3.ZERO)
	_color.append(color)
	_key.append(key)
	added += 1


## Ends the ball of `key` (a terminal result arrived); remembers the key. True when a ball ended.
func end_ball(key: String) -> bool:
	if key == "":
		return false
	if not _ended.has(key):
		_ended[key] = true
		_ended_order.append(key)
		if _ended_order.size() > MAX_ENDED_KEYS:
			_ended.erase(_ended_order[0])
			_ended_order.remove_at(0)
	var i := _key.find(key)
	if i < 0:
		return false
	_remove(i)
	ended_by_result += 1
	return true


## PBZ-137: the direction ball `key` flies at host time `now_ms` (ZERO when it is not drawn).
func heading(key: String, now_ms: float) -> Vector3:
	var i := _key.find(key) if key != "" else -1
	if i < 0:
		return Vector3.ZERO
	return Ballistics.velocity_at(_velocity[i], _gravity[i], maxf(0.0, (now_ms - _stamp[i]) * 0.001)).normalized()


## PBZ-137: the trail of ball `i` at host time `now_ms`: [tail, head] (the head is the ball).
func trail(i: int, now_ms: float) -> Array:
	var head := ball_position(i, now_ms)
	var back := clampf(now_ms - TRAIL_MS, _stamp[i], now_ms)
	var tail := ball_position(i, back)
	if tail.distance_to(head) > MAX_TRAIL_M:
		tail = head + (tail - head).normalized() * MAX_TRAIL_M
	return [tail, head]


## PBZ-137: the trail instance of ball `i` at host time `now_ms`: basis Y spans tail → ball (the
## shader turns the quad about it to face the camera), X a unit side, origin halfway; a zero basis
## when the ball has not moved yet.
func trail_transform(i: int, now_ms: float) -> Transform3D:
	var span: Array = trail(i, now_ms)
	var axis: Vector3 = (span[1] as Vector3) - (span[0] as Vector3)
	if axis.length_squared() <= 1e-6:
		return Transform3D(Basis.from_scale(Vector3.ZERO), span[1])
	var side := axis.cross(Vector3.UP if absf(axis.normalized().y) < 0.98 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(side, axis, side.cross(axis).normalized()), ((span[0] as Vector3) + (span[1] as Vector3)) * 0.5)


## Where ball `i` is drawn at host time `now_ms` (muzzle offset fading out over CONVERGE_SEC).
func ball_position(i: int, now_ms: float) -> Vector3:
	var age := maxf(0.0, (now_ms - _stamp[i]) * 0.001)
	var fade := maxf(0.0, 1.0 - age / CONVERGE_SEC)
	return Ballistics.position_at(_origin[i], _velocity[i], _gravity[i], age) + _offset[i] * fade


## Collision, portals (PBZ-102) and expiry up to host time `now_ms` (physics frames).
func step(space: PhysicsDirectSpaceState3D, now_ms: float) -> void:
	var net := portals if portals != null else (world.portal_network() if world != null else null)
	for i in range(_stamp.size() - 1, -1, -1):
		var end := minf(now_ms, _fired[i] + lifetime_ms)
		var done := false
		var step_hops := 0
		while _t[i] < end and not done:
			var t1 := minf(end, _t[i] + MAX_STEP_MS)
			if not t1 > _t[i]:
				done = true  # no progress (unusable times): end the ball rather than loop
				break
			var a := Ballistics.position_at(_origin[i], _velocity[i], _gravity[i], (_t[i] - _stamp[i]) * 0.001)
			var b := Ballistics.position_at(_origin[i], _velocity[i], _gravity[i], (t1 - _stamp[i]) * 0.001)
			var gate := net.first_crossing(a, b) if net != null and not net.is_empty() else {}
			var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, PlayerCharacter.WORLD_LAYER)) if space != null else {}
			var length := a.distance_to(b)
			var wall_fraction := (a.distance_to(wall.position) / length if length > 1e-6 else 0.0) if not wall.is_empty() else INF
			if not gate.is_empty() and float(gate.t) < wall_fraction:
				if _hops[i] >= ProjectileFlight.MAX_FLIGHT_HOPS or step_hops >= PortalNetwork.MAX_HOPS:
					done = true
					break
				var tc := _t[i] + (t1 - _t[i]) * float(gate.t)
				var link := net.link(int(gate.index))
				_velocity[i] = link.basis * Ballistics.velocity_at(_velocity[i], _gravity[i], (tc - _stamp[i]) * 0.001)
				_origin[i] = link * a.lerp(b, float(gate.t))
				_stamp[i] = tc
				_offset[i] = Vector3.ZERO
				_hops[i] += 1
				step_hops += 1
				_t[i] = tc
				continue
			if not wall.is_empty():
				ended_on_world += 1
				done = true
				landed.emit(wall.position, wall.normal, _color[i], _key[i], wall.collider)
			elif world != null and world.classify(b) != MatchWorld.Zone.INSIDE:
				done = true
			_t[i] = t1
			step_hops = 0
		if done or _t[i] >= _fired[i] + lifetime_ms:
			_remove(i)


## Moves the instances to host time `now_ms` (render frames).
func update_instances(now_ms: float) -> void:
	var n := _stamp.size()
	var trail_mm := trails.multimesh
	for i in n:
		multimesh.set_instance_transform(i, Transform3D(Basis(), ball_position(i, now_ms)))
		multimesh.set_instance_color(i, _color[i])
		trail_mm.set_instance_transform(i, trail_transform(i, now_ms))  # PBZ-137
		trail_mm.set_instance_color(i, Color(_color[i], TRAIL_ALPHA))
	multimesh.visible_instance_count = n
	trail_mm.visible_instance_count = n


func clear() -> void:
	_stamp.clear()
	_fired.clear()
	_hops.clear()
	_t.clear()
	_origin.clear()
	_velocity.clear()
	_gravity.clear()
	_offset.clear()
	_color.clear()
	_key.clear()
	_ended.clear()
	_ended_order.clear()
	multimesh.visible_instance_count = 0
	trails.multimesh.visible_instance_count = 0


func _physics_process(_delta: float) -> void:
	if is_inside_tree():
		var t0 := Time.get_ticks_usec()
		step(get_world_3d().direct_space_state, Session.host_msec())
		var spent := Time.get_ticks_usec() - t0
		var timing: Dictionary = Projectiles.timing  # PBZ-158
		timing.view_steps += 1
		timing.view_usec += spent
		timing.view_max_usec = maxi(int(timing.view_max_usec), spent)


func _process(_delta: float) -> void:
	update_instances(Session.host_msec())


func _remove(i: int) -> void:
	_stamp.remove_at(i)
	_fired.remove_at(i)
	_hops.remove_at(i)
	_t.remove_at(i)
	_origin.remove_at(i)
	_velocity.remove_at(i)
	_gravity.remove_at(i)
	_offset.remove_at(i)
	_color.remove_at(i)
	_key.remove_at(i)
