## Headless checks of the generated test map with a scripted local character (no session):
##   godot --headless --fixed-fps 60 --path . res://tests/probes/map_probe.tscn -- --profile=dev7 --provider=none
## Spawn points, entity ids, readable signs, the sound emitter, and the movement course
## (step-up, jump, stairs, walkable and steep slopes, crouch tunnel, out-of-bounds pier).
## Exit 0 = all checks passed.
extends Node3D

const FPS := 60.0
const EXPECTED_ENTITIES := 13  # ball + 8 doors + 4 switches
const EXPECTED_SIGNS := 6

var map: MatchWorld
var player: PlayerCharacter
var _failures := PackedStringArray()


func _ready() -> void:
	map = (load("res://world/test_map/test_map.tscn") as PackedScene).instantiate() as MatchWorld
	add_child(map)
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("probe-user", true, PlayerConfig.load_default())
	player.input.scripted = true
	add_child(player)
	await _frames(10)
	await _run()
	print("MAP_PROBE %d failures %s" % [_failures.size(), str(_failures)])
	player.queue_free()
	map.queue_free()
	Audio.stop_all()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	var space := get_world_3d().direct_space_state
	# Spawn points: 8, each on the ground with headroom.
	var spawns_ok := map.spawn_points.size() == 8
	for i in map.spawn_points.size():
		var at := map.spawn_transform(i).origin
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.5, 1))
		var head := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.1, at + Vector3.UP * 2.2, 1))
		spawns_ok = spawns_ok and not hit.is_empty() and head.is_empty()
	_check(spawns_ok, "8 spawn points on open ground", "%d" % map.spawn_points.size())

	# Entities: unique ids, wire order.
	var ids := {}
	for e in WorldSync.entities:
		ids[e.get("net_id")] = true
	_check(WorldSync.entities.size() == EXPECTED_ENTITIES and ids.size() == EXPECTED_ENTITIES,
			"networked entities with unique ids", "%d entities, %d ids" % [WorldSync.entities.size(), ids.size()])

	# Signs: each one found by an interaction ray from 1.5 m in front of its board.
	var signs := get_tree().get_nodes_in_group(&"interactable").filter(func(n: Node) -> bool: return n is ReadableSign)
	var readable := 0
	for s: ReadableSign in signs:
		var board := s.global_transform * Vector3(0, s.board_height, 0)
		var from := s.global_transform * Vector3(0, s.board_height, 1.5)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, board, PlayerInteractor.RAY_MASK))
		if not hit.is_empty() and PlayerInteractor.find_interactable(hit.collider) == s \
				and s.interaction_prompt(player) != "" and not ReadableSign.expand_placeholders(s.text).contains("{"):
			readable += 1
		else:
			print("  sign not readable: %s" % s.name)
	_check(signs.size() == EXPECTED_SIGNS and readable == signs.size(), "readable signs reachable", "%d/%d" % [readable, signs.size()])

	# Sound emitter: looping on the Ambience bus.
	var emitters := map.find_children("*", "SoundEmitter", true, false)
	var emitter := emitters[0] as SoundEmitter if emitters.size() == 1 else null
	_check(emitter != null and emitter.playing and emitter.bus == &"Ambience" and emitter.stream != null,
			"test emitter playing", "%d emitters" % emitters.size())

	# Jump blocks (z = -6, east): 0.3 m is a step, 0.6 m needs a jump.
	await _place(Vector3(16.5, 0.05, -6.0), -PI * 0.5)
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 0.75))
	_check(absf(player.global_position.y - 0.3) < 0.05 and player.grounded, "step up onto 0.3 m block", "y=%.2f x=%.2f" % [player.global_position.y, player.global_position.x])
	await _frames(int(FPS * 1.5))
	_check(player.global_position.x < 20.75 and player.global_position.y < 0.35, "0.6 m block stops walking", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	player.input.press("jump")
	var stood := false
	for i in int(FPS * 0.8):
		await get_tree().physics_frame
		stood = stood or (player.grounded and absf(player.global_position.y - 0.6) < 0.05)
	_check(stood, "jump onto 0.6 m block", "y=%.2f x=%.2f" % [player.global_position.y, player.global_position.x])

	# Stairs up to the 2 m platform, then down the walkable slope.
	await _place(Vector3(17.0, 0.05, -10.5), -PI * 0.5)
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 1.8))
	_check(player.global_position.x > 21.2 and absf(player.global_position.y - 2.0) < 0.05, "stairs to the platform", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	await _frames(int(FPS * 2.5))
	_check(player.global_position.x > 29.6 and player.global_position.y < 0.05 and player.grounded, "down the 25° slope", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	await _place(Vector3(31.0, 0.05, -10.5), PI * 0.5)
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 2.5))
	_check(player.global_position.x < 25.2 and absf(player.global_position.y - 2.0) < 0.05, "up the 25° slope", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	# Keep walking west across the platform and down the stairs (0.25 m risers), walking and
	# sprinting: ground contact all the way, no landing events.
	for sprint in [false, true]:
		await _place(Vector3(23.5, 2.05, -10.5), PI * 0.5)
		player.input.move = Vector2(0, 1)
		player.input.sprint = sprint
		var landings := player.land_count
		var airborne := 0
		for i in int(FPS * 2.0):
			await get_tree().physics_frame
			if not player.grounded:
				airborne += 1
		var label := "sprint" if sprint else "walk"
		_check(player.global_position.y < 0.05 and player.global_position.x < 18.0 and airborne <= 1 and player.land_count == landings,
				"stair descent (%s) keeps ground contact" % label,
				"x=%.2f y=%.2f, %d airborne frames, %d landings" % [player.global_position.x, player.global_position.y, airborne, player.land_count - landings])

	# A drop higher than a step (platform side, 2 m) still falls and lands.
	await _place(Vector3(23.2, 2.05, -10.5), PI)
	player.input.move = Vector2(0, 1)
	var before := player.land_count
	var was_airborne := false
	for i in int(FPS * 1.5):
		await get_tree().physics_frame
		was_airborne = was_airborne or not player.grounded
	_check(was_airborne and player.land_count == (before + 1) % 256 and player.global_position.y < 0.05,
			"2 m drop falls and lands", "landings %d, y=%.2f" % [player.land_count - before, player.global_position.y])

	# Steep slope: walking into it for 3 s does not reach the top.
	await _place(Vector3(23.0, 0.05, -15.5), -PI * 0.5)
	player.input.move = Vector2(0, 1)
	var highest := 0.0
	for i in int(FPS * 3.0):
		await get_tree().physics_frame
		highest = maxf(highest, player.global_position.y)
	_check(highest < 1.0, "55° slope not climbable", "highest y=%.2f" % highest)

	# Crouch tunnel: blocked standing, passes crouched.
	await _place(Vector3(18.5, 0.05, 6.0), -PI * 0.5)
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 1.5))
	_check(player.global_position.x < 20.0, "tunnel blocks a standing player", "x=%.2f" % player.global_position.x)
	player.input.crouch = true
	await _frames(int(FPS * 7.0))
	_check(player.global_position.x > 28.0, "crouched player passes the tunnel", "x=%.2f" % player.global_position.x)

	# Third-person camera never behind solid geometry: shoulders against walls (both sides), interior
	# and exterior corners, back to a closed door, crouched under a low roof; yaw sweep ±90° around
	# the base direction in 15° steps at pitches -60..60°.
	player.set_third_person(true)
	var cases := [
		["right shoulder to wall", Vector3(-23.0, 0.05, -7.55), PI * 0.5, false],
		["left shoulder to wall", Vector3(-23.0, 0.05, -7.55), -PI * 0.5, false],
		["interior corner", Vector3(-16.5, 0.05, -7.5), PI * 0.75, false],
		["exterior corner", Vector3(-15.5, 0.05, -8.5), -PI * 0.25, false],
		["back to closed door", Vector3(-29.55, 0.05, 4.0), -PI * 0.5, false],
		["right shoulder to closed door", Vector3(-29.55, 0.05, 4.0), PI, false],
		["crouched under low roof", Vector3(24.0, 0.05, 5.9), -PI * 0.5, true],
	]
	for c: Array in cases:
		await _place(c[1], c[2])
		player.input.crouch = c[3]
		await _frames(30)
		var bad := []
		for yaw_step in range(-6, 7):
			for pitch_deg in [-60, -30, 0, 30, 60]:
				player.rotation.y = float(c[2]) + deg_to_rad(yaw_step * 15.0)
				player.pitch = deg_to_rad(pitch_deg)
				await get_tree().process_frame
				await get_tree().process_frame
				if not _camera_clear():
					bad.append("%d/%d" % [yaw_step * 15, pitch_deg])
		_check(bad.is_empty(), "third-person camera: %s" % c[0], "%d of 65 views blocked %s" % [bad.size(), str(bad.slice(0, 6))])
	player.input.crouch = false
	await _place(Vector3(0.0, 0.05, -6.0), 0.0)  # open arena floor
	await _frames(30)
	var arm := player.camera_rig.camera.global_position - player.camera_rig.global_position
	var expected := Vector2(0.4, 2.8).length()  # CameraConfig defaults: shoulder 0.4 m, distance 2.8 m
	_check(absf(Vector2(arm.x, arm.z).length() - expected) < 0.1, "third-person camera keeps full distance in the open",
			"%.2f m (expected %.2f)" % [Vector2(arm.x, arm.z).length(), expected])
	player.set_third_person(false)
	await _frames(30)
	_check(player.camera_rig.camera.global_position.distance_to(player.camera_rig.global_position) < 0.05,
			"back to first person", "")

	# Out-of-bounds pier: walking off the end leaves the playable bounds.
	await _place(Vector3(55.0, 0.05, 0.0), -PI * 0.5)
	player.input.move = Vector2(0, 1)
	var left_at := -1.0
	for i in int(FPS * 4.0):
		await get_tree().physics_frame
		if map.is_out_of_bounds(player.global_position):
			left_at = i / FPS
			break
	_check(left_at > 0.0, "walking off the pier is out of bounds", "after %.2f s" % left_at)


## True when the camera is on the open side of every wall: nothing solid between the eye pivot
## and the camera, and nothing within the near-plane corners (0.09 m) of the camera.
func _camera_clear() -> bool:
	var cam := player.camera_rig.camera.global_position
	var pivot := player.camera_rig.global_position
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(pivot, cam, PlayerCharacter.WORLD_LAYER, [player.get_rid()])
	if not space.intersect_ray(ray).is_empty():
		return false
	var sphere := SphereShape3D.new()
	sphere.radius = 0.09
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, cam)
	query.collision_mask = PlayerCharacter.WORLD_LAYER
	query.exclude = [player.get_rid()]
	return space.intersect_shape(query, 1).is_empty()


func _place(at: Vector3, yaw: float) -> void:
	player.input.clear()
	player.global_position = at
	player.rotation = Vector3(0, yaw, 0)
	player.velocity = Vector3.ZERO
	player.pitch = 0.0
	await _frames(15)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String, detail: String) -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		_failures.append(label)
