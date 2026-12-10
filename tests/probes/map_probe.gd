## Headless checks of the generated test map with a scripted local character (no session):
##   godot --headless --fixed-fps 60 --path . res://tests/probes/map_probe.tscn -- --profile=dev7 --provider=none
## Spawn points, entity ids, readable signs, the sound emitter, and the movement course
## (step-up, jump, stairs, walkable and steep slopes, crouch tunnel, out-of-bounds pier).
## Exit 0 = all checks passed.
extends Node3D

const FPS := 60.0
const EXPECTED_ENTITIES := 21  # ball + 12 doors + 4 switches + 4 voice devices (Batch 03)
const EXPECTED_SIGNS := 12  # 6 (Batch 02) + voice/chat, players, intercoms, radio, recording, range lane (Batch 03)
const EXPECTED_EMITTERS := 2  # sound-area test emitter, dark-room machine (Batch 03)

var map: MatchWorld
var player: PlayerCharacter
var _failures := PackedStringArray()


func _ready() -> void:
	map = (load("res://tests/fixtures/test_map/test_map.tscn") as PackedScene).instantiate() as MatchWorld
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
	await Audio.shutdown()  # stop and release playing streams before quit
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
	# Voice devices (Batch 03): each pairs with at least one other device and has a known profile.
	var devices := WorldSync.entities.filter(func(e: Node) -> bool: return e is VoiceDevice)
	var paired := 0
	for d: VoiceDevice in devices:
		var partners := devices.filter(func(o: VoiceDevice) -> bool: return o != d and o.receives_from(d.net_id))
		if partners.size() >= 1 and d.voice_profile() != null:
			paired += 1
	_check(devices.size() == 4 and paired == 4 and map.find_children("*", "RecorderStation", true, false).size() == 1,
			"voice devices paired, recording station present", "%d/%d paired" % [paired, devices.size()])
	# Round 6: the radio demonstration (owner did not find it in round 5): both stations exist where
	# the signs say, are paired with each other only, and use the radio profile.
	var south := map.find_child("RadioSouth", true, false) as VoiceDevice
	var north := map.find_child("RadioNorth", true, false) as VoiceDevice
	var intercom := map.find_child("IntercomRoomAIntercom", true, false) as VoiceDevice
	_check(south != null and north != null and intercom != null and south.receives_from(north.net_id) and north.receives_from(south.net_id)
			and not south.receives_from(intercom.net_id) and not intercom.receives_from(south.net_id) and south.profile_id == &"radio"
			and south.global_position.distance_to(Vector3(-14, 0, 40)) < 0.5 and north.global_position.distance_to(Vector3(8, 0, -20)) < 0.5
			and map.find_child("RadioSign", true, false) != null,
			"radio demonstration: south (-14, 40) and north (8, -20) paired with each other only, radio profile, sign present", "")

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

	# Sound emitters: looping, heard on the Ambience bus (Batch 03: through a pooled acoustic bus
	# (Acoustics) that sends to Ambience).
	var emitters := map.find_children("*", "SoundEmitter", true, false)
	var emitters_ok := 0
	for emitter: SoundEmitter in emitters:
		var emitter_bus := AudioServer.get_bus_index(emitter.bus)
		if emitter.playing and emitter.stream != null and emitter_bus != -1 \
				and (emitter.bus == &"Ambience" or AudioServer.get_bus_send(emitter_bus) == &"Ambience"):
			emitters_ok += 1
	_check(emitters.size() == EXPECTED_EMITTERS and emitters_ok == emitters.size(), "environment emitters playing",
			"%d/%d" % [emitters_ok, emitters.size()])

	# Jump blocks (z = -6, east; x 18..20, 21..23, ...): 0.3 m is a step, 0.6 m needs a jump.
	# PBZ-014: walks are bounded by position, not time (8 m/s gait, momentum-keeping air control).
	await _place(Vector3(16.5, 0.05, -6.0), -PI * 0.5)
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return player.global_position.x > 19.0, 2.0)
	_check(absf(player.global_position.y - 0.3) < 0.05 and player.grounded, "step up onto 0.3 m block", "y=%.2f x=%.2f" % [player.global_position.y, player.global_position.x])
	await _frames(int(FPS * 1.5))
	_check(player.global_position.x < 20.75 and player.global_position.y < 0.35, "0.6 m block stops walking", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	# Jump holding forward until over the block, then pull back (air control keeps momentum).
	player.input.press("jump")
	var stood := false
	for i in int(FPS * 1.2):
		await get_tree().physics_frame
		if player.global_position.x > 21.5 and player.input.move.y > 0.0:
			player.input.move = Vector2(0, -1)
		elif player.input.move.y < 0.0 and player.velocity.x < 0.3:
			player.input.move = Vector2.ZERO
		stood = stood or (player.grounded and absf(player.global_position.y - 0.6) < 0.05)
	player.input.move = Vector2.ZERO
	_check(stood, "jump onto 0.6 m block", "y=%.2f x=%.2f" % [player.global_position.y, player.global_position.x])

	# Stairs up to the 2 m platform, then down the walkable slope.
	await _place(Vector3(17.0, 0.05, -10.5), -PI * 0.5)
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return player.global_position.x > 21.6, 3.0)
	player.input.move = Vector2.ZERO
	await _frames(int(FPS * 0.3))
	_check(player.global_position.x > 21.2 and absf(player.global_position.y - 2.0) < 0.05, "stairs to the platform", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return player.global_position.x > 30.0, 3.0)
	player.input.move = Vector2.ZERO
	await _frames(int(FPS * 0.3))
	_check(player.global_position.x > 29.6 and player.global_position.y < 0.05 and player.grounded, "down the 25° slope", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	await _place(Vector3(31.0, 0.05, -10.5), PI * 0.5)
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return player.global_position.x < 24.8, 3.0)
	player.input.move = Vector2.ZERO
	await _frames(int(FPS * 0.3))
	_check(player.global_position.x < 25.2 and absf(player.global_position.y - 2.0) < 0.05, "up the 25° slope", "x=%.2f y=%.2f" % [player.global_position.x, player.global_position.y])
	# Keep walking west across the platform and down the stairs (0.25 m risers): ground contact all
	# the way, no landing events (PBZ-010: no sprint pass).
	for label in ["walk"]:
		await _place(Vector3(23.5, 2.05, -10.5), PI * 0.5)
		player.input.move = Vector2(0, 1)
		var landings := player.land_count
		var airborne := 0
		for i in int(FPS * 2.0):
			await get_tree().physics_frame
			if not player.grounded:
				airborne += 1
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
		if was_airborne:  # off the edge: pull back so the fall lands below the platform
			player.input.move = Vector2(0, -1) if player.horizontal_speed() > 0.5 and not player.grounded else Vector2.ZERO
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

	# PBZ-010: first-person only; the inherited third-person camera checks were removed.
	await _crosshair_cases()
	await _camera_extremes()
	await _flashlight_at_wall()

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


## Playtest R01: the crosshair's centre on an object's visible body selects it (first person; the
## third-person view was removed by PBZ-010); the host accepts the point; aiming above the object or standing out of reach does not
## select it; an object the camera sees but the eye cannot is not selected.
func _crosshair_cases() -> void:
	var objects: Array[Node] = [map.find_child("BeachBall", true, false), map.find_child("DoorLampSwitch", true, false),
			map.find_child("CeilingLampNorthSwitch", true, false)]
	objects.append(map.find_children("*", "Door", true, false)[0])
	objects.append(map.find_children("*", "ReadableSign", true, false)[0])
	for device_name in ["IntercomRoomAIntercom", "RadioSouth", "RecorderStation"]:
		objects.append(map.find_child(device_name, true, false))
	for view in ["first person"]:
		await _frames(30)
		for obj in objects:
			var box := _visible_box(obj)
			var centre := box.get_center()
			var stand := _stand_point(obj, centre, 1.6)
			if stand == Vector3.INF:
				_check(false, "crosshair %s: %s" % [view, obj.name], "no free standing point")
				continue
			await _place(stand, 0.0)
			var aim_error := await _aim_at(centre)
			var picked := PlayerInteractor.pick(player, player.crosshair_transform())
			var host := WorldSync.check_reach(player, obj, picked.point) if not picked.is_empty() else "nothing picked"
			# Before R01 (evidence): the eye ray parallel to the view.
			var eye := player.aim_transform().origin
			var old := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
					eye, eye + player.aim_forward() * player.config.interact_distance, PlayerInteractor.RAY_MASK, [player.get_rid()]))
			var old_text := "eye ray: %s" % ("missed" if old.is_empty() or PlayerInteractor.find_interactable(old.collider) != obj
					else "hit %.2f m below" % ((picked.point.y - old.position.y) if not picked.is_empty() else 0.0))
			_check(not picked.is_empty() and picked.node == obj and host == "", "crosshair %s centre selects %s" % [view, obj.name],
					"picked %s, host '%s', aim error %.2f deg, %s" % [picked.get("node", null), host, aim_error, old_text])
			await _aim_at(Vector3(centre.x, box.end.y + 0.2, centre.z))
			picked = PlayerInteractor.pick(player, player.crosshair_transform())
			_check(picked.is_empty() or picked.node != obj, "crosshair %s above %s selects nothing of it" % [view, obj.name], "")
			var far := _stand_point(obj, centre, player.config.interact_distance + 0.6)
			if far != Vector3.INF:
				await _place(far, 0.0)
				await _aim_at(centre)
				picked = PlayerInteractor.pick(player, player.crosshair_transform())
				_check(picked.is_empty() or picked.node != obj, "crosshair %s out of reach of %s" % [view, obj.name], "")
	await _frames(30)
	# Line of sight: a view (as from a camera offset from the eye) that sees a target past a thin wall which
	# blocks the eye. Synthetic bodies high above the map.
	await _place(Vector3(0.0, 40.0, 40.0), 0.0)
	var hover := player.global_position  # restored before each pick (the player falls meanwhile)
	var eye := player.aim_transform().origin
	var target := _probe_body(eye + Vector3(0, 0, -2.0), Vector3(0.3, 0.3, 0.3), 8)
	target.add_to_group(&"interactable")
	var wall := _probe_body(eye + Vector3(0, 0, -1.0), Vector3(0.3, 0.6, 0.05), 1)
	await get_tree().physics_frame
	player.global_position = hover
	player.velocity = Vector3.ZERO
	var side_view := Transform3D.IDENTITY.looking_at(Vector3(-0.5, 0, -2.0)).translated(eye + Vector3(0.5, 0, 0))
	var blocked := PlayerInteractor.pick(player, side_view)
	wall.queue_free()
	await get_tree().physics_frame
	player.global_position = hover
	var clear := PlayerInteractor.pick(player, side_view)
	_check(blocked.is_empty() and not clear.is_empty() and clear.node == target,
			"crosshair target hidden from the eye is not selected", "blocked=%s clear=%s" % [blocked, clear])
	target.queue_free()


## Batch 06 Task 14: the FOV setting at its supported limits (Settings schema) and out-of-range
## values (first person; PBZ-010 removed the third-person settings). Restores the camera defaults.
func _camera_extremes() -> void:
	Settings.set_setting("camera/fov", 500)
	_check(int(Settings.get_setting("camera/fov")) <= 95, "out-of-range FOV is limited", "fov=%s" % Settings.get_setting("camera/fov"))
	var ball: Node = map.find_child("BeachBall", true, false)
	var switch: Node = map.find_child("DoorLampSwitch", true, false)
	for fov in [55, 95]:
		Settings.set_setting("camera/fov", fov)
		await _place(Vector3(0.0, 0.05, -6.0), 0.0)
		await _frames(45)
		var view := "first person FOV %d" % fov
		_check(is_equal_approx(player.camera_rig.camera.fov, float(fov)), "%s: FOV applied" % view, "%.1f" % player.camera_rig.camera.fov)
		var flips := []
		for pitch_deg in [-89, -45, 0, 45, 89]:
			player.pitch = deg_to_rad(pitch_deg)
			await get_tree().process_frame
			await get_tree().process_frame
			var up := player.camera_rig.camera.global_basis.y
			if up.y <= 0.0 or not player.camera_rig.camera.global_position.is_finite():
				flips.append(pitch_deg)
		_check(flips.is_empty(), "%s: view upright at every pitch" % view, str(flips))
		for obj: Node in [ball, switch]:
			var centre := _visible_box(obj).get_center()
			var stand := _stand_point(obj, centre, 1.6)
			if stand == Vector3.INF:
				continue
			await _place(stand, 0.0)
			await _aim_at(centre)
			var picked := PlayerInteractor.pick(player, player.crosshair_transform())
			_check(not picked.is_empty() and picked.node == obj, "%s: crosshair selects %s" % [view, obj.name],
					"picked %s" % picked.get("node", null))
	Settings.reset_category("camera")


## Batch 06 Task 14: the flashlight stays on the player's side of a wall or closed door they face
## at arm's length or closer (first person, several pitches; a test-fixture feature since PBZ-010).
func _flashlight_at_wall() -> void:
	player.set_flashlight(true)
	var bad := []
	if true:
		for c: Array in [["north wall", Vector3(-23.0, 0.05, -7.55), 0.0], ["closed door", Vector3(-29.55, 0.05, 4.0), PI * 0.5]]:
			await _place(c[1], c[2])
			await _frames(20)
			for pitch_deg in [-45, 0, 45]:
				player.pitch = deg_to_rad(pitch_deg)
				await _frames(2)
				var light := player.find_child("Flashlight", true, false) as Node3D
				var head := player.head.global_position
				var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
						head, light.global_position, PlayerInteractor.RAY_MASK, [player.get_rid()]))
				if not hit.is_empty():
					bad.append("%s %d°" % [c[0], pitch_deg])
	player.set_flashlight(false)
	_check(bad.is_empty(), "flashlight stays in front of a wall it faces", "%d of 6 behind geometry %s" % [bad.size(), str(bad)])


## Merged global AABB of the visible meshes (doors: the panel; signs: the board).
func _visible_box(obj: Node) -> AABB:
	var root: Node = obj.panel_body() if obj is Door else obj
	var box := AABB()
	var first := true
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var b := mi.global_transform * mi.get_aabb()
		if obj is ReadableSign and b.size.x < 0.2:
			continue  # the post
		box = b if first else box.merge(b)
		first = false
	return box


## Feet position `distance` m in front of the object (either face), on the floor, with a clear
## world line from eye height to the target point; Vector3.INF if none.
func _stand_point(obj: Node, centre: Vector3, distance: float) -> Vector3:
	var space := get_world_3d().direct_space_state
	var n := (obj as Node3D).global_basis.z
	n.y = 0.0
	if obj is NetProp:
		n = Vector3.BACK
	for dir: Vector3 in [n.normalized(), -n.normalized()]:
		var xz := centre + dir * distance
		var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(xz.x, centre.y + 1.0, xz.z), Vector3(xz.x, -1.0, xz.z), 1))
		if ground.is_empty():
			continue
		var feet: Vector3 = ground.position + Vector3.UP * 0.05
		var eye := feet + Vector3.UP * player.config.eye_height
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, centre, 1, [player.get_rid()]))
		if hit.is_empty() or PlayerInteractor.find_interactable(hit.collider) == obj:
			return feet
	return Vector3.INF


## Turns the player until the crosshair (camera view axis) points at `point` (the camera sits ahead
## of the head pivot, so this iterates); returns the remaining angle in degrees.
func _aim_at(point: Vector3) -> float:
	var error := 180.0
	for i in 40:
		var view := player.crosshair_transform()
		error = rad_to_deg((-view.basis.z).angle_to(point - view.origin))
		if error < 0.1 and i > 2:
			break
		# Correct by the view's own error, so a Camera Angle tilt between body and view converges.
		var d := (point - view.origin).normalized()
		var f := -view.basis.z
		player.rotation.y += wrapf(atan2(-d.x, -d.z) - atan2(-f.x, -f.z), -PI, PI)
		player.pitch = clampf(player.pitch + asin(clampf(d.y, -1.0, 1.0)) - asin(clampf(f.y, -1.0, 1.0)),
				-deg_to_rad(89.0), deg_to_rad(89.0))
		await get_tree().physics_frame
		await get_tree().process_frame
	return error


func _probe_body(at: Vector3, size: Vector3, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.global_position = at
	return body


## Walks (input already set) until `done` or `timeout_sec`.
func _walk_until(done: Callable, timeout_sec: float) -> void:
	for i in int(FPS * timeout_sec):
		if done.call():
			return
		await get_tree().physics_frame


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
