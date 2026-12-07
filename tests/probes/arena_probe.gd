## Headless checks of the graybox development arena (PBZ-176) with a scripted local character, no
## session:
##   godot --headless --fixed-fps 60 --path . res://tests/probes/arena_probe.tscn -- --profile=dev7 --provider=none [--scene=res://...]
## Structure (MatchWorld root, environment, bounds), eight fixed spawn slots (on the ground, clear of
## geometry, facing the centre, alternating sides, one refill zone each), feature metadata (slope
## angles measured by rays, height blocks, gap widths), and accessibility: from every spawn the
## character walks forward with base movement into the central combat area.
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
