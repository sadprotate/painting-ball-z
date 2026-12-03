## Headless unit checks for provider-independent gameplay/session code (autoloads present).
## Run: godot --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none
## Exit 0 = all PASS. Optional --only=<name> runs one test.
extends Node

const EOS_PACKET_LIMIT := 1170
const RPC_HEADROOM := 64  # SceneMultiplayer header, node path cache id, method id

var _failures := PackedStringArray()
var _count := 0


func _ready() -> void:
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.get_slice("=", 1)
	for method in get_method_list():
		var name: String = method.name
		if name.begins_with("test_") and (only == "" or name == "test_" + only):
			_count += 1
			var before := _failures.size()
			await call(name)
			print("%s %s" % ["PASS" if _failures.size() == before else "FAIL", name])
	print("UNIT %d tests, %d failures %s" % [_count, _failures.size(), str(_failures)])
	Audio.stop_all()  # release playing streams before exit (no leak report)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0 if _failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	if not condition:
		_failures.append(label)
		push_error("CHECK FAILED: " + label)


## Playtest C06: lobby codes are masked until revealed, Copy copies the real code without
## revealing it, the reveal state is shared and resets for a new session.
func test_lobby_code_privacy() -> void:
	var code := "7K2QP9"
	Session.lobby = {code = code, public = false}
	Session.set_code_revealed(false)
	var field := LobbyCodeField.new()
	add_child(field)
	await get_tree().process_frame
	check(field.shown_text() == "••••••" and not (code in field.shown_text()), "code masked by default")
	check(field._field.get_theme_font("font").has_char(LobbyCodeField.MASK_CHAR.unicode_at(0)), "theme font has the mask character")
	check(not field._field.selecting_enabled, "masked code not selectable")
	var copies := [0]
	field.copied.connect(func() -> void: copies[0] += 1)
	field._copy()
	check(copies[0] == 1 and field.shown_text() == "••••••", "copy keeps the code hidden")
	if DisplayServer.get_name() != "headless":
		check(DisplayServer.clipboard_get() == code, "copy puts the real code on the clipboard")
	field._toggle.pressed.emit()
	check(Session.code_revealed and field.shown_text() == code and field._toggle.text == "Hide Code", "Show Code reveals")
	var second := LobbyCodeField.new()
	add_child(second)
	await get_tree().process_frame
	check(second.shown_text() == code, "reveal state shared by code fields of the session")
	second._toggle.pressed.emit()
	check(field.shown_text() == "••••••" and field._toggle.text == "Show Code", "Hide Code masks every field")
	Session.set_code_revealed(true)
	check(not (code in DiagnosticsOverlay.lobby_code_text()) and DiagnosticsOverlay.lobby_code_text().begins_with("••••••"),
			"F3 never shows the code, even when revealed")
	var overlay := DiagnosticsOverlay.new()
	add_child(overlay)
	overlay.visible = true
	overlay._process(1.0)
	check(not (code in overlay._label.text) and overlay._label.text.contains("Lobby code: ••••••"), "F3 overlay text masked")
	overlay.queue_free()
	Session._reset_session()
	check(not Session.code_revealed, "new session starts hidden")
	check(LobbyCodeField.mask("") == "-" and LobbyCodeField.display_text("") == "-", "no code shows a dash")
	field.queue_free()
	second.queue_free()
	Session.lobby = {}


func test_roster_fits_eos_packet() -> void:
	var entries: Array[Dictionary] = []
	for i in 8:
		entries.append({user_id = "0123456789abcdef0123456789abcde%d" % i, peer_id = 2147480000 + i,
			name = "Abcdefghijklmnop", ready = true, host = i == 0, loaded = i % 2 == 0, order = i, spawn = i})
	var encoded := Session.encode_roster(entries)
	var size := var_to_bytes(encoded).size()
	print("  8-player roster: %d bytes" % size)
	check(size + RPC_HEADROOM <= EOS_PACKET_LIMIT, "roster size %d" % size)
	var decoded := Session.decode_roster_entry(encoded[0])
	check(decoded.user_id == entries[0].user_id and decoded.host and decoded.ready and decoded.loaded, "roster round trip")
	check(Session.decode_roster_entry([1, 2]).is_empty(), "malformed roster entry rejected")


func test_player_state_codec() -> void:
	var s := {order = 5, seq = 65535, tp = 3, t = 123456789, pos = Vector3(12.5, -3.25, 40.125),
		vel = Vector3(5.5, -9.0, 0.25), yaw = 5.0, pitch = -1.2, flags = 13, stamina = 0.5,
		jump = 7, land = 255, land_strength = 0.8, action_seq = 9, action = &"throw"}
	var bytes := PlayerStateCodec.encode(s)
	check(bytes.size() == PlayerStateCodec.SIZE, "codec size %d" % bytes.size())
	var d := PlayerStateCodec.decode(bytes)
	check(d.order == 5 and d.seq == 65535 and d.tp == 3 and d.t == 123456789, "codec header")
	check((d.pos as Vector3).is_equal_approx(s.pos), "codec position exact")
	check((d.vel as Vector3).distance_to(s.vel) < 0.01, "codec velocity")
	check(absf(angle_difference(d.yaw, s.yaw)) < 0.001 and absf(d.pitch - s.pitch) < 0.001, "codec angles")
	check(d.flags == 13 and absf(d.stamina - 0.5) < 0.01 and d.jump == 7 and d.land == 255, "codec flags/counters")
	check(d.action == &"throw" and d.action_seq == 9, "codec action")
	var relay := PackedByteArray()
	for i in 8:
		relay.append_array(bytes)
	check(relay.size() + RPC_HEADROOM <= EOS_PACKET_LIMIT, "8-player relay %d bytes" % relay.size())
	check(PlayerStateCodec.decode(bytes.slice(0, 20)).is_empty(), "short record rejected")
	var bad := bytes.duplicate()
	bad.encode_float(8, NAN)
	check(PlayerStateCodec.decode(bad).is_empty(), "non-finite record rejected")
	check(PlayerStateCodec.seq_newer(2, 65530) and not PlayerStateCodec.seq_newer(65530, 2), "seq wrap-around")
	check(not PlayerStateCodec.seq_newer(4, 4), "seq equal is not newer")


func test_snapshot_buffer() -> void:
	var buf := SnapshotBuffer.new()
	buf.delay_ms = 100.0
	# Sender clock 1000 ms behind the receiver; one state every 50 ms, x = t / 100.
	for i in 6:
		var t := 10000 + i * 50
		buf.push(t, {pos = Vector3(t / 100.0, 0, 0), vel = Vector3(0.5, 0, 0)}, t + 1000 + (i % 2) * 20)
	# now = 11300 -> target sender time 11300 - 1000 - 100 = 10200 -> x = 102.
	var s := buf.sample(11300)
	check(absf((s.pos as Vector3).x - 102.0) < 0.01, "interpolated x %.3f" % (s.pos as Vector3).x)
	s = buf.sample(11325)  # target 10225: between 10200 and 10250
	check(absf((s.pos as Vector3).x - 102.25) < 0.01, "interpolated mid x %.3f" % (s.pos as Vector3).x)
	s = buf.sample(11450)  # target 10350: newest is 10250, extrapolate 100 ms at 0.5 m/s
	check(absf((s.pos as Vector3).x - 102.55) < 0.01, "extrapolated x %.3f" % (s.pos as Vector3).x)
	s = buf.sample(12500)  # far past: extrapolation capped at 200 ms
	check(absf((s.pos as Vector3).x - 102.6) < 0.01, "extrapolation cap x %.3f" % (s.pos as Vector3).x)
	buf.push(10100, {pos = Vector3(-1, 0, 0)}, 12600)
	check(absf((buf.newest().pos as Vector3).x - 102.5) < 0.01, "out-of-order state ignored")
	buf.clear()
	check(buf.is_empty() and buf.sample(0).is_empty(), "cleared buffer empty")


func test_prop_snapshot_codec() -> void:
	var ball := (load("res://game/objects/beach_ball.tscn") as PackedScene).instantiate() as NetProp
	add_child(ball)
	ball.net_index = 513
	ball.global_transform = Transform3D(Basis(Vector3(0.3, 1, 0.2).normalized(), 1.1), Vector3(-7.25, 0.5, 33.125))
	ball.linear_velocity = Vector3(3, -4, 0.5)
	var bytes := ball.encode_snapshot(987654)
	check(bytes.size() == NetProp.SNAPSHOT_SIZE, "prop snapshot size %d" % bytes.size())
	var s := NetProp.decode_snapshot(bytes, 0)
	check(s.index == 513 and s.t == 987654, "prop header")
	check((s.pos as Vector3).is_equal_approx(ball.global_position), "prop position exact")
	check((s.rot as Quaternion).angle_to(ball.global_basis.get_rotation_quaternion()) < 0.002, "prop rotation")
	var packet := PackedByteArray()
	for i in WorldSync.MAX_PROPS_PER_PACKET:
		packet.append_array(bytes)
	check(packet.size() + RPC_HEADROOM <= EOS_PACKET_LIMIT, "full prop packet %d bytes" % packet.size())
	check(NetProp.decode_snapshot(bytes, 1).is_empty(), "short prop record rejected")
	var bad := bytes.duplicate()
	bad.encode_float(6, INF)
	check(NetProp.decode_snapshot(bad, 0).is_empty(), "non-finite prop record rejected")
	check(ball.interaction_prompt(null) == ball.prompt, "free prop offers pickup")
	ball.holder = "someone"
	check(ball.interaction_prompt(null) == "", "held prop offers nothing")
	ball.queue_free()


func test_door_and_switch_state() -> void:
	var door := Door.new()
	add_child(door)
	check(door.interaction_prompt(null) == door.prompt_open and door.get_obstruction() == 1.0, "closed door")
	door.apply_state({open = true, swing = -1.0})
	check(door.is_open and door.swing == -1.0 and door.interaction_prompt(null) == door.prompt_close, "door state applied")
	for i in 60:
		await get_tree().physics_frame
	check(door.get_open_amount() == 1.0 and door.get_obstruction() == 0.0, "door animates open (%.6f, obstruction %.6f)" % [door.get_open_amount(), door.get_obstruction()])
	check(door.get_state() == {open = true, swing = -1.0}, "door state round trip")
	door.queue_free()
	var light := OmniLight3D.new()
	add_child(light)
	var sw := LightSwitch.new()
	add_child(sw)
	sw.targets = [sw.get_path_to(light)]
	sw.apply_state({on = false})
	check(not sw.is_on and not light.visible, "switch turns a plain light off")
	sw.apply_state({on = true})
	check(sw.is_on and light.visible and sw.get_state() == {on = true}, "switch turns it on")
	sw.queue_free()
	light.queue_free()


func test_surface_lookup() -> void:
	var library := SurfaceLibrary.get_default()
	check(library.surfaces.size() >= 2 and library.fallback != null, "library loaded")
	var body := StaticBody3D.new()
	body.set_meta(&"surface", &"metal")
	var child := Node3D.new()
	body.add_child(child)
	check(SurfaceLibrary.surface_of(child).id == &"metal", "tag found on ancestor")
	check(SurfaceLibrary.surface_of(Node3D.new()).id == library.fallback.id, "untagged uses fallback")
	body.set_meta(&"surface", &"unknown")
	check(SurfaceLibrary.surface_of(body) == library.fallback, "unknown tag uses fallback")
	check(library.by_index(library.index_of(library.find(&"metal"))).id == &"metal", "wire index round trip")
	body.free()


func test_door_never_traps() -> void:
	var was_host := Session.is_host
	Session.is_host = true
	var door := Door.new()
	add_child(door)
	door.apply_state({open = true, swing = 1.0})
	for i in 50:
		await get_tree().physics_frame
	var blocker := StaticBody3D.new()
	blocker.collision_layer = 2  # player layer
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	shape.shape = capsule
	blocker.add_child(shape)
	blocker.position = Vector3(0.0, 0.9, -0.5)  # in the closing sweep (swing +1 side)
	add_child(blocker)
	await get_tree().physics_frame
	await get_tree().physics_frame
	door.host_interact(null)
	check(door.is_open, "close refused while a player stands in the sweep")
	remove_child(blocker)
	await get_tree().physics_frame
	await get_tree().physics_frame
	door.host_interact(null)
	check(not door.is_open, "closes when clear")
	for i in 10:
		await get_tree().physics_frame
	add_child(blocker)
	for i in 5:
		await get_tree().physics_frame
	check(door.is_open, "reopens when someone steps into the closing door")
	blocker.queue_free()
	door.queue_free()
	Session.is_host = was_host


func test_graphics_settings() -> void:
	GraphicsSettings.apply(get_viewport())
	check(GraphicsSettings.shadow_quality() == "medium", "default shadow quality")
	check(get_viewport().positional_shadow_atlas_size == 2048, "positional atlas %d" % get_viewport().positional_shadow_atlas_size)


func test_gameplay_noise() -> void:
	var config := GameNoise.config
	check(config.step_intensity(PlayerCharacter.Gait.CROUCH) == 0.2 and config.step_intensity(PlayerCharacter.Gait.WALK) == 0.5
		and config.step_intensity(PlayerCharacter.Gait.SPRINT) == 1.0 and config.step_intensity(PlayerCharacter.Gait.IDLE) == 0.0
		and config.landing == 0.8, "noise intensities 20/50/100 %, landing 80 %")
	var count := GameNoise.recent.size()
	GameNoise.emit_noise(Vector3(1, 0, 2), "p1", &"footstep", 0.5, &"metal", 1.25)
	check(GameNoise.recent.size() == count, "clients and menus emit nothing")
	var was_host := Session.is_host
	var was_state := Session.state
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	var received: Array[Dictionary] = []
	var on_noise := func(e: Dictionary) -> void: received.append(e)
	GameNoise.noise_emitted.connect(on_noise)
	GameNoise.emit_noise(Vector3(1, 0, 2), "p1", &"footstep", 0.5, &"metal", 1.25)
	GameNoise.noise_emitted.disconnect(on_noise)
	Session.is_host = was_host
	Session.state = was_state
	check(received.size() == 1, "host emits one event")
	if received.size() == 1:
		var e := received[0]
		check(e.source_id == "p1" and e.category == &"footstep" and e.surface == &"metal" and absf(e.intensity - 0.625) < 0.001
			and absf(e.radius - 0.625 * config.full_radius) < 0.001 and e.time_ms > 0, "event fields %s" % str(e))
		check(GameNoise.audible_at(Vector3(1, 0, 10)).size() >= 1 and GameNoise.audible_at(Vector3(1, 0, 40)).is_empty(), "audible_at radius")


func test_world_snapshot() -> void:
	var was_host := Session.is_host
	Session.is_host = true
	var map := (load("res://world/test_map/test_map.tscn") as PackedScene).instantiate() as MatchWorld
	add_child(map)
	var player := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	var user_id := Session.local_user_id()
	player.setup(user_id, true, PlayerConfig.load_default())
	player.input.scripted = true
	map.players_root.add_child(player)
	player.teleport(Vector3(3.0, 0.05, 4.0), 0.5)
	WorldSync.register_player(player)
	for i in 3:
		await get_tree().physics_frame
	var by_id := {}
	for e in WorldSync.entities:
		by_id[str(e.get("net_id"))] = e
	var door := by_id.get("Interaction/DoorWallDoor") as Door
	var light := by_id.get("Lighting/SpotlightSwitch") as LightSwitch
	var ball := by_id.get("BeachBall") as NetProp
	check(door != null and light != null and ball != null, "snapshot: test map entities found")
	if door == null or light == null or ball == null:
		map.queue_free()
		Session.is_host = was_host
		return
	var snap := WorldSync.capture_snapshot()
	var bytes := WorldSync.snapshot_to_bytes(snap)
	var decoded := WorldSync.snapshot_from_bytes(bytes)
	print("  snapshot: %d entities, %d players, %d bytes" % [snap.entities.size(), snap.players.size(), bytes.size()])
	check(decoded == snap, "snapshot survives encoding unchanged")
	check(decoded.entities.size() == WorldSync.entities.size() and decoded.players.has(user_id), "snapshot keyed by net_id and user_id")
	check(WorldSync.snapshot_from_bytes(PackedByteArray([1, 2])).is_empty(), "malformed snapshot bytes rejected")
	var ball_pos: Vector3 = snap.entities["BeachBall"].pos
	# Change the world, then restore.
	door.apply_state({open = true, swing = 1.0})
	light.apply_state({on = true})
	ball.apply_state({holder = "", pos = Vector3(6, 2, 6), rot = Quaternion.IDENTITY})
	player.teleport(Vector3(-5.0, 0.05, -5.0), -1.0)
	player.stamina.value = 10.0
	await get_tree().physics_frame
	check(WorldSync.restore_snapshot(decoded), "restore accepted")
	check(not door.is_open and not light.is_on, "door and switch restored")
	check(ball.global_position.distance_to(ball_pos) < 0.01, "ball position restored")
	var saved: Dictionary = snap.players[user_id]
	check(player.global_position.distance_to(saved.pos) < 0.01 and absf(player.rotation.y - float(saved.yaw)) < 0.001, "player position and yaw restored")
	check(absf(player.stamina.value - float(snap.players[user_id].stamina)) < 0.01, "player stamina restored")
	var other := snap.duplicate(true)
	other.map = "res://elsewhere.tscn"
	check(not WorldSync.restore_snapshot(other), "snapshot of another map rejected")
	WorldSync.unregister_player(user_id)
	map.queue_free()
	await get_tree().process_frame
	Session.is_host = was_host


func test_sound_library() -> void:
	var ids: Array[StringName] = [&"jump", &"ball_pickup", &"ball_throw", &"ball_drop", &"ball_impact_concrete",
		&"ball_impact_metal", &"door_open", &"door_close", &"switch_click", &"flashlight_click", &"emitter_hum"]
	for surface in SurfaceLibrary.get_default().surfaces:
		ids.append_array([surface.footstep_sound, surface.landing_sound, surface.impact_sound])
	var missing := ids.filter(func(id: StringName) -> bool: return not Audio.has_sound(id))
	check(missing.is_empty(), "missing sounds %s" % str(missing))
	check(Audio.library.get_stream(&"step_concrete") is AudioStreamRandomizer, "footsteps have variations")
	check(Audio.has_sound(&"click") or Audio.library.ui_click != null, "Batch 01 interface sounds kept")
	var emitter := SoundEmitter.new()
	add_child(emitter)
	check(emitter.bus == &"Ambience" and emitter.stream is AudioStreamWAV and (emitter.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "emitter loops on Ambience")
	emitter.queue_free()


## Playtest R03: another player's flashlight aimed at the viewer causes glare that depends on the
## beam and view angles and the distance, is blocked by walls, rises and fades smoothly (no
## flashing), stays capped with several sources, and only remote flashlights are glare sources.
func test_flashlight_glare() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.global_position = Vector3(0.0, 60.0, 0.0)
	camera.make_current()
	var glare := FlashlightGlare.from_config(PlayerConfig.load_default())
	glare.set_process(false)  # stepped by hand below
	add_child(glare)
	var space := camera.get_world_3d().direct_space_state
	var light := SpotLight3D.new()
	light.spot_range = 20.0
	light.spot_angle = 26.0
	add_child(light)
	var strength := func(distance: float, beam_off: float, view_off: float) -> float:
		camera.global_rotation = Vector3(0.0, deg_to_rad(view_off), 0.0)
		light.global_position = camera.global_position + Vector3(0.0, 0.0, -distance)
		light.look_at(camera.global_position)
		light.rotate_y(deg_to_rad(beam_off))
		return glare.target_strength(light, camera, space)
	var near: float = strength.call(4.0, 0.0, 0.0)
	var far: float = strength.call(9.0, 0.0, 0.0)
	check(near > 0.4, "facing flashlight at 4 m glares (%.2f)" % near)
	check(far > 0.0 and far < near, "weaker farther away (%.2f < %.2f)" % [far, near])
	check(strength.call(glare.glare_range + 0.5, 0.0, 0.0) == 0.0, "none beyond the glare range")
	var edge: float = strength.call(4.0, 14.0, 0.0)
	check(edge > 0.0 and edge < near, "weaker near the beam edge (%.2f)" % edge)
	check(strength.call(4.0, 30.0, 0.0) == 0.0, "none when the beam is aimed elsewhere")
	var side: float = strength.call(4.0, 0.0, 30.0)
	check(side > 0.0 and side < near, "weaker when the viewer looks to the side (%.2f)" % side)
	check(strength.call(4.0, 0.0, 90.0) == 0.0, "none when the viewer looks away")
	strength.call(4.0, 0.0, 0.0)
	light.visible = false
	check(glare.target_strength(light, camera, space) == 0.0, "none when the flashlight is off")
	light.visible = true
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 2.0, 0.1)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = camera.global_position + Vector3(0.0, 0.0, -2.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(glare.target_strength(light, camera, space) == 0.0, "blocked by a wall or closed door")
	wall.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Smooth rise and fall, steps of 50 ms.
	light.add_to_group(FlashlightGlare.GROUP)
	var peak := near * glare.intensity
	glare._process(0.05)
	var first := glare.total()
	check(first > 0.0 and first < peak * 0.25, "rises gradually, not instantly (%.2f of %.2f)" % [first, peak])
	for i in 30:
		glare._process(0.05)
	check(absf(glare.total() - peak) < 0.01, "settles at the target (%.2f)" % glare.total())
	light.visible = false
	glare._process(0.05)
	check(glare.total() > peak * 0.8, "fades out instead of cutting off")
	for i in 50:
		glare._process(0.05)
	check(glare.total() == 0.0, "gone after the fade-out")
	light.visible = true
	for i in 30:
		glare._process(0.05)
	var low := 1.0
	var high := 0.0
	for i in 40:  # another player toggling the flashlight 5 times a second for 4 s
		light.visible = i % 4 < 2
		glare._process(0.05)
		if i >= 20:
			low = minf(low, glare.total())
			high = maxf(high, glare.total())
	check(high - low < 0.25 * peak, "fast toggling is damped (ripple %.2f of %.2f)" % [high - low, peak])
	light.visible = true
	# Several sources: combined glare and the drawn flares stay within max_total.
	var extra: Array[SpotLight3D] = []
	for i in 3:
		var other := light.duplicate() as SpotLight3D
		add_child(other)
		other.global_transform = light.global_transform.translated(Vector3(0.3 * (i + 1), 0.0, 0.0))
		other.look_at(camera.global_position)
		other.add_to_group(FlashlightGlare.GROUP)
		extra.append(other)
	for i in 40:
		glare._process(0.05)
	var drawn := 0.0
	for item in glare._draw_list:
		drawn += float(item.strength)
	check(glare.total() <= glare.max_total + 0.0001 and drawn <= glare.max_total + 0.0001,
			"four sources capped (total %.2f, drawn %.2f, cap %.2f)" % [glare.total(), drawn, glare.max_total])
	for other in extra:
		other.queue_free()
	light.queue_free()
	glare.queue_free()
	camera.queue_free()
	# Only other players' flashlights are sources (with a bright lens); the local one is not.
	var scene := load("res://game/player/player.tscn") as PackedScene
	var remote := scene.instantiate() as PlayerCharacter
	remote.setup("glare-remote", false)
	add_child(remote)
	remote.set_flashlight(true)
	var lens := remote._flashlight.get_node_or_null("Lens") as MeshInstance3D
	check(remote._flashlight.is_in_group(FlashlightGlare.GROUP) and lens != null, "remote flashlight is a glare source with a lens")
	var local := scene.instantiate() as PlayerCharacter
	local.setup("glare-local", true, PlayerConfig.load_default())
	local.input.scripted = true
	add_child(local)
	local.set_flashlight(true)
	check(not local._flashlight.is_in_group(FlashlightGlare.GROUP), "own flashlight never glares")
	check(local.get_node_or_null("FlashlightGlare") is FlashlightGlare, "local player has the glare effect")
	remote.queue_free()
	local.queue_free()
	await get_tree().process_frame
