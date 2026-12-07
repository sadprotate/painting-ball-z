## Headless checks of the graybox development arena (PBZ-176) with a scripted local character, no
## session:
##   godot --headless --fixed-fps 60 --path . res://tests/probes/arena_probe.tscn -- --profile=dev7 --provider=none [--scene=res://...]
## Structure (MatchWorld root, environment, bounds), eight fixed spawn slots (on the ground, clear of
## geometry, facing the centre, alternating sides, one refill zone each), feature metadata (slope
## angles measured by rays, height blocks, gap widths), and accessibility: from every spawn the
## character walks forward with base movement into the central combat area.
## PBZ-038: host projectile flights (ProjectileFlight) against the arena: a level shot into the east
## wall hits on the gravity arc, level shots land 12 m (stock) and 30 m (extreme-range) away, a 60 m/s
## shot does not tunnel, a high shot over the wall leaves the arena, a vertical shot expires at the
## lifetime, an origin inside a wall ends there, and a late request caught up at once ends exactly
## where frame-by-frame stepping does.
## PBZ-039: the same flights against stickman targets beside the wall: head and torso shots classify
## HEAD and BODY, a fast low ball hits a shin, a target behind the wall is never hit (the wall
## ends the ball), a target just in front of it is, the nearer of two targets in line is hit, the
## shooter is never its own target; the muzzle guard ends a shot whose origin is behind the wall.
## Exit 0 = all checks passed.
extends Node3D

const SCENE := "res://world/graybox/graybox_arena.tscn"
const CENTRE_REACH := 10.0  # metres from the centre the walk must reach (inside the 14 m cover ring)
const WALK_SECONDS := 20.0

var map: MatchWorld
var player: PlayerCharacter
var _failures := PackedStringArray()
var _checks := 0


func _ready() -> void:
	var path := SCENE
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			path = arg.get_slice("=", 1)
	map = (load(path) as PackedScene).instantiate() as MatchWorld
	add_child(map)
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("arena-probe", true, PlayerConfig.load_default())
	player.input.scripted = true
	add_child(player)
	await _frames(10)
	await _run()
	print("ARENA_PROBE %d checks, %d failures %s" % [_checks, _failures.size(), str(_failures)])
	player.queue_free()
	map.queue_free()
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	var space := get_world_3d().direct_space_state
	# Structure.
	_check(map.find_children("*", "WorldEnvironment", true, false).size() == 1 and map.find_children("*", "DirectionalLight3D", true, false).size() == 1,
		"one environment and one sun", "")
	var bodies := map.find_children("*", "StaticBody3D", true, false)
	var outside := 0
	for body: StaticBody3D in bodies:
		if not map.playable_bounds.has_point(body.global_position):
			outside += 1
	_check(bodies.size() > 20 and outside == 0, "geometry inside the playable bounds", "%d bodies, %d outside" % [bodies.size(), outside])
	_check(not map.is_out_of_bounds(Vector3(0, 1, 0)) and map.is_out_of_bounds(Vector3(0, -20, 0)), "out-of-bounds box below the floor", "")
	# Spawns.
	_check(map.spawn_points.size() == 8, "8 fixed spawn slots", "%d" % map.spawn_points.size())
	var zones := get_tree().get_nodes_in_group(&"refill_zone")
	_check(zones.size() == 8, "8 refill zones", "%d" % zones.size())
	var capsule := CapsuleShape3D.new()
	capsule.radius = player.config.radius
	capsule.height = player.config.standing_height
	for i in map.spawn_points.size():
		var t := map.spawn_transform(i)
		var at := t.origin
		var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.5, 1))
		var shape_query := PhysicsShapeQueryParameters3D.new()
		shape_query.shape = capsule
		shape_query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (capsule.height * 0.5 + 0.02))
		shape_query.collision_mask = 1
		var blocked := space.intersect_shape(shape_query, 4)
		var forward := -t.basis.z
		var to_centre := (Vector3.ZERO - at) * Vector3(1, 0, 1)
		var zone: Area3D = null
		for z: Area3D in zones:
			if int(z.get_meta(&"spawn_slot", -1)) == i:
				zone = z
		var in_zone := zone != null and _area_contains(zone, at + Vector3.UP * 0.9)
		_check(not ground.is_empty() and ground.position.y > at.y - 0.1 and blocked.is_empty() and forward.dot(to_centre.normalized()) > 0.95 and in_zone,
			"spawn %d: on the ground, clear, facing the centre, inside its refill zone" % (i + 1),
			"ground %s, blocked %d, facing %.2f, zone %s" % [not ground.is_empty(), blocked.size(), forward.dot(to_centre.normalized()), in_zone])
	_check(signf(map.spawn_transform(0).origin.x) != signf(map.spawn_transform(1).origin.x), "the first two slots are on opposite sides", "")
	# PBZ-035: the gas refill queries (MatchWorld.in_refill_zone) match each spawn's zone: the spawn
	# is inside its own zone and no other, 3 m ahead is outside and inside again with a 2 m margin,
	# spawn indices wrap like spawn_transform.
	var zone_detail := ""
	for i in map.spawn_points.size():
		var t := map.spawn_transform(i)
		var feet := t.origin + Vector3.UP * 0.1
		var ahead := feet - t.basis.z * 3.0
		var other := (i + 1) % map.spawn_points.size()
		if not (map.has_refill_zone(i) and map.in_refill_zone(i, feet) and not map.in_refill_zone(other, feet) and not map.in_refill_zone(i, ahead)
				and map.in_refill_zone(i, ahead, 2.0) and map.in_refill_zone(i + map.spawn_points.size(), feet)) and zone_detail == "":
			zone_detail = "spawn %d" % (i + 1)
	_check(zone_detail == "" and not map.in_refill_zone(0, Vector3(NAN, 0, 0)), "refill zone queries: own spawn inside, other spawns and 3 m ahead outside, margin, wrapping", zone_detail)
	_projectile_checks(space)
	# Features: slopes measured by rays, heights and gaps from the metadata.
	var slopes := 0
	for body: StaticBody3D in bodies:
		if body.has_meta(&"slope_deg"):
			var mid := body.global_position + Vector3.UP * 5.0
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(mid, mid + Vector3.DOWN * 10.0, 1))
			var measured := rad_to_deg(acos(clampf((hit.normal as Vector3).y, -1.0, 1.0))) if not hit.is_empty() else -1.0
			_check(absf(measured - float(body.get_meta(&"slope_deg"))) < 0.5, "slope %s: %s°" % [body.name, body.get_meta(&"slope_deg")], "measured %.2f°" % measured)
			slopes += 1
	_check(slopes >= 6, "slopes of 10° to 40°, slide and access ramps", "%d" % slopes)
	# PBZ-019: the host's floor ray (slide allowance) sees the same slopes and flat floor.
	var previous_world := WorldSync.world
	WorldSync.world = map
	var host_ok := WorldSync._floor_normal_at(Vector3(0, 0.0, 30.0)).is_equal_approx(Vector3.UP)
	for body: StaticBody3D in bodies:
		if body.has_meta(&"slope_deg"):
			var top := space.intersect_ray(PhysicsRayQueryParameters3D.create(body.global_position + Vector3.UP * 5.0, body.global_position + Vector3.DOWN * 5.0, 1))
			var normal := WorldSync._floor_normal_at(top.position if not top.is_empty() else body.global_position)
			host_ok = host_ok and absf(rad_to_deg(acos(clampf(normal.y, -1.0, 1.0))) - float(body.get_meta(&"slope_deg"))) < 0.5
	WorldSync.world = previous_world
	_check(host_ok, "host floor ray measures flat floor and every slope", "")
	# PBZ-022: one of each environment feature, sampled the way the owner and the host sample them.
	var features := {}
	for node in map.find_children("*", "", true, false):
		if node.has_meta(&"feature"):
			features[node.get_meta(&"feature")] = node
	var kinds_ok := features.size() == 5 and features.get(&"ice") is StaticBody3D and features.get(&"water") is WaterVolume 		and features.get(&"wind") is ForceVolume and features.get(&"fan") is ForceVolume and features.get(&"launch_pad") is LaunchPad
	_check(kinds_ok, "five environment features (ice, water, wind, fan, launch pad)", str(features.keys()))
	if kinds_ok:
		var feet := func(n: Node3D) -> Vector3: return Vector3(n.global_position.x, 0.0, n.global_position.z)
		var on_ice := MovementEnvironment.surface_below(space, feet.call(features.ice), PlayerCharacter.WORLD_LAYER).slippery
		var water := MovementEnvironment.sample(space, feet.call(features.water))
		var wind := MovementEnvironment.sample(space, feet.call(features.wind))
		var fan := MovementEnvironment.sample(space, feet.call(features.fan))
		var pad := MovementEnvironment.sample(space, feet.call(features.launch_pad))
		var dry := MovementEnvironment.sample(space, Vector3(0, 0, 30))
		var dry_ice := MovementEnvironment.surface_below(space, Vector3(0, 0, 30), PlayerCharacter.WORLD_LAYER).slippery
		_check(on_ice and water.water and wind.force.is_equal_approx(Vector3(8, 0, 0)) and fan.force.is_equal_approx(Vector3(0, 10, 0))
				and pad.pad == features.launch_pad and not dry.water and dry.force == Vector3.ZERO and dry.pad == null and not dry_ice,
			"environment sampled at each feature", "ice %s, water %s, wind %s, fan %s, pad %s" % [on_ice, water.water, wind.force, fan.force, pad.pad != null])
		var pad_at: Vector3 = feet.call(features.launch_pad)
		WorldSync.world = map
		var launch := WorldSync._pad_launch_near(space, pad_at + Vector3(0, 2.0, 0), pad_at + Vector3(-0.5, 3.0, 0))
		var far := WorldSync._pad_launch_near(space, Vector3(0, 0, 30), Vector3(0, 0, 30))
		WorldSync.world = previous_world
		_check(launch.is_equal_approx((features.launch_pad as LaunchPad).launch_velocity()) and far == Vector3.ZERO,
			"host finds the launch pad near a launch", "%s" % str(launch))
		# Walking onto the pad launches the character once; it lands inside the arena.
		var launches := [0]
		var on_launch := func(_v: Vector3) -> void: launches[0] += 1
		player.launched.connect(on_launch)
		player.teleport(pad_at + Vector3(0, 0.05, -5.0), PI)  # facing +Z, toward the pad
		await _frames(5)
		player.input.move = Vector2(0, 1)
		for f in 120:
			await get_tree().physics_frame
			if launches[0] > 0:
				break
		player.input.move = Vector2.ZERO
		for f in 240:
			await get_tree().physics_frame
			if player.grounded and f > 10:
				break
		player.launched.disconnect(on_launch)
		_check(launches[0] == 1 and player.grounded and not map.is_out_of_bounds(player.global_position) and player.global_position.distance_to(pad_at) > 4.0,
			"walking onto the launch pad launches once and lands in the arena", "%d launches, landed at %s" % [launches[0], str(player.global_position)])
	var heights := bodies.filter(func(b: StaticBody3D) -> bool: return b.has_meta(&"height_m"))
	var heights_ok := heights.size() == 6
	for b: StaticBody3D in heights:
		var top := space.intersect_ray(PhysicsRayQueryParameters3D.create(b.global_position + Vector3.UP * 10.0, b.global_position, 1))
		heights_ok = heights_ok and not top.is_empty() and absf((top.position as Vector3).y - float(b.get_meta(&"height_m"))) < 0.01
	_check(heights_ok, "six height blocks 0.5 to 4 m (tops measured)", "%d" % heights.size())
	var gaps := bodies.filter(func(b: StaticBody3D) -> bool: return b.has_meta(&"gap_before_m"))
	gaps.sort_custom(func(a: StaticBody3D, b: StaticBody3D) -> bool: return a.global_position.x < b.global_position.x)
	var gaps_ok := gaps.size() == 6
	for k in range(1, gaps.size()):
		var measured_gap: float = (gaps[k] as StaticBody3D).global_position.x - (gaps[k - 1] as StaticBody3D).global_position.x - 4.0
		gaps_ok = gaps_ok and absf(measured_gap - float(gaps[k].get_meta(&"gap_before_m"))) < 0.01
	_check(gaps_ok, "gap course 2 to 6 m", "%d platforms" % gaps.size())
	# Accessibility: from each spawn, walking forward with base movement reaches the centre area.
	for i in map.spawn_points.size():
		var t := map.spawn_transform(i)
		player.teleport(t.origin, t.basis.get_euler().y)
		await _frames(2)
		player.input.move = Vector2(0, 1)
		var closest := INF
		for f in int(WALK_SECONDS * 60.0):
			await get_tree().physics_frame
			closest = minf(closest, Vector2(player.global_position.x, player.global_position.z).length())
			if closest <= CENTRE_REACH:
				break
		player.input.move = Vector2.ZERO
		_check(closest <= CENTRE_REACH and not map.is_out_of_bounds(player.global_position),
			"spawn %d: base movement reaches the centre area" % (i + 1), "closest %.1f m" % closest)


func _area_contains(area: Area3D, point: Vector3) -> bool:
	for child in area.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
			var size := ((child as CollisionShape3D).shape as BoxShape3D).size
			var local := (child as CollisionShape3D).global_transform.affine_inverse() * point
			if absf(local.x) <= size.x * 0.5 and absf(local.y) <= size.y * 0.5 and absf(local.z) <= size.z * 0.5:
				return true
	return false


func _check(ok: bool, label: String, detail: String) -> void:
	_checks += 1
	print("%s %s%s" % ["PASS" if ok else "FAIL", label, (" (%s)" % detail) if detail != "" else ""])
	if not ok:
		_failures.append(label)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## PBZ-038: flights stepped like the host does (one physics frame per step) unless `at_once`.
func _fly(space: PhysicsDirectSpaceState3D, from: Vector3, velocity: Vector3, at_once: bool = false, targets: Dictionary = {}) -> Dictionary:
	var g := Ballistics.gravity(Balance.active(), map.gravity_multiplier_value())
	var flight := ProjectileFlight.launch("probe", 1, 1000.0, from, velocity, g, Balance.active().projectile_lifetime, 0.0,
		Balance.active().projectile_radius)
	var config := PlayerConfig.load_default()
	if at_once:
		return flight.advance(space, 1000.0 + 12000.0, map, targets, config)
	var now := 1000.0
	for i in 800:
		now += 1000.0 / 60.0
		var result := flight.advance(space, now, map, targets, config)
		if not result.is_empty():
			return result
	return {}


func _projectile_checks(space: PhysicsDirectSpaceState3D) -> void:
	var g := Balance.active().projectile_gravity * map.gravity_multiplier_value()
	# A lane toward the east wall clear of features at the heights a level shot passes through.
	var face := INF
	var lane := INF
	for z: float in [0.0, 6.0, -6.0, 12.0, -12.0, 18.0, -18.0, 24.0, -24.0, 30.0, -30.0, 36.0, -36.0]:
		var hits: Array[float] = []
		for y: float in [0.1, 0.4, 0.8, 1.2, 1.6]:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, y, z), Vector3(60, y, z), 1))
			hits.append((hit.position as Vector3).x if not hit.is_empty() else INF)
		if hits.min() > 40.0 and hits.max() - hits.min() < 0.01:
			face = hits.min()
			lane = z
			break
	_check(is_finite(face), "projectiles: a clear lane to the east wall", "face x %.2f, lane z %.1f" % [face, lane])
	if not is_finite(face):
		return
	var x0 := face - 10.0
	var wall := _fly(space, Vector3(x0, 1.5, lane), Vector3(24, 0, 0))
	var t_hit := ((wall.get("point", Vector3.ZERO) as Vector3).x - x0) / 24.0
	_check(int(wall.get("kind", -1)) == ProjectileFlight.Kind.WORLD and absf((wall.point as Vector3).x - face) < 0.01
		and absf((wall.point as Vector3).y - (1.5 - 0.5 * g * t_hit * t_hit)) < 0.01 and (wall.normal as Vector3).is_equal_approx(Vector3.LEFT)
		and absf(float(wall.time) - (1000.0 + t_hit * 1000.0)) < 1.0, "projectiles: level shot into a wall 10 m away hits on the gravity arc",
		"%s" % str(wall))
	var stock := _fly(space, Vector3(face - 35.0, 1.5, lane), Vector3(24, 0, 0))
	var extreme := _fly(space, Vector3(face - 35.0, 1.5, lane), Vector3(60, 0, 0))
	var stock_range := (stock.get("point", Vector3.ZERO) as Vector3).x - (face - 35.0)
	var extreme_range := (extreme.get("point", Vector3.ZERO) as Vector3).x - (face - 35.0)
	_check(int(stock.get("kind", -1)) == ProjectileFlight.Kind.WORLD and absf(stock_range - 12.0) < 0.02 and (stock.normal as Vector3).is_equal_approx(Vector3.UP)
		and int(extreme.get("kind", -1)) == ProjectileFlight.Kind.WORLD and absf(extreme_range - 30.0) < 0.02,
		"projectiles: level shots from 1.5 m land 12 m (stock) and 30 m (extreme-range) away", "%.3f m, %.3f m" % [stock_range, extreme_range])
	var fast := _fly(space, Vector3(face - 3.0, 1.0, lane), Vector3(60, 0, 0))
	_check(int(fast.get("kind", -1)) == ProjectileFlight.Kind.WORLD and absf((fast.point as Vector3).x - face) < 0.01,
		"projectiles: a 60 m/s ball (1 m per physics frame) stops at the wall face", "%s" % str(fast.get("point")))
	var high := _fly(space, Vector3(0, 30, lane), Vector3(60, 0, 0))
	_check(int(high.get("kind", -1)) == ProjectileFlight.Kind.OUT and (high.point as Vector3).x > map.playable_bounds.end.x,
		"projectiles: a shot over the wall leaves the arena (a miss)", "%s" % str(high))
	var up := _fly(space, Vector3(0, 30, lane), Vector3(0, 60, 0))
	_check(int(up.get("kind", -1)) == ProjectileFlight.Kind.EXPIRED and is_equal_approx(float(up.time), 1000.0 + Balance.active().projectile_lifetime * 1000.0),
		"projectiles: a vertical shot expires at the lifetime", "%s" % str(up))
	var inside := _fly(space, Vector3(face + 0.1, 1.0, lane), Vector3(-24, 0, 0))
	_check(int(inside.get("kind", -1)) == ProjectileFlight.Kind.WORLD and is_equal_approx(float(inside.time), 1000.0),
		"projectiles: an origin inside a wall ends there at once", "%s" % str(inside))
	var late := _fly(space, Vector3(x0, 1.5, lane), Vector3(24, 0, 0), true)
	_check(int(late.get("kind", -1)) == ProjectileFlight.Kind.WORLD and (late.point as Vector3).distance_to(wall.point) < 0.001
		and absf(float(late.time) - float(wall.time)) < 0.1, "projectiles: a late request caught up at once ends where stepping does", "%s" % str(late.get("point")))
	_player_hit_checks(space, face, lane)


## A standing target (feet at `x` on the lane, facing north) as a pose history.
func _target(x: float, lane: float) -> PoseHistory:
	var history := PoseHistory.new()
	history.record(0.0, Vector3(x, 0, lane), 0.0, 0.0, 0.0)
	return history


func _player_hit_checks(space: PhysicsDirectSpaceState3D, face: float, lane: float) -> void:
	var config := PlayerConfig.load_default()
	var head_y := config.standing_height - config.stickman().head_radius
	var east := Vector3(60, 0, 0)
	var head := _fly(space, Vector3(face - 8.0, head_y, lane), east, false, {"t1": _target(face - 5.0, lane)})
	var torso := _fly(space, Vector3(face - 8.0, 0.95, lane), east, false, {"t1": _target(face - 5.0, lane)})
	var shin := _fly(space, Vector3(face - 7.0, 0.3, lane), east, false, {"t1": _target(face - 5.0, lane)})
	_check(int(head.get("kind", -1)) == ProjectileFlight.Kind.HEAD and head.get("target") == "t1" and head.get("part") == "head"
		and int(torso.get("kind", -1)) == ProjectileFlight.Kind.BODY and torso.get("target") == "t1"
		and int(shin.get("kind", -1)) == ProjectileFlight.Kind.BODY and str(shin.get("part", "")).contains("shin"),
		"player hits: head shot HEAD, torso shot BODY, a 60 m/s ball at 0.3 m hits a shin", "%s / %s / %s" % [head.get("part"), torso.get("part"), shin.get("part")])
	var head_x := float((head.get("point", Vector3.ZERO) as Vector3).x)
	_check(absf(head_x - (face - 5.0 - config.stickman().head_radius - Balance.active().projectile_radius)) < 0.01,
		"player hits: the ball touches the head sphere's surface (radius + ball radius)", "x %.4f" % head_x)
	var behind := _fly(space, Vector3(face - 3.0, head_y, lane), east, false, {"t1": _target(face + 1.5, lane)})
	var front := _fly(space, Vector3(face - 3.0, head_y, lane), east, false, {"t1": _target(face - 0.35, lane)})
	_check(int(behind.get("kind", -1)) == ProjectileFlight.Kind.WORLD and absf((behind.point as Vector3).x - face) < 0.01
		and int(front.get("kind", -1)) == ProjectileFlight.Kind.HEAD and (front.point as Vector3).x < face,
		"player hits: the wall shields a target behind it; a target in front of it is hit first", "%s / %s" % [behind.get("kind"), front.get("kind")])
	var both := _fly(space, Vector3(face - 14.0, head_y, lane), east, false, {"far": _target(face - 6.0, lane), "near": _target(face - 10.0, lane)})
	var self_hit := _fly(space, Vector3(face - 8.0, head_y, lane), east, false, {"probe": _target(face - 8.1, lane), "t1": _target(face - 5.0, lane)})
	_check(both.get("target") == "near" and self_hit.get("target") == "t1", "player hits: the nearer target in line; never the shooter itself",
		"%s / %s" % [both.get("target"), self_hit.get("target")])
	var eye := Vector3(face - 0.4, config.eye_height, lane)
	var beyond := Vector3(face + 1.2, config.eye_height, lane)
	var guard := ProjectileFlight.muzzle_blocked(space, [eye], beyond)
	var lagged: Array[Vector3] = [Vector3.INF, eye + Vector3(-1, 0, 0), eye]
	_check(absf(float((guard.get("point", Vector3.ZERO) as Vector3).x) - face) < 0.01 and guard.get("collider") != null
		and ProjectileFlight.muzzle_blocked(space, [eye], eye + Vector3(0.3, 0, 0)).is_empty()
		and ProjectileFlight.muzzle_blocked(space, lagged, eye + Vector3(0.3, 0, 0)).is_empty()
		and not ProjectileFlight.muzzle_blocked(space, lagged, beyond).is_empty() and ProjectileFlight.muzzle_blocked(space, [], beyond).is_empty(),
		"muzzle guard: an origin behind the wall is blocked at the wall face; a visible one passes", "%s" % str(guard))
