## Headless unit checks for provider-independent gameplay/session code (autoloads present).
## Run: godot --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none
## Exit 0 = all PASS. Optional --only=<name> runs one test.
## PBZ-097: a GDScript runtime error during a test fails it (ScriptErrors): such an error aborts the
## function it happens in, which could otherwise end a check early and silently.
extends Node

const EOS_PACKET_LIMIT := 1170
const RPC_HEADROOM := 64  # SceneMultiplayer header, node path cache id, method id

var _failures := PackedStringArray()
var _count := 0
var _script_errors := ScriptErrors.new()


## Counts GDScript runtime errors (never engine errors or push_error, which tests provoke on purpose).
class ScriptErrors extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int,
			_script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _ready() -> void:
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.get_slice("=", 1)
	OS.add_logger(_script_errors)
	for method in get_method_list():
		var name: String = method.name
		if name.begins_with("test_") and (only == "" or name == "test_" + only):
			_count += 1
			var before := _failures.size()
			var errors_before := _script_errors.count
			await call(name)
			check(_script_errors.count == errors_before, "%s: %d GDScript runtime errors (see SCRIPT ERROR above)" % [name, _script_errors.count - errors_before])
			print("%s %s" % ["PASS" if _failures.size() == before else "FAIL", name])
	OS.remove_logger(_script_errors)
	print("UNIT %d tests, %d failures %s" % [_count, _failures.size(), str(_failures)])
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit(0 if _failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	if OS.get_environment("PBZ_TEST_VERBOSE") != "":
		print("CHECK ", "ok: " if condition else "FAILED: ", label)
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
		vel = Vector3(5.5, -9.0, 0.25), yaw = 5.0, pitch = -1.2, flags = 15,
		jump = 7, dodge = 4, land = 255, land_strength = 0.8, action_seq = 9, action = &"throw", impulse = 201}
	var bytes := PlayerStateCodec.encode(s)
	check(bytes.size() == PlayerStateCodec.SIZE, "codec size %d" % bytes.size())
	var d := PlayerStateCodec.decode(bytes)
	check(d.order == 5 and d.seq == 65535 and d.tp == 3 and d.t == 123456789, "codec header")
	check((d.pos as Vector3).is_equal_approx(s.pos), "codec position exact")
	check((d.vel as Vector3).distance_to(s.vel) < 0.01, "codec velocity")
	check(absf(angle_difference(d.yaw, s.yaw)) < 0.001 and absf(d.pitch - s.pitch) < 0.001, "codec angles")
	check(d.flags == 15 and d.flags & PlayerStateCodec.FLAG_SLIDE != 0 and d.dodge == 4 and d.jump == 7 and d.land == 255, "codec flags/counters (byte 31 dodge count, PBZ-016)")
	check(d.action == &"throw" and d.action_seq == 9, "codec action")
	check(d.impulse == 201, "codec impulse acknowledgement (byte 37, PBZ-024)")
	var rider := PlayerStateCodec.decode(PlayerStateCodec.encode(s.merged({ride = 3, rt = 4000000000}, true)))
	var clamped := PlayerStateCodec.decode(PlayerStateCodec.encode(s.merged({ride = 999, rt = -5}, true)))
	check(d.ride == 0 and d.rt == 0 and rider.ride == 3 and rider.rt == 4000000000 and clamped.ride == 255 and clamped.rt == 0,
		"codec ride: platform and arena ms (bytes 38-42, PBZ-097), none by default, clamped to their ranges")
	var hopped := PlayerStateCodec.decode(PlayerStateCodec.encode(s.merged({hop = 300}, true)))
	check(d.hop == 0 and hopped.hop == 300 & 0xFF, "codec portal counter (byte 43, PBZ-101): 0 by default, mod 256")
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
	check((s.vel as Vector3) == Vector3.ZERO, "B06-W01: no states past the cap: the proxy stands still")
	buf.push(10100, {pos = Vector3(-1, 0, 0)}, 12600)
	check(absf((buf.newest().pos as Vector3).x - 102.5) < 0.01, "out-of-order state ignored")
	buf.clear()
	check(buf.is_empty() and buf.sample(0).is_empty(), "cleared buffer empty")
	# PBZ-097: a rider's offset from its platform interpolates between states on the same platform,
	# is dropped across boarding or leaving, and extrapolates with the velocity relative to it.
	var rides := SnapshotBuffer.new()
	rides.delay_ms = 100.0
	rides.push(1000, {pos = Vector3(0, 0, 0), vel = Vector3(1, 0, 0), ride = 2, local = Vector3(0, 0, 0)}, 2000)
	rides.push(1050, {pos = Vector3(5, 0, 0), vel = Vector3(1, 0, 0), ride = 2, local = Vector3(0.1, 0, 0)}, 2050)
	rides.push(1100, {pos = Vector3(9, 0, 0), vel = Vector3(1, 0, 0), ride = 0}, 2100)
	var between := rides.sample(2125)
	var leaving := rides.sample(2175)
	var alone := SnapshotBuffer.new()
	alone.delay_ms = 100.0
	alone.push(1000, {pos = Vector3(0, 0, 0), vel = Vector3(2, 0, 0), ride = 1, local = Vector3(0.5, 0, 0)}, 2000)
	var ahead := alone.sample(2150)
	check(between.has("local") and absf((between.local as Vector3).x - 0.05) < 0.001 and not leaving.has("local")
		and absf((ahead.local as Vector3).x - 0.6) < 0.001,
		"PBZ-097: a rider's platform offset interpolates on one platform, not across boarding or leaving, and extrapolates")


func test_prop_snapshot_codec() -> void:
	var ball := (load("res://tests/fixtures/test_map/objects/beach_ball.tscn") as PackedScene).instantiate() as NetProp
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
	var untagged := Node3D.new()
	check(SurfaceLibrary.surface_of(untagged).id == library.fallback.id, "untagged uses fallback")
	untagged.free()  # round 6: was never freed (the "1 ObjectDB instance was leaked at exit" warning)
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
		and config.step_intensity(PlayerCharacter.Gait.IDLE) == 0.0
		and config.landing == 0.8, "noise intensities crouch 20 %, walk 50 %, landing 80 % (no sprint, PBZ-010)")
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
	var map := (load("res://tests/fixtures/test_map/test_map.tscn") as PackedScene).instantiate() as MatchWorld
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
	await get_tree().physics_frame
	check(WorldSync.restore_snapshot(decoded), "restore accepted")
	check(not door.is_open and not light.is_on, "door and switch restored")
	check(ball.global_position.distance_to(ball_pos) < 0.01, "ball position restored")
	var saved: Dictionary = snap.players[user_id]
	check(player.global_position.distance_to(saved.pos) < 0.01 and absf(player.rotation.y - float(saved.yaw)) < 0.001, "player position and yaw restored")
	check(not snap.players[user_id].has("stamina"), "no stamina in the player snapshot (PBZ-010)")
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
	# Batch 03: registered with Acoustics, the emitter plays through a pooled bus sending to Ambience.
	var bus_index := AudioServer.get_bus_index(emitter.bus)
	var on_ambience := emitter.bus == &"Ambience" or (bus_index != -1 and AudioServer.get_bus_send(bus_index) == &"Ambience")
	check(on_ambience and emitter.stream is AudioStreamWAV and (emitter.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "emitter loops on Ambience")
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


## Batch 03 Tasks 09/11: voice activation opens on speech after activation_frames, ignores a
## single click, holds short pauses (hangover), closes after it, and steady background noise
## above the threshold raises the effective threshold until the gate closes.
func test_voice_activity() -> void:
	var cfg := VoiceConfig.new()
	var vad := VoiceActivity.new()
	vad.configure(cfg, cfg.default_threshold_db)
	for i in 50:
		vad.process(-80.0)
	check(not vad.active, "vad: silence stays closed")
	vad.process(-20.0)
	vad.process(-80.0)
	check(not vad.active, "vad: a single click does not open")
	vad.process(-20.0)
	vad.process(-20.0)
	check(vad.active, "vad: speech opens after activation_frames")
	for i in 30:  # 300 ms pause < 450 ms hangover
		vad.process(-80.0)
	check(vad.active, "vad: short pause held by the hangover")
	for i in 20:
		vad.process(-80.0)
	check(not vad.active, "vad: closes after the hangover")
	vad.reset()
	for i in 3000:  # 30 s of steady noise at -40 dB (above the -46 dB threshold)
		vad.process(-40.0)
	check(not vad.active, "vad: steady noise closes the gate (floor %.1f dB)" % vad.noise_floor_db)
	check(vad.effective_threshold() > -40.0, "vad: effective threshold rose above the noise")
	vad.process(-15.0)
	vad.process(-15.0)
	check(vad.active, "vad: speech over the noise still opens")


## Batch 03 Task 11: speaking intensity follows the measured level only, maps whisper/normal/
## shout to about 5/15/30 m, stays within [min_range, max_range] for any input, and calibration
## is bounded.
func test_speaking_intensity() -> void:
	var cfg := VoiceConfig.new()
	var si := SpeakingIntensity.new(cfg)
	check(is_equal_approx(si.level_to_intensity(-60.0), 0.0), "intensity: below whisper = 0")
	check(is_equal_approx(si.level_to_intensity(cfg.whisper_level_db), 0.0), "intensity: whisper = 0")
	check(is_equal_approx(si.level_to_intensity(cfg.normal_level_db), 0.5), "intensity: normal = 0.5")
	check(is_equal_approx(si.level_to_intensity(cfg.shout_level_db), 1.0), "intensity: shout = 1")
	check(is_equal_approx(si.level_to_intensity(0.0), 1.0), "intensity: above shout = 1")
	check(is_equal_approx(SpeakingIntensity.range_for(0.0, cfg), 5.0), "range: whisper 5 m")
	check(is_equal_approx(SpeakingIntensity.range_for(0.5, cfg), 15.0), "range: normal 15 m")
	check(is_equal_approx(SpeakingIntensity.range_for(1.0, cfg), 30.0), "range: shout 30 m")
	check(is_equal_approx(SpeakingIntensity.range_for(NAN, cfg), 15.0), "range: NaN -> normal")
	check(is_equal_approx(SpeakingIntensity.range_for(7.0, cfg), 30.0), "range: out of range clamps")
	var wild := VoiceConfig.new()
	wild.whisper_range = 0.2
	wild.shout_range = 500.0
	check(SpeakingIntensity.range_for(0.0, wild) >= wild.min_range and SpeakingIntensity.range_for(1.0, wild) <= wild.max_range,
		"range: bounded by min/max even with extreme config")
	check(is_equal_approx(SpeakingIntensity.distance_gain(1.0, 15.0, cfg), 1.0), "gain: full volume nearby")
	check(SpeakingIntensity.distance_gain(15.0, 15.0, cfg) == 0.0, "gain: silent at the range")
	var previous := 1.0
	var monotonic := true
	for d in range(2, 15):
		var g := SpeakingIntensity.distance_gain(float(d), 15.0, cfg)
		monotonic = monotonic and g <= previous
		previous = g
	check(monotonic, "gain: decreases with distance")
	var whisper := SpeakingIntensity.range_for(0.0, cfg)
	var normal := SpeakingIntensity.range_for(0.5, cfg)
	var shout := SpeakingIntensity.range_for(1.0, cfg)
	check(SpeakingIntensity.distance_gain(10.0, whisper, cfg) == 0.0 and SpeakingIntensity.distance_gain(10.0, normal, cfg) > 0.0,
		"dynamic: a whisper is inaudible at 10 m, normal speech audible")
	check(SpeakingIntensity.distance_gain(25.0, normal, cfg) == 0.0 and SpeakingIntensity.distance_gain(25.0, shout, cfg) > 0.0,
		"dynamic: normal speech inaudible at 25 m, a shout audible")
	check(is_equal_approx(SpeakingIntensity.calibration_for(-30.0, cfg), 2.0), "calibration: offset to normal")
	check(is_equal_approx(SpeakingIntensity.calibration_for(-70.0, cfg), cfg.calibration_limit_db), "calibration: bounded up")
	check(is_equal_approx(SpeakingIntensity.calibration_for(0.0, cfg), -cfg.calibration_limit_db), "calibration: bounded down")
	for i in 100:  # 1 s of shouting
		si.update(cfg.shout_level_db, true, 0.01)
	check(si.value > 0.9, "smoothing: rises to a shout (%.2f)" % si.value)
	for i in 300:  # 3 s of silence
		si.update(-80.0, false, 0.01)
	check(si.value < 0.1, "smoothing: decays after speech (%.2f)" % si.value)


## Batch 03 Tasks 08/09: a synthetic 10 ms chunk is mixed to mono, scaled by gain and converted to
## int16 with the right level; voice stays off until the microphone notice is accepted; choosing
## a transmitting mode accepts it; voice metadata fits one EOS packet for eight players.
func test_voice_capture_and_modes() -> void:
	var mic: MicCapture = Voice.mic
	var got := {}
	var on_chunk := func(frames: PackedInt32Array, _raw: PackedVector2Array, level_db: float) -> void:
		got.frames = frames
		got.level = level_db
	mic.chunk_captured.connect(on_chunk)
	var saved_gain := mic.gain_db
	mic.gain_db = 0.0
	var raw := PackedVector2Array()
	for i in 480:
		var s := 0.5 * sin(TAU * 440.0 * i / 48000.0)
		raw.append(Vector2(s, s))
	mic._process_chunk(raw)
	check(got.get("frames", PackedInt32Array()).size() == 480, "capture: one 10 ms chunk = 480 frames")
	var peak := 0
	for f: int in got.get("frames", PackedInt32Array()):
		peak = maxi(peak, absi(f))
	check(peak > 16000 and peak < 16400, "capture: int16 peak of a 0.5 sine (%d)" % peak)
	check(absf(float(got.get("level", 0.0)) - (-9.03)) < 0.3, "capture: RMS level %.2f dB" % float(got.get("level", 0.0)))
	mic.gain_db = 6.0
	mic._process_chunk(raw)
	check(absf(float(got.get("level", 0.0)) - (-3.03)) < 0.4, "capture: +6 dB gain applied (%.2f dB)" % float(got.get("level", 0.0)))
	mic.gain_db = saved_gain
	mic.chunk_captured.disconnect(on_chunk)
	var saved_consent: Variant = Settings.get_value("voice", "consent", "")
	var saved_mode: Variant = Settings.get_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	Settings.set_value("voice", "consent", "")
	Settings.set_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	check(Voice.effective_mode() == Voice.Mode.OFF, "modes: no transmission before the microphone notice")
	Voice.set_mode(Voice.Mode.PUSH_TO_TALK)
	check(Voice.consent() == "granted" and Voice.effective_mode() == Voice.Mode.PUSH_TO_TALK, "modes: choosing push-to-talk accepts the notice")
	Voice.set_consent(false)
	check(Voice.effective_mode() == Voice.Mode.OFF, "modes: declining keeps the microphone off")
	check(not mic.is_requested(&"session"), "modes: no session capture outside a session")
	Settings.set_value("voice", "consent", saved_consent)
	Settings.set_value("voice", "mode", saved_mode)
	check(8 * 4 + RPC_HEADROOM < EOS_PACKET_LIMIT, "metadata: eight speakers fit one packet")


## Recording station (Task 24): explicit start, refused while the microphone is off, blocks
## voice transmission while recording, bounded duration, local looped playback through the
## acoustics, cleared on demand. Synthetic chunks; a real microphone is a HUMAN TEST.
## Round 4 (BUG-002): device audio is cut into 10 ms chunks at the mix rate; a device at another
## rate is resampled continuously (no gaps or repeats at chunk edges).
func test_mic_resample() -> void:
	var mic := MicCapture.new()
	var got: Array[PackedVector2Array] = []
	mic.chunk_captured.connect(func(_f: PackedInt32Array, raw: PackedVector2Array, _l: float) -> void: got.append(raw))
	mic.sample_rate = 48000
	mic.chunk_frames = 480
	var tone := func(rate: int, start: int, count: int) -> PackedVector2Array:
		var out := PackedVector2Array()
		for i in count:
			var v := 0.5 * sin(TAU * 300.0 * float(start + i) / float(rate))
			out.append(Vector2(v, v))
		return out
	mic._feed(tone.call(48000, 0, 1000), 48000)
	mic._feed(tone.call(48000, 1000, 1000), 48000)
	check(got.size() == 4 and got[0].size() == 480, "resample: 2000 frames at 48 kHz = 4 chunks of 480 (%d)" % got.size())
	got.clear()
	mic._in_buf.clear()
	var fed := 0
	for block in 10:  # 1 s at 44.1 kHz in uneven blocks
		var n := 4410 + (block % 3) * 7 - 7
		mic._feed(tone.call(44100, fed, n), 44100)
		fed += n
	var expected := int(float(fed) * 48000.0 / 44100.0 / 480.0)
	check(absi(got.size() - expected) <= 1 and got[0].size() == 480, "resample 44.1 -> 48 kHz: %d chunks (expected about %d)" % [got.size(), expected])
	var worst := 0.0
	var idx := 0
	for chunk in got:
		for f in chunk:
			var want := 0.5 * sin(TAU * 300.0 * float(idx) / 48000.0)
			worst = maxf(worst, absf(f.x - want))
			idx += 1
	check(worst < 0.01, "resample: continuous 300 Hz tone across chunk edges (max error %.4f)" % worst)
	mic.free()


## EOS SDK log redaction and the clock check helpers (round 4, BUG-001). Sample values only.
func test_eos_log_redaction() -> void:
	var jwt := "eyJhbGciOiJSUzI1NiJ9.%s.c2lnbmF0dXJl" % Marshalls.utf8_to_base64('{"iat":1700000000,"sub":"x"}').replace("=", "").replace("+", "-").replace("/", "_")
	var s := EOSSdkLog.sanitize("LogEOSRTC: token=abc123 Authorization: Bearer zzz9 id %s from 192.168.1.20:5000 and fe80:0:0:0:1:2:3:4 url https://api.example.com/rtc/join?room=R1&key=K2 secret\":\"S3\" code QX7P2M at 19:27:01" % jwt,
		PackedStringArray(["QX7P2M"]))
	for leaked in ["abc123", "zzz9", "eyJ", "192.168", "fe80", "room=R1", "K2", "S3", "QX7P2M"]:
		check(not s.contains(leaked), "SDK log redaction removes %s (%s)" % [leaked, s])
	check(s.contains("api.example.com/rtc/join") and s.contains("19:27:01") and s.begins_with("LogEOSRTC"), "SDK log redaction keeps hosts, times and text (%s)" % s)
	check(EOSSdkLog.sanitize("x".repeat(1000)).length() <= EOSSdkLog.MAX_LINE_CHARS + 1, "SDK log lines are truncated")
	# B06 O-02: plain "key: value", tokens in URL paths, compressed IPv6.
	var gaps := EOSSdkLog.sanitize("AccessToken: T0KEN1 PASSWORD = pw77 url wss://media.example.com/ws/aGVsbG8td29ybGQtc2VjcmV0LXRva2Vu/join from ::1 and 2001:db8::7 at 19:27:01")
	for leaked in ["T0KEN1", "pw77", "aGVsbG8td29ybGQtc2VjcmV0LXRva2Vu", "::1", "2001", "db8"]:
		check(not gaps.contains(leaked), "SDK log redaction removes %s (%s)" % [leaked, gaps])
	check(gaps.contains("media.example.com/ws/<redacted>/join") and gaps.contains("19:27:01"), "SDK log keeps hosts and short path segments (%s)" % gaps)
	var saved_prefix := EOSSdkLog.lobby_prefix
	EOSSdkLog.lobby_prefix = LobbyCode.lobby_id_for("")
	var lobby_line := EOSSdkLog.sanitize("Created lobby has an associated RTC Room. LobbyId=[%s] RoomName=[conf+-1]" % LobbyCode.lobby_id_for("ZH6BAB"))
	check(not lobby_line.contains("ZH6BAB") and lobby_line.contains("RoomName=[%s]" % EOSProvider.room_tag("conf+-1")),
		"SDK log masks lobby IDs (they contain the lobby code) and fingerprints room names (%s)" % lobby_line)
	EOSSdkLog.lobby_prefix = saved_prefix
	check(EOSProvider.jwt_issued_at(jwt) == 1700000000.0 and EOSProvider.jwt_issued_at("not a token") < 0.0, "clock check reads the token issue time")
	check(EOSProvider.clock_text(2.0) == "within 5 s of" and EOSProvider.clock_text(-10800.0) == "3.0 h behind" and EOSProvider.clock_text(90.0) == "90 s ahead of",
		"clock offset wording")
	check(EOSProvider.room_tag("room-a") == EOSProvider.room_tag("room-a") and EOSProvider.room_tag("room-a") != EOSProvider.room_tag("room-b")
		and not EOSProvider.room_tag("room-a").contains("room"), "voice room fingerprint is stable and hides the name")


func test_voice_recorder() -> void:
	var mic: MicCapture = Voice.mic
	mic.set_process(false)  # headless: synthetic chunks only
	var saved_consent: Variant = Settings.get_value("voice", "consent", "")
	var saved_mode: Variant = Settings.get_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	var saved_max := Voice.config.recorder_max_seconds
	var station := RecorderStation.new()
	add_child(station)
	var recorder := station.recorder
	Settings.set_value("voice", "consent", "granted")
	Settings.set_value("voice", "mode", Voice.Mode.OFF)
	check(recorder.start() != "" and not recorder.recording and not mic.is_requested(&"recorder"), "recorder: refused while the microphone is off")
	Settings.set_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	Voice.config.recorder_max_seconds = 0.5
	check(station.start_recording() == "" and recorder.recording, "recorder: explicit start")
	check(Voice._suppress.has(&"recording") and mic.is_requested(&"recorder"), "recorder: transmission blocked and microphone requested while recording")
	var raw := PackedVector2Array()
	raw.resize(mic.chunk_frames)
	for i in raw.size():
		var v := 0.2 * sin(TAU * 300.0 * i / float(mic.sample_rate))
		raw[i] = Vector2(v, v)
	for i in 30:
		mic._process_chunk(raw)
	check(recorder.recording and absf(recorder.seconds() - 0.3) < 0.02, "recorder: records chunks (%.2f s)" % recorder.seconds())
	for i in 40:
		mic._process_chunk(raw)
	check(not recorder.recording and recorder.seconds() < 0.52, "recorder: stops at the maximum duration (%.2f s)" % recorder.seconds())
	check(not Voice._suppress.has(&"recording") and not mic.is_requested(&"recorder"), "recorder: suppression and microphone released")
	var wav := recorder.make_stream(true)
	check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end == wav.data.size() / 2 and wav.mix_rate == mic.sample_rate, "recorder: looping 16-bit stream")
	var sources := Acoustics.source_count()
	station.play(true)
	check(station.is_playing() and station.looping and sources >= 1, "recorder: local looped playback through a registered acoustics source (%d)" % sources)
	station.max_loop_seconds = 0.05
	station._process(0.1)
	check(not station.is_playing(), "recorder: looped playback stops after max_loop_seconds")
	station.clear()
	check(not recorder.has_recording() and recorder.seconds() == 0.0 and station.player.stream == null, "recorder: clear frees the recording")
	Voice.config.recorder_max_seconds = saved_max
	Settings.set_value("voice", "consent", saved_consent)
	Settings.set_value("voice", "mode", saved_mode)
	station.queue_free()
	await get_tree().process_frame
	mic.set_process(true)


## Vote kick rules (Task 30): required Yes per player count, ties pass, frozen requirement,
## target cannot vote Yes, duplicate/ineligible votes refused, early failure, deadline.
func test_vote_kick_rules() -> void:
	var expected := {3: 2, 4: 2, 5: 3, 6: 3, 7: 4, 8: 4}
	var ok := true
	for n: int in expected:
		ok = ok and VoteKick.required_yes(n, 0.5) == expected[n]
	check(ok, "vote: required Yes = ceil(n × 0.5) for 3..8 players")
	var roster := {}
	for id in ["h", "a", "b", "t"]:
		roster[id] = {name = id.to_upper()}
	var vote := VoteKick.create(1, "a", "t", roster, 0.5, 30.0, 1000)
	check(vote.required == 2 and vote.yes_count() == 1 and vote.evaluate(1000) == VoteKick.Result.PENDING, "vote: initiator's Yes counts, 1 of 2")
	check(vote.cast("t", true) != "" and vote.cast("a", false) != "" and vote.cast("x", true) != "", "vote: target Yes, duplicate and outsider refused")
	check(vote.cast("t", false) == "" and vote.cast("h", false) == "" and vote.evaluate(1000) == VoteKick.Result.PENDING, "vote: 1 Yes, 2 No, one open -> pending")
	check(vote.cast("b", true) == "" and vote.evaluate(1000) == VoteKick.Result.PASSED, "vote: 2 Yes 2 No of 4 -> tie passes")
	var early := VoteKick.create(2, "a", "t", roster, 0.5, 30.0, 0)
	early.cast("h", false)
	early.cast("b", false)
	check(early.evaluate(0) == VoteKick.Result.FAILED, "vote: fails early when the requirement is out of reach")
	var timed := VoteKick.create(3, "a", "t", roster, 0.5, 30.0, 0)
	check(timed.evaluate(29999) == VoteKick.Result.PENDING and timed.evaluate(30000) == VoteKick.Result.FAILED, "vote: fails at the deadline")
	var frozen := VoteKick.create(4, "a", "t", roster, 0.5, 30.0, 0)
	frozen.forget("h")
	frozen.forget("b")
	check(frozen.required == 2 and frozen.evaluate(0) == VoteKick.Result.FAILED, "vote: leaving players never lower the requirement")
	var three := VoteKick.create(5, "a", "t", {h = {name = "H"}, a = {name = "A"}, t = {name = "T"}}, 0.5, 30.0, 0)
	three.cast("h", true)
	check(three.required == 2 and three.evaluate(0) == VoteKick.Result.PASSED, "vote: 3 players, 2 Yes pass")
	var packet := three.to_packet(0)
	check((packet.eligible as Array).size() == 3 and var_to_bytes(packet).size() < 1000, "vote: state packet fits one EOS packet (%d bytes)" % var_to_bytes(packet).size())


## Roster wire flag for the host global mute (Task 27).
func test_roster_muted_flag() -> void:
	var entry := {user_id = "u1", peer_id = 5, name = "Pat", ready = true, host = false, loaded = false, muted = true, order = 2, spawn = 1}
	var encoded: Array[Dictionary] = [entry]
	var decoded := Session.decode_roster_entry(Session.encode_roster(encoded)[0])
	check(decoded.muted and decoded.ready and not decoded.host and decoded.order == 2, "roster: muted flag survives the wire format")
	entry.muted = false
	decoded = Session.decode_roster_entry(Session.encode_roster(encoded)[0])
	check(not decoded.muted, "roster: unmuted flag")



## Task 38: communication packets fit one EOS P2P packet (EOSG does not fragment); the development
## voice transport packs int16 samples and stays under the ENet MTU.
func test_comm_packet_sizes() -> void:
	var max_len := Product.chat_max_length()
	var wide := String.chr(0x1F600).repeat(max_len * 2)  # 4-byte UTF-8 characters: the widest text
	var entry := {kind = "player", user_id = "0123456789abcdef0123456789abcdef",
		name = TextRules.sanitize_player_name(wide), text = TextRules.sanitize_chat(wide, max_len), channel = "direct"}
	var size := var_to_bytes(entry).size()
	check(size + RPC_HEADROOM <= EOS_PACKET_LIMIT, "chat: widest broadcast %d bytes" % size)
	check(var_to_bytes(wide.left(max_len)).size() + var_to_bytes("party").size() + RPC_HEADROOM <= EOS_PACKET_LIMIT, "chat: widest request (text, channel)")
	var frames := PackedInt32Array()
	frames.resize(480)
	for i in frames.size():
		frames[i] = (i * 997) % 65536 - 32768
	var data := PeerVoiceTransport.pack_frames(frames)
	check(data.size() == 960 and PeerVoiceTransport.unpack_frames(data) == frames, "dev voice: int16 packing round trip")
	check(var_to_bytes(data).size() + 40 + RPC_HEADROOM < 1392, "dev voice: 10 ms at 48 kHz under the ENet MTU")
	check(var_to_bytes({holder = "0123456789abcdef0123456789abcdef"}).size() < 128, "voice device state")
	print("  widest chat broadcast %d bytes, dev voice frame %d bytes (+ RPC header)" % [size, var_to_bytes(data).size()])


## Lifecycle (Task 35): a confirmation dialog owned by a panel vanishes unanswered with it.
func test_dialog_follows_owner() -> void:
	var layer := Control.new()
	var owner_panel := Control.new()
	add_child(layer)
	add_child(owner_panel)
	var answered := [false]
	var ask := func() -> void:
		await ModalDialog.ask(layer, "Title", "Message", ["Yes", "Cancel"], "Cancel", owner_panel)
		answered[0] = true
	ask.call()
	check(layer.get_child_count() == 1, "dialog: shown")
	owner_panel.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check(layer.get_child_count() == 0 and not answered[0], "dialog: removed unanswered with its owner")
	layer.queue_free()


# --- Round 5: voice certificates -----------------------------------------------------------------

## Public CA certificates (no secrets): "Amazon Root CA 1" as Epic's voice servers send it
## (cross-signed by Starfield Services Root CA G2), and "Starfield Services Root CA G2" itself.
const AMAZON_ROOT_CA_1_CROSS := (
	"MIIEkjCCA3qgAwIBAgITBn+USionzfP6wq4rAfkI7rnExjANBgkqhkiG9w0BAQsFADCBmDELMAkGA1UEBhMCVVMxEDAOBgNV" +
	"BAgTB0FyaXpvbmExEzARBgNVBAcTClNjb3R0c2RhbGUxJTAjBgNVBAoTHFN0YXJmaWVsZCBUZWNobm9sb2dpZXMsIEluYy4x" +
	"OzA5BgNVBAMTMlN0YXJmaWVsZCBTZXJ2aWNlcyBSb290IENlcnRpZmljYXRlIEF1dGhvcml0eSAtIEcyMB4XDTE1MDUyNTEy" +
	"MDAwMFoXDTM3MTIzMTAxMDAwMFowOTELMAkGA1UEBhMCVVMxDzANBgNVBAoTBkFtYXpvbjEZMBcGA1UEAxMQQW1hem9uIFJv" +
	"b3QgQ0EgMTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBALJ4gHHKeNXjca9HgFB0fW7Y14h29Jlo91ghYPl0hAEv" +
	"rAIthtOgQ3pOsqTQNroBvo3bSMgHFzZM9O6II8c+6zf1tRn4SWiw3te5djgdYZ6k/oI2peVKVuRF4fn9tBb6dNqcmzU5L/qw" +
	"IFAGbHrQgLKm+a/sRxmPUDgH3KKHOVj4utWp+UhnMJbulHheb4mjUcAwhmahRWa6VOujw5H5SNz/0egwLX0tdHA114gk957E" +
	"WW67c4cX8jJGKLhD+rcdqsq08p8kDi1L93FcXmn/6pUCyziKrlA4b9v7LWIbxcceVOF34GfID5yHI9Y/QCB/IIDEgEw+OyQm" +
	"jgSubJrIqg0CAwEAAaOCATEwggEtMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQDAgGGMB0GA1UdDgQWBBSEGMyFNOy8" +
	"DJSULghZnMeyEE4KCDAfBgNVHSMEGDAWgBScXwDfqgHXMCs4iKK4bUqc8hGRgzB4BggrBgEFBQcBAQRsMGowLgYIKwYBBQUH" +
	"MAGGImh0dHA6Ly9vY3NwLnJvb3RnMi5hbWF6b250cnVzdC5jb20wOAYIKwYBBQUHMAKGLGh0dHA6Ly9jcnQucm9vdGcyLmFt" +
	"YXpvbnRydXN0LmNvbS9yb290ZzIuY2VyMD0GA1UdHwQ2MDQwMqAwoC6GLGh0dHA6Ly9jcmwucm9vdGcyLmFtYXpvbnRydXN0" +
	"LmNvbS9yb290ZzIuY3JsMBEGA1UdIAQKMAgwBgYEVR0gADANBgkqhkiG9w0BAQsFAAOCAQEAYjdCXLwQtT6LLOkMm2xF4gcA" +
	"evnFWAu5CIw+7bMlPLVvUOTNNWqnkzSWMiGpSESrnO09tKpzbeR/FoCJbM8oAxiDR3mjEH4wW6w7sGDgd9QIpuEdfF7Au/ma" +
	"eyKdpwAJfqxGF4PcnCZXmTA5YpaP7dreqsXMGz7KQ2hsVxa81Q4gLv7/wmpdLqBKbRRYh5TmOTFffHPLkIhqhBGWJ6bt2YFG" +
	"pn6jcgAKUj6DiAdjd4lpFw85hdKrCEVN0FE6/V1dN2RMfjCyVSRCnTawXZwXgWHxyvkQAiSr6w10kY17RSlQOYiypok1JR4U" +
	"akcjMS9cmvqtmg5iUaQqqcT5NJ0hGA==")
const STARFIELD_SERVICES_G2 := (
	"MIID7zCCAtegAwIBAgIBADANBgkqhkiG9w0BAQsFADCBmDELMAkGA1UEBhMCVVMxEDAOBgNVBAgTB0FyaXpvbmExEzARBgNV" +
	"BAcTClNjb3R0c2RhbGUxJTAjBgNVBAoTHFN0YXJmaWVsZCBUZWNobm9sb2dpZXMsIEluYy4xOzA5BgNVBAMTMlN0YXJmaWVs" +
	"ZCBTZXJ2aWNlcyBSb290IENlcnRpZmljYXRlIEF1dGhvcml0eSAtIEcyMB4XDTA5MDkwMTAwMDAwMFoXDTM3MTIzMTIzNTk1" +
	"OVowgZgxCzAJBgNVBAYTAlVTMRAwDgYDVQQIEwdBcml6b25hMRMwEQYDVQQHEwpTY290dHNkYWxlMSUwIwYDVQQKExxTdGFy" +
	"ZmllbGQgVGVjaG5vbG9naWVzLCBJbmMuMTswOQYDVQQDEzJTdGFyZmllbGQgU2VydmljZXMgUm9vdCBDZXJ0aWZpY2F0ZSBB" +
	"dXRob3JpdHkgLSBHMjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBANUMOsQq+U7i9b4Zl1+OiFOxHz/Lz58gE20p" +
	"OsgPfTz3a3Y4Y9k2YKibXlwAgLIvWX/2h/klQ4bnaRtSmpDhcePYLQ1Ob/bISdm28xpWriu2dBTrz/sm4xq6HZYuajtYlIlH" +
	"Vv8loJNwU4PahHQUw2eeBGg6345AWh1KTs9DkTvnVtYAcMtS7nt9rjrnvDH5RfbCYM8TWQIrgMw0R9+53pBlbQLPLJGmpufe" +
	"hRhJfGZOozptqbXuNC66DQO4M99H67FrjSXZm86B0UVGMpZwh94CDklDhbZsc7tk6mFBrMnUVN+HL8cisibMn1lUaJ/8viov" +
	"xFUcdUBgF4UCVTmLfwUCAwEAAaNCMEAwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMCAQYwHQYDVR0OBBYEFJxfAN+q" +
	"AdcwKziIorhtSpzyEZGDMA0GCSqGSIb3DQEBCwUAA4IBAQBLNqaEd2ndOxmfZyMIbw5hyf2E3F/YNoHN2BtBLZ9g3ccaaNnR" +
	"bobhiCPPE95Dz+I0swSdHynVv/heyNXBve6SbzJ08pGCL72CQnqtKrcgfU28elUSwhXqvfdqlS5sdJ/PHLTyxQGjhdByPq1z" +
	"qwubdQxtRbeOlKyWN7Wg0I8VRw7j6IPdj/3vQQF3zCepYoUz8jcI73HPdwbeyBkdiEDPfUYd/x7H4c7/I9vG+o1VTqkC50cR" +
	"Rj70/b17KSa7qWFiNyi2LSr2EIZkyXCn0q23KXB56jzaYyWf/Wi3MOxw+3WKt21gZ7IeyLnp2KhvAotnDU0mV3HaIPzBSlCN" +
	"sSi6")


static func _pem(b64: String) -> String:
	return "-----BEGIN CERTIFICATE-----
%s
-----END CERTIFICATE-----
" % b64


func test_voice_certificates() -> void:
	var amazon := EOSCertificates.pem_blocks(_pem(AMAZON_ROOT_CA_1_CROSS))
	var starfield := EOSCertificates.pem_blocks(_pem(STARFIELD_SERVICES_G2))
	check(amazon.size() == 1 and starfield.size() == 1, "PEM blocks decode")
	check(EOSCertificates.spki_sha256(amazon[0]) == EOSCertificates.VOICE_ROOTS["Amazon Root CA 1"],
		"subject public key hash of Amazon Root CA 1 matches Amazon's published value")
	check(EOSCertificates.spki_sha256(starfield[0]) == EOSCertificates.VOICE_ROOTS["Starfield Services Root CA G2"],
		"subject public key hash of Starfield Services Root CA G2 matches Amazon's published value")
	check(EOSCertificates.spki_sha256(PackedByteArray([0x30, 0x82, 0x10])) == "" and EOSCertificates.spki_sha256(PackedByteArray()) == "",
		"truncated DER is rejected")
	var both := EOSCertificates.read_store(_pem(AMAZON_ROOT_CA_1_CROSS) + _pem(STARFIELD_SERVICES_G2))
	check(both.count == 2 and both.found.values() == [true, true] and EOSCertificates.store_ok(both), "store with both voice roots")
	var none := EOSCertificates.read_store(_pem(AMAZON_ROOT_CA_1_CROSS).replace("MII", "MIX"))
	check(not EOSCertificates.store_ok(none), "store without voice roots is not ok (%s)" % EOSCertificates.store_text(none))
	var one := EOSCertificates.read_store(_pem(STARFIELD_SERVICES_G2))
	check(EOSCertificates.store_ok(one) and EOSCertificates.store_text(one).contains("Amazon Root CA 1 missing")
		and EOSCertificates.store_text(one).contains("Starfield Services Root CA G2 present"), "store text names each root (%s)" % EOSCertificates.store_text(one))
	check(EOSCertificates.store_text({}) == "Windows root store not readable", "unreadable store")
	# Round 6: the repair result is worded for the player; the technical text moves to `detail`.
	var ok := EOSVoiceTransport.repair_result({ok = true, message = "Windows now has a root certificate (x).", detail = "exit 0, HTTP 200"})
	check(ok.ok and ok.restart and ok.message == EOSVoiceTransport.READY_TEXT, "successful repair: ready text, restart")
	var bad := EOSVoiceTransport.repair_result({ok = false, message = "Windows did not add the missing root certificate (exit 6).", detail = "exit 6"})
	check(not bad.ok and not bad.restart and bad.message == EOSVoiceTransport.FAILED_TEXT and bad.detail.contains("(exit 6)"),
		"failed repair: short text, technical detail kept")
	for text: String in [EOSVoiceTransport.CERTIFICATE_MESSAGE, EOSVoiceTransport.SETUP_TEXT, EOSVoiceTransport.READY_TEXT, EOSVoiceTransport.FAILED_TEXT]:
		var lower := text.to_lower()
		check(not (lower.contains("ssl") or lower.contains("tls") or lower.contains("eos") or lower.contains("rtc") or lower.contains("root")
			or lower.contains("epic") or lower.contains("game-specific")), "player-facing text is non-technical: %s" % text.left(40))


func test_probe_loss() -> void:
	# Host: round trip; a ping counts once it is ANSWER_TIMEOUT_MSEC old.
	var h := ProbeLoss.new()
	for i in 10:
		h.sent(2, i * 1000)
		if i != 3:
			h.answered(2, i * 1000)
	h.answered(2, 99999)  # never sent: ignored
	check(is_equal_approx(h.peer_loss(2, 12000), 0.1), "host: 1 of 10 probes lost")
	check(is_equal_approx(h.peer_loss(2, 10000), 0.125), "host: probes still within the answer time are not counted")
	check(h.peer_loss(2, 6000) == -1.0 and h.peer_loss(5, 12000) == -1.0, "host: fewer than 5 probes due or unknown peer = not measured")
	for i in range(10, 60):
		h.sent(2, i * 1000)
	check(is_equal_approx(h.peer_loss(2, 63000), 1.0) and (h._sent[2] as Array).size() <= 34, "host: window of 30 probes, bounded memory")
	h.forget(2)
	check(h.peer_loss(2, 63000) == -1.0, "host: forgotten peer")
	# Client: one way, from gaps in the host's send times.
	var c := ProbeLoss.new()
	for i in 10:
		if i != 4 and i != 7:
			c.received(i * 1000 + 500000)
	c.received(503000)  # a duplicate of t=3000 is ignored
	check(is_equal_approx(c.host_loss(), 0.2), "client: 2 of 10 pings missing")
	var hitch := ProbeLoss.new()
	for t in [0, 1000, 2000, 4500, 4516, 5000, 6000]:  # host frame hitch: late pings sent in a burst
		hitch.received(t)
	check(hitch.host_loss() == 0.0, "client: a host hitch is not loss")
	var late := ProbeLoss.new()
	for t in [0, 1000, 2000, 3000, 4000]:
		late.received(t)
	for t in [7000, 6000, 5000]:  # read out of order after this PC's own hitch
		late.received(t)
	check(late.host_loss() == 0.0, "client: pings read late or out of order after a local hitch are not loss")
	var few := ProbeLoss.new()
	few.received(0)
	few.received(1000)
	check(few.host_loss() == -1.0 and ProbeLoss.new().host_loss() == -1.0, "client: not measured before 5 probes")


func test_voice_failure_classification() -> void:
	var W := EOS.Logging.LogLevel.Warning
	var E := EOS.Logging.LogLevel.Error
	var I := EOS.Logging.LogLevel.Info
	# Lines from the laptop's round 4 self-test log (godot laptop.log, 2026-12-03).
	var ssl := ["LogWebSockets", W, "Lws(Error): SSL error: unable to get local issuer certificate (preverify_ok=0;err=20;depth=2)"]
	var media := ["LogEOSRTC", E, "[MediaService] Connection error. Error: WebSocketConnectionError, Description: WebSocket control channel error. Error=\"client connect failed\""]
	var ended := ["LogEOSRTC", I, "RTCRoom Conference End. ResultCode=[EOS_NoConnection] Details=[Failed to initialize a websocket connection]"]
	var tick := ["LogEOSRTC", W, "TickTracker Ticks have been delayed. TimePeriod=[10.013999s] TickIntervalThreshold=[40ms]"]
	var join := ["LogEOSRTC", I, "RTCRoom JoinRoom. Tag=[LobbyApi] MsUrl=[wss://signaling-service-prod.use1.live.rtcp.on.epicgames.com/ws?<redacted> Features=[Audio]"]
	check(EOSSdkLog.classify(ssl[0], ssl[1], ssl[2]) == "certificate", "SSL certificate error is a certificate failure")
	check(EOSSdkLog.classify(media[0], media[1], media[2]) == "connection", "websocket error is a connection failure")
	check(EOSSdkLog.classify(ended[0], ended[1], ended[2]) == "connection", "conference end without connection is a connection failure")
	check(EOSSdkLog.classify(tick[0], tick[1], tick[2]) == "", "SDK timing warnings are not voice problems")
	check(EOSSdkLog.classify("LogEOSAuth", E, "SSL error: certificate") == "", "other categories are not voice problems")
	check(EOSSdkLog.classify(join[0], join[1], join[2]) == "", "room join info is not a problem")
	check(EOSSdkLog.voice_server_host(join[2]) == "signaling-service-prod.use1.live.rtcp.on.epicgames.com", "voice server host from the join line")
	var log := EOSSdkLog.new()
	var kinds: Array = []
	log.voice_failure_detected.connect(func(kind: String, _d: String) -> void: kinds.append(kind))
	for line: Array in [join, ssl, media, ended, tick]:
		log._track_voice(line[0], line[1], line[2])
	check(kinds == ["certificate"] and log.voice_failure == "certificate" and log.voice_problem.begins_with("LogWebSockets: Lws(Error): SSL error"),
		"the certificate error stays the voice problem after later errors and warnings (%s; %s)" % [kinds, log.voice_problem])
	check(log.voice_host == "signaling-service-prod.use1.live.rtcp.on.epicgames.com", "voice host kept")
	log.reset_voice()
	check(log.voice_problem == "" and log.voice_failure == "", "reset for the next lobby")
	kinds.clear()
	for line: Array in [media, tick, ssl]:
		log._track_voice(line[0], line[1], line[2])
	check(kinds == ["connection", "certificate"] and log.voice_failure == "certificate", "a certificate error found later upgrades the failure (%s)" % [kinds])
	log.reset_voice()
	log._track_voice(tick[0], tick[1], tick[2])
	check(log.voice_problem == "", "a timing warning alone is no voice problem")
	log.free()


# --- Batch 04: recovery (docs/features/recovery.md) ---------------------------------------------

## Task 05: phases, allowed transitions, deadlines and tokens.
func test_recovery_state_machine() -> void:
	var rs := RecoveryState.new()
	check(rs.phase == RecoveryState.Phase.NONE and not rs.is_active() and not rs.freezes_gameplay(), "starts idle")
	check(not rs.enter(RecoveryState.Phase.RECONNECTING), "NONE cannot jump to RECONNECTING")
	var token := rs.token()
	check(rs.enter(RecoveryState.Phase.INTERRUPTED, 0.05, "test"), "NONE -> INTERRUPTED")
	check(rs.token() != token and rs.is_active() and rs.freezes_gameplay(), "active, frozen, new token")
	check(rs.message() == "Reconnecting...", "player message")
	check(not rs.enter(RecoveryState.Phase.LATE_JOIN), "one operation at a time")
	check(rs.enter(RecoveryState.Phase.RECONNECTING) and rs.enter(RecoveryState.Phase.SYNCING), "reconnect then sync")
	check(rs.message() == "Synchronizing game state...", "sync message")
	rs.complete("done")
	check(rs.phase == RecoveryState.Phase.NONE and not rs.freezes_gameplay(), "complete returns to NONE")
	check(rs.enter(RecoveryState.Phase.HOST_TRANSFER, 0.05) and rs.message() == "Transferring host...", "transfer message")
	check(not rs.expired() and rs.remaining_sec() > 0.0, "deadline pending")
	var until := Time.get_ticks_msec() + 80
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame  # real time: a long first frame would fool a SceneTreeTimer
	check(rs.expired(), "deadline expires")
	check(rs.enter(RecoveryState.Phase.HOST_MIGRATION) and rs.enter(RecoveryState.Phase.RESTORING), "transfer -> migration -> restoring")
	check(rs.message() == "Recovering session...", "restoring message")
	check(rs.enter(RecoveryState.Phase.FAILED) and rs.message() == "Unable to recover session.", "failure message")
	check(not rs.enter(RecoveryState.Phase.NONE) and rs.enter(RecoveryState.Phase.TERMINATED), "FAILED only terminates")
	check(not rs.can_enter(RecoveryState.Phase.INTERRUPTED), "TERMINATED is final")
	rs.reset()
	check(rs.phase == RecoveryState.Phase.NONE and rs.history.size() <= 8, "reset; bounded history")
	for p: int in RecoveryState.Phase.values():
		check(RecoveryState.TRANSITIONS.has(p) or p == RecoveryState.Phase.COMPLETE, "transition row for %s" % RecoveryState.name_of(p))


## Task 08: registration, dependency order, versions, validation, restore skipping, hooks.
func test_state_registry() -> void:
	var reg := StateRegistry.new()
	var restored: Array = []
	var hooks: Array = []
	reg.register("world", 1, func(_c: Dictionary) -> Variant: return {n = 1},
		func(d: Variant, _c: Dictionary) -> void: restored.append("world"), {depends_on = ["base"]})
	reg.register("base", 2, func(_c: Dictionary) -> Variant: return [1, 2],
		func(_d: Variant, _c: Dictionary) -> void: restored.append("base"),
		{scope = StateRegistry.Scope.SESSION, on_authority = func(h: bool) -> void: hooks.append(h)})
	reg.register("empty", 1, func(_c: Dictionary) -> Variant: return null, func(_d: Variant, _c: Dictionary) -> void: pass)
	reg.register("checked", 1, func(_c: Dictionary) -> Variant: return {ok = true},
		func(_d: Variant, _c: Dictionary) -> void: restored.append("checked"),
		{validate = func(d: Variant) -> String: return "" if d is Dictionary and d.get("ok", false) else "bad"})
	check(not reg.register("", 1, func(_c: Dictionary) -> Variant: return 1, func(_d: Variant, _c: Dictionary) -> void: pass), "empty key refused")
	check(reg.order() == ["base", "checked", "empty", "world"], "dependencies first, then alphabetical: %s" % str(reg.order()))
	var sections := reg.capture({})
	check(not sections.has("empty") and sections.base.v == 2 and sections.world.d.n == 1, "capture omits null, keeps versions")
	check(reg.capture({}, [StateRegistry.Scope.SESSION]).keys() == ["base"], "capture by scope")
	check(reg.problem(sections) == "", "own capture is valid")
	check(reg.problem({base = {v = 1, d = []}}).contains("version"), "version mismatch rejected")
	check(reg.problem({checked = {v = 1, d = {ok = false}}}).contains("bad"), "validator runs")
	check(reg.problem({future = {v = 9, d = 1}}) == "", "unknown sections allowed")
	check(reg.problem({base = 5}) != "", "malformed section rejected")
	var result := reg.restore(sections, {})
	check(result.ok and restored == ["base", "checked", "world"], "restore in order: %s" % str(restored))
	restored.clear()
	var broken := sections.duplicate(true)
	broken.base.v = 1
	result = reg.restore(broken, {})
	check(not result.ok and "base" in result.skipped and "world" in result.skipped and restored == ["checked"],
		"a failed dependency skips its dependents")
	restored.clear()
	result = reg.restore(sections, {}, [StateRegistry.Scope.WORLD])
	check(result.ok and restored == ["checked", "world"], "a world pass after a separate session pass is not blocked: %s" % str(restored))
	reg.authority_changed(true)
	check(hooks == [true], "authority hook called")
	var str_bytes := var_to_bytes(sections)
	check(bytes_to_var(str_bytes) == sections, "sections survive var_to_bytes")


## Tasks 09-10: envelope validation, chunking, reassembly, integrity, stale and incomplete
## transfers, size limits; every chunk fits one EOS packet.
func test_snapshot_transfer() -> void:
	var sections := {session = {v = 1, d = {roster = [], excluded = [], reserve = {}}}, blob = {v = 1, d = PackedByteArray()}}
	var big := PackedByteArray()
	big.resize(5000)
	for i in big.size():
		big[i] = (i * 37) & 0xFF
	sections.blob.d = big
	var env := SnapshotTransfer.make_envelope(sections, {epoch = 2, seq = 5, match_id = 9, reason = "late_join", map = "res://m.tscn"})
	check(SnapshotTransfer.envelope_problem(env, {epoch = 2, min_seq = 4, map = "res://m.tscn"}) == "", "valid envelope")
	check(SnapshotTransfer.envelope_problem(env, {epoch = 3}).contains("epoch"), "other epoch rejected")
	check(SnapshotTransfer.envelope_problem(env, {min_seq = 5}).contains("stale"), "old sequence rejected")
	var other := env.duplicate()
	other.protocol = Product.protocol_version() + 1
	check(SnapshotTransfer.envelope_problem(other).contains("protocol"), "other protocol rejected")
	other = env.duplicate()
	other.game = "Other"
	check(SnapshotTransfer.envelope_problem(other) != "", "other game rejected")
	check(SnapshotTransfer.envelope_problem("x") != "", "non-dictionary rejected")
	var bytes := SnapshotTransfer.encode(env)
	var chunks := SnapshotTransfer.split(bytes, 7)
	check(chunks.size() == ceili(bytes.size() / float(SnapshotTransfer.CHUNK_PAYLOAD)), "chunk count")
	for chunk in chunks:
		check(chunk.size() + RPC_HEADROOM <= EOS_PACKET_LIMIT, "chunk fits an EOS packet (%d B)" % chunk.size())
	var rx := SnapshotTransfer.Receiver.new()
	var status := SnapshotTransfer.Status.PROGRESS
	for i in range(chunks.size() - 1, -1, -1):
		status = rx.push(chunks[i], 0)
		if i > 0:
			check(status == SnapshotTransfer.Status.PROGRESS, "progress until complete")
	check(status == SnapshotTransfer.Status.COMPLETE, "reassembled out of order")
	var decoded := SnapshotTransfer.decode(rx.result())
	check(decoded.seq == 5 and (decoded.sections.blob.d as PackedByteArray) == big, "content intact")
	check(rx.push(SnapshotTransfer.split(bytes, 6)[0], 0) == SnapshotTransfer.Status.STALE, "older transfer is stale")
	var corrupt := SnapshotTransfer.split(bytes, 8)
	corrupt[1][SnapshotTransfer.HEADER_SIZE + 3] ^= 0xFF
	var rx2 := SnapshotTransfer.Receiver.new()
	for chunk in corrupt:
		status = rx2.push(chunk, 0)
	check(status == SnapshotTransfer.Status.REJECTED and rx2.last_error.contains("integrity"), "corruption detected")
	var rx3 := SnapshotTransfer.Receiver.new()
	rx3.push(chunks[0], 1000)
	check(rx3.in_progress() and not rx3.timed_out(5000, 15000) and rx3.timed_out(17000, 15000), "incomplete transfer times out")
	var mismatched := SnapshotTransfer.split(SnapshotTransfer.encode(SnapshotTransfer.make_envelope({}, {seq = 1})), 7)
	check(rx3.push(mismatched[0], 1000) == SnapshotTransfer.Status.REJECTED, "chunk of another size under the same id rejected")
	check(rx3.push(PackedByteArray([1, 2, 3]), 0) == SnapshotTransfer.Status.REJECTED, "malformed chunk rejected")
	var huge := PackedByteArray()
	huge.resize(SnapshotTransfer.MAX_TOTAL + 1)
	check(SnapshotTransfer.split(huge, 1).is_empty(), "oversized snapshot refused")
	check(SnapshotTransfer.decode(PackedByteArray([0, 0])).is_empty(), "garbage decodes to {}")


## Tasks 22-23: eligibility and deterministic successor choice.
func test_host_selector() -> void:
	var roster := {
		a = {user_id = "a", order = 0, loaded = true},
		b = {user_id = "b", order = 2, loaded = true},
		c = {user_id = "c", order = 1, loaded = false},
		d = {user_id = "d", order = 3, loaded = true, away = true},
		e = {user_id = "e", order = 2, loaded = true},
	}
	var cands := HostSelector.candidates(roster, ["a"], true)
	var ids: Array = cands.map(func(x: Dictionary) -> String: return x.user_id)
	ids.sort()
	check(ids == ["b", "e"], "excludes departing, unloaded and reserved players: %s" % str(ids))
	check(HostSelector.select(cands) == "b", "same join order: lower user ID wins")
	check(HostSelector.rank(HostSelector.candidates(roster, ["a"])) == ["c", "b", "e"], "join order fallback in the lobby")
	var full := {b = {e = 40.0}, e = {b = 40.0}}
	check(HostSelector.average_latencies(["b", "e"], full) == {b = 40.0, e = 40.0}, "averages")
	var lat := {b = {c = 80.0, e = 60.0}, c = {b = 80.0, e = 20.0}, e = {b = 60.0, c = 20.0}}
	var lobby_cands := HostSelector.candidates(roster, ["a"])
	check(HostSelector.select(lobby_cands, lat) == "e", "lowest average latency wins when every pair is measured")
	lat.c.erase("e")
	check(HostSelector.select(lobby_cands, lat) == "c", "a missing measurement falls back to join order (never mixed)")
	check(HostSelector.explain(lobby_cands, lat).contains("join order"), "explains the fallback")
	check(HostSelector.select(HostSelector.candidates({}, [])) == "", "no candidate")
	var shuffled := {}
	for key in ["e", "d", "c", "b", "a"]:
		shuffled[key] = roster[key]
	check(HostSelector.select(HostSelector.candidates(shuffled, ["a"], true)) == "b", "independent of dictionary order")


## Tasks 06-07, 17, 21: host admission rules (late join, capacity with reservations, identity,
## exclusion, rejoin, retryable refusals).
func test_admission_rules() -> void:
	var hello := {game = Product.app_id(), protocol = Product.protocol_version(), app_version = Product.version(), balance = Balance.fingerprint(), user_id = "u2"}
	var roster := {host = {user_id = "host", away = false}}
	var ctx := {excluded = {}, pending = [], roster = roster, state = "lobby", late_join = false, capacity = 3, peer_id = 5, restoring = false}
	var admit := func(h: Dictionary, c: Dictionary, transport := "") -> Dictionary: return Session.admission(h, transport, c)
	check(admit.call(hello, ctx).reason == "", "lobby join admitted")
	var h2 := hello.duplicate()
	h2.game = "Other"
	check(admit.call(h2, ctx).reason.contains("different game"), "other game refused")
	h2 = hello.duplicate()
	h2.protocol = -5
	check(admit.call(h2, ctx).reason.contains("Incompatible"), "other protocol refused")
	check(admit.call(hello, ctx, "someone-else").reason.contains("identity"), "transport identity must match the claim")
	var c2 := ctx.duplicate()
	c2.excluded = {u2 = true}
	check(admit.call(hello, c2).reason.contains("removed"), "excluded player refused (also in a lobby)")
	c2 = ctx.duplicate()
	c2.state = "active"
	check(admit.call(hello, c2).reason.contains("does not allow late joining"), "late join disabled")
	c2.late_join = true
	check(admit.call(hello, c2).reason == "", "late join enabled")
	c2.restoring = true
	var r: Dictionary = admit.call(hello, c2)
	check(r.reason != "" and r.retry, "new players wait while the host changes")
	c2 = ctx.duplicate()
	c2.state = "loading"
	r = admit.call(hello, c2)
	check(r.reason.contains("starting") and r.retry, "match start: try again")
	c2 = ctx.duplicate()
	c2.pending = ["u2"]
	r = admit.call(hello, c2)
	check(r.reason.contains("already joining") and r.retry, "concurrent join of one identity")
	var full := {host = {user_id = "host"}, u3 = {user_id = "u3", away = true}, u4 = {user_id = "u4"}}
	c2 = ctx.duplicate()
	c2.roster = full
	check(admit.call(hello, c2).reason.contains("reserved"), "reserved places count toward capacity")
	var back := hello.duplicate()
	back.user_id = "u3"
	c2.state = "active"
	r = admit.call(back, c2)
	check(r.reason == "" and r.rejoin, "reserved player returns: no late-join or capacity check")
	back.user_id = "u4"
	check(admit.call(back, c2).reason.contains("already in the session"), "duplicate live identity refused")
	back.rejoin = true
	r = admit.call(back, c2)
	check(r.reason == "" and r.rejoin, "reconnecting player replaces a connection the host still thinks alive")
	c2.excluded = {u3 = true}
	back.user_id = "u3"
	check(admit.call(back, c2).reason.contains("removed"), "excluded player cannot use a reservation")
	c2 = ctx.duplicate()
	c2.peer_id = 1
	check(admit.call(hello, c2).reason.contains("Invalid"), "peer 1 is the host")


## PBZ-008: no new joins into a running match; reserved players still return (NET-02/NET-03).
func test_pbz_no_late_join() -> void:
	check(not Product.late_join_allowed(), "late joining is disabled by product configuration")
	check(not Product.default_late_join(), "the Host Game default cannot enable late joining")
	var hello := {game = Product.app_id(), protocol = Product.protocol_version(), app_version = Product.version(), balance = Balance.fingerprint(), user_id = "new"}
	var roster := {host = {user_id = "host", away = false}, back = {user_id = "back", away = true}}
	for phase: String in ["active", "starting", "loading"]:
		var ctx := {excluded = {}, pending = [], roster = roster, state = phase, late_join = Product.late_join_allowed(),
			capacity = 8, peer_id = 5, restoring = false}
		var r := Session.admission(hello, "", ctx)
		check(r.reason != "" and not r.rejoin, "new player refused while %s" % phase)
		var back := hello.duplicate()
		back.user_id = "back"
		r = Session.admission(back, "", ctx)
		check(r.reason == "" and r.rejoin if phase == "active" else true, "reserved player returns while %s" % phase)


## PBZ-011: the default balance configuration is valid and keeps the owner's fixed rules
## (BALANCE.md "Fixed" rows, GAME.md §17).
func test_balance_fixed_rules() -> void:
	var cfg := BalanceConfig.new()
	check(cfg.validate().is_empty(), "built-in balance valid: %s" % str(cfg.validate()))
	var file := load(Balance.DEFAULT_PATH) as BalanceConfig
	check(file != null and file.validate().is_empty(), "default_balance.tres loads and is valid")
	check(file != null and file.fingerprint() == cfg.fingerprint(), "the resource file adds no hidden overrides")
	check(Balance.active().fingerprint() == Balance.fingerprint() and Balance.fingerprint().length() == 12, "active balance fingerprint")
	check(cfg.min_players == 2 and cfg.maps_per_cycle == 10 and is_equal_approx(cfg.round_seconds, 180.0)
		and is_equal_approx(cfg.overview_seconds, 20.0) and is_equal_approx(cfg.shop_max_seconds, 90.0), "fixed session timing")
	check(is_equal_approx(cfg.respawn_seconds, 3.0) and is_equal_approx(cfg.protection_seconds, 3.0), "fixed respawn and protection")
	check(cfg.hits_to_eliminate == 5 and cfg.headshots_to_eliminate == 3, "five hits or three headshots")
	check(is_equal_approx(cfg.marker_rate_at(0), 1.0) and is_equal_approx(cfg.marker_rate_at(99), 20.0), "marker 1/s to 20/s")
	check(cfg.hopper_capacities == PackedInt32Array([50, 100, 200]) and cfg.hopper_reload_seconds == PackedFloat64Array([1.0, 1.5, 2.0]),
		"hopper capacities and fixed reload durations")
	check(cfg.jump_charges_at(99) == 3 and cfg.dodge_charges_at(99) == 3 and cfg.jump_charges_at(0) == 1, "charges 1 to 3")
	check(cfg.aura_tier_names.size() == 8 and not ("Super Strong Man 2!" in cfg.aura_tier_names)
		and cfg.aura_tier_name(BalanceIds.AuraTier.SUPER_GOD_MAN) == "Super God Man!", "aura tiers without Super Strong Man 2")


## PBZ-011: derived values and prices follow the BALANCE.md formulas and examples.
func test_balance_formulas() -> void:
	var cfg := BalanceConfig.new()
	var prices: Array[int] = []
	var total := 0
	for level in 6:
		var p := cfg.next_price(BalanceIds.Upgrade.MOVE_SPEED, level)
		prices.append(p)
		total += p
	check(prices == [100, 150, 225, 338, 507, 760] and total == 2080, "uncapped price sequence %s (total %d)" % [prices, total])
	check(cfg.next_price(BalanceIds.Upgrade.JUMP_CHARGES, 0) == 180 and cfg.next_price(BalanceIds.Upgrade.JUMP_CHARGES, 1) == 320
		and cfg.next_price(BalanceIds.Upgrade.JUMP_CHARGES, 2) == -1, "sequential charge tiers, maxed after two")
	check(cfg.next_price(BalanceIds.Upgrade.MARKER_TIER, 5) == 1080 and cfg.next_price(BalanceIds.Upgrade.MARKER_TIER, 6) == -1, "marker tier prices")
	check(cfg.next_price(BalanceIds.Upgrade.JUMP_HEIGHT, 3) == ceili(110.0 * pow(1.5, 3.0)), "finite stat uses the level formula")
	var table := [[0, 0, 1.0], [4, 0, 2.0], [0, 4, 0.5], [4, 4, 1.0], [8, 4, 1.5]]
	for row: Array in table:
		check(is_equal_approx(cfg.impact_delta_v(row[0], row[1]), 5.0 * float(row[2])), "impact A%d R%d" % [row[0], row[1]])
	check(absf(cfg.dodge_cooldown_at(4) - 1.044) < 0.001 and is_equal_approx(cfg.dodge_cooldown_at(0), 2.0), "dodge cooldown 2.0 × 0.85^L")
	check(absf(cfg.reload_seconds_at(0, 4) - 0.556) < 0.001 and absf(cfg.reload_seconds_at(1, 4) - 0.833) < 0.001
		and absf(cfg.reload_seconds_at(2, 4) - 1.111) < 0.001, "reload level 4: 0.56/0.83/1.11 s")
	check(is_equal_approx(cfg.move_speed_at(1), 8.64) and is_equal_approx(cfg.jump_speed_at(4), 8.0 * sqrt(1.6)), "speed and jump formulas")
	check(is_equal_approx(cfg.fire_rate(6, false), 5.0) and is_equal_approx(cfg.fire_rate(6, true), 20.0)
		and is_equal_approx(cfg.fire_rate(1, true), 3.0), "effective rate = min(marker, feed)")
	check(cfg.aura_tier_for(4) == BalanceIds.AuraTier.NORMAL and cfg.aura_tier_for(5) == BalanceIds.AuraTier.IMPRESSIVE
		and cfg.aura_tier_for(109) == BalanceIds.AuraTier.SUPER_STRONG_MAN_3 and cfg.aura_tier_for(100000) == BalanceIds.AuraTier.SUPER_GOD_MAN,
		"aura thresholds")
	check(cfg.bounty_for(BalanceIds.AuraTier.SUPER_GOD_MAN) == 50 and cfg.score_for(BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION) == 20,
		"bounty and score lookups")
	check(cfg.fighter_reward(799) == 39 and cfg.fighter_reward(100000) == 40 and cfg.fighter_reward(-5) == 0, "fighter income cap")
	check(cfg.loot_budget(2, 0.5) == 140 and cfg.loot_budget(8, 0.5) == 320 and cfg.loot_budget(8, 0.0) == 240
		and cfg.loot_budget(8, 1.0) == 400, "loot budget 80 + 30n ± 25 %")


## PBZ-011 (MOV-12, EQ-11 foundations): extreme levels stay finite, unrepresentable prices and
## saturated statistics are refused without charge, invalid requests are refused.
func test_balance_extremes_and_refusals() -> void:
	var cfg := BalanceConfig.new()
	var R := BalanceIds.Refusal
	for level: int in [50, 1000, 1 << 40, 9223372036854775807]:
		check(is_finite(cfg.move_speed_at(level)) and is_finite(cfg.impact_delta_v(level, level)) and cfg.resistance_factor(level) > 0.0
			and is_finite(cfg.safe_impact_delta_v(level, 0)) and cfg.safe_impact_delta_v(level, 0) <= cfg.max_impact_delta_v,
			"level %d: finite derived values, resistance never immunity" % level)
		check(cfg.next_price(BalanceIds.Upgrade.MOVE_SPEED, level) == -1, "level %d: price unrepresentable" % level)
		check(cfg.purchase_refusal(BalanceIds.Upgrade.MOVE_SPEED, level, 1 << 62) in [R.UNREPRESENTABLE, R.SATURATED], "level %d refused" % level)
	check(is_finite(cfg.dodge_cooldown_at(1 << 40)) and cfg.dodge_cooldown_at(1 << 40) > 0.0, "finite stats clamp to their maximum level")
	check(BalanceConfig.formula_price(100, 1.5, -1, 1000) == -1 and BalanceConfig.formula_price(100, NAN, 1, 1000000) == -1
		and BalanceConfig.formula_price(100, 0.5, 1, 1000000) == -1, "invalid price inputs")
	check(BalanceConfig.formula_price(100, 1.5, 20, cfg.money_limit) == ceili(100.0 * pow(1.5, 20.0)), "large representable price exact")
	var last_ok := 0
	while cfg.next_price(BalanceIds.Upgrade.KNOCKBACK, last_ok) >= 0:
		last_ok += 1
	check(last_ok > 30 and last_ok < 60, "knockback priced up to level %d (money limit, not a purchase cap)" % last_ok)
	# With the default envelope the money limit is reached first (level ~38 vs ~143); a low envelope
	# exercises the saturation refusal.
	var high := BalanceConfig.new()
	high.max_safe_speed = 12.0
	var sat_level := 0
	while not high.saturated(BalanceIds.Upgrade.MOVE_SPEED, sat_level + 1):
		sat_level += 1
	check(high.move_speed_at(sat_level) <= high.max_safe_speed and high.purchase_refusal(BalanceIds.Upgrade.MOVE_SPEED, sat_level, 1 << 62) == R.SATURATED,
		"speed saturates the safety envelope at level %d and is refused without charge" % sat_level)
	var v := cfg.safe_velocity(Vector3(1000.0, 0.0, 0.0))
	check(is_equal_approx(v.length(), cfg.max_safe_speed) and cfg.safe_velocity(Vector3(NAN, 0.0, 0.0)) == Vector3.ZERO
		and cfg.safe_velocity(Vector3(3.0, 4.0, 0.0)) == Vector3(3.0, 4.0, 0.0), "velocity envelope")
	check(cfg.purchase_refusal(999, 0, 1000) == R.UNKNOWN_UPGRADE and cfg.purchase_refusal(BalanceIds.Upgrade.NONE, 0, 1000) == R.UNKNOWN_UPGRADE,
		"unknown upgrade refused")
	check(cfg.purchase_refusal(BalanceIds.Upgrade.MOVE_SPEED, -1, 1000) == R.INVALID_LEVEL, "negative level refused")
	check(cfg.purchase_refusal(BalanceIds.Upgrade.DODGE_CHARGES, 2, 100000) == R.MAXED, "maxed tier refused")
	check(cfg.purchase_refusal(BalanceIds.Upgrade.MOVE_SPEED, 0, 99) == R.UNAFFORDABLE and cfg.purchase_refusal(BalanceIds.Upgrade.MOVE_SPEED, 0, 100) == R.OK,
		"affordability boundary")
	check(BalanceIds.reason_text(R.UNAFFORDABLE) != "" and BalanceIds.reason_text(R.OK) == "", "refusal texts")


## PBZ-011: validation rejects inconsistent tables, identifiers are unique and stable, and the
## fingerprint follows every value and refuses mismatched builds at the handshake.
func test_upgrade_catalogue() -> void:
	var b := Balance.active()
	var R := BalanceIds.Refusal
	var U := BalanceIds.Upgrade
	var rich := b.money_limit
	# ECO-10: every capped entry buys exactly its configured levels, one at a time and in order, then
	# refuses another; a skipped tier and a stale or repeated request (from an older level) are refused.
	var walked := 0
	var walk_errors := PackedStringArray()
	for s: UpgradeSpec in b.upgrades:
		if s.uncapped():
			continue
		walked += 1
		var total := 0
		for level in s.max_level:
			if b.request_refusal(s.id, level, level, rich) != R.OK:
				walk_errors.append("%s %d not buyable" % [s.key, level])
			if b.request_refusal(s.id, level, level + 1, rich) != R.NOT_NEXT_LEVEL:
				walk_errors.append("%s %d skip accepted" % [s.key, level])
			if level > 0 and b.request_refusal(s.id, level, level - 1, rich) != R.NOT_NEXT_LEVEL:
				walk_errors.append("%s %d stale accepted" % [s.key, level])
			total += b.next_price(s.id, level)
		if b.request_refusal(s.id, s.max_level, s.max_level, rich) != R.MAXED or b.request_refusal(s.id, s.max_level, s.max_level - 1, rich) != R.NOT_NEXT_LEVEL \
				or b.request_refusal(s.id, s.max_level + 3, s.max_level + 3, rich) != R.MAXED:
			walk_errors.append("%s beyond its limit" % s.key)
		var listed := 0
		for price in s.tier_prices:
			listed += price
		if not s.tier_prices.is_empty() and total != listed:
			walk_errors.append("%s path costs %d, tiers %d" % [s.key, total, listed])
	check(walked == 14 and walk_errors.is_empty(), "catalogue: ECO-10, 14 capped entries bought one level at a time up to their limit, skips and stale requests refused (%s)" % ", ".join(walk_errors))
	# The limits are the ones BALANCE.md gives (charges at most three, the top equipment tiers).
	check(b.spec(U.JUMP_CHARGES).max_level == 2 and b.spec(U.DODGE_CHARGES).max_level == 2 and b.jump_charges_at(b.spec(U.JUMP_CHARGES).max_level) == 3
		and b.dodge_charges_at(b.spec(U.DODGE_CHARGES).max_level) == 3 and b.jump_charges_at(99) == 3 and b.dodge_charges_at(99) == 3
		and is_equal_approx(b.marker_rate_at(b.spec(U.MARKER_TIER).max_level), 20.0) and b.hopper_capacity_at(b.spec(U.HOPPER_CAPACITY).max_level) == 200
		and b.gas_capacity_at(b.spec(U.GAS_CAPACITY).max_level) == 200 and is_equal_approx(b.barrel_speed_at(b.spec(U.BARREL_TIER).max_level), 60.0)
		and b.spec(U.ELECTRIC_FEED).max_level == 1 and b.spec(U.COMPRESSED_AIR).max_level == 1 and b.dodge_cooldown_at(99) > 0.0
		and is_equal_approx(b.dodge_cooldown_at(99), b.dodge_cooldown_at(4)) and is_equal_approx(b.fire_rate(6, false), 5.0) and is_equal_approx(b.fire_rate(6, true), 20.0),
		"catalogue: three jumps and dodges at most, marker 20/s, hopper and tank 200, barrel 60 m/s, one conversion each, a positive cooldown floor; the gravity feed bottleneck stays 5/s")
	# No prerequisites across upgrades: capacity, feed and propellant purchases are independent.
	check(b.request_refusal(U.HOPPER_CAPACITY, 0, 0, rich) == R.OK and b.request_refusal(U.ELECTRIC_FEED, 0, 0, rich) == R.OK
		and b.request_refusal(U.GAS_CAPACITY, 0, 0, rich) == R.OK and b.request_refusal(U.COMPRESSED_AIR, 0, 0, rich) == R.OK
		and b.request_refusal(U.MARKER_TIER, 5, 5, rich) == R.OK, "catalogue: capacity, feed, propellant and marker tiers are independent (no cross-upgrade prerequisites)")
	# Uncapped statistics are never refused as maxed: only the price, the envelope or the wallet stop them (ECO-09).
	var uncapped_ok := true
	for id: int in [U.MOVE_SPEED, U.KNOCKBACK, U.RESISTANCE]:
		for level: int in [0, 5, 30, 200, 1000000]:
			var reason := b.request_refusal(id, level, level, rich)
			if reason == R.MAXED or reason == R.NOT_NEXT_LEVEL or (level <= 30 and reason != R.OK):
				uncapped_ok = false
	check(uncapped_ok, "catalogue: uncapped statistics are never maxed; only price, technical envelope or money stop them")
	# EQ-11: invalid requests.
	var marker := b.next_price(U.MARKER_TIER, 0)
	check(b.request_refusal(999, 0, 0, rich) == R.UNKNOWN_UPGRADE and b.request_refusal(U.NONE, 0, 0, rich) == R.UNKNOWN_UPGRADE
		and b.request_refusal(-4, 0, 0, rich) == R.UNKNOWN_UPGRADE and b.request_refusal(U.MARKER_TIER, -1, -1, rich) == R.INVALID_LEVEL
		and b.request_refusal(U.MARKER_TIER, 0, -1, rich) == R.INVALID_LEVEL and b.request_refusal(U.MARKER_TIER, 0, 0, marker - 1) == R.UNAFFORDABLE
		and b.request_refusal(U.MARKER_TIER, 0, 0, marker) == R.OK and b.request_refusal(U.MARKER_TIER, 0, 0, -5) == R.UNAFFORDABLE
		and b.request_refusal(U.MARKER_TIER, 1, 0, rich) == R.NOT_NEXT_LEVEL and R.NOT_NEXT_LEVEL == 7
		and BalanceIds.reason_text(R.NOT_NEXT_LEVEL) != "" and BalanceIds.reason_text(R.NOT_NEXT_LEVEL) != BalanceIds.reason_text(R.MAXED),
		"catalogue: EQ-11, unknown upgrades, negative levels, unaffordable and stale requests refused with stable codes and texts")
	# EQ-11: a build never holds a level beyond its limit, whatever arrives.
	var clean := Builds.sanitize({U.JUMP_CHARGES: 5, U.MARKER_TIER: 99.0, U.ELECTRIC_FEED: 7, U.MOVE_SPEED: 1.0e15, 999: 3, U.BARREL_TIER: -2})
	check(clean == {U.JUMP_CHARGES: 2, U.MARKER_TIER: 6, U.ELECTRIC_FEED: 1, U.MOVE_SPEED: Builds.MAX_STORED_LEVEL},
		"catalogue: stored builds clamp capped entries to their limit, drop unknown or negative ones (%s)" % str(clean))


func test_unlimited_purchases() -> void:
	var b := Balance.active()
	var R := BalanceIds.Refusal
	var U := BalanceIds.Upgrade
	var F := BalanceConfig
	# Exact ceilings (PBZ-064): the BALANCE.md example; levels where the former relative tolerance gave
	# one less (values from exact rational arithmetic); other multipliers; the limit boundary.
	var example: Array = []
	for level in 6:
		example.append(F.formula_price(100, 1.5, level, b.money_limit))
	check(example == [100, 150, 225, 338, 507, 760] and F.formula_price(100, 1.5, 38, 1000000000) == 491436993
		and F.formula_price(80, 1.5, 37, 1000000000) == 262099730 and F.formula_price(90, 1.5, 39, 1000000000) == 663439940
		and F.formula_price(110, 1.5, 36, 1000000000) == 240258085 and F.formula_price(80, 1.5, 55, 1000000000000000) == 387355061381
		and F.formula_price(100, 1.25, 20, 1000000000) == 8674 and F.formula_price(100, 1.01, 7, 1000000000) == 108
		and F.formula_price(7, 3.0, 3, 1000) == 189 and F.formula_price(7, 3.0, 5, 1000) == -1 and F.formula_price(100, 1.0, 1 << 40, 1000) == 100
		and F.formula_price(100, 1.5, 38, 491436993) == 491436993 and F.formula_price(100, 1.5, 38, 491436992) == -1,
		"prices: exact ceilings (BALANCE.md example, high levels, other multipliers, the limit boundary) %s" % str(example))
	var exact_ok := true
	for base: int in [80, 90, 100, 110]:
		for level in 26:
			var numerator := base
			for i in level:
				numerator *= 3
			var expected := (numerator + (1 << level) - 1) >> level
			if F.formula_price(base, 1.5, level, 1000000000000000) != expected:
				exact_ok = false
	check(exact_ok, "prices: equal to ceil(base × 3^L / 2^L) computed with integers for every base of the catalogue up to level 25")
	# Progressive: every formula price strictly above the previous one, up to the cap or the money limit.
	var progressive := true
	var top := {}
	for spec: UpgradeSpec in b.upgrades:
		if not spec.tier_prices.is_empty():
			continue
		var level := 0
		var last := 0
		while b.next_price(spec.id, level) >= 0:
			var price := b.next_price(spec.id, level)
			if price <= last:
				progressive = false
			last = price
			level += 1
		top[spec.key] = level
	check(progressive and int(top[&"move_speed"]) > 30 and int(top[&"knockback"]) == int(top[&"move_speed"]) and int(top[&"jump_height"]) == 4,
		"prices: strictly progressive for every formula entry (uncapped priced up to level %d by the money limit)" % int(top[&"move_speed"]))
	# ECO-09: repeated purchases of each uncapped statistic with the largest possible wallet: no
	# maximum level, every price affordable and progressive, the wallet never negative.
	var bought := {}
	var buy_ok := true
	for id: int in [U.MOVE_SPEED, U.KNOCKBACK, U.RESISTANCE]:
		var wallet := b.money_limit
		var owned := 0
		var last_price := 0
		while b.request_refusal(id, owned, owned, wallet) == R.OK:
			var price := b.next_price(id as BalanceIds.Upgrade, owned)
			if price <= last_price or price > wallet:
				buy_ok = false
			wallet -= price
			last_price = price
			owned += 1
		var stop := b.request_refusal(id, owned, owned, wallet)
		if wallet < 0 or not (stop == R.UNAFFORDABLE or stop == R.UNREPRESENTABLE) or b.request_refusal(id, owned, owned, b.money_limit) == R.MAXED:
			buy_ok = false
		bought[id] = owned
	check(buy_ok and int(bought[U.MOVE_SPEED]) > 20 and int(bought[U.RESISTANCE]) > 20,
		"ECO-09: uncapped statistics bought repeatedly until the money runs out (%s levels), never refused as maxed" % str(bought.values()))
	# MOV-12: at the levels reached and at the largest storable level, every derived value is finite,
	# impacts stay in the envelope, resistance never reaches immunity and the build survives the wire.
	var extreme_ok := true
	for level: int in [int(bought[U.MOVE_SPEED]), 1000000, Builds.MAX_STORED_LEVEL]:
		var build := Builds.sanitize({U.MOVE_SPEED: level, U.KNOCKBACK: level, U.RESISTANCE: level})
		var stats := MovementStats.resolve(b, build)
		if Builds.decode(Builds.encode(build)) != build or not is_finite(stats.move_speed) or stats.move_speed <= 0.0 \
				or b.safe_velocity(Vector3(stats.move_speed, 0.0, 0.0)).length() > b.max_safe_speed + 0.001 \
				or not is_finite(b.safe_impact_delta_v(level, level)) or b.safe_impact_delta_v(level, 0) > b.max_impact_delta_v \
				or b.resistance_factor(level) <= 0.0 or not is_finite(b.resistance_factor(level)):
			extreme_ok = false
	check(extreme_ok, "MOV-12: finite stats, impacts inside the envelope, resistance never immunity and stable wire builds at extreme levels")


func test_balance_validation_and_identity() -> void:
	var bad := {
		"negative speed": func(c: BalanceConfig) -> void: c.move_speed = -1.0,
		"nonfinite gravity": func(c: BalanceConfig) -> void: c.gravity = INF,
		"descending marker": func(c: BalanceConfig) -> void: c.marker_rates = PackedFloat64Array([1.0, 5.0, 3.0, 8.0, 10.0, 15.0, 20.0]),
		"marker table length": func(c: BalanceConfig) -> void: c.marker_rates = PackedFloat64Array([1.0, 3.0]),
		"hopper reload length": func(c: BalanceConfig) -> void: c.hopper_reload_seconds = PackedFloat64Array([1.0]),
		"aura tiers": func(c: BalanceConfig) -> void: c.aura_thresholds = PackedInt32Array([0, 5]),
		"duplicate upgrade": func(c: BalanceConfig) -> void: c.upgrades.append(c.upgrades[0]),
		"missing upgrade": func(c: BalanceConfig) -> void: c.upgrades.remove_at(0),
		"four charges": func(c: BalanceConfig) -> void: c.start_dodge_charges = 2,
		"zero weights": func(c: BalanceConfig) -> void: c.objective_mode_weights = PackedFloat64Array([0.0, 0.0, 0.0, 0.0]),
		"envelope below base": func(c: BalanceConfig) -> void: c.max_safe_speed = 5.0,
		"uncapped tier prices": func(c: BalanceConfig) -> void: c.spec(BalanceIds.Upgrade.MOVE_SPEED).tier_prices = PackedInt32Array([1]),
	}
	for label: String in bad:
		var c := BalanceConfig.new()
		(bad[label] as Callable).call(c)
		check(not c.validate().is_empty(), "validation rejects: %s" % label)
	var keys := {}
	var cfg := BalanceConfig.new()
	for s in cfg.upgrades:
		keys[s.key] = true
		check(cfg.spec_by_key(s.key) == s and cfg.spec(s.id) == s, "lookup %s" % s.key)
	check(keys.size() == BalanceIds.Upgrade.size() - 1, "one catalogue entry per upgrade id")
	check(BalanceIds.Upgrade.MOVE_SPEED == 1 and BalanceIds.Upgrade.BARREL_TIER == 25 and BalanceIds.ScoreEvent.OBJECTIVE_SECOND == 12
		and BalanceIds.AuraTier.SUPER_GOD_MAN == 7 and BalanceIds.Reward.LOOT_TREASURE == 7, "stable wire codes")
	var other := BalanceConfig.new()
	check(other.fingerprint() == cfg.fingerprint(), "fingerprint deterministic")
	other.score_hit = 2
	check(other.fingerprint() != cfg.fingerprint(), "fingerprint follows a scalar")
	other = BalanceConfig.new()
	other.spec(BalanceIds.Upgrade.BARREL_TIER).tier_prices[0] = 81
	check(other.fingerprint() != cfg.fingerprint(), "fingerprint follows the catalogue")
	var ctx := {excluded = {}, pending = [], roster = {host = {user_id = "host", away = false}}, state = "lobby",
		late_join = false, capacity = 8, peer_id = 5, restoring = false}
	var hello := {game = Product.app_id(), protocol = Product.protocol_version(), app_version = Product.version(), balance = Balance.fingerprint(), user_id = "u2"}
	check(Session.admission(hello, "", ctx).reason == "", "same balance admitted")
	hello.balance = other.fingerprint()
	check(Session.admission(hello, "", ctx).reason.contains("gameplay values"), "different balance refused")
	hello.erase("balance")
	check(Session.admission(hello, "", ctx).reason.contains("gameplay values"), "missing balance refused")
	check(Session._hello().get("balance", "") == Balance.fingerprint(), "the client hello carries the fingerprint")


## PBZ-012: authoritative identifiers (rounds, lives, events) are monotonic, round-trip through
## plain data and reject malformed or hostile sections (NET-03/NET-05 foundations).
func test_game_ids() -> void:
	var ids := GameIds.new()
	check(ids.round_serial == 0 and ids.round_in_cycle == -1 and ids.signature() == "c0 r-1 s0 e0 []", "initial identifiers")
	check(ids.begin_round() == 1 and ids.round_in_cycle == 0 and ids.begin_round() == 2 and ids.round_in_cycle == 1, "rounds advance")
	check(ids.begin_round(true) == 3 and ids.cycle == 1 and ids.round_in_cycle == 0, "a new cycle restarts at map 0, serial keeps rising")
	check(ids.begin_life("a") == 1 and ids.begin_life("a") == 2 and ids.begin_life("b") == 1, "lives per player")
	check(ids.is_current_life("a", 2) and not ids.is_current_life("a", 1) and not ids.is_current_life("c", 0), "stale lives are not current")
	check(ids.next_event() == 1 and ids.next_event() == 2, "events numbered")
	check(GameIds.life_key("a", 2) != GameIds.life_key("a", 1) and GameIds.reward_key(3, 1, "a") != GameIds.reward_key(3, 2, "a")
		and GameIds.reward_key(3, 1, "a") != GameIds.reward_key(4, 1, "a"), "composite keys distinct")
	var copy := GameIds.new()
	check(copy.restore(ids.capture()) and copy.signature() == ids.signature(), "capture/restore round trip")
	check(bytes_to_var(var_to_bytes(ids.capture())) is Dictionary and copy.restore(bytes_to_var(var_to_bytes(ids.capture()))), "survives var_to_bytes")
	var hostile := [
		null, [], {cycle = 0, round = 0, serial = 0, events = 0}, {cycle = 0.0, round = 0, serial = 0, events = 0, lives = {}},
		{cycle = -1, round = 0, serial = 0, events = 0, lives = {}}, {cycle = 0, round = -2, serial = 0, events = 0, lives = {}},
		{cycle = 0, round = 0, serial = GameIds.MAX_SERIAL + 1, events = 0, lives = {}},
		{cycle = 0, round = 0, serial = 0, events = 0, lives = {"a b": 1}}, {cycle = 0, round = 0, serial = 0, events = 0, lives = {a = "1"}},
		{cycle = 0, round = 0, serial = 0, events = 0, lives = {a = -1}}, {cycle = 0, round = 0, serial = 0, events = 0, lives = {5: 1}},
	]
	var big := {}
	for i in GameIds.MAX_PLAYERS_TRACKED + 1:
		big["u%d" % i] = 1
	hostile.append({cycle = 0, round = 0, serial = 0, events = 0, lives = big})
	for i in hostile.size():
		check(GameIds.validate(hostile[i]) != "" and not copy.restore(hostile[i]), "hostile identifiers %d rejected" % i)
	check(copy.signature() == ids.signature(), "rejected data leaves the identifiers unchanged")
	ids.reset()
	check(ids.signature() == "c0 r-1 s0 e0 []", "reset")


## PBZ-012: the GameState system registers its section, replicates as host, adopts as new host,
## ignores snapshot copies as a client, resets with the session; request identity and rate budget.
func test_game_state_system() -> void:
	Session._reset_session()
	GameState._reset_state()
	check(StateSync.registry.has(GameState.SECTION) and StateSync.registry.version_of(GameState.SECTION) == 1, "game_ids section registered")
	var order := StateSync.registry.order()
	check(order.find(GameState.SECTION) > order.find("session"), "game_ids restores after the session section")
	check(GameState.host_begin_round() == 0 and GameState.host_next_event() == 0, "clients cannot issue identifiers")
	Session.is_host = true
	Session.lobby = {code = "ABCDEF", capacity = 4, late_join = false, name = "T", public = true}
	Session._next_order = 0
	Session._add_roster_entry("host", 1, "Host", true)
	Session._add_roster_entry("p2", 5, "Pat", false)
	check(GameState.host_begin_round() == 1 and GameState.host_begin_life("p2") == 1 and GameState.host_begin_life("ghost") == 0,
		"host issues rounds and lives for roster players only")
	var event := GameState.host_next_event()
	var sections := StateSync.registry.capture({}, [StateRegistry.Scope.SESSION])
	check(sections.has(GameState.SECTION) and (sections[GameState.SECTION].d as Dictionary).get("serial") == 1, "host captures the identifiers")
	var saved: Dictionary = sections[GameState.SECTION].d
	GameState._reset_state()
	GameState._restore_section(saved, {as_host = false})
	check(GameState.round_id() == 0, "a client ignores snapshot copies")
	GameState._restore_section(saved, {as_host = true})
	check(GameState.round_id() == 1 and GameState.life_of("p2") == 1 and GameState.ids.event_serial == event + GameState.EVENT_GAP_AFTER_TAKEOVER,
		"a new host adopts the identifiers and skips ahead in event numbers")
	Session.is_host = false
	GameState._replicate_state({cycle = 0, round = 4, serial = 9, events = 1, lives = {p2 = 3}})
	check(GameState.round_id() == 9 and GameState.life_of("p2") == 3, "a client applies the host's replication")
	GameState._replicate_state({cycle = "x"})
	check(GameState.round_id() == 9, "a client ignores malformed replication")
	check(GameState.request_user() == "", "request identity only on the host")
	Session.is_host = true
	var allowed := 0
	for i in 10:
		if GameState.allow_request("p2", "test", 2.0, 3.0):
			allowed += 1
	check(allowed == 3 and GameState.allow_request("p3", "test", 2.0, 3.0), "rate budget per player and operation")
	GameState._budgets["p2|test"] = [0.0, Time.get_ticks_msec() - 1000]
	check(GameState.allow_request("p2", "test", 2.0, 3.0), "budget refills over time")
	Session._reset_session()
	GameState._on_session_state(Session.State.MAIN_MENU)
	check(GameState.round_id() == 0 and GameState.ids.lives.is_empty() and GameState._budgets.is_empty(), "session end resets the system")


func test_wire_validators() -> void:
	check(Wire.is_int_in(3, 0, 5) and not Wire.is_int_in(3.0, 0, 5) and not Wire.is_int_in(true, 0, 5) and not Wire.is_int_in("3", 0, 5)
		and not Wire.is_int_in(6, 0, 5), "integers only, in range")
	check(Wire.is_number_in(1.5, 0.0, 2.0) and Wire.is_number_in(1, 0.0, 2.0) and not Wire.is_number_in(NAN, 0.0, 2.0)
		and not Wire.is_number_in(INF, 0.0, INF) and not Wire.is_number_in("1", 0.0, 2.0), "finite numbers in range")
	check(Wire.is_vector3(Vector3(1, 2, 2), 3.0) and not Wire.is_vector3(Vector3(1, 2, 3), 3.0) and not Wire.is_vector3(Vector3(NAN, 0, 0), 3.0)
		and not Wire.is_vector3([1, 2, 3], 9.0), "bounded finite vectors")
	check(Wire.is_user_id("0002a1b2c3d4e5f6") and not Wire.is_user_id("") and not Wire.is_user_id("a b") and not Wire.is_user_id("é")
		and not Wire.is_user_id("x".repeat(65)) and not Wire.is_user_id(12), "plausible user ids")
	check(Wire.int_or(7, 0, 5, -1) == -1 and Wire.int_or(4, 0, 5, -1) == 4, "int_or")


## M01 checkpoint: AsyncOp timeouts are real-time; a timer that fires early (seen in headless e2e
## clients: 20 s timer after 1-2 ms) re-arms instead of failing the operation.
func test_async_op_timeout() -> void:
	var op := AsyncOp.new("Probe", 0.4, get_tree())
	op._on_timeout(get_tree(), 0.4)  # a premature firing
	check(not op.finished, "async op: premature timer firing ignored")
	var t0 := Time.get_ticks_msec()
	var result := await op.wait()
	var waited := Time.get_ticks_msec() - t0
	check(result.get("timed_out", false) and waited >= 300 and waited < 1500, "async op: times out after the real timeout (%d ms)" % waited)
	var quick := AsyncOp.new("Quick", 5.0, get_tree())
	quick.complete(AsyncOp.success())
	quick._on_timeout(get_tree(), 5.0)
	check(quick.result.ok, "async op: first outcome wins")


## PBZ-014 (MOV-01): movement values come from the balance configuration through MovementStats,
## the same for the owner's simulation and the host's check; levels and gravity apply; hostile
## inputs are ignored; the inherited PlayerConfig no longer carries gameplay speeds.
func test_movement_stats() -> void:
	var b := Balance.active()
	var base := MovementStats.resolve(b)
	check(is_equal_approx(base.move_speed, b.move_speed) and is_equal_approx(base.crouch_speed, b.crouch_speed)
		and is_equal_approx(base.ground_acceleration, b.ground_acceleration) and is_equal_approx(base.ground_braking, b.ground_braking)
		and is_equal_approx(base.air_acceleration, b.air_acceleration) and is_equal_approx(base.gravity, b.gravity)
		and is_equal_approx(base.jump_speed, b.jump_speed), "level 0 equals the balance values")
	check(is_equal_approx(base.move_speed, 8.0) and absf(base.jump_height() - 8.0 * 8.0 / 36.0) < 1e-9, "BALANCE.md §3: 8 m/s, jump about 1.78 m")
	var fast := MovementStats.resolve(b, {BalanceIds.Upgrade.MOVE_SPEED: 5, BalanceIds.Upgrade.JUMP_HEIGHT: 2, BalanceIds.Upgrade.AIR_CONTROL: 4})
	check(is_equal_approx(fast.move_speed, b.move_speed_at(5)) and is_equal_approx(fast.jump_speed, b.jump_speed_at(2))
		and is_equal_approx(fast.air_acceleration, b.air_acceleration_at(4)), "purchased levels apply through the balance functions")
	var factor := fast.move_speed / base.move_speed
	check(is_equal_approx(fast.crouch_speed, base.crouch_speed * factor) and is_equal_approx(fast.ground_acceleration, base.ground_acceleration * factor)
		and is_equal_approx(fast.move_speed / fast.ground_acceleration, base.move_speed / base.ground_acceleration), "speed upgrades keep the time to full speed")
	var heavy := MovementStats.resolve(b, {}, 2.5)
	check(is_equal_approx(heavy.gravity, b.gravity * 2.5) and is_equal_approx(heavy.jump_speed, base.jump_speed), "arena gravity multiplier")
	for bad_mult: float in [0.0, -1.0, NAN, INF]:
		check(is_equal_approx(MovementStats.resolve(b, {}, bad_mult).gravity, b.gravity), "invalid gravity multiplier %s ignored" % bad_mult)
	var hostile := MovementStats.resolve(b, {BalanceIds.Upgrade.MOVE_SPEED: -3, "1": 4, BalanceIds.Upgrade.JUMP_HEIGHT: 2.0})
	check(is_equal_approx(hostile.move_speed, base.move_speed) and is_equal_approx(hostile.jump_speed, base.jump_speed) and hostile.levels.is_empty(),
		"negative, non-integer and string levels ignored")
	var huge := MovementStats.resolve(b, {BalanceIds.Upgrade.MOVE_SPEED: 1 << 40})
	check(is_finite(huge.move_speed) and is_finite(huge.ground_acceleration), "extreme levels stay finite (safety envelope applies to velocities)")
	var player := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	check(is_equal_approx(player.stats.move_speed, base.move_speed), "characters start with the balance values")
	player.refresh_movement_stats({BalanceIds.Upgrade.MOVE_SPEED: 2}, 0.5)
	check(is_equal_approx(player.stats.move_speed, b.move_speed_at(2)) and is_equal_approx(player.stats.gravity, b.gravity * 0.5), "refresh applies levels and gravity")
	player.free()
	for retired in ["walk_speed", "crouch_speed", "ground_acceleration", "ground_deceleration", "air_acceleration", "gravity", "jump_velocity"]:
		check(not retired in PlayerConfig.load_default(), "PlayerConfig no longer defines %s" % retired)


## PBZ-015 (MOV-02, MOV-14): Shift / LB dodge binding, direction from the movement input (eight
## keyboard directions, exact stick angle, forward when idle), world direction under the view yaw,
## one activation per press, nothing while gameplay input is blocked.
func test_dodge_input() -> void:
	check(InputMap.has_action(&"dodge") and InputMap.action_has_event(&"dodge", _key(KEY_SHIFT))
		and InputActions.controller_binding(&"dodge") == "joybutton:%d" % JOY_BUTTON_LEFT_SHOULDER, "dodge: Shift and LB by default")
	check(str(InputActions.find(&"dodge").get("group", "")) == "Movement" and not bool(InputActions.find(&"dodge").get("hold", false)),
		"dodge: listed with Movement, one-shot action")
	check(InputActions.conflicts(&"dodge", "key:%d" % KEY_SHIFT).is_empty()
		and InputActions.conflicts(&"dodge", "joybutton:%d" % JOY_BUTTON_LEFT_SHOULDER).is_empty(), "dodge: no conflicting gameplay binding")
	check(not InputMap.has_action(&"sprint"), "dodge: no sprint action on Shift")
	var input := PlayerInput.new()
	input.scripted = true
	var d := sqrt(0.5)
	var eight: Array[Vector2] = [Vector2(0, 1), Vector2(d, d), Vector2(1, 0), Vector2(d, -d), Vector2(0, -1),
		Vector2(-d, -d), Vector2(-1, 0), Vector2(-d, d)]
	var all_ok := true
	for move in eight:
		input.move = move
		all_ok = all_ok and input.dodge_direction().is_equal_approx(move) and is_equal_approx(input.dodge_direction().length(), 1.0)
	check(all_ok, "dodge: eight keyboard directions, diagonals not longer")
	input.move = Vector2(0.3, 0.4)
	check(input.dodge_direction().is_equal_approx(Vector2(0.6, 0.8)), "dodge: stick angle kept at partial deflection")
	input.move = Vector2(0.05, 0.0)
	var idle_small := input.dodge_direction()
	input.move = Vector2.ZERO
	check(idle_small == Vector2(0, 1) and input.dodge_direction() == Vector2(0, 1), "dodge: forward when no direction is held")
	input.press("dodge")
	check(input.consume("dodge") and not input.consume("dodge"), "dodge: one activation per press")
	var live := PlayerInput.new()
	var shift := _key(KEY_SHIFT)
	live.handle_event(shift)
	check(not PlayerInput.gameplay_allowed() and not live.consume("dodge"), "dodge: ignored while gameplay input is blocked")
	var yaw := Basis(Vector3.UP, deg_to_rad(90.0))  # facing -X
	check(PlayerCharacter.dodge_world_direction(Basis(), Vector2(0, 1)).is_equal_approx(Vector3.FORWARD)
		and PlayerCharacter.dodge_world_direction(Basis(), Vector2(1, 0)).is_equal_approx(Vector3.RIGHT)
		and PlayerCharacter.dodge_world_direction(yaw, Vector2(0, 1)).is_equal_approx(Vector3.LEFT)
		and PlayerCharacter.dodge_world_direction(yaw, Vector2(-1, 0)).is_equal_approx(Vector3.BACK)
		and is_equal_approx(PlayerCharacter.dodge_world_direction(yaw, Vector2(d, d)).length(), 1.0), "dodge: world direction follows the view yaw")


## PBZ-016 (MOV-03, MOV-04): dodge values per purchased level; the host's mirror of the charges
## pays each new dodge once (sequential recovery), refuses dodges without a charge and lets unused
## credit fade; reconnect restore clamps to the purchased maximum.
func test_dodge_charges() -> void:
	var b := Balance.active()
	var base := MovementStats.resolve(b)
	check(base.dodge_charges == 1 and is_equal_approx(base.dodge_impulse, 9.0) and is_equal_approx(base.dodge_cooldown, 2.0)
		and is_equal_approx(base.dodge_min_interval, 0.12) and is_equal_approx(base.dodge_burst_seconds, 0.2), "dodge: BALANCE.md base values")
	var up := MovementStats.resolve(b, {BalanceIds.Upgrade.DODGE_CHARGES: 2, BalanceIds.Upgrade.DODGE_DISTANCE: 4, BalanceIds.Upgrade.DODGE_COOLDOWN: 4})
	check(up.dodge_charges == 3 and is_equal_approx(up.dodge_impulse, 9.0 * 1.48) and absf(up.dodge_cooldown - 1.044) < 0.001,
		"dodge: triple dodge, +48 % impulse, 1.04 s recovery at maximum levels")
	check(MovementStats.resolve(b, {BalanceIds.Upgrade.DODGE_CHARGES: 9}).dodge_charges == 3, "dodge: never more than three charges")
	var rec := {dodge_pool = -1.0, dodge_seen = 10}
	check(WorldSync._account_dodges(rec, 11, 0.05, base) == 1 and float(rec.dodge_pool) < 0.1, "dodge: host pays a dodge from its full mirror")
	check(WorldSync._account_dodges(rec, 12, 0.05, base) == 0, "dodge: no payment for a dodge without a charge")
	WorldSync._account_dodges(rec, 12, base.dodge_cooldown, base)
	check(WorldSync._account_dodges(rec, 13, 0.05, base) == 1, "dodge: one charge recovered after the cooldown")
	rec = {dodge_pool = 3.0, dodge_seen = 255}
	check(WorldSync._account_dodges(rec, 0, 0.05, up) == 1 and float(rec.dodge_pool) > 1.9, "dodge: counter wraps 255 -> 0 as one dodge")
	rec = {dodge_pool = 3.0, dodge_seen = 0}
	check(WorldSync._account_dodges(rec, 200, 0.05, up) == 3 and float(rec.dodge_pool) >= -0.01, "dodge: a hostile counter jump pays at most the charges")
	rec = {dodge_pool = 1.0, dodge_seen = -1}
	check(WorldSync._account_dodges(rec, 40, 0.05, base) == 0, "dodge: no payment before the first state is seen")
	var pc := PlayerCharacter.new()
	pc.restore_dodges(7, 99.0)
	var full_ok := pc.dodge_charges == 1 and pc.dodge_recharge == 0.0
	pc.restore_dodges(0, 1.5)
	var partial_ok := pc.dodge_charges == 0 and is_equal_approx(pc.dodge_recharge, 1.5)
	pc.restore_dodges(-3, NAN)
	check(full_ok and partial_ok and pc.dodge_charges == 0 and pc.dodge_recharge == 0.0, "dodge: reconnect restore clamps charges and progress")
	pc.free()


## PBZ-018 (MOV-06): aerial steering keeps momentum, steers and slows it but never creates speed
## above the gait; the host's horizontal speed envelope follows the same rules (paid dodges raise
## it, standing on the ground it must brake, in the air or crouched it is kept).
func test_air_control() -> void:
	var fast := Vector3(0, 0, -17.0)
	check(PlayerCharacter.steer(fast, Vector3.ZERO, 8.0, 18.0, 1.0 / 60.0) == fast, "air: no input keeps momentum")
	var v := Vector3.ZERO
	for i in 120:
		v = PlayerCharacter.steer(v, Vector3(0, 0, -1), 8.0, 18.0, 1.0 / 60.0)
	check(absf(v.length() - 8.0) < 0.01, "air: accelerates up to the gait speed, not beyond (%.2f)" % v.length())
	var side := fast
	for i in 60:
		side = PlayerCharacter.steer(side, Vector3(1, 0, 0), 8.0, 18.0, 1.0 / 60.0)
	check(side.length() <= 17.0 + 0.001 and side.x > 5.0, "air: steering sideways turns without gaining speed (%.2f m/s, x %.2f)" % [side.length(), side.x])
	var back := PlayerCharacter.steer(fast, Vector3(0, 0, 1), 8.0, 18.0, 0.5)
	check(is_equal_approx(back.z, -8.0), "air: opposing input slows momentum (knockback recovery)")
	var half := PlayerCharacter.steer(Vector3.ZERO, Vector3(0, 0, -0.5), 8.0, 1000.0, 1.0)
	check(is_equal_approx(half.length(), 4.0), "air: analog magnitude scales the target")
	var m := MovementStats.resolve(Balance.active())
	var gait := m.move_speed
	var tol := WorldSync.SPEED_TOLERANCE
	check(is_equal_approx(WorldSync.horizontal_speed_limit(0.0, true, false, 0, false, 0.05, m), gait + tol), "envelope: gait speed at rest")
	check(is_equal_approx(WorldSync.horizontal_speed_limit(gait, false, false, 1, false, 0.05, m), gait + m.dodge_impulse + tol), "envelope: a paid dodge adds its impulse")
	check(is_equal_approx(WorldSync.horizontal_speed_limit(17.0, false, false, 0, false, 0.05, m), 17.0 + tol), "envelope: momentum kept in the air")
	check(is_equal_approx(WorldSync.horizontal_speed_limit(17.0, true, true, 0, false, 0.05, m), 17.0 + tol), "envelope: momentum kept while crouched")
	check(is_equal_approx(WorldSync.horizontal_speed_limit(17.0, true, false, 0, true, 0.05, m), 17.0 + tol), "envelope: no braking demanded during a dodge burst")
	var braked := WorldSync.horizontal_speed_limit(17.0, true, false, 0, false, 0.05, m)
	check(is_equal_approx(braked, 17.0 - WorldSync.MIN_BRAKING_SHARE * m.ground_braking * 0.05 + tol), "envelope: standing on the ground, speed above the gait must brake")
	check(WorldSync.horizontal_speed_limit(1.0e9, false, false, 3, false, 0.05, m) <= Balance.active().max_safe_speed, "envelope: never above the safety envelope")


## PBZ-019 (MOV-07): slope acceleration = factor × gravity × sin(slope) down the fall line, only
## from the minimum slide slope; Slide Acceleration levels and arena gravity scale it.
func test_slide_acceleration() -> void:
	var b := Balance.active()
	var m := MovementStats.resolve(b)
	var n30 := Vector3(0, cos(deg_to_rad(30.0)), sin(deg_to_rad(30.0)))  # rises toward -Z: downhill +Z
	var a := m.slope_acceleration(n30)
	check(a.is_equal_approx(Vector3(0, 0, 9.0)), "slide: 30° gives 9 m/s² downhill (%s)" % str(a))
	check(m.slope_acceleration(Vector3.UP) == Vector3.ZERO and m.slope_acceleration(Vector3(0, cos(deg_to_rad(7.0)), sin(deg_to_rad(7.0)))) == Vector3.ZERO,
		"slide: none on flat ground or below 8°")
	check(m.slope_acceleration(Vector3(0, cos(deg_to_rad(8.0)), sin(deg_to_rad(8.0)))).length() > 0.0, "slide: from 8°")
	check(m.slope_acceleration(Vector3(NAN, 1, 0)) == Vector3.ZERO and m.slope_acceleration(Vector3(0, -1, 0)) == Vector3.ZERO, "slide: invalid normals ignored")
	var up := MovementStats.resolve(b, {BalanceIds.Upgrade.SLIDE_ACCELERATION: 4}, 0.5)
	check(is_equal_approx(up.slope_acceleration(n30).length(), 9.0 * 1.4 * 0.5), "slide: purchased factor and arena gravity scale it")


## PBZ-024 (GAME.md §4.3, BALANCE.md §4, MOV-12): impact velocity along the actual direction with
## the outgoing/resistance formula, finite and inside the safety envelope at any purchase level.
func test_impulse_bounds() -> void:
	var b := Balance.active()
	var dir := Vector3(3, -1, 4)
	var v := b.impact_velocity(dir, 0, 0)
	check(v.normalized().is_equal_approx(dir.normalized()) and is_equal_approx(v.length(), b.base_impact_delta_v), "impulse: base along the 3D direction (downward part kept)")
	check(is_equal_approx(b.impact_velocity(dir, 4, 0).length(), 2.0 * b.base_impact_delta_v)
		and is_equal_approx(b.impact_velocity(dir, 0, 4).length(), 0.5 * b.base_impact_delta_v)
		and is_equal_approx(b.impact_velocity(dir, 8, 4).length(), 1.5 * b.base_impact_delta_v), "impulse: BALANCE.md §4 table")
	check(b.impact_velocity(Vector3.ZERO, 0, 0) == Vector3.ZERO and b.impact_velocity(Vector3(NAN, 0, 1), 0, 0) == Vector3.ZERO
		and b.impact_velocity(Vector3(INF, 0, 0), 3, 0) == Vector3.ZERO, "impulse: invalid direction gives none")
	for levels: Array in [[1000000, 0], [2000000000, 0], [0, 2000000000], [2000000000, 2000000000], [-5, -5]]:
		var x := b.impact_velocity(Vector3.UP, int(levels[0]), int(levels[1]))
		check(x.is_finite() and x.length() <= b.max_impact_delta_v + 0.001 and x.length() >= 0.0,
			"impulse: finite and inside the envelope at levels %s (%s m/s)" % [str(levels), str(x.length())])
	check(b.impact_velocity(Vector3.UP, 0, 2000000000).length() > 0.0, "impulse: resistance never reaches immunity")
	check(b.safe_velocity(Vector3(1e30, 0, 0)).length() <= b.max_safe_speed + 0.001 and b.safe_velocity(Vector3(NAN, 1, 1)) == Vector3.ZERO,
		"impulse: velocity envelope scales huge and zeroes nonfinite")
	var m := MovementStats.resolve(b, {BalanceIds.Upgrade.MOVE_SPEED: 2000000000, BalanceIds.Upgrade.AIR_CONTROL: 2000000000})
	check(is_finite(m.move_speed) and is_finite(m.air_acceleration) and is_finite(m.ground_braking) and is_finite(m.crouch_speed),
		"impulse: movement values stay finite at absurd levels (%s m/s)" % str(m.move_speed))
	check(is_equal_approx(m.knockback_burst_seconds, b.knockback_burst_seconds), "impulse: burst from the balance")


## PBZ-024: the host credits an impulse once, when a state acknowledges its sequence; an unchanged
## or unknown acknowledgement credits nothing; stale entries expire; the speed envelope takes it.
func test_impulse_credit() -> void:
	var rec := {impulses = [], impulse_seq = 0, impulse_seen = 0}
	var pending: Array = rec.impulses
	pending.append({seq = 1, credit = Vector2(5, 0), msec = 1000})
	pending.append({seq = 2, credit = Vector2(3, 4), msec = 1010})
	pending.append({seq = 3, credit = Vector2(1, 0), msec = 1020})
	check(WorldSync.credit_impulses(rec, 0, 1100) == Vector2.ZERO and (rec.impulses as Array).size() == 3, "credit: unchanged acknowledgement credits nothing")
	check(WorldSync.credit_impulses(rec, 2, 1100) == Vector2(8, 4) and (rec.impulses as Array).size() == 1, "credit: acknowledged entries credited in order")
	check(WorldSync.credit_impulses(rec, 2, 1150) == Vector2.ZERO, "credit: each impulse once")
	check(WorldSync.credit_impulses(rec, 77, 1160) == Vector2.ZERO and (rec.impulses as Array).size() == 1, "credit: unknown sequence credits nothing")
	check(WorldSync.credit_impulses(rec, 3, 1170) == Vector2(1, 0) and (rec.impulses as Array).is_empty(), "credit: later acknowledgement")
	rec.impulses = [{seq = 255, credit = Vector2(2, 0), msec = 2000}, {seq = 1, credit = Vector2(2, 1), msec = 2001}]
	check(WorldSync.credit_impulses(rec, 1, 2100) == Vector2(4, 1), "credit: sequence wrap 255 -> 1")
	rec.impulses = [{seq = 2, credit = Vector2(9, 9), msec = 0}]
	WorldSync.credit_impulses(rec, 1, int(WorldSync.IMPULSE_PENDING_SEC * 1000.0) + 10)
	check((rec.impulses as Array).is_empty(), "credit: an unacknowledged entry expires")
	var move := MovementStats.resolve(Balance.active())
	var gait := move.move_speed
	var limit := WorldSync.horizontal_speed_limit(gait, false, false, 0, false, 0.05, move) + 5.0
	check(is_equal_approx(limit, gait + WorldSync.SPEED_TOLERANCE + 5.0), "credit: knockback raises the envelope by its horizontal size")


## PBZ-025 (MOV-13): positions below or beside the arena are the void (gameplay elimination), above
## it open sky, nonfinite or beyond the technical limit invalid (technical recovery); the host's
## stuck and malformed-state timers run on its own clock and reset on a usable state.
func test_void_vs_recovery() -> void:
	var map := MatchWorld.new()
	map.playable_bounds = AABB(Vector3(-50, -15, -50), Vector3(100, 75, 100))
	check(map.classify(Vector3(0, 1, 0)) == MatchWorld.Zone.INSIDE and map.classify(Vector3(49, -14, -49)) == MatchWorld.Zone.INSIDE, "void: inside the arena")
	check(map.classify(Vector3(0, -15.5, 0)) == MatchWorld.Zone.VOID and map.classify(Vector3(-400, -900, 0)) == MatchWorld.Zone.VOID, "void: below the arena")
	check(map.classify(Vector3(50.5, 5, 0)) == MatchWorld.Zone.VOID and map.classify(Vector3(0, 30, -51)) == MatchWorld.Zone.VOID, "void: beside the arena (ring-out)")
	check(map.classify(Vector3(0, 61, 0)) == MatchWorld.Zone.INSIDE and map.classify(Vector3(0, 9000, 0)) == MatchWorld.Zone.INSIDE, "void: open sky above")
	check(map.classify(Vector3(NAN, 0, 0)) == MatchWorld.Zone.INVALID and map.classify(Vector3(0, INF, 0)) == MatchWorld.Zone.INVALID
		and map.classify(Vector3(0, 10001, 0)) == MatchWorld.Zone.INVALID and map.classify(Vector3(-20000, -5, 0)) == MatchWorld.Zone.INVALID, "void: invalid positions are technical")
	check(map.is_out_of_bounds(Vector3(0, 61, 0)) and not map.is_out_of_bounds(Vector3(0, 1, 0)), "void: props still return home above the box")
	map.free()
	var rec := {}
	check(WorldSync.stuck_for(rec, true, 1000) == 0.0 and is_equal_approx(WorldSync.stuck_for(rec, true, 2600), 1.6), "stuck: continuous time embedded")
	check(WorldSync.stuck_for(rec, false, 2700) == 0.0 and WorldSync.stuck_for(rec, true, 2800) == 0.0, "stuck: a free state resets it")
	check(WorldSync.invalid_for(rec, true, 5000) == 0.0 and is_equal_approx(WorldSync.invalid_for(rec, true, 6200), 1.2)
		and WorldSync.invalid_for(rec, false, 0) == 0.0 and WorldSync.invalid_for(rec, true, 7000) == 0.0, "invalid: malformed time resets on a usable state")
	check(WorldSync.STUCK_RECOVERY_SEC > 1.0 and WorldSync.INVALID_RECOVERY_SEC >= 1.0, "recovery delays tolerate transient overlaps")
	check(not WorldSync.embedded_in_world(null, Vector3.ZERO, 1.8, 0.3), "embedded: no space, no test")


## PBZ-023 (MOV-11): the host's carrier match: a rider on a head (with slack for a moving carrier),
## not a character beside or far above.
func test_player_carry() -> void:
	var carrier := Vector3(0, 0, 0)
	check(WorldSync.carries(carrier, 1.8, Vector3(0.2, 1.8, 0), 0.3) and WorldSync.carries(carrier, 1.15, Vector3(0, 1.1, 0.3), 0.3),
		"carry: rider on a standing or crouched head")
	check(not WorldSync.carries(carrier, 1.8, Vector3(0.7, 0.0, 0), 0.3) and not WorldSync.carries(carrier, 1.8, Vector3(0, 3.0, 0), 0.3)
		and not WorldSync.carries(carrier, 1.8, Vector3(1.5, 1.8, 0), 0.3), "carry: not beside, above or off the head")
	check(WorldSync.carries(carrier, 1.8, Vector3(1.5, 1.8, 0), 0.3, Vector2(8.0, 8.0) * WorldSync.CARRY_LAG_SEC), "carry: slack for a moving carrier")
	check(PlayerConfig.load_default().player_separation_speed > 0.0, "carry: separation speed configured")


## PBZ-022 (MOV-10): environment interfaces clamp generator input to the balance ranges and stay
## finite; arena gravity is limited to the approved table; ice and water scale the host braking floor.
func test_environment_interfaces() -> void:
	var b := Balance.active()
	var fan := ForceVolume.new()
	add_child(fan)
	fan.rotation.y = PI / 2.0  # local -Z becomes world -X
	fan.direction = Vector3.FORWARD
	fan.strength = 50.0
	check(fan.acceleration().is_equal_approx(Vector3(-b.fan_acceleration_range.y, 0, 0)), "env: fan strength clamped, direction rotated (%s)" % str(fan.acceleration()))
	fan.strength = 1.0
	check(is_equal_approx(fan.acceleration().length(), b.fan_acceleration_range.x), "env: weak fan raised to the minimum")
	fan.strength = NAN
	var nan_force := fan.acceleration()
	fan.strength = 5.0
	fan.direction = Vector3.ZERO
	check(nan_force == Vector3.ZERO and fan.acceleration() == Vector3.ZERO, "env: invalid fan gives no force")
	fan.queue_free()
	var pad := LaunchPad.new()
	add_child(pad)
	pad.speed = 100.0
	pad.direction = Vector3(0, 1, -1)
	check(pad.launch_velocity().is_equal_approx(Vector3(0, 1, -1).normalized() * b.launch_pad_speed_range.y), "env: pad speed clamped to the maximum")
	pad.speed = 2.0
	pad.direction = Vector3.RIGHT
	var flat := pad.launch_velocity()
	check(is_equal_approx(flat.length(), b.launch_pad_speed_range.x) and is_equal_approx(flat.y, b.launch_pad_speed_range.x * LaunchPad.MIN_LIFT) and flat.x > 0.0,
		"env: flat pad lifts off at the minimum speed (%s)" % str(flat))
	pad.speed = NAN
	pad.direction = Vector3(NAN, 0, 0)
	check(pad.launch_velocity().is_finite() and is_equal_approx(pad.launch_velocity().y, b.launch_pad_speed_range.x), "env: invalid pad launches straight up")
	pad.queue_free()
	var m := MovementStats.resolve(b)
	check(is_equal_approx(m.ice_traction, 0.18) and is_equal_approx(m.water_factor, 0.65) and is_equal_approx(m.water_drag, b.water_drag)
		and is_equal_approx(m.water_sink_speed, b.water_sink_speed), "env: BALANCE.md ice and water values")
	var arena := MatchWorld.new()
	var values: Array[float] = []
	for g: float in [0.01, 0.1, 1.5, 2.5, 10.0, NAN, -1.0, 0.0]:
		arena.gravity_multiplier = g
		values.append(arena.gravity_multiplier_value())
	arena.free()
	check(values == [0.1, 0.1, 1.5, 2.5, 2.5, 1.0, 1.0, 1.0], "env: arena gravity limited to the table range (%s)" % str(values))
	var normal := WorldSync.horizontal_speed_limit(16.0, true, false, 0, false, 0.1, m)
	var icy := WorldSync.horizontal_speed_limit(16.0, true, false, 0, false, 0.1, m, m.ice_traction)
	check(is_equal_approx(normal, 16.0 - 0.5 * 65.0 * 0.1 + WorldSync.SPEED_TOLERANCE)
		and is_equal_approx(icy, 16.0 - 0.5 * 65.0 * 0.18 * 0.1 + WorldSync.SPEED_TOLERANCE), "env: host braking floor scaled on ice (%.3f / %.3f)" % [normal, icy])
	check(SurfaceLibrary.get_default().find(&"ice").slippery and not SurfaceLibrary.get_default().find(&"concrete").slippery, "env: ice surface registered")


## PBZ-021 (MOV-09): bunny-hop values from the balance configuration; the host's braking floor waits
## for the hop window plus grace after a landing.
func test_bunny_hop() -> void:
	var m := MovementStats.resolve(Balance.active())
	check(is_equal_approx(m.bunny_hop_retention, 0.95) and is_equal_approx(m.bunny_hop_window, 0.12), "bhop: BALANCE.md retention and window")
	check(not WorldSync.braking_applies(0.0, m) and not WorldSync.braking_applies(m.bunny_hop_window + 0.05, m)
		and WorldSync.braking_applies(m.bunny_hop_window + WorldSync.GROUND_GRACE_SEC + 0.01, m), "bhop: host braking floor waits for the hop window")


## PBZ-026 (MOV-05, NET-11): the host pays jumps from its own mirror of the charges: a verified
## contact refills them, the ground jump lapses after coyote time in the air, unpaid jumps (forced
## counters) raise nothing; counter wrap and the first state are handled.
func test_jump_accounting() -> void:
	var b := Balance.active()
	var single := MovementStats.resolve(b)
	var triple := MovementStats.resolve(b, {BalanceIds.Upgrade.JUMP_CHARGES: 2})
	var coyote := 0.12
	var rec := {jump_seen = -1, jumps_left = 1, air_time = 0.0}
	check(WorldSync.account_jumps(rec, 7, true, 0.05, single, coyote) == 0 and rec.jump_seen == 7, "jumps: nothing paid before the counter is known")
	check(WorldSync.account_jumps(rec, 8, false, 0.05, single, coyote) == 1, "jumps: the ground jump is paid")
	check(WorldSync.account_jumps(rec, 9, false, 0.05, single, coyote) == 0, "jumps: a single-jump build has no air jump")
	check(WorldSync.account_jumps(rec, 12, false, 0.05, single, coyote) == 0, "jumps: forced air jumps are not paid")
	check(WorldSync.account_jumps(rec, 13, true, 0.05, single, coyote) == 1, "jumps: a verified contact refills (bunny hop)")
	rec = {jump_seen = 254, jumps_left = 3, air_time = 0.0}
	check(WorldSync.account_jumps(rec, 1, false, 0.05, triple, coyote) == 3 and int(rec.jumps_left) == 0, "jumps: triple build, counter wrap, at most three per state")
	rec = {jump_seen = 5, jumps_left = 3, air_time = 0.0}
	for i in 6:
		WorldSync.account_jumps(rec, 5, false, 0.05, triple, coyote)
	check(int(rec.jumps_left) == 2 and WorldSync.account_jumps(rec, 8, false, 0.05, triple, coyote) == 2,
		"jumps: walking off a ledge lapses the ground jump after coyote time, air jumps remain")
	check(WorldSync.account_jumps(rec, 9, true, 0.05, triple, coyote) == 1 and int(rec.jumps_left) == 2, "jumps: refill to the purchased charges")
	check(not WorldSync.ground_within(null, Vector3.ZERO, 0.6, 0.3), "ground: no space, no ground")


## PBZ-026 (NET-12): the development impairment delays, reorders and drops unreliable messages,
## delays reliable ones in order without loss, stays bounded, and is off unless requested.
func test_net_impairment() -> void:
	var n := NetImpairment.parse("80,30,0.05")
	check(n != null and n.lag_ms == 80 and n.jitter_ms == 30 and is_equal_approx(n.loss, 0.05), "impair: parsed")
	check(NetImpairment.parse("x,1,0") == null and NetImpairment.parse("0,0,0") == null and NetImpairment.parse("1,2") == null, "impair: malformed or empty refused")
	var big := NetImpairment.parse("9000,9000,3")
	check(big.lag_ms == NetImpairment.MAX_LAG_MS and big.jitter_ms == big.lag_ms and is_equal_approx(big.loss, 0.9), "impair: clamped")
	check(NetImpairment.from_command_line() == null, "impair: off without the argument")
	var r := NetImpairment.parse("100,60,0.0")
	var order: Array[int] = []
	for i in 30:
		r.send(func() -> void: order.append(i), true, 1000 + i)
	r.flush(1039)
	check(order.is_empty(), "impair: nothing before the lag minus jitter")
	r.flush(2000)
	var in_order := order.size() == 30
	for i in order.size():
		in_order = in_order and order[i] == i
	check(in_order and r.pending() == 0, "impair: reliable messages arrive in order, none lost")
	var u := NetImpairment.parse("100,60,0.0")
	var seen: Array[int] = []
	for i in 200:
		u.send(func() -> void: seen.append(i), false, 1000)
	u.flush(2000)
	var reordered := false
	for i in range(1, seen.size()):
		reordered = reordered or seen[i] < seen[i - 1]
	check(seen.size() == 200 and reordered, "impair: unreliable delivered, jitter reorders them")
	var lossy := NetImpairment.parse("10,0,0.5")
	var got := [0]
	for i in 1000:
		lossy.send(func() -> void: got[0] += 1, false, 0)
		lossy.send(func() -> void: got[0] += 1000, true, 0)
	lossy.flush(100)
	check(got[0] / 1000 == 1000 and got[0] % 1000 > 400 and got[0] % 1000 < 600 and lossy.dropped == 1000 - got[0] % 1000, "impair: loss only on unreliable (%d of 1000 kept)" % (got[0] % 1000))
	lossy.clear()
	check(lossy.pending() == 0, "impair: cleared")


## PBZ-017 (MOV-05): jump charges per purchased Extra Jump level, sequential tiers, at most three.
func test_jump_charges() -> void:
	var b := Balance.active()
	var counts: Array[int] = []
	for level in [0, 1, 2, 9, -1]:
		counts.append(MovementStats.resolve(b, {BalanceIds.Upgrade.JUMP_CHARGES: level}).jump_charges)
	check(counts == [1, 2, 3, 3, 1], "jump: single, double, triple, never more, hostile level ignored %s" % str(counts))
	var high := MovementStats.resolve(b, {BalanceIds.Upgrade.JUMP_HEIGHT: 4, BalanceIds.Upgrade.JUMP_CHARGES: 2})
	check(high.jump_charges == 3 and high.jump_speed > MovementStats.resolve(b).jump_speed, "jump: air jumps use the purchased jump speed")
	var pc := PlayerCharacter.new()
	check(pc.jump_charges_left() == 1 and pc.air_jumps_left == 0, "jump: a fresh character has the ground jump only")
	pc.free()


## PBZ-177: host lobby match configuration on the wire (hostile values refused, FFA normalization).
func test_match_options_wire() -> void:
	var o := MatchOptions.new()
	check(o.teams() and not o.shared_income and not o.dev_solo and MatchOptions.validate(o.to_wire()) == "", "defaults: teams, individual income")
	o.mode = MatchOptions.Mode.FFA
	o.shared_income = true
	var n := o.normalized()
	check(not n.teams() and not n.shared_income and o.shared_income, "FFA drops shared income without changing the original")
	var back := MatchOptions.from_wire(n.to_wire())
	check(back != null and back.equals(n) and not back.equals(o) and not back.equals(null), "round trip")
	for bad: Variant in [null, [], {}, {m = 2, si = false, ro = 0, ds = false, rs = []}, {m = 0.0, si = false, ro = 0, ds = false, rs = []},
			{m = 0, si = 1, ro = 0, ds = false, rs = []}, {m = 0, si = false, ro = 9, ds = false, rs = []}, {m = 0, si = false, ro = 0, ds = "yes", rs = []},
			{m = -1, si = false, ro = 0, ds = false, rs = []}]:
		check(MatchOptions.validate(bad) != "" and MatchOptions.from_wire(bad) == null, "hostile options refused: %s" % str(bad))
	check(var_to_bytes(o.to_wire()).size() < EOS_PACKET_LIMIT - RPC_HEADROOM, "options fit one EOS packet")
	check(o.describe().begins_with("Free-for-all") and MatchOptions.new().describe().contains("individual income"), "readable description")


## PBZ-177: the host owns the options; two-player start minimum with the development-only solo
## override; options lock during the match; Team/FFA switches the session's group configuration.
func test_match_setup_host() -> void:
	_groups_lobby(["host"])
	MatchSetup._reset_state()
	MatchSetup.developer_mode_override = 0
	var cli := MatchSetup.solo_cli
	MatchSetup.solo_cli = true
	check(StateSync.registry.has(MatchSetup.SECTION), "match_setup section registered")
	var order := StateSync.registry.order()
	check(order.find(MatchSetup.SECTION) > order.find("groups"), "match setup restores after the groups section")
	check(MatchSetup.start_problem().contains("2 players") and Session.game_start_problem() != "", "release: one player cannot start")
	var solo := MatchSetup.options.duplicate_options()
	solo.dev_solo = true
	check(MatchSetup.host_set_options(solo) == "" and MatchSetup.start_problem() != "", "release: the solo option has no effect")
	MatchSetup.developer_mode_override = 1
	check(MatchSetup.start_problem() == "", "developer mode: solo start allowed")
	MatchSetup.host_set_options(MatchOptions.new())
	check(MatchSetup.start_problem() == "" and MatchSetup.solo_allowed(), "developer mode: --solo-start allows it too")
	MatchSetup.solo_cli = false
	check(MatchSetup.start_problem() != "", "developer mode without solo: refused")
	Session._add_roster_entry("p2", 2, "Pat", false)
	Groups._host_reconcile()
	check(MatchSetup.start_problem() == "", "two players may start")
	Session.roster.p2.away = true
	check(MatchSetup.start_problem() != "", "an away player does not count")
	Session.roster.p2.away = false
	# Changing the rules unreadies everyone; FFA turns teams off for this session only.
	Session.roster.host.ready = true
	Session.roster.p2.ready = true
	var ffa := MatchOptions.new()
	ffa.mode = MatchOptions.Mode.FFA
	ffa.shared_income = true
	check(MatchSetup.host_set_options(ffa) == "" and not MatchSetup.options.teams() and not MatchSetup.options.shared_income, "host sets FFA (normalized)")
	check(not Session.roster.host.ready and not Session.roster.p2.ready, "changing the options unreadies everyone")
	check(not Groups.config.teams_enabled and Groups.team_of("p2") == -1 and Groups.start_problem() == "", "FFA: no teams needed")
	check(GroupConfig.from_project().teams_enabled == false, "the session override drives new group configurations")
	check(MatchSetup.host_set_options(null) != "", "missing options refused")
	var shared := MatchOptions.new()
	shared.shared_income = true
	check(MatchSetup.host_set_options(shared) == "" and Groups.config.teams_enabled and Groups.team_of("p2") >= 0 and MatchSetup.options.shared_income,
		"back to teams with shared income: players are placed again")
	# Section capture/restore and locking.
	var saved: Variant = MatchSetup._capture_section({})
	Session.state = Session.State.ACTIVE
	check(MatchSetup.locked() and MatchSetup.host_set_options(ffa) == MatchSetup.LOCKED and MatchSetup.options.teams(), "options locked during the match")
	MatchSetup.options = MatchOptions.new()
	MatchSetup._restore_section(saved, {as_host = false})
	check(not MatchSetup.options.shared_income, "a client ignores snapshot copies")
	MatchSetup._restore_section(saved, {as_host = true})
	check(MatchSetup.options.shared_income and MatchSetup.options.teams(), "a new host adopts the options")
	MatchSetup._restore_section({m = 7}, {as_host = true})
	check(MatchSetup.options.shared_income, "malformed snapshot sections are ignored")
	# Clients: replication and refusal.
	Session.state = Session.State.LOBBY
	Session.is_host = false
	check(MatchSetup.host_set_options(MatchOptions.new()).contains("host"), "clients cannot change the options")
	MatchSetup._replicate_state(ffa.normalized().to_wire())
	check(not MatchSetup.options.teams() and GroupConfig.session_teams_enabled == 0, "a client applies the host's options")
	MatchSetup._replicate_state({m = "x"})
	check(not MatchSetup.options.teams(), "a client ignores malformed replication")
	MatchSetup._replicate_state({m = 0, si = true, ro = 0, ds = false, rs = []})
	check(MatchSetup.options.teams() and MatchSetup.options.shared_income, "a client normalizes and applies")
	MatchSetup._replicate_state({m = 1, si = true, ro = 0, ds = false, rs = []})
	check(not MatchSetup.options.shared_income, "a client normalizes FFA shared income away")
	# Session end resets everything.
	MatchSetup.solo_cli = cli
	MatchSetup.developer_mode_override = -1
	Session._reset_session()
	Session.state = Session.State.MAIN_MENU
	MatchSetup._on_session_state(Session.State.MAIN_MENU)
	Groups._reset()
	check(MatchSetup.options.teams() and GroupConfig.session_teams_enabled == -1 and GroupConfig.from_project().teams_enabled, "session end resets the options")


## PBZ-013 (DEV-04): automated driving and test targets are deterministic, development-gated test
## fixtures, isolated from the game (no game, network or interface code refers to them) and
## excluded from exports.
func test_automation_fixtures() -> void:
	# Deterministic commands, bounded input.
	for pattern in AutoDriver.PATTERNS:
		var same := true
		var bounded := true
		for t in 600:
			var a := AutoDriver.command_at(pattern, 42, t)
			same = same and a == AutoDriver.command_at(pattern, 42, t)
			bounded = bounded and (a.move as Vector2).length() <= 1.0001
		check(same and bounded, "pattern %s: deterministic, move length <= 1" % pattern)
	var differs := false
	for t in 600:
		differs = differs or AutoDriver.command_at("random", 1, t) != AutoDriver.command_at("random", 2, t)
	check(differs, "random pattern depends on the seed")
	check(AutoDriver.command_at("unknown", 1, 5).move == Vector2.ZERO and AutoDriver.command_at("jumps", 0, 48).jump, "unknown pattern idles; jumps jump")
	# Gating: refused without the developer configuration.
	AutoDriver.force_release = true
	var player := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("auto-fixture", true, PlayerConfig.load_default())
	add_child(player)
	check(AutoDriver.attach(player, "square") == null and not player.input.scripted, "release: automated driving refused")
	check(TestTarget.spawn(self, Vector3.ZERO) == null, "release: test targets refused")
	AutoDriver.force_release = false
	check(AutoDriver.attach(player, "nonsense") == null, "unknown pattern refused")
	var driver := AutoDriver.attach(player, "square", 3)
	check(driver != null and player.input.scripted, "developer: driver attached through scripted input")
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(driver.tick >= 1 and player.input.move == AutoDriver.command_at("square", 3, driver.tick - 1).move, "driver feeds the pattern to the input")
	driver.stop()
	player.queue_free()
	# Target: deterministic motion, analytic velocity, head and body shapes on the player layer.
	var target := TestTarget.spawn(self, Vector3(0, 0, -50), TestTarget.Pattern.STRAFE, 2.0, 4.0)
	check(target != null and target.collision_layer == 2, "target on the player layer")
	check(target.position_at(1.0).is_equal_approx(Vector3(2, 0, -50)) and target.position_at(3.0).is_equal_approx(Vector3(-2, 0, -50)), "strafe positions")
	var v := target.velocity_at(0.0)
	var numeric := (target.position_at(0.001) - target.position_at(-0.001)) / 0.002
	check(v.is_equal_approx(numeric) or v.distance_to(numeric) < 0.001, "velocity is the derivative of the position")
	for i in 20:
		await get_tree().physics_frame
	check(target.time > 0.2 and target.position.distance_to(target.position_at(target.time)) < 0.001 and target.position.distance_to(target.origin) > 0.05,
		"strafing target moves on its clock (time %.3f, at %s, expected %s)" % [target.time, target.position, target.position_at(target.time)])
	target.pattern = TestTarget.Pattern.STATIC
	target.time = 0.0
	target.position = target.origin
	target.force_update_transform()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := target.get_world_3d().direct_space_state
	var parts := {}
	for height: float in [0.8, 1.65, 2.5]:
		var query := PhysicsRayQueryParameters3D.create(Vector3(0, height, -45), Vector3(0, height, -55), 2)
		var hit := space.intersect_ray(query)
		parts[height] = target.part_of_shape(int(hit.shape)) if not hit.is_empty() and hit.collider == target else ""
	check(parts[0.8] == "body" and parts[1.65] == "head" and parts[2.5] == "", "ray hits body and head shapes by height: %s" % str(parts))
	target.record_hit("head", Vector3(0, 1.65, -50), Vector3(0, 0, -3), "p1")
	target.record_hit("body", Vector3(0, 0.8, -50))
	check(target.hit_count() == 2 and target.hit_count("head") == 1 and target.hits[0].attacker == "p1", "hits recorded by part")
	target.reset_hits()
	check(target.hit_count() == 0, "hits reset")
	target.queue_free()
	# Isolation: shipped code never refers to the fixtures; the export excludes tests/.
	var offenders := PackedStringArray()
	for root in ["res://game", "res://net", "res://ui", "res://core", "res://world"]:
		if DirAccess.dir_exists_absolute(root):
			_scan_for_fixture_refs(root, offenders)
	check(offenders.is_empty(), "no shipped script refers to test fixtures: %s" % str(offenders))
	var presets := ConfigFile.new()
	check(presets.load("res://export_presets.cfg") == OK and str(presets.get_value("preset.0", "exclude_filter", "")).contains("tests/*"), "export excludes tests/")


func _scan_for_fixture_refs(dir_path: String, offenders: PackedStringArray) -> void:
	for sub in DirAccess.get_directories_at(dir_path):
		_scan_for_fixture_refs(dir_path.path_join(sub), offenders)
	for file in DirAccess.get_files_at(dir_path):
		if file.ends_with(".gd") or file.ends_with(".tscn"):
			var text := FileAccess.get_file_as_string(dir_path.path_join(file))
			for needle in ["AutoDriver", "TestTarget", "tests/fixtures/automation"]:
				if text.contains(needle):
					offenders.append("%s (%s)" % [dir_path.path_join(file), needle])


## Tasks 15-16, 9: reservations on the host (no network needed), the session section and the
## away flag on the wire.
## PBZ-00 initialization: Painting Ball Z application isolation. PBZ temporarily shares the
## inherited MFT EOS product (networking.md "Shared EOS configuration"), so the app ID alone keeps
## PBZ, MFT (app ID "MFT", protocol 5) and O.N.L.Y. ("ONLY", protocol 7) sessions apart: lobby
## bucket, code-derived lobby IDs, join handshake and recovery snapshots.
func test_pbz_application_isolation() -> void:
	check(Product.app_id() == "PBZ", "PBZ application ID")
	check(LobbyCode.lobby_id_for("7K2QP9") == "PBZ7K2QP9", "code lookups use the PBZ lobby-ID prefix")
	check(not LobbyCode.lobby_id_for("7K2QP9").begins_with("MFT") and not LobbyCode.lobby_id_for("7K2QP9").begins_with("ONLY"),
		"a PBZ code lookup can never resolve an MFT or O.N.L.Y. lobby ID")
	var ctx := {excluded = {}, pending = [], roster = {host = {user_id = "host", away = false}}, state = "lobby",
		late_join = false, capacity = 8, peer_id = 5, restoring = false}
	var own := {game = "PBZ", protocol = Product.protocol_version(), app_version = Product.version(), balance = Balance.fingerprint(), user_id = "u2"}
	check(Session.admission(own, "", ctx).reason == "", "PBZ client admitted")
	var mft := {game = "MFT", protocol = 5, app_version = "1.1.0", user_id = "u2"}
	check(Session.admission(mft, "", ctx).reason.contains("different game"), "MFT 1.1.0 client refused despite the same protocol")
	var only := {game = "ONLY", protocol = 7, app_version = "0.0.1", user_id = "u2"}
	check(Session.admission(only, "", ctx).reason.contains("different game"), "O.N.L.Y. client refused")
	var env := SnapshotTransfer.make_envelope({}, {epoch = 0, seq = 1})
	check(SnapshotTransfer.envelope_problem(env) == "", "own snapshot accepted")
	env.game = "MFT"
	check(SnapshotTransfer.envelope_problem(env).contains("another game"), "MFT snapshot rejected")


func test_reservations_and_session_state() -> void:
	Session._reset_session()
	Session.is_host = true
	Session.lobby = {code = "ABCDEF", capacity = 4, late_join = true, name = "T", public = true}
	Session._next_order = 0
	Session._add_roster_entry("host", 1, "Host", true)
	Session._add_roster_entry("p2", 5, "Pat", false)
	Session._add_roster_entry("p3", 6, "Sam", false)
	Session._reserve(Session.roster.p2)
	check(Session.is_away("p2") and Session.peer_for_user("p2") == 0, "reserved entry: away, no peer")
	check(Session.connected_count() == 2 and Session.reserved_count() == 1, "counts")
	check(Session.reservation_left("p2") > Session.reservation_sec() - 2.0, "reservation running")
	check(not Session.connected_roster().has("p2"), "votes ignore reserved players")
	check(Session.all_ready() == false, "nobody ready yet")
	Session.roster.host.ready = true
	Session.roster.p3.ready = true
	check(Session.all_ready(), "reserved players do not block the start")
	var decoded := Session.decode_roster_entry(Session.encode_roster([Session.roster.p2])[0])
	check(decoded.away and not decoded.ready, "away flag on the wire")
	var data: Dictionary = Session._capture_section({})
	check(Session._validate_section(data) == "" and data.reserve.has("p2") and int(data.reserve.p2) > 170000, "session section")
	Session.excluded["gone"] = true
	Session.admin_muted["p3"] = true
	data = Session._capture_section({})
	var text := Session._readmit(Session.roster.p2, 9, {})
	check(not Session.is_away("p2") and Session.peer_for_user("p2") == 9 and Session.reservation_left("p2") < 0, "readmitted")
	check(text.contains("reconnected"), "reconnect message")
	Session._reserve(Session.roster.p3)
	Session._reserve_until.p3 = Time.get_ticks_msec() - 1
	Session._expire_reservations()
	check(not Session.roster.has("p3"), "expired reservation releases the place")
	Session._leaving_peers[9] = "leave"
	Session.excluded.clear()
	Session.admin_muted.clear()
	Session._reserve_until.clear()
	Session._restore_section(data, {as_host = true})
	check(Session.excluded.has("gone") and Session.admin_muted.has("p3") and Session.reservation_left("p2") > 100.0,
		"a new host takes exclusions, mutes and reservation times from the session state")
	var size := SnapshotTransfer.encode(SnapshotTransfer.make_envelope({session = {v = 1, d = data}}, {})).size()
	check(size < 3 * SnapshotTransfer.CHUNK_PAYLOAD, "session snapshot stays small (%d B)" % size)
	Session._reset_session()
	check(Session.roster.is_empty() and Session.epoch == 0 and not Session.recovery.is_active(), "reset")


## Batch 06 fixes with pure logic (BUG_REGISTER.md): chat separators, order bytes, reservation
## ages after a crash migration, the client countdown, a door's swing redraw.
func test_batch06_fixes() -> void:
	check(TextRules.sanitize_chat("a b c", 50) == "a b c", "B06-S06: line separators cannot forge chat lines")
	Session._reset_session()
	Session.is_host = true
	Session._next_order = 0
	Session._add_roster_entry("a", 1, "Ann", true)
	Session._next_order = 256
	Session._add_roster_entry("b", 5, "Bob", false)
	check(int(Session.roster.b.order) & 0xFF != int(Session.roster.a.order) & 0xFF, "B06-V08/W04: order bytes stay unique (%d)" % int(Session.roster.b.order))
	Session._reserve(Session.roster.b)
	var data: Dictionary = Session._capture_section({})
	Session._reserve_until.clear()
	Session._restore_section(data, {as_host = true, received_msec = Time.get_ticks_msec() - 60000})
	var left := Session.reservation_left("b")
	check(left > Session.reservation_sec() - 62.0 and left < Session.reservation_sec() - 58.0,
		"B06-R02: a crash migration counts the snapshot's age (%.1f s left)" % left)
	Session.is_host = false
	Session._restore_section({roster = [], excluded = [], reserve = {b = 10000}}, {received_msec = Time.get_ticks_msec() - 4000})
	left = Session.reservation_left("b")
	check(left > 5.5 and left < 6.5, "B06-S09: the client countdown runs (%.1f s)" % left)
	Session._reset_session()
	var door := Door.new()
	add_child(door)
	door.apply_state({open = true, swing = 1.0})
	for i in 60:
		await get_tree().physics_frame
	var before: Transform3D = door._panel.transform
	door.apply_state({open = true, swing = -1.0})
	for i in 3:
		await get_tree().physics_frame  # an AnimatableBody3D takes its new pose at the physics step
	check(not door._panel.transform.is_equal_approx(before), "B06-W05: a swing change redraws an open door")
	door.queue_free()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var bound := InputEventMouseButton.new()
	bound.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event(&"pause_menu", bound)
	check(click.is_action_pressed(&"pause_menu") and not UIKit.menu_key(click, &"pause_menu"),
		"B06-U03: a mouse button bound to Pause Menu still belongs to the clicked control")
	InputMap.action_erase_event(&"pause_menu", bound)
	var saved_consent: Variant = Settings.get_value("voice", "consent", "")
	var saved_mode: Variant = Settings.get_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	Settings.set_value("voice", "consent", "granted")
	Settings.set_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	Session._reset_session()
	Session._add_roster_entry(Session.local_user_id(), 1, "Me", false)
	Session.roster[Session.local_user_id()].muted = true
	var rec := VoiceRecorder.new()
	check(rec.start() == "The host muted your voice." and not rec.recording, "B06-V01: no recording while muted by the host")
	Session._reset_session()
	Settings.set_value("voice", "consent", saved_consent)
	Settings.set_value("voice", "mode", saved_mode)
	var frames := PackedInt32Array()
	frames.resize(480)
	Voice._preroll = [frames, frames]
	Voice._on_chunk(frames, PackedVector2Array(), -20.0)  # no session: nothing may be sent
	check(Voice._preroll.is_empty(), "B06-V04: blocked audio is never kept for the pre-roll")
	var saved_kb: Variant = Settings.get_value(InputActions.KEYBOARD_SECTION, "move_forward", null)
	Settings.set_value(InputActions.KEYBOARD_SECTION, "move_forward", ["key:0", "junk"])
	check(InputActions.keyboard_bindings(&"move_forward") == InputActions.default_keyboard(&"move_forward"),
		"B06-U10: a damaged saved binding restores the defaults")
	if saved_kb == null:
		Settings.erase_value(InputActions.KEYBOARD_SECTION, "move_forward")
	else:
		Settings.set_value(InputActions.KEYBOARD_SECTION, "move_forward", saved_kb)
	# B06-W11: interaction requests per player are limited (burst, then the refill rate).
	WorldSync._request_budget.erase("rate-test")
	var allowed := 0
	for i in 15:
		if WorldSync._request_allowed("rate-test"):
			allowed += 1
	check(allowed == int(WorldSync.REQUEST_BURST), "B06-W11: a burst of requests is limited (%d of 15)" % allowed)
	await get_tree().create_timer(0.25, true, false, true).timeout
	check(WorldSync._request_allowed("rate-test") and WorldSync._request_allowed("rate-test"), "B06-W11: requests allowed again after a pause")
	WorldSync._request_budget.erase("rate-test")
	# O-01: logs carry a tag, not the lobby code; the code and its lobby ID give the same tag.
	var tag := LobbyCode.log_tag("7K2QP9")
	check(tag == LobbyCode.log_tag(LobbyCode.lobby_id_for("7K2QP9")) and not tag.contains("7K2QP9") and tag.length() == 7
		and tag != LobbyCode.log_tag("7K2QP8"), "O-01: lobby code log tag (%s)" % tag)
	# Task 30: a client's version text reaches the refusal (and the host log) cleaned and short.
	var forged := Session.admission({game = Product.app_id(), protocol = Product.protocol_version() + 1,
		app_version = "9.9\n[host] fake line" + "x".repeat(200)}, "", {})
	check(not str(forged.reason).contains("\n") and str(forged.reason).length() < 200, "Task 30: remote version text is cleaned (%s)" % forged.reason)
	# O-11: the admin section is checked before a new host restores it.
	check(Admin.validate_section({initiator_ago = {}, target_ago = {}, next_vote_id = 3}) == "" and Admin.validate_section([]) != ""
		and Admin.validate_section({initiator_ago = [1, 2]}) != "", "O-11: admin section validator")


## Task 19: the rejoin record holds only code, name, provider and time, and expires.
func test_rejoin_record() -> void:
	RejoinRecord.clear()
	check(RejoinRecord.load_valid().is_empty(), "no record")
	RejoinRecord.save({code = "ABC234", name = "Friday"})
	var record := RejoinRecord.load_valid()
	check(record.get("code", "") == "ABC234" and record.get("name", "") == "Friday", "saved")
	check(RejoinRecord.matches("abc234") and not RejoinRecord.matches("ZZZ999"), "matches by normalized code")
	var cfg := ConfigFile.new()
	cfg.load(Profile.data_dir.path_join(RejoinRecord.FILE))
	check(cfg.get_section_keys("rejoin") == PackedStringArray(["code", "name", "provider", "saved_unix"]), "only minimal fields")
	cfg.set_value("rejoin", "saved_unix", int(Time.get_unix_time_from_system()) - int(Session.reservation_sec()) - 60)
	cfg.save(Profile.data_dir.path_join(RejoinRecord.FILE))
	check(RejoinRecord.load_valid().is_empty(), "expired with the reservation")
	RejoinRecord.clear()


# --- Batch 05: settings, bindings and controllers -----------------------------------------------
# Controller input in these tests is simulated (InputEventJoypad* events): it checks the mapping
# and menu logic, not real hardware (HUMAN TEST REQUIRED with a physical controller).

const BATCH05_CATEGORIES: PackedStringArray = ["gameplay", "camera", "video", "graphics", "audio", "voice", "controls", "keybinds", "controller"]


static func _key(physical: Key) -> InputEventKey:
	var key := InputEventKey.new()
	key.physical_keycode = physical
	key.pressed = true
	return key


static func _action(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


static func _child_of_type(node: Node, script: Script) -> Node:
	for child in node.get_children():
		if child.get_script() == script:
			return child
		var found := _child_of_type(child, script)
		if found:
			return found
	return null


## Task 05/06: nine categories in order; validation, ranges, fallbacks, per-category reset,
## visibility, explicit and automatic saving, Reset All.
func test_settings_registry() -> void:
	Settings.reset_all()
	var ids := PackedStringArray()
	for c in Settings.categories:
		ids.append(str(c.id))
	check(ids == BATCH05_CATEGORIES, "registry: nine categories in order (%s)" % ", ".join(ids))
	for id in Settings._order:
		check(str(Settings.definition(id).category) in BATCH05_CATEGORIES, "registry: %s in a known category" % id)
		check(Settings.get_setting(id) != null, "registry: %s has a value" % id)
	check(Settings.set_setting("camera/fov", 200) == 95, "registry: FOV clamped to its maximum")
	check(Settings.set_setting("camera/fov", "abc") == Settings.default_of("camera/fov"), "registry: invalid value -> default")
	check(Settings.set_setting("gameplay/crouch_mode", "sideways") == "hold", "registry: unknown option -> default")
	Settings.set_setting("gameplay/show_fps", true)
	Settings.set_setting("camera/fov", 80)
	Settings.reset_category("gameplay")
	check(Settings.get_setting("gameplay/show_fps") == false and Settings.get_setting("camera/fov") == 80, "reset: Reset Defaults changes only its category")
	Settings.set_hidden("camera/fov", true)
	check(not Settings.is_visible("camera/fov") and Settings.get_setting("camera/fov") == 80, "visibility: a hidden setting keeps its value")
	Settings.set_hidden("camera/fov", false)
	Settings.set_hidden("controller", true)
	# PBZ-009: the Voice category is hidden by settings_ui/hidden, so eight categories are visible; hiding Controller leaves seven.
	check(Settings.visible_categories().size() == 7 and not Settings.is_visible("controller/left_deadzone"), "visibility: a hidden category leaves the menu")
	Settings.set_hidden("controller", false)
	check(not Settings.is_visible("graphics/texture_quality") and not Settings.is_visible("graphics/anisotropic_filtering")
			and not Settings.is_visible("controller/vibration"), "visibility: extension points hidden in MFT")
	var results := []
	var on_saved := func(ok: bool, explicit: bool) -> void: results.append([ok, explicit])
	Settings.saved.connect(on_saved)
	check(Settings.save_now() and results == [[true, true]], "save: Save Settings reports success")
	Settings.set_setting("gameplay/head_bob", 0.5)
	await get_tree().create_timer(Settings.SAVE_DELAY_SEC + 0.3).timeout
	check(results.size() == 2 and results[1] == [true, false], "save: automatic save after a change (%s)" % str(results))
	Settings.saved.disconnect(on_saved)
	var file := ConfigFile.new()
	check(file.load(Settings.path) == OK and is_equal_approx(float(file.get_value("gameplay", "head_bob", 0.0)), 0.5)
			and int(file.get_value("meta", "version", 0)) == Settings.CONFIG_VERSION, "save: value and file version written")
	Settings.reset_all()
	check(Settings.get_setting("camera/fov") == Settings.default_of("camera/fov") and is_equal_approx(float(Settings.get_setting("gameplay/head_bob")), 1.0),
			"reset all: defaults restored")


## Task 06: files of Batches 01–04 (version 1) are converted, not lost.
func test_settings_migration() -> void:
	var real: ConfigFile = Settings._config
	var old := ConfigFile.new()
	var base := PlayerConfig.load_default().mouse_sensitivity
	old.set_value("controls", "look_sensitivity_x", base * 2.0)
	old.set_value("controls", "push_to_talk", {kind = "key", code = KEY_V})
	old.set_value("camera", "landing_effect", false)
	Settings._config = old
	Settings._migrate()
	Settings._config = real
	Settings._cache.clear()
	check(is_equal_approx(float(old.get_value("controls", "mouse_sensitivity_x", 0.0)), 2.0)
			and not old.has_section_key("controls", "look_sensitivity_x"), "migration: mouse sensitivity becomes a multiplier")
	check(Array(old.get_value("keybinds", "push_to_talk", [])) == ["key:%d" % KEY_V, ""], "migration: push-to-talk key moves to Keybinds")
	check(is_zero_approx(float(old.get_value("gameplay", "screen_shake", 1.0))), "migration: landing effect off -> screen shake 0%")


## Tasks 05/07/08: one window, nine tabs, generic rows edit the registry, Save Settings feedback,
## Reset Defaults per category, Reset All with confirmation, LB/RB and Escape/B.
func test_settings_window() -> void:
	Settings.reset_all()
	var panel := SettingsPanel.new()
	var closes := [0]
	panel.closed.connect(func() -> void: closes[0] += 1)
	add_child(panel)
	await get_tree().process_frame
	check(panel._tabs.size() == 8 and not panel._tabs.has("voice") and panel.current_category == "gameplay", "window: eight tabs (no Voice, PBZ-009), Gameplay first")
	var sizes := {}
	for c in Settings.categories:
		panel.show_category(c.id)
		await get_tree().process_frame
		check(panel._page.get_child_count() > 0, "window: %s page has content" % c.id)
		sizes[panel._window.size] = true
	check(sizes.size() == 1, "window: same size on every page (%s)" % str(sizes.keys()))
	panel.show_category("gameplay")
	(panel._rows["gameplay/show_fps"].control as CheckBox).button_pressed = true
	check(Settings.get_setting("gameplay/show_fps") == true, "window: check box edits the setting")
	panel.show_category("camera")
	(panel._rows["camera/fov"].control as HSlider).value = 90
	check(Settings.get_setting("camera/fov") == 90 and (panel._rows["camera/fov"].value_label as Label).text == "90° vertical", "window: slider edits the setting")
	panel.show_category("graphics")
	var preset: OptionButton = panel._rows["graphics/preset"].control
	var pick := func(option: OptionButton, value: Variant) -> void:
		for i in option.item_count:
			if option.get_item_metadata(i) == value:
				option.select(i)
				option.item_selected.emit(i)
	pick.call(preset, "low")
	check(Settings.get_setting("graphics/shadow_quality") == "low", "window: Quality Preset sets its options")
	pick.call(panel._rows["graphics/shadow_quality"].control, "ultra")
	check(Settings.get_setting("graphics/preset") == "custom" and preset.get_item_metadata(preset.selected) == "custom", "window: changing an option shows Custom")
	panel._save()
	check(panel.feedback_text() == SettingsPanel.SAVED_TEXT, "window: Save Settings confirms success")
	panel._reset_category()
	check(Settings.get_setting("graphics/preset") == "medium" and Settings.get_setting("gameplay/show_fps") == true, "window: Reset Defaults resets Graphics only")
	var dialog_of := func() -> ModalDialog:
		for child in panel.get_children():
			if child is ModalDialog and not child.is_queued_for_deletion():
				return child
		return null
	panel._confirm_reset_all()
	await get_tree().process_frame
	var dialog: ModalDialog = dialog_of.call()
	check(dialog != null, "window: Reset All asks first")
	if dialog:
		dialog._choose("Cancel")
	await get_tree().process_frame
	check(Settings.get_setting("gameplay/show_fps") == true, "window: cancelled Reset All changes nothing")
	panel._confirm_reset_all()
	await get_tree().process_frame
	dialog = dialog_of.call()
	if dialog:
		dialog._choose("Reset All")
	await get_tree().process_frame
	check(Settings.get_setting("gameplay/show_fps") == false and Settings.get_setting("camera/fov") == Settings.default_of("camera/fov"), "window: Reset All resets every category")
	panel.show_category("controls")
	panel._input(_action(&"ui_category_next"))
	check(panel.current_category == "keybinds", "window: RB opens the next category")
	panel._input(_action(&"ui_category_prev"))
	panel._input(_action(&"ui_category_prev"))
	check(panel.current_category == "audio", "window: LB opens the previous category (Voice hidden, PBZ-009)")
	panel._input(_action(&"ui_cancel"))
	check(closes[0] == 1 and panel.is_queued_for_deletion(), "window: Escape/B closes it")
	await get_tree().process_frame


## Tasks 31/32/38: capture, cancel, required/locked rules, conflicts with Replace, wheel refused for
## held actions, controller capture with drift ignored and timeout. Simulated input only.
func test_rebinding() -> void:
	Settings.reset_all()
	var panel := SettingsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	panel.show_category("keybinds")
	await get_tree().process_frame
	var page: BindingsPage = _child_of_type(panel._page, BindingsPage)
	check(page != null and not page.controller, "bind: Keybinds page shown")
	if page == null:
		panel.queue_free()
		return
	var press := func(target: BindingsPage, id: StringName, slot: int, event: InputEvent) -> void:
		target._start_capture(id, slot)
		await get_tree().process_frame
		target._input(event)
	await press.call(page, &"jump", 0, _key(KEY_J))
	check(InputActions.keyboard_bindings(&"jump")[0] == "key:%d" % KEY_J and InputMap.action_has_event(&"jump", InputActions.event_from_code("key:%d" % KEY_J))
			and InputActions.prompt_label(&"jump", false) == "J", "bind: new key applied and shown in prompts")
	await press.call(page, &"jump", 0, _key(KEY_ESCAPE))
	check(InputActions.keyboard_bindings(&"jump")[0] == "key:%d" % KEY_J and not panel.capturing, "bind: Escape cancels")
	var forward := InputActions.keyboard_bindings(&"move_forward")
	await press.call(page, &"move_forward", 0, _key(KEY_DELETE))
	check(InputActions.keyboard_bindings(&"move_forward") == forward, "bind: a required action keeps its only key")
	await press.call(page, &"jump", 0, InputActions.event_from_code(forward[0]).duplicate())
	check(InputActions.keyboard_bindings(&"jump")[0] == "key:%d" % KEY_J and InputActions.keyboard_bindings(&"move_forward") == forward,
			"bind: taking a required action's only key is refused")
	check(page._buttons["pause_menu:0"].disabled, "bind: Escape for the menu is locked")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	await press.call(page, &"crouch", 1, wheel)
	check(InputActions.keyboard_bindings(&"crouch")[1] == "", "bind: held actions refuse the mouse wheel")
	await press.call(page, &"jump", 1, _key(KEY_E))  # Interact's key (PBZ-010: Flashlight retired)
	await get_tree().process_frame
	var dialog: ModalDialog = null
	for child in page.get_children():
		if child is ModalDialog:
			dialog = child
	check(dialog != null and InputActions.keyboard_bindings(&"jump")[1] == "", "bind: a conflict asks before changing anything")
	if dialog:
		dialog._choose("Replace")
	await get_tree().process_frame
	check(InputActions.keyboard_bindings(&"jump")[1] == "key:%d" % KEY_E and InputActions.keyboard_bindings(&"interact")[0] == ""
			and InputActions.prompt_label(&"interact", false) == InputActions.UNBOUND_TEXT, "bind: Replace moves the key")
	panel.show_category("controller")
	await get_tree().process_frame
	var pad: BindingsPage = _child_of_type(panel._page, BindingsPage)
	check(pad != null and pad.controller, "bind: Controller page lists controller bindings")
	if pad:
		var drift := InputEventJoypadMotion.new()
		drift.axis = JOY_AXIS_RIGHT_X
		drift.axis_value = 0.3
		await press.call(pad, &"interact", 0, drift)
		check(pad.is_capturing(), "bind: stick drift is not captured")
		pad._process(BindingsPage.CONTROLLER_TIMEOUT_SEC + 0.1)
		check(not pad.is_capturing() and InputActions.controller_binding(&"interact") == "joybutton:%d" % JOY_BUTTON_X, "bind: controller capture times out unchanged")
		var x := InputEventJoypadButton.new()
		x.button_index = JOY_BUTTON_X
		x.pressed = true
		await press.call(pad, &"jump", 0, x)
		await get_tree().process_frame
		for child in pad.get_children():
			if child is ModalDialog:
				child._choose("Replace")
		await get_tree().process_frame
		check(InputActions.controller_binding(&"jump") == "joybutton:%d" % JOY_BUTTON_X and InputActions.controller_binding(&"interact") == "",
				"bind: controller conflict replaced")
	Settings.reset_all()
	check(InputActions.keyboard_bindings(&"jump")[0] == "key:%d" % KEY_SPACE and InputActions.controller_binding(&"jump") == "joybutton:%d" % JOY_BUTTON_A
			and InputActions.keyboard_bindings(&"interact")[0] == "key:%d" % KEY_E, "bind: Reset All restores default bindings")
	panel.queue_free()
	await get_tree().process_frame


## Tasks 34/37/39: every listed action has a usable controller default (Xbox layout), defaults do
## not conflict, menu buttons exist, stick deadzones follow the settings, prompts follow the device.
func test_controller_defaults() -> void:
	Settings.reset_all()
	for def in InputActions.listed(true):
		check(InputActions.default_controller(def.id) != "", "pad: %s has a controller default" % def.id)
	for def in InputActions.actions:
		var codes := Array(InputActions.default_keyboard(def.id))
		codes.append(InputActions.default_controller(def.id))
		for code: String in codes:
			if code != "":
				check(InputActions.conflicts(def.id, code).is_empty(), "pad: default %s of %s conflicts with %s" % [code, def.id, InputActions.conflicts(def.id, code)])
	check(InputActions.default_controller(&"jump") == "joybutton:%d" % JOY_BUTTON_A and InputActions.default_controller(&"move_forward") == "joyaxis:%d:-" % JOY_AXIS_LEFT_Y
			and InputActions.default_controller(&"pause_menu") == "joybutton:%d" % JOY_BUTTON_START,
			"pad: Xbox layout (A jump, left stick move, Menu pause; RT is free for fire, PBZ-030)")
	for action: StringName in InputActions.MENU_BUTTONS:
		var button := InputEventJoypadButton.new()
		button.button_index = InputActions.MENU_BUTTONS[action]
		button.pressed = true
		check(button.is_action_pressed(action), "pad: %s on its controller button" % action)
	check(is_equal_approx(InputMap.action_get_deadzone(&"move_forward"), float(Settings.get_setting("controller/left_deadzone")))
			and is_equal_approx(InputMap.action_get_deadzone(&"look_up"), float(Settings.get_setting("controller/right_deadzone"))), "pad: stick deadzones from the settings")
	Settings.set_setting("controller/left_deadzone", 0.3)
	check(is_equal_approx(InputMap.action_get_deadzone(&"move_left"), 0.3), "pad: deadzone change applies at once")
	Settings.reset_category("controller")
	check(InputActions.prompt_label(&"interact", false) == "E" and InputActions.prompt_label(&"interact", true) == "X"
			and InputActions.prompt_label(&"interact", true, "playstation") == "Square", "pad: prompts follow the active device")
	var stick := PlayerInput.stick_turn(Vector2(1.0, 0.0), Vector2(180.0, 120.0), 1.0)
	check(is_equal_approx(stick.x, deg_to_rad(180.0)) and is_zero_approx(stick.y), "pad: full stick turns at the configured speed")
	Settings.set_setting("controls/invert_x", true)
	check(PlayerInput.look_inversion() == Vector2(-1.0, 1.0), "pad: one inversion for mouse and controller")
	Settings.reset_category("controls")


## Task 18: display changes are pending until Keep; Revert and the timeout restore them.
func test_display_confirmation() -> void:
	Settings.reset_category("video")
	var stored := func(id: String) -> Variant: return Settings._config.get_value("video", id.get_slice("/", 1), null)
	VideoSettings.request_display_change("video/display_mode", "borderless")
	check(DisplayConfirm.is_open() and Settings.get_setting("video/display_mode") == "borderless" and stored.call("video/display_mode") != "borderless",
			"display: change applied as pending, not stored")
	DisplayConfirm.current().finish(false)
	check(not DisplayConfirm.is_open() and Settings.get_setting("video/display_mode") == "windowed" and not Settings.has_pending(), "display: Revert restores")
	VideoSettings.request_display_change("video/resolution", "1280x720")
	DisplayConfirm.current()._process(VideoSettings.CONFIRM_SECONDS + 0.5)
	check(not DisplayConfirm.is_open() and Settings.get_setting("video/resolution") == VideoSettings.default_resolution(), "display: no answer reverts")
	VideoSettings.request_display_change("video/display_mode", "fullscreen")
	var def: Dictionary = Settings._defs["video/display_mode"]
	var real_apply: Variant = def.get("apply", null)
	var applied := [0]
	def.apply = func(_value: Variant) -> void: applied[0] += 1
	DisplayConfirm.current().finish(true)
	def.apply = real_apply
	check(Settings.get_setting("video/display_mode") == "fullscreen" and stored.call("video/display_mode") == "fullscreen", "display: Keep stores")
	check(applied[0] == 0, "B06-U17: Keep stores without applying the display again (applied %d time(s))" % applied[0])
	Settings.reset_category("video")
	check(VideoSettings.parse_resolution("1280x720") == Vector2i(1280, 720) and VideoSettings.parse_resolution("12x7") == Vector2i.ZERO
			and VideoSettings.parse_resolution("wide") == Vector2i.ZERO, "display: resolution text validated")
	check(Settings.set_setting("video/resolution", "huge") == VideoSettings.default_resolution(), "display: invalid saved resolution -> default")
	Settings.set_setting("video/fps_limit", 60)
	check(Engine.max_fps == 60, "video: FPS limit applied")
	Settings.reset_category("video")
	check(Engine.max_fps == 0, "video: Unlimited by default")
	await get_tree().process_frame


## Tasks 21–23: presets set their options, any change selects the matching preset or Custom, and
## the environment effects (AO, bloom, brightness) follow the settings.
func test_graphics_presets() -> void:
	Settings.reset_category("graphics")
	Settings.set_setting("graphics/preset", "ultra")
	check(Settings.get_setting("graphics/shadow_quality") == "ultra" and get_viewport().msaa_3d == Viewport.MSAA_4X, "graphics: Ultra applied")
	Settings.set_setting("graphics/bloom", false)
	check(Settings.get_setting("graphics/preset") == "custom", "graphics: a changed option selects Custom")
	Settings.set_setting("graphics/bloom", true)
	check(Settings.get_setting("graphics/preset") == "ultra", "graphics: options matching a preset select it again")
	var env := Environment.new()
	GraphicsSettings.apply_environment(env)
	check(env.ssao_enabled and env.glow_enabled, "graphics: AO and bloom on the environment")
	Settings.set_setting("video/brightness", 1.2)
	GraphicsSettings.apply_environment(env)
	check(env.adjustment_enabled and is_equal_approx(env.adjustment_brightness, 1.2), "graphics: brightness on the environment")
	Settings.set_setting("graphics/preset", "low")
	Settings.set_setting("video/brightness", 1.0)
	GraphicsSettings.apply_environment(env)
	check(not env.ssao_enabled and not env.glow_enabled and not env.adjustment_enabled and get_viewport().msaa_3d == Viewport.MSAA_DISABLED,
			"graphics: Low turns the effects off")
	Settings.reset_category("graphics")
	Settings.reset_category("video")
	check(GraphicsSettings.shadow_quality() == "medium" and get_viewport().positional_shadow_atlas_size == 2048, "graphics: Medium default restored")


## Tasks 24/25: volume settings drive the buses, Mute When Unfocused, output device fallback.
func test_audio_settings() -> void:
	Settings.reset_category("audio")
	for entry: Dictionary in AudioManager.VOLUME_SETTINGS:
		check(AudioServer.get_bus_index(entry.bus) != -1 and Settings.has_setting("audio/%s_volume" % str(entry.bus).to_lower()), "audio: %s volume" % entry.bus)
	Settings.set_setting("audio/music_volume", 0.25)
	check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")) - linear_to_db(0.25)) < 0.01, "audio: Music volume on its bus")
	var master := AudioServer.get_bus_index("Master")
	Settings.set_setting("audio/mute_unfocused", true)
	Audio._window_focused = false
	Audio.refresh_focus_mute()
	check(AudioServer.is_bus_mute(master), "audio: muted while unfocused")
	Audio._window_focused = true
	Audio.refresh_focus_mute()
	check(not AudioServer.is_bus_mute(master), "audio: sound returns with focus")
	Settings.set_setting("audio/output_device", "Unplugged headset")
	check(AudioServer.output_device == AudioManager.OUTPUT_DEFAULT and Settings.get_setting("audio/output_device") == "Unplugged headset",
			"audio: missing device falls back to Default, choice kept")
	Settings.reset_category("audio")


## Task 10: FPS/Ping lines are independent, off by default, and never show an unmeasured ping as
## a number.
func test_hud_indicators() -> void:
	Settings.reset_category("gameplay")
	check(MatchHud.indicator_text() == "", "hud: indicators off by default")
	Settings.set_setting("gameplay/show_ping", true)
	check(MatchHud.indicator_text() == "Ping: n/a", "hud: ping unavailable outside a measured session ('%s')" % MatchHud.indicator_text())
	Settings.set_setting("gameplay/show_fps", true)
	var lines := MatchHud.indicator_text().split("\n")
	check(lines.size() == 2 and lines[0].begins_with("FPS: ") and lines[1] == "Ping: n/a", "hud: FPS line then Ping line")
	Settings.set_setting("gameplay/show_ping", false)
	check(MatchHud.indicator_text().begins_with("FPS: ") and not MatchHud.indicator_text().contains("Ping"), "hud: FPS alone")
	Settings.reset_category("gameplay")


# --- v1.1.0: parties, teams and skin colours (docs/features/groups.md) ---------------------------

func _group_config(team_count: int, caps: Array) -> GroupConfig:
	var cfg := GroupConfig.from_project()
	cfg.teams_enabled = true
	cfg.team_count = team_count
	cfg.team_names = PackedStringArray()
	cfg.team_capacities = PackedInt32Array()
	cfg.team_colors = PackedInt32Array()
	for t in team_count:
		cfg.team_names.append("Team %d" % (t + 1))
		cfg.team_capacities.append(int(caps[t]))
		cfg.team_colors.append([1, 0, 2, 3][t % 4])
	cfg.auto_balance = false
	cfg.auto_assign = true
	cfg.manual_selection = true
	cfg.host_assignment = true
	cfg.color_override = false
	cfg.parties_enabled = true
	cfg.party_max_size = 3
	cfg.color_mode = "selectable"
	cfg.allow_duplicate_colors = false
	return cfg


## Pure rules: capacity, balance, party-aware automatic teams, balancing that keeps parties
## together, colours (free, duplicates, team override, neutral modes), leadership order.
func test_group_rules() -> void:
	var cfg := _group_config(2, [2, 2])
	var players := ["a", "b", "c", "d", "e"]
	var teams := {}
	for user in ["a", "b", "c", "d"]:
		teams[user] = GroupRules.auto_team(cfg, teams, players, {}, user, 8)
	check(teams.a == 0 and teams.b == 1 and teams.c == 0 and teams.d == 1, "auto team: smallest team, lowest index first %s" % str(teams))
	check(GroupRules.auto_team(cfg, teams, players, {}, "e", 8) == -1, "auto team: -1 when every team is full")
	check(GroupRules.team_change_problem(cfg, teams, players, "e", 0, 8).contains("full"), "full team refused")
	check(GroupRules.team_change_problem(cfg, teams, players, "a", 5, 8) != "", "unknown team refused")
	check(GroupRules.team_capacity(cfg, 0, 3) == 2 and GroupRules.team_capacity(_group_config(1, [0]), 0, 3) == 3, "capacity 0 = lobby capacity")
	cfg = _group_config(2, [4, 4])
	cfg.auto_balance = true
	teams = {a = 0, b = 0, c = 1}
	players = ["a", "b", "c", "d"]
	check(GroupRules.team_change_problem(cfg, teams, players, "d", 0, 8).contains("balanced"), "balance: joining the bigger team refused")
	check(GroupRules.team_change_problem(cfg, teams, players, "d", 1, 8) == "", "balance: joining the smaller team allowed")
	var parties := {1: {leader = "a", members = ["a", "d"]}}
	cfg.auto_balance = false
	check(GroupRules.party_team(cfg, teams, players, parties, "d", 8) == 0, "party team: the party's team")
	check(GroupRules.auto_team(cfg, teams, players, parties, "d", 8) == 0, "auto team keeps the party together")
	cfg.auto_balance = true
	teams = {a = 0, b = 0, c = 0, d = 0}
	parties = {1: {leader = "a", members = ["a", "b"]}}
	var result := GroupRules.balanced(cfg, teams, players, parties, 8)
	check(result.a == result.b and GroupRules.spread(GroupRules.sizes_after(cfg, result, players, "", -1)) == 0, "balanced: 2/2 with the party together %s" % str(result))
	teams = {a = 0, b = 0, c = 0}
	parties = {1: {leader = "a", members = ["a", "b", "c"]}}
	result = GroupRules.balanced(cfg, teams, ["a", "b", "c"], parties, 8)
	check(GroupRules.spread(GroupRules.sizes_after(cfg, result, ["a", "b", "c"], "", -1)) == 1 and result.a == 0, "balanced: a party is split only when nothing else evens the teams")
	result = GroupRules.balanced(cfg, {a = 0}, ["a", "b", "c"], {}, 8)
	check(int(result.b) >= 0 and int(result.c) >= 0, "balanced: places players without a team")
	var colors := {a = 0}
	check(GroupRules.free_color(cfg, colors, ["a", "b"], "b", 10) == 1, "free colour: first unused")
	check(GroupRules.free_color(cfg, colors, ["a", "b"], "b", 10, 0) == 1, "free colour: a used preference is skipped")
	check(GroupRules.free_color(cfg, colors, ["a", "b"], "b", 10, 4) == 4, "free colour: preference kept")
	check(GroupRules.color_problem(cfg, colors, ["a", "b"], "b", 0, 10) != "", "duplicate colour refused")
	cfg.allow_duplicate_colors = true
	check(GroupRules.color_problem(cfg, colors, ["a", "b"], "b", 0, 10) == "", "duplicate colour allowed when configured")
	check(GroupRules.color_problem(cfg, colors, ["a"], "a", 10, 10) != "", "colour outside the palette refused")
	check(GroupRules.effective_color(cfg, {a = 1}, {a = 4}, "a") == 4, "effective colour: own colour")
	cfg.color_override = true
	check(GroupRules.effective_color(cfg, {a = 1}, {a = 4}, "a") == cfg.team_colors[1], "effective colour: team colour overrides")
	check(GroupRules.effective_color(cfg, {}, {a = 4}, "a") == 4, "effective colour: no team keeps the own colour")
	cfg.color_override = false
	cfg.color_mode = "shades"
	check(GroupRules.effective_color(cfg, {}, {a = 4}, "a") == -1, "shades/uniform: neutral appearance")
	check(GroupRules.next_leader(["a", "b", "c"], "a", func(u: String) -> bool: return u == "c") == "c", "next leader: earliest connected member")
	check(GroupRules.next_leader(["a", "b"], "a", func(_u: String) -> bool: return false) == "b", "next leader: earliest member when nobody is connected")
	check(GroupRules.free_party_id({1: {}, 2: {}}) == 3, "party ids")
	check(SkinPalette.configured().size() == 10 and SkinPalette.configured().color_name(1) == "Blue"
		and SkinPalette.configured().index_of("black") == 9, "default palette: ten named colours")


func _groups_lobby(users: Array) -> void:
	Session._reset_session()
	Groups._reset()
	Session.is_host = true
	Session.state = Session.State.LOBBY
	Session.lobby = {code = "ABCDEF", capacity = 8, late_join = true, name = "T", public = true}
	Session._next_order = 0
	var peer := 1
	for user: String in users:
		Session._add_roster_entry(user, peer, user.capitalize(), peer == 1)
		peer += 1
	Groups.config = _group_config(2, [4, 4])
	Groups._host_reconcile()


## v1.1.0 developer recipes (template_guide.md "Group configuration recipes"): switched-off systems
## behave like MFT 1.0.0 (ready and start without teams, requests refused, global chat only, neutral
## models, no lobby rows); co-operative, team-based and original-look settings work as documented.
func test_group_recipes() -> void:
	var lobby_with := func(teams: bool, parties: bool, color_mode: String) -> void:
		_groups_lobby(["host", "p2", "p3", "p4"])
		Groups._reset()
		var cfg := _group_config(2, [4, 4])
		cfg.teams_enabled = teams
		cfg.parties_enabled = parties
		cfg.color_mode = color_mode
		Groups.config = cfg
		Groups._host_reconcile()
	var g := Groups
	# No party or team system, anonymous (uniform) look.
	lobby_with.call(false, false, "uniform")
	check(g.team_of("p2") < 0 and g.color_of("p2") < 0 and g.skin_color("p2") == null, "off: no team, no colour, neutral model")
	check(g.ready_problem("p2") == "" and g.start_problem() == "", "off: ready and start need no team")
	check(g._host_request("p2", Groups.Op.SET_TEAM, 0, null) != "" and g._host_request("p2", Groups.Op.SET_COLOR, 3, null) != "" \
		and g._host_request("p2", Groups.Op.CREATE_PARTY, null, null) != "" and g._host_request("host", Groups.Op.INVITE, "p2", null) != "" \
		and g._host_request("host", Groups.Op.ASSIGN_TEAM, "p2", 1) != "", "off: team, colour and party requests refused")
	check(g.chat_channels("p2").size() == 1 and g.chat_problem("p2", "team") != "" and g.chat_problem("p2", "party") != "", "off: global chat only")
	var panel := LobbyGroupsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	panel.refresh()
	check(not panel.visible, "off: no group rows in the lobby (panel hidden)")
	Groups.config.parties_enabled = true
	panel.refresh()
	check(panel.visible and panel.get_combined_minimum_size().y < 80.0, "parties only: just the party rows (%.0f px)" % panel.get_combined_minimum_size().y)
	panel.free()
	# Co-operative: no teams, parties and selectable colours.
	lobby_with.call(false, true, "selectable")
	check(g.team_of("p2") < 0 and g.ready_problem("p2") == "" and g.skin_color("p2") is Color, "co-op: no team needed, own colour on the model")
	check(g._host_request("host", Groups.Op.INVITE, "p2", null) == "" and g._host_request("p2", Groups.Op.RESPOND, g.party_of("host"), true) == "" \
		and g.party_of("p2") == g.party_of("host") and g.chat_channels("p2") == (["global", "party"] as Array[String]), "co-op: parties and party chat, no team chat")
	check(g._host_request("host", Groups.Op.INVITE, "p3", null) == "" and g.invites_for("p3").size() == 1 \
		and g._host_request("host", Groups.Op.LEAVE_PARTY, null, null) == "" and g.invites_for("p3").is_empty(), "an inviter leaving the party ends its invitations")
	var full_invites: Array[Dictionary] = []
	for i in Groups.MAX_INVITES:
		full_invites.append({party = 99, target = "x%d" % i, from = "y", expires_msec = Time.get_ticks_msec() + 60000})
	g.invites = full_invites
	check(g._host_request("p3", Groups.Op.INVITE, "p4", null) != "" and g.party_of("p3") == 0, "a refused invitation creates no party")
	g.invites = [] as Array[Dictionary]
	# Team-based: team colours on the models and balancing at the start.
	lobby_with.call(true, true, "selectable")
	g.config.color_override = true
	g.config.auto_balance = true
	check(g.skin_color_index("p2") == g.config.team_colors[g.team_of("p2")] and g.skin_color_index("host") != g.skin_color_index("p2"), "teams: team colour on the model")
	g.teams.erase("p4")
	check(g.start_problem() == "", "teams: balancing places a player without a team at the start")
	g.prepare_start()
	check(g.team_of("p4") >= 0 and absi(g.team_members(0).size() - g.team_members(1).size()) <= 1, "teams: balanced at the start")
	# Original MFT 1.0.0 look.
	lobby_with.call(false, false, "shades")
	check(g.skin_color("p2") == null and not g.config.colors_selectable(), "original look: neutral shades, no colour choice")
	Session._reset_session()
	Groups._reset()


## Host flows: automatic teams and colours, team requests with capacity and ready reset, colour
## requests, parties (create, invite rules, accept/decline, capacity, removal, leader on away),
## chat recipients, lobby-only changes, late joiners, start check, snapshot section round trip.
func test_groups_host() -> void:
	_groups_lobby(["host", "p2", "p3", "p4"])
	var g := Groups
	check(g.team_of("host") == 0 and g.team_of("p2") == 1 and g.team_of("p3") == 0 and g.team_of("p4") == 1, "join: automatic teams")
	var used := {}
	for u in ["host", "p2", "p3", "p4"]:
		used[g.color_of(u)] = true
	check(used.size() == 4 and not used.has(-1), "join: distinct colours")
	Session.roster.p2.ready = true
	check(g._host_request("p2", Groups.Op.SET_TEAM, 0, null) == "" and g.team_of("p2") == 0 and not Session.roster.p2.ready, "team change accepted and unreadies")
	g.config.team_capacities = PackedInt32Array([3, 3])
	check(g._host_request("p4", Groups.Op.SET_TEAM, 0, null).contains("full"), "full team refused")
	check(g._host_request("p4", Groups.Op.SET_TEAM, "0", null) != "" and g._host_request("p4", Groups.Op.SET_TEAM, 9, null) != "", "malformed team values refused")
	g.config.manual_selection = false
	check(g._host_request("p4", Groups.Op.SET_TEAM, 1, null) != "", "manual selection off")
	g.config.manual_selection = true
	var taken := g.color_of("host")
	check(g._host_request("p2", Groups.Op.SET_COLOR, taken, null) != "", "colour of another player refused")
	var free := GroupRules.free_color(g.config, g.colors, g.players(), "p2", 10, 9)
	check(g._host_request("p2", Groups.Op.SET_COLOR, free, null) == "" and g.color_of("p2") == free, "free colour accepted")
	g.config.color_override = true
	check(g._host_request("p2", Groups.Op.SET_COLOR, 8, null).contains("team"), "team colour override blocks own colours")
	check(g.skin_color_index("p2") == g.config.team_colors[g.team_of("p2")] and g.color_label("p2").contains("team colour"), "override shows the team colour")
	g.config.color_override = false
	# Parties
	check(g._host_request("host", Groups.Op.CREATE_PARTY, null, null) == "" and g.is_party_leader("host"), "create party")
	check(g._host_request("host", Groups.Op.CREATE_PARTY, null, null) != "", "one party at a time")
	check(g._host_request("host", Groups.Op.INVITE, "host", null) != "", "cannot invite yourself")
	check(g._host_request("host", Groups.Op.INVITE, "p4", null) == "" and g.invites_for("p4").size() == 1, "invite sent")
	check(g._host_request("host", Groups.Op.INVITE, "p4", null).contains("already"), "duplicate invite refused")
	g.config.auto_assign = true
	check(g._host_request("p4", Groups.Op.RESPOND, g.party_of("host"), true) == "" and g.party_of("p4") == g.party_of("host"), "invite accepted")
	check(g.team_of("p4") == g.team_of("host") or not GroupRules.team_has_space(g.config, g.teams, g.players(), g.team_of("host"), 8, "p4"), "accepting joins the party's team when it has room")
	check(g._host_request("p4", Groups.Op.INVITE, "p2", null).contains("leader"), "only the leader invites")
	check(g._host_request("host", Groups.Op.INVITE, "p3", null) == "", "third member invited")
	check(g._host_request("host", Groups.Op.INVITE, "p2", null).contains("full"), "party capacity counts open invitations")
	check(g._host_request("p3", Groups.Op.RESPOND, g.party_of("host"), false) == "" and g.party_of("p3") == 0 and g.invites.is_empty(), "invite declined")
	check(g._host_request("p3", Groups.Op.RESPOND, g.party_of("host"), true) != "", "a declined invite cannot be accepted")
	check(g._host_request("p4", Groups.Op.REMOVE_MEMBER, "host", null) != "", "members cannot remove others")
	check(g._host_request("host", Groups.Op.REMOVE_MEMBER, "p4", null) == "" and g.party_of("p4") == 0, "leader removes a member")
	check(g._host_request("p3", Groups.Op.INVITE, "p4", null) == "" and g.is_party_leader("p3"), "inviting without a party creates one")
	var p3_party := g.party_of("p3")
	g._host_request("p4", Groups.Op.RESPOND, p3_party, true)
	Session._reserve(Session.roster.p3)
	g._host_reconcile()
	check(g.party_leader(p3_party) == "p4" and g.party_of("p3") == p3_party, "leader away: leadership passes, membership stays")
	check(g.team_of("p3") >= 0 and g.color_of("p3") >= 0, "reserved player keeps team and colour")
	# Chat channels
	var team_mates := g.chat_recipients("host", "team")
	check(team_mates.has("host") and team_mates.all(func(u: String) -> bool: return g.team_of(u) == g.team_of("host")), "team chat: teammates only")
	check(g.chat_recipients("p4", "party") == ["p4"], "party chat: connected members only (p3 is away)")
	check(g.chat_problem("p2", "party") != "" and g.chat_channels("p2") == ["global", "team"], "no party, no party channel")
	g.config.team_chat = false
	check(g.chat_problem("host", "team") != "", "team chat disabled by configuration")
	g.config.team_chat = true
	# Snapshot round trip
	var section: Variant = g._capture_section({})
	check(Groups.validate_section(section) == "", "section valid")
	var before := [g.teams.duplicate(), g.colors.duplicate(), str(g.parties)]
	g.teams.clear()
	g.colors.clear()
	g.parties.clear()
	g._restore_section(section, {as_host = true})
	check(g.teams == before[0] and g.colors == before[1] and str(g.parties) == before[2], "a new host restores teams, colours and parties")
	# Departure, lobby-only changes, late joiners, start check
	Session.roster.erase("p3")
	g._host_reconcile()
	check(not g.teams.has("p3") and g.party_members(p3_party) == ["p4"], "departed player removed from tables")
	# PBZ-073 lifts the inherited lobby-only team rule: in a match only team changes, once it runs
	# (test_team_switch covers the switch itself); parties and colours stay lobby-only.
	Session.state = Session.State.STARTING
	var while_starting: String = g._host_request("p2", Groups.Op.SET_TEAM, 1, null)
	Session.state = Session.State.ACTIVE
	check(while_starting == Groups.SWITCH_NOT_NOW and g._host_request("p2", Groups.Op.CREATE_PARTY, null, null) == Groups.MATCH_PARTIES_ONLY_LOBBY
		and g._host_request("p2", Groups.Op.SET_COLOR, 2, null) == Groups.MATCH_PARTIES_ONLY_LOBBY,
		"in a match: team changes only once it runs; parties and colours only in the lobby")
	g.config.auto_assign = false
	Session._add_roster_entry("late", 9, "Late", false)
	g._host_reconcile()
	check(g.team_of("late") >= 0, "late joiner in a running match gets a team")
	Session.state = Session.State.LOBBY
	Session._add_roster_entry("new", 10, "New", false)
	g._host_reconcile()
	check(g.team_of("new") == -1 and g.ready_problem("new") != "" and g.start_problem() != "", "manual-only lobby: a team is needed to be ready and to start")
	Session._host_set_ready("new", true)
	check(not Session.roster.new.ready, "ready refused without a team")
	Session._reset_session()
	Groups._reset()
	check(Groups.teams.is_empty() and Groups.parties.is_empty(), "reset")


## The groups state packet stays far below the 1170-byte EOS packet with eight players, four
## parties and the maximum of open invitations; malformed packets are rejected.
func test_group_packets() -> void:
	_groups_lobby(["0123456789abcdef0123456789abcd00", "0123456789abcdef0123456789abcd01", "0123456789abcdef0123456789abcd02",
		"0123456789abcdef0123456789abcd03", "0123456789abcdef0123456789abcd04", "0123456789abcdef0123456789abcd05",
		"0123456789abcdef0123456789abcd06", "0123456789abcdef0123456789abcd07"])
	var ids := Groups.players()
	for i in 4:
		Groups.parties[i + 1] = {leader = ids[i * 2], members = [ids[i * 2], ids[i * 2 + 1]]}
	for i in Groups.MAX_INVITES:
		Groups.invites.append({party = (i % 4) + 1, target = ids[(i + 3) % 8], from = ids[(i % 4) * 2], expires_msec = Time.get_ticks_msec() + 30000})
	var packet := Groups.encode_state()
	var size := var_to_bytes(packet).size()
	check(size + RPC_HEADROOM <= 700, "groups state %d bytes" % size)
	check(var_to_bytes(Groups.config.to_wire()).size() + RPC_HEADROOM <= EOS_PACKET_LIMIT, "groups config fits one packet")
	var st := Groups.decode_state(packet)
	check(st.teams == Groups.teams and st.colors == Groups.colors and st.parties.size() == 4 and st.invites.size() == Groups.MAX_INVITES, "state round trip")
	check(str(st.parties[1].leader) == ids[0] and (st.parties[1].members as Array).has(ids[1]), "party leader and members on the wire")
	check(Groups.decode_state({u = ["a"], p = PackedInt32Array(), g = PackedByteArray(), i = PackedByteArray()}).is_empty(), "size mismatch rejected")
	check(Groups.decode_state({u = [1], p = PackedInt32Array([0]), g = PackedByteArray(), i = PackedByteArray()}).is_empty(), "non-string id rejected")
	check(Groups.decode_state("x").is_empty(), "non-dictionary rejected")
	var cfg := GroupConfig.from_wire(Groups.config.to_wire())
	check(cfg != null and cfg.team_count == Groups.config.team_count and cfg.team_names == Groups.config.team_names, "config round trip")
	check(GroupConfig.from_wire({tc = 99, tn = ["x".repeat(80)], tcap = [99], tcol = [99]}).team_count == GroupConfig.MAX_TEAMS, "config values clamped")
	print("  groups state %d bytes for 8 players, 4 parties, %d invitations" % [size, Groups.MAX_INVITES])
	Session._reset_session()
	Groups._reset()


## Skin colours change only the character's own material copies (also when the rig scene shares
## one exported material), restore the neutral look, and PlayerCharacter follows Groups (own colour,
## team override, shades).
func test_skin_colors() -> void:
	var shared := StandardMaterial3D.new()
	shared.albedo_color = Color(0.3, 0.3, 0.3)
	var scene := load("res://game/player/rig/procedural_humanoid_rig.tscn") as PackedScene
	var a := scene.instantiate() as ProceduralHumanoidRig
	var b := scene.instantiate() as ProceduralHumanoidRig
	for rig: ProceduralHumanoidRig in [a, b]:
		rig.top_material = shared
		rig.bottom_material = shared
		add_child(rig)
	var blue := Color(0.13, 0.32, 0.86)
	a.set_skin_color(blue)
	check(CharacterRig.material_color(a._top) == blue and CharacterRig.material_color(a._bottom) == blue, "skin colour on top and bottom")
	check(CharacterRig.material_color(b._top) != blue and CharacterRig.material_color(b._bottom) != blue and shared.albedo_color == Color(0.3, 0.3, 0.3),
		"material isolation: other rigs and the shared resource unchanged")
	check(CharacterRig.material_color(a.skin_material) != blue, "skin (head, hands) keeps its colour by default")
	var colored := 0
	for mesh in a.find_children("*", "MeshInstance3D", true, false):
		if (mesh as MeshInstance3D).material_override == a._top or (mesh as MeshInstance3D).material_override == a._bottom:
			colored += 1
	check(colored >= 9, "torso, arms, pelvis and legs use the instance materials (%d meshes)" % colored)
	a.set_skin_color(null)
	a.set_tint(2)
	var g := ProceduralHumanoidRig.TINTS[2]
	check(CharacterRig.material_color(a._top) == Color(g, g, g) and CharacterRig.material_color(a._bottom) == Color(0.3, 0.3, 0.3), "neutral look restored")
	a.queue_free()
	b.queue_free()
	_groups_lobby(["host", "p2"])
	Groups.colors["p2"] = 1
	var player := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("p2", false)
	add_child(player)
	await get_tree().process_frame
	var rig := player.rig as ProceduralHumanoidRig
	check(CharacterRig.material_color(rig._top) == SkinPalette.configured().color_at(1), "player model shows the chosen colour")
	Groups.config.color_override = true
	Groups.teams["p2"] = 1
	Groups._changed()
	check(CharacterRig.material_color(rig._top) == SkinPalette.configured().color_at(Groups.config.team_colors[1]), "team colour override on the model")
	Groups.config.color_override = false
	Groups.config.color_mode = "shades"
	Groups._changed()
	g = ProceduralHumanoidRig.TINTS[posmod(player.display_order, ProceduralHumanoidRig.TINTS.size())]
	check(CharacterRig.material_color(rig._top) == Color(g, g, g), "shades mode: the original neutral look")
	player.queue_free()
	await get_tree().process_frame
	Session._reset_session()
	Groups._reset()


## Team and party text chat (v1.1.0 Task 10): host validation and delivery, channel commands,
## private lines kept out of the history a joining peer receives.
func test_group_chat() -> void:
	var me := Session.local_user_id()
	_groups_lobby([me, "p2", "p3"])
	Session._chat_times.clear()
	var received: Array[Dictionary] = []
	var listen := func(e: Dictionary) -> void: received.append(e)
	Session.chat_received.connect(listen)
	var other_team := "p2" if Groups.team_of("p2") != Groups.team_of(me) else "p3"
	Session.send_chat("to team", "team")
	check(received.size() == 1 and received[0].channel == "team" and received[0].text == "to team", "team chat reaches the sender's team")
	check(not Groups.chat_recipients(me, "team").has(other_team) and Groups.chat_recipients(me, "team").has(me), "team chat: other team excluded")
	received.clear()
	Session.send_chat("to party", "party")
	check(received.size() == 1 and received[0].kind == "notice" and received[0].text == "You are not in a party.", "party chat refused without a party")
	received.clear()
	Session._host_chat(me, "bad channel", "private")
	Session._host_chat(me, "bad channel", "direct")
	check(received.is_empty(), "unknown channels and \"direct\" are refused")
	Groups.config.team_chat = false
	Session.send_chat("off", "team")
	check(received.size() == 1 and received[0].kind == "notice" and received[0].text == "Team chat is not available.", "disabled team chat refused")
	check(Groups.chat_channels(me) == ["global"], "channels: global only when team chat is off and there is no party")
	Groups.config.team_chat = true
	Session._receive_chat({kind = "player", user_id = "x", name = "X", text = "t", channel = "bogus"})
	check(Session.chat_history[-1].channel == "global", "received entries: unknown channel becomes global")
	Session.info(me, "private line")
	check(Session.chat_history[-1].channel == "direct", "information lines are private (direct)")
	var shared := Session.chat_history.filter(func(e: Dictionary) -> bool: return e.kind != "notice" and e.channel == "global")
	check(not shared.any(func(e: Dictionary) -> bool: return e.channel != "global" or e.text in ["to team", "private line"]), "history for joiners: public lines only")
	check(ChatPanel.parse_command("/t hello", "global") == {channel = "team", text = "hello"}, "command /t")
	check(ChatPanel.parse_command("/P hi there", "global") == {channel = "party", text = "hi there"}, "command /p (any case)")
	check(ChatPanel.parse_command("/team x", "party") == {channel = "party", text = "/team x"}, "no command: current channel")
	check(ChatPanel.channel_prefix({channel = "team"}) == "[Team] " and ChatPanel.channel_prefix({channel = "global"}) == "", "line prefixes")
	Session.chat_received.disconnect(listen)
	Session._reset_session()
	Groups._reset()


## Nameplates (v1.1.0 Task 11): visibility modes, distance look, on-screen size, and a remote
## player's plate in a scene: shown, hidden by a wall, beyond the distance, while away and by
## team mode; follows crouching; reuses the roster name.
func test_nameplates() -> void:
	check(NameplateConfig.mode_allows("all", true, false) and not NameplateConfig.mode_allows("disabled", false, true), "modes: all, disabled")
	check(NameplateConfig.mode_allows("teammates", true, true) and not NameplateConfig.mode_allows("teammates", true, false), "mode teammates")
	check(NameplateConfig.mode_allows("opponents", true, false) and not NameplateConfig.mode_allows("opponents", true, true), "mode opponents")
	check(NameplateConfig.mode_allows("teammates", false, false) and NameplateConfig.mode_allows("opponents", false, false), "team modes without teams act like all")
	var cfg := NameplateConfig.new()
	cfg.max_distance = 20.0
	check(cfg.distance_look(1.0).alpha == 1.0 and is_equal_approx(cfg.distance_look(20.0).scale, cfg.min_scale), "distance: opaque near, smallest at the limit")
	check(is_equal_approx(cfg.distance_look(18.0).alpha, 0.5) and cfg.distance_look(21.0).alpha == 0.0, "distance: fades over the last fifth, hidden beyond")
	cfg.fade = false
	cfg.distance_scaling = false
	check(cfg.distance_look(19.0).alpha == 1.0 and cfg.distance_look(19.0).scale == 1.0, "fade and scaling can be off")
	var base_h := float(ProjectSettings.get_setting("display/window/size/viewport_height", 648))
	var on_screen := Nameplate.FONT_SIZE * Nameplate.pixel_size_for(16.0, 75.0) / tan(deg_to_rad(37.5)) * 1080.0 * 0.5
	check(is_equal_approx(on_screen, 16.0 * 1080.0 / base_h), "size: 16 interface pixels at any window height (%.1f px at 1080 p)" % on_screen)
	check(Nameplate.short_name("x".repeat(40)).length() == TextRules.NAME_MAX_LENGTH and Nameplate.short_name("Ann") == "Ann", "long names are cut")
	var me := Session.local_user_id()
	_groups_lobby([me, "p2", "p3"])
	Groups.teams = {me: 0, "p2": 1, "p3": 0}
	var root := Node3D.new()
	add_child(root)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var player := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("p2", false)
	root.add_child(player)
	player.global_position = Vector3(0, -1.6, -6)
	await get_tree().process_frame
	var plate := player.nameplate
	check(plate != null and plate.text == Groups.display_name("p2"), "remote player has a nameplate with the roster name")
	if plate == null:
		root.queue_free()
		return
	plate.update(0.016, true)
	check(plate.visible and plate.modulate.a > 0.99, "visible in view")
	check(plate.global_position.y > player.global_position.y + 1.6, "above the head")
	var standing := plate.global_position.y
	player.crouch_amount = 1.0
	for i in 3:
		await get_tree().process_frame
	plate.update(0.016, true)
	check(plate.global_position.y < standing - 0.25, "follows crouching (%.2f → %.2f)" % [standing, plate.global_position.y])
	player.crouch_amount = 0.0
	var gray := func(c: Color) -> bool: return is_equal_approx(c.r, c.g) and is_equal_approx(c.g, c.b)
	var own := Nameplate.text_color(Groups.skin_color("p2"))
	check(plate.billboard == BaseMaterial3D.BILLBOARD_ENABLED and plate.fixed_size and Color(plate.modulate, 1.0).is_equal_approx(Color(own, 1.0))
		and gray.call(plate.outline_modulate), "camera-facing, fixed on-screen size, the player's colour on a dark outline")
	# PBZ-028: the text follows the player's effective colour (team colour with the override).
	Groups.config.color_override = true
	Groups.changed.emit()
	var red_team := Groups.palette().color_at(Groups.config.team_colors[1])
	check(Color(plate.modulate, 1.0).is_equal_approx(Color(red_team.lerp(Color.WHITE, Nameplate.TEXT_LIGHTEN), 1.0)) and plate.modulate.a > 0.99,
		"nameplate takes the team colour, opacity kept")
	Groups.config.color_override = false
	Groups.changed.emit()
	check(Nameplate.text_color(null) == Color.WHITE and Nameplate.text_color(Color(0.1, 0.1, 0.1)).get_luminance() > 0.3, "neutral players white, dark colours lightened")
	# Fast running (animated head bob and lean) and a jump: the plate stays above the head and over the character.
	var head := (player.rig as ProceduralHumanoidRig)._head
	for i in 3:
		await get_tree().process_frame
	plate.update(0.016, true)  # settle after the instant stand-up above (real stand-ups take 0.14 s)
	var above := true
	var margin := INF
	player.gait = PlayerCharacter.Gait.WALK
	player.velocity = Vector3(0, 0, -6.5)
	for i in 30:
		player.gait_phase = fmod(player.gait_phase + 0.05, 1.0)
		await get_tree().process_frame
		plate.update(0.016)
		margin = minf(margin, plate.global_position.y - head.global_position.y)
		above = above and plate.global_position.y > head.global_position.y + 0.1
	player.gait = PlayerCharacter.Gait.IDLE
	player.velocity = Vector3.ZERO
	check(above, "stays above the head while running fast (lowest %.2f m above the head joint)" % margin)
	player.global_position = Vector3(1.5, -0.6, -6)  # sideways and a metre up: a jump
	for i in 20:
		await get_tree().process_frame
		plate.update(0.033)
	check(is_equal_approx(plate.global_position.x, player.global_position.x) and plate.global_position.y > head.global_position.y + 0.1, \
		"follows a jump and sideways movement (%.2f above the head)" % (plate.global_position.y - head.global_position.y))
	player.global_position = Vector3(0, -1.6, -6)
	await get_tree().process_frame
	plate.update(0.016, true)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(6, 6, 0.2)
	wall.add_child(shape)
	root.add_child(wall)
	wall.global_position = Vector3(0, 0, -3)
	await get_tree().physics_frame
	await get_tree().physics_frame
	plate.update(0.016, true)
	check(not plate.visible, "hidden behind a wall")
	wall.collision_layer = 8
	await get_tree().physics_frame
	await get_tree().physics_frame
	plate.update(0.016, true)
	check(plate.visible, "interactable-only bodies do not hide it")
	plate.settings = NameplateConfig.from_project()
	plate.settings.occlusion = false
	wall.collision_layer = 1
	await get_tree().physics_frame
	plate.update(0.016, true)
	check(plate.visible, "occlusion can be off")
	plate.settings.occlusion = true
	wall.free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	player.global_position = Vector3(0, -1.6, -40)
	plate.update(0.016, true)
	check(not plate.visible, "hidden beyond the maximum distance")
	player.global_position = Vector3(0, -1.6, -6)
	Session.roster["p2"].away = true
	plate.update(0.016, true)
	check(not plate.visible, "hidden while the player is away")
	Session.roster["p2"].away = false
	plate.settings.visibility = "teammates"
	plate.update(0.016, true)
	check(not plate.visible, "teammates mode hides an opponent")
	Groups.teams["p2"] = 0
	plate.update(0.016, true)
	check(plate.visible, "teammates mode shows a teammate")
	plate.settings.visibility = "opponents"
	plate.update(0.016, true)
	check(not plate.visible, "opponents mode hides a teammate")
	Session.roster["p2"].name = "Renamed"
	Session.roster_changed.emit()
	check(plate.text == "Renamed", "name follows the roster")
	player.is_local = true
	plate.settings.visibility = "all"
	plate.update(0.016, true)
	check(not plate.visible, "the local player's own nameplate is hidden in first person")
	player.is_local = false
	var off := NameplateConfig.new()
	off.enabled = false
	NameplateConfig._current = off
	var plain := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	plain.setup("p3", false)
	root.add_child(plain)
	check(plain.nameplate == null and plain.find_children("*", "Label3D").is_empty(), "disabled: no nameplate node at all")
	NameplateConfig._current = null
	root.queue_free()
	await get_tree().process_frame
	Session._reset_session()
	Groups._reset()


## Display resolutions (v1.1.0 Task 12): generated window sizes and fullscreen resolutions for
## monitors this PC does not have (1440p, 4K, 8K, ultrawide, super-ultrawide, 3:2), labels,
## fallbacks and the 3D render factor.
func test_display_resolutions() -> void:
	var has := func(list: Array, items: Array) -> bool: return items.all(func(i: String) -> bool: return list.has(i))
	var none_above := func(list: Array, desktop: Vector2i) -> bool:
		return list.all(func(t: String) -> bool:
			var s := VideoSettings.parse_resolution(t)
			return s.x <= desktop.x and s.y <= desktop.y)
	var cases := {
		Vector2i(1920, 1080): ["1280x720", "1600x900", "1920x1080"],
		Vector2i(2560, 1440): ["1920x1080", "2560x1440", "2560x1080", "1600x1200"],
		Vector2i(3840, 2160): ["2560x1440", "3840x2160", "3440x1440", "3840x1600", "3840x1080"],
		Vector2i(7680, 4320): ["7680x4320", "5120x2880", "5120x2160", "5120x1440", "7680x2160"],
		Vector2i(3440, 1440): ["3440x1440", "2560x1080", "1920x1080"],
		Vector2i(3840, 1600): ["3840x1600", "3440x1440", "2560x1080"],
		Vector2i(5120, 2160): ["5120x2160", "3840x1600", "3840x2160"],
		Vector2i(5120, 1440): ["5120x1440", "3840x1080", "2560x1440"],
		Vector2i(2880, 1920): ["2880x1920", "2160x1440", "1440x960"],
	}
	for desktop: Vector2i in cases:
		var list := VideoSettings.resolution_choices_for(desktop)
		check(has.call(list, cases[desktop]) and none_above.call(list, desktop), "window sizes for %s (%d offered)" % [desktop, list.size()])
	var sorted := VideoSettings.resolution_choices_for(Vector2i(2560, 1440))
	check(sorted[0] == "1152x648" and sorted[-1] == "2560x1440", "window sizes: smallest first, the monitor size last")
	check(VideoSettings.resolution_choices_for(Vector2i(1920, 1080), ["1500x900"]).has("1500x900"), "a saved custom size is offered")
	check(not VideoSettings.resolution_choices_for(Vector2i(1920, 1080), ["2560x1440"]).has("2560x1440"), "a saved size larger than the monitor is not")
	var full := VideoSettings.fullscreen_choices_for(Vector2i(2560, 1440))
	check(full[0] == "native" and full.has("1920x1080") and full.has("1280x720") and not full.has("1280x1024") and not full.has("2560x1440"),
		"fullscreen 1440p: native, then smaller 16:9 sizes")
	var wide := VideoSettings.fullscreen_choices_for(Vector2i(3440, 1440))
	check(wide.has("2560x1080") and not wide.has("1920x1080"), "fullscreen ultrawide: only ultrawide sizes")
	var superwide := VideoSettings.fullscreen_choices_for(Vector2i(5120, 1440))
	check(superwide.has("3840x1080") and superwide.has("2560x720"), "fullscreen super-ultrawide: 32:9 sizes and fractions")
	check(VideoSettings.fullscreen_choices_for(Vector2i.ZERO) == ["native"], "fullscreen: native only when the monitor is unknown")
	check(VideoSettings.fit_window_size(Vector2i(3840, 2160), Vector2i(1920, 1080)) == Vector2i(1920, 1080), "fallback: 4K window on a 1080p monitor → 1920 × 1080")
	check(VideoSettings.fit_window_size(Vector2i(3440, 1440), Vector2i(1920, 1080)) == Vector2i(1920, 1080), "fallback: no matching shape → largest that fits")
	check(VideoSettings.fit_window_size(Vector2i(1280, 720), Vector2i(1920, 1080)) == Vector2i(1280, 720), "fallback: fitting sizes unchanged")
	check(is_equal_approx(VideoSettings.fullscreen_factor_for("1920x1080", Vector2i(2560, 1440)), 0.75), "render factor 1080p on 1440p = 75 %")
	check(VideoSettings.fullscreen_factor_for("native", Vector2i(2560, 1440)) == 1.0 and VideoSettings.fullscreen_factor_for("3840x2160", Vector2i(2560, 1440)) == 1.0,
		"render factor: native, and a size larger than the monitor → 100 %")
	check(VideoSettings.aspect_name(Vector2i(3440, 1440)) == "21:9" and VideoSettings.aspect_name(Vector2i(5120, 1440)) == "32:9"
		and VideoSettings.aspect_name(Vector2i(2560, 1600)) == "16:10" and VideoSettings.aspect_name(Vector2i(1366, 768)) == "16:9"
		and VideoSettings.aspect_name(Vector2i(1000, 999)) == "", "aspect ratio names")
	check(VideoSettings.parse_resolution("7680x4320") == Vector2i(7680, 4320) and VideoSettings.parse_resolution("639x360") == Vector2i.ZERO, "limits")
	check(Settings.set_setting("video/fullscreen_resolution", "bogus") == "native" and Settings.set_setting("video/fullscreen_resolution", "1920x1080") == "1920x1080",
		"fullscreen resolution validated")
	Settings.set_setting("video/fullscreen_resolution", "native")


## PBZ-027 (CMB-09, UI-06): stickman hit volumes. The head is the largest volume and the volumes
## span the body's height; shots through the head, torso, a thin arm, a shin and a glove classify
## correctly; between the legs and over the head miss; a fast projectile cannot pass through a thin
## limb; the first volume along the path wins; a start inside hits at once; crouching lowers the
## head and leans the torso; the arms follow the aim within their limit; the body transform (yaw,
## position) applies; the same state always gives the same pose; invalid input hits nothing.
func test_stickman_hitboxes() -> void:
	var p := StickmanProportions.load_default()
	var cfg := PlayerConfig.load_default()
	var h := cfg.standing_height
	var ch := cfg.crouch_height
	var stand := StickmanHitboxes.pose(p, Transform3D(), h, ch, 0.0, 0.0)
	var largest := stand.size() == StickmanHitboxes.NAMES.size() and stand.part(0) == StickmanHitboxes.Part.HEAD
	for i in range(1, stand.size()):
		largest = largest and stand.radius[i] < stand.radius[0] and stand.part(i) == StickmanHitboxes.Part.BODY
	check(largest, "hitbox: the head is the largest volume, every other volume is body")
	var top := -INF
	var bottom := INF
	for i in stand.size():
		top = maxf(top, maxf(stand.a[i].y, stand.b[i].y) + stand.radius[i])
		bottom = minf(bottom, minf(stand.a[i].y, stand.b[i].y) - stand.radius[i])
	check(absf(top - h) < 0.001 and absf(bottom) < 0.001, "hitbox: volumes span the ground to the standing height")
	var head_y := h - p.head_radius
	var paint := 0.0087  # a 0.68 calibre paintball's radius
	check(_hit_name(stand, Vector3(0, head_y, -10), Vector3(0, head_y, 10)) == &"head"
		and _hit_name(stand, Vector3(p.head_radius - 0.01, head_y, -10), Vector3(p.head_radius - 0.01, head_y, 10)) == &"head"
		and _hit_name(stand, Vector3(p.head_radius + 0.01, head_y, -10), Vector3(p.head_radius + 0.01, head_y, 10)) == &"",
		"hitbox: head shots follow the head sphere's edge")
	var head_hit := StickmanHitboxes.intersect(stand, Vector3(0, head_y, -10), Vector3(0, head_y, 10))
	check(head_hit.get("part", -1) == StickmanHitboxes.Part.HEAD and (head_hit.normal as Vector3).is_equal_approx(Vector3(0, 0, -1))
		and is_equal_approx(float(head_hit.t), (10.0 - p.head_radius) / 20.0), "hitbox: head hit point, normal and fraction")
	check(_hit_name(stand, Vector3(0, 0.95, 10), Vector3(0, 0.95, -10)) == &"torso", "hitbox: torso from behind")
	check(_hit_name(stand, Vector3(5, 1.0, -0.05), Vector3(-5, 1.0, -0.05), paint) == &"upper_arm_r", "hitbox: thin upper arm from the side")
	check(_hit_name(stand, Vector3(0.1, 0.98 + 0.08 - 0.1, -10), Vector3(0.1, 0.98 + 0.08 - 0.1, 10)) in [&"glove_r", &"forearm_r"],
		"hitbox: hands in front of the torso are hit before it")
	check(_hit_name(stand, Vector3(8.0, 0.3, 0), Vector3(-8.7, 0.3, 0), paint) == &"shin_r", "hitbox: 1000 m/s projectile (16.7 m in one frame) hits a 3.5 cm shin")
	check(_hit_name(stand, Vector3(0, 0.4, -10), Vector3(0, 0.4, 10), paint) == &"" and _hit_name(stand, Vector3(-5, h + 0.02, 0), Vector3(5, h + 0.02, 0)) == &"",
		"hitbox: between the legs and over the head miss")
	check(_hit_name(stand, Vector3(0, 5, 0), Vector3(0, -1, 0)) == &"head" and _hit_name(stand, Vector3(0, 0.3, 0), Vector3(0, 0.3, 0.5)) == &"",
		"hitbox: the first volume along the path wins")
	var inside := StickmanHitboxes.intersect(stand, Vector3(0, head_y, 0), Vector3(0, head_y, -3))
	check(inside.get("name", &"") == &"head" and float(inside.t) == 0.0, "hitbox: a start inside hits at once")
	var crouched := StickmanHitboxes.pose(p, Transform3D(), h, ch, 1.0, 0.0)
	var torso := StickmanHitboxes.torso(p, h, ch, 1.0)
	check(is_equal_approx(crouched.a[0].y, head_y - (h - ch)) and _hit_name(crouched, Vector3(0, head_y, -10), Vector3(0, head_y, 10)) == &""
		and _hit_name(crouched, Vector3(0, head_y - (h - ch), -10), Vector3(0, head_y - (h - ch), 10)) == &"head",
		"hitbox: crouching lowers the head by the crouch drop")
	check(is_equal_approx(torso.x, p.crouch_pelvis_min) and torso.y > 0.1 and is_equal_approx(Vector2(torso.y, torso.z - torso.x).length(), p.torso_length()),
		"hitbox: crouched torso keeps its length and leans forward")
	var up := StickmanHitboxes.pose(p, Transform3D(), h, ch, 0.0, 0.8)
	var limit := StickmanHitboxes.pose(p, Transform3D(), h, ch, 0.0, p.arm_pitch_limit)
	var beyond := StickmanHitboxes.pose(p, Transform3D(), h, ch, 0.0, 3.0)
	check(up.a[4].y > stand.a[4].y + 0.1 and beyond.a[4].is_equal_approx(limit.a[4]) and up.a[0] == stand.a[0], "hitbox: the arms follow the aim pitch up to the limit, the head does not move")
	var moved := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(10, 2, -5))
	var turned := StickmanHitboxes.pose(p, moved, h, ch, 0.0, 0.0)
	check(turned.a[4].is_equal_approx(moved * stand.a[4]) and turned.b[13].is_equal_approx(moved * stand.b[13])
		and _hit_name(turned, Vector3(10, 2 + head_y, -15), Vector3(10, 2 + head_y, 5)) == &"head", "hitbox: body yaw and position apply")
	var again := StickmanHitboxes.pose(p, moved, h, ch, 0.0, 0.0)
	check(again.a == turned.a and again.b == turned.b and again.radius == turned.radius, "hitbox: the same state gives the same pose")
	check(StickmanHitboxes.intersect(stand, Vector3(NAN, 1, 0), Vector3(0, 1, 0)).is_empty() and StickmanHitboxes.intersect(null, Vector3.ZERO, Vector3.ONE).is_empty()
		and StickmanHitboxes.pose(p, Transform3D(), h, ch, 0.0, NAN).a[4] == stand.a[4], "hitbox: invalid input hits nothing")


func _hit_name(pose: StickmanHitboxes.Pose, from: Vector3, to: Vector3, extra: float = 0.0) -> StringName:
	return StickmanHitboxes.intersect(pose, from, to, extra).get("name", &"")


## PBZ-028 (UI-06, GAME.md §17): Painting Ball Z identity: two teams named and coloured after the
## character sheet (Red, Blue), the team colour on the character in team play; the nameplate
## default (all players, 25 m, hidden behind world geometry) and the player's own nameplate setting.
func test_pbz_identity_config() -> void:
	var cfg := GroupConfig.from_project()
	var palette := SkinPalette.configured()
	check(cfg.team_count == 2 and cfg.team_names[0] == "Red Team" and cfg.team_names[1] == "Blue Team"
		and palette.color_name(cfg.team_colors[0]) == "Red" and palette.color_name(cfg.team_colors[1]) == "Blue", "teams: Red Team and Blue Team in their colours")
	check(cfg.color_override and cfg.team_colors_apply(), "teams: the team colour replaces the player's own colour in team play")
	var names := {}
	for i in 8:
		names[palette.color_name(i)] = true
	check(names.has_all(["Red", "Blue", "Green", "Yellow", "Purple", "Pink", "Orange", "Cyan"]), "palette: the character sheet's eight colours for free-for-all")
	var plates := NameplateConfig.from_project()
	check(plates.enabled and NameplateConfig.project_visibility() == "all" and is_equal_approx(plates.max_distance, 25.0) and plates.occlusion,
		"nameplates: all players by default, 25 m, hidden behind world geometry")
	var before: Variant = Settings.get_setting("gameplay/nameplates")
	check(Settings.has_setting("gameplay/nameplates") and Settings.definition("gameplay/nameplates").options == NameplateConfig.MODES, "nameplates: a player setting with every mode")
	Settings.set_setting("gameplay/nameplates", "opponents")
	var chosen := NameplateConfig.current().visibility
	var fresh := NameplateConfig.from_project().visibility
	Settings.set_setting("gameplay/nameplates", before)
	check(chosen == "opponents" and fresh == "opponents" and NameplateConfig.current().visibility == str(before), "nameplates: the player's choice applies at once and on the next load")


## PBZ-029 (EQ-01, GAME.md §7, BALANCE.md §5): the starting loadout and loadouts derived from
## upgrade levels: effective rate = the slower of marker and hopper, capacities, reload duration,
## barrel speed, propellant, tier limits, names, round trip.
func test_loadout() -> void:
	var b := Balance.active()
	var start := Loadout.starting()
	check(is_equal_approx(start.marker_rate(), 1.0) and is_equal_approx(start.fire_rate(), 1.0) and is_equal_approx(start.shot_interval(), 1.0)
		and start.hopper_capacity() == 50 and start.gas_capacity() == 50 and is_equal_approx(start.reload_seconds(), 1.0)
		and is_equal_approx(start.launch_speed(), 24.0) and start.makes_vapor() and not start.electric_feed and not start.feed_limited(),
		"loadout: starting marker 1/s, gravity hopper 50, CO2 50, 1 s reload, stock barrel 24 m/s")
	check(start.marker_name() == "Starter" and start.feed_name() == "Gravity-fed" and start.propellant_name() == "CO2" and start.barrel_name() == "Stock"
		and start.describe().contains("Starter marker") and start.to_levels().is_empty(), "loadout: starting names and empty levels")
	var fast := Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: 6})
	check(is_equal_approx(fast.marker_rate(), 20.0) and is_equal_approx(fast.fire_rate(), b.gravity_feed_rate) and fast.feed_limited(),
		"loadout: a 20/s marker on a gravity hopper fires at the feed rate (bottleneck)")
	var full := Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1, BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: 2, BalanceIds.Upgrade.COMPRESSED_AIR: 1, BalanceIds.Upgrade.BARREL_TIER: 4, BalanceIds.Upgrade.RELOAD_SPEED: 4})
	check(is_equal_approx(full.fire_rate(), 20.0) and not full.feed_limited() and is_equal_approx(full.shot_interval(), 0.05) and full.hopper_capacity() == 200
		and full.gas_capacity() == 200 and is_equal_approx(full.launch_speed(), 60.0) and not full.makes_vapor() and full.reload_seconds() < 2.0
		and is_equal_approx(full.reload_seconds(), b.reload_seconds_at(2, 4)), "loadout: fully upgraded equipment")
	check(Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: 3}).fire_rate() == b.gravity_feed_rate and is_equal_approx(Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: 3, BalanceIds.Upgrade.ELECTRIC_FEED: 1}).fire_rate(), 8.0)
		and is_equal_approx(Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: 2}).fire_rate(), 5.0), "loadout: effective rate = min(marker, feed)")
	var wild := Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: 99, BalanceIds.Upgrade.BARREL_TIER: -3, BalanceIds.Upgrade.HOPPER_CAPACITY: 2.0, BalanceIds.Upgrade.GAS_CAPACITY: "x", BalanceIds.Upgrade.RELOAD_SPEED: 1000000})
	check(wild.marker_tier == 6 and wild.barrel_tier == 0 and wild.hopper_tier == 2 and wild.gas_tier == 0 and wild.reload_level == 4,
		"loadout: tiers limited to the tables, invalid values count as 0")
	var again := Loadout.from_levels(full.to_levels())
	check(again.to_levels() == full.to_levels() and again.describe() == full.describe(), "loadout: levels round trip")


## PBZ-029: the replicated build store: sanitizing (known ids, caps, uncapped limit, zeros dropped),
## the wire encoding, the recovery section, host-only changes and the changed signal.
func test_builds() -> void:
	var clean := Builds.sanitize({BalanceIds.Upgrade.MARKER_TIER: 9, BalanceIds.Upgrade.MOVE_SPEED: 3000000000.0, BalanceIds.Upgrade.JUMP_CHARGES: -2, 999: 4, "x": 1, BalanceIds.Upgrade.BARREL_TIER: 0, BalanceIds.Upgrade.DODGE_CHARGES: 1.7})
	check(clean == {int(BalanceIds.Upgrade.MARKER_TIER): 6, int(BalanceIds.Upgrade.MOVE_SPEED): Builds.MAX_STORED_LEVEL, int(BalanceIds.Upgrade.DODGE_CHARGES): 1}, "builds: sanitized levels %s" % str(clean))
	var packed := Builds.encode(clean)
	check(packed.size() == 6 and Builds.decode(packed) == clean and Builds.decode(PackedInt32Array([1, 2, 3])).is_empty() and Builds.decode("junk").is_empty(),
		"builds: encoding round trip, malformed data refused")
	check(Builds.validate_section({"a": packed}) == "" and Builds.validate_section({"a": [1, 2]}) != "" and Builds.validate_section({1: packed}) != "" and Builds.validate_section([]) != "",
		"builds: section validation")
	var events: Array[String] = []
	var record := func(u: String) -> void: events.append(u)
	Builds.changed.connect(record)
	Session._reset_session()
	Builds.reset()
	events.clear()
	check(not Builds.set_levels("p1", {BalanceIds.Upgrade.MARKER_TIER: 2}) and Builds.levels_of("p1").is_empty(), "builds: only the host changes builds")
	Session.is_host = true
	check(Builds.set_levels("p1", {BalanceIds.Upgrade.MARKER_TIER: 2, BalanceIds.Upgrade.JUMP_CHARGES: 1}) and Builds.loadout("p1").marker_tier == 2 and Builds.level_of("p1", BalanceIds.Upgrade.JUMP_CHARGES) == 1
		and events.size() == 1 and events[0] == "p1", "builds: host change applies and signals once")
	check(Builds.set_levels("p1", {BalanceIds.Upgrade.MARKER_TIER: 2, BalanceIds.Upgrade.JUMP_CHARGES: 1}) and events.size() == 1, "builds: an identical build signals nothing")
	var section: Variant = Builds._capture_section({})
	Builds.reset()
	check(Builds.levels_of("p1").is_empty() and Builds.loadout("p1").marker_tier == 0, "builds: reset returns everyone to the starting loadout")
	Builds._restore_section(section, {})
	check(Builds.levels_of("p1").is_empty(), "builds: clients ignore snapshot copies (replication is newer)")
	# PBZ-113: the replica is never older than a snapshot (build changes are sent at once; snapshot
	# chunks follow on the same ordered channel): a purchase received after the capture is kept.
	Builds.levels["p1"] = {BalanceIds.Upgrade.MARKER_TIER: 3, BalanceIds.Upgrade.JUMP_CHARGES: 1}
	Builds._restore_section(section, {as_host = true})
	check(Builds.loadout("p1").marker_tier == 3 and Builds.level_of("p1", BalanceIds.Upgrade.JUMP_CHARGES) == 1,
		"builds: the new host keeps its replica over an older snapshot (a purchase after the capture survives)")
	check(Builds.set_levels("p1", {}) and Builds.levels_of("p1").is_empty() and not Builds.levels.has("p1"), "builds: an empty build is the starting build")
	# PBZ-052: a match launch (start or restart) returns everyone to the starting build, on the host only.
	Builds.set_levels("p1", {BalanceIds.Upgrade.MARKER_TIER: 3})
	Builds.set_levels("p2", {BalanceIds.Upgrade.JUMP_CHARGES: 1})
	var was_state := Session.state
	Session.state = Session.State.STARTING
	Session.is_host = false
	Builds._on_state(Session.State.STARTING)
	var client_kept := Builds.levels.size() == 2
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Builds._on_state(Session.State.ACTIVE)
	var active_kept := Builds.levels.size() == 2
	Session.state = Session.State.STARTING
	events.clear()
	Builds._on_state(Session.State.STARTING)
	check(client_kept and active_kept and Builds.levels.is_empty() and events.size() == 2 and Builds.loadout("p1").marker_tier == 0
		and Builds.host_reset_all() == 0, "builds: a match launch starts everyone from the starting build (host only, once per launch)")
	Session.state = was_state
	Builds.changed.disconnect(record)
	Builds.reset()
	Session._reset_session()


## PBZ-030 (EQ-02): fire binding: left mouse and right trigger, held (automatic), listed with
## Combat, no conflicting gameplay binding, held fire waits for a release when gameplay resumes.
func test_fire_input() -> void:
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	check(InputMap.has_action(&"fire") and InputMap.action_has_event(&"fire", mouse)
		and InputActions.controller_binding(&"fire") == "joyaxis:%d:+" % JOY_AXIS_TRIGGER_RIGHT, "fire: left mouse and right trigger by default")
	check(str(InputActions.find(&"fire").get("group", "")) == "Combat" and bool(InputActions.find(&"fire").get("hold", false)),
		"fire: listed with Combat, held action")
	check(InputActions.conflicts(&"fire", "mouse:%d" % MOUSE_BUTTON_LEFT).is_empty()
		and InputActions.conflicts(&"fire", "joyaxis:%d:+" % JOY_AXIS_TRIGGER_RIGHT).is_empty(), "fire: no conflicting gameplay binding")
	check(PlayerInput.RESUME_HELD_ACTIONS.has("fire"), "fire: a held fire input waits for a release when gameplay resumes")
	var input := PlayerInput.new()
	input.fire = true
	input.poll()
	check(not input.fire, "fire: nothing fires while gameplay input is blocked")


## PBZ-030: the client's estimate of the host clock from heartbeat pings and round trips.
func test_host_clock() -> void:
	var clock := HostClock.new()
	check(not clock.is_ready() and is_nan(clock.host_msec(1000.0)), "host clock: unknown before the first ping")
	# Host clock = local + 5000; one-way delays 40, 25 (fastest), 70 ms; round trips 80, 50, 140 ms.
	clock.add_ping(10000.0, 5040.0)
	check(clock.is_ready() and is_equal_approx(clock.offset(), 4960.0), "host clock: ready after one ping (offset low by the delay)")
	clock.add_ping(11000.0, 6025.0)
	clock.add_ping(12000.0, 7070.0)
	clock.add_round_trip(80.0)
	clock.add_round_trip(50.0)
	clock.add_round_trip(140.0)
	check(is_equal_approx(clock.offset(), 5000.0) and is_equal_approx(clock.host_msec(8000.0), 13000.0),
		"host clock: fastest ping + half the smallest round trip = exact offset")
	clock.add_ping(NAN, 1.0)
	clock.add_round_trip(-5.0)
	clock.add_round_trip(INF)
	check(is_equal_approx(clock.offset(), 5000.0), "host clock: invalid samples ignored")
	for i in HostClock.WINDOW:
		clock.add_ping(20000.0 + i * 1000.0, 15100.0 + i * 1000.0)  # the clock moved: +4900, 100 ms paths
	check(is_equal_approx(clock.offset(), 4925.0), "host clock: old samples leave the window (follows drift)")
	clock.reset()
	check(not clock.is_ready(), "host clock: reset with a new host")


## PBZ-030 (EQ-02): the automatic trigger: exact interval while held at any frame rate, first press
## at once, tapping never faster than holding, bounded catch-up after a hitch, clock changes.
func test_marker_trigger() -> void:
	for case: Array in [[1000.0, 60.0], [200.0, 60.0], [50.0, 60.0], [50.0, 15.0], [125.0, 144.0], [1000.0 / 3.0, 60.0]]:
		var interval: float = case[0]
		var frame := 1000.0 / float(case[1])
		var trigger := MarkerTrigger.new()
		var stamps: Array[float] = []
		var t := 1000.0
		while t <= 1000.0 + 3000.0:
			stamps.append_array(trigger.update(t, true, interval))
			t += frame
		var spacing_ok := true
		for i in range(1, stamps.size()):
			spacing_ok = spacing_ok and is_equal_approx(stamps[i] - stamps[i - 1], interval)
		var expected := floori(3000.0 / interval) + 1
		check(stamps[0] == 1000.0 and spacing_ok and absi(stamps.size() - expected) <= 1,
			"trigger: %.1f ms at %.0f fps: %d shots (expected %d), exact spacing" % [interval, case[1], stamps.size(), expected])
	var tap := MarkerTrigger.new()
	var taps: Array[float] = []
	var now := 0.0
	while now < 3000.0:
		taps.append_array(tap.update(now, fmod(now, 250.0) < 100.0, 1000.0))  # pressed 100 ms of every 250 ms
		now += 1000.0 / 60.0
	var tap_ok := taps.size() <= 3
	for i in range(1, taps.size()):
		tap_ok = tap_ok and taps[i] - taps[i - 1] >= 1000.0 - 0.001
	check(taps.size() >= 2 and tap_ok, "trigger: tapping is never faster than holding (%d shots)" % taps.size())
	var hitch := MarkerTrigger.new()
	hitch.update(0.0, true, 50.0)
	var burst := hitch.update(1000.0, true, 50.0)  # one-second frame
	check(burst.size() == 3 and burst[0] == 900.0, "trigger: after a hitch only %.0f ms of shots are fired (%d)" % [MarkerTrigger.CATCH_UP_MS, burst.size()])
	var jump := MarkerTrigger.new()
	jump.update(100000.0, true, 1000.0)
	var after := jump.update(5000.0, true, 1000.0)  # the host clock moved back (new host)
	var later := jump.update(6000.0, true, 1000.0)
	check(after.is_empty() and later.size() == 1 and later[0] == 6000.0, "trigger: a schedule left in the future is pulled back")
	check(jump.update(7000.0, false, 1000.0).is_empty() and jump.update(NAN, true, 1000.0).is_empty() and jump.update(8000.0, true, 0.0).is_empty(),
		"trigger: nothing while released, without a clock or an interval")


## PBZ-030 (EQ-02): the host's shot timing check: order, clock window, spacing; refused shots use
## their sequence number; no stamp sequence can beat the rate.
func test_shot_clock() -> void:
	var c := ShotClock.new()
	var R := ShotClock.Refusal
	check(c.check(1, 10000.0, 10050.0, 50.0, 1000.0, 150.0) == R.OK, "shot clock: first shot")
	c.accept(1, 10000.0)
	check(c.check(2, 10050.0, 10120.0, 50.0, 1000.0, 150.0) == R.OK and c.check(2, 10049.0, 10120.0, 50.0, 1000.0, 150.0) == R.OK
		and c.check(2, 10048.0, 10120.0, 50.0, 1000.0, 150.0) == R.TOO_FAST, "shot clock: one interval apart (1 ms rounding tolerance)")
	check(c.check(1, 10100.0, 10120.0, 50.0, 1000.0, 150.0) == R.REPEATED, "shot clock: an old sequence number")
	check(c.check(2, 10400.0, 10120.0, 50.0, 1000.0, 150.0) == R.AHEAD and c.check(2, NAN, 10120.0, 50.0, 1000.0, 150.0) == R.AHEAD,
		"shot clock: stamped ahead of the host clock")
	check(c.check(2, 9000.0, 11000.0, 50.0, 1000.0, 150.0) == R.TOO_OLD, "shot clock: older than the allowed delay")
	c.refuse(5)
	check(c.last_seq == 5 and c.refused == 1 and c.check(5, 10200.0, 10220.0, 50.0, 1000.0, 150.0) == R.REPEATED, "shot clock: a refused number is used")
	# Legitimate fire under jitter and a 600 ms stall: arrival order and gaps do not matter.
	var legit := ShotClock.new()
	var all_ok := true
	for i in 40:
		var stamp := 20000.0 + 50.0 * i
		var arrival := stamp + 40.0 + float((i * 37) % 30) + (600.0 if i >= 20 and i < 30 else 0.0)
		var reason := legit.check(i + 1, stamp, arrival, 50.0, 1000.0, 150.0)
		all_ok = all_ok and reason == R.OK
		legit.accept(i + 1, stamp)
	check(all_ok and legit.accepted == 40, "shot clock: jitter and a stall never refuse legitimate shots")
	# A cheater: 100 requests at once, stamps as early as the window allows.
	var cheat := ShotClock.new()
	var now := 50000.0
	for i in 100:
		var stamp := now - 1000.0 + 10.0 * i
		if cheat.check(i + 1, stamp, now, 50.0, 1000.0, 150.0) == R.OK:
			cheat.accept(i + 1, stamp)
		else:
			cheat.refuse(i + 1)
	check(cheat.accepted <= floori((1000.0 + 150.0) / 50.0) + 1, "shot clock: no stamp sequence beats the rate (%d accepted)" % cheat.accepted)
	# PBZ-033: a non-shot event (reload) shares the numbers and the window, not the spacing.
	var ev := ShotClock.new()
	ev.accept(1, 1000.0)
	check(ev.check_event(2, 1010.0, 1050.0, 1000.0, 150.0) == R.OK and ev.check(2, 1010.0, 1050.0, 50.0, 1000.0, 150.0) == R.TOO_FAST,
		"shot clock: a non-shot event has no spacing rule")
	ev.note_event(2)
	check(ev.last_seq == 2 and ev.accepted == 1 and ev.check(2, 1060.0, 1070.0, 50.0, 1000.0, 150.0) == R.REPEATED
		and ev.check(3, 1060.0, 1070.0, 50.0, 1000.0, 150.0) == R.OK, "shot clock: an event uses its number, shots continue after it")
	check(ev.check_event(3, 3000.0, 1070.0, 1000.0, 150.0) == R.AHEAD and ev.check_event(3, -500.0, 1070.0, 1000.0, 150.0) == R.TOO_OLD,
		"shot clock: events keep the clock window")
	check(ShotClock.refusal_text(R.TOO_FAST) != "unknown" and ShotClock.refusal_text(99) == "unknown"
		and ShotClock.REFUSAL_TEXT.size() == R.size(), "shot clock: refusal texts")


## PBZ-030: the host refuses shots of players who are not in play; floods and malformed requests
## never reach the clock; the markers section validates and resets.
func test_markers_host() -> void:
	Session._reset_session()
	Session.is_host = true
	check(Markers.host_fire("ghost", 2, 1, 1000, Vector3.ZERO, Vector3.FORWARD) == ShotClock.Refusal.NOT_PLAYING,
		"markers: a player without a character is not in play")
	check(Markers.clock_of("ghost") != null and Markers.clock_of("ghost").refused == 1, "markers: the refusal used the sequence number")
	check(not Markers.host_reload("ghost", 2, 2, 1000) and Markers.clock_of("ghost").last_seq == 2 and Markers.clock_of("ghost").refused == 1,
		"markers: a reload request of a player not in play starts nothing and uses its number")
	var old := Markers.clock_of("ghost")
	check(Markers._clock_for("ghost", 3) != old and Markers.clock_of("ghost").refused == 0, "markers: another connection starts a fresh shot clock")
	check(Markers._validate_state({shots = {"p1": 3}}) == "" and Markers._validate_state({shots = {"p1": -1}}) != ""
		and Markers._validate_state({shots = {"": 1}}) != "" and Markers._validate_state([]) != "", "markers: section validation")
	Markers._restore_state({shots = {"p1": 7}}, true)
	check(int(Markers.shots.get("p1", 0)) == 7 and Markers.clock_of("ghost") == null, "markers: the new host restores the counts, fresh clocks")
	Markers._reset_state()
	check(Markers.shots.is_empty() and Markers.local_fired == 0, "markers: reset")
	Session._reset_session()


## PBZ-031 (EQ-02, EQ-03): every marker tier with both feeds and every capacity: the effective
## rate is the slower component, the feed ceiling applies independently of capacity, and holding
## fire empties exactly the hopper at that rate.
func test_hopper_combinations() -> void:
	var b := Balance.active()
	var all_ok := true
	var detail := ""
	for tier in b.marker_rates.size():
		for electric in [0, 1]:
			for capacity_tier in b.hopper_capacities.size():
				var l := Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: tier, BalanceIds.Upgrade.ELECTRIC_FEED: electric,
					BalanceIds.Upgrade.HOPPER_CAPACITY: capacity_tier, BalanceIds.Upgrade.GAS_CAPACITY: capacity_tier})  # tank as large: the hopper decides
				var feed := b.electric_feed_rate if electric == 1 else b.gravity_feed_rate
				var rate := minf(b.marker_rates[tier], feed)
				var ok := is_equal_approx(l.fire_rate(), rate) and l.feed_limited() == (feed < b.marker_rates[tier]) \
					and l.hopper_capacity() == b.hopper_capacities[capacity_tier]
				# Hold fire until the hopper is empty (30 frames/s: several shots per frame at 20/s).
				var trigger := MarkerTrigger.new()
				var ammo := MarkerAmmo.full(l)
				var stamps: Array[float] = []
				var t := 0.0
				while ammo.can_fire() and t < 300000.0:
					for stamp in trigger.update(t, true, l.shot_interval() * 1000.0):
						if not ammo.spend():
							break
						stamps.append(stamp)
					t += 1000.0 / 30.0
				var span := stamps[-1] - stamps[0]
				ok = ok and stamps.size() == l.hopper_capacity() and is_equal_approx(span, (stamps.size() - 1) * l.shot_interval() * 1000.0)
				if not ok and detail == "":
					detail = "tier %d electric %d capacity %d: rate %.2f, %d shots" % [tier, electric, capacity_tier, l.fire_rate(), stamps.size()]
				all_ok = all_ok and ok
	check(all_ok, "hopper: %d combinations, rate = min(marker, feed), capacity emptied exactly %s" % [
		b.marker_rates.size() * 2 * b.hopper_capacities.size(), detail])


## PBZ-031/PBZ-032 (EQ-03, EQ-06): the ammunition model (fill, one paintball and one gas per shot,
## no shot without either, wire format) and the owner's prediction: authoritative state at the
## acknowledged event plus a replay of the later ones; refills are not corrections; stale
## versions ignored; malformed data refused.
func test_marker_ammo() -> void:
	var l := Loadout.from_levels({BalanceIds.Upgrade.HOPPER_CAPACITY: 1, BalanceIds.Upgrade.GAS_CAPACITY: 2})
	var ammo := MarkerAmmo.full(l)
	check(ammo.paint == 100 and ammo.capacity == 100 and ammo.gas == 200 and ammo.gas_capacity == 200 and ammo.can_fire(),
		"ammo: a full 100 hopper and 200 tank")
	for i in 100:
		ammo.spend()
	check(ammo.paint == 0 and ammo.gas == 100 and ammo.lack() == MarkerAmmo.Lack.PAINT and not ammo.spend() and ammo.gas == 100,
		"ammo: one paintball and one gas per shot; an empty hopper cannot fire and spends no gas")
	var tank := MarkerAmmo.full(Loadout.from_levels({BalanceIds.Upgrade.HOPPER_CAPACITY: 2}))
	for i in 60:
		tank.spend()
	check(tank.paint == 150 and tank.gas == 0 and tank.lack() == MarkerAmmo.Lack.GAS and not tank.spend() and tank.paint == 150,
		"ammo: an empty tank cannot fire and spends no paintball (50 shots)")
	for gas_tier in 3:
		var t := MarkerAmmo.full(Loadout.from_levels({BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: gas_tier}))
		var n := 0
		while t.spend():
			n += 1
		check(n == [50, 100, 200][gas_tier], "ammo: a %d-shot tank fires %d shots" % [[50, 100, 200][gas_tier], n])
	ammo.fill(Loadout.starting())
	check(ammo.to_wire() == PackedInt64Array([50, 50, 50, 50, -1, MarkerAmmo.NO_FILL]), "ammo: fill follows the build (hopper and tank)")
	check(MarkerAmmo.from_wire(ammo.to_wire()).equals(ammo) and MarkerAmmo.from_wire(PackedInt64Array([51, 50, 1, 50, -1, MarkerAmmo.NO_FILL])) == null
		and MarkerAmmo.from_wire(PackedInt64Array([1, 50, 51, 50, -1, MarkerAmmo.NO_FILL])) == null and MarkerAmmo.from_wire(PackedInt64Array([-1, 50, 1, 50, -1, MarkerAmmo.NO_FILL])) == null
		and MarkerAmmo.from_wire([1, 2, 1, 2]) == null and MarkerAmmo.from_wire(PackedInt64Array([1, 2])) == null,
		"ammo: wire round trip, malformed data refused")
	Session._reset_session()
	Markers._reset_ammo()
	Markers.local_ammo = MarkerAmmo.full(Loadout.starting())
	# Five shots predicted (seq 1..5); the host processed three of them.
	for seq in range(1, 6):
		Markers.local_ammo.spend()
		Markers._log_event(seq, Markers.EVENT_SHOT, 0, 0)
	Markers.apply_ammo(1, 3, PackedInt64Array([47, 50, 47, 50, -1, MarkerAmmo.NO_FILL]))
	check(Markers.local_ammo.to_wire() == PackedInt64Array([45, 50, 45, 50, -1, MarkerAmmo.NO_FILL]) and Markers._pending.size() == 2 and Markers.local_corrections == 0,
		"ammo: acknowledged state + replay of unprocessed shots = prediction (no correction)")
	Markers.apply_ammo(2, 4, PackedInt64Array([47, 50, 47, 50, -1, MarkerAmmo.NO_FILL]))  # the host refused shot 4
	check(Markers.local_ammo.paint == 46 and Markers.local_ammo.gas == 46 and Markers._pending.size() == 1 and Markers.local_corrections == 1,
		"ammo: a refused shot is given back (paintball and gas)")
	Markers.apply_ammo(2, 5, PackedInt64Array([10, 50, 10, 50, -1, MarkerAmmo.NO_FILL]))
	check(Markers.local_ammo.paint == 46, "ammo: an older or repeated version is ignored")
	Markers.apply_ammo(3, 5, PackedInt64Array([100, 100, 50, 50, -1, MarkerAmmo.NO_FILL]), true)
	check(Markers.local_ammo.paint == 100 and Markers._pending.is_empty() and Markers.local_corrections == 1, "ammo: a refill is not a correction")
	Markers.apply_ammo(4, 5, PackedInt64Array([200, 100, 1, 50, -1, MarkerAmmo.NO_FILL]))
	check(Markers.local_ammo.paint == 100 and Markers._applied_version == 3, "ammo: malformed host data ignored")
	Markers._applied_epoch = Session.epoch + 7  # a new authority epoch starts its versions again
	Markers.apply_ammo(1, 0, PackedInt64Array([30, 50, 20, 50, -1, MarkerAmmo.NO_FILL]), true)
	check(Markers.local_ammo.paint == 30 and Markers.local_ammo.gas == 20, "ammo: a new host's first version is applied")
	check(Markers.validate_ammo({"p1": PackedInt64Array([3, 50, 3, 50, -1, -1])}) == "" and Markers.validate_ammo({"p1": PackedInt64Array([60, 50, 3, 50, -1, -1])}) != ""
		and Markers.validate_ammo({1: PackedInt64Array([3, 50, 3, 50, -1, -1])}) != "" and Markers.validate_ammo(null) == "", "ammo: section validation")
	# PBZ-112: a takeover restores before this peer is the host, with its estimate of the lost host's
	# clock reset (host_msec() NAN): the running reload and the refill cut follow its own clock.
	Session.is_host = false
	Session.host_clock.reset()
	var t0 := Time.get_ticks_msec()
	Markers._restore_ammo({"p1": PackedInt64Array([12, 100, 7, 50, 4000, 1500])}, {as_host = true})
	var taken := Markers._ammo.get("p1") as MarkerAmmo
	check(taken != null and taken.reloading() and taken.reload_end >= t0 + 4000 and taken.reload_end <= Time.get_ticks_msec() + 4000
		and taken.filled_at <= Time.get_ticks_msec() - 1500 and taken.filled_at >= t0 - 1500,
		"ammo: a takeover restore before this peer is the host keeps the reload and the refill cut on its own clock")
	Session.is_host = true
	Markers._restore_ammo({"p1": PackedInt64Array([12, 100, 7, 50, -1, -1])}, {as_host = true})
	check(Markers.ammo_of("p1").paint == 12 and Markers.ammo_of("p1").gas == 7 and Markers.ammo_of("p2").paint == 50,
		"ammo: the new host restores hoppers and tanks; unknown players start full")
	Markers._restore_ammo({"p1": PackedInt64Array([40, 100, 40, 50, -1, -1])}, {})
	check(Markers.ammo_of("p1").paint == 12, "ammo: clients ignore snapshot copies")
	Markers._reset_ammo()
	Session._reset_session()

## PBZ-033 (GAME.md §7.1, EQ-03, EQ-04, EQ-05): reload timing (1 / 1.5 / 2 s by hopper, shorter
## with the upgrade), unlimited reserve, one reload at a time (a repeated press neither restarts
## nor refills twice), full hopper ignored, firing during a reload, an empty hopper never goes
## negative, gas never refilled, a refill cancels it; wire and recovery forms; owner prediction and
## host agree on the same events; default bindings.
func test_marker_reload() -> void:
	var b := Balance.active()
	for tier in 3:
		var l := Loadout.from_levels({BalanceIds.Upgrade.HOPPER_CAPACITY: tier})
		check(Markers.reload_msec(l) == [1000, 1500, 2000][tier], "reload: %d-paintball hopper reloads in %d ms" % [l.hopper_capacity(), Markers.reload_msec(l)])
	var fast := Loadout.from_levels({BalanceIds.Upgrade.RELOAD_SPEED: 2})
	var expected := roundi(1000.0 / (1.0 + 2.0 * b.spec(BalanceIds.Upgrade.RELOAD_SPEED).effect_per_level))
	check(Markers.reload_msec(fast) == expected and expected < 1000, "reload: the reload speed upgrade shortens it (%d ms at level 2)" % expected)
	var ammo := MarkerAmmo.full(Loadout.starting())
	check(not ammo.start_reload(0, 1000) and not ammo.reloading(), "reload: a full hopper ignores the press")
	for i in 20:
		ammo.spend()
	check(ammo.start_reload(10000, 1000) and ammo.reloading() and ammo.reload_end == 11000, "reload: starts at its stamp")
	check(not ammo.start_reload(10500, 1000) and ammo.reload_end == 11000, "reload: a repeated press does not restart it")
	check(not ammo.advance(10999.0) and ammo.paint == 30 and is_equal_approx(ammo.reload_left(10500.0), 0.5), "reload: nothing before its end")
	check(not ammo.advance(NAN) and not ammo.advance(-INF) and ammo.reloading() and ammo.paint == 30,
		"reload: an unknown host time (no clock yet) completes nothing (PBZ-112)")
	check(ammo.spend() and ammo.paint == 29 and ammo.gas == 29, "reload: firing continues during the reload")
	check(ammo.advance(11000.0) and ammo.paint == 50 and ammo.gas == 29 and not ammo.reloading() and ammo.reloads_done == 1,
		"reload: completes once at its end: hopper full, gas untouched")
	check(not ammo.advance(12000.0) and ammo.reloads_done == 1, "reload: no second completion")
	while ammo.spend():
		pass
	check(ammo.paint == 21 and ammo.gas == 0 and ammo.start_reload(13000, 1000) and ammo.advance(14000.0) and ammo.paint == 50 and ammo.gas == 0
		and not ammo.can_fire(), "reload: never refills the gas tank")
	var big := MarkerAmmo.full(Loadout.from_levels({BalanceIds.Upgrade.GAS_CAPACITY: 2}))
	for i in 50:
		big.spend()
	check(big.start_reload(20000, 1000) and not big.spend() and big.paint == 0 and big.lack() == MarkerAmmo.Lack.PAINT,
		"reload: an empty hopper during the reload fires nothing and never goes negative")
	big.advance(21000.0)
	check(big.paint == 50 and big.gas == 150 and big.spend(), "reload: firing resumes with the refilled hopper")
	var cycles := 0
	var t := 30000
	for k in 10:
		for i in 5:
			big.spend()
		if big.start_reload(t, 1000) and big.advance(float(t + 1000)) and big.paint == 50:
			cycles += 1
		t += 2000
	check(cycles == 10 and big.reloads_done == 11, "reload: unlimited reserve (every reload refills the hopper)")
	big.spend()
	big.start_reload(t, 1000)
	big.fill(Loadout.starting())
	check(not big.reloading() and big.paint == 50 and big.gas == 50, "reload: a refill (respawn) cancels the reload")
	var w := MarkerAmmo.full(Loadout.starting())
	w.spend()
	w.start_reload(5000, 1000)
	check(w.to_wire() == PackedInt64Array([49, 50, 49, 50, 6000, MarkerAmmo.NO_FILL]) and MarkerAmmo.from_wire(w.to_wire()).equals(w), "reload: the wire form carries the end time")
	check(w.to_section(5400.0) == PackedInt64Array([49, 50, 49, 50, 600, -1]) and MarkerAmmo.from_section(w.to_section(5400.0), 90000.0).reload_end == 90600
		and MarkerAmmo.from_section(MarkerAmmo.full(Loadout.starting()).to_section(1.0), 5.0).reload_end == MarkerAmmo.NO_RELOAD,
		"reload: the recovery form carries the time left to the new host's clock")
	check(MarkerAmmo.from_wire(PackedInt64Array([1, 50, 1, 50, -2, MarkerAmmo.NO_FILL])) == null and MarkerAmmo.from_wire(PackedInt32Array([1, 50, 1, 50, -1])) == null,
		"reload: malformed wire data refused")
	check(Markers.validate_ammo({"p1": PackedInt64Array([1, 50, 1, 50, 600, -1])}) == ""
		and Markers.validate_ammo({"p1": PackedInt64Array([1, 50, 1, 50, 600000, -1])}) != "", "reload: section validation bounds the time left")
	# Owner and host apply the same events: 10 shots, a reload at 1000 ms (ends 2000), 5 shots
	# during it, 3 after it. The host acknowledges after 12 events, then after all of them.
	Session._reset_session()
	Markers._reset_ammo()
	var full := MarkerAmmo.full(Loadout.starting())
	Markers.local_ammo = full.copy()
	var host := full.copy()
	var events_log := []
	for i in 10:
		events_log.append([Markers.EVENT_SHOT, 100 + 50 * i])
	events_log.append([Markers.EVENT_RELOAD, 1000])
	for i in 5:
		events_log.append([Markers.EVENT_SHOT, 1100 + 50 * i])
	for i in 3:
		events_log.append([Markers.EVENT_SHOT, 2100 + 50 * i])
	var play := func(a: MarkerAmmo, e: Array) -> void:
		a.advance(float(e[1]))
		if int(e[0]) == Markers.EVENT_SHOT:
			a.spend()
		else:
			a.start_reload(int(e[1]), 1000)
	for k in events_log.size():
		play.call(Markers.local_ammo, events_log[k])
		Markers._log_event(k + 1, int(events_log[k][0]), int(events_log[k][1]), 1000 if int(events_log[k][0]) == Markers.EVENT_RELOAD else 0)
	for k in 12:
		play.call(host, events_log[k])
	Markers.apply_ammo(1, 12, host.to_wire())
	var final_wire := PackedInt64Array([47, 50, 32, 50, -1, MarkerAmmo.NO_FILL])
	check(Markers.local_ammo.to_wire() == final_wire and Markers._pending.size() == 7 and Markers.local_corrections == 0,
		"reload: acknowledged mid-reload + replay = prediction")
	for k in range(12, events_log.size()):
		play.call(host, events_log[k])
	Markers.apply_ammo(2, events_log.size(), host.to_wire())
	check(Markers.local_ammo.to_wire() == final_wire and host.to_wire() == final_wire and Markers._pending.is_empty() and Markers.local_corrections == 0
		and host.reloads_done == 1, "reload: host and owner agree (refilled once, after the shots fired during it)")
	Markers._reset_ammo()
	Session._reset_session()
	var defaults := InputMap.action_get_events("reload")
	check(defaults.any(func(e: InputEvent) -> bool: return e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_R)
		and defaults.any(func(e: InputEvent) -> bool: return e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == JOY_BUTTON_Y)
		and "reload" in PlayerInput.EDGE_ACTIONS and InputActions.actions.any(func(a: Dictionary) -> bool: return a.id == &"reload" and a.group == "Combat"),
		"reload: R and controller Y by default, one reload per press, listed under Combat")

## PBZ-034 (EQ-04, EQ-05): a refill is a cut in host time: an event stamped before it changes
## nothing on the new hopper (no spend, no reload) and is left out of the owner's replay.
func test_refill_cut() -> void:
	var loadout := Loadout.starting()
	var ammo := MarkerAmmo.full(loadout)
	for i in 10:
		ammo.spend()
	ammo.fill(loadout, 5000)
	check(Markers.apply_event(ammo, Markers.EVENT_SHOT, 4990) == ShotClock.Refusal.BEFORE_REFILL and ammo.paint == 50 and ammo.gas == 50,
		"refill cut: a shot stamped before the refill spends nothing")
	ammo.spend()
	check(Markers.apply_event(ammo, Markers.EVENT_RELOAD, 4999, 1000) == ShotClock.Refusal.BEFORE_REFILL and not ammo.reloading(),
		"refill cut: a reload stamped before the refill starts nothing")
	check(Markers.apply_event(ammo, Markers.EVENT_SHOT, 5000) == ShotClock.Refusal.OK and ammo.paint == 48, "refill cut: from the refill on, events count")
	check(MarkerAmmo.from_section(ammo.to_section(6000.0), 100.0).filled_at == -900 and ammo.to_section(6000.0)[5] == 1000
		and MarkerAmmo.from_section(MarkerAmmo.full(loadout).to_section(6000.0), 100.0).filled_at == MarkerAmmo.NO_FILL,
		"refill cut: the recovery form carries the time since the refill")
	Session._reset_session()
	Markers._reset_ammo()
	Markers.local_ammo = MarkerAmmo.full(loadout)
	for seq in range(1, 4):  # three shots in flight when the host refills at 5000
		Markers.apply_event(Markers.local_ammo, Markers.EVENT_SHOT, 4900 + seq)
		Markers._log_event(seq, Markers.EVENT_SHOT, 4900 + seq, 0)
	var host := MarkerAmmo.full(loadout)
	host.fill(loadout, 5000)
	Markers.apply_ammo(1, 0, host.to_wire(), true)
	check(Markers.local_ammo.equals(host) and Markers._pending.size() == 3, "refill cut: the owner's replay leaves the stale shots out")
	for seq in range(1, 4):
		Markers.apply_event(host, Markers.EVENT_SHOT, 4900 + seq)
	Markers.apply_ammo(2, 3, host.to_wire())
	check(Markers.local_ammo.paint == 50 and Markers._pending.is_empty() and Markers.local_corrections == 0, "refill cut: the host refuses them, no correction")
	Markers._reset_ammo()
	Session._reset_session()


## PBZ-065 (EQ-10, ECO-09): a purchase applies its effect at once and resets nothing else: movement
## values and equipment follow the build while position, velocity, current charges, slide and the
## arena gravity stay; ammunition capacities adapt but the paintballs, the gas and a running reload
## are kept (no upgrade restores ammunition; the next life or round does).
func test_purchase_effects() -> void:
	var U := BalanceIds.Upgrade
	var b := Balance.active()
	Session._reset_session()
	Builds.reset()
	Markers._reset_state()
	Session.is_host = true
	# Movement and equipment of the character.
	var pc := PlayerCharacter.new()
	pc.user_id = "p1"
	pc.refresh_build()
	pc.refresh_movement_stats(Builds.levels_of("p1"), 0.5)
	pc.position = Vector3(3.0, 4.0, 5.0)
	pc.velocity = Vector3(6.0, 0.0, -2.0)
	pc.dodge_charges = 0
	pc.dodge_recharge = 0.7
	pc.air_jumps_left = 0
	pc.sliding = true
	Builds.set_levels("p1", {U.DODGE_CHARGES: 2, U.JUMP_CHARGES: 2, U.MOVE_SPEED: 5, U.DODGE_COOLDOWN: 2, U.MARKER_TIER: 3, U.BARREL_TIER: 1})
	pc._on_build_changed("p1")
	check(pc.stats.dodge_charges == 3 and pc.stats.jump_charges == 3 and is_equal_approx(pc.stats.move_speed, b.move_speed_at(5))
		and is_equal_approx(pc.stats.dodge_cooldown, b.dodge_cooldown_at(2)) and pc.loadout.marker_tier == 3 and is_equal_approx(pc.stats.gravity_multiplier, 0.5)
		and pc.position == Vector3(3.0, 4.0, 5.0) and pc.velocity == Vector3(6.0, 0.0, -2.0) and pc.dodge_charges == 0
		and is_equal_approx(pc.dodge_recharge, 0.7) and pc.air_jumps_left == 0 and pc.sliding,
		"purchase effects: movement and equipment follow the build; position, velocity, current charges, slide and arena gravity unchanged")
	pc.reset_life()
	check(pc.dodge_charges == 3 and pc.air_jumps_left == 2 and pc.stats.dodge_charges == 3, "purchase effects: the next life starts with the purchased charges")
	pc.free()
	# Ammunition: capacities adapt, nothing is refilled.
	Builds.set_levels("p1", {})
	Markers._reset_state()
	var ammo := Markers.ammo_of("p1")
	for i in 20:
		ammo.spend()
	ammo.start_reload(1000, 1500)
	var cut := ammo.filled_at
	Builds.set_levels("p1", {U.HOPPER_CAPACITY: 1})
	var hopper_ok := Markers.ammo_of("p1") == ammo and ammo.capacity == 100 and ammo.paint == 30 and ammo.gas == 30 and ammo.gas_capacity == 50 \
		and ammo.reload_end == 2500 and ammo.filled_at == cut
	ammo.advance(2600.0)
	var reload_ok := ammo.paint == 100 and ammo.reloads_done == 1 and ammo.reload_end == MarkerAmmo.NO_RELOAD
	var before := ammo.to_wire()
	Builds.set_levels("p1", {U.HOPPER_CAPACITY: 1, U.MARKER_TIER: 4, U.ELECTRIC_FEED: 1, U.BARREL_TIER: 2, U.RELOAD_SPEED: 3, U.MOVE_SPEED: 9})
	var others_ok := ammo.to_wire() == before
	Builds.set_levels("p1", {U.HOPPER_CAPACITY: 1, U.MARKER_TIER: 4, U.ELECTRIC_FEED: 1, U.BARREL_TIER: 2, U.RELOAD_SPEED: 3, U.MOVE_SPEED: 9, U.GAS_CAPACITY: 2})
	var tank_ok := ammo.gas_capacity == 200 and ammo.gas == 30 and ammo.paint == 100
	check(hopper_ok and reload_ok and others_ok and tank_ok,
		"purchase effects: a larger hopper or tank keeps the paintballs, the gas and a running reload (which then fills the new hopper); other upgrades leave the ammunition untouched (%s)" % ammo.describe())
	Builds.set_levels("p1", {})
	var reset_ok := ammo.capacity == 50 and ammo.paint == 50 and ammo.gas_capacity == 50 and ammo.gas == 30
	Markers.host_refill("p1")
	var fresh := MarkerAmmo.new()
	var first := fresh.adapt(Loadout.from_levels({}))
	check(reset_ok and ammo.paint == 50 and ammo.gas == 50 and first and not fresh.adapt(Loadout.from_levels({})) and fresh.paint == 0,
		"purchase effects: a reset to the starting build clamps to the smaller capacities; a refill (respawn, round start) fills them")
	Markers._reset_state()
	Builds.reset()
	Session._reset_session()


## PBZ-034 (EQ-04, EQ-05): atomic accounting under any interleaving. 200 seeded sessions of 300
## steps: the owner fires and reloads by its prediction (Markers.predict), the host processes the sent
## events in order at random moments and acknowledges, and refills (respawn) while events are in
## flight. After every acknowledgement the owner's state equals the host's plus a replay of the
## unprocessed events (no correction); at the end both are identical. Host invariants: paint and
## gas within 0..capacity, gas only rises at a refill, paint only rises at a reload completion or
## a refill, at most one completion per event, events stamped before a refill change nothing.
func test_ammo_interleavings() -> void:
	var loadout := Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1,
		BalanceIds.Upgrade.GAS_CAPACITY: 1})
	var duration := Markers.reload_msec(loadout)
	var rng := RandomNumberGenerator.new()
	var bad := ""
	var totals := {shots = 0, reloads = 0, completions = 0, stale = 0, refills = 0, empty = 0, acks = 0}
	for run in 200:
		rng.seed = 7000 + run
		Session._reset_session()
		Markers._reset_ammo()
		Markers.local_ammo = MarkerAmmo.full(loadout)
		var host := MarkerAmmo.full(loadout)
		var queue: Array = []  # sent, not processed yet: [seq, kind, stamp, duration]
		var seq := 0
		var version := 0
		var processed := [0]
		var process := func(e: Array) -> String:
			var before := host.copy()
			var done_before := host.reloads_done
			var reason := Markers.apply_event(host, int(e[1]), int(e[2]), int(e[3]))
			processed[0] = int(e[0])
			if reason == ShotClock.Refusal.BEFORE_REFILL:
				totals.stale += 1
				return "" if host.equals(before) else "a stale event changed the hopper"
			totals.completions += host.reloads_done - done_before
			if host.paint < 0 or host.paint > host.capacity or host.gas < 0 or host.gas > host.gas_capacity:
				return "out of range %s" % str(host.to_wire())
			if host.gas > before.gas:
				return "gas rose without a refill"
			if host.paint > before.paint and host.reloads_done != done_before + 1:
				return "paint rose without a reload completion"
			if host.reloads_done > done_before + 1:
				return "two completions at one event"
			return ""
		var t := 1000
		for step in 300:
			t += rng.randi_range(1, 60)
			var r := rng.randf()
			if r < 0.55:
				var next := Markers.predict(Markers.local_ammo, Markers.EVENT_SHOT, t)
				if next != null:
					Markers.local_ammo = next
					seq += 1
					totals.shots += 1
					Markers._log_event(seq, Markers.EVENT_SHOT, t, 0)
					queue.append([seq, Markers.EVENT_SHOT, t, 0])
				else:
					totals.empty += 1
			elif r < 0.65:
				var next := Markers.predict(Markers.local_ammo, Markers.EVENT_RELOAD, t, duration)
				if next != null:
					Markers.local_ammo = next
					seq += 1
					totals.reloads += 1
					Markers._log_event(seq, Markers.EVENT_RELOAD, t, duration)
					queue.append([seq, Markers.EVENT_RELOAD, t, duration])
			elif r < 0.97:
				for i in rng.randi_range(0, queue.size()):
					bad = str(process.call(queue.pop_front()))
					if bad != "":
						break
				version += 1
				totals.acks += 1
				Markers.apply_ammo(version, processed[0], host.to_wire())
			else:
				host.fill(loadout, t)  # respawn now: the events in flight were stamped earlier
				totals.refills += 1
				version += 1
				Markers.apply_ammo(version, processed[0], host.to_wire(), true)
			if bad == "" and Markers.local_corrections != 0:
				bad = "prediction corrected at step %d" % step
			if bad != "":
				break
		while bad == "" and not queue.is_empty():
			bad = str(process.call(queue.pop_front()))
		version += 1
		Markers.apply_ammo(version, processed[0], host.to_wire())
		if bad == "" and (not Markers.local_ammo.equals(host) or Markers.local_corrections != 0 or not Markers._pending.is_empty()):
			bad = "owner %s, host %s, %d corrections" % [str(Markers.local_ammo.to_wire()), str(host.to_wire()), Markers.local_corrections]
		if bad != "":
			bad = "run %d: %s" % [run, bad]
			break
	Markers._reset_ammo()
	Session._reset_session()
	check(bad == "" and totals.stale > 0 and totals.completions > 0 and totals.empty > 0 and totals.refills > 0,
		"ammo interleavings: owner = host, invariants hold %s %s" % [bad, str(totals)])


## PBZ-035 (GAME.md §7.2, EQ-07): the gas refill event: the tank to full at once, the hopper and a
## running reload untouched, nothing sent with a full tank (idempotent), shots before and after it
## spend from the right tank in sequence order, a refill stamped before a respawn changes nothing,
## the owner's replay agrees with the host, a request of a player not in play is refused.
func test_gas_refill() -> void:
	var l := Loadout.from_levels({BalanceIds.Upgrade.GAS_CAPACITY: 2})  # 50 hopper, 200 tank
	var ammo := MarkerAmmo.full(l)
	check(Markers.predict(ammo, Markers.EVENT_GAS, 100) == null, "gas refill: a full tank sends nothing")
	for i in 30:
		ammo.spend()
	ammo.start_reload(1000, 1000)
	var next := Markers.predict(ammo, Markers.EVENT_GAS, 1100)
	check(next != null and next.gas == 200 and next.paint == 20 and next.reloading() and next.reload_end == 2000 and ammo.gas == 170,
		"gas refill: the tank to full at once, hopper and running reload untouched, predicted on a copy")
	check(Markers.predict(next, Markers.EVENT_GAS, 1200) == null and not next.refill_gas(), "gas refill: idempotent (a full tank stays full, nothing sent)")
	var a := MarkerAmmo.full(l)
	for i in 40:
		a.spend()
	for e: Array in [[Markers.EVENT_SHOT, 100], [Markers.EVENT_SHOT, 150], [Markers.EVENT_SHOT, 200], [Markers.EVENT_GAS, 250],
			[Markers.EVENT_SHOT, 300], [Markers.EVENT_SHOT, 350]]:
		Markers.apply_event(a, int(e[0]), int(e[1]))
	check(a.gas == 198 and a.paint == 5, "gas refill: in sequence order (shots before it spend the old tank, after it the new one)")
	a.fill(l, 5000)
	a.spend()
	check(Markers.apply_event(a, Markers.EVENT_GAS, 4999) == ShotClock.Refusal.BEFORE_REFILL and a.gas == 199,
		"gas refill: one stamped before a respawn changes nothing")
	var big := Loadout.from_levels({BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: 2})
	Session._reset_session()
	Markers._reset_ammo()
	Markers.local_ammo = MarkerAmmo.full(big)
	var host := MarkerAmmo.full(big)
	var events := []
	for i in 60:
		events.append([Markers.EVENT_SHOT, 100 + 50 * i])
	events.append([Markers.EVENT_GAS, 3100])
	for i in 5:
		events.append([Markers.EVENT_SHOT, 3150 + 50 * i])
	for k in events.size():
		Markers.local_ammo = Markers.predict(Markers.local_ammo, int(events[k][0]), int(events[k][1]))
		Markers._log_event(k + 1, int(events[k][0]), int(events[k][1]), 0)
	for k in 61:
		Markers.apply_event(host, int(events[k][0]), int(events[k][1]))
	Markers.apply_ammo(1, 61, host.to_wire())
	var expected := PackedInt64Array([135, 200, 195, 200, MarkerAmmo.NO_RELOAD, MarkerAmmo.NO_FILL])
	check(Markers.local_ammo.to_wire() == expected and Markers.local_corrections == 0 and Markers._pending.size() == 5,
		"gas refill: acknowledged after the refill + replay = prediction")
	for k in range(61, events.size()):
		Markers.apply_event(host, int(events[k][0]), int(events[k][1]))
	Markers.apply_ammo(2, events.size(), host.to_wire())
	check(host.to_wire() == expected and Markers.local_ammo.equals(host) and Markers._pending.is_empty() and Markers.local_corrections == 0,
		"gas refill: host and owner agree")
	Session.is_host = true
	check(Markers.host_refill_gas("ghost", 2, 1, 1000) == ShotClock.Refusal.NOT_PLAYING, "gas refill: a player not in play is refused")
	Markers._reset_state()
	Session._reset_session()


## PBZ-036 (EQ-08): CO2 vapour: one puff peaks and fades within co2_puff_seconds, overlapping puffs
## pool up to the bound (rapid fire obscures more), live puffs are bounded; compressed air emits
## nothing and the conversion keeps the capacities and the current ammunition; aiming never reads it.
func test_vapor_cloud() -> void:
	var b := Balance.active()
	var cloud := VaporCloud.from_balance(b)
	check(is_equal_approx(cloud.duration, b.co2_puff_seconds) and is_equal_approx(cloud.puff_weight, b.co2_puff_intensity)
		and is_equal_approx(cloud.max_intensity, b.co2_cloud_max), "vapour: configured from the balance")
	check(cloud.intensity(10.0) == 0.0, "vapour: clear before any shot")
	cloud.emit(10.0)
	check(is_equal_approx(cloud.intensity(10.0), b.co2_puff_intensity) and cloud.intensity(10.0 + b.co2_puff_seconds * 0.5) < b.co2_puff_intensity
		and cloud.intensity(10.001 + b.co2_puff_seconds) == 0.0 and cloud.live_puffs(10.001 + b.co2_puff_seconds) == 0,
		"vapour: one puff peaks at emission and is gone after co2_puff_seconds")
	var peaks := {}
	for rate: float in [1.0, 5.0, 20.0]:
		var c := VaporCloud.from_balance(b)
		var peak := 0.0
		for i in int(rate * 3.0):
			var t := 100.0 + i / rate
			c.emit(t)
			peak = maxf(peak, c.intensity(t))
		peaks[rate] = peak
	check(is_equal_approx(peaks[1.0], b.co2_puff_intensity) and peaks[5.0] > peaks[1.0] and peaks[5.0] < b.co2_cloud_max
		and is_equal_approx(peaks[20.0], b.co2_cloud_max), "vapour: rapid fire pools up to the bound (1/5/20 per s: %s)" % str(peaks))
	var flood := VaporCloud.from_balance(b)
	for i in 1000:
		flood.emit(200.0)
	check(flood.live_puffs(200.0) == VaporCloud.MAX_PUFFS and is_equal_approx(flood.intensity(200.0), b.co2_cloud_max),
		"vapour: live puffs bounded, intensity bounded")
	flood.clear()
	check(flood.intensity(200.0) == 0.0, "vapour: cleared")
	var co2 := Loadout.from_levels({BalanceIds.Upgrade.GAS_CAPACITY: 1})
	var air := Loadout.from_levels({BalanceIds.Upgrade.GAS_CAPACITY: 1, BalanceIds.Upgrade.COMPRESSED_AIR: 1})
	check(co2.makes_vapor() and not air.makes_vapor() and air.gas_capacity() == co2.gas_capacity() and air.hopper_capacity() == co2.hopper_capacity()
		and air.propellant_name() == "Compressed air" and is_equal_approx(air.shot_interval(), co2.shot_interval())
		and is_equal_approx(air.launch_speed(), co2.launch_speed()), "vapour: compressed air keeps capacity, rate and velocity, emits no vapour")
	var stick := PlayerCharacter.new()
	stick.loadout = air
	stick.emit_vapor()
	check(stick.vapor_intensity() == 0.0, "vapour: a compressed-air shot emits nothing")
	stick.loadout = co2
	stick.emit_vapor()
	check(stick.vapor_intensity() > 0.0, "vapour: a CO2 shot emits a puff")
	stick.free()
	Session._reset_session()
	Builds.reset()
	Markers._reset_state()
	Session.is_host = true
	Builds.set_levels("p1", {BalanceIds.Upgrade.GAS_CAPACITY: 1})
	var ammo := Markers.ammo_of("p1")
	for i in 30:
		ammo.spend()
	var before := ammo.to_wire()
	check(Builds.set_levels("p1", {BalanceIds.Upgrade.GAS_CAPACITY: 1, BalanceIds.Upgrade.COMPRESSED_AIR: 1})
		and not Builds.loadout("p1").makes_vapor() and Markers.ammo_of("p1").to_wire() == before,
		"vapour: converting to compressed air keeps the tank size and the current ammunition (%s)" % str(Markers.ammo_of("p1").to_wire()))
	Markers._reset_state()
	Builds.reset()
	Session._reset_session()


## PBZ-037 (EQ-09): barrel tiers at equal aim and gravity: launch speed per tier along the exact aim
## (no spread), the closed-form flight matches a fine numerical integration, BALANCE.md's level-shot
## examples (12 m stock, 30 m extreme from 1.5 m), range strictly increasing with the tier at every
## tested elevation and arena gravity, the lifetime bound, invalid input.
func test_ballistics() -> void:
	var b := Balance.active()
	var g := Ballistics.gravity(b, 1.0)
	check(g == Vector3(0, -b.projectile_gravity, 0) and Ballistics.gravity(b, 2.5).is_equal_approx(g * 2.5) and Ballistics.gravity(b, NAN) == g
		and Ballistics.gravity(b, -1.0) == g, "ballistics: gravity = projectile gravity x arena multiplier (invalid multipliers count as 1)")
	var aim := Vector3(0.3, 0.1, -1.0)
	var speeds: Array[float] = []
	var exact := true
	for tier in b.barrel_speeds.size():
		var l := Loadout.from_levels({BalanceIds.Upgrade.BARREL_TIER: tier})
		var v := Ballistics.launch_velocity(aim, l.launch_speed())
		speeds.append(v.length())
		exact = exact and is_equal_approx(v.length(), b.barrel_speeds[tier]) and v.normalized().is_equal_approx(aim.normalized())
		for k in 20:
			exact = exact and Ballistics.launch_velocity(aim, l.launch_speed()) == v
	check(exact and speeds == [24.0, 30.0, 38.0, 48.0, 60.0], "ballistics: launch speed per barrel tier along the exact aim, identical every time %s" % str(speeds))
	check(Ballistics.launch_velocity(Vector3.ZERO, 24.0) == Vector3.ZERO and Ballistics.launch_velocity(Vector3(NAN, 0, 1), 24.0) == Vector3.ZERO
		and Ballistics.launch_velocity(Vector3.FORWARD, INF) == Vector3.ZERO and Ballistics.launch_velocity(Vector3.FORWARD, -5.0) == Vector3.ZERO,
		"ballistics: no velocity for an invalid direction or speed")
	var v0 := Vector3(5.0, 8.0, -20.0)
	var p := Vector3(1, 2, 3)
	var vel := v0
	var step := 1.0 / 240.0
	for i in 240:
		vel += g * step * 0.5
		p += vel * step
		vel += g * step * 0.5
	var closed := Ballistics.position_at(Vector3(1, 2, 3), v0, g, 1.0)
	check(p.distance_to(closed) < 5e-3 and vel.distance_to(Ballistics.velocity_at(v0, g, 1.0)) < 1e-3,
		"ballistics: closed form = numerical flight after 1 s (%s vs %s)" % [str(closed), str(p)])
	var ranges: Array[float] = []
	for tier in b.barrel_speeds.size():
		var level := Ballistics.launch_velocity(Vector3.FORWARD, b.barrel_speeds[tier])
		ranges.append(snappedf(Ballistics.ground_range(level, g, 1.5, b.projectile_lifetime), 0.001))
	check(is_equal_approx(Ballistics.time_to_drop(Vector3(0, 0, -24), g, 1.5), 0.5) and ranges == [12.0, 15.0, 19.0, 24.0, 30.0],
		"ballistics: a level shot from 1.5 m lands after 0.5 s, 12 m (stock) to 30 m (extreme) away %s" % str(ranges))
	var increasing := true
	for gravity_factor: float in b.gravity_multipliers:
		var gv := Ballistics.gravity(b, gravity_factor)
		for elevation: float in [-10.0, 0.0, 10.0, 30.0]:
			var dir := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(elevation))
			var last := -1.0
			for tier in b.barrel_speeds.size():
				var r := Ballistics.ground_range(Ballistics.launch_velocity(dir, b.barrel_speeds[tier]), gv, 1.5, b.projectile_lifetime)
				increasing = increasing and is_finite(r) and r > last
				last = r
	check(increasing, "ballistics: at equal aim and gravity the range grows strictly with the barrel tier (every arena gravity, -10 to 30 degrees)")
	var level60 := Ballistics.launch_velocity(Vector3.FORWARD, 60.0)
	check(is_equal_approx(Ballistics.ground_range(level60, Vector3.ZERO, 1.5, b.projectile_lifetime), 60.0 * b.projectile_lifetime)
		and Ballistics.time_to_drop(Vector3(0, 1, -60), Vector3.ZERO, 1.5) == INF
		and is_equal_approx(Ballistics.time_to_drop(Vector3(0, -3, 0), Vector3.ZERO, 1.5), 0.5),
		"ballistics: without gravity the lifetime ends the flight")
	var starter := Loadout.starting()
	var extreme := Loadout.from_levels({BalanceIds.Upgrade.BARREL_TIER: 4})
	check(is_equal_approx(starter.effective_range(), 12.0) and is_equal_approx(extreme.effective_range(), 30.0)
		and extreme.effective_range(0.5) > extreme.effective_range() and starter.describe().contains("(12 m range)"),
		"ballistics: loadout effective range (level shot from range_reference_height) %s" % starter.describe())


## PBZ-178: the shot broadcast record: round trip, octahedral direction error, stamp unwrapping,
## batches up to MAX_PER_PACKET within the EOS packet limit, malformed packets and records refused.
func test_shot_codec() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 178
	var worst := 0.0
	var exact := true
	for i in 1000:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if i < 6:
			dir = [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK][i]
		if dir.length_squared() < 1e-6:
			continue
		var origin := Vector3(rng.randf_range(-300, 300), rng.randf_range(-50, 100), rng.randf_range(-300, 300))
		var seq := rng.randi_range(0, 200000)
		var stamp := rng.randi_range(0, 1 << 40)
		var r := ShotCodec.decode(ShotCodec.encode(i % 8, seq, stamp, origin, dir, i % 5))
		exact = exact and not r.is_empty() and r.order == i % 8 and r.barrel == i % 5 and r.seq == seq & 0xFFFF and r.stamp == stamp & 0xFFFFFFFF \
			and (r.origin as Vector3) == origin and ShotCodec.unwrap(int(r.stamp), stamp + rng.randi_range(-100000, 100000)) == stamp
		worst = maxf(worst, rad_to_deg((r.direction as Vector3).angle_to(dir.normalized())) if not r.is_empty() else 180.0)
	check(exact and worst < 0.01, "shot codec: 1000 records round trip, stamps unwrap, direction error %.5f degrees" % worst)
	check(ShotCodec.unwrap(5, (1 << 32) - 10) == (1 << 32) + 5 and ShotCodec.unwrap((1 << 32) - 3, (1 << 32) + 4) == (1 << 32) - 3,
		"shot codec: stamps unwrap across the 32-bit boundary")
	check((ShotCodec.decode(ShotCodec.encode(0, 1, 2, Vector3.ZERO, Vector3.ZERO, 0)).direction as Vector3) == Vector3.FORWARD
		and ShotCodec.decode(ShotCodec.encode(0, 1, 2, Vector3(NAN, 0, 0), Vector3.FORWARD, 0)).is_empty()
		and ShotCodec.decode(PackedByteArray([1, 2, 3])).is_empty(), "shot codec: zero direction is straight ahead, unusable records refused")
	var packet := PackedByteArray()
	for i in ShotCodec.MAX_PER_PACKET:
		packet.append_array(ShotCodec.encode(i % 8, i, 1000 + i, Vector3(i, 1, -i), Vector3(0.1, 0, -1), 4))
	var batch := ShotCodec.decode_batch(packet)
	var over := packet.duplicate()
	over.append_array(ShotCodec.encode(0, 0, 0, Vector3.ZERO, Vector3.FORWARD, 0))
	var bad := packet.duplicate()
	bad.encode_float(ShotCodec.RECORD_SIZE * 3 + 8, INF)
	check(batch.size() == ShotCodec.MAX_PER_PACKET and int(batch[44].seq) == 44 and var_to_bytes(packet).size() + 16 <= 1170
		and ShotCodec.decode_batch(over).is_empty() and ShotCodec.decode_batch(packet.slice(0, 30)).is_empty()
		and ShotCodec.decode_batch(PackedByteArray()).is_empty() and ShotCodec.decode_batch(bad).size() == ShotCodec.MAX_PER_PACKET - 1,
		"shot codec: %d records = %d bytes (RPC argument %d B, limit 1170), oversized and partial packets refused, a bad record skipped" % [
		batch.size(), packet.size(), var_to_bytes(packet).size()])


## PBZ-178: host pose history (bounded, interpolated, restart on a new clock) and the
## lag-compensation prototype: a target crossing at 8 m/s, a shooter with 100 ms round trip who leads
## the target as drawn on its screen (100 ms interpolation + 50 ms) hits with the rewind (body and
## head) and misses without it; the shooter is never its own target; the rewind estimate and cap.
func test_lag_compensation() -> void:
	var config := PlayerConfig.load_default()
	var history := PoseHistory.new()
	for i in 200:
		history.record(i * 10.0, Vector3(i * 0.1, 0, 0), 0.0, 0.0, 0.0)
	history.record(5.0, Vector3.ONE, 0.0, 0.0, 0.0)
	history.record(1990.0, Vector3(NAN, 0, 0), 0.0, 0.0, 0.0)
	check(history.size() == PoseHistory.CAPACITY and is_equal_approx(history.newest_time(), 1990.0)
		and (history.sample(1985.0).pos as Vector3).is_equal_approx(Vector3(19.85, 0, 0)) and (history.sample(0.0).pos as Vector3) == Vector3(11.0, 0, 0)
		and (history.sample(5000.0).pos as Vector3) == Vector3(19.9, 0, 0), "pose history: bounded, interpolated, clamped, stale and unusable samples ignored")
	history.record(100.0 - 6000.0 + 1990.0 - 100.0, Vector3.ZERO, 0.0, 0.0, 0.0)
	check(history.size() == 1, "pose history: a much older time (new host clock) restarts it")
	var target := PoseHistory.new()
	var shooter := PoseHistory.new()
	for i in 121:
		var t := i * 1000.0 / 60.0
		target.record(t, Vector3(8.0 * t * 0.001, 0, -20), 0.0, 0.0, 0.0)
		shooter.record(t, Vector3(0, 0, 0), PI, 0.0, 0.0)
	var histories := {"target": target, "shooter": shooter}
	var g := Ballistics.gravity(Balance.active(), 1.0)
	var origin := Vector3(0, 1.6, 0)
	var fire := 600.0
	var flight := 0.35
	var rewind := 150.0
	var results := {}
	for aim_height: float in [1.0, 1.55]:
		var seen := Vector3(8.0 * (fire + flight * 1000.0 - rewind) * 0.001, aim_height, -20)  # where the shooter's screen shows it on arrival
		var v := (seen - origin - g * (0.5 * flight * flight)) / flight
		for r: float in [rewind, 0.0]:
			var hit := {}
			var t0 := fire
			while hit.is_empty() and t0 < fire + 600.0:
				hit = PoseHistory.sweep(histories, config, "shooter", origin, v, g, fire, t0, t0 + 1000.0 / 60.0, r, 0.0085)
				t0 += 1000.0 / 60.0
			results["%.2f/%d" % [aim_height, r]] = "" if hit.is_empty() else "%s %s" % [hit.user, StickmanHitboxes.NAMES[int(hit.index)]]
	check(str(results["1.00/150"]).begins_with("target torso") and str(results["1.55/150"]) == "target head" and results["1.00/0"] == ""
		and results["1.55/0"] == "", "lag compensation: lead on the shooter's screen hits with the rewind, misses without %s" % str(results))
	var point_blank := PoseHistory.sweep({"shooter": shooter}, config, "shooter", Vector3(0, 1.0, 0.5), Vector3(0, 0, -60), Vector3.ZERO, 0, 0, 50, 0)
	check(point_blank.is_empty(), "lag compensation: the shooter never hits itself through the history")
	Session.pings["rewind-a"] = 100
	Session.pings["rewind-b"] = 1000
	check(is_equal_approx(Projectiles.rewind_ms("rewind-a"), 150.0) and is_equal_approx(Projectiles.rewind_ms("rewind-b"), 250.0)
		and is_equal_approx(Projectiles.rewind_ms(Session.local_user_id()), 100.0), "lag compensation: rewind = 100 ms + half the round trip, capped at 250 ms")
	Session.pings.erase("rewind-a")
	Session.pings.erase("rewind-b")


## PBZ-038: the visible paintball follows the host's closed-form flight, starts at the muzzle and
## converges onto the true path within CONVERGE_SEC; balls are bounded (oldest dropped), refuse
## unusable input, end at the lifetime, and the paint colour falls back to the default.
func test_paintball_view() -> void:
	var view := PaintballView.new()
	var g := Ballistics.gravity(Balance.active(), 1.0)
	var origin := Vector3(0, 1.6, 0)
	var velocity := Vector3(0, 0, -24)
	var offset := Vector3(0.14, -0.13, -0.45)
	view.add_ball(1000.0, origin, velocity, g, offset, Color.RED)
	var true_at := func(ms: float) -> Vector3: return Ballistics.position_at(origin, velocity, g, (ms - 1000.0) * 0.001)
	check(view.count() == 1 and view.ball_position(0, 1000.0).is_equal_approx(origin + offset)
		and view.ball_position(0, 1050.0).is_equal_approx(true_at.call(1050.0) + offset * 0.5)
		and view.ball_position(0, 1100.0).is_equal_approx(true_at.call(1100.0)) and view.ball_position(0, 1500.0).is_equal_approx(true_at.call(1500.0)),
		"paintball view: starts at the muzzle, converges onto the flight within 100 ms")
	view.add_ball(1000.0, Vector3(NAN, 0, 0), velocity, g, offset, Color.RED)
	view.add_ball(1000.0, origin, Vector3.ZERO, g, offset, Color.RED)
	view.add_ball(INF, origin, velocity, g, offset, Color.RED)
	view.add_ball(1000.0, origin, velocity, g, Vector3(5, 0, 0), Color.RED)
	check(view.count() == 2 and view.ball_position(1, 1000.0).is_equal_approx(origin), "paintball view: unusable balls refused, implausible muzzle offsets ignored")
	for i in PaintballView.MAX_BALLS:
		view.add_ball(2000.0 + i, origin, velocity, g, Vector3.ZERO, Color.BLUE)
	check(view.count() == PaintballView.MAX_BALLS and view.ball_position(0, 2000.0).is_equal_approx(origin)
		and is_equal_approx(view._stamp[0], 2000.0), "paintball view: bounded, the oldest balls dropped first")
	view.lifetime_ms = 8000.0
	view.step(null, 2000.0 + 8000.0 + 100.0)
	check(view.count() == PaintballView.MAX_BALLS - 101, "paintball view: balls end at the lifetime")
	view.update_instances(3000.0)
	check(view.multimesh.visible_instance_count == view.count() and (DisplayServer.get_name() == "headless" or view.multimesh.get_instance_color(0) == Color.BLUE), "paintball view: instances follow the balls %d/%d %s" % [view.multimesh.visible_instance_count, view.count(), view.multimesh.get_instance_color(0)])
	view.clear()
	check(view.count() == 0 and view.multimesh.visible_instance_count == 0, "paintball view: clear")
	view.free()
	check(Projectiles.paint_color("nobody-here") == PaintballView.PAINT_DEFAULT, "paintball view: default paint colour without a team or player colour")


## PBZ-039: the host flight hits players through the lag-compensation rewind: a target crossing at
## 8 m/s, led as the shooter's screen showed it (150 ms view delay), is hit in the head or torso with
## the flight's rewind and missed without; the result point lies on the flight at the result time;
## the projectile radius is validated.
func test_projectile_hits() -> void:
	var config := PlayerConfig.load_default()
	var target := PoseHistory.new()
	for i in 121:
		var t := i * 1000.0 / 60.0
		target.record(t, Vector3(8.0 * t * 0.001, 0, -20), 0.0, 0.0, 0.0)
	var g := Ballistics.gravity(Balance.active(), 1.0)
	var origin := Vector3(0, 1.6, 0)
	var fire := 600.0
	var flight_sec := 0.35
	var results := {}
	for aim_height: float in [1.0, 1.48]:
		var seen := Vector3(8.0 * (fire + flight_sec * 1000.0 - 150.0) * 0.001, aim_height, -20)
		var v := (seen - origin - g * (0.5 * flight_sec * flight_sec)) / flight_sec
		for rewind: float in [150.0, 0.0]:
			var flight := ProjectileFlight.launch("shooter", 1, fire, origin, v, g, 8.0, rewind, Balance.active().projectile_radius)
			var result := {}
			var now := fire
			while result.is_empty() and now < fire + 1000.0:
				now += 1000.0 / 60.0
				result = flight.advance(null, now, null, {"target": target}, config)
			var on_path := result.is_empty() or (result.point as Vector3).distance_to(flight.position_at(float(result.time))) < 0.002
			results["%.2f/%d" % [aim_height, rewind]] = ("" if result.is_empty() else "%s %s %s" % [ProjectileFlight.KIND_NAMES[int(result.kind)],
				result.target, result.part]) + ("" if on_path else " off-path")
	check(str(results["1.00/150"]).begins_with("body target") and results["1.48/150"] == "head target head" and results["1.00/0"] == ""
		and results["1.48/0"] == "", "projectile hits: a lead on the shooter's screen hits with the rewind, misses without %s" % str(results))
	var was_host := Session.is_host
	Session.is_host = true  # host time = local ticks
	var now := Session.host_msec()
	Projectiles._note_fire_delay("delay-a", now - 90.0)
	Projectiles._note_fire_delay("delay-a", now - 70.0)
	var smallest := Projectiles.one_way_ms("delay-a")
	Projectiles._note_fire_delay("delay-a", now + 20.0)  # a stamp ahead of the host clock counts as 0
	Projectiles._note_fire_delay("delay-b", now - 40.0)
	Projectiles.fire_delays["delay-b"][0][0] = now - Projectiles.FIRE_DELAY_WINDOW_MS - 1.0  # too old: the round trip again
	Session.pings["delay-b"] = 120
	check(absf(smallest - 70.0) < 1.0 and is_equal_approx(Projectiles.one_way_ms("delay-a"), 0.0) and is_equal_approx(Projectiles.one_way_ms("delay-b"), 60.0)
		and is_equal_approx(Projectiles.rewind_ms("delay-b"), 160.0), "projectile hits: one-way delay = smallest recent fire-request delay, else half the round trip")
	Projectiles._note_fire_delay("delay-c", now - 300.0)
	check(is_equal_approx(Projectiles.rewind_ms("delay-c"), 250.0), "projectile hits: the rewind stays capped")
	Projectiles.fire_delays.clear()
	Session.pings.erase("delay-b")
	Session.is_host = was_host
	var balance := BalanceConfig.new()
	balance.projectile_radius = -0.01
	check(balance.validate().has("projectile_radius must be between 0 and 0.1 m"), "projectile hits: invalid projectile radius refused")


## PBZ-040 (CMB-06, CMB-20): the firing-order ledger releases results strictly in firing order, each
## exactly once, whatever order they arrive in (randomized); a later close hit waits for an earlier
## long shot; duplicates and unknown numbers release nothing; beyond CAPACITY the oldest shot is
## named for a forced miss.
func test_shot_ledger() -> void:
	var ledger := ShotLedger.new()
	for seq in [1, 2, 3]:
		ledger.add(seq)
	var early := ledger.resolve(2, {kind = ProjectileFlight.Kind.HEAD})  # the close shot lands first
	var dup := ledger.resolve(2, {kind = ProjectileFlight.Kind.WORLD})
	var unknown := ledger.resolve(9, {kind = ProjectileFlight.Kind.WORLD})
	var released := ledger.resolve(1, {kind = ProjectileFlight.Kind.EXPIRED})  # the long shot expires later
	check(early.is_empty() and dup.is_empty() and unknown.is_empty() and released.size() == 2 and int(released[0][0]) == 1
		and int(released[1][0]) == 2 and int(released[1][1].kind) == ProjectileFlight.Kind.HEAD and ledger.size() == 1,
		"shot ledger: a later close hit waits for the earlier long shot; duplicates and unknown shots release nothing")
	var rng := RandomNumberGenerator.new()
	rng.seed = 40
	var ok := true
	for trial in 50:
		var l := ShotLedger.new()
		var n := rng.randi_range(1, 120)
		var order: Array[int] = []
		for seq in range(1, n + 1):
			l.add(seq)
			order.append(seq)
		for i in range(order.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var swap := order[i]
			order[i] = order[j]
			order[j] = swap
		var out: Array[int] = []
		for seq in order:
			for pair: Array in l.resolve(seq, {kind = seq % 5}):
				out.append(int(pair[0]))
				ok = ok and int(pair[1].kind) == int(pair[0]) % 5
			l.resolve(seq, {kind = 0})  # repeated delivery
		ok = ok and out == range(1, n + 1) and l.size() == 0
	check(ok, "shot ledger: any arrival order releases every shot once, in firing order (50 random trials)")
	var full := ShotLedger.new()
	var named: Array[int] = []
	for seq in range(1, ShotLedger.CAPACITY + 3):
		var oldest := full.add(seq)
		if oldest >= 0:
			named.append(oldest)
			full.resolve(oldest, {kind = ProjectileFlight.Kind.EXPIRED, forced = true})
	check(named == [1, 2] and full.size() == ShotLedger.CAPACITY and full.add(5) == -1, "shot ledger: bounded, the oldest shot named for a forced miss, repeated numbers ignored")
	full.clear()
	check(full.size() == 0 and full.resolve(10, {kind = 0}).is_empty(), "shot ledger: cleared with the round")


## PBZ-040: terminal result records round-trip; 60 fit below the EOS limit; inconsistent records
## (player hit without a player, miss naming one, unknown kind, unusable point) are refused.
func test_result_codec() -> void:
	var hit := ResultCodec.decode(ResultCodec.encode(3, 70000, ProjectileFlight.Kind.HEAD, 5, 0, Vector3(1.5, 2.25, -3), false, false))
	var miss := ResultCodec.decode(ResultCodec.encode(260, 7, ProjectileFlight.Kind.WORLD, -1, -1, Vector3(4, 0, 4), true, true))
	check(int(hit.order) == 3 and int(hit.seq) == 70000 & 0xFFFF and int(hit.kind) == ProjectileFlight.Kind.HEAD and int(hit.target_order) == 5
		and int(hit.index) == 0 and (hit.point as Vector3) == Vector3(1.5, 2.25, -3) and not hit.forced and not hit.muzzle
		and int(miss.order) == 4 and int(miss.target_order) == -1 and int(miss.index) == -1 and miss.forced and miss.muzzle,
		"result codec: hits and misses round-trip (%s / %s)" % [str(hit), str(miss)])
	var packet := PackedByteArray()
	for i in ResultCodec.MAX_PER_PACKET:
		packet.append_array(ResultCodec.encode(i % 8, i, ProjectileFlight.Kind.BODY, (i + 1) % 8, 1, Vector3(i, 1, -i)))
	var over := packet.duplicate()
	over.append_array(ResultCodec.encode(0, 0, 0, -1, -1, Vector3.ZERO))
	var bad := packet.duplicate()
	bad.encode_u8(ResultCodec.RECORD_SIZE * 2 + 4, ResultCodec.NO_TARGET)  # a body hit without a player
	var no_target_hit := ResultCodec.encode(1, 1, ProjectileFlight.Kind.BODY, -1, 1, Vector3.ZERO)
	var miss_with_target := ResultCodec.encode(1, 1, ProjectileFlight.Kind.OUT, 2, -1, Vector3.ZERO)
	var bad_kind := ResultCodec.encode(1, 1, 9, -1, -1, Vector3.ZERO)
	var bad_point := ResultCodec.encode(1, 1, ProjectileFlight.Kind.WORLD, -1, -1, Vector3.ZERO)
	bad_point.encode_float(6, NAN)
	check(ResultCodec.decode_batch(packet).size() == ResultCodec.MAX_PER_PACKET and var_to_bytes(packet).size() + 16 <= EOS_PACKET_LIMIT
		and ResultCodec.decode_batch(over).is_empty() and ResultCodec.decode_batch(packet.slice(0, 20)).is_empty()
		and ResultCodec.decode_batch(bad).size() == ResultCodec.MAX_PER_PACKET - 1 and ResultCodec.decode(no_target_hit).is_empty()
		and ResultCodec.decode(miss_with_target).is_empty() and ResultCodec.decode(bad_kind).is_empty() and ResultCodec.decode(bad_point).is_empty(),
		"result codec: %d records = %d bytes (RPC argument %d B), oversized/partial packets and inconsistent records refused" % [
		ResultCodec.MAX_PER_PACKET, packet.size(), var_to_bytes(packet).size()])


## PBZ-040: a terminal result ends its ball by "user/seq16" key, and a broadcast arriving after the
## result never draws that shot; keys are remembered within a bound.
func test_paintball_results() -> void:
	var view := PaintballView.new()
	var g := Ballistics.gravity(Balance.active(), 1.0)
	view.add_ball(1000.0, Vector3.ZERO, Vector3(0, 0, -24), g, Vector3.ZERO, Color.RED, "a/1")
	view.add_ball(1000.0, Vector3.ZERO, Vector3(0, 0, -24), g, Vector3.ZERO, Color.RED, "a/2")
	var ended := view.end_ball("a/1")
	var early := view.end_ball("b/7")  # the result came first
	view.add_ball(1000.0, Vector3.ZERO, Vector3(0, 0, -24), g, Vector3.ZERO, Color.RED, "b/7")
	check(ended and not early and view.count() == 1 and view.ended_by_result == 1 and not view.end_ball(""),
		"paintball results: a result ends its ball; a late broadcast of an ended shot is not drawn")
	for i in PaintballView.MAX_ENDED_KEYS + 1:
		view.end_ball("c/%d" % i)
	view.add_ball(1000.0, Vector3.ZERO, Vector3(0, 0, -24), g, Vector3.ZERO, Color.RED, "c/0")
	check(view.count() == 2 and view._ended.size() == PaintballView.MAX_ENDED_KEYS, "paintball results: remembered keys bounded (oldest forgotten)")
	# A stamp unwrapped without a host clock (about -9.2e18 ms) would never advance: refused, and the
	# step and the host flight end such times instead of looping.
	view.add_ball(-9.2e18, Vector3.ZERO, Vector3(0, 0, -24), g, Vector3.ZERO, Color.RED, "d/1")
	view._stamp.append(9.0e18)
	view._fired.append(9.0e18)
	view._hops.append(0)
	view._t.append(9.0e18)
	view._origin.append(Vector3.ZERO)
	view._velocity.append(Vector3(0, 0, -24))
	view._gravity.append(g)
	view._offset.append(Vector3.ZERO)
	view._color.append(Color.RED)
	view._key.append("d/2")
	view.step(null, 9.0e18 + 5000.0)  # the two ordinary balls end at their lifetime, the huge one at once
	var flight := ProjectileFlight.launch("x", 1, 9.0e18, Vector3.ZERO, Vector3(0, 0, -24), g, 8.0)
	check(view.count() == 0 and int(flight.advance(null, 9.0e18 + 5000.0, null).get("kind", -1)) == ProjectileFlight.Kind.EXPIRED,
		"paintball results: unusable huge times refused or ended, never looped")
	view.free()


## PBZ-041 (CMB-01): five consecutive enemy hits on one target eliminate it exactly once.
func test_accuracy_chains() -> void:
	var chains := AccuracyChains.new(Balance.active().hits_to_eliminate)
	var early := false
	for i in 4:
		early = early or bool(chains.enemy_hit("a", "b").eliminated)
	check(not early and int(chains.chain_of("a").hits) == 4 and chains.hits_needed == 5,
		"accuracy chains: four consecutive hits do not eliminate (balance hits_to_eliminate = 5)")
	var fifth := chains.enemy_hit("a", "b")
	var after := chains.enemy_hit("a", "b")
	check(bool(fifth.eliminated) and int(fifth.hits) == 5 and not bool(after.eliminated) and int(after.hits) == 1,
		"accuracy chains: the fifth hit eliminates once and closes the chain; a later hit starts from one")
	chains.clear()
	for i in 3:
		chains.enemy_hit("a", "b")
	var other := chains.enemy_hit("a", "c")
	check(int(other.hits) == 1 and str(chains.chain_of("a").target) == "c", "accuracy chains: a hit on another enemy starts a new chain at one")
	chains.enemy_hit("b", "a")
	chains.enemy_hit("d", "c")
	chains.enemy_hit("e", "d")
	var ended := chains.end_player("c")
	check(ended == 2 and chains.chain_of("a").is_empty() and chains.chain_of("d").is_empty() and int(chains.chain_of("b").hits) == 1
		and chains.size() == 2, "accuracy chains: a death ends the chains aimed at the player, other chains continue")
	check(chains.end_player("e") == 1 and chains.chain_of("e").is_empty(), "accuracy chains: a death ends the player's own chain")
	check(not Combat.is_enemy("a", "a") and Combat.is_enemy("a", "b") and not Combat.is_enemy("", "b"),
		"accuracy chains: never an enemy of oneself; everyone else without teams")


## PBZ-042 (CMB-02, CMB-03): three consecutive headshots eliminate; a body hit breaks the headshot
## run but continues the hit chain; a headshot counts as one hit.
func test_headshot_chains() -> void:
	var b := Balance.active()
	var chains := AccuracyChains.new(b.hits_to_eliminate, b.headshots_to_eliminate)
	var seen := PackedStringArray()
	for i in 3:
		var r := chains.enemy_hit("a", "b", true)
		seen.append("%d/%d%s" % [int(r.hits), int(r.heads), "!" + str(r.cause) if bool(r.eliminated) else ""])
	check(chains.heads_needed == 3 and ",".join(seen) == "1/1,2/2,3/3!headshots" and chains.chain_of("a").is_empty(),
		"headshot chains: head, head, head eliminates on the third (each one general hit); got %s" % ",".join(seen))
	seen.clear()
	for head in [true, true, false, true, false]:
		var r := chains.enemy_hit("a", "b", head)
		seen.append("%d/%d%s" % [int(r.hits), int(r.heads), "!" + str(r.cause) if bool(r.eliminated) else ""])
	check(",".join(seen) == "1/1,2/2,3/0,4/1,5/0!hits", "headshot chains: head, head, body, head, body counts 1-5 and heads 1,2,0,1,0, eliminated at the fifth; got %s" % ",".join(seen))
	seen.clear()
	for head in [true, true, false, true]:
		chains.enemy_hit("a", "b", head)
	var both := chains.enemy_hit("a", "b", true)
	check(int(both.hits) == 5 and int(both.heads) == 2 and str(both.cause) == "hits", "headshot chains: head, head, body, head, head is a five-hit elimination")
	for head in [false, false, true, true]:
		chains.enemy_hit("a", "b", head)
	var at_once := chains.enemy_hit("a", "b", true)
	check(int(at_once.hits) == 5 and int(at_once.heads) == 3 and str(at_once.cause) == "headshots",
		"headshot chains: reaching both limits with one hit counts as the headshot elimination")
	chains.enemy_hit("a", "b", true)
	chains.enemy_hit("a", "b", true)
	var switched := chains.enemy_hit("a", "c", true)
	check(int(switched.hits) == 1 and int(switched.heads) == 1 and not bool(switched.eliminated),
		"headshot chains: headshots on another enemy start a new chain")


## PBZ-043 (CMB-04, CMB-05): misses, friendly hits, self-hits and hits on departed players interrupt
## the shooter's chain; a hit on another enemy starts a new chain; other shooters are untouched.
func test_chain_interruptions() -> void:
	var O := Combat.Outcome
	var body := ProjectileFlight.Kind.BODY
	check(Combat.outcome_of("a", {kind = ProjectileFlight.Kind.WORLD}, true, false) == O.MISS
		and Combat.outcome_of("a", {kind = ProjectileFlight.Kind.OUT}, true, false) == O.MISS
		and Combat.outcome_of("a", {kind = ProjectileFlight.Kind.EXPIRED}, true, false) == O.MISS
		and Combat.outcome_of("a", {kind = body, target = "b", forced = true}, true, false) == O.MISS
		and Combat.outcome_of("a", {kind = body}, true, false) == O.MISS
		and Combat.outcome_of("a", {kind = body, target = "a"}, true, false) == O.SELF
		and Combat.outcome_of("a", {kind = ProjectileFlight.Kind.HEAD, target = "b"}, false, false) == O.GONE
		and Combat.outcome_of("a", {kind = body, target = "b"}, true, true) == O.FRIENDLY
		and Combat.outcome_of("a", {kind = ProjectileFlight.Kind.HEAD, target = "b"}, true, false) == O.ENEMY_HIT,
		"chain interruptions: world, out, expired, forced and target-less results are misses; self, departed, friendly and enemy hits told apart")
	var was_host := Session.is_host
	Session.is_host = true
	Combat._reset()
	var trail := PackedStringArray()
	var record := func(attacker: String, chain: Dictionary) -> void:
		if attacker == "a":
			trail.append("%d/%d" % [int(chain.hits), int(chain.heads)])
	Combat.chain_changed.connect(record)
	for i in 4:
		Combat.apply("a", O.ENEMY_HIT, "b", false)
	Combat.apply("x", O.ENEMY_HIT, "b", false)  # another shooter
	Combat.apply("a", O.MISS, "", false)
	var after_miss := Combat.apply("a", O.ENEMY_HIT, "b", false)
	check(",".join(trail) == "1/0,2/0,3/0,4/0,0/0,1/0" and int(after_miss.hits) == 1 and int(Combat.chains.chain_of("x").hits) == 1,
		"chain interruptions: four hits, miss, hit: the miss resets the chain and a new one begins at one; other shooters untouched (CMB-04); got %s" % ",".join(trail))
	trail.clear()
	Combat.chains.clear()
	for outcome in [O.MISS, O.FRIENDLY, O.SELF, O.GONE]:
		Combat.apply("a", O.ENEMY_HIT, "b", true)
		Combat.apply("a", O.ENEMY_HIT, "b", true)
		Combat.apply("a", outcome, "c", true)
	check(",".join(trail) == "1/1,2/2,0/0,1/1,2/2,0/0,1/1,2/2,0/0,1/1,2/2,0/0" and Combat.chains.chain_of("a").is_empty(),
		"chain interruptions: a miss, friendly hit, self-hit or hit on a departed player resets both counters (two heads never become three); got %s" % ",".join(trail))
	trail.clear()
	for i in 4:
		Combat.apply("a", O.ENEMY_HIT, "b", false)
	var switched := Combat.apply("a", O.ENEMY_HIT, "c", false)
	var back := Combat.apply("a", O.ENEMY_HIT, "b", false)
	check(str(switched.target) == "c" and int(switched.hits) == 1 and int(back.hits) == 1 and not bool(back.eliminated),
		"chain interruptions: hitting another enemy starts a new chain; the previous target's chain does not resume (CMB-05)")
	Combat.chains.clear()
	var eliminations := int(Combat.stats.eliminations)
	for i in 6:
		Combat.apply("a", O.FRIENDLY, "b", i < 3)
	check(Combat.chains.chain_of("a").is_empty() and int(Combat.stats.eliminations) == eliminations,
		"chain interruptions: friendly hits never build a chain or eliminate (CMB-05)")
	Combat.chain_changed.disconnect(record)
	Combat._reset()
	Session.is_host = was_host


## PBZ-044 (CMB-07): one death per life, chains bound to a life, shots fired at an earlier life stale.
func test_life_bound_deaths() -> void:
	# PBZ-053: these deaths respawn at once (developer timing), as before the countdown existed.
	var saved_respawn := MatchPhases.test_timings.duplicate()
	MatchPhases.test_timings = {respawn = 0.0, protection = 0.0}
	var O := Combat.Outcome
	var hit := {kind = ProjectileFlight.Kind.BODY, target = "b", fired = 1000.0}
	check(Combat.outcome_of("a", hit, true, false, 1500.0) == O.STALE and Combat.outcome_of("a", hit, true, false, 900.0) == O.ENEMY_HIT
		and Combat.outcome_of("a", {kind = ProjectileFlight.Kind.BODY, target = "b"}, true, false, 1500.0) == O.ENEMY_HIT
		and Combat.outcome_of("a", hit, true, true, 1500.0) == O.FRIENDLY,
		"life-bound deaths: an enemy hit from a shot fired before the target's current life began is stale")
	var chains := AccuracyChains.new(5, 3)
	for i in 4:
		chains.enemy_hit("a", "b", false, 1)
	var next := chains.enemy_hit("a", "b", false, 2)
	check(int(next.hits) == 1 and int(next.life) == 2 and not bool(next.eliminated), "life-bound deaths: a chain belongs to one life of its target")
	var was_host := Session.is_host
	var saved := GameState.ids.capture()
	Session.is_host = true
	Combat._reset()
	var deaths := [0]
	var on_kill := func(_victim: String, _attacker: String, _cause: StringName, _event: int) -> void: deaths[0] += 1
	Combat.eliminated.connect(on_kill)
	for i in 4:
		Combat.apply("a", O.ENEMY_HIT, "b", false)
		Combat.apply("c", O.ENEMY_HIT, "b", true)
	Combat.apply("a", O.ENEMY_HIT, "b", false)  # a's fifth hit: b dies
	Combat._on_player_eliminated("b", &"hits")  # as WorldSync reports it in a match: chains end, next life begins
	var late := {kind = ProjectileFlight.Kind.HEAD, target = "b", fired = Session.host_msec() - 50.0}  # c's shot, fired before
	var outcome := Combat.outcome_of("c", late, true, false, float(Combat._life_since.get("b", -INF)))
	Combat.apply("c", outcome, "b", true)
	check(deaths[0] == 1 and outcome == O.STALE and Combat.chains.chain_of("c").is_empty() and int(Combat.stats.stale_hits) == 1
		and Combat.is_dead("b", 0), "life-bound deaths: simultaneous final shots of two attackers give one death; the later shot, fired at the dead life, is stale")
	var duplicates := int(Combat.stats.duplicate_deaths)
	Combat._eliminate("b", "c", &"hits", 0)
	check(deaths[0] == 1 and int(Combat.stats.duplicate_deaths) == duplicates + 1, "life-bound deaths: a life is eliminated at most once")
	for i in Combat.MAX_DEAD_LIVES + 10:
		Combat._mark_dead("p%d" % i, 1)
	check(Combat._dead.size() == Combat.MAX_DEAD_LIVES and not Combat.is_dead("p0", 1) and Combat.is_dead("p%d" % (Combat.MAX_DEAD_LIVES + 9), 1),
		"life-bound deaths: remembered lives bounded, oldest forgotten")
	Combat.eliminated.disconnect(on_kill)
	Combat._reset()
	GameState.ids.restore(saved)
	Session.is_host = was_host
	MatchPhases.test_timings = saved_respawn


## PBZ-045 (CMB-10, CMB-11): the incoming direction is the ball's velocity at the contact (its arc
## included); the push is the constant base impact along it, nothing without a world or as a client.
func test_impact_direction() -> void:
	var g := Vector3(0, -9.8, 0)
	var flight := ProjectileFlight.launch("a", 1, 1000.0, Vector3.ZERO, Vector3(0, 0, -24), g, 8.0)
	check(flight.velocity_at(1000.0).is_equal_approx(Vector3(0, 0, -24)) and flight.velocity_at(2000.0).is_equal_approx(Vector3(0, -9.8, -24)),
		"impact direction: the ball's velocity at the contact follows its arc")
	var b := Balance.active()
	var base := b.impact_velocity(flight.velocity_at(2000.0), 0, 0)
	var again := b.impact_velocity(flight.velocity_at(2000.0) * 3.0, 0, 0)
	check(is_equal_approx(base.length(), b.base_impact_delta_v) and base.normalized().is_equal_approx(flight.velocity_at(2000.0).normalized())
		and base.is_equal_approx(again) and base.y < 0.0, "impact direction: the base impact along the incoming direction, independent of the ball's speed")
	var was_host := Session.is_host
	Session.is_host = false
	var as_client := Combat.knock("a", "b", Vector3(1, 0, 0))
	Session.is_host = true
	var no_world := Combat.knock("a", "b", Vector3(1, 0, 0))
	Session.is_host = was_host
	check(as_client == Vector3.ZERO and no_world == Vector3.ZERO, "impact direction: only the host pushes, and only players in the match world")


## PBZ-046 (CMB-12): the attacker's Knockback and the target's Resistance levels scale the push by the
## BALANCE.md §4 formula: diminishing resistance, never immunity, an attacker can counter it, clamped
## with a diagnostic beyond the envelope.
func test_knockback_levels() -> void:
	var b := Balance.active()
	var was_host := Session.is_host
	Session.is_host = true
	var dir := Vector3(1, -0.1, 0)
	var size := func(attack: int, resist: int) -> float:
		Builds.set_levels("ka", {BalanceIds.Upgrade.KNOCKBACK: attack} if attack > 0 else {})
		Builds.set_levels("kb", {BalanceIds.Upgrade.RESISTANCE: resist} if resist > 0 else {})
		return Combat.impact_for("ka", "kb", dir).length()
	var base := b.base_impact_delta_v
	var table := [[0, 0, 1.0], [4, 0, 2.0], [0, 4, 0.5], [4, 4, 1.0], [8, 4, 1.5]]
	var table_ok := true
	for row: Array in table:
		table_ok = table_ok and absf(size.call(row[0], row[1]) - base * float(row[2])) < 0.0001
	check(table_ok, "knockback levels: the BALANCE.md §4 table (100, 200, 50, 100, 150 %)")
	var last := INF
	var last_step := INF
	var diminishing := true
	for r in [0, 4, 8, 12, 16, 20]:
		var v: float = size.call(0, r)
		diminishing = diminishing and v < last and (last - v < last_step or last == INF)
		if last != INF:
			last_step = last - v
		last = v
	check(diminishing and size.call(0, 2000000000) > 0.0, "knockback levels: each Resistance level reduces less than the one before; never immune")
	check(absf(size.call(40, 40) - base) < 0.0001 and size.call(44, 40) > base, "knockback levels: an attacker with more Knockback counters any Resistance")
	var along: Vector3 = Combat.impact_for("ka", "kb", dir)
	check(along.normalized().is_equal_approx(dir.normalized()), "knockback levels: the direction is unchanged")
	var clamps := int(Combat.stats.knockback_clamps)
	Builds.set_levels("ka", {BalanceIds.Upgrade.KNOCKBACK: 1000})
	Builds.set_levels("kb", {})
	Combat.knock("ka", "kb", dir)
	check(absf(Combat.impact_for("ka", "kb", dir).length() - b.max_impact_delta_v) < 0.0001 and int(Combat.stats.knockback_clamps) == clamps + 1,
		"knockback levels: beyond the envelope the push is limited to max_impact_delta_v with a diagnostic")
	Builds.set_levels("ka", {})
	Builds.set_levels("kb", {})
	Session.is_host = was_host


## PBZ-047 (CMB-13): a teammate's ball pushes with the shared formula (friendly boosting) but never
## counts: any number of friendly hits or headshots leaves no chain and no elimination, and a
## friendly hit interrupts the shooter's chain on an enemy.
func test_friendly_knockback() -> void:
	var body := ProjectileFlight.Kind.BODY
	var head := ProjectileFlight.Kind.HEAD
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	Groups.config.teams_enabled = true
	Groups.teams = {fa = 0, fb = 0, fc = 1}
	check(Combat.pushes("fa", {kind = body, target = "fb"}, true) and Combat.pushes("fa", {kind = head, target = "fb"}, true)
		and Combat.pushes("fa", {kind = body, target = "fc"}, true) and not Combat.pushes("fa", {kind = body, target = "fb"}, false)
		and not Combat.pushes("fa", {kind = ProjectileFlight.Kind.WORLD, target = ""}, true),
		"friendly knockback: body and head impacts push teammates and enemies alike; not departed players or misses")
	check(Combat.outcome_of("fa", {kind = head, target = "fb"}, true, Groups.are_teammates("fa", "fb")) == Combat.Outcome.FRIENDLY
		and Combat.outcome_of("fa", {kind = head, target = "fc"}, true, Groups.are_teammates("fa", "fc")) == Combat.Outcome.ENEMY_HIT,
		"friendly knockback: a teammate's hit is FRIENDLY, an opponent's an enemy hit")
	var was_host := Session.is_host
	Session.is_host = true  # Builds levels are host-owned
	Builds.set_levels("fa", {BalanceIds.Upgrade.KNOCKBACK: 4})
	Builds.set_levels("fb", {BalanceIds.Upgrade.RESISTANCE: 4})
	var up := Vector3(0.2, 1, 0)
	var boost: Vector3 = Combat.impact_for("fa", "fb", up)
	Builds.set_levels("fb", {})
	var plain: Vector3 = Combat.impact_for("fa", "fb", up)
	check(absf(boost.length() - Balance.active().base_impact_delta_v) < 0.0001 and boost.normalized().is_equal_approx(up.normalized())
		and absf(plain.length() - 2.0 * Balance.active().base_impact_delta_v) < 0.0001,
		"friendly knockback: the shared formula (shooter's Knockback, teammate's Resistance), upward boosts included; got %s, %s" % [str(boost), str(plain)])
	Builds.set_levels("fa", {})
	Combat._reset()
	var eliminations := int(Combat.stats.eliminations)
	var announced: Array = []
	var listen := func(victim: String, _attacker: String, _cause: StringName, _event: int) -> void: announced.append(victim)
	Combat.eliminated.connect(listen)
	for i in 6:
		Combat.apply("fa", Combat.Outcome.FRIENDLY, "fb", false)
	for i in 4:
		Combat.apply("fa", Combat.Outcome.FRIENDLY, "fb", true)
	check(Combat.chains.chain_of("fa").is_empty() and int(Combat.stats.eliminations) == eliminations and announced.is_empty(),
		"friendly knockback: six friendly hits and four friendly headshots build no chain and eliminate no one")
	for i in 4:
		Combat.apply("fa", Combat.Outcome.ENEMY_HIT, "fc", false)
	Combat.apply("fa", Combat.Outcome.FRIENDLY, "fb", false)
	var next := Combat.apply("fa", Combat.Outcome.ENEMY_HIT, "fc", false)
	check(int(next.hits) == 1 and not bool(next.eliminated), "friendly knockback: a friendly hit interrupts the shooter's chain on an enemy")
	Combat.eliminated.disconnect(listen)
	Combat._reset()
	Session.is_host = was_host
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled


## PBZ-048 (CMB-14): a ball that comes back to its shooter hits it once armed (clear of its volumes
## and beyond its reach); fired downwards, through its own arms or while backing away it never
## does; the self-hit pushes with the shared formula and is a SELF outcome: no chain, no elimination.
func test_self_hits() -> void:
	var config := PlayerConfig.load_default()
	var g := Vector3(0, -12, 0)
	var still := func(at: Vector3, speed := Vector3.ZERO) -> PoseHistory:
		var h := PoseHistory.new()
		for i in 600:
			var t := float(i) * 1000.0 / 60.0
			h.record(t, at + speed * t * 0.001, 0.0, 0.0, 0.0)
		return h
	var eye := Vector3(0, config.eye_height, 0)
	var fly := func(velocity: Vector3, targets: Dictionary, until := 8000.0) -> Dictionary:
		var flight := ProjectileFlight.launch("s", 1, 0.0, eye, velocity, g, 8.0, 0.0, Balance.active().projectile_radius)
		return flight.advance(null, until, null, targets, config)
	var up: Dictionary = fly.call(Vector3(0, 24, 0), {"s": still.call(Vector3.ZERO)})
	check(int(up.get("kind", -1)) == ProjectileFlight.Kind.HEAD and str(up.get("target", "")) == "s" and absf(float(up.get("time", 0.0)) - 4000.0) < 200.0,
		"self hits: a ball fired straight up falls back on its shooter's head after about 4 s; got %s" % str(up))
	var down: Dictionary = fly.call(Vector3(0.5, -24, 0), {"s": still.call(Vector3.ZERO)}, 3000.0)
	var through_arms: Dictionary = fly.call(Vector3(17, -17, 0), {"s": still.call(Vector3.ZERO)}, 3000.0)
	var ahead: Dictionary = fly.call(Vector3(24, 0, 0), {"s": still.call(Vector3.ZERO), "t": still.call(Vector3(10, 0, 0))})
	var backing: Dictionary = fly.call(Vector3(24, 0, 0), {"s": still.call(Vector3.ZERO, Vector3(-10, 0, 0))}, 3000.0)
	check(str(down.get("target", "")) == "" and str(through_arms.get("target", "")) == "" and str(ahead.get("target", "")) == "t"
		and str(backing.get("target", "")) == "",
		"self hits: its own body never stops a shot fired downwards, through its arms, ahead or while backing away; got %s / %s / %s / %s" % [
			str(down.get("target")), str(through_arms.get("target")), str(ahead.get("target")), str(backing.get("target"))])
	var arming := ProjectileFlight.launch("s", 2, 0.0, eye, Vector3(24, 0, 0), g, 8.0)
	var history: PoseHistory = still.call(Vector3.ZERO)
	arming.advance(null, 40.0, null, {"s": history}, config)
	var near := arming.self_armed
	arming.advance(null, 120.0, null, {"s": history}, config)
	check(not near and arming.self_armed, "self hits: the ball arms only once beyond its shooter's reach (%.2f m)" % config.standing_height)
	# Fired at 85°, the ball comes down 8 m away: the shooter teleported there (its history restarts) is hit.
	var arc := Vector3(24 * cos(deg_to_rad(85.0)), 24 * sin(deg_to_rad(85.0)), 0)
	var head_y := config.stickman().head_center_height(config.standing_height)
	var down_t := (arc.y + sqrt(arc.y * arc.y - 2.0 * 12.0 * (head_y - config.eye_height))) / 12.0
	var spot := Vector3(arc.x * down_t, 0, 0)
	var moved := PoseHistory.new()
	for i in 600:
		var t := float(i) * 1000.0 / 60.0
		moved.record(t, Vector3.ZERO if t < 300.0 else spot, 0.0, 0.0, 0.0)
	var landed: Dictionary = fly.call(arc, {"s": moved})
	check(str(landed.get("target", "")) == "s" and int(landed.get("kind", -1)) == ProjectileFlight.Kind.HEAD,
		"self hits: fired at 85°, the ball comes down on its shooter waiting %.1f m away; got %s" % [spot.x, str(landed)])
	check(Combat.pushes("s", {kind = ProjectileFlight.Kind.HEAD, target = "s"}, true)
		and Combat.outcome_of("s", {kind = ProjectileFlight.Kind.HEAD, target = "s"}, true, false) == Combat.Outcome.SELF,
		"self hits: a self-hit pushes and is a SELF outcome")
	var was_host := Session.is_host
	Session.is_host = true
	Builds.set_levels("s", {BalanceIds.Upgrade.KNOCKBACK: 4, BalanceIds.Upgrade.RESISTANCE: 4})
	var incoming := Vector3(0.2, -24, 0)
	var push: Vector3 = Combat.impact_for("s", "s", incoming)
	Builds.set_levels("s", {})
	check(absf(push.length() - Balance.active().base_impact_delta_v) < 0.0001 and push.normalized().is_equal_approx(incoming.normalized()),
		"self hits: the shared formula with the shooter's own Knockback and Resistance, along the ball (downwards)")
	Combat._reset()
	var eliminations := int(Combat.stats.eliminations)
	for i in 2:
		Combat.apply("s", Combat.Outcome.ENEMY_HIT, "e", true)
	Combat.apply("s", Combat.Outcome.SELF, "s", true)
	var chain_after := Combat.chains.chain_of("s")
	for i in 6:
		Combat.apply("s", Combat.Outcome.SELF, "s", i % 2 == 0)
	check(chain_after.is_empty() and Combat.chains.chain_of("s").is_empty() and int(Combat.stats.eliminations) == eliminations,
		"self hits: a self-hit interrupts the shooter's chain (two headshots never become three); repeated self-hits never eliminate")
	Combat._reset()
	Session.is_host = was_host


## PBZ-049 (CMB-15 to CMB-17): the last opposing hitter is kept through a fall of any length, cleared
## only by 3 s continuously on stable ground (one airborne frame restarts it), a death or a team
## change; environmental deaths are credited to it once per life, uncredited without an eligible
## opponent; friendly, self and stale impacts never replace it.
func test_fall_attribution() -> void:
	# PBZ-053: these deaths respawn at once (developer timing), as before the countdown existed.
	var saved_respawn := MatchPhases.test_timings.duplicate()
	MatchPhases.test_timings = {respawn = 0.0, protection = 0.0}
	var fa := FallAttribution.new(3.0)
	fa.hit("v", "a", 1, 1000.0)
	for i in 1800:  # a 30 s fall, sampled at 60 Hz
		fa.ground("v", false, 1000.0 + float(i) * 1000.0 / 60.0)
	check(fa.attacker_of("v", 1) == "a" and fa.attacker_of("v", 2) == "", "fall attribution: a 30 s fall keeps the last opponent (no short timeout); another life has none")
	var t := 40000.0
	var cleared := false
	for i in 170:  # 2.8 s on stable ground, then one airborne frame
		cleared = fa.ground("v", true, t) or cleared
		t += 1000.0 / 60.0
	fa.ground("v", false, t)
	for i in 170:
		t += 1000.0 / 60.0
		cleared = fa.ground("v", true, t) or cleared
	check(not cleared and fa.attacker_of("v", 1) == "a", "fall attribution: 2.8 s on ground, a jump, 2.8 s again: still attributed (continuous time only)")
	for i in 20:
		t += 1000.0 / 60.0
		cleared = fa.ground("v", true, t) or cleared
	check(cleared and fa.attacker_of("v", 1) == "", "fall attribution: cleared after 3 s continuously on stable ground")
	fa.hit("v", "a", 1, t)
	fa.hit("v", "b", 1, t + 10.0)
	check(fa.attacker_of("v", 1) == "b" and fa.forget_where(func(_victim: String, attacker: String) -> bool: return attacker == "b") == 1
		and fa.size() == 0, "fall attribution: the latest opponent replaces the previous; a relationship change clears it")
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	Groups.config.teams_enabled = true
	Groups.teams = {fa = 0, fb = 0, fc = 1}
	Session.is_host = true
	Combat._reset()
	for user: String in ["fa", "fb", "fc"]:
		Session.roster[user] = {name = user}
		Combat.begin_life(user)
	var deaths: Array = []
	var listen := func(victim: String, attacker: String, cause: StringName, event: int) -> void: deaths.append([victim, attacker, cause, event])
	Combat.eliminated.connect(listen)
	var now := Session.host_msec()
	check(Combat.record_impact("fc", "fa", now) and not Combat.record_impact("fb", "fa", now) and not Combat.record_impact("fa", "fa", now)
		and Combat.attribution.attacker_of("fa", GameState.life_of("fa")) == "fc",
		"fall attribution: an enemy impact attributes; a later friendly or self impact does not replace it")
	check(not Combat.record_impact("fc", "fb", float(Combat._life_since["fb"]) - 1.0) and Combat.attribution.attacker_of("fb", GameState.life_of("fb")) == "",
		"fall attribution: a ball fired before the victim's current life never attributes")
	Combat.record_impact("fa", "fc", now)
	var life_fa := GameState.life_of("fa")
	Combat._on_player_eliminated("fa", &"void")  # fa knocked off by fc
	Combat._on_player_eliminated("fb", &"void")  # fb fell alone (only a teammate pushed it)
	var duplicates := int(Combat.stats.duplicate_deaths)
	check(deaths.size() == 2 and deaths[0][0] == "fa" and deaths[0][1] == "fc" and deaths[0][2] == &"void" and deaths[1][1] == ""
		and int(deaths[0][3]) > 0 and int(deaths[1][3]) > int(deaths[0][3]) and GameState.life_of("fa") == life_fa + 1
		and Combat.is_dead("fa", life_fa) and Combat.attribution.attacker_of("fa", life_fa + 1) == "",
		"fall attribution: fc credited for knocking fa off, fb's lone fall uncredited, unique events, a new life without attribution; got %s" % str(deaths))
	Combat._mark_dead("fc", GameState.life_of("fc"))
	Combat._environmental_death("fc", &"void")
	check(int(Combat.stats.duplicate_deaths) == duplicates + 1, "fall attribution: a life that already died is not announced twice")
	Combat._reset()
	Combat.begin_life("fa")
	Combat.record_impact("fc", "fa", Session.host_msec())
	Groups.teams = {fa = 0, fb = 0, fc = 0}
	Combat._on_relationships()
	var after_switch := Combat.attribution.attacker_of("fa", GameState.life_of("fa"))
	Groups.teams = {fa = 0, fb = 0, fc = 1}
	Combat.record_impact("fc", "fa", Session.host_msec())
	Session.roster.erase("fc")
	var left := Combat._environmental_death("fa", &"void")
	check(after_switch == "" and left == "", "fall attribution: cleared when the attacker becomes a teammate; uncredited when the attacker left the session")
	Combat.eliminated.disconnect(listen)
	for user: String in ["fa", "fb", "fc"]:
		Session.roster.erase(user)
	Combat._reset()
	GameState.ids.restore(saved_ids)
	Session.is_host = was_host
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	MatchPhases.test_timings = saved_respawn


## The terrain the reach analysis of a generated definition saw: without the pieces placed after
## it (PBZ-096 pads, PBZ-100 portal frames).
func _reach_terrain(def: Dictionary) -> Array:
	var late: Array = []
	for f: Dictionary in def["features"]:
		if str(f["kind"]) in ["pad", "portal"]:
			late.append_array(GenFeatureStage.feature_pieces(f))
	return (def["terrain"] as Array).filter(func(piece: Dictionary) -> bool: return not late.has(piece))


## PBZ-100 (PROCEDURAL_GENERATION.md §7, GAME.md §9.2, GEN-10): portal transform mathematics. The
## link transform carries the entry's centre to the exit's, a motion into the entry out of the
## exit, keeps speeds and the up direction, inverts its partner's, keeps a body's right on its
## right and turns facings like velocities. Crossings count only from the front through the
## opening; tracing follows segments through portals with a bounded number of hops, never
## re-enters the exit it left, and stops at the next opening past its budget; the topology is
## checked (every portal leads to another and is the exit of exactly one).
func test_portal_math() -> void:
	var size := Vector3(PortalKit.WIDTH, PortalKit.HEIGHT, PortalKit.POCKET)
	var a := FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0")
	var b := FeatureKit.portal("portal1", Vector3(20, 6, -8), size, 1.1, "portal0", "r0")
	var t_ab := PortalKit.link_transform(a, b)
	var t_ba := PortalKit.link_transform(b, a)
	var fa := PortalKit.frame(a)
	var fb := PortalKit.frame(b)
	var near := func(u: Vector3, v: Vector3) -> bool: return u.distance_to(v) < 1e-4
	var v := Vector3(3, -2, -7)
	var transform_ok: bool = (near.call(t_ab * (a["center"] as Vector3), b["center"]) and near.call(t_ab.basis * -fa.basis.z, fb.basis.z)
		and absf((t_ab.basis * v).length() - v.length()) < 1e-4 and near.call(t_ab.basis * Vector3.UP, Vector3.UP)
		and near.call(t_ab.basis * fa.basis.x, -fb.basis.x) and (fb.affine_inverse() * (t_ab * Vector3(0.3, 1.0, -0.2))).distance_to(Vector3(-0.3, 1.0, 0.2)) < 1e-4)
	for q: Vector3 in [Vector3(0.4, 1.2, -0.3), Vector3(-1, 2.5, 0.5), Vector3(5, -3, 2)]:
		transform_ok = transform_ok and near.call(t_ba * (t_ab * q), q) and near.call(t_ab.basis * (t_ba.basis * q), q)
	for yaw: float in [-2.5, 0.0, 0.7, 3.0]:
		var mapped := t_ab.basis * (Basis(Vector3.UP, yaw) * Vector3.FORWARD)
		transform_ok = transform_ok and near.call(mapped, Basis(Vector3.UP, PortalKit.map_yaw(a, b, yaw)) * Vector3.FORWARD)
	check(transform_ok, "portals: the link transform maps the entry's centre and inward motion onto the exit's centre and outward motion, keeps speeds, up and a body's right, inverts its partner's; facings turn like velocities")
	# Crossings of portal0 (at the origin, facing +Z; opening |x| <= 1.1, 0 <= y <= 3).
	var middle: float = PortalKit.crossing(a, Vector3(0, 1, 2), Vector3(0, 1, -1))
	var rotated: float = PortalKit.crossing(b, fb * Vector3(0.2, 1.5, 1), fb * Vector3(0.2, 1.5, -1))
	var refused: Array = [PortalKit.crossing(a, Vector3(0, 1, -1), Vector3(0, 1, 2)), PortalKit.crossing(a, Vector3(1.5, 1, 2), Vector3(1.5, 1, -1)),
		PortalKit.crossing(a, Vector3(0, 3.2, 1), Vector3(0, 3.2, -1)), PortalKit.crossing(a, Vector3(0, -0.2, 1), Vector3(0, -0.2, -1)),
		PortalKit.crossing(a, Vector3(-2, 1, 0), Vector3(2, 1, 0)), PortalKit.crossing(a, Vector3(0, 1, 0), Vector3(0, 1, -1)),
		PortalKit.crossing(a, Vector3(0, 1, 2), Vector3(0, 1, 1)), PortalKit.crossing(b, Vector3(0, 1, 2), Vector3(0, 1, -1))]
	var crossing_ok := (absf(middle - 2.0 / 3.0) < 1e-5 and absf(rotated - 0.5) < 1e-4 and refused.all(func(t: float) -> bool: return is_nan(t))
		and absf(float(PortalKit.crossing(a, Vector3(1.5, 1, 2), Vector3(1.5, 1, -1), 0.5)) - 2.0 / 3.0) < 1e-5
		and is_nan(float(PortalKit.crossing(a, Vector3(1.0, 1, 2), Vector3(1.0, 1, -1), -0.2)))
		and float(PortalKit.crossing(a, Vector3(0, 1, 1), Vector3(0, 1, 0))) == 1.0)
	check(crossing_ok, "portals: a crossing counts from the front through the opening only (not from behind, beside, above, below, along the plane, from the plane or short of it), rotated portals alike, with a margin widening or narrowing the opening; got %.4f, %.4f, %s" % [
		middle, rotated, str(refused)])
	# Tracing through a pair (with a non-portal feature in the list).
	var net := PortalNetwork.of([FeatureKit.fan("fan0", Vector3(9, 0.25, 9), Vector3(2.5, 8, 2.5), 0.0, 9.0), a, b])
	var through := net.trace(Vector3(0, 1, 1), Vector3(0, 1, -1))
	var out_end: Vector3 = through["end"]
	var onward := net.trace(out_end, out_end + fb.basis.z * 5.0)
	var back_in := net.trace(fb * Vector3(0, 1, 1), fb * Vector3(0, 1, -1))
	var trace_ok: bool = (net.size() == 2 and net.exits == PackedInt32Array([1, 0]) and through["hops"] == PackedInt32Array([0]) and not through["stopped"]
		and near.call(out_end, fb * Vector3(0, 1, 1)) and near.call((through["points"] as PackedVector3Array)[0], Vector3(0, 1, 0))
		and (through["transform"] as Transform3D).is_equal_approx(t_ab) and (onward["hops"] as PackedInt32Array).is_empty()
		and back_in["hops"] == PackedInt32Array([1]) and near.call(back_in["end"], Vector3(0, 1, 1))
		and absf(net.map_yaw(0, 0.0) - PortalKit.map_yaw(a, b, 0.0)) < 1e-6
		and (net.trace(Vector3(0, 1, -1), Vector3(0, 1, 2))["hops"] as PackedInt32Array).is_empty())
	# Two portals facing each other 4 m apart: a long segment loops, bounded by the hop budget (the
	# quantized half turn of the second portal's yaw bends each loop by a milliradian or so).
	var c := FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0")
	var d := FeatureKit.portal("portal1", Vector3(0, 0, 4), size, PI, "portal0", "r0")
	var loop := PortalNetwork.of([c, d])
	var bounded := loop.trace(Vector3(0, 1, 1), Vector3(0, 1, -30))
	var long := loop.trace(Vector3(0, 1, 1), Vector3(0, 1, -30), 100)
	var loop_ok: bool = (bounded["stopped"] and (bounded["hops"] as PackedInt32Array).size() == PortalNetwork.MAX_HOPS
		and (bounded["end"] as Vector3).distance_to(Vector3(0, 1, 0)) < 0.05 and not long["stopped"] and (long["hops"] as PackedInt32Array).size() == 8
		and (long["end"] as Vector3).distance_to(Vector3(0, 1, 2)) < 0.25)
	# The nearest of two openings on one line.
	var e := FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0")
	var f := FeatureKit.portal("portal1", Vector3(0, 0, -5), size, 0.0, "portal0", "r0")
	var first := PortalNetwork.of([f, e]).first_crossing(Vector3(0, 1, 1), Vector3(0, 1, -10))
	check(trace_ok and loop_ok and int(first.get("index", -1)) == 1 and absf(float(first.get("t", 0.0)) - 1.0 / 11.0) < 1e-5,
		"portals: a segment traced through a portal ends beyond its exit with the link transform, never re-enters the exit it left, enters only from the front; facing portals loop at most %d hops per segment and then stop at the next opening; the nearest opening is crossed first; got %s, %s" % [
			PortalNetwork.MAX_HOPS, str(bounded), str(long["hops"])])
	# Topology and records.
	var ring: Array = [FeatureKit.portal("portal2", Vector3(30, 0, 0), size, 0.0, "portal3", "r0"),
		FeatureKit.portal("portal3", Vector3(40, 0, 0), size, 0.0, "portal4", "r0"), FeatureKit.portal("portal4", Vector3(50, 0, 0), size, 0.0, "portal2", "r0")]
	var listed: Array = [a, b] + ring
	var hostile: Array = []
	for change: Array in [["link", "portal0"], ["link", "portal9"], ["link", ""], ["link", 3], ["size", Vector3(0.5, 3, 0.9)],
			["size", Vector3(2.2, 9, 0.9)], ["size", Vector3(2.2, 3, 0.2)], ["yaw", NAN], ["region", 2], ["link", null]]:
		var record := (a as Dictionary).duplicate()
		if change[1] == null:
			record.erase(change[0])
		else:
			record[change[0]] = change[1]
		hostile.append([record, b] + ring)
	var two_in := (ring[2] as Dictionary).duplicate()
	two_in["link"] = "portal3"  # portal3 the exit of two, portal2 of none
	hostile.append([a, b, ring[0], ring[1], two_in])
	var many: Array = []
	for k in FeatureKit.MAX_PORTALS + 1:
		many.append(FeatureKit.portal("portal%d" % k, Vector3(k * 10.0, 0, 0), size, 0.0, "portal%d" % ((k + 1) % (FeatureKit.MAX_PORTALS + 1)), "r0"))
	hostile.append(many)
	var all_refused := true
	for features: Array in hostile:
		all_refused = all_refused and FeatureKit.features_error(features) != ""
	check(FeatureKit.features_error(listed) == "" and all_refused and PortalKit.groups(listed) == [PackedInt32Array([0, 1]), PackedInt32Array([2, 3, 4])]
		and FeatureKit.reach(a) > PortalKit.FRONT and GenFeatureStage.feature_reach(a) == FeatureKit.reach(a),
		"portals: a pair and a ring are valid networks (groups %s); %d malformed lists refused (self link, missing or empty link, opening size, yaw, region, a portal the exit of two, too many portals)" % [
			str(PortalKit.groups(listed)), hostile.size()])


## PBZ-101 (GEN-10): the mathematics of player traversal. A body fits an opening with its
## sides inside the posts, its feet on the sill (SILL_SLACK) and its top under the lintel; a trace
## reports where the motion leaves the last exit; the host explains a move across portals only by a
## chain of the claimed count within the path its time allows (a pair, a ring, facing portals where
## the count selects the path), refusing other counts, too short a path, an unrelated place and
## impossible counts, with bounded work; a proxy's buffer and the hit-pose history never
## interpolate across a traversal (the state's counter: test_player_state_codec).
func test_portal_traversal() -> void:
	var size := Vector3(PortalKit.WIDTH, PortalKit.HEIGHT, PortalKit.POCKET)
	var a := FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0")
	var b := FeatureKit.portal("portal1", Vector3(20, 6, -8), size, 1.1, "portal0", "r0")
	# Body fit (radius 0.3; half heights standing 0.9, crouched 0.575).
	var fits: Array = [PortalKit.body_fits(a, Vector3(0, 0.9, 0), 0.3, 0.9), PortalKit.body_fits(a, Vector3(0.8, 0.9, 0), 0.3, 0.9),
		PortalKit.body_fits(a, Vector3(0, 0.85, 0), 0.3, 0.9), PortalKit.body_fits(a, Vector3(0, 2.1, 0), 0.3, 0.9),
		PortalKit.body_fits(a, Vector3(0, 0.575, 0), 0.3, 0.575)]
	var misfits: Array = [PortalKit.body_fits(a, Vector3(0.85, 0.9, 0), 0.3, 0.9), PortalKit.body_fits(a, Vector3(0, 0.75, 0), 0.3, 0.9),
		PortalKit.body_fits(a, Vector3(0, 2.2, 0), 0.3, 0.9)]
	check(fits.all(func(x: bool) -> bool: return x) and not misfits.any(func(x: bool) -> bool: return x),
		"portal traversal: a body fits an opening with its sides inside the posts, its feet on the sill (%.2f m slack) and its top under the lintel; got %s, %s" % [
			PortalKit.SILL_SLACK, str(fits), str(misfits)])
	# Where a traced motion leaves the last exit; distances to an opening.
	var net := PortalNetwork.of([a, b])
	var fb := PortalKit.frame(b)
	var none := net.trace(Vector3(5, 1, 5), Vector3(6, 1, 5))
	var one := net.trace(Vector3(0, 1, 1), Vector3(0, 1, -1))
	check((none["exit"] as Vector3).is_equal_approx(Vector3(5, 1, 5)) and (one["exit"] as Vector3).distance_to(fb * Vector3(0, 1, 0)) < 1e-4
		and absf((one["exit"] as Vector3).distance_to(one["end"]) - 1.0) < 1e-4 and absf(net.opening_distance(0, Vector3(0, 1.5, 2)) - 2.0) < 1e-5
		and net.opening_distance(0, Vector3(0.5, 1, 0)) < 1e-6 and absf(net.opening_distance(1, fb * Vector3(2.1, 1, 0)) - 1.0) < 1e-4,
		"portal traversal: a trace reports where the motion leaves the last exit (its start without portals); distances to an opening; got %s, %s" % [
			str(none["exit"]), str(one["exit"])])
	# The host's explanation: a pair.
	var start := Vector3(0, 1, 1.5)
	var claimed := (one["transform"] as Transform3D) * Vector3(0, 1, -1)  # 2.5 m of path, 1 m out of portal1
	var found := net.explain(start, claimed, 1, 5.0)
	var pair_ok: bool = (found.get("hops") == PackedInt32Array([0]) and (found["transform"] as Transform3D).is_equal_approx(PortalKit.link_transform(a, b))
		and net.explain(start, claimed, 2, 5.0).is_empty() and net.explain(start, claimed, 1, 2.0).is_empty()
		and net.explain(start, claimed + fb.basis.x * 5.0, 1, 10.0).is_empty() and net.explain(start, claimed, 0, 5.0).is_empty()
		and net.explain(start, claimed, PortalNetwork.MAX_HOPS + 1, 50.0).is_empty() and net.explain(start, Vector3(NAN, 0, 0), 1, 5.0).is_empty())
	# A ring (portal2 → portal3 → portal4 → portal2 on a line, all facing +Z).
	var ring := PortalNetwork.of([a, b, FeatureKit.portal("portal2", Vector3(30, 0, 0), size, 0.0, "portal3", "r0"),
		FeatureKit.portal("portal3", Vector3(40, 0, 0), size, 0.0, "portal4", "r0"), FeatureKit.portal("portal4", Vector3(50, 0, 0), size, 0.0, "portal2", "r0")])
	var ring_ok: bool = (ring.explain(Vector3(30, 1, 1), Vector3(40, 1, 1), 1, 3.0).get("hops") == PackedInt32Array([2])
		and ring.explain(Vector3(40, 1, 1), Vector3(50, 1, 1), 1, 3.0).get("hops") == PackedInt32Array([3])
		and ring.explain(Vector3(30, 1, 1), Vector3(50, 1, 1), 1, 3.0).is_empty())
	# Facing portals 4 m apart: the counter selects the path (2 m through one, 6 m through two).
	var c := FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0")
	var d := FeatureKit.portal("portal1", Vector3(0, 0, 4), size, PI, "portal0", "r0")
	var facing := PortalNetwork.of([c, d])
	var twice := facing.trace(Vector3(0, 1, 1), Vector3(0, 1, -5), 2)
	var end: Vector3 = twice["end"]
	var facing_ok: bool = ((twice["hops"] as PackedInt32Array).size() == 2 and facing.explain(Vector3(0, 1, 1), end, 2, 6.5).get("hops") == PackedInt32Array([0, 0])
		and facing.explain(Vector3(0, 1, 1), end, 2, 5.0).is_empty() and facing.explain(Vector3(0, 1, 1), end, 1, 6.5).get("hops") == PackedInt32Array([0]))
	# Bounded work: 24 portals stacked at one place, the longest chain claimed to a far point.
	var stacked: Array = []
	for k in FeatureKit.MAX_PORTALS:
		stacked.append(FeatureKit.portal("portal%d" % k, Vector3(0.1 * k, 0, 0), size, 0.25 * k, "portal%d" % ((k + 1) % FeatureKit.MAX_PORTALS), "r0"))
	var heap := PortalNetwork.of(stacked)
	var began := Time.get_ticks_usec()
	var bounded := heap.explain(Vector3(0, 1, 1), Vector3(500, 1, 500), PortalNetwork.MAX_HOPS, 10000.0)
	var took := (Time.get_ticks_usec() - began) / 1000.0
	check(pair_ok and ring_ok and facing_ok and bounded.is_empty() and took < 1000.0,
		"portal traversal: the host explains a move by a chain of the claimed count within the path allowed (pair, ring, facing portals where the count selects the path) and refuses other counts, too short a path, an unrelated place, impossible counts and nonfinite points; a worst-case search stays bounded (%.1f ms); got pair %s, ring %s, facing %s" % [
			took, pair_ok, ring_ok, facing_ok])
	# Presentation and hit poses: no interpolation across a traversal.
	var buffer := SnapshotBuffer.new()
	buffer.delay_ms = 0.0
	buffer.push(1000, {pos = Vector3.ZERO, vel = Vector3(0, 0, -8), hop = 0}, 1000)
	buffer.push(1050, {pos = Vector3(30, 0, 0), vel = Vector3(8, 0, 0), hop = 1}, 1050)
	var early: Vector3 = buffer.sample(1010).pos
	var late: Vector3 = buffer.sample(1040).pos
	var plain := SnapshotBuffer.new()
	plain.delay_ms = 0.0
	plain.push(1000, {pos = Vector3.ZERO, hop = 3}, 1000)
	plain.push(1050, {pos = Vector3(2, 0, 0), hop = 3}, 1050)
	var between: Vector3 = plain.sample(1025).pos
	var history := PoseHistory.new()
	history.record(0.0, Vector3.ZERO, 0.0, 0.0, 0.0)
	history.record(16.0, Vector3(30, 0, 0), 0.0, 0.0, 0.0)
	history.record(32.0, Vector3(30.2, 0, 0), 0.0, 0.0, 0.0)
	var h_early: Vector3 = history.sample(4.0).pos
	var h_late: Vector3 = history.sample(12.0).pos
	var h_between: Vector3 = history.sample(24.0).pos
	check(early == Vector3.ZERO and late == Vector3(30, 0, 0) and between.is_equal_approx(Vector3(1, 0, 0))
		and h_early == Vector3.ZERO and h_late == Vector3(30, 0, 0) and h_between.is_equal_approx(Vector3(30.1, 0, 0)),
		"portal traversal: a proxy holds the state before a traversal until halfway, then the one after (never between); the hit-pose history holds the nearer pose across a cut and interpolates ordinary motion; got %s, %s, %s; %s, %s, %s" % [
			early, late, between, h_early, h_late, h_between])


## PBZ-103 (GAME.md §9.2, PROCEDURAL_GENERATION.md §7, GEN-10, PERF-02): portal views. The surface
## shader compiles; a window view's camera shows what lies beyond the exit exactly where the eye's
## view ray through the entry's opening meets it (eyes near and far, off-centre, above the opening
## and closer than the minimum near plane; a rotated, elevated exit), clips everything behind the
## exit and gives no view from behind; views go to the openings largest on screen within the level's
## budget, skipping hidden, tiny, off-screen and back-facing ones, and a held view stays against a
## slightly larger rival; an eye inside a pocket gets the pass-through view; render heights follow
## the steps and caps; "off" frees every view; presets set the level; the first-person head moves to
## the self layer and keeps its shadow; the planning cost with 24 portals is measured.
func test_portal_views() -> void:
	var names: Array = PortalViews.SHADER.get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u.name))
	check(["view_texture", "live", "screen_mode", "to_local", "opening", "window", "colour", "live_layer"].all(
			func(n: String) -> bool: return names.has(n)),
		"portal views: the surface shader compiles with its parameters; got %s" % str(names))
	# Window views through a pair with a rotated, elevated exit.
	var size := Vector3(PortalKit.WIDTH, PortalKit.HEIGHT, PortalKit.POCKET)
	var net := PortalNetwork.of([FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0"),
		FeatureKit.portal("portal1", Vector3(20, 6, -8), size, 1.1, "portal0", "r0")])
	var holder := SubViewport.new()
	holder.size = Vector2i(220, 300)
	add_child(holder)
	var cam := Camera3D.new()
	holder.add_child(cam)
	var aspect := 220.0 / 300.0
	var worst := 0.0
	var samples := 0
	var clipped := true
	var behind := PortalViews.window_view(net, 0, net.frames[0] * Vector3(0.2, 1.5, -0.3), aspect).is_empty()
	for e: Vector3 in [Vector3(0.3, 1.6, 4.0), Vector3(-1.5, 2.5, 9.0), Vector3(0.8, 0.4, 0.5), Vector3(0.1, 1.5, 0.01), Vector3(4.0, 3.5, 2.0)]:
		var view := PortalViews.window_view(net, 0, net.frames[0] * e, aspect)
		PortalViews.apply_window(cam, view, 500.0)
		var window: Vector2 = view.window
		for bx: float in [-0.9, 0.0, 0.7]:
			for by: float in [0.3, 1.5, 2.8]:
				for bz: float in [0.5, 4.0, 30.0]:
					# A point beyond the exit: the eye sees it where the ray to its unfolded place crosses the entry's opening.
					var x := net.frames[1] * Vector3(bx, by, bz)
					var u := net.inverse[0] * (net.inverse_links[0] * x)
					var q := e.lerp(u, e.z / (e.z - u.z))
					if absf(q.x) > size.x * 0.5 or q.y < 0.0 or q.y > size.y:
						continue
					var expected := Vector2(q.x / window.x + 0.5, 0.5 - (q.y - size.y * 0.5) / window.y)
					worst = maxf(worst, (cam.unproject_position(x) / Vector2(holder.size)).distance_to(expected))
					samples += 1
		clipped = (clipped and not cam.is_position_in_frustum(net.frames[1] * Vector3(0.0, 1.5, -0.05))
			and cam.is_position_in_frustum(net.frames[1] * Vector3(0.0, 1.5, 0.1)))
	holder.queue_free()
	check(behind and clipped and samples >= 60 and worst < 1e-3,
		"portal views: a window view shows what lies beyond the exit where the eye's ray through the entry meets it, clips behind the exit, none from behind; %d samples, worst %.6f of the view, clipped %s, behind %s" % [
			samples, worst, clipped, behind])
	# Planning: three entries in a row facing the camera, their exits far away, a pair behind it.
	var row := PortalNetwork.of([
		FeatureKit.portal("p0", Vector3(0, 0, 0), size, 0.0, "q0", "r0"), FeatureKit.portal("q0", Vector3(0, 0, -150), size, 0.0, "p0", "r0"),
		FeatureKit.portal("p1", Vector3(4, 0, 0), size, 0.0, "q1", "r0"), FeatureKit.portal("q1", Vector3(4, 0, -150), size, 0.0, "p1", "r0"),
		FeatureKit.portal("p2", Vector3(-6, 0, 0), size, 0.0, "q2", "r0"), FeatureKit.portal("q2", Vector3(-6, 0, -150), size, 0.0, "p2", "r0"),
		FeatureKit.portal("b0", Vector3(0, 0, 40), size, 0.0, "b1", "r0"), FeatureKit.portal("b1", Vector3(30, 0, 40), size, PI, "b0", "r0")])
	var colours: Array[Color] = []
	colours.resize(row.size())
	colours.fill(Color.WHITE)
	var views := PortalViews.build(row, colours)
	add_child(views)
	views.set_process(false)  # stepped by hand below
	var screen := SubViewport.new()
	screen.size = Vector2i(1920, 1080)
	add_child(screen)
	var eye := Camera3D.new()
	eye.fov = 75.0
	screen.add_child(eye)
	eye.position = Vector3(0, 1.6, 20)
	var two := {level = "medium", views = 2, height = 768, scale = 0.75}
	var one := {level = "low", views = 1, height = 384, scale = 0.5}
	views.update_views(eye, two)
	var p0_view := PortalViews.window_view(row, 0, eye.global_position, PortalKit.WIDTH / PortalKit.HEIGHT)
	var p0_cam := views.view_camera(0)
	var budget_ok := (views.is_live(0) and views.is_live(2) and not views.is_live(4) and views.view_count() == 2
		and int(views.stats.visible) == 6 and int(views.stats.small) == 3 and int(views.stats.occluded) == 0
		and p0_cam != null and p0_cam.transform.is_equal_approx(p0_view.transform)
		and (p0_cam.get_parent() as SubViewport).size.y == PortalViews.step_height(PortalKit.HEIGHT * (1080.0 * 0.5 / tan(deg_to_rad(37.5))) / 20.0, 0.75, 768))
	var stats_two := str(views.stats)
	# A wall hides p0: the next two take the views.
	var wall := StaticBody3D.new()
	wall.collision_layer = PlayerCharacter.WORLD_LAYER
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 4, 0.5)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 1.5, 10)
	add_child(wall)
	for k in 2:
		await get_tree().physics_frame
	views.update_views(eye, two)
	var hidden_ok := not views.is_live(0) and views.is_live(2) and views.is_live(4) and int(views.stats.occluded) == 1
	wall.queue_free()
	for k in 2:
		await get_tree().physics_frame
	# One view (from none): the held one stays against a slightly larger rival, a much larger one takes it.
	views.update_views(eye, {level = "off", views = 0, height = 0, scale = 0.0})
	views.update_views(eye, one)
	var first := views.is_live(0) and views.view_count() == 1
	eye.position = Vector3(2.2, 1.6, 20)
	views.update_views(eye, one)
	var held := views.is_live(0) and not views.is_live(2)
	eye.position = Vector3(4, 1.6, 4)
	views.update_views(eye, one)
	var taken := views.is_live(2) and not views.is_live(0)
	check(budget_ok and hidden_ok and first and held and taken,
		"portal views: the largest openings on screen get the level's views (tiny, behind and off-screen ones none), a hidden one is skipped, a held view stays against a slightly larger rival and yields to a much larger one; got %s, %s, %s, %s, %s (%s)" % [
			budget_ok, hidden_ok, first, held, taken, stats_two])
	# The eye inside p0's pocket: the pass-through view from the eye carried through the link.
	eye.position = Vector3(0.2, 1.6, -0.1)
	views.update_views(eye, one)
	var through := views.view_camera(0)
	var passing := (int(views.stats.passing) == 0 and through != null and views.is_live(0)
		and through.transform.is_equal_approx(row.transforms[0] * eye.get_camera_transform())
		and views.is_passing(0) and bool((views.surface(0).material_override as ShaderMaterial).get_shader_parameter("screen_mode")))
	views.update_views(eye, {level = "off", views = 0, height = 0, scale = 0.0})
	var off := views.view_count() == 0 and range(row.size()).all(func(i: int) -> bool: return not views.is_live(i))
	var steps := (PortalViews.step_height(100.0, 0.75, 768) == 128 and PortalViews.step_height(500.0, 0.75, 768) == 384
		and PortalViews.step_height(2000.0, 1.0, 1080) == 1080 and PortalViews.step_height(2000.0, 0.5, 384) == 384)
	check(passing and off and steps,
		"portal views: an eye inside a pocket gets the pass-through view (screen mode), off frees every view, render heights follow the steps and caps; got %s, %s, %s" % [
			passing, off, steps])
	views.queue_free()
	# Cost: 12 pairs facing the camera, four views (occlusion probes included).
	var many: Array = []
	for k in 12:
		many.append(FeatureKit.portal("m%d" % k, Vector3(-22 + k * 4, 0, 0), size, 0.0, "n%d" % k, "r0"))
		many.append(FeatureKit.portal("n%d" % k, Vector3(-22 + k * 4, 0, -40), size, 0.0, "m%d" % k, "r0"))
	var dense := PortalNetwork.of(many)
	var dense_colours: Array[Color] = []
	dense_colours.resize(dense.size())
	dense_colours.fill(Color.WHITE)
	var crowd := PortalViews.build(dense, dense_colours)
	add_child(crowd)
	crowd.set_process(false)
	eye.position = Vector3(0, 1.6, 20)
	var four := {level = "high", views = 4, height = 1080, scale = 1.0}
	crowd.update_views(eye, four)
	var started := Time.get_ticks_usec()
	for k in 200:
		crowd.update_views(eye, four)
	var per_frame := float(Time.get_ticks_usec() - started) / 200.0
	print("portal views: 24 portals, %d visible, 4 views: planning %.1f µs per frame" % [int(crowd.stats.visible), per_frame])
	check(int(crowd.stats.live) == 4 and crowd.view_count() == 4 and int(crowd.stats.visible) == 24,
		"portal views: 24 visible portals get exactly 4 views at the high level; got %s" % str(crowd.stats))
	crowd.queue_free()
	screen.queue_free()
	# Presets choose the level; the first-person head moves to the self layer and keeps its shadow.
	var saved := {}
	for id: String in GraphicsSettings.PRESETS["medium"]:
		saved[id] = Settings.get_setting(id)
	Settings.set_setting("graphics/preset", "low")
	var low_level := str(GraphicsSettings.portal_views().level)
	Settings.set_setting("graphics/preset", "ultra")
	var ultra_level := str(GraphicsSettings.portal_views().level)
	Settings.set_setting("graphics/portal_views", "off")
	var custom := str(Settings.get_setting("graphics/preset"))
	for id: String in saved:
		Settings.set_setting(id, saved[id])  # the preset follows the restored options
	var rig := (load("res://game/player/rig/procedural_humanoid_rig.tscn") as PackedScene).instantiate() as ProceduralHumanoidRig
	add_child(rig)
	rig.set_view_mode(true)
	var first_person := not rig._head_meshes.is_empty() and rig._head_meshes.all(func(m: GeometryInstance3D) -> bool:
			return m.layers == PlayerCamera.SELF_LAYER and m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	rig.set_view_mode(false)
	var world_view := rig._head_meshes.all(func(m: GeometryInstance3D) -> bool: return m.layers == 1)
	rig.queue_free()
	var layers_apart := (PlayerCamera.SELF_LAYER & (PortalViews.LIVE_LAYER | TerrainBuilder.RENDER_LAYER | Door.PANEL_RENDER_LAYER)) == 0 \
		and (PortalViews.LIVE_LAYER & (TerrainBuilder.RENDER_LAYER | Door.PANEL_RENDER_LAYER)) == 0 and PlayerCamera.SELF_LAYER < (1 << 20)
	check(low_level == "low" and ultra_level == "high" and custom == "custom" and first_person and world_view and layers_apart,
		"portal views: presets set the level (low %s, ultra %s, a changed level makes %s); the first-person head on the self layer with its shadow %s, back on layer 1 %s; layers apart %s" % [
			low_level, ultra_level, custom, first_person, world_view, layers_apart])
	await get_tree().process_frame


## PBZ-102 (GAME.md §9.2, GEN-10, CMB-14): paintballs through portals. A ball fired into a portal
## leaves its exit on the link's image of its flight (gravity keeps its direction) and counts its
## lifetime from the launch; a ball beside the opening or into the back of a portal passes nothing;
## facing portals loop a ball at most MAX_FLIGHT_HOPS times in a flight and PortalNetwork.MAX_HOPS in a
## row (no free step between them, a very fast ball), then end it at an opening as a miss; a ball fired between facing portals comes back through
## them onto its shooter's back (a self-hit, armed by the traversal); every peer's view follows the
## same leg.
func test_portal_paintballs() -> void:
	var size := Vector3(PortalKit.WIDTH, PortalKit.HEIGHT, PortalKit.POCKET)
	var net := PortalNetwork.of([FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0"),
		FeatureKit.portal("portal1", Vector3(20, 6, -8), size, 1.1, "portal0", "r0")])
	var link := net.link(0)
	var g := Vector3(0, -9.8, 0)
	var v0 := Vector3(0.5, 2, -90)
	var from := Vector3(0, 1.5, 3)
	var flight := ProjectileFlight.launch("shooter", 1, 1000.0, from, v0, g, 2.0)
	flight.portals = net
	var flying := flight.advance(null, 1100.0, null)
	var expected := link * Ballistics.position_at(from, v0, g, 0.1)
	var through: bool = (flying.is_empty() and flight.hops == 1 and flight.position_at(1100.0).distance_to(expected) < 1e-3
		and flight.velocity_at(1100.0).distance_to(link.basis * Ballistics.velocity_at(v0, g, 0.1)) < 1e-3 and flight.fired == 1000.0)
	var expired := flight.advance(null, 4000.0, null)
	var lifetime_ok := int(expired.get("kind", -1)) == ProjectileFlight.Kind.EXPIRED and absf(float(expired.get("time", 0.0)) - 3000.0) < 0.01
	var beside := ProjectileFlight.launch("shooter", 2, 1000.0, Vector3(3, 1.5, 3), v0, g, 2.0)
	beside.portals = net
	beside.advance(null, 1100.0, null)
	var behind := ProjectileFlight.launch("shooter", 3, 1000.0, Vector3(0, 1.5, -3), -v0, g, 2.0)
	behind.portals = net
	behind.advance(null, 1100.0, null)
	check(through and lifetime_ok and beside.hops == 0 and behind.hops == 0,
		"portal paintballs: a ball through a portal follows the link's image of its flight (position and velocity), its lifetime counted from the launch; beside the opening or from behind it passes nothing; got %s at %s (expected %s), %s, %d, %d" % [
			through, str(flight.position_at(1100.0)), str(expected), str(expired), beside.hops, behind.hops])
	# Facing portals 4 m apart (no gravity): a horizontal ball loops. The facing yaw is set exactly
	# (a record's yaw is quantized; the error would bend each loop).
	var across := FeatureKit.portal("portal1", Vector3(0, 0, 4), size, PI, "portal0", "r0")
	across["yaw"] = PI
	var facing := PortalNetwork.of([FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0"), across])
	var loop := ProjectileFlight.launch("shooter", 4, 1000.0, Vector3(0, 1.5, 1), Vector3(0, 0, -90), Vector3.ZERO, 8.0)
	loop.portals = facing
	var looped := loop.advance(null, 9000.0, null)
	var burst := ProjectileFlight.launch("shooter", 5, 1000.0, Vector3(0, 1.5, 1), Vector3(0, 0, -2000), Vector3.ZERO, 8.0)
	burst.portals = facing
	var bursted := burst.advance(null, 9000.0, null)
	check(int(looped.get("kind", -1)) == ProjectileFlight.Kind.EXPIRED and loop.hops == ProjectileFlight.MAX_FLIGHT_HOPS
		and float(looped.get("time", INF)) < 1000.0 + (1.0 + 4.0 * (ProjectileFlight.MAX_FLIGHT_HOPS + 1)) / 90.0 * 1000.0
		and int(bursted.get("kind", -1)) == ProjectileFlight.Kind.EXPIRED and burst.hops == PortalNetwork.MAX_HOPS
		and float(bursted.get("time", INF)) <= 1000.0 + ProjectileFlight.MAX_STEP_MS,
		"portal paintballs: facing portals loop a ball at most %d times per flight and %d per step, then end it at an opening as a miss; got %s after %d hops, %s after %d hops" % [
			ProjectileFlight.MAX_FLIGHT_HOPS, PortalNetwork.MAX_HOPS, str(looped), loop.hops, str(bursted), burst.hops])
	# A self-hit: the shooter stands between facing portals 8 m apart and fires into the one ahead.
	var config := PlayerConfig.load_default()
	var behind_me := FeatureKit.portal("portal1", Vector3(0, 0, 8), size, PI, "portal0", "r0")
	behind_me["yaw"] = PI
	var pair := PortalNetwork.of([FeatureKit.portal("portal0", Vector3.ZERO, size, 0.0, "portal1", "r0"), behind_me])
	var history := PoseHistory.new()
	for k in 40:
		history.record(900.0 + k * 16.0, Vector3(0, 0, 4), 0.0, 0.0, 0.0)
	var eye := history.eye(1000.0, config)
	var own := ProjectileFlight.launch("me", 6, 1000.0, eye, Vector3(0, 0, -90), g, 8.0, 0.0, Balance.active().projectile_radius)
	own.portals = pair
	var came_back := own.advance(null, 1500.0, null, {me = history}, config)
	check((int(came_back.get("kind", -1)) == ProjectileFlight.Kind.BODY or int(came_back.get("kind", -1)) == ProjectileFlight.Kind.HEAD)
		and str(came_back.get("target", "")) == "me" and own.hops == 1 and (came_back.get("point", Vector3.ZERO) as Vector3).z > 4.0,
		"portal paintballs: a ball fired into a portal comes back through its partner onto its shooter's back (self-hit); got %s after %d hops" % [str(came_back), own.hops])
	# Every peer's view follows the same leg.
	var view := PaintballView.new()
	view.portals = net
	view.lifetime_ms = 2000.0
	view.add_ball(1000.0, from, v0, g, Vector3(0.1, -0.1, 0), Color.WHITE, "shooter/1")
	view.step(null, 1100.0)
	var shown := view.ball_position(0, 1100.0)
	view.step(null, 3100.0)
	check(shown.distance_to(expected) < 1e-3 and view.count() == 0,
		"portal paintballs: a peer's ball passes the portal like the host's flight and ends with its lifetime; got %s (expected %s), %d left" % [
			str(shown), str(expected), view.count()])
	view.free()


## PBZ-100 (PROCEDURAL_GENERATION.md §7, GEN-10): portal generation. Density values in the
## profile; with portals forced on, every topology family generates pairs and rings on level
## ground with their exits clear (the PBZ-100 rules, _portals_problem), deterministically; chance 0
## and the fallback place none; the built arena holds the network and one membrane per portal,
## and its frame is solid around an open pocket.
func test_gen_portals() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var bad := cfg.duplicate() as BalanceConfig
	bad.portal_chance = 1.5
	bad.portal_ring_share = -0.1
	bad.portal_max_groups = 9
	var refused := " | ".join(bad.validate())
	check(values.get("portal_chance") == cfg.portal_chance and values.get("portal_max_groups") == cfg.portal_max_groups
		and values.get("portal_ring_share") == cfg.portal_ring_share and refused.contains("portal_chance") and refused.contains("portal_ring_share")
		and refused.contains("portal_max_groups"),
		"portals: chance, group count and ring share in the generation profile, out-of-range values refused")
	var saved := [cfg.portal_chance, cfg.topology_weights, cfg.portal_max_groups, cfg.portal_ring_share]
	cfg.portal_chance = 1.0
	cfg.portal_max_groups = 3
	cfg.portal_ring_share = 0.5
	var problems: PackedStringArray = []
	var stats := {groups = 0, rings = 0, portals = 0, away = 0}
	var sample: GenResult = null
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for s in 5:
			var desc := GenDescriptor.create(100000 + index * 101 + s * 13, 2 + (index + s) % 7)
			var result := gen.generate(desc)
			if not result.ok() or result.status == GenResult.Status.FALLBACK:
				problems.append("%s seed %d: %s %s" % [family, desc.seed_value, GenResult.Status.keys()[result.status], result.error])
				continue
			var why := _portals_problem(result.definition, stats)
			if why != "":
				problems.append("%s seed %d: %s" % [family, desc.seed_value, why])
			if sample == null and FeatureKit.of_kind(result.definition["features"], "portal").size() >= 3:
				sample = result
			if s == 0 and str(gen.generate(desc).definition) != str(result.definition):
				problems.append("%s seed %d: not deterministic" % [family, desc.seed_value])
	cfg.topology_weights = saved[1]
	cfg.portal_max_groups = saved[2]
	cfg.portal_ring_share = saved[3]
	check(problems.is_empty() and sample != null and int(stats["groups"]) >= 8 and int(stats["rings"]) >= 1 and int(stats["rings"]) < int(stats["groups"]),
		"portals: every family generates with portals forced on; groups, links, sites, regions, exits and clearances hold (%d groups, %d rings, %d portals, %d off the main region) %s" % [
			stats["groups"], stats["rings"], stats["portals"], stats["away"], "; ".join(problems)])
	print("  portals: forced on, 40 arenas: %d groups (%d rings), %d portals, %d off the main region" % [stats["groups"], stats["rings"], stats["portals"], stats["away"]])
	# None: chance 0, and the fallback.
	cfg.portal_chance = 0.0
	var none := ArenaGenerator.standard().generate(GenDescriptor.create(100005, 4))
	cfg.portal_chance = saved[0]
	var ctx := GenContext.create(GenDescriptor.create(100005, 4), 0, true, 1000000)
	ctx.values = cfg.generation_values()
	ctx.definition = {terrain = [TerrainKit.box(Vector3.ZERO, Vector3(20, 1, 20))], bounds = {center = Vector3.ZERO, size = Vector3(70, 60, 70)},
		size = {diameter = 20.0}, hazards = [], features = [], spawns = [{id = "spawn0", position = Vector3.ZERO}]}
	var fallback_why := GenPortalStage.new().run(ctx)
	var hand_made := MatchWorld.new()
	var hand_made_none := hand_made.portal_network() == null
	hand_made.free()
	check(none.ok() and FeatureKit.of_kind(none.definition["features"], "portal").is_empty() and fallback_why == ""
		and (ctx.definition["features"] as Array).is_empty() and (ctx.definition["terrain"] as Array).size() == 1 and hand_made_none,
		"portals: chance 0 and the fallback place none; a hand-made map has no network")
	if sample == null:
		return
	# Built: the network and one surface per portal (PBZ-103); the frame is solid around an open pocket.
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var setup_why := arena.setup(sample.descriptor, sample.definition, sample.summary())
	var records := FeatureKit.of_kind(sample.definition["features"], "portal")
	add_child(arena)
	for i in 3:
		await get_tree().physics_frame
	var space := arena.get_world_3d().direct_space_state
	var net := arena.portal_network()
	var built_ok := setup_why == "" and net.size() == records.size() and (arena.get_node("Portals") as PortalViews).surface_count() == records.size()
	var hits := PackedStringArray()
	for i in records.size():
		var record: Dictionary = records[i]
		var frame := PortalKit.frame(record)
		var exit: Dictionary = records[net.exits[i]]
		built_ok = (built_ok and net.records[i] == record and str(exit["id"]) == str(record["link"])
			and net.transforms[i].is_equal_approx(PortalKit.link_transform(record, exit)))
		# Into the opening: the slab behind the pocket; into a post: the post's front.
		var pocket := space.intersect_ray(PhysicsRayQueryParameters3D.create(frame * Vector3(0, 1.5, 2.0), frame * Vector3(0, 1.5, -3.0)))
		var post := space.intersect_ray(PhysicsRayQueryParameters3D.create(frame * Vector3(PortalKit.WIDTH * 0.5 + PortalKit.POST * 0.5, 1.5, 2.0),
			frame * Vector3(PortalKit.WIDTH * 0.5 + PortalKit.POST * 0.5, 1.5, -3.0)))
		var pocket_z := (frame.affine_inverse() * (pocket.position as Vector3)).z if not pocket.is_empty() else NAN
		var post_z := (frame.affine_inverse() * (post.position as Vector3)).z if not post.is_empty() else NAN
		hits.append("%s %.2f/%.2f" % [record["id"], pocket_z, post_z])
		built_ok = built_ok and absf(pocket_z + PortalKit.POCKET) < 0.02 and absf(post_z - PortalKit.LIP) < 0.02
	arena.queue_free()
	await get_tree().process_frame
	check(built_ok, "portals: the built arena holds the network (%d portals, link transforms as computed) and one membrane each; rays meet the back slab behind an open pocket and the posts at the frame's front %s" % [
		records.size(), ", ".join(hits)])


## "" when the portals of a generated definition keep every PBZ-100 rule, otherwise the first
## broken one; counts groups, rings, portals and portals off the main region into `stats`.
func _portals_problem(def: Dictionary, stats: Dictionary) -> String:
	var features: Array = def["features"]
	var records := FeatureKit.of_kind(features, "portal")
	if records.is_empty():
		return ""
	var problem := FeatureKit.features_error(features)
	if problem != "":
		return problem
	var terrain: Array = def["terrain"]
	var before := _reach_terrain(def)
	var grid := GenWalkGrid.build(before, def["hazards"])
	var reach := GenReach.analyze(grid, grid.main_component(def["main_area"]), Balance.active().reach_movement(), float(def["gravity"]))
	var geometry := GenGeometry.of(before)
	var box := GenGeometry.terrain_aabb(before)
	var size := Vector3(PortalKit.WIDTH, PortalKit.HEIGHT, PortalKit.POCKET)
	for k in records.size():
		var record: Dictionary = records[k]
		var id := str(record["id"])
		if id != "portal%d" % k:
			return "ids out of order: %s" % id
		if not (record["size"] as Vector3).is_equal_approx(size):
			return "%s: opening %s" % [id, str(record["size"])]
		for piece: Dictionary in GenPortalStage.frame_pieces(record):
			if not terrain.has(piece):
				return "%s: a frame piece is missing from the terrain" % id
	for group: PackedInt32Array in PortalKit.groups(records):
		if group.size() != 2 and group.size() != GenPortalStage.RING_SIZE:
			return "a group of %d" % group.size()
		for j in group.size():
			if group[j] != group[0] + j:
				return "group %s not consecutive" % str(group)
			var record: Dictionary = records[group[j]]
			var c: Vector3 = record["center"]
			var c2 := Vector2(c.x, c.z)
			var frame := PortalKit.frame(record)
			var front := frame * Vector3(0, 0, PortalKit.FRONT * 0.5)
			var region := GenPortalStage.region_at(grid, reach, c2, c.y)
			if region < 0 or GenPortalStage.region_at(grid, reach, Vector2(front.x, front.z), c.y) != region or str(record["region"]) != "r%d" % region:
				return "%s: region %s, ground on r%d" % [record["id"], record["region"], region]
			if j == 0 and region != reach.main_region:
				return "%s: the first of its group off the main region" % record["id"]
			if region != reach.main_region:
				if reach.return_mode[region] > GenReach.SKILLED:
					return "%s: on r%d without a way back" % [record["id"], region]
				stats["away"] = int(stats["away"]) + 1
			for other: int in group:
				if other != group[j] and (records[other]["center"] as Vector3).distance_to(c) < GenPortalStage.SEPARATION - 0.01:
					return "%s: %s too close" % [record["id"], records[other]["id"]]
			# Level ground under the footprint's margin at the placement rule's own samples
			# (GenFeatureStage.rect_level: a lattice at most SAMPLE_STEP apart, edges included) and
			# under the footprint itself at 5 × 5 points (PBZ-104: points between the margin's samples
			# are not part of the rule; a donut's edge may curve into the margin there).
			var foot := PortalKit.footprint(record)
			var samples: Array[Vector2] = []
			for margin: float in [GenPortalStage.MARGIN, 0.0]:
				var half := foot.size * 0.5 + Vector2.ONE * margin
				var nx := int(ceilf(half.x * 2.0 / GenFeatureStage.SAMPLE_STEP)) if margin > 0.0 else 4
				var nz := int(ceilf(half.y * 2.0 / GenFeatureStage.SAMPLE_STEP)) if margin > 0.0 else 4
				for ix in nx + 1:
					for iz in nz + 1:
						samples.append(foot.get_center() + Vector2(-half.x + half.x * 2.0 * ix / nx, -half.y + half.y * 2.0 * iz / nz))
			for local: Vector2 in samples:
				var at := frame * Vector3(local.x, 0.0, local.y)
				var ground := GenHazardStage.level_natural_ground(geometry, before, Vector2(at.x, at.z), box.end.y + 1.0, box.position.y - 1.0, false)
				if is_nan(ground) or absf(ground - c.y) > GenHazardStage.LEVEL_TOLERANCE + 0.01:
					return "%s: ground %.2f at %s, sill at %.2f" % [record["id"], ground, str(at), c.y]
			var own := GenFeatureStage.site_reach(record)
			for spawn: Dictionary in def["spawns"]:
				var p: Vector3 = spawn["position"]
				if c2.distance_to(Vector2(p.x, p.z)) < own + GenPortalStage.SPAWN_GAP - 0.01:
					return "%s: spawn %s too close" % [record["id"], spawn["id"]]
			for lava: Dictionary in def["hazards"]:
				var lc: Vector3 = lava["center"]
				if c2.distance_to(Vector2(lc.x, lc.z)) < own + HazardKit.radius(lava) + GenFeatureStage.FEATURE_GAP - 0.01:
					return "%s: too close to %s" % [record["id"], lava["id"]]
			for other: Dictionary in features:
				if other == record:
					continue
				var oc: Vector3 = other["center"]
				if str(other["kind"]) != "portal" or int(str(other["id"]).trim_prefix("portal")) < group[j]:
					if c2.distance_to(Vector2(oc.x, oc.z)) < own + GenFeatureStage.feature_reach(other) + GenFeatureStage.FEATURE_GAP - 0.01:
						return "%s: too close to %s" % [record["id"], other["id"]]
				if str(other["kind"]) == "pad":
					var target: Vector3 = other["target"]
					if (GenPlatformStage.segment_distance(c2, Vector2(oc.x, oc.z), Vector2(target.x, target.z))
							< own + GenPadStage.SIDE + GenPortalStage.FLIGHT_GAP - 0.01):
						return "%s: under the flight of %s" % [record["id"], other["id"]]
			for p: Vector3 in GenHazardStage.access_points(def.get("topology", {})):
				if c2.distance_to(Vector2(p.x, p.z)) < own + GenFeatureStage.ACCESS_CLEARANCE - 0.01:
					return "%s: on an access point" % record["id"]
		stats["groups"] = int(stats["groups"]) + 1
		stats["portals"] = int(stats["portals"]) + group.size()
		if group.size() == GenPortalStage.RING_SIZE:
			stats["rings"] = int(stats["rings"]) + 1
	return ""


## PBZ-104 (PROCEDURAL_GENERATION.md §7 "a safe route from each spawn", §9 "Account for ...
## portals", §6 "portal-heavy maps", GEN-05, GEN-10): routes through portals. The walk grid closes
## the floor inside a portal's pocket (the ground before it and the frame's top stay usable);
## walking into a portal joins the ground in front of it to the ground in front of its exit, so
## islands linked by a pair or a ring are walking routes both ways and a walled courtyard with a
## portal is no trap; the route stage rejects a frame that cuts a spawn's walking exit, a portal
## without ground in front and a portal off every route; portal-heavy arenas generate for every
## family with every portal on a walking route and their routes record reproduced from the
## definition alone.
func test_gen_portal_routes() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var bad := cfg.duplicate() as BalanceConfig
	bad.portal_heavy_chance = 1.5
	bad.portal_heavy_groups = 9
	var refused := " | ".join(bad.validate())
	check(values.get("portal_heavy_chance") == cfg.portal_heavy_chance and values.get("portal_heavy_groups") == cfg.portal_heavy_groups
		and refused.contains("portal_heavy_chance") and refused.contains("portal_heavy_groups"),
		"portal routes: heavy chance and group cap in the generation profile, out-of-range values refused")
	var movement := cfg.reach_movement()
	var opening := Vector3(PortalKit.WIDTH, PortalKit.HEIGHT, PortalKit.POCKET)
	var make := func(id: String, at: Vector3, yaw: float, link: String) -> Dictionary:
		return FeatureKit.portal(id, at, opening, yaw, link, "")
	var island := func(at: Vector3) -> Dictionary:
		return TerrainKit.box(at + Vector3(0, -1, 0), Vector3(24, 2, 24))
	var framed := func(pieces: Array, portals: Array) -> Array:
		var out := pieces.duplicate()
		for record: Dictionary in portals:
			out.append_array(GenPortalStage.frame_pieces(record))
		return out
	# Runs `stage` on a definition of `pieces` plus the frames of `portals`, the main area at
	# `area_point` and one spawn at `spawn_point`: [rejection, routes record, routes graph, grid].
	var stage_run := func(stage: GenStage, pieces: Array, portals: Array, area_point: Vector3, spawn_point: Vector3) -> Array:
		var ctx := GenContext.create(GenDescriptor.create(1, 2), 0, false, 100000000)
		ctx.values = {"movement": movement}
		ctx.definition = {"terrain": framed.call(pieces, portals), "hazards": [], "features": portals, "main_area": {"points": [area_point], "radius": 2.0},
			"spawns": [{"id": "spawn0", "slot": 0, "position": spawn_point + Vector3(0, GenSpawnStage.LIFT, 0), "yaw": 0.0,
				"refill": {"center": spawn_point + Vector3(0, 1.2, 0), "size": Vector3(4, 3, 4)}, "view": spawn_point + Vector3(0, 3, 4)}], "gravity": 1.0}
		ctx.stage = stage.stage_name
		var why := stage.run(ctx)
		return [why, ctx.definition.get("routes", {}), ctx.cache.get("routes"), ctx.cache.get("route_grid")]
	# Islands 16 m apart (no jump): a pair links them.
	var islands: Array = [island.call(Vector3.ZERO), island.call(Vector3(40, 0, 0))]
	var pair: Array = [make.call("portal0", Vector3(0, 0, -6), 0.0, "portal1"), make.call("portal1", Vector3(40, 0, -6), 0.0, "portal0")]
	var terrain: Array = framed.call(islands, pair)
	var plain := GenWalkGrid.build(terrain, [])
	var closed := GenWalkGrid.build(terrain, [], null, pair)
	var frame := PortalKit.frame(pair[0])
	var layer_at := func(grid: GenWalkGrid, local: Vector3, height: float) -> int:
		var at := frame * local
		var cell := grid.cell_at(Vector2(at.x, at.z))
		for layer in range(grid.cell_start[cell], grid.cell_start[cell + 1]):
			if absf(grid.layer_height[layer] - height) < 0.02:
				return layer
		return -1
	var top := PortalKit.HEIGHT + PortalKit.LINTEL
	var pocket_plain: int = layer_at.call(plain, Vector3(0, 0, -0.45), 0.0)
	var pocket_closed: int = layer_at.call(closed, Vector3(0, 0, -0.45), 0.0)
	var front_closed: int = layer_at.call(closed, Vector3(0, 0, 1.5), 0.0)
	var top_closed: int = layer_at.call(closed, Vector3(0, 0, -0.45), top)
	check(pocket_plain >= 0 and plain.usable[pocket_plain] == 1 and pocket_closed >= 0 and closed.usable[pocket_closed] == 0
		and front_closed >= 0 and closed.usable[front_closed] == 1 and top_closed >= 0 and closed.usable[top_closed] == 1,
		"portal routes: the floor inside the pocket is closed with the portals given (usable without), the ground before the opening and the frame's top stay usable")
	var area := {"points": [Vector3(0, 0, 6)], "radius": 2.0}
	var unlinked := GenReach.analyze(plain, plain.main_component(area), movement, 1.0)
	var linked := GenReach.analyze(closed, closed.main_component(area), movement, 1.0, null, pair)
	var far_plain := unlinked.region_of_layer(plain.top_layer(plain.cell_at(Vector2(40.25, 6.25))))
	var far := linked.region_of_layer(closed.top_layer(closed.cell_at(Vector2(40.25, 6.25))))
	var frame_top := linked.region_of_layer(top_closed)
	check(far_plain >= 0 and unlinked.tag(far_plain) == GenReach.NONE and far >= 0 and linked.reach_mode[far] == GenReach.WALK and linked.return_mode[far] == GenReach.WALK
		and linked.tag(far) == GenReach.WALK and linked.portal_edges == 2 and linked.front_region(pair[0]) == linked.main_region and linked.front_region(pair[1]) == far
		and frame_top >= 0 and linked.escapable(frame_top) and unlinked.portal_edges == 0,
		"portal routes: islands out of jumping range are unreached without the portals and a walking route both ways with the pair (2 transitions); the frame's top is escapable")
	var pair_run: Array = stage_run.call(GenRouteStage.new(), islands, pair, Vector3(0, 0, 6), Vector3(-6, 0, 6))
	var pair_record: Dictionary = pair_run[1]
	check(pair_run[0] == "" and str(pair_record.get("portals")) == str([{"id": "portal0", "region": "r0", "tag": "walk"}, {"id": "portal1", "region": "r%d" % far, "tag": "walk"}])
		and float(pair_record["shares"]["main"]) > 0.9 and pair_record.has("regions") and float(pair_record["gravity"]) == 1.0,
		"portal routes: the stage passes the linked islands and lists both portals on walking routes (%s: %s)" % [pair_run[0], pair_record])
	# A ring of three islands: every island a walking route both ways (A → B → C → A).
	var ring: Array = [make.call("portal0", Vector3(0, 0, -6), 0.0, "portal1"), make.call("portal1", Vector3(40, 0, -6), 0.0, "portal2"),
		make.call("portal2", Vector3(0, 0, 34), 0.0, "portal0")]
	var ring_run: Array = stage_run.call(GenRouteStage.new(), islands + [island.call(Vector3(0, 0, 40))], ring, Vector3(0, 0, 6), Vector3(-6, 0, 6))
	var ring_tags: Array = []
	if ring_run[0] == "":
		var routes: GenReach = ring_run[2]
		var grid: GenWalkGrid = ring_run[3]
		for at: Vector2 in [Vector2(0.25, 6.25), Vector2(40.25, 6.25), Vector2(0.25, 46.25)]:
			ring_tags.append(GenReach.MODE_NAMES[routes.tag(routes.region_of_layer(grid.top_layer(grid.cell_at(at))))])
		ring_tags.append(routes.portal_edges)
	check(ring_run[0] == "" and str(ring_tags) == str(["walk", "walk", "walk", 3]),
		"portal routes: a ring links three islands, each a walking route both ways (%s %s)" % [ring_run[0], ring_tags])
	# A courtyard walled in 12 m high: a trap for the reach stage; with a portal inside it, a
	# walking route both ways.
	var yard: Array = [TerrainKit.box(Vector3(0, -1, 0), Vector3(40, 2, 40))]
	for wall: Array in [[Vector3(11, 6, 5.5), Vector3(12, 12, 1)], [Vector3(11, 6, 16.5), Vector3(12, 12, 1)], [Vector3(5.5, 6, 11), Vector3(1, 12, 10)],
			[Vector3(16.5, 6, 11), Vector3(1, 12, 10)]]:
		yard.append(TerrainKit.box(wall[0], wall[1], 0.0, "stone", "structure"))
	var yard_pair: Array = [make.call("portal0", Vector3(-10, 0, 5), 0.0, "portal1"), make.call("portal1", Vector3(11, 0, 8), 0.0, "portal0")]
	var trapped: Array = stage_run.call(GenReachStage.new(), yard, [], Vector3(-10, 0, -10), Vector3(-14, 0, -10))
	var opened: Array = stage_run.call(GenRouteStage.new(), yard, yard_pair, Vector3(-10, 0, -10), Vector3(-14, 0, -10))
	var yard_tag := "?"
	if opened[0] == "":
		var routes: GenReach = opened[2]
		var grid: GenWalkGrid = opened[3]
		yard_tag = GenReach.MODE_NAMES[routes.tag(routes.region_of_layer(grid.top_layer(grid.cell_at(Vector2(13.25, 13.25)))))]
	check(str(trapped[0]).begins_with("trap region") and opened[0] == "" and yard_tag == "walk",
		"portal routes: a walled courtyard is a trap without a portal and a walking route both ways with one inside (%s | %s %s)" % [trapped[0], opened[0], yard_tag])
	# A frame standing in the only passage between the spawn and the main area cuts the spawn's
	# walking exit (the base layout passes); a wall right before an opening leaves no ground in
	# front; portals on a block 12 m high stand off every route.
	var halves: Array = [TerrainKit.box(Vector3(0, -1, 0), Vector3(40, 2, 40)), TerrainKit.box(Vector3(0, 6, -10.65), Vector3(1, 12, 18.7), 0.0, "stone", "structure"),
		TerrainKit.box(Vector3(0, 6, 10.65), Vector3(1, 12, 18.7), 0.0, "stone", "structure")]
	var gate: Array = [make.call("portal0", Vector3(0, 0, 0), PI * 0.5, "portal1"), make.call("portal1", Vector3(10, 0, 10), 0.0, "portal0")]
	var open_passage: Array = stage_run.call(GenReachStage.new(), halves, [], Vector3(-10, 0, 0), Vector3(10, 0, 0))
	var cut: Array = stage_run.call(GenRouteStage.new(), halves, gate, Vector3(-10, 0, 0), Vector3(10, 0, 0))
	var faced: Array = stage_run.call(GenRouteStage.new(), [TerrainKit.box(Vector3(0, -1, 0), Vector3(40, 2, 40)), TerrainKit.box(Vector3(0, 6, 1.5), Vector3(6, 12, 1), 0.0, "stone", "structure")],
		[make.call("portal0", Vector3(0, 0, 0), 0.0, "portal1"), make.call("portal1", Vector3(10, 0, -10), 0.0, "portal0")], Vector3(-10, 0, -10), Vector3(-14, 0, -10))
	var perched: Array = stage_run.call(GenRouteStage.new(), [TerrainKit.box(Vector3(0, -1, 0), Vector3(40, 2, 40)), TerrainKit.box(Vector3(10, 6, 10), Vector3(12, 12, 12), 0.0, "stone", "structure")],
		[make.call("portal0", Vector3(8, 12, 7), 0.0, "portal1"), make.call("portal1", Vector3(13, 12, 9), PI * 0.5, "portal0")], Vector3(-10, 0, -10), Vector3(-14, 0, -10))
	var none_run: Array = stage_run.call(GenRouteStage.new(), halves, [], Vector3(-10, 0, 0), Vector3(10, 0, 0))
	check(open_passage[0] == "" and str(cut[0]) == "spawn0 has no walking exit to the main area" and str(faced[0]) == "portal0 has no usable ground in front"
		and str(perched[0]) == "portal0 stands off every route" and none_run[0] == "" and (none_run[1] as Dictionary).is_empty(),
		"portal routes: the stage rejects a frame cutting the spawn's only passage (the layout without it passes), a portal facing a wall and portals off every route; without portals it adds nothing (%s | %s | %s | %s)" % [
			open_passage[0], cut[0], faced[0], perched[0]])
	# Generated portal-heavy arenas, every family.
	var saved := [cfg.portal_chance, cfg.portal_heavy_chance, cfg.topology_weights]
	cfg.portal_chance = 1.0
	cfg.portal_heavy_chance = 1.0
	var problems: PackedStringArray = []
	var stats := {groups = 0, rings = 0, portals = 0, away = 0}
	var most := 0
	var arenas := 0
	var started := Time.get_ticks_usec()
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for s in 2:
			var desc := GenDescriptor.create(104000 + index * 37 + s * 11, 2 + (index * 3 + s) % 7)
			var result := gen.generate(desc)
			if not result.ok() or result.status == GenResult.Status.FALLBACK:
				problems.append("%s seed %d: %s %s" % [family, desc.seed_value, GenResult.Status.keys()[result.status], result.error])
				continue
			arenas += 1
			var def := result.definition
			var why := _portals_problem(def, stats)
			if why == "":
				why = _routes_problem(def, movement)
			if why != "":
				problems.append("%s seed %d: %s" % [family, desc.seed_value, why])
			most = maxi(most, PortalKit.groups(FeatureKit.of_kind(def["features"], "portal")).size())
			if s == 0 and str(gen.generate(desc).definition) != str(def):
				problems.append("%s seed %d: not deterministic" % [family, desc.seed_value])
	var elapsed := (Time.get_ticks_usec() - started) / 1000.0
	cfg.portal_chance = saved[0]
	cfg.portal_heavy_chance = saved[1]
	cfg.topology_weights = saved[2]
	check(problems.is_empty() and arenas == 2 * GenTopologyStage.FAMILY_IDS.size() and most > cfg.portal_max_groups and int(stats["rings"]) >= 1,
		"portal routes: portal-heavy arenas generate for every family with every portal on a walking route and the routes record reproduced (%d arenas, %d groups, %d rings, %d portals, %d off the main region, at most %d groups) %s" % [
			arenas, stats["groups"], stats["rings"], stats["portals"], stats["away"], most, "; ".join(problems)])
	print("  portal routes: forced heavy, %d arenas: %d groups (%d rings), %d portals, %d off the main region, at most %d groups; %.0f ms with replays" % [
		arenas, stats["groups"], stats["rings"], stats["portals"], stats["away"], most, elapsed])


## "" when a generated definition's `routes` record (PBZ-104) lists its portals in order, each on a
## walking route (every group starts on the main region and leads around), and is reproduced by
## the route stage from the definition alone; a definition without portals has none.
func _routes_problem(def: Dictionary, movement: Dictionary) -> String:
	var records := FeatureKit.of_kind(def["features"], "portal")
	var rec: Dictionary = def.get("routes", {})
	if records.is_empty():
		return "" if rec.is_empty() else "a routes record without portals"
	var listed: Array = rec.get("portals", [])
	if listed.size() != records.size():
		return "routes list %d of %d portals" % [listed.size(), records.size()]
	for k in records.size():
		if str(listed[k]["id"]) != str(records[k]["id"]) or str(listed[k]["tag"]) != "walk":
			return "routes entry %s" % listed[k]
	if float(rec["shares"]["main"]) < GenReachStage.MIN_MAIN_SHARE:
		return "routes main share %s" % rec["shares"]["main"]
	var ctx := GenContext.create(GenDescriptor.create(1, 2), 0, false, 100000000)
	ctx.values = {"movement": movement}
	ctx.definition = {"terrain": def["terrain"], "hazards": def["hazards"], "features": def["features"], "main_area": def["main_area"], "spawns": def["spawns"],
		"gravity": def["gravity"]}
	ctx.stage = "routes"
	var why := GenRouteStage.new().run(ctx)
	if why != "" or str(ctx.definition.get("routes")) != str(rec):
		return "routes record not reproduced (%s)" % why
	return ""

## PBZ-105 (PROCEDURAL_GENERATION.md §10, GAME.md §10, BALANCE.md §9, GEN-12, OBJ-01): objective
## generation. The profile carries every objective value (bad ones refused); ObjectiveKit's
## cylinder, schedule and record checks; on controlled terrain the stage places a single central
## hill, nothing for "none" (combat only), multiple and sequential hills apart and clear of lava and
## spawns, an elevated hill on a raised block, zones growing with the player count, and fewer
## zones than drawn where the ground is short (a single hill, or none); generated arenas of every
## family carry valid, reproducible zones standing on their ground; the arena marks them (a
## sequential hill shows its active location) and refuses malformed records.
func test_gen_objectives() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var bad := cfg.duplicate() as BalanceConfig
	bad.multiple_zone_count = Vector2i(1, 9)
	bad.sequential_zone_count = 1
	bad.hill_min_radius = 5.0
	bad.elevated_hill_chance = 1.5
	bad.sequential_zone_seconds = 1.0
	var refused := " | ".join(bad.validate())
	check(values.get("objective_mode_weights") == cfg.objective_mode_weights and values.get("multiple_zone_count") == [cfg.multiple_zone_count.x, cfg.multiple_zone_count.y]
		and values.get("sequential_zone_count") == cfg.sequential_zone_count and values.get("sequential_zone_seconds") == cfg.sequential_zone_seconds
		and values.get("hill_radius") == cfg.hill_radius and values.get("hill_radius_per_player") == cfg.hill_radius_per_player
		and values.get("hill_min_radius") == cfg.hill_min_radius and values.get("elevated_hill_chance") == cfg.elevated_hill_chance
		and refused.contains("multiple_zone_count") and refused.contains("sequential_zone_count") and refused.contains("hill radii")
		and refused.contains("elevated_hill_chance") and refused.contains("sequential_zone_seconds") and cfg.validate().is_empty(),
		"objectives: every objective value is in the generation profile, out-of-range values are refused (%s)" % refused)
	# ObjectiveKit: the cylinder, the schedule, the record checks and the summary.
	var z0 := ObjectiveKit.zone("zone0", Vector3(1, 2, 3), 3.5, 1.5, 5.0, 0, false, "walk")
	var z1 := ObjectiveKit.zone("zone1", Vector3(20, 0, 3), 3.5, -0.5, 3.0, 1, true, "skilled")
	var z2 := ObjectiveKit.zone("zone2", Vector3(-20, 0, 3), 3.5, -0.5, 3.0, 2, false, "baseline")
	var inside := (ObjectiveKit.contains(z0, Vector3(1, 2, 3)) and ObjectiveKit.contains(z0, Vector3(1 + 3.49, 1.5, 3))
		and ObjectiveKit.contains(z0, Vector3(1, 5.0, 3 - 3.49)))
	var outside := (ObjectiveKit.contains(z0, Vector3(1 + 3.51, 2, 3)) or ObjectiveKit.contains(z0, Vector3(1, 5.01, 3))
		or ObjectiveKit.contains(z0, Vector3(1, 1.49, 3)))
	var sequential := {"mode": "sequential", "period": 60.0, "zones": [z0, z1, z2]}
	var turns: Array = []
	for t: float in [-5.0, 0.0, 30.0, 60.0, 119.9, 125.0, 180.0, 200.0]:
		turns.append(([z0, z1, z2] as Array).filter(func(z: Dictionary) -> bool: return ObjectiveKit.active(sequential, z, t)).map(
			func(z: Dictionary) -> int: return int(z["order"])))
	var single := {"mode": "single", "period": 0.0, "zones": [z0]}
	var multiple := {"mode": "multiple", "period": 0.0, "zones": [z0, z1]}
	check(inside and not outside and str(turns) == str([[0], [0], [0], [1], [1], [2], [0], [0]])
		and ObjectiveKit.active(single, z0, 500.0) and ObjectiveKit.active(multiple, z1, 0.0) and ObjectiveKit.active(multiple, z0, 170.0),
		"objectives: a zone is its upright cylinder; every zone is active all round except a sequential hill's locations, each in its turn (%s)" % str(turns))
	var broken: Array = [
		{"mode": "single", "period": 0.0, "zones": []}, {"mode": "sequential", "period": 0.0, "zones": [z0, z1]},
		{"mode": "multiple", "period": 60.0, "zones": [z0, z1]}, {"mode": "solo", "period": 0.0, "zones": [z0]},
		{"mode": "multiple", "period": 0.0, "zones": [z0, z0.merged({"order": 1}, true)]},
		{"mode": "single", "period": 0.0, "zones": [z0.merged({"tag": "none"}, true)]},
		{"mode": "single", "period": 0.0, "zones": [z0.merged({"bottom": 2.5}, true)]},
		{"mode": "single", "period": 0.0, "zones": [z0.merged({"order": 1}, true)]},
		{"mode": "single", "period": 0.0, "zones": [z0.merged({"radius": 25.0}, true)]}, "zones"]
	var refusals: Array = broken.map(func(o: Variant) -> String: return ObjectiveKit.objectives_error(o))
	check(ObjectiveKit.objectives_error(ObjectiveKit.none()) == "" and ObjectiveKit.objectives_error(single) == ""
		and ObjectiveKit.objectives_error(sequential) == "" and ObjectiveKit.objectives_error(multiple) == "" and not refusals.has("")
		and ObjectiveKit.summary(ObjectiveKit.none()) == "" and ObjectiveKit.summary(single) == "hill"
		and ObjectiveKit.summary(sequential) == "moving hill (3 spots)" and ObjectiveKit.summary(multiple) == "2 hills",
		"objectives: valid records pass, malformed ones are refused, summaries name the mode (%s)" % " | ".join(PackedStringArray(refusals)))
	# The stage on controlled terrain: the reach stage, then the objective stage.
	var plate := func(size: float) -> Dictionary:
		return TerrainKit.box(Vector3(0, -1, 0), Vector3(size, 2, size))
	var stage_run := func(pieces: Array, hazards: Array, spawn_points: Array, overrides: Dictionary, players := 2) -> Array:
		var ctx := GenContext.create(GenDescriptor.create(105, players), 0, false, 100000000)
		ctx.values = values.duplicate()
		ctx.values.merge(overrides, true)
		var spawns: Array = []
		for k in spawn_points.size():
			var at: Vector3 = spawn_points[k]
			spawns.append({"id": "spawn%d" % k, "slot": k, "position": at + Vector3(0, GenSpawnStage.LIFT, 0), "yaw": 0.0,
				"refill": {"center": at + Vector3(0, 1.2, 0), "size": GenSpawnStage.REFILL_SIZE}, "view": at + Vector3(0, 3, 4)})
		ctx.definition = {"terrain": pieces, "hazards": hazards, "features": [], "main_area": {"points": [Vector3.ZERO], "radius": 6.0},
			"spawns": spawns, "gravity": 1.0, "bounds": {"center": Vector3.ZERO, "size": Vector3(60, 40, 60)}}
		for stage: GenStage in [GenReachStage.new(), GenObjectiveStage.new()]:
			ctx.stage = stage.stage_name
			var why := stage.run(ctx)
			if why != "":
				return [why, {}, ""]
		var note := ""
		for line in ctx.notes:
			if line.begins_with("objectives"):
				note = line
		return ["", ctx.definition.get("objectives", {}), note]
	var only := func(mode: int) -> PackedFloat64Array:
		var w := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
		w[mode] = 1.0
		return w
	var flat := {"hill_radius": 3.5, "hill_radius_per_player": 0.1, "hill_min_radius": 2.5, "elevated_hill_chance": 1.0,
		"objective_mode_weights": only.call(BalanceIds.ObjectiveMode.SINGLE)}
	var one: Array = stage_run.call([plate.call(40.0)], [], [Vector3(-15, 0, -15)], flat)
	var one_zone: Dictionary = (one[1] as Dictionary).get("zones", [{}])[0] if not (one[1] as Dictionary).get("zones", []).is_empty() else {}
	var one_at: Vector3 = one_zone.get("center", Vector3.INF)
	var crowd: Array = stage_run.call([plate.call(40.0)], [], [Vector3(-15, 0, -15)], flat, 8)
	var crowd_radius := float(((crowd[1] as Dictionary).get("zones", [{}]) as Array)[0].get("radius", 0.0)) if crowd[0] == "" else 0.0
	var none_run: Array = stage_run.call([plate.call(40.0)], [], [Vector3(-15, 0, -15)], {"objective_mode_weights": only.call(BalanceIds.ObjectiveMode.NONE)})
	check(one[0] == "" and str((one[1] as Dictionary).get("mode")) == "single" and float((one[1] as Dictionary).get("period", -1.0)) == 0.0
		and Vector2(one_at.x, one_at.z).length() <= 6.0 and is_equal_approx(one_at.y, 0.0) and float(one_zone["radius"]) == 3.5
		and float(one_zone["bottom"]) == -0.5 and float(one_zone["top"]) == 3.0 and str(one_zone["tag"]) == "walk" and not one_zone["elevated"]
		and int(one_zone["order"]) == 0 and str(one_zone["id"]) == "zone0" and is_equal_approx(crowd_radius, 4.1)
		and none_run[0] == "" and none_run[1] == ObjectiveKit.none() and str(none_run[2]) == "objectives: none (combat only)",
		"objectives: a single hill in the main area of flat ground (radius 3.5 m, 4.1 m for eight players; no raised ground for an elevated wish), none for a combat-only draw (%s | %s | %s)" % [
			one[2], crowd[2], none_run[2]])
	# Multiple and sequential hills around a lava pool, with a spawn at the main area's centre.
	var lava := HazardKit.lava("lava0", Vector3(8, 0, 8), [Vector2(5, 5), Vector2(11, 5), Vector2(11, 11), Vector2(5, 11)], 0.5)
	var spread_problem := func(record: Dictionary, count: int) -> String:
		var zones: Array = record.get("zones", [])
		if zones.size() != count:
			return "%d zones" % zones.size()
		for a in zones.size():
			var za: Dictionary = zones[a]
			var ca: Vector3 = za["center"]
			var r := float(za["radius"])
			if int(za["order"]) != a or str(za["id"]) != "zone%d" % a:
				return "zone %d order or id" % a
			if Vector2(ca.x, ca.z).length() < r + GenObjectiveStage.SPAWN_CLEARANCE - 0.01:
				return "zone %d over the spawn" % a
			if HazardKit.horizontal_distance(lava, Vector2(ca.x, ca.z)) < r + GenObjectiveStage.LAVA_GAP - 0.01:
				return "zone %d by the lava" % a
			for b in range(a + 1, zones.size()):
				var cb: Vector3 = (zones[b] as Dictionary)["center"]
				if Vector2(ca.x - cb.x, ca.z - cb.z).length() < 2.0 * r + GenObjectiveStage.ZONE_GAP - 0.01:
					return "zones %d and %d overlap" % [a, b]
		return ""
	var many: Array = stage_run.call([plate.call(40.0)], [lava], [Vector3.ZERO], {"objective_mode_weights": only.call(BalanceIds.ObjectiveMode.MULTIPLE),
		"multiple_zone_count": [3, 3], "elevated_hill_chance": 0.0})
	var turn: Array = stage_run.call([plate.call(40.0)], [lava], [Vector3.ZERO], {"objective_mode_weights": only.call(BalanceIds.ObjectiveMode.SEQUENTIAL),
		"sequential_zone_count": 3, "sequential_zone_seconds": 60.0, "elevated_hill_chance": 0.0})
	var many_problem: String = spread_problem.call(many[1], 3) if many[0] == "" else str(many[0])
	var turn_problem: String = spread_problem.call(turn[1], 3) if turn[0] == "" else str(turn[0])
	check(many_problem == "" and str((many[1] as Dictionary).get("mode")) == "multiple" and float((many[1] as Dictionary).get("period", -1.0)) == 0.0
		and turn_problem == "" and str((turn[1] as Dictionary).get("mode")) == "sequential" and float((turn[1] as Dictionary).get("period", -1.0)) == 60.0
		and ObjectiveKit.objectives_error(many[1]) == "" and ObjectiveKit.objectives_error(turn[1]) == "",
		"objectives: three simultaneous hills and a three-location sequential hill (60 s each), apart and clear of the lava and the spawn (%s %s | %s %s)" % [
			many_problem, many[2], turn_problem, turn[2]])
	# An elevated hill on a raised block; fewer zones than drawn where the ground is short.
	var block := TerrainKit.box(Vector3(12, 1.25, 12), Vector3(7, 2.5, 7), 0.0, "stone", "structure")
	var high: Array = stage_run.call([plate.call(40.0), block], [], [Vector3(-15, 0, -15)], {"hill_radius": 2.5, "hill_radius_per_player": 0.0,
		"hill_min_radius": 2.5, "elevated_hill_chance": 1.0, "objective_mode_weights": only.call(BalanceIds.ObjectiveMode.SINGLE)})
	var high_zone: Dictionary = ((high[1] as Dictionary).get("zones", [{}]) as Array)[0] if high[0] == "" and not (high[1] as Dictionary)["zones"].is_empty() else {}
	var high_at: Vector3 = high_zone.get("center", Vector3.INF)
	var cut: Array = stage_run.call([plate.call(10.0)], [], [Vector3(-4.5, 0, 0)], {"objective_mode_weights": only.call(BalanceIds.ObjectiveMode.MULTIPLE),
		"multiple_zone_count": [2, 3]})
	var bare: Array = stage_run.call([plate.call(3.0)], [], [Vector3.ZERO], {"objective_mode_weights": only.call(BalanceIds.ObjectiveMode.SINGLE)})
	check(high[0] == "" and bool(high_zone.get("elevated", false)) and is_equal_approx(high_at.y, 2.5) and absf(high_at.x - 12.0) <= 2.0
		and absf(high_at.z - 12.0) <= 2.0 and str(high_zone.get("tag")) != "walk"
		and cut[0] == "" and str((cut[1] as Dictionary).get("mode")) == "single" and ((cut[1] as Dictionary)["zones"] as Array).size() == 1
		and str(cut[2]).contains("(drawn multiple)") and bare[0] == "" and bare[1] == ObjectiveKit.none() and str(bare[2]).contains("none (drawn single)"),
		"objectives: an elevated wish takes the raised block; ground short for the draw gives a single hill, or none (%s | %s | %s)" % [high[2], cut[2], bare[2]])
	# Generated arenas, every family, the modes in turn.
	var saved := [cfg.objective_mode_weights, cfg.elevated_hill_chance, cfg.topology_weights]
	cfg.elevated_hill_chance = 0.5
	var problems: PackedStringArray = []
	var stats := {zones = 0, elevated = 0, hard = 0, cut = 0}
	var modes := {}
	var shown: Dictionary = {}
	var arenas := 0
	var started := Time.get_ticks_usec()
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		for s in 2:
			var drawn := (index * 2 + s) % 4
			cfg.objective_mode_weights = only.call(drawn)
			var gen := ArenaGenerator.standard()  # after the weights: they are part of the profile
			var desc := GenDescriptor.create(105000 + index * 41 + s * 13, 2 + (index * 3 + s) % 7)
			var result := gen.generate(desc)
			if not result.ok() or result.status == GenResult.Status.FALLBACK:
				problems.append("%s seed %d: %s %s" % [family, desc.seed_value, GenResult.Status.keys()[result.status], result.error])
				continue
			arenas += 1
			var def := result.definition
			var record: Dictionary = def.get("objectives", {})
			var why := _objectives_problem(def, ObjectiveKit.MODES[drawn])
			if why != "":
				problems.append("%s seed %d: %s" % [family, desc.seed_value, why])
			modes[record.get("mode")] = int(modes.get(record.get("mode"), 0)) + 1
			stats["cut"] += 1 if str(record.get("mode")) != ObjectiveKit.MODES[drawn] else 0
			for zone: Dictionary in record.get("zones", []):
				stats["zones"] += 1
				stats["elevated"] += 1 if zone["elevated"] else 0
				stats["hard"] += 1 if str(zone["tag"]) in ["skilled", "upgrade"] else 0
			if s == 0 and str(gen.generate(desc).definition.get("objectives")) != str(record):
				problems.append("%s seed %d: objectives not deterministic" % [family, desc.seed_value])
			if not shown.has(record.get("mode")):
				shown[record.get("mode")] = result
	var elapsed := (Time.get_ticks_usec() - started) / 1000.0
	cfg.objective_mode_weights = saved[0]
	cfg.elevated_hill_chance = saved[1]
	cfg.topology_weights = saved[2]
	check(problems.is_empty() and arenas == 2 * GenTopologyStage.FAMILY_IDS.size() and int(stats["zones"]) >= 12 and shown.has("sequential") and shown.has("none"),
		"objectives: generated arenas of every family carry valid zones on their ground, clear of lava, features and spawns, apart, reproducible (%d arenas %s, %d zones, %d elevated, %d on skilled or upgrade routes, %d fewer than drawn) %s" % [
			arenas, str(modes), stats["zones"], stats["elevated"], stats["hard"], stats["cut"], "; ".join(problems)])
	print("  objectives: modes in turn, %d arenas %s: %d zones (%d elevated, %d on skilled or upgrade routes), %d fewer than drawn; %.0f ms with replays" % [
		arenas, str(modes), stats["zones"], stats["elevated"], stats["hard"], stats["cut"], elapsed])
	# The arena: markers per zone, the sequential hill's active location shown, malformed records refused.
	var marked := true
	var marks: PackedStringArray = []
	for mode: String in ["sequential", "none"]:
		if not shown.has(mode):
			continue
		var result: GenResult = shown[mode]
		var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
		var why := arena.setup(result.descriptor, result.definition, result.summary())
		var holder := arena.get_node_or_null("Objectives")
		var zones: Array = arena.objectives.get("zones", [])
		var visible: Array = []
		if holder != null:
			for child: Node in holder.get_children():
				visible.append((child as Node3D).visible)
		marked = (marked and why == "" and holder != null and holder.get_child_count() == zones.size()
			and int((arena.get_meta(&"arena_stats") as Dictionary).get("zones", -1)) == zones.size())
		if mode == "sequential" and holder != null and not zones.is_empty():
			marked = marked and visible == zones.map(func(z: Dictionary) -> bool: return int(z["order"]) == 0) and arena.describe().contains("moving hill")
			arena.set_zone_active(str(zones[1]["id"]), true)
			arena.set_zone_active(str(zones[0]["id"]), false)
			marked = marked and (holder.get_child(1) as Node3D).visible and not (holder.get_child(0) as Node3D).visible
		if mode == "none":
			marked = marked and not arena.describe().contains("hill")
		marks.append("%s: %d markers %s" % [mode, holder.get_child_count() if holder else -1, str(visible)])
		arena.free()
	if shown.is_empty():
		return
	var sample: Dictionary = (shown.get("sequential", shown.values()[0]) as GenResult).definition.duplicate(true)
	var unmarked := sample.duplicate(true)
	unmarked.erase("objectives")
	var wrong := sample.duplicate(true)
	wrong["objectives"] = {"mode": "single", "period": 0.0, "zones": []}
	check(marked and GeneratedArena.definition_error(sample) == "" and GeneratedArena.definition_error(unmarked) == ""
		and GeneratedArena.definition_error(wrong).begins_with("objectives"),
		"objectives: the arena marks every zone (a sequential hill shows its active location, set_zone_active switches), accepts a definition without objectives and refuses a malformed record (%s)" % "; ".join(marks))


## "" when a generated definition's objectives (PBZ-105) are valid for the drawn mode (or fewer
## zones), each zone standing on the terrain at its centre with its cylinder around that ground,
## clear of lava, features and spawns, and the zones apart.
## PBZ-109 (PROCEDURAL_GENERATION.md §3 step 7 and §11, GAME.md §10, BALANCE.md §10.1, GEN-11, ECO-02;
## generation.md "Loot"): LootKit (pickup volume, rewards, record checks), the loot profile and
## budget formula, GenLootStage on controlled terrain (the parkour treasure on raised ground: a
## block or a roof top; the stash under the roof, chests and loose pickups on walking ground, apart, clear of the spawn, the
## lava and the hill, the budget kept, nothing where no ground fits) and on generated arenas (valid,
## deterministic, within the budget, apart and clear, the arena's pickup nodes).
func test_gen_loot() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var bad := cfg.duplicate() as BalanceConfig
	bad.loot_treasure_chance = 1.5
	bad.loot_max_stashes = 9
	var refused := " | ".join(bad.validate())
	var negatives := 0
	for key: String in ["loot_treasure_chance", "loot_max_stashes", "loot_max_chests", "loot_chest_value", "loot_budget_per_player",
			"loot_budget_variation"]:
		var negative := cfg.duplicate() as BalanceConfig
		negative.set(key, -1 if typeof(negative.get(key)) == TYPE_INT else -0.1)
		negatives += 1 if " | ".join(negative.validate()).contains("loot plan") else 0
	var budgets := [BalanceConfig.loot_budget_for(80, 30, 0.25, 2, 0.0), BalanceConfig.loot_budget_for(80, 30, 0.25, 2, 0.5),
		BalanceConfig.loot_budget_for(80, 30, 0.25, 2, 1.0), BalanceConfig.loot_budget_for(80, 30, 0.25, 8, 0.5), cfg.loot_budget(8, 0.5)]
	check(values.get("loot_values") == [cfg.loot_loose_value, cfg.loot_chest_value, cfg.loot_stash_value, cfg.loot_treasure_value]
		and values.get("loot_budget") == [cfg.loot_budget_base, cfg.loot_budget_per_player, cfg.loot_budget_variation]
		and values.get("loot_treasure_chance") == cfg.loot_treasure_chance and values.get("loot_max_stashes") == cfg.loot_max_stashes
		and values.get("loot_max_chests") == cfg.loot_max_chests and budgets == [105, 140, 175, 320, 320] and refused.contains("loot plan")
		and negatives == 6
		and cfg.validate().is_empty(),
		"loot: the loot values are in the generation profile, the budget is (80 + 30 × players) ± 25 %% %s, out-of-range and negative plans refused" % str(budgets))
	# LootKit: the pickup volume, rewards, totals and record checks.
	var coin := LootKit.item(0, "loose", Vector3(1, 2, 3), 15, "walk")
	var box := LootKit.item(1, "locker", Vector3(-4, 0, 0), 40, "baseline")
	var inside := LootKit.contains(coin, Vector3(1.99, 2, 3)) and LootKit.contains(coin, Vector3(1, 1.5, 3)) and LootKit.contains(coin, Vector3(1, 3.6, 3))
	var outside := LootKit.contains(coin, Vector3(2.01, 2, 3)) or LootKit.contains(coin, Vector3(1, 1.49, 3)) or LootKit.contains(coin, Vector3(1, 3.61, 3))
	var record := {"budget": 60, "items": [coin, box]}
	var broken: Array = [{"budget": -1, "items": []}, {"budget": 60}, {"budget": 60.5, "items": []}, {"budget": 60, "items": [box]},
		{"budget": 60, "items": [coin.merged({"kind": "gem"}, true)]}, {"budget": 60, "items": [coin.merged({"point": Vector3(NAN, 0, 0)}, true)]},
		{"budget": 60, "items": [coin.merged({"point": Vector3(1e6, 0, 0)}, true)]}, {"budget": 60, "items": [coin.merged({"value": -5}, true)]},
		{"budget": 60, "items": [coin.merged({"value": 15.0}, true)]}, {"budget": 60, "items": [coin.merged({"tag": "none"}, true)]}, "loot"]
	var many: Array = []
	for k in LootKit.MAX_ITEMS + 1:
		many.append(LootKit.item(k, "loose", Vector3.ZERO, 15, "walk"))
	broken.append({"budget": 60, "items": many})
	var refusals: Array = broken.map(func(l: Variant) -> String: return LootKit.loot_error(l))
	check(inside and not outside and LootKit.loot_error(record) == "" and LootKit.loot_error(LootKit.none()) == "" and not refusals.has("")
		and LootKit.total(record) == 55 and LootKit.counts(record) == [1, 0, 1, 0, 0] and LootKit.reward_of("locker") == BalanceIds.Reward.LOOT_CHEST
		and LootKit.reward_of("stash") == BalanceIds.Reward.LOOT_STASH and LootKit.reward_of("treasure") == BalanceIds.Reward.LOOT_TREASURE
		and LootKit.reward_of("gem") == BalanceIds.Reward.NONE and str(box["id"]) == "loot1",
		"loot: an item's pickup volume is 1 m around its point from 0.5 m below to 1.6 m above; valid records pass, %d malformed ones are refused (%s)" % [
			broken.size(), " | ".join(PackedStringArray(refusals))])
	# The stage on controlled terrain: a plate with a raised block, a roof and a lava pool.
	var plate := TerrainKit.box(Vector3(0, -1, 0), Vector3(40, 2, 40))
	var block := TerrainKit.box(Vector3(12, 1.25, 12), Vector3(7, 2.5, 7), 0.0, "stone", "structure")
	var roof := TerrainKit.box(Vector3(-12, 3.6, 12), Vector3(7, 0.4, 7), 0.0, "stone", "structure")
	var lava := HazardKit.lava("lava0", Vector3(12, 0, -12), [Vector2(9, -15), Vector2(15, -15), Vector2(15, -9), Vector2(9, -9)], 0.5)
	var loot_run := func(seed_value: int, pieces: Array, overrides: Dictionary, spawn_at: Vector3) -> Array:
		var ctx := GenContext.create(GenDescriptor.create(seed_value, 2), 0, false, 100000000)
		ctx.values = values.duplicate()
		ctx.values.merge(overrides, true)
		var spawns := [{"id": "spawn0", "slot": 0, "position": spawn_at + Vector3(0, GenSpawnStage.LIFT, 0), "yaw": 0.0,
			"refill": {"center": spawn_at + Vector3(0, 1.2, 0), "size": GenSpawnStage.REFILL_SIZE}, "view": spawn_at + Vector3(0, 3, 4)}]
		ctx.definition = {"terrain": pieces, "hazards": [lava] if pieces.size() > 1 else [], "features": [],
			"main_area": {"points": [Vector3.ZERO], "radius": 6.0}, "spawns": spawns, "gravity": 1.0,
			"bounds": {"center": Vector3.ZERO, "size": Vector3(60, 40, 60)}}
		for stage: GenStage in [GenReachStage.new(), GenObjectiveStage.new(), GenLootStage.new()]:
			ctx.stage = stage.stage_name
			var why := stage.run(ctx)
			if why != "":
				return [why, {}, "", {}]
		var note := ""
		for line in ctx.notes:
			if line.begins_with("loot"):
				note = line
		return ["", ctx.definition.get("loot", {}), note, ctx.definition.get("objectives", {})]
	var plan := {"loot_budget": [400, 0, 0.0], "loot_treasure_chance": 1.0, "loot_max_stashes": 1, "loot_max_chests": 2,
		"objective_mode_weights": PackedFloat64Array([0.0, 1.0, 0.0, 0.0]), "elevated_hill_chance": 0.0}
	var run: Array = []
	var spawn_at := Vector3(-15, 0, -15)
	for seed_value in range(109100, 109120):
		run = loot_run.call(seed_value, [plate, block, roof], plan, spawn_at)
		if run[0] != "" or LootKit.counts(run[1])[3] == 1:
			break
	var items: Array = (run[1] as Dictionary).get("items", [])
	var by_kind := func(kind: String) -> Array: return items.filter(func(i: Dictionary) -> bool: return str(i["kind"]) == kind)
	var treasure: Array = by_kind.call("treasure")
	var stash: Array = by_kind.call("stash")
	var t_at: Vector3 = (treasure[0] as Dictionary)["point"] if treasure.size() == 1 else Vector3.INF
	var s_at: Vector3 = (stash[0] as Dictionary)["point"] if stash.size() == 1 else Vector3.INF
	var hill: Array = (run[3] as Dictionary).get("zones", [])
	var problem := _loot_problem(run[1], [spawn_at], [lava], hill)
	var specials: int = 100 + 65 + 40 * (by_kind.call("chest").size() + by_kind.call("locker").size())
	var on_block := absf(t_at.y - 2.5) < 0.01 and absf(t_at.x - 12.0) <= 3.5 and absf(t_at.z - 12.0) <= 3.5
	var on_roof := absf(t_at.y - 3.8) < 0.01 and absf(t_at.x + 12.0) <= 3.5 and absf(t_at.z - 12.0) <= 3.5
	check(run[0] == "" and problem == "" and treasure.size() == 1 and (on_block or on_roof)
		and str(treasure[0]["tag"]) != "walk" and stash.size() == 1 and absf(s_at.y) < 0.01 and absf(s_at.x + 12.0) <= 3.5 and absf(s_at.z - 12.0) <= 3.5
		and LootKit.total(run[1]) <= 400 and by_kind.call("loose").size() == (400 - specials) / 15 and int((run[1] as Dictionary)["budget"]) == 400
		and items.all(func(i: Dictionary) -> bool: return [0.0, 2.5, 3.8].any(func(h: float) -> bool: return absf((i["point"] as Vector3).y - h) < 0.01)),
		"loot: the treasure on raised ground (%s), the stash under the roof, chests and %d loose pickups on the ground, apart, clear of the spawn, the lava and the hill, within a budget of 400 (%s; %s)" % [
			str(t_at), by_kind.call("loose").size(), problem, run[2]])
	var again: Array = loot_run.call(109100, [plate, block, roof], plan, spawn_at)
	var first: Array = loot_run.call(109100, [plate, block, roof], plan, spawn_at)
	var flat: Array = loot_run.call(109100, [plate], plan, spawn_at)
	var tiny: Array = loot_run.call(109100, [TerrainKit.box(Vector3(0, -1, 0), Vector3(3, 2, 3))], plan, Vector3.ZERO)
	var flat_kinds := LootKit.counts(flat[1])
	check(again[1] == first[1] and flat[0] == "" and flat_kinds[4] == 0 and str(flat[2]).contains("no site for treasure")
		and LootKit.total(flat[1]) <= 400 and LootKit.total(flat[1]) >= 400 - 15 and tiny[0] == "" and ((tiny[1] as Dictionary)["items"] as Array).is_empty(),
		"loot: the same request places the same loot; without raised ground the treasure's value becomes loose pickups (%s); no ground, no loot (%s %s)" % [flat[2], tiny[0], tiny[2]])
	# Generated arenas: valid, deterministic, within the budget, apart and clear; the pickup nodes.
	var problems: PackedStringArray = []
	var totals := [0, 0, 0, 0, 0]
	var worth := 0
	var gen := ArenaGenerator.standard()
	var shown := false
	for k in 9:
		var desc := GenDescriptor.create(109000 + k * 7, [2, 4, 8][k % 3])
		var result := gen.generate(desc)
		if not result.ok():
			problems.append("seed %d: %s" % [desc.seed_value, result.error])
			continue
		var def := result.definition
		var loot: Dictionary = def.get("loot", {})
		var base := float(cfg.loot_budget_base + cfg.loot_budget_per_player * desc.players)
		var why := _loot_problem(loot, (def["spawns"] as Array).map(func(sp: Dictionary) -> Vector3: return sp["position"]), def["hazards"],
			(def.get("objectives", ObjectiveKit.none()) as Dictionary)["zones"])
		if why == "" and (int(loot["budget"]) < floori(base * (1.0 - cfg.loot_budget_variation)) or int(loot["budget"]) > ceili(base * (1.0 + cfg.loot_budget_variation))):
			why = "budget %d outside the formula's range" % int(loot["budget"])
		if why == "" and (loot["items"] as Array).any(func(i: Dictionary) -> bool:
				return int(i["value"]) != cfg.loot_value(LootKit.reward_of(str(i["kind"])))):
			why = "an item's value is not its kind's denomination"
		if why == "" and gen.generate(GenDescriptor.create(desc.seed_value, desc.players)).definition.get("loot") != loot:
			why = "not deterministic"
		if why == "" and not shown:
			var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
			var built := arena.setup(result.descriptor, def, result.summary())
			var holder := arena.get_node_or_null("Loot")
			var count := (loot["items"] as Array).size()
			if built != "" or holder == null or holder.get_child_count() != count or arena.loot_record() != loot:
				why = "arena loot nodes: %s" % built
			elif count > 0:
				arena.show_loot(0, false)
				if (holder.get_child(0) as Node3D).visible or str(holder.get_child(0).name) != "Loot_loot0" or not (holder.get_child(count - 1) as Node3D).visible:
					why = "show_loot"
				shown = true
			arena.free()
		if why != "":
			problems.append("seed %d (%d players): %s" % [desc.seed_value, desc.players, why])
		var c := LootKit.counts(loot)
		for i in 5:
			totals[i] += c[i]
		worth += LootKit.total(loot)
	check(problems.is_empty() and shown and totals[0] > 0 and worth > 0,
		"loot: 9 generated arenas (2, 4, 8 players) with valid, deterministic loot within the budget, apart and clear, built as pickup nodes (kinds %s, worth %d) %s" % [
			str(totals), worth, " | ".join(problems)])


## PBZ-110 (ECO-07): LootPickups' announcements are validated (arena, index, user id, value) and
## counted; a missing body is never eligible (live collection: the loot_gen and loot_rounds_gen pairs).
func test_loot_pickups() -> void:
	var before: Dictionary = LootPickups.stats.duplicate()
	var heard: Array = []
	var on_collected := func(arena: int, index: int, user: String, value: int) -> void: heard.append([arena, index, user, value])
	LootPickups.collected.connect(on_collected)
	for bad: Array in [[0, 1, "ann", 15], [3, -1, "ann", 15], [3, Economy.MAX_LOOT, "ann", 15], [3, 1, "", 15], [3, 1, "ann", -1],
			[3, 1, "ann", LootKit.MAX_VALUE + 1]]:
		LootPickups._rpc_collected(bad[0], bad[1], bad[2], bad[3])
	LootPickups._rpc_collected(3, 1, "ann", 15)
	LootPickups.collected.disconnect(on_collected)
	var refused := int(LootPickups.stats.bad) - int(before.bad)
	var received := int(LootPickups.stats.received) - int(before.received)
	check(not Session.is_host and refused == 6 and received == 1 and heard == [[3, 1, "ann", 15]] and not LootPickups.eligible("ann", null),
		"loot pickups: six malformed announcements refused, a valid one heard once; no body, no pickup (%d refused, %d received)" % [refused, received])


## Why `loot` breaks the placement rules ("" when it keeps them): a valid record within its budget,
## items GenLootStage.ITEM_GAP apart, clear of `spawn_points`, `lava` and `zones`.
func _loot_problem(loot: Dictionary, spawn_points: Array, lava: Array, zones: Array) -> String:
	var problem := LootKit.loot_error(loot)
	if problem != "":
		return problem
	if LootKit.total(loot) > int(loot["budget"]):
		return "worth %d over the budget %d" % [LootKit.total(loot), int(loot["budget"])]
	var items: Array = loot["items"]
	for a in items.size():
		var at: Vector3 = items[a]["point"]
		var c := Vector2(at.x, at.z)
		for b in range(a + 1, items.size()):
			if at.distance_to(items[b]["point"]) < GenLootStage.ITEM_GAP - 0.01:
				return "items %d and %d too close" % [a, b]
		for spawn: Vector3 in spawn_points:
			if c.distance_to(Vector2(spawn.x, spawn.z)) < GenLootStage.SPAWN_GAP - 0.01:
				return "item %d by a spawn" % a
		for hazard: Dictionary in lava:
			if HazardKit.horizontal_distance(hazard, c) < GenLootStage.LAVA_GAP - 0.01:
				return "item %d by the lava" % a
		for zone: Dictionary in zones:
			var z: Vector3 = zone["center"]
			if c.distance_to(Vector2(z.x, z.z)) < float(zone["radius"]) + GenLootStage.ZONE_GAP - 0.01:
				return "item %d in a hill" % a
	return ""


func _objectives_problem(def: Dictionary, drawn: String) -> String:
	var record: Dictionary = def.get("objectives", {})
	var problem := ObjectiveKit.objectives_error(record)
	if problem != "":
		return problem
	var zones: Array = record["zones"]
	var cfg := Balance.active()
	var most := {"none": 0, "single": 1, "sequential": cfg.sequential_zone_count, "multiple": cfg.multiple_zone_count.y}[drawn] as int
	if zones.size() > most:
		return "%d zones for a %s draw" % [zones.size(), drawn]
	var geometry := GenGeometry.of(def["terrain"])
	for k in zones.size():
		var zone: Dictionary = zones[k]
		var c: Vector3 = zone["center"]
		var r := float(zone["radius"])
		var ground: Variant = geometry.ground_at(c.x, c.z, c.y + 0.3, c.y - 0.3)
		if ground == null or absf((ground as Vector3).y - c.y) > 0.05:
			return "%s floats (%s)" % [zone["id"], str(ground)]
		if float(zone["top"]) - c.y < GenObjectiveStage.MIN_TOP - 0.01 or c.y - float(zone["bottom"]) < GenObjectiveStage.ZONE_DEPTH - 0.01:
			return "%s cylinder %s..%s" % [zone["id"], zone["bottom"], zone["top"]]
		for pool: Dictionary in def["hazards"]:
			if HazardKit.horizontal_distance(pool, Vector2(c.x, c.z)) < r + GenObjectiveStage.LAVA_GAP - 0.01:
				return "%s by %s" % [zone["id"], pool["id"]]
		for feature: Dictionary in def.get("features", []):
			if GenObjectiveStage.feature_distance(feature, Vector2(c.x, c.z)) < r + GenObjectiveStage.FEATURE_GAP - 0.01:
				return "%s by %s" % [zone["id"], feature["id"]]
		for spawn: Dictionary in def["spawns"]:
			var p: Vector3 = spawn["position"]
			if Vector2(c.x - p.x, c.z - p.z).length() < r + GenObjectiveStage.SPAWN_CLEARANCE - 0.01:
				return "%s over %s" % [zone["id"], spawn["id"]]
		for other in range(k + 1, zones.size()):
			var o: Vector3 = (zones[other] as Dictionary)["center"]
			if Vector2(c.x - o.x, c.z - o.z).length() < 2.0 * r + GenObjectiveStage.ZONE_GAP - 0.01:
				return "%s overlaps %s" % [zone["id"], zones[other]["id"]]
	return ""

## PBZ-106 (GAME.md §10 and §17 "KOTH teammates", §11, BALANCE.md §9, OBJ-02, OBJ-03; objectives.md):
## zone occupancy and contest. ZoneScoring: one player, several teammates, teammates with one enemy,
## an empty zone, free-for-all contests, simultaneous zones, an inactive zone, interrupted holds that
## keep each side's fraction, the step limit; Objectives: eligibility (counting down, protected),
## occupants by cylinder and side, the wire form (round trip, one EOS packet, malformed refused),
## status texts and tints; a generated arena's marker follows show_zone.
func test_objective_occupancy() -> void:
	var held := ZoneScoring.Status.HELD
	var judged := [ZoneScoring.judge([]), ZoneScoring.judge([0]), ZoneScoring.judge([1, 1, 1]), ZoneScoring.judge([0, 0, 1]),
		ZoneScoring.judge(["ann"]), ZoneScoring.judge(["ann", "bea"])]
	check(judged == [[ZoneScoring.Status.EMPTY, null], [held, 0], [held, 1], [ZoneScoring.Status.CONTESTED, null], [held, "ann"],
		[ZoneScoring.Status.CONTESTED, null]], "zones: empty, held by one side (any number of teammates), contested by two sides or two free-for-all players %s" % str(judged))
	# OBJ-02 in team play (sides are teams): one player, three teammates, teammates and one enemy, empty.
	var one := ZoneScoring.new(1)
	var a1 := _zone_run(one, [true], [[["ann", 0]]], 3000)
	var fresh := ZoneScoring.new(1)
	fresh.step([true], [[]], 100)
	var flipped := fresh.changed
	fresh.step([true], [[]], 100)
	var steady := not fresh.changed
	var three := ZoneScoring.new(1)
	var a3 := _zone_run(three, [true], [[["ann", 0], ["bea", 0], ["cid", 0]]], 3000)
	var versus := ZoneScoring.new(1)
	var av := _zone_run(versus, [true], [[["ann", 0], ["bea", 0], ["cid", 0], ["dan", 1]]], 3000)
	var empty := ZoneScoring.new(1)
	var ae := _zone_run(empty, [true], [[]], 3000)
	check(a1.map(func(a: Dictionary) -> String: return a.actor) == ["ann", "ann", "ann"] and one.status_of(0) == held and one.holder_of(0) == 0
		and a3.map(func(a: Dictionary) -> String: return a.actor) == ["ann", "bea", "cid"] and a3.all(func(a: Dictionary) -> bool: return a.side == 0)
		and av.is_empty() and versus.status_of(0) == ZoneScoring.Status.CONTESTED and ae.is_empty() and empty.status_of(0) == ZoneScoring.Status.EMPTY
		and flipped and steady and three.occupants[0] == ["ann", "bea", "cid"],
		"OBJ-02: one player earns one award per second; three teammates earn one rate together, in turn; one enemy stops everyone; an empty zone earns nothing (%d/%d/%d/%d)" % [
			a1.size(), a3.size(), av.size(), ae.size()])
	# Interrupted holds: each side keeps its own fraction; an inactive zone scores nothing; one step counts at most MAX_STEP_MS.
	var broken := ZoneScoring.new(1)
	var parts := [_zone_run(broken, [true], [[["ann", 0]]], 600), _zone_run(broken, [true], [[["ann", 0], ["dan", 1]]], 1000),
		_zone_run(broken, [true], [[["dan", 1]]], 700), _zone_run(broken, [true], [[]], 500), _zone_run(broken, [true], [[["ann", 0]]], 400)]
	var dan_before := broken.held_ms(0, 1)
	var dan_award := _zone_run(broken, [true], [[["dan", 1]]], 300)
	var off := ZoneScoring.new(1)
	var ao := _zone_run(off, [false], [[["ann", 0]]], 3000)
	var stall := ZoneScoring.new(1)
	var as_ := stall.step([true], [[["ann", 0]]], 5000)
	check(parts[0].is_empty() and parts[1].is_empty() and parts[2].is_empty() and parts[3].is_empty() and parts[4].size() == 1
		and broken.held_ms(0, 0) == 0 and dan_before == 700 and dan_award.size() == 1 and dan_award[0].actor == "dan" and broken.held_ms(0, 1) == 0
		and ao.is_empty() and off.status_of(0) == ZoneScoring.Status.INACTIVE and off.occupants[0].is_empty()
		and as_.size() == 1 and stall.held_ms(0, 0) == 0 and ZoneScoring.MAX_STEP_MS == ZoneScoring.POINT_MS,
		"zones: an interrupted hold keeps each side's own time (600 + 400 ms is one award, another side's 700 + 300 ms its own), an inactive zone earns nothing, a 5 s stall counts %d ms (one award, never a burst)" % ZoneScoring.MAX_STEP_MS)
	# OBJ-03 in free-for-all (sides are players): two distinct players contest; simultaneous zones score apart.
	var ffa := ZoneScoring.new(2)
	var apart := _zone_run(ffa, [true, true], [[["ann", "ann"]], [["bea", "bea"]]], 2000)
	var both := _zone_run(ffa, [true, true], [[["ann", "ann"], ["bea", "bea"]], []], 2000)
	var trio := ZoneScoring.new(1)
	var at := _zone_run(trio, [true], [[["ann", "ann"], ["bea", "bea"], ["cid", "cid"]]], 2000)
	var per_zone := apart.map(func(a: Dictionary) -> String: return "%d:%s" % [a.zone, a.actor])
	check(per_zone == ["0:ann", "1:bea", "0:ann", "1:bea"] and both.is_empty() and ffa.status_of(0) == ZoneScoring.Status.CONTESTED
		and ffa.status_of(1) == ZoneScoring.Status.EMPTY and at.is_empty() and trio.status_of(0) == ZoneScoring.Status.CONTESTED,
		"OBJ-03: in free-for-all each holder of a zone earns alone, two zones score at once, two or three distinct players contest %s" % str(per_zone))
	# Objectives: eligibility and sides on real bodies (outside a session: in play everywhere). The
	# state is set, not assumed: Session._reset_session() keeps it, so earlier lobby tests leave LOBBY.
	var saved_state := Session.state
	Session.state = Session.State.MAIN_MENU
	var saved_enabled := Groups.config.teams_enabled
	var saved_teams := Groups.teams.duplicate()
	Groups.config.teams_enabled = true
	Groups.teams = {"ann": 0, "bea": 0, "dan": 1}
	var zone := ObjectiveKit.zone("hill", Vector3(0, 0, 0), 3.5, -0.5, 3.0, 0, false, "walk")
	var far := ObjectiveKit.zone("far", Vector3(40, 0, 0), 3.5, -0.5, 3.0, 1, false, "walk")
	var root := Node3D.new()
	add_child(root)
	var bodies := {}
	var spots := {"ann": Vector3(1, 0.2, 0), "bea": Vector3(-1, 0.2, 1), "dan": Vector3(0, 0.2, -2), "eve": Vector3(3.6, 0.2, 0), "fay": Vector3(0, 3.2, 0)}
	for user: String in spots:
		var body := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
		body.setup(user, false)
		root.add_child(body)
		bodies[user] = body
	await get_tree().physics_frame
	for user: String in spots:
		(bodies[user] as PlayerCharacter).global_position = spots[user]
	var everyone := Objectives.occupants_in([zone, far], bodies)
	var why_not := []
	for user: String in ["ann", "bea", "dan"]:
		var body := bodies[user] as PlayerCharacter
		why_not.append("%s: tree %s, session %s, in play %s, alive %s, protected %s, at %s" % [user, body.is_inside_tree(), Session.is_in_session(),
			MatchArena.in_play(user), Respawns.alive(user), Respawns.is_protected(user), str(body.global_position)])
	Respawns.counting["dan"] = Time.get_ticks_msec() + 5000
	var dan_dead := Objectives.occupants_in([zone, far], bodies)
	Respawns.counting.erase("dan")
	Respawns.protected_until["dan"] = Time.get_ticks_msec() + 5000
	var dan_protected := Objectives.occupants_in([zone, far], bodies)
	var protected_eligible := Objectives.eligible("dan", bodies["dan"])
	Respawns.protected_until.erase("dan")
	Groups.config.teams_enabled = false
	var ffa_sides := Objectives.occupants_in([zone], bodies)
	Groups.config.teams_enabled = true
	check(everyone == [[["ann", 0], ["bea", 0], ["dan", 1]], []] and dan_dead == [[["ann", 0], ["bea", 0]], []]
		and dan_protected == dan_dead and not protected_eligible and Objectives.eligible("dan", bodies["dan"])
		and ffa_sides == [[["ann", "ann"], ["bea", "bea"], ["dan", "dan"]]] and not Objectives.eligible("ann", null),
		"Objectives: occupants are the players inside the cylinder (not 0.1 m beyond its edge nor above its top) with their team, or themselves in free-for-all; a player counting down or spawn-protected neither scores nor contests %s (%s)" % [str(everyone), "; ".join(PackedStringArray(why_not))])
	Session.state = saved_state
	root.queue_free()
	# The wire form: a round trip, the widest state in one EOS packet, malformed states refused.
	var state := ZoneScoring.new(3)
	state.status = [[held, 1], [ZoneScoring.Status.CONTESTED, null], [held, "ann"]]
	state.progress = {0: {1: 400, 0: 250}, 2: {"ann": 999, "bea": 10}}
	state.turns = {0: 5, 2: 1}
	var wire := Objectives.encode(7, 12, state)
	var back := Objectives.decode(wire)
	var round_trip := (Objectives.validate(wire) == "" and back.status == state.status and back.progress == state.progress and back.turns == state.turns
		and int(wire.a) == 7 and int(wire.n) == 12)
	var wide := ZoneScoring.new(ObjectiveKit.MAX_ZONES)
	for i in ObjectiveKit.MAX_ZONES:
		var user := "%032x" % (i + 1)
		wide.status[i] = [held, user]
		wide.turns[i] = ZoneScoring.MAX_TURN - 1
		var held_times := {}
		for k in Product.HARD_MAX_PLAYERS:
			held_times["%032x" % (k + 1)] = 999
		for team in GroupConfig.MAX_TEAMS:
			held_times[team] = 999
		wide.progress[i] = held_times
	var wide_wire := Objectives.encode(1 << 39, 1 << 39, wide)
	var wide_size := var_to_bytes(wide_wire).size()
	var bad := func(change: Callable) -> String:
		var d := wire.duplicate(true)
		change.call(d)
		return Objectives.validate(d)
	var refusals := [Objectives.validate("x"), Objectives.validate({}),
		bad.call(func(d: Dictionary) -> void: d.s = PackedInt32Array([held, 0, 0])),  # held without a holder
		bad.call(func(d: Dictionary) -> void: d.s = PackedInt32Array([ZoneScoring.Status.EMPTY | (1 << 2), 0, 0])),  # a holder of an empty zone
		bad.call(func(d: Dictionary) -> void: d.s = PackedInt32Array([held | ((Objectives.USER_CODE + 5 + 1) << 2), 0, 0])),  # an unknown user
		bad.call(func(d: Dictionary) -> void: d.s = PackedInt32Array([held | ((GroupConfig.MAX_TEAMS + 1) << 2), 0, 0])),  # no such team
		bad.call(func(d: Dictionary) -> void: d.p = PackedInt32Array([0 | (0 << 10) | (1 << 13)])),  # no held time
		bad.call(func(d: Dictionary) -> void: d.p = PackedInt32Array([1000 | (0 << 10) | (1 << 13)])),  # a whole second
		bad.call(func(d: Dictionary) -> void: d.p = PackedInt32Array([5 | (3 << 10) | (1 << 13)])),  # no such zone
		bad.call(func(d: Dictionary) -> void: d.p = PackedInt32Array([5 | (0 << 10) | (1 << 13), 7 | (0 << 10) | (1 << 13)])),  # repeated
		bad.call(func(d: Dictionary) -> void: d.t = PackedInt32Array([0, -1, 0])),
		bad.call(func(d: Dictionary) -> void: d.t = PackedInt32Array([0])),
		bad.call(func(d: Dictionary) -> void: d.u = PackedStringArray(["ann", "ann"])),
		bad.call(func(d: Dictionary) -> void: d.u = PackedStringArray(["bad id!", "bea"])),
		bad.call(func(d: Dictionary) -> void: d.n = -1),
		bad.call(func(d: Dictionary) -> void:
			var nine := PackedInt32Array()
			nine.resize(ObjectiveKit.MAX_ZONES + 1)
			d.s = nine
			d.t = nine
			d.p = PackedInt32Array())]
	check(round_trip and Objectives.validate(wide_wire) == "" and wide_size + RPC_HEADROOM <= EOS_PACKET_LIMIT and refusals.all(func(r: String) -> bool: return r != ""),
		"Objectives: the wire form round-trips, eight held zones with every side's held time fit one EOS packet (%d bytes), %d malformed states refused %s" % [
			wide_size, refusals.size(), str(refusals)])
	print("  objectives: widest state %d bytes" % wide_size)
	# Texts and tints from a player's point of view.
	var texts := [Objectives.status_text(held, 0, "ann"), Objectives.status_text(held, 1, "ann"), Objectives.status_text(held, "ann", "ann"),
		Objectives.status_text(ZoneScoring.Status.CONTESTED, null, "ann"), Objectives.status_text(ZoneScoring.Status.EMPTY, null, "ann")]
	var tints := [Objectives.tint_of(ZoneScoring.Status.EMPTY, null), Objectives.tint_of(ZoneScoring.Status.CONTESTED, null), Objectives.tint_of(held, 1)]
	var team_colour := Groups.palette().color_at(Groups.config.team_colors[1])
	check(texts == ["your team", Groups.team_name(1), "you", "contested", "empty"] and tints[0] == Color(GeneratedArena.ZONE_RING_COLOUR, 1.0)
		and tints[1] == Objectives.CONTESTED_COLOUR and tints[2] == team_colour,
		"Objectives: zone texts from the player's side %s and marker tints (gold, red, the holder's team colour)" % str(texts))
	Groups.config.teams_enabled = saved_enabled
	Groups.teams = saved_teams
	# A generated arena's marker: show_zone hides, shows and tints one zone's own materials.
	var cfg := Balance.active()
	var saved_weights := cfg.objective_mode_weights
	cfg.objective_mode_weights = PackedFloat64Array([0.0, 1.0, 0.0, 0.0])
	var gen := ArenaGenerator.standard()
	var result: GenResult = null
	for k in 12:
		var made := gen.generate(GenDescriptor.create(106000 + k, 2))  # requests under the same profile
		if made.ok() and not (made.definition["objectives"]["zones"] as Array).is_empty():
			result = made
			break
	cfg.objective_mode_weights = saved_weights
	check(result != null, "objectives: a single-hill arena generated")
	if result == null:
		return
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	var marker := arena.get_node("Objectives").get_child(0) as Node3D
	var wall := marker.get_node("Wall") as MeshInstance3D
	arena.show_zone(0, true, Color.RED)
	var tinted := (marker.visible and (wall.material_override as StandardMaterial3D).albedo_color == Color(Color.RED, GeneratedArena.ZONE_WALL_COLOUR.a)
		and (marker.get_node("Ring") as Decal).modulate == Color(Color.RED, GeneratedArena.ZONE_RING_COLOUR.a)
		and wall.material_override != GeneratedArena.zone_material() and GeneratedArena.zone_material().albedo_color == GeneratedArena.ZONE_WALL_COLOUR)
	arena.show_zone(0, false, Color.RED)
	arena.show_zone(5, true, Color.RED)  # no such zone: nothing
	var plain := MatchWorld.new()
	check(why == "" and tinted and not marker.visible and arena.objective_record() == arena.objectives and plain.objective_record() == ObjectiveKit.none(),
		"objectives: the arena shows, hides and tints one zone's own marker (seed %d)" % result.descriptor.seed_value)
	plain.free()
	arena.free()


## PBZ-108 (GAME.md §4.4, BALANCE.md §7.1, CMB-18; objectives.md "Removals"): objective removals
## (RemovalTracker) on the arena clock: one removal per genuine knockback exit (an enemy's push on
## the victim's life, landed while it occupied the zone, within 2 s of the exit, after at least
## 0.5 s inside, not pointing into the zone), to the last enemy pusher; none for a voluntary exit
## (no push, an old one, an inward push), a short stay, a death, a team change, a relocation, a host
## teleport or a stall; the same attacker, victim and zone debounced for 2 s; the push consumed.
func test_objective_removal() -> void:
	var z0 := ObjectiveKit.zone("zone0", Vector3.ZERO, 3.5, -0.5, 3.0, 0, false, "walk")
	var z1 := ObjectiveKit.zone("zone1", Vector3(20, 0, 0), 3.5, -0.5, 3.0, 1, false, "walk")
	var teams := {"ann": 0, "cid": 0, "dan": 1}
	var enemy := func(a: String, v: String) -> bool: return a != v and int(teams.get(a, -1)) != int(teams.get(v, -2))
	var cfg := Balance.active()
	var inner := Vector3(3.0, 0, 0)
	var out := Vector3(4.2, 0, 0)
	var t := RemovalTracker.new()
	t.configure(cfg)
	var zones := [z0]
	var on := [true]
	var runs: Dictionary = {}
	runs.settle = _removal_walk(t, zones, on, inner, 1, enemy, 0, 600)
	t.push("dan", "ann", 1, Vector3(5, 0, 0), 650)
	runs.genuine = _removal_walk(t, zones, on, out, 1, enemy, 700, 800)
	_removal_walk(t, zones, on, inner, 1, enemy, 900, 1500)
	t.push("dan", "ann", 1, Vector3(5, 0, 0), 1550)
	runs.jitter = _removal_walk(t, zones, on, out, 1, enemy, 1600, 1600)
	_removal_walk(t, zones, on, inner, 1, enemy, 2000, 2700)
	t.push("dan", "ann", 1, Vector3(5, 0, 0), 2750)
	runs.after_debounce = _removal_walk(t, zones, on, out, 1, enemy, 2800, 2800)
	_removal_walk(t, zones, on, inner, 1, enemy, 5000, 5300)
	t.push("dan", "ann", 1, Vector3(5, 0, 0), 5350)
	runs.short = _removal_walk(t, zones, on, out, 1, enemy, 5400, 5400)
	_removal_walk(t, zones, on, inner, 1, enemy, 6000, 7000)
	runs.hit_before_entry = _removal_walk(t, zones, on, out, 1, enemy, 7100, 7100)
	_removal_walk(t, zones, on, inner, 1, enemy, 8000, 8000)
	t.push("dan", "ann", 1, Vector3(5, 0, 0), 8100)
	_removal_walk(t, zones, on, inner, 1, enemy, 8100, 10200)
	runs.late = _removal_walk(t, zones, on, out, 1, enemy, 10300, 10300)
	_removal_walk(t, zones, on, inner, 1, enemy, 11000, 11700)
	t.push("dan", "ann", 1, Vector3(-5, 0, 0), 11750)
	runs.inward = _removal_walk(t, zones, on, out, 1, enemy, 11800, 11800)
	_removal_walk(t, zones, on, inner, 1, enemy, 13000, 13700)
	t.push("dan", "ann", 1, Vector3(0, 0, 5), 13750)
	runs.sideways = _removal_walk(t, zones, on, out, 1, enemy, 13800, 13800)
	_removal_walk(t, zones, on, Vector3.ZERO, 1, enemy, 16000, 16700)
	t.push("dan", "ann", 1, Vector3(0, 6, 0), 16750)
	runs.top = _removal_walk(t, zones, on, Vector3(0, 3.4, 0), 1, enemy, 16800, 16800)
	_removal_walk(t, zones, on, inner, 1, enemy, 19000, 19700)
	t.push("dan", "ann", 1, Vector3(5, 0, 0), 19750)
	runs.death = _removal_walk(t, zones, on, out, -1, enemy, 19800, 19800)
	_removal_walk(t, zones, on, inner, 2, enemy, 20000, 20700)
	runs.new_life = _removal_walk(t, zones, on, out, 2, enemy, 20800, 20800)
	_removal_walk(t, zones, on, inner, 2, enemy, 23000, 23700)
	t.push("dan", "ann", 2, Vector3(5, 0, 0), 23750)
	teams.ann = 1
	runs.team_change = _removal_walk(t, zones, on, out, 2, enemy, 23800, 23800)
	teams.ann = 0
	var credited: Array = runs.genuine + runs.after_debounce + runs.sideways + runs.top
	check(runs.settle.is_empty() and runs.genuine == [{zone = 0, attacker = "ann", victim = "dan", life = 1}] and runs.after_debounce.size() == 1
		and runs.sideways.size() == 1 and runs.top.size() == 1 and credited.all(func(r: Dictionary) -> bool: return r.attacker == "ann" and r.zone == 0)
		and [runs.jitter, runs.short, runs.hit_before_entry, runs.late, runs.inward, runs.death, runs.new_life, runs.team_change].all(
			func(r: Array) -> bool: return r.is_empty()),
		"CMB-18: one removal per genuine knockback exit (outward, sideways, out of the top), none for boundary jitter within 2 s, a short stay, a push before entering, an old push, an inward push, a death, a push on an earlier life, a team change %s" % str(t.stats))
	check(t.stats.removals == 4 and t.stats.debounced == 1 and t.stats.short == 1 and t.stats.no_hit == 3 and t.stats.inward == 1
		and t.stats.friendly == 1 and t.stats.ended == 1 and t.stats.exits == 11 and t.stats.pushes == 10 and t.pending() == 1,
		"CMB-18: each refusal counted once by its reason, credited pushes consumed %s" % str(t.stats))
	# The last enemy pusher is credited; relocation, a host teleport and a stall forget occupancy.
	var last := RemovalTracker.new()
	last.configure(cfg)
	_removal_walk(last, zones, on, inner, 1, enemy, 0, 700)
	last.push("dan", "ann", 1, Vector3(5, 0, 0), 720)
	last.push("dan", "cid", 1, Vector3(5, 0, 0), 740)
	var to_cid := _removal_walk(last, zones, on, out, 1, enemy, 800, 800)
	var moving := RemovalTracker.new()
	moving.configure(cfg)
	_removal_walk(moving, [z0, z1], [true, false], inner, 1, enemy, 0, 700)
	moving.push("dan", "ann", 1, Vector3(5, 0, 0), 750)
	var relocated := _removal_walk(moving, [z0, z1], [false, true], inner, 1, enemy, 800, 800)
	relocated.append_array(_removal_walk(moving, [z0, z1], [false, true], out, 1, enemy, 900, 900))
	var teleported := RemovalTracker.new()
	teleported.configure(cfg)
	_removal_walk(teleported, zones, on, inner, 1, enemy, 0, 700)
	teleported.push("dan", "ann", 1, Vector3(5, 0, 0), 750)
	teleported.forget("dan")
	var after_teleport := _removal_walk(teleported, zones, on, out, 1, enemy, 800, 800)
	var stalled := RemovalTracker.new()
	stalled.configure(cfg)
	_removal_walk(stalled, zones, on, inner, 1, enemy, 0, 700)
	stalled.push("dan", "ann", 1, Vector3(5, 0, 0), 750)
	var after_stall := _removal_walk(stalled, zones, on, out, 1, enemy, 2000, 2000)
	check(to_cid == [{zone = 0, attacker = "cid", victim = "dan", life = 1}] and relocated.is_empty() and moving.stats.exits == 0
		and after_teleport.is_empty() and teleported.stats.exits == 0 and teleported.pending() == 0 and after_stall.is_empty() and stalled.stats.exits == 0,
		"CMB-18, OBJ-04: the last enemy pusher is credited; a relocation, a host teleport and a 1.3 s stall are no exits")
	# Outward directions and the angle's configuration.
	var dirs := [RemovalTracker.outward(z0, Vector3(0, 0, -5)), RemovalTracker.outward(z0, Vector3(1, 3.5, 0)),
		RemovalTracker.outward(z0, Vector3(1, -1, 0)), RemovalTracker.outward(z0, Vector3(1, 1, 0))]
	var wide := cfg.duplicate() as BalanceConfig
	wide.removal_max_push_angle = 180.0
	var any := RemovalTracker.new()
	any.configure(wide)
	_removal_walk(any, zones, on, inner, 1, enemy, 0, 700)
	any.push("dan", "ann", 1, Vector3(-5, 0, 0), 750)
	var inward_wide := _removal_walk(any, zones, on, out, 1, enemy, 800, 800)
	var bad := cfg.duplicate() as BalanceConfig
	bad.removal_max_push_angle = 80.0
	var refused := " | ".join(bad.validate())
	bad.removal_max_push_angle = 181.0
	refused += " | " + " | ".join(bad.validate())
	check(dirs == [Vector3(0, 0, -1), Vector3.UP, Vector3.DOWN, Vector3.ZERO] and is_equal_approx(t.min_push_cos, -0.5) and inward_wide.size() == 1
		and refused.count("removal_max_push_angle") == 2 and cfg.validate().is_empty(),
		"removal: outward through the side, the top and the bottom, none inside %s; 120° by default, 180° credits an inward push, 80° and 181° refused" % str(dirs))


## Steps `t` every 100 ms over arena ms [`from_ms`, `to_ms`] with "dan" standing at `at` on life
## `life` (-1: dead, no longer eligible), the zones' activity `flags`; the removals.
func _removal_walk(t: RemovalTracker, zones: Array, flags: Array, at: Vector3, life: int, enemy: Callable, from_ms: int, to_ms: int) -> Array:
	var removals: Array = []
	var ms := from_ms
	while ms <= to_ms:
		var inside: Array = []
		for zone: Dictionary in zones:
			inside.append([["dan", 1]] if life >= 0 and ObjectiveKit.contains(zone, at) else [])
		var probe := func(_user: String) -> Dictionary: return {position = at, life = life} if life >= 0 else {}
		removals.append_array(t.step(zones, flags, inside, probe, enemy, ms))
		ms += 100
	return removals


## PBZ-107 (GAME.md §10, PROCEDURAL_GENERATION.md §10, OBJ-04; objectives.md "Relocation"): a
## moving (sequential) hill. ObjectiveKit's turns in whole milliseconds of the arena clock; the
## host's step split at a relocation; held time following the hill (no stale occupancy: the old
## location scores nothing after its turn; no duplicate: every held millisecond counts once, a
## hitch across the boundary credited to each location's holder); previews, timing texts, the
## faint marker and the warning's configuration.
func test_objective_relocation() -> void:
	var z0 := ObjectiveKit.zone("zone0", Vector3(0, 0, 0), 3.5, -0.5, 3.0, 0, false, "walk")
	var z1 := ObjectiveKit.zone("zone1", Vector3(20, 0, 0), 3.5, -0.5, 3.0, 1, false, "walk")
	var z2 := ObjectiveKit.zone("zone2", Vector3(-20, 0, 0), 3.5, -0.5, 3.0, 2, false, "walk")
	var moving := {"mode": "sequential", "period": 10.0, "zones": [z0, z1, z2]}
	var single := {"mode": "single", "period": 0.0, "zones": [z0]}
	var turns := [-500.0, 0.0, 9999.0, 10000.0, 29999.0, 30000.0, 45000.0].map(func(ms: float) -> int: return ObjectiveKit.turn_at(moving, ms))
	check(turns == [0, 0, 0, 1, 2, 0, 1] and ObjectiveKit.turn_at(single, 5000.0) == -1 and ObjectiveKit.period_ms(moving) == 10000
		and ObjectiveKit.next_move_ms(moving, 2500.0) == 10000.0 and ObjectiveKit.next_move_ms(moving, 10000.0) == 20000.0
		and ObjectiveKit.next_move_ms(single, 2500.0) == INF and ObjectiveKit.index_of_order(moving, 2) == 2 and ObjectiveKit.index_of_order(moving, 5) == -1
		and ObjectiveKit.active(moving, z1, 10.0) and not ObjectiveKit.active(moving, z0, 10.0) and ObjectiveKit.active(single, z0, 99.0),
		"relocation: a moving hill's turns in whole milliseconds of the arena clock %s, the next move, other modes always active" % str(turns))
	# The host's step plan: one part, or two around a relocation.
	var plans := [Objectives.step_plan(moving, -1, 500), Objectives.step_plan(moving, 4000, 4016), Objectives.step_plan(moving, 9990, 10010),
		Objectives.step_plan(moving, 9500, 10000), Objectives.step_plan(moving, 10000, 10016), Objectives.step_plan(single, 9990, 10010),
		Objectives.step_plan(moving, 600, 600)]
	check(plans == [[[[true, false, false], 0]], [[[true, false, false], 16]], [[[true, false, false], 10], [[false, true, false], 10]],
		[[[true, false, false], 500], [[false, true, false], 0]], [[[false, true, false], 16]], [[[true], 20]], [[[true, false, false], 0]]],
		"relocation: the host's step splits at the boundary (the time before it at the old location, the rest at the new one) %s" % str(plans))
	# OBJ-04: held time follows the hill; the old location scores nothing after its turn.
	var at_a := [[["ann", 0]], [], []]
	var at_b := [[], [["ann", 0]], []]
	var s := ZoneScoring.new(3)
	var first := _relocate_run(s, moving, at_a, 300, 9900)
	var held_before := s.held_ms(0, 0)
	var stale := _relocate_run(s, moving, at_a, 9900, 13000)
	var after_move := [s.status_of(0), s.status_of(1), s.held_ms(0, 0), s.held_ms(1, 0), s.occupants[0]]
	var arrive := _relocate_run(s, moving, at_b, 13000, 13300)
	check(first.size() == 9 and held_before == 600 and stale.is_empty()
		and after_move == [ZoneScoring.Status.INACTIVE, ZoneScoring.Status.EMPTY, 0, 700, []]
		and arrive.size() == 1 and arrive[0].zone == 1 and arrive[0].actor == "ann" and s.held_ms(1, 0) == 0,
		"OBJ-04: 9.7 s at the first location then 0.3 s at the next are ten awards exactly; standing at the old location after its turn earns nothing; the 0.7 s fraction follows the hill %s" % str(after_move))
	# A hitch across the boundary: each location's holder gets its own part.
	var duel := ZoneScoring.new(3)
	var both := [[["ann", 0]], [["dan", 1]], []]
	var before := _relocate_run(duel, moving, both, 0, 9500)
	var hitch := Objectives.advance(duel, moving, 9500, 10500, both)
	check(before.size() == 9 and before.all(func(a: Dictionary) -> bool: return a.actor == "ann") and hitch.size() == 1 and hitch[0].actor == "ann"
		and hitch[0].zone == 0 and duel.held_ms(1, 1) == 500 and duel.status_of(1) == ZoneScoring.Status.HELD and duel.holder_of(1) == 1
		and duel.status_of(0) == ZoneScoring.Status.INACTIVE and duel.changed,
		"OBJ-04: a 1 s step across the move gives its first half to the old location's holder (its tenth award) and the rest to the new one's (500 ms)")
	# gather: the same side's times add up to just under a point; the rotation follows.
	var g := ZoneScoring.new(3)
	g.progress = {0: {0: 600, 1: 300}, 2: {0: 700}}
	g.turns = {0: 2, 2: 3}
	g.gather(1)
	var gathered := [g.progress.duplicate(true), g.turns.duplicate()]
	g.gather(7)
	check(gathered == [{1: {0: 999, 1: 300}}, {1: 5}] and g.progress == {1: {0: 999, 1: 300}},
		"relocation: held times and the rotation gather at the active location, a side's sum kept under a point %s" % str(gathered))
	# Previews, timing texts and the warning's configuration.
	var previews := [Objectives.preview_index(moving, 2000.0, 10.0), Objectives.preview_index(moving, 2000.0, 5.0), Objectives.preview_index(moving, 6000.0, 5.0),
		Objectives.preview_index(moving, 25000.0, 5.0), Objectives.preview_index(single, 9000.0, 5.0), Objectives.preview_index(moving, 9000.0, 0.0)]
	var texts := [Objectives.timing_text(moving, 2000.0), Objectives.timing_text(moving, 9001.0), Objectives.timing_text(moving, -3000.0),
		Objectives.timing_text(single, 2000.0)]
	var cfg := Balance.active()
	var bad := cfg.duplicate() as BalanceConfig
	bad.relocation_warning_seconds = -1.0
	check(previews == [1, -1, 1, 0, -1, -1] and texts == [" · moves in 8 s", " · moves in 1 s", " · moves in 10 s", ""]
		and " | ".join(bad.validate()).contains("relocation_warning_seconds") and cfg.validate().is_empty(),
		"relocation: the next location previews in the warning's last seconds %s, the HUD counts down to the move %s, a negative warning is refused" % [str(previews), str(texts)])
	# The faint marker of a generated moving hill.
	var saved_weights := cfg.objective_mode_weights
	cfg.objective_mode_weights = PackedFloat64Array([0.0, 0.0, 1.0, 0.0])
	var gen := ArenaGenerator.standard()
	var result: GenResult = null
	for k in 12:
		var made := gen.generate(GenDescriptor.create(107000 + k, 2))
		if made.ok() and (made.definition["objectives"]["zones"] as Array).size() >= 2:
			result = made
			break
	cfg.objective_mode_weights = saved_weights
	check(result != null, "relocation: a moving-hill arena generated")
	if result == null:
		return
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	var marker := arena.get_node("Objectives").get_child(1) as Node3D
	var ring := marker.get_node("Ring") as Decal
	var wall := (marker.get_node("Wall") as MeshInstance3D).material_override as StandardMaterial3D
	var gold := Objectives.tint_of(ZoneScoring.Status.EMPTY, null)
	arena.show_zone(1, true, gold, true)
	var faint := [marker.visible, ring.modulate.a, wall.albedo_color.a]
	arena.show_zone(1, true, gold)
	check(why == "" and faint[0] and is_equal_approx(faint[1], GeneratedArena.ZONE_RING_COLOUR.a * GeneratedArena.ZONE_PREVIEW_ALPHA)
		and is_equal_approx(faint[2], GeneratedArena.ZONE_WALL_COLOUR.a * GeneratedArena.ZONE_PREVIEW_ALPHA)
		and is_equal_approx(ring.modulate.a, GeneratedArena.ZONE_RING_COLOUR.a) and is_equal_approx(wall.albedo_color.a, GeneratedArena.ZONE_WALL_COLOUR.a),
		"relocation: the next location's marker shows faint as a preview, then whole (seed %d) %s" % [result.descriptor.seed_value, str(faint)])
	arena.free()


## Runs the host's steps of `record` over arena ms (`from_ms`, `to_ms`] in 100 ms steps with the
## same occupants (Objectives.advance); the awards.
func _relocate_run(s: ZoneScoring, record: Dictionary, inside: Array, from_ms: int, to_ms: int) -> Array[Dictionary]:
	var awards: Array[Dictionary] = []
	var last := from_ms
	while last < to_ms:
		var now := mini(last + 100, to_ms)
		awards.append_array(Objectives.advance(s, record, last, now, inside))
		last = now
	return awards


## Runs `s` for `ms` in 100 ms steps with the same activity and occupants; the awards.
func _zone_run(s: ZoneScoring, active: Array, inside: Array, ms: int) -> Array[Dictionary]:
	var awards: Array[Dictionary] = []
	var left := ms
	while left > 0:
		var dt := mini(100, left)
		awards.append_array(s.step(active, inside, dt))
		left -= dt
	return awards


## PBZ-099 (GAME.md §4.4 and §9.2, CMB-15, GEN-08): lethal hazards. Every hazard kind is an elimination
## reason and an environmental cause with a death notice; a generated arena answers lethal_hazard
## exactly where the lethal volume is (feet on the ground inside the footprint, not just above
## LETHAL_HEIGHT, not on the walkable ring around it), a hand-made map never. Through Combat a lava
## death is credited to the last opposing hitter after twelve seconds without three continuous
## seconds of stable ground (no short timeout), a lone one is uncredited, each with its own event,
## and only the credited one scores (one environmental elimination event).
func test_lethal_hazards() -> void:
	var kinds_ok := WorldSync.HAZARD_REASONS == HazardKit.KINDS
	for kind: String in HazardKit.KINDS:
		kinds_ok = (kinds_ok and kind in WorldSync.ELIMINATION_REASONS and StringName(kind) in Combat.ENVIRONMENTAL_CAUSES
			and StringName(kind) in Combat.CAUSES and MatchHud.HAZARD_PLACES.has(StringName(kind)))
	check(kinds_ok and MatchHud.HAZARD_PLACES.has(&"void"),
		"lethal hazards: every hazard kind (%s) is an elimination reason, an environmental cause and has a death notice" % ", ".join(HazardKit.KINDS))
	# A generated arena with lava (forced, open floors).
	var cfg := Balance.active()
	var saved_weights := cfg.topology_weights
	var saved_chance := cfg.lava_chance
	cfg.lava_chance = 1.0
	var weights := PackedFloat64Array()
	weights.resize(GenTopologyStage.FAMILY_IDS.size())
	weights.fill(0.0)
	weights[GenTopologyStage.FAMILY_IDS.find("open")] = 1.0
	cfg.topology_weights = weights
	var result: GenResult = null
	for s in 20:
		var candidate := ArenaGenerator.standard().generate(GenDescriptor.create(99000 + s * 7, 4))
		if candidate.ok() and not (candidate.definition["hazards"] as Array).is_empty():
			result = candidate
			break
	cfg.topology_weights = saved_weights
	cfg.lava_chance = saved_chance
	if result == null:
		check(false, "lethal hazards: an open arena with lava in 20 seeds")
		return
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	var problems := PackedStringArray()
	for pool: Dictionary in arena.hazards:
		var c: Vector3 = pool["center"]
		var ground := c.y - 0.05
		var ring: Array = pool["points"]
		var inside := [Vector3(c.x, ground, c.z)]
		var outside := [Vector3(c.x, c.y + HazardKit.LETHAL_HEIGHT + 0.05, c.z)]
		for i in ring.size():
			var q: Vector2 = ring[i]
			var mid := Vector2(c.x, c.z).lerp(q, 0.8)
			inside.append(Vector3(mid.x, ground, mid.y))
			var out := Vector2(c.x, c.z) + (q - Vector2(c.x, c.z)).normalized() * (Vector2(c.x, c.z).distance_to(q) + 0.5)
			outside.append(Vector3(out.x, ground, out.y))
		for at: Vector3 in inside:
			if arena.lethal_hazard(at).get("id") != pool["id"]:
				problems.append("%s: not lethal at %s" % [pool["id"], str(at)])
		for at: Vector3 in outside:
			if not arena.lethal_hazard(at).is_empty():
				problems.append("%s: lethal at %s" % [pool["id"], str(at)])
	var hand_made := MatchWorld.new()
	var hand_made_none := hand_made.lethal_hazard(Vector3.ZERO).is_empty()
	hand_made.free()
	check(why == "" and problems.is_empty() and hand_made_none,
		"lethal hazards: %d lava pool(s) of seed %d lethal on the ground inside their footprint, not just above it nor 0.5 m beyond its edge; a hand-made map has none %s" % [
			arena.hazards.size(), result.descriptor.seed_value, "; ".join(problems)])
	arena.free()
	# Attribution through Combat.
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var saved_timings := MatchPhases.test_timings.duplicate()
	MatchPhases.test_timings = {respawn = 0.0, protection = 0.0}
	Groups.config.teams_enabled = true
	Groups.teams = {la = 0, lb = 0, lc = 1}
	Session.is_host = true
	Combat._reset()
	for user: String in ["la", "lb", "lc"]:
		Session.roster[user] = {name = user}
		Combat.begin_life(user)
	var deaths: Array = []
	var scores: Array = []
	var listen := func(victim: String, attacker: String, cause: StringName, event: int) -> void: deaths.append([victim, attacker, cause, event])
	var on_score := func(event: Dictionary) -> void: scores.append(event)
	Combat.eliminated.connect(listen)
	Combat.scored.connect(on_score)
	var now := Session.host_msec()
	var life_la := GameState.life_of("la")
	var attributed: bool = Combat.record_impact("lc", "la", now)
	# Twelve seconds in the air and on the ground, never three seconds of stable ground in a row.
	var cleared := false
	for step: Array in [[false, 1000.0], [true, 4000.0], [true, 6500.0], [false, 6600.0], [true, 9000.0], [true, 11900.0], [false, 12000.0]]:
		cleared = Combat.attribution.ground("la", bool(step[0]), now + float(step[1])) or cleared
	var held: bool = not cleared and Combat.attribution.attacker_of("la", life_la) == "lc"
	Combat._on_player_eliminated("la", &"lava")  # la walked into lava twelve seconds after lc's hit
	Combat._on_player_eliminated("lb", &"lava")  # lb walked in alone
	var kinds: Array = scores.map(func(e: Dictionary) -> int: return int(e.kind))
	var ring_outs: Array = scores.filter(func(e: Dictionary) -> bool: return int(e.kind) == BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION)
	check(attributed and held and deaths.size() == 2 and deaths[0][0] == "la" and deaths[0][1] == "lc" and deaths[0][2] == &"lava"
		and deaths[1][0] == "lb" and deaths[1][1] == "" and deaths[1][2] == &"lava" and int(deaths[0][3]) > 0 and int(deaths[1][3]) > int(deaths[0][3])
		and ring_outs.size() == 1 and str(ring_outs[0].actor) == "lc" and str(ring_outs[0].victim) == "la" and StringName(ring_outs[0].cause) == &"lava"
		and kinds.size() == 1 and GameState.life_of("la") == life_la + 1 and Combat.attribution.attacker_of("la", life_la + 1) == "",
		"lethal hazards: lava twelve seconds after an enemy hit (never 3 s of stable ground) credited to the hitter with one environmental elimination event; a lone lava death uncredited and scoreless; own events; a new life without attribution; got %s, score kinds %s" % [str(deaths), str(kinds)])
	Combat.eliminated.disconnect(listen)
	Combat.scored.disconnect(on_score)
	for user: String in ["la", "lb", "lc"]:
		Session.roster.erase(user)
	Combat._reset()
	GameState.ids.restore(saved_ids)
	Session.is_host = was_host
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	MatchPhases.test_timings = saved_timings


## PBZ-050 (CMB-19, SCORE-01): one score event per authoritative outcome with a unique id and the
## configured parts: hits with headshot, double/triple hit and double-headshot bonuses; one
## elimination event per death sharing the announced event id; multi-kill bonuses inside the window
## (none after the third, reset by the window and the actor's death); ring-outs credited, uncredited
## and non-enemy outcomes silent.
func test_score_events() -> void:
	# PBZ-053: these deaths respawn at once (developer timing), as before the countdown existed.
	var saved_respawn := MatchPhases.test_timings.duplicate()
	MatchPhases.test_timings = {respawn = 0.0, protection = 0.0}
	var b := Balance.active()
	var E := BalanceIds.ScoreEvent
	var parts_of := func(chain: Dictionary, head: bool) -> Dictionary: return CombatScoring.hit_parts(chain, head, b)
	check(parts_of.call({hits = 1, heads = 0}, false) == {E.HIT: 1} and parts_of.call({hits = 2, heads = 0}, false) == {E.HIT: 1, E.DOUBLE_HIT: 2}
		and parts_of.call({hits = 3, heads = 0}, false) == {E.HIT: 1, E.TRIPLE_HIT: 3}
		and parts_of.call({hits = 2, heads = 2}, true) == {E.HIT: 1, E.HEADSHOT_BONUS: 2, E.DOUBLE_HIT: 2, E.DOUBLE_HEADSHOT: 3}
		and parts_of.call({hits = 4, heads = 2}, true) == {E.HIT: 1, E.HEADSHOT_BONUS: 2, E.DOUBLE_HEADSHOT: 3},
		"score events: hit parts (1, +2 head, +2 double, +3 triple, +3 double headshot) from BalanceConfig")
	var runs := CombatScoring.new(5.0)
	var kills: Array = []
	for at in [0.0, 4000.0, 8500.0, 9000.0, 20000.0]:
		kills.append(CombatScoring.total(runs.kill_parts("a", E.DIRECT_ELIMINATION, at, b)))
	runs.end_actor("a")
	var after_death := CombatScoring.total(runs.kill_parts("a", E.ENVIRONMENTAL_ELIMINATION, 20500.0, b))
	check(kills == [15, 20, 25, 15, 15] and after_death == 20,
		"score events: second kill within 5 s +5, third +10, fourth nothing more, a gap ends the run, so does a death; got %s, %d" % [str(kills), after_death])
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	Session.is_host = true
	Combat._reset()
	for user: String in ["sa", "sb", "sc"]:
		Session.roster[user] = {name = user}
		Combat.begin_life(user)
	var events: Array = []
	var deaths: Array = []
	var points_before := int(Combat.stats.points)
	var every: Array = []
	var on_score := func(event: Dictionary) -> void:
		events.append(event)
		every.append(event)
	var on_death := func(victim: String, attacker: String, _cause: StringName, event: int) -> void: deaths.append([victim, attacker, event])
	Combat.scored.connect(on_score)
	Combat.eliminated.connect(on_death)
	var O := Combat.Outcome
	var life_b := GameState.life_of("sb")
	for i in 5:
		Combat.apply("sa", O.ENEMY_HIT, "sb", false, 10 + i)
	Combat._on_player_eliminated("sb", &"hits")
	var body_points: Array = events.map(func(e: Dictionary) -> int: return int(e.points))
	var kill_event: Dictionary = events[-1]
	check(body_points == [1, 3, 4, 1, 1, 15] and int(kill_event.kind) == E.DIRECT_ELIMINATION and str(kill_event.actor) == "sa"
		and str(kill_event.victim) == "sb" and int(kill_event.life) == life_b and int(kill_event.shot) == 14 and deaths.size() == 1
		and int(kill_event.id) == int(deaths[0][2]) and int(events[0].shot) == 10 and int(events[0].round) == GameState.round_id(),
		"score events: five body hits 1, 3, 4, 1, 1 and the elimination 15, sharing the death's event id, with life, shot and round; got %s" % str(body_points))
	events.clear()
	for i in 3:
		Combat.apply("sa", O.ENEMY_HIT, "sc", true, 20 + i)
	Combat._on_player_eliminated("sc", &"headshots")
	check(events.map(func(e: Dictionary) -> int: return int(e.points)) == [3, 8, 6, 20],
		"score events: three headshots 3, 8 (double hit and double headshot), 6, and a second kill within 5 s: 15 + 5")
	events.clear()
	for outcome in [O.MISS, O.FRIENDLY, O.SELF, O.GONE, O.STALE]:
		Combat.apply("sa", outcome, "sb", true, 30)
	Combat.record_impact("sb", "sc", Session.host_msec())  # sb pushes sc, then sc falls
	Combat._on_player_eliminated("sc", &"void")
	Combat._on_player_eliminated("sb", &"void")  # sb falls alone: uncredited
	check(events.size() == 1 and int(events[0].kind) == E.ENVIRONMENTAL_ELIMINATION and str(events[0].actor) == "sb" and int(events[0].points) == 20
		and int(events[0].shot) == 0 and str(events[0].cause) == "void",
		"score events: misses, friendly, self, departed and stale shots score nothing; a ring-out 20 to the last opponent; an uncredited fall nothing")
	var ids: Dictionary = {}
	for e: Dictionary in every:
		ids[int(e.id)] = true
	check(every.size() == 11 and ids.size() == every.size() and int(Combat.stats.points) - points_before == 25 + 37 + 20,
		"score events: unique ids; the points tally 82 (25 + 37 + 20); got %d" % (int(Combat.stats.points) - points_before))
	Combat.scored.disconnect(on_score)
	Combat.eliminated.disconnect(on_death)
	for user: String in ["sa", "sb", "sc"]:
		Session.roster.erase(user)
	Combat._reset()
	GameState.ids.restore(saved_ids)
	Session.is_host = was_host
	MatchPhases.test_timings = saved_respawn


## PBZ-051 (GAME.md §3, BALANCE.md §2, SES-01, SES-02): the phase machine's transitions and timers
## from BalanceConfig, a full ten-map cycle timeline, the wire form, developer test timings, the
## host's hold check, the live-play gates (shots, Combat after the round's end) and a new host
## continuing a phase from its own estimate of the time left.
func test_match_phases() -> void:
	var b := Balance.active()
	var P := PhaseMachine.Phase
	check(PhaseMachine.following(P.LOADING, false, 0, 10) == P.OVERVIEW and PhaseMachine.following(P.OVERVIEW, false, 0, 10) == P.COUNTDOWN
		and PhaseMachine.following(P.COUNTDOWN, false, 0, 10) == P.COMBAT and PhaseMachine.following(P.COUNTDOWN, true, 0, 10) == P.ENDLESS
		and PhaseMachine.following(P.COMBAT, false, 0, 10) == P.RESULTS and PhaseMachine.following(P.RESULTS, false, 8, 10) == P.SHOP
		and PhaseMachine.following(P.RESULTS, false, 9, 10) == P.CYCLE_RESULTS and PhaseMachine.following(P.SHOP, false, 3, 10) == P.LOADING
		and PhaseMachine.following(P.CYCLE_RESULTS, false, 9, 10) == P.NONE and PhaseMachine.following(P.ENDLESS, true, 0, 10) == P.NONE
		and PhaseMachine.following(P.NONE, false, 0, 10) == P.NONE,
		"phases: loading, overview, countdown, combat (endless arena: endless), results, shop until the last map, then cycle results; decisions wait")
	var durations: Array = [P.LOADING, P.OVERVIEW, P.COUNTDOWN, P.COMBAT, P.RESULTS, P.SHOP, P.CYCLE_RESULTS, P.ENDLESS].map(
		func(p: int) -> int: return PhaseMachine.duration_of(p as PhaseMachine.Phase, b))
	check(durations == [-1, 20000, 3000, 180000, 8000, 90000, -1, -1] and b.maps_per_cycle == 10,
		"phases: lengths from BalanceConfig (overview 20 s, countdown 3 s, round 180 s, results 8 s, shop 90 s; no timer for loading, cycle results, endless); got %s" % str(durations))
	check(PhaseMachine.duration_of(P.OVERVIEW, b, {overview = 0.0}) == 0 and PhaseMachine.duration_of(P.COMBAT, b, {round = 2.5}) == 2500
		and PhaseMachine.duration_of(P.SHOP, b, {round = 2.5}) == 90000, "phases: test timings override by name")
	# A full ten-map cycle from the configuration: no initial shop, nine shops, cycle results after map 10.
	var m := PhaseMachine.new()
	var now := 1000.0
	var round_in_cycle := 0
	var shops := 0
	var timeline := PackedStringArray()
	m.enter(P.LOADING, 1, PhaseMachine.duration_of(P.LOADING, b), now)
	for _guard in 200:
		if m.phase == P.CYCLE_RESULTS:
			break
		var next := PhaseMachine.following(m.phase, false, round_in_cycle, b.maps_per_cycle)
		var start := m.ends_at if m.has_deadline() else now
		if next == P.LOADING:
			round_in_cycle += 1
		if next == P.SHOP:
			shops += 1
		m.enter(next, round_in_cycle + 1, PhaseMachine.duration_of(next, b), start)
		now = start
		if timeline.size() < 7:
			timeline.append(PhaseMachine.name_of(m.phase))
	check(m.phase == P.CYCLE_RESULTS and round_in_cycle == 9 and shops == 9 and now - 1000.0 == 2920000.0
		and ",".join(timeline) == "overview,countdown,combat,results,shop,loading,overview",
		"phases: ten maps with nine shops take 48 min 40 s with results (47 min 20 s without, BALANCE.md §2); got %d maps, %d shops, %.0f s, %s" % [
			round_in_cycle + 1, shops, (now - 1000.0) / 1000.0, ",".join(timeline)])
	# Timer: due at the deadline, paused (recovery) and resumed with the time it had left.
	var t := PhaseMachine.new()
	t.enter(P.COMBAT, 3, 180000, 5000.0)
	check(not t.due(184999.0) and t.due(185000.0) and t.left_ms(95000.0) == 90000.0 and is_nan(t.left_ms(NAN)) and t.left_ms(1000.0) == 180000.0
		and t.is_live() and t.serial == 1, "phases: a timer is due at its deadline; time left never exceeds the phase")
	var paused := t.pause(95000.0)
	check(paused and not t.pause(96000.0) and t.left_ms(500000.0) == 90000.0 and not t.due(1.0e9), "phases: a paused timer holds its time left")
	check(t.resume(200000.0) and not t.resume(200001.0) and t.left_ms(200000.0) == 90000.0 and t.due(290000.0) and not t.due(289999.0)
		and t.started_at == 110000.0, "phases: a resumed timer continues with the time it had left")
	var z := PhaseMachine.new()
	z.enter(P.OVERVIEW, 1, 0, 10.0)
	var w := PhaseMachine.new()
	w.enter(P.CYCLE_RESULTS, 10, PhaseMachine.NO_DEADLINE, 0.0)
	check(z.due(10.0) and not w.due(1.0e12) and w.left_ms(5.0) == INF and not w.pause(5.0) and not w.is_live(),
		"phases: a zero-length phase is due at once; a phase without a timer never is")
	# Wire form.
	var wire := t.capture(200000.0)
	var copy := PhaseMachine.new()
	check(PhaseMachine.validate(wire) == "" and copy.restore(wire) and copy.phase == P.COMBAT and copy.serial == 1 and copy.round_id == 3
		and copy.duration_ms == 180000 and copy.ends_at == 290000.0 and not copy.is_paused() and var_to_bytes(wire).size() < 256,
		"phases: wire round trip (%d bytes)" % var_to_bytes(wire).size())
	t.pause(250000.0)
	var paused_copy := PhaseMachine.new()
	check(paused_copy.restore(t.capture(999999.0)) and paused_copy.is_paused() and paused_copy.paused_left == 40000.0,
		"phases: a paused timer replicates its time left")
	var hostile: Array = [null, [], {}, wire.merged({p = 99}, true), wire.merged({n = -1}, true), wire.merged({m = 0}, true), wire.merged({d = -5}, true),
		wire.merged({l = 180001}, true), wire.merged({z = 1}, true), wire.merged({d = -1, l = 5}, true), wire.merged({s = -3}, true), wire.merged({e = 1.5}, true),
		wire.merged({x = "no"}, true), wire.merged({r = 1 << 41}, true)]
	var refused := hostile.filter(func(h: Variant) -> bool: return PhaseMachine.validate(h) != "")
	check(refused.size() == hostile.size() and not copy.restore(hostile[3]) and copy.phase == P.COMBAT,
		"phases: %d of %d malformed forms refused, state unchanged" % [refused.size(), hostile.size()])
	# PBZ-097: elapsed time; the stopwatch of a phase without a deadline (the endless arena) holds
	# while frozen, replicates and continues, also on a host clock younger than the phase.
	var e := PhaseMachine.new()
	e.enter(P.ENDLESS, 4, PhaseMachine.NO_DEADLINE, 10000.0)
	var ran := e.elapsed_ms(70000.0) == 60000.0 and is_nan(e.elapsed_ms(NAN)) and t.elapsed_ms(1.0e9) == 140000.0 and not t.hold(1.0e9)
	var held_ok := e.hold(70000.0) and not e.hold(80000.0) and e.elapsed_ms(500000.0) == 60000.0 and not e.due(1.0e12)
	var stopwatch := e.capture(500000.0)
	var watch_copy := PhaseMachine.new()
	var watch_wire := (PhaseMachine.validate(stopwatch) == "" and watch_copy.restore(stopwatch) and watch_copy.elapsed_ms(1.0) == 60000.0
		and int(wire.get("a", -1)) == -1)
	var released := (e.release(500000.0) and not e.release(500001.0) and e.elapsed_ms(530000.0) == 90000.0 and int(e.capture(530000.0).a) == -1
		and int(e.capture(530000.0).b) == 60000 and e.began_at() == 440000.0 and int(wire.b) == 0)
	var running_copy := PhaseMachine.new()
	var running_ok := running_copy.restore(e.capture(530000.0)) and running_copy.elapsed_ms(530000.0) == 90000.0
	var younger := PhaseMachine.new()
	younger.enter(P.ENDLESS, 4, PhaseMachine.NO_DEADLINE, 0.0)
	younger.hold(NAN, 90000.0)
	younger.release(1000.0)
	var younger_wire := younger.capture(2000.0)
	var watch_hostile: Array = [stopwatch.merged({a = -2}, true), stopwatch.merged({a = "x"}, true), stopwatch.merged({a = 1.5}, true),
		stopwatch.merged({a = PhaseMachine.MAX_STAMP_MS + 1}, true), wire.merged({a = 5}, true), stopwatch.merged({b = -1}, true),
		stopwatch.merged({b = "x"}, true), wire.merged({b = 5}, true)]
	check(ran and held_ok and watch_wire and released and running_ok and younger.elapsed_ms(1000.0) == 90000.0 and younger.began_at() == -89000.0
		and int(younger_wire.s) == 1000 and int(younger_wire.b) == 90000 and PhaseMachine.validate(younger_wire) == ""
		and watch_hostile.all(func(h: Dictionary) -> bool: return PhaseMachine.validate(h) != ""),
		"phases: elapsed time; a stopwatch holds while frozen, replicates, continues (also on a younger host clock); %d malformed stopwatch forms refused" % watch_hostile.size())
	# Developer test timings from user arguments.
	check(MatchPhases.timings_from_args(PackedStringArray(["--phase-seconds=0,,3600,x,2", "--cycle-maps=2"])) == {overview = 0.0, round = 3600.0, shop = 2.0, maps = 2}
		and MatchPhases.timings_from_args(PackedStringArray(["--cycle-maps=500", "--phase-seconds=-1"])) == {maps = 100}
		and MatchPhases.timings_from_args(PackedStringArray(["--other"])).is_empty(), "phases: test timings from --phase-seconds and --cycle-maps")
	# The host's hold check: one grace second follows the player, then 0.25 m.
	var rec := {}
	check(WorldSync.hold_problem(rec, Vector3.ZERO, true, 1000) == "" and WorldSync.hold_problem(rec, Vector3(2, 0, 0), true, 1500) == ""
		and WorldSync.hold_problem(rec, Vector3(2.2, 0, 0), true, 2100) == "" and WorldSync.hold_problem(rec, Vector3(3, 0, 0), true, 2200) != ""
		and WorldSync.hold_problem(rec, Vector3(9, 0, 0), false, 2300) == "" and not rec.has("hold_at")
		and WorldSync.hold_problem(rec, Vector3(9, 0, 0), true, 2400) == "",
		"phases: held states may move during the grace second, then within 0.25 m; live play clears the hold")
	# Gates and a host change, through the autoload (host in a session).
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	var clock := Session.host_msec()
	MatchPhases.machine.enter(P.OVERVIEW, GameState.round_id(), 20000, clock)
	var held := not MatchPhases.controls_live() and not MatchPhases.fire_allowed(clock)
	MatchPhases.machine.enter(P.COMBAT, GameState.round_id(), 180000, clock)
	check(held and MatchPhases.controls_live() and MatchPhases.fire_allowed(clock) and not MatchPhases.fire_allowed(clock - 1.0),
		"phases: players move and fire only in live play, shots stamped before it began are refused")
	# PBZ-097: the arena clock counts up to 0 through overview and countdown, runs with the round
	# and the endless stopwatch, holds while frozen and keeps its value between rounds.
	var now_ms := Session.host_msec()
	MatchPhases.machine.enter(P.OVERVIEW, GameState.round_id(), 20000, now_ms)
	var at_overview := MatchPhases.arena_ms()
	MatchPhases.machine.enter(P.COUNTDOWN, GameState.round_id(), 3000, now_ms)
	var at_countdown := MatchPhases.arena_ms()
	MatchPhases.machine.enter(P.COMBAT, GameState.round_id(), 180000, now_ms - 5000.0)
	var at_combat := MatchPhases.arena_ms()
	MatchPhases.machine.pause(now_ms + 1000.0)
	var at_paused := MatchPhases.arena_ms()
	MatchPhases.machine.enter(P.RESULTS, GameState.round_id(), 8000, now_ms)
	var at_results := MatchPhases.arena_ms()
	MatchPhases.machine.enter(P.ENDLESS, GameState.round_id(), PhaseMachine.NO_DEADLINE, now_ms - 7000.0)
	MatchPhases.machine.hold(now_ms)
	var at_endless := MatchPhases.arena_ms()
	check(absf(at_overview + 23000.0) < 100.0 and absf(at_countdown + 3000.0) < 100.0 and absf(at_combat - 5000.0) < 100.0
		and absf(at_paused - 6000.0) < 100.0 and at_results == at_paused and absf(at_endless - 7000.0) < 100.0,
		"phases: arena clock %.0f (overview), %.0f (countdown), %.0f (combat), %.0f (frozen), %.0f (results), %.0f (endless, held) ms" % [
			at_overview, at_countdown, at_combat, at_paused, at_results, at_endless])
	Combat._reset()
	for user: String in ["pa", "pb"]:
		Session.roster[user] = {name = user}
		Combat.begin_life(user)
	var O := Combat.Outcome
	Combat.apply("pa", O.ENEMY_HIT, "pb", false, 1)
	Combat.scoring.kill_parts("pa", BalanceIds.ScoreEvent.DIRECT_ELIMINATION, clock, b)
	var live_chain := Combat.chains.size() == 1 and Combat.scoring.run_of("pa") == 1
	MatchPhases.machine.enter(P.RESULTS, GameState.round_id(), 8000, clock)
	var hits := int(Combat.stats.enemy_hits)
	var late := int(Combat.stats.after_round)
	Combat._on_shot_resolved("pa", 2, {kind = ProjectileFlight.Kind.BODY, target = "pb", fired = clock, velocity = Vector3.FORWARD})
	Combat._on_round_ended(GameState.round_id())
	check(live_chain and int(Combat.stats.enemy_hits) == hits and int(Combat.stats.after_round) == late + 1 and Combat.chains.size() == 0
		and Combat.scoring.run_of("pa") == 0, "phases: a ball resolving after the round's end counts nothing; the end clears chains and multi-kill runs")
	# A client follows the host, then takes over: the phase continues with its own estimate of the time left.
	Session.is_host = false
	MatchPhases._reset_state()
	var host_phase := {p = P.COMBAT, n = 41, r = 5, m = 10, x = false, d = 180000, s = 1000, e = 181000, l = 120000, z = false}
	MatchPhases._follow(host_phase)
	MatchPhases._local_end = Time.get_ticks_msec() + 60000.0
	Session.is_host = true
	MatchPhases._take_over(host_phase)
	var est := MatchPhases.machine.paused_left
	var kept := MatchPhases.machine.phase == P.COMBAT and MatchPhases.machine.serial == 41 and absf(est - 60000.0) < 100.0
	Session.is_host = false
	MatchPhases._follow(host_phase.merged({n = 42}, true))
	MatchPhases.machine.paused_left = 45000.0  # this client's own freeze held it here
	Session.is_host = true
	MatchPhases._take_over(host_phase.merged({n = 42}, true))
	var frozen_left := MatchPhases.machine.paused_left
	MatchPhases._take_over(host_phase.merged({n = 43, l = 30000}, true))  # the captured phase is newer than this replica
	var captured_left := MatchPhases.machine.paused_left
	Session.is_host = false
	MatchPhases._follow(host_phase.merged({n = 44, p = P.RESULTS, d = 8000, l = 8000}, true))
	MatchPhases._local_end = Time.get_ticks_msec() + 5000.0
	Session.is_host = true
	MatchPhases._take_over(host_phase.merged({n = 43}, true))  # an older capture than the replica: the replica stays
	var newer_kept := MatchPhases.machine.phase == P.RESULTS and MatchPhases.machine.serial == 44 and absf(MatchPhases.machine.paused_left - 5000.0) < 100.0
	MatchPhases._process(0.0)  # not frozen: the timer resumes
	check(kept and frozen_left == 45000.0 and captured_left == 30000.0 and newer_kept and not MatchPhases.machine.is_paused()
		and absf(MatchPhases.left_ms() - 5000.0) < 100.0,
		"phases: a new host continues with the time left by its own estimate (%.0f ms), its freeze (%.0f), else the capture (%.0f); never an older capture" % [
			est, frozen_left, captured_left])
	# PBZ-097: a new host continues a held endless stopwatch from its own hold, else the capture's,
	# and releases it when the freeze is over.
	var source := PhaseMachine.new()
	source.enter(P.ENDLESS, 7, PhaseMachine.NO_DEADLINE, 1000.0)
	source.hold(61000.0)
	var held_wire := source.capture(70000.0)
	Session.is_host = false
	MatchPhases._reset_state()
	MatchPhases._follow(held_wire)
	MatchPhases.machine.held_ms = 45000.0  # this client's own freeze held it here
	Session.is_host = true
	MatchPhases._take_over(held_wire)
	var own_watch := MatchPhases.machine.elapsed_ms(Session.host_msec())
	MatchPhases._process(0.0)  # not frozen: the stopwatch runs again
	var running := MatchPhases.machine.held_ms < 0.0 and absf(MatchPhases.machine.elapsed_ms(Session.host_msec()) - 45000.0) < 100.0
	Session.is_host = false
	MatchPhases._reset_state()
	Session.is_host = true
	MatchPhases._take_over(held_wire)
	var captured_watch := MatchPhases.machine.elapsed_ms(Session.host_msec())
	check(absf(own_watch - 45000.0) < 100.0 and running and absf(captured_watch - 60000.0) < 100.0,
		"phases: a new host continues the endless stopwatch from its own hold (%.0f ms), else the capture (%.0f ms), and runs it again" % [
			own_watch, captured_watch])
	# Before its first heartbeat a client counts from the time left the host sent with the phase.
	Session.is_host = false
	Session.host_clock.reset()
	MatchPhases._reset_state()
	MatchPhases._follow(host_phase.merged({n = 50, p = P.OVERVIEW, d = 20000, l = 15000}, true))
	check(absf(MatchPhases.left_ms() - 15000.0) < 100.0 and MatchPhases.hud_text().contains("0:15"),
		"phases: before the first heartbeat a client counts from the time left the host sent (%.0f ms, '%s')" % [MatchPhases.left_ms(),
		MatchPhases.hud_text()])
	MatchPhases._reset_state()
	for user: String in ["pa", "pb"]:
		Session.roster.erase(user)
	Combat._reset()
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


## PBZ-179: the per-round arena: wire form and refusals, the load barrier (everyone, or the timeout
## with the late players recorded), late loads, in-play gates, older and newer replicas.
func test_match_arena() -> void:
	var A := MatchArena
	var good := {a = 3, r = 7, s = "res://maps/graybox_arena.tscn", i = false, l = ["ua", "ub"], d = true, t = ["uc"], g = PackedByteArray(), m = 77,
		p = {"uc": ArenaLoader.Stage.TRANSFERRING}}
	var request_bytes := GenDescriptor.create(GenDescriptor.SEED_MAX, 8).to_bytes()
	var broken_bytes := request_bytes.duplicate()
	broken_bytes[0] = 99
	check(MatchArena.validate(good) == "" and MatchArena.validate(good.merged({s = ""}, true)) == ""
		and MatchArena.validate(good.merged({s = GeneratedArena.SCENE, g = request_bytes}, true)) == "",
		"arena: a well-formed state is accepted (a scene, or the generated arena with its descriptor)")
	var many: Array = []
	var many_progress := {}
	for i in 65:
		many.append("u%d" % i)
		many_progress["u%d" % i] = ArenaLoader.Stage.GENERATING
	var hostile: Array = [null, [], "x", good.merged({a = -1}, true), good.merged({a = 1.5}, true), good.merged({r = 1 << 41}, true),
		good.merged({s = 5}, true), good.merged({s = "user://x.tscn"}, true), good.merged({s = "res://x.gd"}, true),
		good.merged({s = "res://" + "a".repeat(300) + ".tscn"}, true), good.merged({i = 1}, true), good.merged({d = "yes"}, true),
		good.merged({l = "ua"}, true), good.merged({t = [5]}, true), good.merged({l = [""]}, true), good.merged({l = many}, true),
		good.merged({g = "PBZ-1"}, true), good.merged({g = broken_bytes}, true), good.merged({g = PackedByteArray(range(200))}, true),
		good.merged({m = -1}, true), good.merged({m = 1.5}, true), {a = 3, r = 7, s = "", i = false, l = [], d = true, t = []},
		good.merged({p = "x"}, true), good.merged({p = {"uc": 9}}, true), good.merged({p = {"uc": ArenaLoader.Stage.DONE}}, true),
		good.merged({p = {"": 2}}, true), good.merged({p = {"uc": "2"}}, true), good.merged({p = many_progress}, true),
		{a = 3, r = 7, s = "", i = false, l = [], d = true, t = [], g = PackedByteArray(), m = 0}]
	var refused := hostile.filter(func(h: Variant) -> bool: return MatchArena.validate(h) != "")
	var eight: Array = []
	for i in 8:
		eight.append("0002%028d" % i)
	var eight_progress := {}
	for user: String in eight:
		eight_progress[user] = ArenaLoader.Stage.TRANSFERRING
	# Loaded players are neither late nor loading (MatchArena._host_mark), so the largest records are
	# everyone loaded, or everyone late and still loading.
	var resolved_bytes := GenDescriptor.create(GenDescriptor.SEED_MAX, 8).resolved(7, true, PackedByteArray(range(16))).to_bytes()
	var all_loaded := good.merged({l = eight, t = [], p = {}, s = GeneratedArena.SCENE, g = resolved_bytes}, true)
	var all_loading := good.merged({l = [], t = eight, p = eight_progress, s = GeneratedArena.SCENE, g = resolved_bytes}, true)
	var largest := maxi(var_to_bytes(all_loaded).size(), var_to_bytes(all_loading).size())
	check(refused.size() == hostile.size() and MatchArena.validate(all_loaded) == "" and MatchArena.validate(all_loading) == ""
		and largest < EOS_PACKET_LIMIT - RPC_HEADROOM,
		"arena: %d of %d malformed forms refused; eight players fit one message (at most %d bytes)" % [refused.size(), hostile.size(), largest])
	check(MatchPhases.timings_from_args(PackedStringArray(["--arena-timeout=2.5"])) == {arena = 2.5}
		and MatchPhases.timings_from_args(PackedStringArray(["--arena-timeout=-1", "--arena-timeout=x"])).is_empty(),
		"arena: the developer load timeout from --arena-timeout")
	# Host: the barrier of a round change.
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_timings := MatchPhases.test_timings.duplicate()
	var saved_user := Online.provider.local_user_id if Online.provider else ""
	if Online.provider:
		Online.provider.local_user_id = "ua"
	var me := Session.local_user_id()
	Session.roster.clear()
	for entry: Array in [[me, 0], ["ub", 1], ["uc", 2], ["ud", 3]]:
		Session.roster[str(entry[0])] = {user_id = str(entry[0]), name = "n-" + str(entry[0]), order = int(entry[1])}
	Session.roster["ud"]["away"] = true
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	A._reset_state()
	var replaced: Array = []
	var requested: Array = []
	var on_replaced := func(s: int) -> void: replaced.append(s)
	var on_requested := func(arena: Dictionary) -> void: requested.append(int(arena.serial))
	A.arena_replaced.connect(on_replaced)
	A.arena_requested.connect(on_requested)
	var dev := MatchSetup.developer_mode()
	MatchPhases.test_timings = {arena = 30.0}
	var saved_seed := MatchArena.test_seed
	var saved_match := Session.match_id
	MatchArena.test_seed = 777
	Session.match_id = 4242
	A._host_new_arena(false)
	# PBZ-088: the generated arena's descriptor: the developer seed for the connected players (the
	# away one not counted), the current match; a match load ignores another match's arena.
	var chosen := GenDescriptor.from_bytes(A.descriptor)
	var current := A.current_arena()
	var described := A.describe()
	Session.match_id = 4243
	var other_match := A.match_arena().is_empty()
	Session.match_id = 4242
	check(A.scene == GeneratedArena.SCENE and chosen != null and chosen.seed_value == 777 and chosen.players == 3 and not chosen.is_resolved()
		and A.match_id == 4242 and current.descriptor == A.descriptor and int(current.serial) == 1 and int(current.match) == 4242
		and A.match_arena() == current and other_match and described.contains("seed %s" % GenDescriptor.seed_text(777))
		and MatchArena.validate(A._capture_state()) == "",
		"arena: a generated arena's descriptor is the developer seed for the connected players, in the current match (%s)" % described)
	var waits_for_host := not A.barrier_passed()
	A.report_loaded(1)
	var waiting := A.waiting_for()
	var waits_for_others := not A.barrier_passed()
	A._rpc_loaded(1)  # no sender identity in a unit test: refused
	A._host_mark("ub")
	var still := not A.barrier_passed() and str(A.waiting_for()) == str(["uc"]) and A.waiting_text() == "n-uc"
	A._began_at -= A.timeout_ms()
	var timed_out := A.barrier_passed() and A.late.size() == 1 and A.late[0] == "uc" and int(A.stats.timeouts) == 1
	check(A.serial == 1 and replaced == [1] and requested == [1] and waits_for_host and waiting.size() == 2 and waits_for_others and still
		and timed_out and (not dev or A.timeout_ms() == 30000) and not A.in_play("uc") and A.in_play(me) and A.in_play("ub")
		and A.world_current() and WorldSync.map_identity().ends_with("#a1"),
		"arena: the round waits for the host, then every connected player (not the away one) until the timeout (%d ms), then starts with the late player out of play" % A.timeout_ms())
	A._host_mark("uc")
	check(A.late.is_empty() and int(A.stats.late_loads) == 1 and A.in_play("uc") and A.barrier_passed(),
		"arena: a late player joins the round when its arena is ready")
	A._host_new_arena(false)
	var next_seed := GenDescriptor.from_bytes(A.descriptor).seed_value == 778
	A.report_loaded(1)  # a stale report of the previous arena
	var stale := int(A.stats.stale_reports) == 1 and A.local_serial == 1 and not A.world_current() and requested == [1, 2]
	A.report_loaded(2)
	A._host_mark("ub")
	A._host_mark("uc")
	check(stale and A.barrier_passed() and A.late.is_empty() and A.world_current() and replaced == [1, 2] and next_seed,
		"arena: a stale report is ignored; everyone loaded releases the round at once; the next arena takes the next developer seed")
	# The match load: its own barrier (Session LOADING) and no reload.
	Session.state = Session.State.LOADING
	A._host_new_arena(true)
	var initial_waits := not A.barrier_passed() and A.in_play("uc") and A.world_current()
	Session.state = Session.State.ACTIVE
	A._on_match_state(Session.State.ACTIVE)
	check(initial_waits and A.barrier_passed() and A.loaded.size() == 3 and not A.loaded.has("ud") and replaced == [1, 2] and requested == [1, 2]
		and A.local_serial == 3, "arena: the match load passes with the session barrier and replaces no world")
	# A client: an older replica is ignored, a newer one replaces the world (a reload while active).
	Session.is_host = false
	var capture: Dictionary = A._capture_state()
	A._restore_state(capture.merged({a = 2}, true), false)
	var older_ignored := A.serial == 3
	A._restore_state(capture.merged({a = 4, r = 9, i = false, l = [], d = false}, true), false)
	check(older_ignored and A.serial == 4 and A.round_id == 9 and replaced == [1, 2, 4] and requested == [1, 2, 4] and not A.world_current()
		and not A.in_play(me), "arena: a client ignores an older arena and reloads for a newer one")
	# A new host continues the arena: its own window, and its world reloads if older.
	Session.is_host = true
	A._restore_state(capture.merged({a = 4, r = 9, i = false, l = ["ub"], d = false}, true), true)
	var host_kept := A._placed.has("ub") and not A.loaded.has(me) and A._pending == 4 and requested == [1, 2, 4]
	A.report_loaded(4)
	check(host_kept and A.loaded.has(me) and A.world_current() and A.barrier_passed() == false and str(A.waiting_for()) == str(["uc"]),
		"arena: a new host keeps the placed players and waits for its own world and the rest")
	Session.state = Session.State.LOBBY
	A._on_match_state(Session.State.LOBBY)
	check(A.local_serial == 0 and WorldSync.arena_tag == "", "arena: the lobby clears the arena tag")
	A.arena_replaced.disconnect(on_replaced)
	A.arena_requested.disconnect(on_requested)
	A._reset_state()
	Combat._reset()
	MatchPhases.test_timings = saved_timings
	MatchArena.test_seed = saved_seed
	Session.match_id = saved_match
	if Online.provider:
		Online.provider.local_user_id = saved_user
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


## PBZ-053: respawn countdowns: wire form and refusals, the countdown and the life beginning at
## the respawn, zero countdown at once, departures and new arenas, clients following and a new host
## keeping its own estimate, the HUD line, the developer timing.
## PBZ-119 (NET-12): the development packet meter counts every packet handed to the transport,
## the largest per transfer mode and those above the EOS budget and maximum; unwrap() gives the
## wrapped ENet peer (Session and Builds read its links).
func test_metered_peer() -> void:
	var enet := ENetMultiplayerPeer.new()
	var meter := MeteredPeer.new(enet)
	meter.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	meter.put_packet(PackedByteArray([1, 2, 3]))
	meter.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	var sizes := [MeteredPeer.BUDGET, MeteredPeer.BUDGET + 1, MeteredPeer.EOS_PACKET_LIMIT + 1]
	for size: int in sizes:
		var packet := PackedByteArray()
		packet.resize(size)
		meter.put_packet(packet)
	var st := meter.stats()
	check(int(st.sent) == 4 and int(st.bytes) == 3 + MeteredPeer.BUDGET * 2 + 1 + MeteredPeer.EOS_PACKET_LIMIT + 1 and int(st.over_budget) == 2 and int(st.over_limit) == 1
		and int(st.largest[MultiplayerPeer.TRANSFER_MODE_UNRELIABLE]) == 3 and int(st.largest[MultiplayerPeer.TRANSFER_MODE_RELIABLE]) == MeteredPeer.EOS_PACKET_LIMIT + 1
		and MeteredPeer.unwrap(meter) == enet and MeteredPeer.unwrap(enet) == enet and meter.transfer_mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE
		and enet.transfer_mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE and MeteredPeer.BUDGET < MeteredPeer.EOS_PACKET_LIMIT,
		"metered peer: %s; %s" % [str(st), meter.describe()])
	MeteredPeer.all.erase(meter)


## PBZ-118 (NET-11): the inherited lobby requests' budget: a burst, then refusals; per player and
## operation; cleared with the session.
func test_request_budget() -> void:
	var budget := RequestBudget.new()
	var burst: Array = []
	for i in 5:
		burst.append(budget.allow("a", "ready", 0.001, 3.0))
	var other_op := budget.allow("a", "groups", 0.001, 3.0)
	var other_user := budget.allow("b", "ready", 0.001, 3.0)
	budget.clear()
	var after_clear := budget.allow("a", "ready", 0.001, 3.0)
	check(burst == [true, true, true, false, false] and other_op and other_user and after_clear,
		"request budget: burst %s, another operation %s, another player %s, after clear %s" % [str(burst), other_op, other_user, after_clear])
	check(Session.requests is RequestBudget, "the session owns the lobby request budget")


## PBZ-117 (NET-05): a client adopts the first replication of a new host connection whatever its
## serial (the new host continues from its own replica, which can be behind a former host that woke
## after a takeover or a client one publication ahead), then orders later ones by serial again.
func test_new_authority_adoption() -> void:
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_phases: Dictionary = MatchPhases.machine.capture(Session.host_msec()) if Session.is_host else {}
	Session.state = Session.State.ACTIVE
	ScoreLedger._reset_state()  # rows earlier tests left would fail validation
	Economy._reset_state()
	Respawns._reset_state()
	# Captures made by a host whose serials are behind this peer's.
	Session.is_host = true
	ScoreLedger.serial = 3
	Economy.serial = 3
	MatchPhases.machine.serial = 5
	var ledger_new: Dictionary = ScoreLedger._capture_state()
	var economy_new: Dictionary = Economy._capture_state()
	var phases_new: Dictionary = MatchPhases._capture_state()
	Session.is_host = false
	var older := func(d: Dictionary, key: String) -> Dictionary:
		var copy := d.duplicate(true)
		if key == "h":
			var h: PackedInt64Array = copy.h
			h[0] = h[0] - 1
			copy.h = h
		else:
			copy[key] = int(copy[key]) - 1
		return copy
	# This peer saw more of the previous host: its serials are ahead.
	ScoreLedger.serial = 9
	Economy.serial = 9
	Respawns.serial = 9
	var phase_serial := int(phases_new.n)
	MatchPhases.machine.serial = phase_serial + 4
	var systems: Array = [ScoreLedger, Economy, Respawns, MatchPhases]
	# The same connection: an older serial is a late message and is ignored.
	for system: GameSystem in systems:
		system._followed_link = system.multiplayer.multiplayer_peer.get_instance_id() if system.multiplayer.multiplayer_peer != null else 0
	ScoreLedger._replicate_state(ledger_new)
	Economy._replicate_state(economy_new)
	Respawns._replicate_state({n = 4, u = {}, p = {}})
	MatchPhases._replicate_state(phases_new)
	var ignored := ScoreLedger.serial == 9 and Economy.serial == 9 and Respawns.serial == 9 and MatchPhases.machine.serial == phase_serial + 4
	# A new host connection: its first replication is adopted, whatever its serial.
	for system: GameSystem in systems:
		system._followed_link = -1
	ScoreLedger._replicate_state(ledger_new)
	Economy._replicate_state(economy_new)
	Respawns._replicate_state({n = 4, u = {}, p = {}})
	MatchPhases._replicate_state(phases_new)
	var adopted := ScoreLedger.serial == 3 and Economy.serial == 3 and Respawns.serial == 4 and MatchPhases.machine.serial == phase_serial \
		and not ScoreLedger.adopting and not MatchPhases.adopting
	# Then ordered again on that connection.
	ScoreLedger._replicate_state(older.call(ledger_new, "h"))
	Economy._replicate_state(older.call(economy_new, "h"))
	Respawns._replicate_state({n = 3, u = {}, p = {}})
	MatchPhases._replicate_state(older.call(phases_new, "n"))
	var ordered := ScoreLedger.serial == 3 and Economy.serial == 3 and Respawns.serial == 4 and MatchPhases.machine.serial == phase_serial
	check(ignored and adopted and ordered, "new authority: a lower serial on the same connection ignored %s; the first replication of a new host connection adopted %s; ordered again after it %s" % [
		ignored, adopted, ordered])
	Session.is_host = was_host
	Session.state = was_state
	ScoreLedger._reset_state()
	Economy._reset_state()
	Respawns._reset_state()
	MatchPhases._reset_state()
	if not saved_phases.is_empty():
		MatchPhases.machine.restore(saved_phases)


## PBZ-116 (NET-04): a reserved (away) player's frozen body is out of play on every peer (hidden, no
## obstacle, no target, no bridge trigger) and back in play when the player returns; the local
## player's own character is never marked away; a departed shooter's balls and ammunition go.
func test_away_body() -> void:
	var saved_roster := Session.roster.duplicate(true)
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_players := WorldSync.players.duplicate()
	var me := Session.local_user_id()
	Session.roster.clear()
	Session.roster[me] = {user_id = me, name = "me", order = 0, away = false, loaded = true}
	Session.roster["ua"] = {user_id = "ua", name = "n-ua", order = 1, away = false, loaded = true}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Respawns._reset_state()
	var root := Node3D.new()
	add_child(root)
	var scene := load("res://game/player/player.tscn") as PackedScene
	var other := scene.instantiate() as PlayerCharacter
	other.setup("ua", false)
	root.add_child(other)
	other.global_position = Vector3(3, 0, 0)
	var mine := scene.instantiate() as PlayerCharacter
	mine.setup(me, false)  # the local user's id: never shown away to itself
	root.add_child(mine)
	WorldSync.players.clear()
	WorldSync.players["ua"] = other
	WorldSync.players[me] = mine
	await get_tree().process_frame
	other.grounded = true
	var feet := func() -> int: return 1 if Collapses._standing_feet().has(other.global_position) else 0  # the away player's feet
	Respawns._on_roster()
	Projectiles._record_poses()
	var before: bool = (Combat.target_present("ua") and other.visible and other.is_obstacle() and other.collision_layer == PlayerCharacter.PLAYER_LAYER
		and Projectiles.histories.has("ua") and feet.call() == 1)
	if not before:
		print("away body (before): present %s visible %s obstacle %s layer %d pose %s feet %d" % [Combat.target_present("ua"), other.visible,
			other.is_obstacle(), other.collision_layer, Projectiles.histories.has("ua"), feet.call()])
	Session.roster["ua"].away = true
	Session.roster[me].away = true
	Respawns._on_roster()
	Projectiles._record_poses()
	var away: bool = (other.away and not other.visible and not other.is_obstacle() and other.collision_layer == 0 and not Combat.target_present("ua")
		and not Projectiles.histories.has("ua") and feet.call() == 0)
	var own_kept := not mine.away and mine.visible and mine.is_obstacle()
	check(before and away and own_kept, "away body: in play %s; away: hidden, no obstacle, no target, no pose, no bridge trigger %s; own character never away %s" % [
		before, away, own_kept])
	# Respawning and away together: an obstacle again only when both are over.
	Respawns.counting["ua"] = Time.get_ticks_msec() + 60000
	Session.roster["ua"].away = false
	Respawns._on_roster()
	var still_respawning := not other.away and other.visible and other.collision_layer == 0 and not other.is_obstacle()
	Respawns.counting.erase("ua")
	Respawns._present("ua")
	Projectiles._record_poses()
	var back: bool = other.is_obstacle() and other.collision_layer == PlayerCharacter.PLAYER_LAYER and Combat.target_present("ua") and Projectiles.histories.has("ua")
	check(still_respawning and back, "away body: back while respawning stays no obstacle (%s); back in play after the countdown (%s)" % [still_respawning, back])
	# A departed shooter: its balls in the air end without a result; its ammunition and clock go.
	var flight := ProjectileFlight.new()
	flight.user = "ub"
	var kept_flight := ProjectileFlight.new()
	kept_flight.user = "ua"
	var saved_flights := Projectiles._flights.duplicate()
	Projectiles._flights.assign([flight, kept_flight])
	var departed_before := int(Projectiles.stats.departed_flights)
	var resolved_before := int(Projectiles.stats.resolved)
	Projectiles._ledgers["ub"] = ShotLedger.new()
	Projectiles._forget("ub")
	var balls_gone: bool = (Projectiles._flights.size() == 1 and Projectiles._flights[0].user == "ua" and int(Projectiles.stats.departed_flights) == departed_before + 1
		and int(Projectiles.stats.resolved) == resolved_before and not Projectiles._ledgers.has("ub"))
	Projectiles._flights.assign(saved_flights)
	Markers._ammo["ub"] = MarkerAmmo.new()
	Markers._clocks["ub"] = ShotClock.new()
	Markers._forget("ub")
	var ammo_gone := not Markers._ammo.has("ub") and not Markers._clocks.has("ub")
	check(balls_gone and ammo_gone, "away body: a departed shooter's balls end without a result (%s), its ammunition and shot clock go (%s)" % [
		balls_gone, ammo_gone])
	WorldSync.players.clear()
	for user: String in saved_players:
		WorldSync.players[user] = saved_players[user]
	root.queue_free()
	Session.roster = saved_roster
	Session.is_host = was_host
	Session.state = was_state
	Respawns._reset_state()


func test_respawns() -> void:
	var R := Respawns
	var good := {n = 4, u = {"ua": 2500, "ub": 0}, p = {"uc": 1500}}
	var hostile: Array = [null, [], {n = -1, u = {}, p = {}}, {n = 1, u = [], p = {}}, {n = 1, u = {"ua": -5}, p = {}},
		{n = 1, u = {"ua": 60001}, p = {}}, {n = 1, u = {"": 100}, p = {}}, {n = 1, u = {5: 100}, p = {}}, {n = 1.5, u = {}, p = {}},
		{n = 1, u = {"ua": 1.5}, p = {}}, {n = 1, u = {}}, {n = 1, u = {}, p = []}, {n = 1, u = {}, p = {"ua": -1}},
		{n = 1, u = {}, p = {"ua": 60001}}, {n = 1, u = {}, p = {"": 5}}]
	var refused := hostile.filter(func(h: Variant) -> bool: return Respawns.validate(h) != "")
	check(Respawns.validate(good) == "" and refused.size() == hostile.size(), "respawns: wire form accepted, %d of %d malformed forms refused" % [
		refused.size(), hostile.size()])
	check(MatchPhases.timings_from_args(PackedStringArray(["--respawn-seconds=0"])) == {respawn = 0.0}
		and MatchPhases.timings_from_args(PackedStringArray(["--respawn-seconds=-2"])).is_empty(), "respawns: the developer countdown from --respawn-seconds")
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_timings := MatchPhases.test_timings.duplicate()
	Session.roster.clear()
	for entry: Array in [["ua", 0], ["ub", 1]]:
		Session.roster[str(entry[0])] = {user_id = str(entry[0]), name = "n-" + str(entry[0]), order = int(entry[1])}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	R._reset_state()
	Combat._reset()
	var events: Array = []
	var on_start := func(user: String) -> void: events.append("start " + user)
	var on_end := func(user: String) -> void: events.append("end " + user)
	R.respawn_started.connect(on_start)
	R.respawned.connect(on_end)
	MatchPhases.test_timings = {respawn = 3.0, protection = 0.0}
	var dev := MatchSetup.developer_mode()
	Combat.begin_life("ua")
	var life := GameState.life_of("ua")
	R.host_begin("ua")
	R.host_begin("ua")  # already counting: no second countdown
	var counting := R.is_respawning("ua") and not R.alive("ua") and R.alive("ub") and absi(R.left_ms("ua") - 3000) < 50
	R._process(0.0)
	var not_yet := R.is_respawning("ua") and GameState.life_of("ua") == life
	R.counting["ua"] = Time.get_ticks_msec() - 1
	R._process(0.0)
	check((not dev or counting) and not_yet and not R.is_respawning("ua") and GameState.life_of("ua") == life + 1
		and events == ["start ua", "end ua"] and int(R.stats.countdowns) >= 1 and int(R.stats.respawns) >= 1,
		"respawns: a death counts down %d ms with the same life; the next life begins at the respawn" % R.left_ms("ua"))
	MatchPhases.test_timings = {respawn = 0.0, protection = 0.0}
	events.clear()
	R.host_begin("ub")
	check(dev == false or (not R.is_respawning("ub") and events == ["end ub"]), "respawns: a zero countdown respawns at once")
	MatchPhases.test_timings = {respawn = 3.0, protection = 0.0}
	R.host_begin("ua")
	R.host_begin("ub")
	Session.state = Session.State.STARTING
	R._on_match_state(Session.State.STARTING)
	var launch_cleared := R.counting.is_empty()
	Session.state = Session.State.ACTIVE
	R.host_begin("ua")
	R.host_begin("ub")
	Session.roster.erase("ub")
	R._on_roster()
	var departed := R.is_respawning("ua") and not R.is_respawning("ub")
	MatchArena.arena_replaced.emit(9)
	check(launch_cleared and departed and R.counting.is_empty(), "respawns: a match launch, a departure and a new arena end countdowns")
	Session.roster["ub"] = {user_id = "ub", name = "n-ub", order = 1}
	# A frozen host respawns nobody until the freeze ends.
	R.host_begin("ua")
	R.counting["ua"] = Time.get_ticks_msec() - 1
	var was_recovering := Session.recovery.phase
	Session.recovery.phase = RecoveryState.Phase.HOST_TRANSFER
	var frozen := Session.is_frozen()
	R._process(0.0)
	var held := R.is_respawning("ua")
	Session.recovery.phase = was_recovering
	R._process(0.0)
	check(not frozen or (held and not R.is_respawning("ua")), "respawns: nobody respawns while the session is frozen")
	# A client follows the host's countdowns; older messages are ignored.
	Session.is_host = false
	R._reset_state()
	events.clear()
	R._restore_state({n = 5, u = {"ua": 2000}, p = {}}, false)
	var followed := R.is_respawning("ua") and absi(R.left_ms("ua") - 2000) < 50
	R._restore_state({n = 4, u = {}, p = {}}, false)
	var stale_ignored := R.is_respawning("ua")
	R._restore_state({n = 6, u = {"ub": 1500}, p = {}}, false)
	check(followed and stale_ignored and not R.is_respawning("ua") and R.is_respawning("ub") and events == ["start ua", "end ua", "start ub"],
		"respawns: a client follows the countdowns, ignoring older messages")
	# A new host keeps its own estimate and adds only what a newer capture has beyond its replica.
	R.counting["ub"] = Time.get_ticks_msec() + 700
	Session.is_host = true
	R._restore_state({n = 7, u = {"ub": 2900, "ua": 1200}, p = {}}, true)
	var own := absi(R.left_ms("ub") - 700) < 50 and absi(R.left_ms("ua") - 1200) < 50
	R.counting.erase("ua")
	R._restore_state({n = 3, u = {"ua": 1200}, p = {}}, true)
	check(own and not R.is_respawning("ua") and R.serial == 7, "respawns: a new host keeps its own estimate; an older capture adds nothing")
	R.counting.clear()
	check(R.hud_text() == "" or R.hud_text() == "GO", "respawns: no countdown line without a countdown")
	R.respawn_started.disconnect(on_start)
	R.respawned.disconnect(on_end)
	R._reset_state()
	Combat._reset()
	MatchPhases.test_timings = saved_timings
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


## PBZ-054 (GAME.md §11, EQ-10): a death resets the owner's dodge and jump charges, slide, bunny-hop
## window, trigger schedule, vapour and input while the purchased build stays; the host's mirror of
## the charges is full again, so dodges right after the respawn are paid; a refill (at the death)
## fills hopper and gas and ends a reload.
func test_life_reset() -> void:
	var b := Balance.active()
	var levels := {BalanceIds.Upgrade.DODGE_CHARGES: 1, BalanceIds.Upgrade.JUMP_CHARGES: 2}
	var pc := PlayerCharacter.new()
	pc.stats = MovementStats.resolve(b, levels)
	pc.dodge_charges = 0
	pc.dodge_recharge = 1.2
	pc.air_jumps_left = 0
	pc._ground_jump_ready = false
	pc.sliding = true
	pc.bunny_hop_left = 0.3
	pc._bunny_hop_speed = 9.0
	var now := 1000.0
	var first := pc.trigger.update(now, true, 100.0)
	var waiting := pc.trigger.update(now + 10.0, true, 100.0).is_empty()
	pc.vapor.emit(5.0)
	pc.input.fire = true
	pc.input.press("dodge")
	pc.reset_life()
	check(pc.dodge_charges == 2 and pc.dodge_recharge == 0.0 and pc.air_jumps_left == 2 and pc.jump_charges_left() == 3,
		"life reset: full dodge (%d) and jump (%d) charges of the purchased build" % [pc.dodge_charges, pc.jump_charges_left()])
	check(not pc.sliding and pc.bunny_hop_left == 0.0 and pc.vapor.live_puffs(5.0) == 0 and not pc.input.fire and not pc.input.consume("dodge"),
		"life reset: no slide, bunny-hop window, vapour or pending input")
	check(first.size() == 1 and waiting and pc.trigger.update(now + 20.0, true, 100.0).size() == 1,
		"life reset: a fresh trigger schedule (the next press fires at once)")
	check(pc.stats.dodge_charges == 2 and pc.stats.jump_charges == 3, "life reset: the purchased build is kept")
	pc.free()
	var move := MovementStats.resolve(b, levels)
	var rec := {dodge_pool = 0.2, dodge_seen = 4, jumps_left = 0, air_time = 1.5}
	var unpaid := WorldSync._account_dodges(rec.duplicate(), 6, 0.05, move)
	WorldSync.reset_life_record(rec, move)
	check(unpaid == 0 and WorldSync._account_dodges(rec, 6, 0.05, move) == 2 and int(rec.jumps_left) == 3 and float(rec.air_time) == 0.0,
		"life reset: the host's mirror is full again (two dodges at once are paid, three jumps)")
	var none := {}
	WorldSync.reset_life_record(none, move)
	check(none.is_empty(), "life reset: no record (the host's own character), nothing changed")
	var loadout := Loadout.from_levels({BalanceIds.Upgrade.HOPPER_CAPACITY: 2, BalanceIds.Upgrade.GAS_CAPACITY: 1}, b)
	var ammo := MarkerAmmo.full(loadout)
	ammo.paint = 3
	ammo.gas = 5
	ammo.reload_end = 9000
	ammo.fill(loadout, 9500)
	check(ammo.paint == loadout.hopper_capacity() and ammo.gas == loadout.gas_capacity() and not ammo.reloading(),
		"life reset: the refill fills hopper (%d) and gas (%d) and ends the reload" % [ammo.paint, ammo.gas])


## PBZ-055 (GAME.md §11, SES-05, SES-06): spawn protection begins at every respawn (countdown or
## instant), ends on an accepted shot, at its expiry (never while frozen) or at a death; zero time
## gives none; clients follow and a new host keeps its own estimate; the HUD line hides at the
## owner's own shot. Combat: another player's hit on a protected player is PROTECTED (never counted,
## interrupts the shooter's chain), and an environmental death while protected is uncredited.
func test_protection() -> void:
	var R := Respawns
	check(MatchPhases.timings_from_args(PackedStringArray(["--protection-seconds=2"])) == {protection = 2.0}
		and MatchPhases.timings_from_args(PackedStringArray(["--protection-seconds=-1"])).is_empty(),
		"protection: the developer time from --protection-seconds")
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_timings := MatchPhases.test_timings.duplicate()
	var dev := MatchSetup.developer_mode()
	Session.roster.clear()
	for entry: Array in [["ua", 0], ["ub", 1]]:
		Session.roster[str(entry[0])] = {user_id = str(entry[0]), name = "n-" + str(entry[0]), order = int(entry[1])}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	R._reset_state()
	Combat._reset()
	var events: Array = []
	var on_change := func(user: String, on: bool) -> void: events.append(("on " if on else "off ") + user)
	R.protection_changed.connect(on_change)
	MatchPhases.test_timings = {respawn = 3.0, protection = 3.0}
	Combat.begin_life("ua")
	R.host_begin("ua")
	var not_during_countdown := not R.is_protected("ua")
	R.counting["ua"] = Time.get_ticks_msec() - 1
	R._process(0.0)
	var protected := R.is_protected("ua") and absi(R.protection_left_ms("ua") - 3000) < 50
	R._on_shot_accepted("ub")  # another player's shot changes nothing
	var still := R.is_protected("ua")
	R._on_shot_accepted("ua")
	check(not dev or (not_during_countdown and protected and still and not R.is_protected("ua") and events == ["on ua", "off ua"]
		and int(R.stats.protection_fired) == 1), "protection: begins at the respawn (%d ms), not during the countdown; the player's own accepted shot ends it" % 3000)
	events.clear()
	R.host_begin("ua")
	R.counting["ua"] = Time.get_ticks_msec() - 1
	R._process(0.0)
	R.protected_until["ua"] = Time.get_ticks_msec() - 1
	var was_recovering := Session.recovery.phase
	Session.recovery.phase = RecoveryState.Phase.HOST_TRANSFER
	var frozen := Session.is_frozen()
	R._process(0.0)
	var kept_frozen := R.is_protected("ua")
	Session.recovery.phase = was_recovering
	R._process(0.0)
	check(not dev or (frozen and kept_frozen and not R.is_protected("ua") and events == ["on ua", "off ua"] and int(R.stats.protection_expired) == 1),
		"protection: expires after its time, never while the session is frozen")
	events.clear()
	R.host_begin("ua")
	R.counting["ua"] = Time.get_ticks_msec() - 1
	R._process(0.0)
	R.host_begin("ua")  # a death while protected (an environmental hazard)
	check(not dev or (not R.is_protected("ua") and R.is_respawning("ua") and events == ["on ua", "off ua"] and int(R.stats.protection_died) == 1),
		"protection: a death ends it")
	R._clear_all()
	MatchPhases.test_timings = {respawn = 0.0, protection = 3.0}
	R.host_begin("ub")
	var instant := R.is_protected("ub") and not R.is_respawning("ub")
	MatchPhases.test_timings = {respawn = 0.0, protection = 0.0}
	R.host_begin("ua")
	check(not dev or (instant and not R.is_protected("ua")), "protection: also after an instant respawn; none with a zero time")
	MatchArena.arena_replaced.emit(11)
	check(R.protected_until.is_empty(), "protection: a new arena ends every protection")
	# Combat: other players' hits never count; an environmental death while protected is uncredited.
	var O := Combat.Outcome
	var body := ProjectileFlight.Kind.BODY
	check(Combat.outcome_of("a", {kind = body, target = "b"}, true, false, -INF, true) == O.PROTECTED
		and Combat.outcome_of("a", {kind = body, target = "b"}, true, true, -INF, true) == O.PROTECTED
		and Combat.outcome_of("a", {kind = body, target = "b", fired = 1.0}, true, false, 5.0, true) == O.PROTECTED
		and Combat.outcome_of("a", {kind = body, target = "a"}, true, false, -INF, true) == O.SELF
		and Combat.outcome_of("a", {kind = body, target = "b"}, false, false, -INF, true) == O.GONE
		and Combat.outcome_of("a", {kind = ProjectileFlight.Kind.WORLD}, true, false, -INF, true) == O.MISS,
		"protection: another player's hit on a protected player is PROTECTED (enemy, friendly or stale alike); self, gone and misses unchanged")
	Combat.begin_life("ub")
	var chain := Combat.apply("ua", O.ENEMY_HIT, "ub", false)
	var blocked := Combat.apply("ua", O.PROTECTED, "ub", false)
	check(int(chain.get("hits", 0)) == 1 and blocked.is_empty() and Combat.chains.size() == 0 and int(Combat.stats.protected_hits) == 1,
		"protection: a protected hit never counts and interrupts the shooter's chain")
	var life := GameState.life_of("ub")
	Combat.attribution.hit("ub", "ua", life, Session.host_msec())
	R.protected_until["ub"] = Time.get_ticks_msec() + 2000
	var while_protected := Combat._environmental_death("ub", &"void")
	R.protected_until.erase("ub")
	var unprotected := Combat._environmental_death("ub", &"void")
	check(while_protected == "" and unprotected == "ua", "protection: an environmental death while protected is uncredited (%s / %s)" % [
		while_protected, unprotected])
	# Clients follow the host; a new host keeps its own estimate.
	Session.is_host = false
	R._reset_state()
	events.clear()
	R._restore_state({n = 5, u = {}, p = {"ua": 2000}}, false)
	var followed := R.is_protected("ua") and absi(R.protection_left_ms("ua") - 2000) < 50
	R._restore_state({n = 4, u = {}, p = {}}, false)
	var stale_ignored := R.is_protected("ua")
	R._restore_state({n = 6, u = {}, p = {"ub": 1000}}, false)
	check(followed and stale_ignored and not R.is_protected("ua") and R.is_protected("ub") and events == ["on ua", "off ua", "on ub"],
		"protection: a client follows the host, ignoring older messages")
	R.protected_until["ub"] = Time.get_ticks_msec() + 600
	Session.is_host = true
	R._restore_state({n = 8, u = {}, p = {"ub": 2900, "ua": 1500}}, true)
	var own := absi(R.protection_left_ms("ub") - 600) < 50 and absi(R.protection_left_ms("ua") - 1500) < 50
	R.protected_until.erase("ua")
	R._restore_state({n = 3, u = {}, p = {"ua": 1500}}, true)
	check(own and not R.is_protected("ua"), "protection: a new host keeps its own estimate; an older capture adds nothing")
	# The owner's HUD line hides at its own shot.
	var me := Session.local_user_id()
	R.protected_until.clear()
	R._protect_local(me, Time.get_ticks_msec() + 2500)
	var line := R.protection_text()
	R._on_local_shot()
	check(line == "Protected 3" and R.protection_text() == "", "protection: the owner's line '%s' hides at its own shot" % line)
	R.protection_changed.disconnect(on_change)
	R._reset_state()
	Combat._reset()
	MatchPhases.test_timings = saved_timings
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


func test_score_ledger() -> void:
	var L := ScoreLedger
	var E := BalanceIds.ScoreEvent
	var S := ScoreLedger.Stat
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	GameState.ids.reset()
	GameState.ids.begin_round()
	L._reset_state()
	Groups.config.teams_enabled = true
	Groups.teams = {"ua": 0, "ub": 1, "uc": 0}
	var ev := func(kind: int, actor: String, parts: Dictionary) -> Dictionary:
		return {id = GameState.host_next_event(), round = GameState.round_id(), kind = kind, actor = actor, victim = "ub", parts = parts,
			points = CombatScoring.total(parts)}
	var body: Dictionary = ev.call(E.HIT, "ua", {E.HIT: 1})
	var ok_all := L.host_record(body)
	ok_all = L.host_record(ev.call(E.HIT, "ua", {E.HIT: 1, E.HEADSHOT_BONUS: 2})) and ok_all
	ok_all = L.host_record(ev.call(E.DIRECT_ELIMINATION, "ua", {E.DIRECT_ELIMINATION: 15})) and ok_all
	ok_all = L.host_record(ev.call(E.ENVIRONMENTAL_ELIMINATION, "ua", {E.ENVIRONMENTAL_ELIMINATION: 20, E.DOUBLE_KILL: 5})) and ok_all
	ok_all = L.host_record(ev.call(E.HIT, "ub", {E.HIT: 1})) and ok_all
	check(ok_all and L.points("ua") == 44 and L.stat("ua", S.HITS) == 2 and L.stat("ua", S.HEADSHOTS) == 1 and L.stat("ua", S.KILLS) == 1
		and L.stat("ua", S.RING_OUTS) == 1 and L.stat("ua", S.MULTI_KILLS) == 1 and L.stat("ua", S.STREAK) == 2
		and L.stat("ua", S.BEST_STREAK) == 2 and L.points("ub") == 1 and L.points("ua", true) == 44,
		"score ledger: points and statistics from the events (hits, headshots, kills, ring-outs, multi-kills, streak)")
	check(L.team_points(0) == 44 and L.team_points(1) == 1 and L.team_points(0, true) == 44 and L.team_points(5) == 0,
		"score ledger: team points from the actor's team")
	var before := L.points("ua")
	var counted := L.stats.duplicate()
	check(not L.host_record(body) and not L.host_record(body.merged({id = int(body.id) + 1}, true)) and L.points("ua") == before
		and int(L.stats.duplicates) == int(counted.duplicates) + 2, "score ledger: an event counts once; an older id is refused")
	var objective: Dictionary = ev.call(E.OBJECTIVE_SECOND, "uc", {E.OBJECTIVE_SECOND: 1})
	var removal: Dictionary = ev.call(E.OBJECTIVE_REMOVAL, "uc", {E.OBJECTIVE_REMOVAL: 8})
	check(L.host_record(objective) and L.host_record(removal) and L.stat("uc", S.OBJECTIVE) == 1 and L.stat("uc", S.REMOVALS) == 1
		and L.points("uc") == 9 and L.team_points(0) == 53, "score ledger: objective points and removals (M06 sources)")
	var death := GameState.host_next_event()
	L._on_eliminated("ua", "ub", &"hits", death)
	L._on_eliminated("ua", "ub", &"hits", death)
	check(L.stat("ua", S.DEATHS) == 1 and L.stat("ua", S.STREAK) == 0 and L.stat("ua", S.BEST_STREAK) == 2
		and int(L.stats.duplicate_deaths) == int(counted.duplicate_deaths) + 1, "score ledger: a death counts once and ends the streak, the best streak stays")
	Groups.teams["ua"] = 1
	L.host_record(ev.call(E.HIT, "ua", {E.HIT: 1}))
	check(L.team_points(0) == 53 and L.team_points(1) == 2, "score ledger: points go to the team at the event's time (earned points stay)")
	var other: Dictionary = ev.call(E.HIT, "ub", {E.HIT: 1})
	other.round = GameState.round_id() + 1
	check(not L.host_record(other) and int(L.stats.other_round) == int(counted.other_round) + 1 and L.points("ub") == 1, "score ledger: another round's event is refused")
	check(not L.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = "", parts = {}})
		and not L.host_record({id = 0, round = GameState.round_id(), kind = E.HIT, actor = "ua", parts = {}}), "score ledger: malformed events refused")
	check(L.standings() == ["ua", "uc", "ub"] and L.standings(true)[0] == "ua", "score ledger: standings by points")
	# A new round clears the round values; the cycle keeps them. A new cycle clears everything.
	GameState.ids.begin_round()
	L._host_sync_round()
	check(L.points("ua") == 0 and L.stat("ua", S.STREAK) == 0 and L.points("ua", true) == 45 and L.stat("ua", S.KILLS, true) == 1
		and L.team_points(0) == 0 and L.team_points(0, true) == 53 and L.round_id == GameState.round_id(),
		"score ledger: a new round clears the round values, the cycle keeps its totals")
	L.host_record(ev.call(E.HIT, "ub", {E.HIT: 1}))
	check(L.points("ub") == 1 and L.points("ub", true) == 2, "score ledger: the cycle accumulates across rounds")
	Session.roster.erase("uc")
	L._on_roster()
	check(not L.rows.has("uc") and L.team_points(0, true) == 53, "score ledger: a departed player's rows go, its team keeps the points")
	Session.roster["uc"] = {user_id = "uc", name = "n-uc", order = 0}
	# Replication: capture, validation, size, clients and a new host.
	var data: Dictionary = L._capture_state()
	check(L.validate(data) == "" and L.validate(bytes_to_var(var_to_bytes(data))) == "", "score ledger: the capture validates (also after encoding)")
	var bad: Array = [null, {}, data.merged({h = PackedInt64Array([1, 2, 3])}, true), data.merged({h = PackedInt64Array([-1, 0, 0, 0, 0, 0, -3])}, true),
		data.merged({u = PackedStringArray(["ua", "ua"])}, true), data.merged({u = PackedStringArray(["bad id"])}, true),
		data.merged({s = (data.s as PackedByteArray).slice(1)}, true), data.merged({s = (data.s as PackedByteArray) + PackedByteArray([0])}, true),
		data.merged({s = PackedByteArray([0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01])}, true), data.merged({t = PackedInt32Array([0, 1])}, true),
		data.merged({t = PackedInt32Array([10, 1, 1, 0])}, true), data.merged({t = PackedInt32Array([0, -1, 1, 0])}, true),
		data.merged({t = PackedInt32Array([1, 1, 1, 0, 1, 2, 2, 0])}, true), data.merged({u = [] as Array}, true), data.merged({s = [] as Array}, true)]
	var refused := 0
	for form: Variant in bad:
		if L.validate(form) != "":
			refused += 1
	check(refused == bad.size(), "score ledger: %d of %d malformed forms refused" % [refused, bad.size()])
	var values := PackedInt32Array([0, 1, 127, 128, 16383, 16384, ScoreLedger.MAX_VALUE])
	check(L.unpack_uints(L.pack_uints(values), values.size()) == values and L.unpack_uints(L.pack_uints(values), values.size() + 1) == null
		and L.unpack_uints(PackedByteArray([0x80, 0x80, 0x80, 0x80, 0x08]), 1) == null, "score ledger: varint codec round trip and bounds")
	var big := {}
	for i in 8:
		var row := PackedInt32Array()
		row.resize(ScoreLedger.ROW)
		for k in ScoreLedger.ROW:
			row[k] = 40000 + k * 977 if k == 0 or k == ScoreLedger.STATS else 300 + k
		big["0123456789abcdef0123456789abcde%d" % i] = row
	var saved_rows := L.rows
	var saved_team_rows := L.teams
	L.rows = big
	L.teams = {}
	for team in GroupConfig.MAX_TEAMS:
		L.teams[team] = PackedInt32Array([30000, 900000, 10])
	var full: Dictionary = L._capture_state()
	var size := var_to_bytes(full).size()
	print("  score ledger, 8 players and 10 teams: %d bytes" % size)
	check(L.validate(full) == "" and size + RPC_HEADROOM <= EOS_PACKET_LIMIT, "score ledger: 8 players with 32-character ids fit one EOS packet (%d bytes)" % size)
	L.rows = saved_rows
	L.teams = saved_team_rows
	data = L._capture_state()
	Session.is_host = false
	L._reset_state()
	L._restore_state(data.merged({h = PackedInt64Array([5, L.round_id, 0, 3, 3, 0, -3])}, true), false)
	var followed := L.rows.size() == 2 and L.points("ua", true) == 45 and L.team_points(0, true) == 53
	L._restore_state(data.merged({h = PackedInt64Array([4, 1, 0, 0, 0, 0, -3]), u = PackedStringArray(), s = PackedByteArray()}, true), false)
	var stale_ignored := L.rows.size() == 2
	L._on_new_host("ub")
	var serial_reset := L.serial == 0
	check(followed and stale_ignored and serial_reset, "score ledger: a client follows the host, ignores older messages, follows a new host from its first")
	L._restore_state(data.merged({h = PackedInt64Array([6, L.round_id, 0, 3, 3, 0, -3])}, true), false)
	Session.is_host = true
	var own_applied := L.applied
	L._restore_state(data.merged({h = PackedInt64Array([2, 1, 0, 99, 98, 0, -3]), u = PackedStringArray(), s = PackedByteArray(), t = PackedInt32Array()}, true), true)
	var kept := L.rows.size() == 2 and L.serial == 7 and L.applied == 99 and L.deaths_through == 98 and own_applied == 3
	L._restore_state(data.merged({h = PackedInt64Array([20, L.round_id, 0, 5, 5, 0, -3]), u = PackedStringArray(["ua"]),
		s = L.pack_uints(L.rows["ua"])}, true), true)
	check(kept and L.rows.size() == 1 and L.serial == 21 and L.applied == 99, "score ledger: a new host keeps its replica unless the capture is newer; never re-applies events")
	# Combat feeds the ledger: a five-hit chain scores and eliminates once.
	L._reset_state()
	Combat._reset()
	Groups.teams = {"ua": 0, "ub": 1, "uc": 0}
	Combat.begin_life("ub")
	var combat_points := int(Combat.stats.points)
	for i in 5:
		Combat.apply("ua", Combat.Outcome.ENEMY_HIT, "ub", false)
	var gained := int(Combat.stats.points) - combat_points
	check(gained > 0 and L.points("ua") == gained and L.stat("ua", S.HITS) == 5 and L.stat("ua", S.KILLS) == 1 and L.stat("ub", S.DEATHS) == 1
		and L.team_points(0) == gained, "score ledger: Combat's events (%d points) feed it, the elimination counts a kill and a death" % gained)
	L._reset_state()
	Combat._reset()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


## PBZ-079 (GEN-06): the open, irregular and donut families build valid terrain sized by the
## selected diameter inside their playable bounds, with the main area and every ramp foot on the
## floor, a real central void for donuts, variation across seeds, only implemented families chosen
## by weight, and a plain open fallback.
## PBZ-080 (GEN-06, GEN-11): floating islands: ground at every island top, every island joined by
## continuous bridges (ramps within their slope), stone routes with jumpable gaps and steps, and
## mostly void around them.
## PBZ-081 (GEN-06, GEN-11): soft and rough mountains: one masked heightfield within its slope limit
## (walkable everywhere), soft worlds largely sloped enough to slide, rough worlds with ramped
## mesas whose higher tiers are single jumps and rising spire chains.
## PBZ-082 (GEN-06): temples and cities on one connected masked floor: every temple module reachable
## from the courtyard through its doorways (checked on the geometry), pits open, stairs climbing in
## steps the controller takes to the roof; city sinkholes open, roof stairs and ramps climbable,
## rooftop bridges continuous, passages open through their buildings; perforated open floors with
## open holes and the floor in one piece.
func test_gen_topology() -> void:
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var T := GenTopologyStage
	var problems: PackedStringArray = []
	var report: PackedStringArray = []
	var slide_shares: Array[float] = []
	for family: String in ["open", "irregular", "donut", "islands", "soft_mountains", "rough_mountains", "temple", "city"]:
		var weights := PackedFloat64Array()
		weights.resize(T.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[T.FAMILY_IDS.find(family)] = 1.0
		cfg.topology_weights = weights
		var gen := _terrain_generator()
		var variety := {}
		var features := 0
		var started := Time.get_ticks_usec()
		var runs := 0
		for i in 24:
			var result := gen.generate(GenDescriptor.create(5000 + i * 104729, 2 + i % 7))
			runs += 1
			if not result.ok():
				problems.append("%s seed %d: %s" % [family, i, result.error])
				continue
			var def := result.definition
			var topology: Dictionary = def["topology"]
			var terrain: Array = def["terrain"]
			var diameter: float = def["size"]["diameter"]
			var box := GenGeometry.terrain_aabb(terrain)
			var extent := maxf(box.size.x, box.size.z)
			var bounds: Dictionary = def["bounds"]
			if topology["family"] != family or TerrainKit.terrain_error(terrain) != "":
				problems.append("%s seed %d: wrong family or invalid terrain" % [family, i])
			# PBZ-084: the bounds hold the terrain sideways and above; their floor is the void floor.
			if extent < diameter * T.EXTENT_RANGE.x or extent > diameter * T.EXTENT_RANGE.y or GenHazardStage.boundary_error(terrain, bounds) != "":
				problems.append("%s seed %d: extent %.1f for diameter %.1f or bounds" % [family, i, extent, diameter])
			var geo := GenGeometry.of(terrain)
			for p: Vector3 in def["main_area"]["points"]:
				if geo.ground_at(p.x, p.z, 50.0, -50.0) == null:
					problems.append("%s seed %d: main area point %s over a void" % [family, i, p])
			for p: Vector3 in topology["ramp_feet"]:
				var ground: Variant = geo.ground_at(p.x, p.z, 50.0, -50.0)
				if ground == null or absf((ground as Vector3).y - p.y) > 0.06:
					problems.append("%s seed %d: ramp foot %s not on its floor (%s)" % [family, i, p, ground])
			features += (topology["ramp_feet"] as Array).size() + int(topology.get("mounds", 0))
			match family:
				"open":
					variety["%s %s" % [topology["shape"], not (topology["holes"] as Array).is_empty()]] = true
					features += (topology["holes"] as Array).size() + int(topology["cover"])
					problems.append_array(_floor_problems("open seed %d" % i, def, geo, topology["holes"]))
				"temple":
					problems.append_array(_temple_problems(i, def, geo))
					variety[topology["modules"]] = true
					features += (topology["stairs"] as Array).size() + int(topology["pits"]) + int(topology["doors"]) + int(topology["cover"])
				"city":
					problems.append_array(_city_problems(i, def, geo))
					variety["%d %s" % [topology["blocks"], topology["layout"]]] = true
					features += (topology["access"] as Array).size() + (topology["bridges"] as Array).size() + (topology["passages"] as Array).size()
				"irregular":
					variety[topology["terraces"]] = true
				"donut":
					variety[topology["ring_width"]] = true
					var island: float = topology["island"]
					var radius: float = (island + float(topology["void"])) * 0.5 if island > 0.0 else float(topology["void"]) * 0.5
					var misses := 0
					for k in 24:
						if geo.ground_at(cos(TAU * k / 24.0) * radius, sin(TAU * k / 24.0) * radius, 50.0, -50.0) == null:
							misses += 1
					if misses < 12:
						problems.append("donut seed %d: central void covered (%d of 24 rays missed)" % [i, misses])
				"soft_mountains", "rough_mountains":
					problems.append_array(_mountain_problems(i, def, geo, slide_shares))
					variety[topology.get("layout", (topology.get("mesas", []) as Array).size())] = true
					features += int(topology.get("hills", 0)) + (topology.get("mesas", []) as Array).size() + (topology.get("spires", []) as Array).size()
				"islands":
					problems.append_array(_island_problems(i, def, geo))
					variety[(topology["islands"] as Array).size()] = true
					for route: Dictionary in topology["routes"]:
						features += (route["stones"] as Array).size()
		report.append("%s: %d variants, %d features, %.1f ms per arena" % [family, variety.size(), features, (Time.get_ticks_usec() - started) / 1000.0 / runs])
		if variety.size() < 2 or features == 0:
			problems.append("%s shows no variation (%d variants, %d features)" % [family, variety.size(), features])
	cfg.topology_weights = saved
	print("INFO topology: %s" % " · ".join(report))
	var mean_share := 0.0
	for share in slide_shares:
		mean_share += share / slide_shares.size()
	report.append("soft slide share %.2f" % mean_share)
	check(problems.is_empty(), "topology: open, irregular, donut, island, mountain, temple and city arenas are valid, sized, bounded, with ground at their main area and ramp feet on their floor, islands bridged and routes jumpable, mountains walkable with jumpable tiers and spires, structures connected and climbable, and varied (%s | %s)"
		% [" · ".join(report), "; ".join(problems.slice(0, 6))])
	# Default weights: only implemented families, in proportion.
	var counts := {}
	var gen := _terrain_generator()
	for i in 240:
		var result := gen.generate(GenDescriptor.create(900000 + i * 7919, 2 + i % 7))
		var family: String = result.definition["topology"]["family"] if result.ok() else "failed"
		counts[family] = int(counts.get(family, 0)) + 1
	var implemented := T.builders()
	var share_ok := counts.keys().all(func(f: String) -> bool: return implemented.has(f))
	var weight_total := 0.0
	for f: String in implemented:
		weight_total += saved[T.FAMILY_IDS.find(f)]
	for f: String in implemented:
		share_ok = share_ok and absf(float(counts.get(f, 0)) / 240.0 - saved[T.FAMILY_IDS.find(f)] / weight_total) < 0.1
	check(share_ok, "topology: only implemented families are chosen, by weight (%s)" % str(counts))
	# Fallback: the plain round open floor.
	var stages: Array[GenStage] = [GenSelectionStage.new(), GenTopologyStage.new(), GenStage.of("gate", func(ctx: GenContext) -> String: return "" if ctx.fallback else "forced")]
	var fb := ArenaGenerator.create(stages).generate(GenDescriptor.create(77, 6))
	check(fb.status == GenResult.Status.FALLBACK and fb.definition["topology"]["family"] == "open" and fb.definition["topology"]["shape"] == "round"
		and (fb.definition["terrain"] as Array).size() == 1 and fb.definition["topology"]["mounds"] == 0,
		"topology: the fallback is the plain round open floor")


## Mountain arena checks (PBZ-081) for one generated definition; empty when it is sound. Appends the
## share of soft surfaces steep enough to slide (SLIDE_SLOPE_DEG) to `shares`.
func _mountain_problems(seed_index: int, def: Dictionary, geo: GenGeometry, shares: Array[float]) -> PackedStringArray:
	var problems: PackedStringArray = []
	var M := MountainTopologies
	var topology: Dictionary = def["topology"]
	var tag := "%s seed %d" % [topology["family"], seed_index]
	var ground_piece: Dictionary = {}
	for piece: Dictionary in def["terrain"]:
		if piece["kind"] == "heightfield" and piece.has("mask"):
			ground_piece = piece
	if ground_piece.is_empty():
		return PackedStringArray(["%s: no masked heightfield" % tag])
	var grid := M.grid_of(ground_piece)
	var heights: PackedFloat64Array = ground_piece["heights"]
	var steepest := M.max_slope(grid, heights)
	if steepest > float(topology["slope_limit"]) + 0.2:
		problems.append("%s: slope %.1f° over the %.0f° limit" % [tag, steepest, topology["slope_limit"]])
	var diameter: float = def["size"]["diameter"]
	if topology["family"] == "soft_mountains":
		var share := M.slope_share(grid, heights, M.SLIDE_SLOPE_DEG)
		shares.append(share)
		if share < M.SOFT_MIN_SLIDE_SHARE or float(topology["relief"]) < diameter * 0.04:
			problems.append("%s: too flat to slide (%.2f of the surface at 10°+, relief %.1f m)" % [tag, share, topology["relief"]])
		# surface_height() agrees with the triangulated surface.
		for k in 12:
			var p := Vector2.from_angle(k * 2.4) * diameter * 0.03 * k
			var ground: Variant = geo.ground_at(p.x, p.y, 80.0, -80.0)
			if ground == null or absf((ground as Vector3).y - M.surface_height(grid, heights, p.x, p.y)) > 0.005:
				problems.append("%s: surface height %.3f at %s, ground %s" % [tag, M.surface_height(grid, heights, p.x, p.y), p, ground])
				break
		return problems
	if (topology["mesas"] as Array).is_empty():
		problems.append("%s: no mesa" % tag)
	for mesa: Dictionary in topology["mesas"]:
		var tops: Array = mesa["tiers"]
		var summit: Vector3 = mesa["summit"]
		var ground: Variant = geo.ground_at(summit.x, summit.z, 80.0, -80.0)
		if ground == null or absf((ground as Vector3).y - summit.y) > 0.06:
			problems.append("%s: no mesa summit at %s (%s)" % [tag, summit, ground])
		for k in range(1, tops.size()):
			if float(tops[k]) - float(tops[k - 1]) > M.TIER_RISE.y + 0.001:
				problems.append("%s: mesa tier rise %.2f is not a single jump" % [tag, float(tops[k]) - float(tops[k - 1])])
	for chain: Array in topology["spires"]:
		if chain.size() < M.SPIRES.x:
			problems.append("%s: spire chain of %d" % [tag, chain.size()])
		for k in chain.size():
			var c: Vector3 = (chain[k] as Dictionary)["center"]
			# Sampled just off the centre: a segment through a diagonal of the top cap's
			# triangulation can slip between its triangles.
			var ground: Variant = geo.ground_at(c.x + 0.013, c.z + 0.007, 80.0, -80.0)
			if ground == null or absf((ground as Vector3).y - c.y) > 0.06:
				problems.append("%s: no spire top at %s (%s)" % [tag, c, ground])
			if k > 0:
				var p: Vector3 = (chain[k - 1] as Dictionary)["center"]
				var edge := Vector2(c.x, c.z).distance_to(Vector2(p.x, p.z)) - 2.0 * float((chain[k] as Dictionary)["radius"])
				if edge < M.SPIRE_GAP.x - 0.01 or edge > M.SPIRE_GAP.y + 0.01 or c.y - p.y < M.SPIRE_STEP.x - 0.001 or c.y - p.y > M.SPIRE_STEP.y + 0.001:
					problems.append("%s: spire step %.2f m across, %.2f m up" % [tag, edge, c.y - p.y])
	return problems


## PBZ-082: the masked floor of a structure or perforated arena is one connected region and every
## listed hole ({center, …} or a point) is open.
func _floor_problems(tag: String, def: Dictionary, geo: GenGeometry, holes: Array) -> PackedStringArray:
	var problems: PackedStringArray = []
	var floor_piece: Dictionary = {}
	for piece: Dictionary in def["terrain"]:
		if piece["kind"] == "heightfield" and piece.has("mask"):
			floor_piece = piece
	if not holes.is_empty() or def["topology"]["family"] != "open":
		if floor_piece.is_empty() or not StructureKit.connected(floor_piece["mask"], int(floor_piece["nx"])):
			problems.append("%s: masked floor missing or split" % tag)
	for hole: Variant in holes:
		var at: Vector3 = (hole as Dictionary)["center"] if hole is Dictionary else hole
		if geo.ground_at(at.x, at.z, 0.5, -10.0) != null:
			problems.append("%s: hole at %s has floor" % [tag, at])
	return problems


## PBZ-082: a climb from `foot` to `top` (on the floor plane; `top` at the summit height) samples
## the ground along it: it starts on the floor, never descends, rises at most a step (0.31 m) between
## samples closer than a stair tread, and ends at the summit. "" when sound.
func _climb_problem(geo: GenGeometry, foot: Vector3, top: Vector3) -> String:
	var dir := Vector3(top.x - foot.x, 0.0, top.z - foot.z).normalized()
	var start := foot - dir * 0.5
	var finish := Vector3(top.x, 0.0, top.z)
	var samples := maxi(8, ceili(start.distance_to(finish) / 0.25))
	var last := -1.0
	for k in samples + 1:
		# Off the step boundaries (a ray exactly on a shared edge may slip between the triangles).
		var p := start.lerp(finish, float(k) / samples) + Vector3(0.0137, 0.0, 0.0071)
		var ground: Variant = geo.ground_at(p.x, p.z, top.y + 0.5, -1.0)
		if ground == null:
			return "no ground at %s" % p
		var y := (ground as Vector3).y
		if k == 0 and absf(y) > 0.06:
			return "starts at %.2f m, not on the floor" % y
		if k > 0 and (y < last - 0.01 or y - last > StructureKit.STEP_RISE + 0.01):
			return "rises %.2f m at %s" % [y - last, p]
		last = y
	return "" if absf(last - top.y) < 0.06 else "ends at %.2f m, not %.2f m" % [last, top.y]


## Temple checks (PBZ-082) for one generated definition; empty when it is sound.
func _temple_problems(seed_index: int, def: Dictionary, geo: GenGeometry) -> PackedStringArray:
	var tag := "temple seed %d" % seed_index
	var topology: Dictionary = def["topology"]
	var count: int = topology["modules"]
	var module: float = topology["module"]
	var layout: String = topology["layout"]
	var x0 := -count * module * 0.5
	var centre := func(mi: int, mj: int) -> Vector2: return Vector2(x0 + (mi + 0.5) * module, x0 + (mj + 0.5) * module)
	var pits: Array = []
	for index in layout.length():
		if layout[index] == "p":
			var c: Vector2 = centre.call(index % count, int(index / float(count)))
			pits.append(Vector3(c.x, 0.0, c.y))
	var problems := _floor_problems(tag, def, geo, pits)
	if layout[(count >> 1) * count + (count >> 1)] != "c" or pits.size() != int(topology["pits"]):
		problems.append("%s: layout %s" % [tag, layout])
	# Passable edges on the geometry: some short crossing at chest height without a hit.
	var passable := func(m: Vector2i, n: Vector2i) -> bool:
		var a: Vector2 = centre.call(m.x, m.y)
		var b: Vector2 = centre.call(n.x, n.y)
		var mid := (a + b) * 0.5
		var across := (b - a).normalized()
		var along := Vector2(-across.y, across.x)
		for k in 9:
			var p := mid + along * module * (k - 4) / 10.0
			if geo.segment_hit(Vector3(p.x - across.x, 1.5, p.y - across.y), Vector3(p.x + across.x, 1.5, p.y + across.y)).is_empty():
				return true
		return false
	var reached := {Vector2i(count >> 1, count >> 1): true}
	var frontier: Array[Vector2i] = [Vector2i(count >> 1, count >> 1)]
	var terrace := false
	while not frontier.is_empty():
		var m: Vector2i = frontier.pop_back()
		for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n := m + step
			var inside := n.x >= 0 and n.y >= 0 and n.x < count and n.y < count
			if (inside and reached.has(n)) or not passable.call(m, n):
				continue
			if inside:
				reached[n] = true
				frontier.append(n)
			elif not terrace:
				terrace = true
				for k in count:
					for edge: Array in [[Vector2i(k, 0), Vector2i(k, -1)], [Vector2i(k, count - 1), Vector2i(k, count)], [Vector2i(0, k), Vector2i(-1, k)],
							[Vector2i(count - 1, k), Vector2i(count, k)]]:
						if not reached.has(edge[0]) and passable.call(edge[0], edge[1]):
							reached[edge[0]] = true
							frontier.append(edge[0])
	if reached.size() != count * count:
		problems.append("%s: %d of %d modules reachable from the courtyard" % [tag, reached.size(), count * count])
	for stairs: Dictionary in topology["stairs"]:
		var climb := _climb_problem(geo, stairs["foot"], stairs["top"])
		var roof: Vector3 = stairs["roof"]
		var ground: Variant = geo.ground_at(roof.x, roof.z, roof.y + 0.5, -1.0)
		if climb != "" or ground == null or absf((ground as Vector3).y - roof.y) > 0.06:
			problems.append("%s: stairs %s: %s, roof %s" % [tag, stairs["foot"], climb, ground])
	return problems


## City checks (PBZ-082) for one generated definition; empty when it is sound.
func _city_problems(seed_index: int, def: Dictionary, geo: GenGeometry) -> PackedStringArray:
	var tag := "city seed %d" % seed_index
	var topology: Dictionary = def["topology"]
	var problems := _floor_problems(tag, def, geo, topology["sinkholes"])
	var count: int = topology["blocks"]
	if (topology["layout"] as String).length() != count * count or (topology["buildings"] as Array).is_empty():
		problems.append("%s: layout %s, %d buildings" % [tag, topology["layout"], (topology["buildings"] as Array).size()])
	for access: Dictionary in topology["access"]:
		var top: Vector3 = access["top"]
		var roof: Vector3 = access["roof"]
		var climb := _climb_problem(geo, access["foot"], Vector3(top.x, roof.y, top.z))
		var ground: Variant = geo.ground_at(roof.x, roof.z, roof.y + 0.5, -1.0)
		if climb != "" or ground == null or absf((ground as Vector3).y - roof.y) > 0.06:
			problems.append("%s: %s %s: %s, roof %s" % [tag, access["kind"], access["foot"], climb, ground])
	for bridge: Dictionary in topology["bridges"]:
		var from: Vector3 = bridge["from"]
		var to: Vector3 = bridge["to"]
		for k in 9:
			var p := from.lerp(to, k / 8.0)
			var ground: Variant = geo.ground_at(p.x, p.z, p.y + 0.5, p.y - 2.0)
			if ground == null or absf((ground as Vector3).y - p.y) > 0.06:
				problems.append("%s: bridge %s→%s broken at %s (%s)" % [tag, from, to, p, ground])
				break
	for passage: Dictionary in topology["passages"]:
		var c: Vector3 = passage["center"]
		var reach: float = float(passage["length"]) * 0.5 + 0.3
		var axis := Vector3(1, 0, 0) if int(passage["axis"]) == 0 else Vector3(0, 0, 1)
		var through := geo.segment_hit(c + Vector3(0, 1.5, 0) - axis * reach, c + Vector3(0, 1.5, 0) + axis * reach)
		var under: Variant = geo.ground_at(c.x, c.z, 2.0, -1.0)
		if not through.is_empty() or under == null or absf((under as Vector3).y) > 0.06:
			problems.append("%s: passage at %s blocked (%s) or without floor (%s)" % [tag, c, through.get("position"), under])
	return problems


## Island arena checks (PBZ-080) for one generated definition; empty when it is sound.
func _island_problems(seed_index: int, def: Dictionary, geo: GenGeometry) -> PackedStringArray:
	var problems: PackedStringArray = []
	var I := IslandTopologies
	var topology: Dictionary = def["topology"]
	var islands: Array = topology["islands"]
	var tag := "islands seed %d" % seed_index
	if islands.size() < 2:
		problems.append("%s: %d islands" % [tag, islands.size()])
	for record: Dictionary in islands + (topology["motes"] as Array):
		var c: Vector3 = record["center"]
		var ground: Variant = geo.ground_at(c.x, c.z, 50.0, -80.0)
		if ground == null or absf((ground as Vector3).y - c.y) > 0.06:
			problems.append("%s: no ground at island top %s (%s)" % [tag, c, ground])
	# Every island joined by bridges; every bridge continuous between its deck and the far island.
	var group: Array[int] = []
	for k in islands.size():
		group.append(k)
	for bridge: Dictionary in topology["bridges"]:
		var a := int(bridge["from"])
		var b := int(bridge["to"])
		while group[a] != a:
			a = group[a]
		while group[b] != b:
			b = group[b]
		group[a] = b
		var low: Vector3 = bridge["low"]
		var high: Vector3 = bridge["high"]
		var rise := high.y - low.y - FlatTopologies.AUX_DROP
		var gap := Vector2(low.x, low.z).distance_to(Vector2(high.x, high.z))
		if rise > I.max_rise(gap) + 0.01:
			problems.append("%s: bridge rise %.2f over %.2f m is too steep" % [tag, rise, gap])
		for s in range(1, 20):
			var p := low.lerp(high, s / 20.0)
			var ground: Variant = geo.ground_at(p.x, p.z, 50.0, -80.0)
			if ground == null or (ground as Vector3).y < low.y - 0.05 or (ground as Vector3).y > high.y + 0.05:
				problems.append("%s: bridge %s -> %s broken at %s (%s)" % [tag, low, high, p, ground])
				break
	var roots := {}
	for k in islands.size():
		var r := k
		while group[r] != r:
			r = group[r]
		roots[r] = true
	if roots.size() != 1:
		problems.append("%s: islands not all bridged (%d groups)" % [tag, roots.size()])
	# Stone routes: gaps and steps within the default jump, from island edge to island (or mote).
	for route: Dictionary in topology["routes"]:
		var stones: Array = route["stones"]
		var previous: Dictionary = {}
		for stone: Dictionary in stones:
			var c: Vector3 = stone["center"]
			var ground: Variant = geo.ground_at(c.x, c.z, 50.0, -80.0)
			if ground == null or absf((ground as Vector3).y - c.y) > 0.06:
				problems.append("%s: no stone top at %s (%s)" % [tag, c, ground])
			if not previous.is_empty():
				var p: Vector3 = previous["center"]
				var edge := Vector2(c.x, c.z).distance_to(Vector2(p.x, p.z)) - float(stone["radius"]) - float(previous["radius"])
				if edge < I.STONE_MIN_GAP - 0.01 or edge > I.STONE_GAP.y + 0.3 or absf(c.y - p.y) > I.STONE_MAX_STEP + 0.01:
					problems.append("%s: stone step %.2f m across, %.2f m up" % [tag, edge, c.y - p.y])
			previous = stone
		var from: Vector3 = (islands[int(route["from"])] as Dictionary)["center"]
		var to: Vector3 = (islands[int(route["to"])] as Dictionary)["center"] if int(route["to"]) >= 0 else (topology["motes"][int(route["mote"])] as Dictionary)["center"]
		var first: Vector3 = (stones[0] as Dictionary)["center"]
		var last: Vector3 = (stones[-1] as Dictionary)["center"]
		if absf(first.y - from.y) > I.STONE_MAX_STEP + 0.01 or absf(to.y - last.y) > I.STONE_MAX_STEP + 0.01:
			problems.append("%s: route ends step too high (%.2f, %.2f)" % [tag, first.y - from.y, to.y - last.y])
	# Mostly void: at least a fifth of the columns over the terrain are empty.
	var box := GenGeometry.terrain_aabb(def["terrain"])
	var misses := 0
	for gx in 16:
		for gz in 16:
			if geo.ground_at(box.position.x + box.size.x * (gx + 0.5) / 16.0, box.position.z + box.size.z * (gz + 0.5) / 16.0, 50.0, -80.0) == null:
				misses += 1
	if misses < 52:
		problems.append("%s: only %d of 256 columns empty" % [tag, misses])
	return problems


## PBZ-078 (GEN-06): terrain pieces are validated plain data whose geometry is closed and
## outward-wound with the exact volume of each shape; the builder merges meshes per material chunk
## and gives every piece one collision shape grouped by surface.
func test_terrain_kit() -> void:
	var K := TerrainKit
	var pieces := _terrain_fixture()
	var problems: PackedStringArray = []
	var expected_volumes: Array[float] = [36.0, 64.0, 36.0, 1.5 * 1.5 * sqrt(3.0) * 9.0, 40.0, _heightfield_volume(pieces[5]), 40.0,
		_heightfield_volume(pieces[7])]
	for i in pieces.size():
		var piece: Dictionary = pieces[i]
		var tris := K.local_triangles(piece)
		if K.piece_error(piece) != "":
			problems.append("%d invalid: %s" % [i, K.piece_error(piece)])
		if tris.size() != 3 * K.triangle_count(piece):
			problems.append("%d triangle count %d != %d" % [i, tris.size() / 3.0, K.triangle_count(piece)])
		# Closed and consistently wound: every directed edge has exactly one reverse.
		var edges := {}
		var key := func(v: Vector3) -> Vector3i: return Vector3i(roundi(v.x * 100000.0), roundi(v.y * 100000.0), roundi(v.z * 100000.0))
		var volume := 0.0
		for t in range(0, tris.size(), 3):
			var corners: Array[Vector3] = [tris[t], tris[t + 1], tris[t + 2]]
			volume += corners[0].dot(corners[2].cross(corners[1])) / 6.0
			for e in 3:
				var directed := [key.call(corners[e]), key.call(corners[(e + 1) % 3])]
				edges[directed] = int(edges.get(directed, 0)) + 1
		for directed: Array in edges:
			if edges[directed] != 1 or edges.get([directed[1], directed[0]], 0) != 1:
				problems.append("%d open or inconsistent edge %s" % [i, str(directed)])
				break
		if absf(volume - expected_volumes[i]) > 0.001 * maxf(1.0, expected_volumes[i]):
			problems.append("%d volume %.4f expected %.4f" % [i, volume, expected_volumes[i]])
	check(problems.is_empty(), "terrain: every piece kind is closed, outward-wound and has its exact volume (%s)" % "; ".join(problems))
	check(K.convex_points(pieces[0]).is_empty() and K.convex_points(pieces[2]).size() == 6 and K.convex_points(pieces[3]).size() == 12
		and K.convex_points(pieces[4]).is_empty() and K.convex_points(pieces[5]).is_empty() and K.convex_points(pieces[6]).size() == 8
		and K.convex_points(pieces[7]).is_empty()
		and K.aabb(pieces[0]).is_equal_approx(AABB(Vector3(-3, 0, -3), Vector3(6, 1, 6))),
		"terrain: convex hulls only for wedges and convex prisms (either winding); bounds")
	# Quantization and validation.
	var quantized := K.box(Vector3(1.00049, 2.0006, -0.0004), Vector3(1, 1, 1), 0.12345)
	check(quantized.pos == Vector3(1.0, 2.001, -0.0) and is_equal_approx(quantized.yaw, 0.123) and K.terrain_error(pieces) == ""
		and not CanonicalWriter.signature_of({"terrain": pieces}).is_empty(),
		"terrain: constructors quantize to millimetres; the fixture is valid and signable")
	var bad_box := K.box(Vector3.ZERO, Vector3(0, 1, 1))
	var far_box := K.box(Vector3(5000, 0, 0), Vector3(1, 1, 1))
	var nan_box := K.box(Vector3(NAN, 0, 0), Vector3(1, 1, 1))
	var bad_id := K.box(Vector3.ZERO, Vector3(1, 1, 1), 0.0, "Grass!")
	var bad_acoustic := K.box(Vector3.ZERO, Vector3(1, 1, 1))
	bad_acoustic["acoustic"] = "loud"
	var two_points := K.prism(Vector3.ZERO, [Vector2(0, 0), Vector2(1, 0)], 0.0, 1.0)
	var bowtie := K.prism(Vector3.ZERO, [Vector2(0, 0), Vector2(3, 2), Vector2(3, 0), Vector2(0, 3)], 0.0, 1.0)
	var flat := K.prism(Vector3.ZERO, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)], 1.0, 1.0)
	var repeated := K.prism(Vector3.ZERO, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 0), Vector2(0, 1)], 0.0, 1.0)
	var few_heights := K.heightfield(Vector3.ZERO, 2, 2, 1.0, PackedFloat64Array([1, 1, 1]), 0.0)
	var high_base := K.heightfield(Vector3.ZERO, 1, 1, 1.0, PackedFloat64Array([1, 1, 1, 0.5]), 0.5)
	var no_cells := K.heightfield(Vector3.ZERO, 0, 1, 1.0, PackedFloat64Array([1, 1]), 0.0)
	var huge_cell := K.heightfield(Vector3.ZERO, 1, 1, 100.0, PackedFloat64Array([1, 1, 1, 1]), 0.0)
	var nine := PackedFloat64Array([1, 1, 1, 1, 1, 1, 1, 1, 1])
	var short_mask := K.heightfield(Vector3.ZERO, 2, 2, 1.0, nine, 0.0, 0.0, "concrete", "ground", PackedByteArray([1, 1, 1]))
	var corner_mask := K.heightfield(Vector3.ZERO, 2, 2, 1.0, nine, 0.0, 0.0, "concrete", "ground", PackedByteArray([1, 0, 0, 1]))
	var empty_mask := K.heightfield(Vector3.ZERO, 2, 2, 1.0, nine, 0.0, 0.0, "concrete", "ground", PackedByteArray([0, 0, 0, 0]))
	var odd_mask := K.heightfield(Vector3.ZERO, 2, 2, 1.0, nine, 0.0, 0.0, "concrete", "ground", PackedByteArray([1, 2, 1, 1]))
	var errors := [K.piece_error(bad_box), K.piece_error(far_box), K.piece_error(nan_box), K.piece_error(bad_id), K.piece_error(bad_acoustic),
		K.piece_error(two_points), K.piece_error(bowtie), K.piece_error(flat), K.piece_error(repeated), K.piece_error(few_heights),
		K.piece_error(high_base), K.piece_error(no_cells), K.piece_error(huge_cell), K.piece_error({"kind": "sphere", "pos": Vector3.ZERO}), K.piece_error(3),
		K.piece_error(short_mask), K.piece_error(corner_mask), K.piece_error(empty_mask), K.piece_error(odd_mask)]
	var too_many: Array = []
	too_many.resize(K.MAX_PIECES + 1)
	too_many.fill(pieces[0])
	var heights := PackedFloat64Array()
	heights.resize((K.MAX_GRID + 1) * (K.MAX_GRID + 1))
	heights.fill(1.0)
	var dense: Array = []
	dense.resize(12)
	dense.fill(K.heightfield(Vector3.ZERO, K.MAX_GRID, K.MAX_GRID, 1.0, heights, 0.0))
	var terrain_errors := [K.terrain_error(too_many), K.terrain_error(dense), K.terrain_error([pieces[0], bowtie])]
	check(errors.all(func(e: String) -> bool: return e != "") and errors[6].contains("intersects itself") and errors[10].contains("base")
		and errors[15].contains("mask") and errors[16].contains("corner") and errors[17].contains("no cell") and errors[18].contains("0 or 1")
		and terrain_errors[0].contains("terrain pieces") and terrain_errors[1].contains("triangles") and terrain_errors[2].begins_with("terrain piece 1"),
		"terrain: invalid sizes, positions, ids, polygons, heightfields, kinds and budgets are refused (%s | %s)" % [str(errors), str(terrain_errors)])
	# The builder: one mesh per material chunk, one body per surface/acoustic pair, one shape per piece.
	var built := TerrainBuilder.build(pieces)
	var stats: Dictionary = built.get_meta(&"terrain_stats")
	var total_triangles := 0
	for piece: Dictionary in pieces:
		total_triangles += K.triangle_count(piece)
	var mesh_vertices := 0
	for instance: MeshInstance3D in built.get_node("Meshes").get_children():
		mesh_vertices += instance.mesh.surface_get_array_len(0)
	var body_surfaces: Array = []
	var shape_kinds: Array = []
	for body: StaticBody3D in built.get_node("Bodies").get_children():
		body_surfaces.append("%s/%s" % [body.get_meta(&"surface"), body.get_meta(&"acoustic_material")])
		for shape: CollisionShape3D in body.get_children():
			shape_kinds.append([int(str(shape.name).trim_prefix("Piece")), shape.shape.get_class()])
	shape_kinds.sort()
	body_surfaces.sort()
	check(stats.pieces == pieces.size() and stats.triangles == total_triangles and mesh_vertices == 3 * total_triangles and stats.shapes == pieces.size()
		and body_surfaces == ["concrete/none", "ice/none", "metal/none", "metal/wall"]
		and shape_kinds == [[0, "BoxShape3D"], [1, "BoxShape3D"], [2, "ConvexPolygonShape3D"], [3, "ConvexPolygonShape3D"], [4, "ConcavePolygonShape3D"],
			[5, "ConcavePolygonShape3D"], [6, "ConvexPolygonShape3D"], [7, "ConcavePolygonShape3D"]]
		and TerrainBuilder.build([bowtie]) == null,
		"terrain: built meshes hold every triangle; bodies per surface and acoustic; exact shape per kind (%s; %s)" % [str(body_surfaces), str(shape_kinds)])
	built.free()


## PBZ-078 (GEN-06): collision matches the visible terrain: downward rays inside every piece hit the
## physics shapes and the render mesh at the same height (2 mm), sideways rays hit walls at the same
## point, and rays through gaps and a concave notch miss both.
func test_terrain_collision() -> void:
	var pieces := _terrain_fixture()
	var terrain := TerrainBuilder.build(pieces)
	add_child(terrain)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := terrain.get_world_3d().direct_space_state
	var meshes: Array[TriangleMesh] = []
	for instance: MeshInstance3D in terrain.get_node("Meshes").get_children():
		meshes.append(instance.mesh.generate_triangle_mesh())
	var mesh_hit := func(from: Vector3, to: Vector3) -> Variant:
		var best: Variant = null
		for tm in meshes:
			var hit: Dictionary = tm.intersect_segment(from, to)
			if not hit.is_empty() and (best == null or from.distance_to(hit.position) < from.distance_to(best)):
				best = hit.position
		return best
	var physics_hit := func(from: Vector3, to: Vector3) -> Variant:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
		return hit.position if not hit.is_empty() else null
	var mismatches: Array = []
	var samples := [0]
	var compare := func(from: Vector3, to: Vector3, expect_hit: bool) -> void:
		var a: Variant = mesh_hit.call(from, to)
		var b: Variant = physics_hit.call(from, to)
		samples[0] += 1
		if expect_hit and (a == null or b == null or (a as Vector3).distance_to(b) > 0.002):
			mismatches.append("%s: mesh %s physics %s" % [from, a, b])
		elif not expect_hit and (a != null or b != null):
			mismatches.append("%s should miss: mesh %s physics %s" % [from, a, b])
	for piece: Dictionary in pieces:
		for local in _terrain_samples(piece):
			var world := TerrainKit.transform_of(piece) * local
			compare.call(Vector3(world.x, 60.0, world.z), Vector3(world.x, -60.0, world.z), true)
	# Walls: sideways into the box and into the concave prism's notch wall; gaps and the notch miss.
	compare.call(Vector3(-10, 0.5, 0.5), Vector3(10, 0.5, 0.5), true)
	compare.call(Vector3(-30, 1.0, -14.0), Vector3(-10, 1.0, -14.0), true)
	var ell_xf := TerrainKit.transform_of(pieces[4])
	compare.call(ell_xf * Vector3(2.0, 1.0, 1.0), ell_xf * Vector3(-2.0, 1.0, 1.0), true)
	var notch := ell_xf * Vector3(1.0, 0.0, 1.0)
	var hole := TerrainKit.transform_of(pieces[7]) * Vector3(0.0137, 0.0, 0.0137)
	for gap: Vector3 in [Vector3(6.5, 0, 7), Vector3(-7, 0, -7), Vector3(20, 0, -8), notch, hole]:
		compare.call(Vector3(gap.x, 60.0, gap.z), Vector3(gap.x, -60.0, gap.z), false)
	check(mismatches.is_empty() and samples[0] > 150, "terrain: collision matches the render mesh in %d rays (%s)" % [samples[0], "; ".join(mismatches.slice(0, 6))])
	terrain.queue_free()
	await get_tree().physics_frame


## Fixture terrain: two boxes (one rotated), a wedge, a convex hexagonal prism, a concave L prism
## (acoustic wall), a bumpy rotated heightfield on ice, a clockwise-ordered square prism and a
## rotated masked heightfield (PBZ-081): a ring of cells around an absent 2 × 2 centre.
func _terrain_fixture() -> Array:
	var K := TerrainKit
	var hexagon: Array = []
	for k in 6:
		hexagon.append(Vector2(cos(k * TAU / 6.0), sin(k * TAU / 6.0)) * 3.0)
	var ell := K.prism(Vector3(14, 0, 14), [Vector2(-3, -3), Vector2(3, -3), Vector2(3, -1), Vector2(-1, -1), Vector2(-1, 3), Vector2(-3, 3)],
		0.0, 2.0, -0.4, "metal", "structure")
	ell["acoustic"] = "wall"
	var heights := PackedFloat64Array()
	for j in 7:
		for i in 9:
			heights.append(2.0 + sin(i * 0.9) * 0.8 + cos(j * 1.3) * 0.6)
	var ring_heights := PackedFloat64Array()
	for j in 7:
		for i in 7:
			ring_heights.append(1.0 + cos(i * 0.7) * 0.5 + sin(j * 1.1) * 0.4)
	var ring_mask := PackedByteArray()
	for j in 6:
		for i in 6:
			ring_mask.append(0 if (i == 2 or i == 3) and (j == 2 or j == 3) else 1)
	return [
		K.box(Vector3(0, 0.5, 0), Vector3(6, 1, 6), 0.0, "concrete", "ground"),
		K.box(Vector3(12, 1, 0), Vector3(4, 2, 8), 0.6, "concrete", "rock"),
		K.wedge(Vector3(24, 1.5, 0), Vector3(4, 3, 6), 0.3, "concrete", "path"),
		K.prism(Vector3(0, 0, 14), hexagon, 0.0, 1.5, 0.2, "metal", "structure"),
		ell,
		K.heightfield(Vector3(30, 0, 16), 8, 6, 1.5, heights, 0.0, 0.25, "ice", "ice"),
		K.prism(Vector3(-14, 0, -14), [Vector2(-2.5, -2), Vector2(-2.5, 2), Vector2(2.5, 2), Vector2(2.5, -2)], 0.0, 2.0, 0.0, "concrete", "ground"),
		K.heightfield(Vector3(-30, 0, 16), 6, 6, 1.5, ring_heights, -1.0, -0.35, "ice", "ice", ring_mask),
	]


## Local sample points (x, z) well inside a piece's top surface, shifted off the exact triangle
## edges (a ray within float error of a shared edge of a rotated concave shape can slip between its
## two triangles in Jolt's ray test: measured, 0 of 475 misses at 0.01 mm from the edge).
func _terrain_samples(piece: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	var inset := 0.2
	var shift := 0.0137
	match str(piece.kind):
		"box", "wedge":
			var h: Vector3 = (piece["size"] as Vector3) * 0.5
			for i in 5:
				for j in 5:
					out.append(Vector3(lerpf(-h.x + inset, h.x - inset, i / 4.0) + shift, 0.0, lerpf(-h.z + inset, h.z - inset, j / 4.0) + shift))
		"prism":
			var ring := PackedVector2Array(piece.points)
			for i in 8:
				for j in 8:
					var p := Vector2(lerpf(-3.0, 3.0, i / 7.0) + shift, lerpf(-3.0, 3.0, j / 7.0) + shift)
					if not Geometry2D.is_point_in_polygon(p, ring):
						continue
					var near := false
					for k in ring.size():
						near = near or p.distance_to(Geometry2D.get_closest_point_to_segment(p, ring[k], ring[(k + 1) % ring.size()])) < inset
					if not near:
						out.append(Vector3(p.x, 0.0, p.y))
		"heightfield":
			var w: float = piece.nx * piece.cell * 0.5
			var d: float = piece.nz * piece.cell * 0.5
			var cell: float = piece.cell
			for i in 7:
				for j in 7:
					var p := Vector3(lerpf(-w + inset, w - inset, i / 6.0) + shift, 0.0, lerpf(-d + inset, d - inset, j / 6.0) + shift)
					if piece.has("mask"):
						# Only points of present cells, away from the cut (absent neighbours' walls).
						var present := true
						for dx: float in [-inset, 0.0, inset]:
							for dz: float in [-inset, 0.0, inset]:
								var ci := floori((p.x + dx + w) / cell)
								var cj := floori((p.z + dz + d) / cell)
								present = present and ci >= 0 and cj >= 0 and ci < int(piece.nx) and cj < int(piece.nz) \
									and (piece.mask as PackedByteArray)[cj * int(piece.nx) + ci] == 1
						if not present:
							continue
					out.append(p)
	return out


## Exact volume of a heightfield piece above its base.
func _heightfield_volume(piece: Dictionary) -> float:
	var nx: int = piece.nx
	var cell: float = piece.cell
	var heights: PackedFloat64Array = piece.heights
	var base: float = piece.base
	var volume := 0.0
	for j in int(piece.nz):
		for i in nx:
			if piece.has("mask") and (piece.mask as PackedByteArray)[j * nx + i] == 0:
				continue
			var h00 := heights[j * (nx + 1) + i] - base
			var h10 := heights[j * (nx + 1) + i + 1] - base
			var h01 := heights[(j + 1) * (nx + 1) + i] - base
			var h11 := heights[(j + 1) * (nx + 1) + i + 1] - base
			volume += cell * cell * 0.5 * ((h00 + h10 + h11) / 3.0 + (h00 + h11 + h01) / 3.0)
	return volume


## PBZ-077 (GEN-02, GEN-06): size classes follow the player-count-weighted table without hard
## limits (rare extremes occur), diameters stay inside their class in configured steps, biomes are
## chosen by their weights independently of size, the fallback is the most likely class with the
## grassland biome, and the tables are validated and part of the generation profile.
func test_gen_selection() -> void:
	var cfg := Balance.active()
	var S := GenSelectionStage
	check(S.size_band(2) == 0 and S.size_band(3) == 1 and S.size_band(4) == 1 and S.size_band(5) == 2 and S.size_band(6) == 2
		and S.size_band(7) == 3 and S.size_band(8) == 3 and S.size_band(1) == 0 and S.size_band(12) == 3
		and S.SIZE_IDS.size() == BalanceIds.SizeClass.size() and S.BIOME_IDS.size() == BalanceIds.Biome.size(),
		"selection: player-count bands 2, 3–4, 5–6, 7–8; one id per size class and biome")
	var selection_only: Array[GenStage] = [GenSelectionStage.new()]
	var gen := ArenaGenerator.create(selection_only)
	var samples := 1500
	var tables: Array = [cfg.size_weights_2, cfg.size_weights_3_4, cfg.size_weights_5_6, cfg.size_weights_7_8]
	var biome_counts := {}
	var biomes_per_class := {}
	var within := true
	var stepped := true
	var deterministic := true
	var report: PackedStringArray = []
	var distribution_ok := true
	for band in 4:
		var players: int = [2, 4, 6, 8][band]
		var counts := {}
		for i in samples:
			var result := gen.generate(GenDescriptor.create(1000003 * (band + 1) + i * 7919, players))
			if not result.ok():
				within = false
				report.append(result.error)
				break
			var size: Dictionary = result.definition["size"]
			var class_index := S.SIZE_IDS.find(size["class"])
			var diameter: float = size["diameter"]
			within = within and class_index >= 0 and diameter >= cfg.size_diameters[class_index] and diameter <= cfg.size_diameters[class_index + 1]
			stepped = stepped and is_equal_approx(snappedf(diameter, cfg.size_diameter_step), diameter)
			counts[size["class"]] = int(counts.get(size["class"], 0)) + 1
			biome_counts[result.definition.biome] = int(biome_counts.get(result.definition.biome, 0)) + 1
			if not biomes_per_class.has(size["class"]):
				biomes_per_class[size["class"]] = {}
			biomes_per_class[size["class"]][result.definition.biome] = true
			if i < 20:
				deterministic = deterministic and gen.generate(GenDescriptor.create(1000003 * (band + 1) + i * 7919, players)).descriptor.equals(result.descriptor)
		var weights: PackedFloat64Array = tables[band]
		var total := 0.0
		for w in weights:
			total += w
		for c in S.SIZE_IDS.size():
			var p := weights[c] / total
			var observed := float(counts.get(S.SIZE_IDS[c], 0)) / samples
			distribution_ok = distribution_ok and absf(observed - p) <= 4.0 * sqrt(p * (1.0 - p) / samples) + 0.005
		report.append("%d players %s" % [players, str(counts)])
	var two_huge := report[0].contains("huge")
	var eight_small := report[3].contains("small")
	var uniform := biome_counts.size() == S.BIOME_IDS.size()
	for biome: String in biome_counts:
		uniform = uniform and absf(float(biome_counts[biome]) / (4 * samples) - 0.2) < 0.03
	var mixed := biomes_per_class.keys().all(func(c: String) -> bool: return (biomes_per_class[c] as Dictionary).size() >= 3)
	check(within and stepped and deterministic and distribution_ok and two_huge and eight_small,
		"selection: size classes follow the weighted table per player count, rare extremes occur, diameters stay in class in steps (%s)" % " · ".join(report))
	check(uniform and mixed, "selection: biomes follow their weights and do not depend on the size class (%s)" % str(biome_counts))
	# Fallback: the most likely class for the player count, its middle diameter, grassland.
	var stages: Array[GenStage] = [GenSelectionStage.new(), GenStage.of("gate", func(ctx: GenContext) -> String: return "" if ctx.fallback else "forced")]
	var fb_gen := ArenaGenerator.create(stages)
	var fallbacks: Array = []
	for players in [2, 4, 6, 8]:
		var fb := fb_gen.generate(GenDescriptor.create(42, players))
		fallbacks.append([fb.status, fb.definition["size"]["class"], fb.definition["size"]["diameter"], fb.definition["biome"]])
	var F := GenResult.Status.FALLBACK
	check(fallbacks == [[F, "small", 45.0, "grassland"], [F, "small", 45.0, "grassland"], [F, "medium", 70.0, "grassland"], [F, "large", 105.0, "grassland"]],
		"selection: the fallback uses the most likely size class (first on a tie), its middle diameter and grassland (%s)" % str(fallbacks))
	# Configuration drives selection and the profile; invalid tables are refused.
	var saved_2 := cfg.size_weights_2
	var saved_biomes := cfg.biome_weights
	var saved_step := cfg.size_diameter_step
	var saved_diameters := cfg.size_diameters
	var digest := GenProfile.current().digest()
	cfg.size_weights_2 = PackedFloat64Array([0.0, 0.0, 0.0, 100.0])
	cfg.biome_weights = PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 1.0])
	var forced_stages: Array[GenStage] = [GenSelectionStage.new()]
	var forced := ArenaGenerator.create(forced_stages)
	var all_forced := true
	for i in 30:
		var r := forced.generate(GenDescriptor.create(i, 2))
		all_forced = all_forced and r.definition["size"]["class"] == "huge" and r.definition["biome"] == "cloud"
	var forced_digest := GenProfile.current().digest()
	cfg.size_diameter_step = 2.0
	var step_digest := GenProfile.current().digest()
	cfg.size_weights_2 = PackedFloat64Array([1.0, 1.0, 1.0])
	cfg.biome_weights = PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0])
	cfg.size_diameters = PackedFloat64Array([35.0, 55.0, 50.0, 125.0, 180.0])
	var errors := cfg.validate()
	cfg.size_weights_2 = saved_2
	cfg.biome_weights = saved_biomes
	cfg.size_diameter_step = saved_step
	cfg.size_diameters = saved_diameters
	var joined := " | ".join(errors)
	check(all_forced and forced_digest != digest and step_digest != forced_digest and GenProfile.current().digest() == digest
		and joined.contains("size_weights_2 needs one weight") and joined.contains("biome_weights must have a positive total")
		and joined.contains("size_diameters must be positive and strictly ascending") and cfg.validate().is_empty(),
		"selection: the configured weights decide, belong to the generation profile and are validated (%s)" % joined)


## PBZ-076 (GEN-04): the generation pipeline: stages in order on fresh contexts, deterministic
## retries with recorded rejections, the fallback from the same seed after exhaustion, a clean FAILED
## result when the fallback fails too, bounded work, refused requests, and reproduction of a resolved
## descriptor with its signature checked.
func test_gen_stages() -> void:
	var d := GenDescriptor.create(777, 4)
	var stage_list := func(bodies: Array) -> Array[GenStage]:
		var list: Array[GenStage] = []
		for i in bodies.size():
			list.append(GenStage.of("s%d" % i, bodies[i]))
		return list
	# Stages run in order; the accepted definition is signed and the descriptor resolved.
	var order := func(ctx: GenContext) -> String:
		ctx.definition["order"] = [ctx.stage]
		ctx.definition["size"] = ctx.rng("size").range_int(1, 4)
		return ""
	var second := func(ctx: GenContext) -> String:
		(ctx.definition["order"] as Array).append(ctx.stage)
		ctx.note("second ran")
		return ""
	var ok := ArenaGenerator.create(stage_list.call([order, second])).generate(d)
	check(ok.status == GenResult.Status.GENERATED and ok.definition.order == ["s0", "s1"] and ok.descriptor.attempt == 0 and not ok.descriptor.fallback
		and ok.descriptor.is_resolved() and ok.descriptor.signature == CanonicalWriter.signature_of(ok.definition)
		and ok.descriptor.request_bytes() == d.request_bytes() and ok.rejections.is_empty() and ok.stage_runs == 2
		and ok.stream_draws == {"size": 1} and ok.notes == PackedStringArray(["second ran"]) and ok.describe().contains("candidate 0"),
		"pipeline: stages run in order; the definition is signed; the descriptor resolves to candidate 0")
	# Deterministic retries: a stage rejects candidates by its stream; rejected work never leaks.
	var picky := func(ctx: GenContext) -> String:
		ctx.definition["junk%d" % ctx.attempt] = true
		var roll := ctx.rng("topology").range_int(0, 3)
		if roll != 0 and not ctx.fallback:
			return "roll %d" % roll
		ctx.definition["roll"] = roll
		return ""
	var gen := ArenaGenerator.create(stage_list.call([picky]))
	var first := gen.generate(d)
	var again := gen.generate(d)
	var accepted := first.descriptor.attempt
	var leaked := first.definition.keys().filter(func(k: String) -> bool: return k.begins_with("junk") and k != "junk%d" % (0 if first.descriptor.fallback else accepted))
	var expected_rejections := 0
	for i in gen.attempts:
		if GenStreams.for_attempt(d, i).stream("topology").range_int(0, 3) == 0:
			break
		expected_rejections += 1
	check(first.ok() and again.descriptor.equals(first.descriptor) and again.definition == first.definition and first.rejection_lines() == again.rejection_lines()
		and first.rejections.size() == expected_rejections and (first.status == GenResult.Status.FALLBACK or accepted == expected_rejections) and leaked.is_empty()
		and first.rejections.all(func(r: Dictionary) -> bool: return r.stage == "s0" and str(r.reason).begins_with("roll ")),
		"pipeline: retries are deterministic, recorded with stage and reason, and rejected candidates leave nothing behind (%s)" % ", ".join(first.rejection_lines()))
	# Forced exhaustion: the fallback from the same seed, announced as such.
	var only_fallback := func(ctx: GenContext) -> String:
		if not ctx.fallback:
			return "forced rejection"
		ctx.definition["fallback"] = true
		return ""
	var fb_gen := ArenaGenerator.create(stage_list.call([only_fallback]))
	var fb := fb_gen.generate(d)
	check(fb.status == GenResult.Status.FALLBACK and fb.descriptor.fallback and fb.descriptor.attempt == fb_gen.attempts and fb.descriptor.is_resolved()
		and fb.rejections.size() == fb_gen.attempts and fb_gen.attempts == Balance.active().generation_attempts and fb.descriptor.seed_value == 777
		and fb.describe().begins_with("fallback") and GenResult.FALLBACK_NOTICE != "" and GenDescriptor.from_token(fb.descriptor.to_token()).equals(fb.descriptor),
		"pipeline: forced exhaustion uses the fallback of the same seed after the configured attempts; its resolved descriptor round-trips")
	# Total failure: every candidate and the fallback rejected: FAILED, nothing built, no substitution.
	var never := func(_ctx: GenContext) -> String: return "never valid"
	var failed := ArenaGenerator.create(stage_list.call([never])).generate(d)
	check(failed.status == GenResult.Status.FAILED and not failed.ok() and failed.definition.is_empty() and not failed.descriptor.is_resolved()
		and failed.descriptor.seed_value == 777 and failed.rejections.size() == Balance.active().generation_attempts + 1 and failed.rejections[-1].fallback
		and failed.error.contains("fallback") and failed.error.contains("never valid") and failed.describe().begins_with("failed"),
		"pipeline: when the fallback fails too the result is FAILED with every rejection and the same seed")
	# Bounded work: a runaway stage stops at the budget; an unencodable or empty definition rejects.
	var loops := [0]
	var runaway := func(ctx: GenContext) -> String:
		while ctx.work():
			loops[0] += 1
		return "budget"
	var greedy := func(ctx: GenContext) -> String:
		ctx.work(ctx.work_budget + 1)
		ctx.definition["x"] = 1
		return ""
	var unencodable := func(ctx: GenContext) -> String:
		ctx.definition["node"] = Node
		return ""
	var budget_cfg := Balance.active()
	var saved_budget := budget_cfg.generation_work_budget
	budget_cfg.generation_work_budget = 500
	var small_d := GenDescriptor.create(777, 4)
	var bounded := ArenaGenerator.create(stage_list.call([runaway])).generate(small_d)
	var greedy_result := ArenaGenerator.create(stage_list.call([greedy])).generate(small_d)
	budget_cfg.generation_work_budget = saved_budget
	var unencodable_result := ArenaGenerator.create(stage_list.call([unencodable])).generate(d)
	var empty_result := ArenaGenerator.create(stage_list.call([func(_ctx: GenContext) -> String: return ""])).generate(d)
	check(bounded.status == GenResult.Status.FAILED and loops[0] == 500 * (Balance.active().generation_attempts + 1) and bounded.work_spent >= loops[0]
		and greedy_result.status == GenResult.Status.FAILED and greedy_result.rejections[0].reason.contains("work budget")
		and unencodable_result.rejections[0].reason.contains("cannot be encoded") and unencodable_result.rejections[0].stage == "finalize"
		and empty_result.rejections[0].reason.contains("empty"),
		"pipeline: work is bounded per candidate; over-budget, unencodable and empty definitions reject")
	# Requests that cannot be honoured fail at once, without running stages.
	var counted := [0]
	var counter := func(ctx: GenContext) -> String:
		counted[0] += 1
		ctx.definition["n"] = 1
		return ""
	var counting := ArenaGenerator.create(stage_list.call([counter]))
	var bad_players := d.copy()
	bad_players.players = 9
	var newer := d.copy()
	newer.version = GenDescriptor.CURRENT_VERSION + 1
	var other_profile := d.copy()
	other_profile.profile_digest = PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1])
	var refused := [counting.generate(bad_players), counting.generate(newer), counting.generate(other_profile), counting.generate(null)]
	check(counted[0] == 0 and refused.all(func(r: GenResult) -> bool: return r.status == GenResult.Status.FAILED and r.error != "" and r.rejections.is_empty())
		and refused[1].error.contains("version") and refused[2].error.contains("settings"),
		"pipeline: invalid, other-version and other-settings requests fail without generating")
	# Reproduction: the recorded candidate only, with its signature checked.
	counted[0] = 0
	var made := ArenaGenerator.create(stage_list.call([picky, counter])).generate(d)
	var runs_before: int = counted[0]
	var rebuilt := ArenaGenerator.create(stage_list.call([picky, counter])).reproduce(made.descriptor)
	var runs_after: int = counted[0]
	var fb_rebuilt := fb_gen.reproduce(fb.descriptor)
	var tampered := made.descriptor.resolved(made.descriptor.attempt, made.descriptor.fallback, CanonicalWriter.digest("other".to_utf8_buffer()))
	var mismatch := ArenaGenerator.create(stage_list.call([picky, counter])).reproduce(tampered)
	var unresolved := counting.reproduce(d)
	check(rebuilt.ok() and rebuilt.descriptor.equals(made.descriptor) and rebuilt.definition == made.definition and rebuilt.rejections.is_empty()
		and runs_after == runs_before + 1 and fb_rebuilt.status == GenResult.Status.FALLBACK and fb_rebuilt.definition == fb.definition
		and mismatch.status == GenResult.Status.FAILED and mismatch.error.contains("signature mismatch") and mismatch.definition.is_empty()
		and unresolved.status == GenResult.Status.FAILED and unresolved.error.contains("no generated arena"),
		"pipeline: reproduce() rebuilds only the recorded candidate or fallback and refuses a signature mismatch")
	# The configured attempts and budget come from the generation profile.
	var cfg := Balance.active()
	var saved := cfg.generation_attempts
	cfg.generation_attempts = 3
	var short_gen := ArenaGenerator.create(stage_list.call([only_fallback]))
	var short := short_gen.generate(GenDescriptor.create(777, 4))
	var stale := short_gen.generate(d)
	cfg.generation_attempts = saved
	check(short_gen.attempts == 3 and short.status == GenResult.Status.FALLBACK and short.rejections.size() == 3 and short.descriptor.attempt == 3
		and stale.status == GenResult.Status.FAILED and stale.error.contains("settings") and ArenaGenerator.standard().attempts == saved
		and ArenaGenerator.standard().work_budget == cfg.generation_work_budget,
		"pipeline: attempts and work budget come from the generation profile; a request of another profile is refused")


## PBZ-075 (GEN-01): portable named random streams (xoshiro128** reference vectors; known-answer
## values computed by an independent implementation, so the same in every process), independence of
## streams, attempts and the fallback, bounded unbiased ranges, weights, shuffles and forks, stable
## orderings, and no global RNG, engine hash or clock in generation code.
func test_gen_streams() -> void:
	var reference := GenRandom.from_state([1, 2, 3, 4])
	var ref_values: Array[int] = []
	for i in 6:
		ref_values.append(reference.next_u32())
	check(ref_values == [11520, 0, 5927040, 70819200, 2031721883, 1637235492], "streams: xoshiro128** reference vectors (%s)" % str(ref_values))
	var d := GenDescriptor.new()
	d.seed_value = 123456789
	d.players = 4
	d.profile_id = "standard"
	d.profile_digest = PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])
	var first := func(streams: GenStreams, stream_name: String, count: int) -> Array[int]:
		var values: Array[int] = []
		for i in count:
			values.append(streams.stream(stream_name).next_u32())
		return values
	var s0 := GenStreams.for_attempt(d, 0)
	var size0: Array[int] = first.call(s0, "size", 4)
	var loot0: Array[int] = first.call(s0, "loot", 4)
	var size1: Array[int] = first.call(GenStreams.for_attempt(d, 1), "size", 4)
	var size_fb: Array[int] = first.call(GenStreams.for_attempt(d, 0, true), "size", 4)
	var spawns := GenStreams.for_attempt(d, 0).stream("spawns")
	var dice: Array[int] = []
	for i in 8:
		dice.append(spawns.range_int(1, 6))
	var biome_float := GenStreams.for_attempt(d, 0).stream("biome").next_float()
	var forked := GenStreams.for_attempt(d, 0).stream("structures").fork("tile 3")
	var fork_values: Array[int] = [forked.next_u32(), forked.next_u32()]
	var deck: Array = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
	GenStreams.for_attempt(d, 0).stream("decoration").shuffle(deck)
	check(size0 == [1321991855, 2189142352, 3872840088, 2969739894] and loot0 == [655248907, 1739873905, 2873512908, 3630787476]
		and size1 == [2315609422, 785113576, 1625359090, 905455081] and size_fb == [1573136222, 3754342753, 3420399191, 1753114428]
		and dice == [3, 3, 6, 2, 1, 2, 5, 3] and absf(biome_float - 0.8855737281367876) < 1e-15 and fork_values == [3714477468, 947718018]
		and deck == [3, 8, 1, 2, 4, 9, 6, 5, 7, 0],
		"streams: known-answer values per stream, attempt and fallback (independent implementation; the same in every process, GEN-01)")
	# Independence: another stream's draws, creation order and the global RNG change nothing.
	var busy := GenStreams.for_attempt(d, 0)
	seed(99)
	for i in 50:
		busy.stream("biome").next_u32()
		busy.stream("hazards").range_int(0, 1000)
		randi()
	var size_after: Array[int] = first.call(busy, "size", 4)
	var other := d.copy()
	other.seed_value = 123456790
	var other_players := d.copy()
	other_players.players = 5
	var resolved_same: Array[int] = first.call(GenStreams.for_attempt(d.resolved(3, false, PackedByteArray([7])), 0), "size", 4)
	check(size_after == size0 and resolved_same == size0 and first.call(GenStreams.for_attempt(other, 0), "size", 4) != size0
		and first.call(GenStreams.for_attempt(other_players, 0), "size", 4) != size0 and loot0 != size0 and size1 != size0 and size_fb != size0,
		"streams: independent of other streams' draws, creation order, the global RNG and the resolution; seed, players, attempt and fallback change them")
	# Ranges, floats, weights, picks and shuffles.
	var r := GenStreams.for_attempt(d, 2).stream("topology")
	var buckets := [0, 0, 0, 0, 0, 0]
	var in_range := true
	for i in 6000:
		var v := r.range_int(10, 15)
		in_range = in_range and v >= 10 and v <= 15
		buckets[clampi(v - 10, 0, 5)] += 1
	var floats_ok := true
	for i in 2000:
		var f := r.next_float()
		var g := r.range_float(-2.0, 3.0)
		floats_ok = floats_ok and f >= 0.0 and f < 1.0 and g >= -2.0 and g < 3.0
	check(in_range and buckets.all(func(count: int) -> bool: return count > 850 and count < 1150) and floats_ok and r.range_int(5, 5) == 5
		and r.range_int(0, 0xFFFFFFFF) >= 0, "streams: inclusive unbiased integer ranges; floats in [0, 1) and in range (%s)" % str(buckets))
	var picks := [0, 0, 0, 0]
	for i in 4000:
		var w := r.weighted_index([1.0, 0.0, 3.0, -2.0])
		picks[clampi(w, 0, 3)] += 1
	var before := r.draws
	var none := r.weighted_index([0.0, -1.0, NAN])
	var none_draws := r.draws - before
	var perm := range(20)
	r.shuffle(perm)
	var sorted_perm := perm.duplicate()
	sorted_perm.sort()
	check(picks[1] == 0 and picks[3] == 0 and picks[0] > 850 and picks[0] < 1150 and none == -1 and none_draws == 2
		and r.weighted_index([]) == -1 and sorted_perm == range(20) and perm != range(20) and r.pick([]) == null and r.pick(["only"]) == "only",
		"streams: weights (zero, negative and NaN never chosen; one float per call), shuffles are permutations, picks (%s)" % str(picks))
	# Forks: deterministic, labelled, independent of the parent's position.
	var parent := GenStreams.for_attempt(d, 0).stream("structures")
	var fork_a := parent.fork("tile 3")
	for i in 7:
		parent.next_u32()
	var fork_b := parent.fork("tile 3")
	var fork_c := parent.fork("tile 4")
	check(fork_a.next_u32() == fork_b.next_u32() and fork_c.next_u32() != fork_values[0] and parent.draws == 7,
		"streams: forks depend only on the stream key and label, never consume the parent")
	check(s0.draw_counts() == {"size": 4, "loot": 4} and s0.describe().contains("candidate 0") and s0.describe().contains("loot 4")
		and GenStreams.for_attempt(d, 0, true).describe().begins_with("fallback") and GenStreams.NAMES.size() == 16 and GenStreams.NAMES.has("pads") and GenStreams.NAMES.has("platforms")
		and GenStreams.NAMES.has("collapses") and GenStreams.NAMES.has("portals"),
		"streams: draw counts and description for diagnostics")
	# Stable orderings.
	var keys_a := {"b": 1, 3: 2, "a": 3, Vector3(1, 0, 0): 4}
	var keys_b := {Vector3(1, 0, 0): 4, "a": 3, 3: 2, "b": 1}
	var people := [{"n": "x", "k": 2}, {"n": "y", "k": 1}, {"n": "z", "k": 2}, {"n": "w", "k": 1}]
	var by_k := GenOrder.stable_sorted(people, func(p: Dictionary, q: Dictionary) -> bool: return p.k < q.k)
	var names := by_k.map(func(p: Dictionary) -> String: return p.n)
	var points := [Vector3(1, 0, 0), Vector3(0, 5, 0), Vector3(0, 5, -1), Vector3(1.0000001, 0, 0)]
	var ordered := GenOrder.stable_sorted(points, GenOrder.vector_less)
	check(GenOrder.sorted_keys(keys_a) == GenOrder.sorted_keys(keys_b) and GenOrder.sorted_keys(keys_a).size() == 4 and names == ["y", "w", "x", "z"]
		and ordered[0] == Vector3(0, 5, -1) and ordered[1] == Vector3(0, 5, 0) and ordered[2] == Vector3(1, 0, 0) and ordered[3] == Vector3(1.0000001, 0, 0)
		and not GenOrder.vector_less(Vector3(1, 0, 0), Vector3(1.0000001, 0, 0)),
		"order: canonical dictionary keys whatever the insertion order; stable sorts keep ties in place; positions compared in millimetres")
	# No global RNG, engine hash, unstable shuffle or clock in generation code.
	var forbidden := RegEx.create_from_string("\\b(randi|randf|randi_range|randf_range|randfn|randomize|seed|hash|rand_from_seed)\\(|RandomNumberGenerator|\\.shuffle\\(\\)|\\.pick_random\\(|\\.hash\\(|Time\\.|OS\\.get_ticks|get_instance_id\\(|Engine\\.get_(process|physics)_frames")
	var offenders: PackedStringArray = []
	for path in _gd_files(["res://game/generation"]):
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var code := lines[i].get_slice("#", 0)
			if forbidden.search(code) != null:
				offenders.append("%s:%d" % [path.get_file(), i + 1])
	check(offenders.is_empty(), "streams: generation code uses no global RNG, engine hash, unstable shuffle or clock (%s)" % ", ".join(offenders))


## PBZ-074 (GEN-01, GEN-03): canonical encoding and signatures (order-independent dictionaries,
## quantized floats, tagged types, refused runtime values, SHA-256 known answers), the generation
## descriptor's byte form and portable token (round trips, known-answer token: the same bytes in
## every process, damaged and malformed input refused), seeds for people, profile digest and
## compatibility (exact only with the same version, profile and enough spawns).
func test_gen_descriptor() -> void:
	var W := CanonicalWriter
	var D := GenDescriptor
	check(W.digest("abc".to_utf8_buffer(), 32).hex_encode() == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
		"canonical: SHA-256 known answer")
	var ka := {"k": [1, 2.5, "x", Vector3(1, 2, 3)], "b": true, 7: PackedVector3Array([Vector3(0.5, -1, 2)])}
	var reordered := {7: PackedVector3Array([Vector3(0.5, -1, 2)]), "b": true, "k": [1, 2.5, "x", Vector3(1, 2, 3)]}
	check(W.signature_of(ka).hex_encode() == "d676f049c27f3db141e53391b209e723" and W.signature_of(reordered) == W.signature_of(ka),
		"canonical: known-answer signature; dictionary insertion order does not matter")
	check(W.signature_of({p = Vector3(1.0000001, 0, 0)}) == W.signature_of({p = Vector3(1, 0, 0)})
		and W.signature_of({p = Vector3(1.002, 0, 0)}) != W.signature_of({p = Vector3(1, 0, 0)})
		and W.signature_of(1) != W.signature_of(1.0) and W.signature_of("1") != W.signature_of(1) and W.signature_of([1, 2]) != W.signature_of([2, 1]),
		"canonical: floats quantized to millimetres; types and array order distinguished")
	check(W.signature_of({x = INF}).is_empty() and W.signature_of([Node]).is_empty() and W.signature_of({f = func() -> void: pass}).is_empty(),
		"canonical: non-finite numbers, objects and callables are refused (no signature)")
	var ints := [0, 1, -1, 63, 64, 127, 128, 300, -300, 1 << 40, -(1 << 40), 0x7FFFFFFFFFFFFFFF, -0x7FFFFFFFFFFFFFFF - 1]
	var w := W.new()
	for v: int in ints:
		w.put_int(v)
		w.put_u64(v)
	var r := CanonicalReader.new(w.bytes())
	var round_trip := true
	for v: int in ints:
		round_trip = round_trip and r.get_int() == v and r.get_u64() == v
	var bad := CanonicalReader.new(PackedByteArray([0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01]))
	bad.get_uint()
	var short := CanonicalReader.new(PackedByteArray([5, 1]))
	short.get_bytes(64)
	check(round_trip and r.at_end() and not r.failed and bad.failed and short.failed, "canonical: integers round-trip; over-long and truncated input fails")
	# The descriptor.
	var d := D.new()
	d.seed_value = 123456789
	d.players = 4
	d.profile_id = "standard"
	d.profile_digest = PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])
	var token := d.to_token()
	var arena_sig := W.digest("arena".to_utf8_buffer())
	var resolved := d.resolved(2, false, arena_sig)
	check(d.to_bytes().hex_encode() == "010100000000075bcd1504087374616e6461726408010203040506070800000000"
		and token == "PBZ-040G0000003NQK8N0G476X31DSJ62WK4100G40R40M30E20000000QG1KF3G"
		and resolved.to_token() == "PBZ-040G0000003NQK8N0G476X31DSJ62WK4100G40R40M30E2000C010NSE67TNPTP1P4ZXBXB6BN2BXWFXE2318"
		and d.request_id() == "457c5b21", "descriptor: known-answer bytes and tokens (the same in every process, GEN-01)")
	var back := D.from_token(token)
	var resolved_back := D.from_token(resolved.to_token())
	var spaced := D.from_token("  pbz-" + token.substr(4).to_lower().insert(10, " ").insert(20, "-") + " ")
	check(back != null and back.equals(d) and not back.is_resolved() and resolved_back != null and resolved_back.equals(resolved) and resolved_back.is_resolved()
		and resolved_back.attempt == 2 and resolved_back.signature == arena_sig and resolved.request_bytes() == d.request_bytes()
		and spaced != null and spaced.equals(d) and D.from_bytes(resolved.to_bytes()).equals(resolved) and D.from_bytes(d.to_bytes()).equals(d),
		"descriptor: bytes and tokens round-trip (case, spaces and hyphens ignored); resolution does not change the request")
	var mistyped := token.substr(0, 20) + ("0" if token[20] != "0" else "1") + token.substr(21)
	var bad_players := d.copy()
	bad_players.players = 9
	var bad_override := d.copy()
	bad_override.overrides = {"gravity": 3}
	var refusals := [D.token_error(mistyped), D.token_error(token.substr(0, 30)), D.token_error("XYZ-" + token.substr(4)), D.token_error("PBZ-" + "Z".repeat(300)),
		D.token_error(""), D.token_error("PBZ-U00000"), D.decode_error(bad_players.to_bytes()), D.decode_error(bad_override.to_bytes()),
		D.decode_error(d.to_bytes() + PackedByteArray([0])), D.decode_error(PackedByteArray([2, 1])), D.decode_error("text")]
	check(refusals.all(func(e: String) -> bool: return e != "") and D.from_token(mistyped) == null and refusals[0].contains("checksum"),
		"descriptor: damaged, truncated, foreign, over-long, malformed and unsupported input refused (%s)" % str(refusals))
	# Seeds for people.
	check(D.seed_text(123456789) == "0000-0007-BF6HA" and D.seed_text(0) == "0000-0000-00000" and D.seed_text(D.SEED_MAX) == "FZZZ-ZZZZ-ZZZZY"
		and D.parse_seed("0000-0007-BF6HA") == 123456789 and D.parse_seed("0000 0007 bf6ha") == 123456789 and D.parse_seed("FZZZ-ZZZZ-ZZZZY") == D.SEED_MAX
		and D.parse_seed("123456789") == 123456789 and D.parse_seed("0") == 0 and D.parse_seed("9223372036854775807") == D.SEED_MAX
		and D.parse_seed("9223372036854775808") == -1 and D.parse_seed("G000-0000-00000") == -1 and D.parse_seed("") == -1
		and D.parse_seed("x".repeat(65)) == -1 and D.parse_seed("Banana") == 1248839001710866796 and D.parse_seed("  banana ") == D.parse_seed("BANANA"),
		"seeds: 13-character codes, decimal numbers and phrases (hashed, case-insensitive); out-of-range input refused")
	var r1 := D.random_seed()
	var r2 := D.random_seed()
	check(r1 >= 0 and r2 >= 0 and r1 != r2, "seeds: random seeds in range")
	# Profile and compatibility.
	var profile := GenProfile.current()
	var current := D.create(42, 3)
	var newer := current.copy()
	newer.version = D.CURRENT_VERSION + 1
	var other_profile := current.copy()
	other_profile.profile_digest = PackedByteArray([9, 9, 9, 9, 9, 9, 9, 9])
	var cfg := Balance.active()
	var attempts := cfg.generation_attempts
	cfg.generation_attempts = attempts + 1
	var changed_digest := GenProfile.current().digest()
	cfg.generation_attempts = attempts
	check(profile.digest().size() == GenProfile.DIGEST_BYTES and profile.digest() == GenProfile.current().digest() and changed_digest != profile.digest()
		and current.profile_digest == profile.digest() and current.compatibility(3) == D.Compat.EXACT and current.compatibility(4, 4) == D.Compat.EXACT
		and current.compatibility(5, 4) == D.Compat.ROSTER_EXCEEDS and newer.compatibility(3) == D.Compat.VERSION_DIFFERS
		and other_profile.compatibility(3) == D.Compat.PARAMETERS_DIFFER and D.from_token(newer.to_token()) != null,
		"descriptor: exact reproduction only with the same generator version, profile and enough spawns; a newer version still decodes (GEN-03)")
	check(D.create(-5, 12).seed_value >= 0 and D.create(-5, 12).players == D.MAX_PLAYERS and D.create(1, 0).players == D.MIN_PLAYERS
		and resolved.describe().contains("0000-0007-BF6HA") and resolved.describe().contains("candidate 2"),
		"descriptor: requests clamp to valid ranges; a readable description")


## PBZ-073: the Tab panel's Team column: each row shows the player's team; your own row's menu is
## enabled (manual selection), another player's only for the host; the menu lists every team with
## the current one disabled; nothing is offered while the match starts or loads.
func test_team_menu() -> void:
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var me := Session.local_user_id()
	Session.roster.clear()
	Session.roster[me] = {user_id = me, name = "Me", order = 0, host = false, peer_id = 2}
	Session.roster["ub"] = {user_id = "ub", name = "Other", order = 1, host = true, peer_id = 1}
	Groups.config.teams_enabled = true
	Groups.teams = {me: 0, "ub": 1}
	Session.is_host = false
	Session.state = Session.State.ACTIVE
	var panel := PlayerManagementPanel.new()
	add_child(panel)
	var mine := panel._rows.get(me, {}).get("team") as MenuButton
	var other := panel._rows.get("ub", {}).get("team") as MenuButton
	var built := mine != null and other != null
	check(built and mine.text == Groups.team_name(0) and not mine.disabled and other.text == Groups.team_name(1) and other.disabled
		and other.tooltip_text != "", "team menu: each row shows its team; your own row switches, another's only for the host")
	if built:
		Session.is_host = true
		panel._update()
		var host_can := not other.disabled
		panel._fill_teams(other, "ub")
		var popup := other.get_popup()
		var listed := popup.item_count == Groups.config.team_count and popup.is_item_disabled(popup.get_item_index(1)) and not popup.is_item_disabled(popup.get_item_index(0))
		Session.state = Session.State.STARTING
		panel._update()
		check(host_can and listed and mine.disabled and other.disabled and mine.tooltip_text == Groups.SWITCH_NOT_NOW,
			"team menu: the host may move another player; every team listed, the current one disabled; nothing while the match starts")
	panel.free()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-123 (NET-13): controller administration in Painting Ball Z. With voice retired the Tab panel
## shows no voice column, volume, mute or Mute for All; what it offers the host in a match (both Team
## menus, Vote Kick, the Host menu with Make Host and Kick, Restart Match, Return Everyone to Lobby,
## Close) is reachable through the focus chain that keyboard and controller navigation follow.
func test_management_controller() -> void:
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var me := Session.local_user_id()
	Session.roster.clear()
	Session.roster[me] = {user_id = me, name = "Me", order = 0, host = true, peer_id = 1}
	Session.roster["ub"] = {user_id = "ub", name = "Other", order = 1, host = false, peer_id = 2}
	Session.roster["uc"] = {user_id = "uc", name = "Third", order = 2, host = false, peer_id = 3}
	Groups.config.teams_enabled = true
	Groups.teams = {me: 0, "ub": 1, "uc": 1}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	var panel := PlayerManagementPanel.new()
	add_child(panel)
	panel._update()
	var row: Dictionary = panel._rows.get("ub", {})
	var own: Dictionary = panel._rows.get(me, {})
	var host_menu := row.get("host_menu") as MenuButton
	var items := PackedStringArray()
	if host_menu != null:
		for i in host_menu.get_popup().item_count:
			items.append(host_menu.get_popup().get_item_text(i))
	# No microphone prompt can appear: App._ask_voice_consent needs Voice.available() (a transport).
	var no_voice := not Product.voice_enabled() and not Voice.available() and panel._rows.values().all(func(w: Dictionary) -> bool: return not w.has("voice") and not w.has("mute"))
	check(no_voice and not items.has("Mute for All") and items.has("Make Host") and items.has("Kick"),
		"controller administration: no voice transport (no microphone prompt), voice column, volume, mute or Mute for All; the host menu offers Make Host and Kick (%s)" % ", ".join(items))
	# The focus chain from Close (where the panel puts the focus), as Tab and the controller follow it.
	var wanted := {close = panel._close_button, own_team = own.get("team"), other_team = row.get("team"), vote = row.get("vote"), host_menu = host_menu,
		restart = panel._restart, to_lobby = panel._to_lobby}
	var seen := {}
	var current: Control = panel._close_button
	for i in 128:
		if current == null or seen.has(current):
			break
		seen[current] = true
		current = current.find_next_valid_focus()
	var missing := PackedStringArray()
	for key: String in wanted:
		var control := wanted[key] as Control
		if control == null or not seen.has(control) or control.focus_mode != Control.FOCUS_ALL:
			missing.append(key)
	check(missing.is_empty() and not (row.get("team") as MenuButton).disabled,
		"controller administration: every control of the panel is in the focus chain (%d stops; missing: %s)" % [seen.size(), ", ".join(missing)])
	panel.free()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-073 (NET-08, NET-09, ECO-06): a team switch in a running match through the host: refused
## while the match starts or loads, for parties and colours, for a full or unknown team and twice
## within the interval; accepted, it changes only the relationship: chains on a new teammate end
## (both ways) while chains on players who stay opponents are kept; the old team keeps its points
## and later points go to the new team (fighter points per team at event time); wallet, build, aura,
## life and the ready flag stay; clients see `team_switched` from the host's state.
func test_team_switch() -> void:
	var O := Groups.Op
	var E := BalanceIds.ScoreEvent
	var U := BalanceIds.Upgrade
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var saved_capacities := Groups.config.team_capacities.duplicate()
	var saved_phase := MatchPhases.machine.phase
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0, ready = true}
	Session.is_host = true
	Groups.config.teams_enabled = true
	Groups.teams = {"ua": 0, "ub": 1, "uc": 1}
	Groups._last_switch.clear()
	var stats_before: Dictionary = Groups.stats.duplicate()
	Session.state = Session.State.STARTING
	var while_starting := Groups._host_request("ub", O.SET_TEAM, 0, null)
	Session.state = Session.State.ACTIVE
	var party := Groups._host_request("ub", O.CREATE_PARTY, null, null)
	var colour := Groups._host_request("ub", O.SET_COLOR, 3, null)
	var unknown := Groups._host_request("ub", O.SET_TEAM, Groups.config.team_count, null)
	var no_team := Groups._host_request("ub", O.SET_TEAM, -1, null)
	check(while_starting == Groups.SWITCH_NOT_NOW and party == Groups.MATCH_PARTIES_ONLY_LOBBY and colour == Groups.MATCH_PARTIES_ONLY_LOBBY
		and unknown != "" and no_team != "" and Groups.team_of("ub") == 1 and int(Groups.stats.switch_refused) - int(stats_before.switch_refused) == 3,
		"team switch: refused while the match starts, for parties and colours, for an unknown or no team")
	GameState.ids.reset()
	GameState.ids.begin_round(true)
	ScoreLedger._reset_state()
	ScoreLedger._host_sync_round()
	Economy._reset_state()
	Builds.reset()
	Auras._reset_state()
	Combat._reset()
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	Economy.host_credit("ub", 300)
	Builds.set_levels("ub", {U.MOVE_SPEED: 2})
	Auras._apply_units({"ub": 40}, false)
	var life := GameState.host_begin_life("ub")
	Combat.chains.enemy_hit("ua", "ub")
	Combat.chains.enemy_hit("ua", "ub")
	Combat.chains.enemy_hit("ub", "ua")
	Combat.chains.enemy_hit("uc", "ua")
	var hit := func(actor: String, victim: String) -> bool:
		return ScoreLedger.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = actor, victim = victim,
			parts = {E.HIT: 4}, points = 4})
	var before_switch: bool = hit.call("ub", "ua")
	var switched: Array = []
	Groups.team_switched.connect(func(user: String, previous: int, team: int) -> void: switched.append([user, previous, team]), CONNECT_ONE_SHOT)
	var invalidated_before: int = Combat.stats.chains_invalidated
	var accepted := Groups._host_request("ub", O.SET_TEAM, 0, null)
	var after_switch: bool = hit.call("ub", "uc")
	check(accepted == "" and Groups.team_of("ub") == 0 and Groups.are_teammates("ua", "ub") and not Groups.are_teammates("ub", "uc")
		and switched == [["ub", 1, 0]] and int(Groups.stats.match_switches) - int(stats_before.match_switches) == 1 and bool(Session.roster.ub.ready),
		"team switch: accepted in the running match; the player stays ready (no lobby unready)")
	check(Combat.chains.chain_of("ua").is_empty() and Combat.chains.chain_of("ub").is_empty() and int(Combat.chains.chain_of("uc").get("hits", 0)) == 1
		and int(Combat.stats.chains_invalidated) - invalidated_before == 2 and Combat.is_enemy("uc", "ua") and not Combat.is_enemy("ua", "ub"),
		"team switch: chains between new teammates end both ways; a chain on a player who stays an opponent is kept (NET-08)")
	check(before_switch and after_switch and ScoreLedger.team_points(1) == 4 and ScoreLedger.team_points(0) == 4 and ScoreLedger.points("ub") == 8
		and Economy.fighter_points.get("ub", {}) == {1: 4, 0: 4},
		"team switch: the old team keeps the points earned before; later points count for the new team; fighter points per team at event time (ECO-06)")
	check(Economy.money("ub") == 300 and Builds.level_of("ub", U.MOVE_SPEED) == 2 and Auras.units_of("ub") == 40 and GameState.life_of("ub") == life
		and Economy.audit(), "team switch: wallet, build, aura and life unchanged (no refill, respawn or reset)")
	var team_hit: bool = hit.call("ua", "uc")
	var settled := ScoreLedger.host_settle_round(GameState.round_id())
	check(team_hit and settled and ScoreLedger.round_winners().has("ua") and ScoreLedger.round_winners().has("ub") and not ScoreLedger.round_winners().has("uc"),
		"team switch: the round's win goes to the winning team's members at the round's end, the switched player included (%s)" % str(ScoreLedger.round_winners()))
	var again := Groups._host_request("ub", O.SET_TEAM, 1, null)
	Groups._last_switch["ub"] = Time.get_ticks_msec() - Groups.MATCH_SWITCH_INTERVAL_MS
	var later := Groups._host_request("ub", O.SET_TEAM, 1, null)
	check(again == Groups.SWITCH_WAIT and later == "" and Groups.team_of("ub") == 1 and not Groups.are_teammates("ua", "ub"),
		"team switch: a second switch within the interval is refused, after it accepted (switching back)")
	# A client learns switches from the host's state.
	Session.is_host = false
	var seen: Array = []
	var on_seen := func(user: String, previous: int, team: int) -> void: seen.append([user, previous, team])
	Groups.team_switched.connect(on_seen)
	var state := Groups.encode_state()
	Groups.teams = {"ua": 0, "ub": 0, "uc": 1}
	Groups._rpc_state(state)
	Groups.team_switched.disconnect(on_seen)
	check(seen == [["ub", 0, 1]] and Groups.team_of("ub") == 1, "team switch: a client sees the switch from the host's state (%s)" % str(seen))
	Session.is_host = true
	Combat._reset()
	Auras._reset_state()
	ScoreLedger._reset_state()
	Economy._reset_state()
	Builds.reset()
	GameState.ids.restore(saved_ids)
	Groups._last_switch.clear()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Groups.config.team_capacities = saved_capacities
	MatchPhases.machine.phase = saved_phase
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-072 (SES-11, ECO-12): a return to the lobby leaves no live match state (phase, endless flag,
## frozen economy, shop ready set, auras, respawns, accuracy chains, balls in flight; a client clears
## its auras on its own) and a new match launch starts fresh (no money, purchase record, upgrade,
## cycle score, finalized results or totals, aura; the first map of a new cycle).
func test_lobby_reset() -> void:
	var P := PhaseMachine.Phase
	var U := BalanceIds.Upgrade
	var R := BalanceIds.Refusal
	var E := BalanceIds.ScoreEvent
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_enabled := Groups.config.teams_enabled
	var saved_phase := MatchPhases.machine.phase
	Session.roster.clear()
	for user: String in ["ua", "ub"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Groups.config.teams_enabled = false
	GameState.ids.reset()
	GameState.ids.begin_round(true)
	GameState.ids.begin_round()
	ScoreLedger._reset_state()
	ScoreLedger._host_sync_round()
	CycleResults._reset_state()
	Economy._reset_state()
	Builds.reset()
	Shop._reset_state()
	Auras._reset_state()
	Respawns._reset_state()
	Combat._reset()
	Projectiles._reset()
	MatchPhases.machine.endless = false
	# A match in full swing: money, a purchase, a score, finalized results, an aura, a respawn and a
	# protection, an accuracy chain, a ball in flight, a ready player in the shop, then endless play.
	Economy.host_credit("ua", 1000)
	MatchPhases.machine.serial = 7
	MatchPhases.machine.phase = P.SHOP
	var bought := Shop.host_purchase("ua", U.MOVE_SPEED, 0)
	Shop.ready_phase = MatchPhases.machine.serial
	Shop.ready_users["ub"] = true
	var recorded := ScoreLedger.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = "ua", victim = "ub",
		parts = {E.HIT: 4}, points = 4})
	CycleResults.finalized = 1
	CycleResults.totals["ua"] = [1, 1, 1, 4]
	Auras._apply_units({"ua": 40}, false)
	Respawns.counting["ub"] = Time.get_ticks_msec() + 3000
	Respawns.protected_until["ua"] = Time.get_ticks_msec() + 3000
	Combat.chains.enemy_hit("ua", "ub")
	Projectiles._flights.append(ProjectileFlight.new())
	MatchPhases.machine.endless = true
	MatchPhases.machine.phase = P.ENDLESS
	var dirty := MatchCleanup.lobby_residue()
	check(bought == R.OK and recorded and dirty.size() == 8, "lobby reset: a match in full swing shows its live state (%s)" % ", ".join(dirty))
	# The return to the lobby, as every match system receives it (host).
	Session.state = Session.State.LOBBY
	MatchPhases._on_match_state(Session.State.LOBBY)
	Auras._on_match_state(Session.State.LOBBY)
	Respawns._on_match_state(Session.State.LOBBY)
	Combat._on_state(Session.State.LOBBY)
	Projectiles._on_state(Session.State.LOBBY)
	var clean := MatchCleanup.lobby_residue()
	check(clean.is_empty() and MatchCleanup.describe() == "lobby: clean" and Economy.money("ua") > 0 and Builds.level_of("ua", U.MOVE_SPEED) == 1
		and CycleResults.has_result(), "lobby reset: nothing of the match runs in the lobby; wallets, builds and results stay readable (%s)" % ", ".join(clean))
	# A client clears its auras at the lobby on its own.
	Session.is_host = false
	Auras._apply_units({"ub": 40}, false)
	Auras._on_match_state(Session.State.LOBBY)
	var client_clean := Auras.units.is_empty()
	Session.is_host = true
	# The next launch: wallets, builds and results reset at STARTING; the match load begins a new cycle.
	Session.state = Session.State.STARTING
	Economy.host_reset_all()
	Builds.host_reset_all()
	CycleResults.host_reset()
	Auras._apply_units({"ua": 40}, false)
	Auras._on_match_state(Session.State.STARTING)
	Session.state = Session.State.ACTIVE
	GameState.host_begin_round(GameState.ids.round_serial > 0)
	ScoreLedger._host_sync_round()
	var fresh := MatchCleanup.fresh_match_residue()
	check(client_clean and fresh.is_empty() and Economy.money("ua") == 0 and Builds.levels_of("ua").is_empty() and Economy.audit(),
		"lobby reset: a new match starts fresh: no money, upgrade, score, result or aura; a new cycle's first map (%s)" % ", ".join(fresh))
	Shop._reset_state()
	CycleResults._reset_state()
	ScoreLedger._reset_state()
	Economy._reset_state()
	Builds.reset()
	Auras._reset_state()
	Respawns._reset_state()
	Combat._reset()
	Projectiles._reset()
	GameState.ids.restore(saved_ids)
	Groups.config.teams_enabled = saved_enabled
	MatchPhases._reset_state()
	MatchPhases.machine.phase = saved_phase
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-122 (NET-14, SES-11): out of a session, MatchCleanup.session_residue() names every system
## still holding the ended session's state; the session's end, as every system receives it on a
## leave, an abandon, a cancel while loading, a kick or a failure (Session.state_changed out of the
## session), leaves nothing.
func test_session_residue() -> void:
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_ids := GameState.ids.capture()
	# From an ended session (earlier tests drive systems outside any session).
	Session.state = Session.State.MAIN_MENU
	Session.state_changed.emit(Session.State.MAIN_MENU)
	var before := MatchCleanup.session_residue()
	Session.roster.clear()
	Session.roster["ua"] = {user_id = "ua", name = "n-ua", order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	# What a session leaves in every system it touched.
	Economy.credited = 5
	Builds.levels["ua"] = {}
	ScoreLedger.round_id = 3
	CycleResults.finalized = 1
	GameState.ids.begin_round(true)
	MatchArena.serial = 2
	Markers.local_fired = 3
	Projectiles.fire_delays["ua"] = 1
	CombatFeedback.sent_log["ua"] = 1
	Combat._dead["ua"] = true
	Objectives.serial = 4
	Collapses.arena = 2
	MatchSetup.options.shared_income = not MatchOptions.new().shared_income
	Session.state = Session.State.MAIN_MENU
	var dirty := MatchCleanup.session_residue()
	check(before.is_empty() and dirty.size() == 13 and MatchCleanup.describe().begins_with("out of a session: economy"),
		"session residue: state of an ended session is named (%s; before: %s)" % [", ".join(dirty), ", ".join(before)])
	# The session ends: every system's own handler, as after a leave.
	Session.state_changed.emit(Session.State.MAIN_MENU)
	var clean := MatchCleanup.session_residue()
	check(clean.is_empty() and MatchCleanup.describe() == "out of a session: clean",
		"session residue: the end of a session leaves nothing on this peer (%s)" % ", ".join(clean))
	GameState.ids.restore(saved_ids)
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-070 (SES-09, ECO-12): the endless arena: only the host's choice at the cycle results, once,
## with no continuation from it; while it runs the economy is frozen (no credit, debit, transfer,
## loot, purchase or fighter income; wallets, builds and the audit unchanged), no reward is paid and
## no cycle finalized, while informal scores still count; the lobby ends it.
func test_endless() -> void:
	var P := PhaseMachine.Phase
	var U := BalanceIds.Upgrade
	var R := BalanceIds.Refusal
	var E := BalanceIds.ScoreEvent
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_enabled := Groups.config.teams_enabled
	var saved_phase := MatchPhases.machine.phase
	Session.roster.clear()
	for user: String in ["ua", "ub"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Groups.config.teams_enabled = false
	GameState.ids.reset()
	GameState.ids.begin_round()
	ScoreLedger._reset_state()
	ScoreLedger._host_sync_round()
	CycleResults._reset_state()
	Economy._reset_state()
	Builds.reset()
	Shop._reset_state()
	MatchPhases.machine.endless = false
	Economy.host_credit("ua", 500)
	var money := Economy.money("ua")
	MatchPhases.machine.phase = P.SHOP
	var in_shop := MatchPhases.host_endless()
	MatchPhases.machine.phase = P.CYCLE_RESULTS
	Session.is_host = false
	var as_client := MatchPhases.host_endless()
	Session.is_host = true
	MatchPhases.machine.endless = true
	var twice := MatchPhases.host_endless()
	var no_continue := MatchPhases.host_continue()
	check(in_shop != "" and as_client != "" and twice != "" and no_continue != "" and MatchPhases.machine.phase == P.CYCLE_RESULTS,
		"endless: only the host's choice at the cycle results, once; no continuation from endless play")
	MatchPhases.machine.phase = P.ENDLESS
	var frozen_before: int = Economy.stats.frozen
	var credit := Economy.host_credit("ua", 10)
	var spend := Economy.host_spend("ua", 10)
	var transfer := Economy.host_transfer({"ua": -5, "ub": 5})
	var loot := Economy.host_claim_loot("ua", Economy.loot_arena, 0, 10)
	var buy := Shop.host_purchase("ua", U.MOVE_SPEED, 0)
	var paid := Economy.host_purchase("ua", U.MOVE_SPEED, 1, 10)
	var recorded := ScoreLedger.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = "ua", victim = "ub",
		parts = {E.HIT: 4}, points = 4})
	check(not credit and not spend and transfer != "" and not loot and buy == R.CLOSED and not paid and Economy.money("ua") == money
		and Economy.money("ub") == 0 and Builds.levels_of("ua").is_empty() and Economy.fighter_points.is_empty() and Economy.purchases.is_empty()
		and int(Economy.stats.frozen) - frozen_before >= 4 and Economy.frozen() and Economy.audit() and not Shop.is_open()
		and recorded and ScoreLedger.points("ua") == 4 and MatchPhases.controls_live() and MatchPhases.machine.is_live(),
		"endless: play and informal scores go on; every credit, debit, transfer, loot claim, purchase and fighter income is refused")
	var settled := ScoreLedger.host_settle_round(GameState.round_id())
	check(settled and Economy.money("ua") == money and Economy.paid_round == 0 and not CycleResults.has_result(),
		"endless: even a settled round pays nothing and no cycle is finalized")
	var shown := Economy.hud_text()
	MatchPhases._on_match_state(Session.State.LOBBY)
	check((Session.local_user_id() == "" or shown.ends_with("(frozen)")) and not MatchPhases.machine.endless and MatchPhases.phase() == P.NONE and not Economy.frozen()
		and Economy.host_credit("ua", 1), "endless: the return to the lobby ends it and unfreezes the economy (wallets reset at the next launch)")
	Shop._reset_state()
	CycleResults._reset_state()
	ScoreLedger._reset_state()
	Economy._reset_state()
	Builds.reset()
	GameState.ids.restore(saved_ids)
	Groups.config.teams_enabled = saved_enabled
	MatchPhases._reset_state()
	MatchPhases.machine.phase = saved_phase
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-069 (SES-08): the host's continuation: only the host, only at the cycle results, never in
## endless play; a shop first, after which the next round begins a new cycle; the new cycle's scores
## start at 0 while wallets, builds, the finalized cycle and the session totals stay.
func test_continuation() -> void:
	var L := ScoreLedger
	var C := CycleResults
	var P := PhaseMachine.Phase
	var E := BalanceIds.ScoreEvent
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_enabled := Groups.config.teams_enabled
	var saved_maps := MatchPhases.machine.maps
	var saved_phase := MatchPhases.machine.phase
	Session.roster.clear()
	for user: String in ["ua", "ub"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Groups.config.teams_enabled = false
	GameState.ids.reset()
	L._reset_state()
	C._reset_state()
	Economy._reset_state()
	Builds.reset()
	Shop._reset_state()
	MatchPhases.machine.maps = 2
	MatchPhases.machine.endless = false
	var play := func(winner: String) -> void:
		GameState.ids.begin_round()
		L._host_sync_round()
		L.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = winner,
			victim = "ub" if winner == "ua" else "ua", parts = {E.HIT: 5}, points = 5})
		L.host_settle_round(GameState.round_id())
	play.call("ua")
	MatchPhases.machine.phase = P.SHOP
	var mid_shop := not MatchPhases.continues_cycle()
	play.call("ua")
	Economy.host_credit("ub", 300)
	Builds.set_levels("ub", {BalanceIds.Upgrade.MOVE_SPEED: 2})
	var money := {ua = Economy.money("ua"), ub = Economy.money("ub")}
	# Refusals: before the cycle's end, in endless play, from a client.
	MatchPhases.machine.phase = P.COMBAT
	var in_round := MatchPhases.host_continue()
	MatchPhases.machine.phase = P.CYCLE_RESULTS
	MatchPhases.machine.endless = true
	var in_endless := MatchPhases.host_continue()
	MatchPhases.machine.endless = false
	Session.is_host = false
	var as_client := MatchPhases.host_continue()
	Session.is_host = true
	check(mid_shop and in_round != "" and in_endless != "" and as_client != "" and MatchPhases.phase() == P.CYCLE_RESULTS and C.finalized == 1,
		"continuation: only the host, only at the cycle results, never in endless play; a shop between maps does not end the cycle")
	var continuations: int = MatchPhases.stats.continuations
	var chose := MatchPhases.host_continue()
	check(chose == "" and MatchPhases.phase() == P.SHOP and MatchPhases.continues_cycle() and Shop.is_open() and Shop.ready_phase == MatchPhases.machine.serial
		and int(MatchPhases.stats.continuations) == continuations + 1 and MatchPhases.hud_text().begins_with("Shop · next cycle in"),
		"continuation: the host's choice opens an ordinary shop (purchases and ready-up) before the next cycle")
	# The next round begins a new cycle: its scores start at 0; wallets, builds, the finalized cycle and the totals stay.
	GameState.ids.begin_round(true)
	L._host_sync_round()
	check(GameState.ids.cycle == 1 and GameState.ids.round_in_cycle == 0 and L.points("ua", true) == 0 and L.stat("ua", ScoreLedger.Stat.MAP_WINS, true) == 0
		and Economy.money("ua") == int(money.ua) and Economy.money("ub") == int(money.ub) and Builds.level_of("ub", BalanceIds.Upgrade.MOVE_SPEED) == 2
		and C.finalized == 1 and C.cycle == 0 and not C.is_current() and C.winners == ["ua"] and C.totals.get("ua") == PackedInt32Array([1, 1, 2, 10]),
		"continuation: the new cycle starts its scores at 0; wallets, builds, the finalized cycle and the session totals stay")
	# The second cycle is finalized on its own; the totals add it.
	GameState.ids.round_in_cycle = -1
	GameState.ids.cycle = 1
	L._host_sync_round()
	play.call("ub")
	play.call("ub")
	check(C.finalized == 2 and C.cycle == 1 and C.winners == ["ub"] and C.totals.get("ua") == PackedInt32Array([2, 1, 2, 10])
		and C.totals.get("ub") == PackedInt32Array([2, 1, 2, 10]) and Economy.money("ub") > int(money.ub),
		"continuation: the second cycle is finalized on its own; the session totals add both; earning resumed")
	Shop._reset_state()
	C._reset_state()
	L._reset_state()
	Economy._reset_state()
	Builds.reset()
	GameState.ids.restore(saved_ids)
	Groups.config.teams_enabled = saved_enabled
	MatchPhases._reset_state()
	MatchPhases.machine.maps = saved_maps
	MatchPhases.machine.phase = saved_phase
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-068 (SES-07): a complete ten-map cycle with mixed scores and wins: the highest score wins
## each map, the most map wins the cycle, cumulative points break a tie on wins, an exact tie on both
## is shared; the finalized record (statistics, placements) is final once; session totals; team
## play; endless never finalizes; replication, a new host's late finalization (once), size.
func test_cycle_results() -> void:
	var L := ScoreLedger
	var C := CycleResults
	var E := BalanceIds.ScoreEvent
	var S := ScoreLedger.Stat
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var saved_maps := MatchPhases.machine.maps
	var saved_endless := MatchPhases.machine.endless
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Groups.config.teams_enabled = false
	MatchPhases.machine.maps = 10
	MatchPhases.machine.endless = false
	GameState.ids.reset()
	L._reset_state()
	C._reset_state()
	Economy._reset_state()
	var before: Dictionary = C._capture_state()
	var score := func(actor: String, amount: int) -> bool:
		return L.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = actor,
			victim = "ub" if actor != "ub" else "ua", parts = {E.HIT: amount}, points = amount})
	# [map winner, its score]; someone else scores 1 each map; map 10 is a 0-0-0 draw.
	var plan: Array = [["ua", 10], ["ua", 10], ["ua", 10], ["ua", 10], ["ub", 12], ["ub", 12], ["ub", 12], ["ub", 12], ["uc", 30], ["", 0]]
	var play := func(rounds: Array) -> int:
		var early := 0
		for i in rounds.size():
			GameState.ids.begin_round()
			L._host_sync_round()
			var entry: Array = rounds[i]
			if str(entry[0]) != "":
				score.call(str(entry[0]), int(entry[1]))
				score.call("ua" if str(entry[0]) == "uc" else "uc", 1)
			L.host_settle_round(GameState.round_id())
			if i < rounds.size() - 1 and C.finalized > 0:
				early += 1
		return early
	var early: int = play.call(plan)
	var lead := L.cycle_winners()
	var same := true
	for user: String in ["ua", "ub", "uc"]:
		for k in ScoreLedger.STATS:
			same = same and C.value(user, k as ScoreLedger.Stat) == L.stat(user, k as ScoreLedger.Stat, true)
	print("  cycle: %s; order %s" % [C.result_text(), str(C.order())])
	check(early == 0 and C.finalized == 1 and C.is_current() and C.last_round == GameState.round_id() and C.winners == ["ub"] and C.by == 1
		and lead.users == ["ub"] and lead.by == "points" and same,
		"cycle results: finalized once, at the tenth map's settlement; the record equals the ledger's cycle statistics")
	check(C.value("ua", S.MAP_WINS) == 4 and C.value("ub", S.MAP_WINS) == 4 and C.value("uc", S.MAP_WINS) == 1 and C.value("ua", S.POINTS) == 41
		and C.value("ub", S.POINTS) == 48 and C.value("uc", S.POINTS) == 38 and C.value("ua", S.HITS) == 5
		and C.order() == ["ub", "ua", "uc"] and C.placement("ub") == 1 and C.placement("ua") == 2 and C.placement("uc") == 3
		and C.result_text() == "n-ub wins the cycle on points (4 map wins, 48 points)",
		"cycle results: SES-07, each map to its highest score, a draw to nobody; most map wins, then cumulative points (%s)" % C.result_text())
	var dup_before: int = C.stats.duplicates
	var again := L.host_settle_round(GameState.round_id()) or C._finalize_if_due()
	check(not again and C.finalized == 1 and int(C.stats.duplicates) == dup_before + 1 and C.totals.get("ub") == PackedInt32Array([1, 1, 4, 48])
		and C.totals.get("ua") == PackedInt32Array([1, 0, 4, 41]) and C.totals.get("uc") == PackedInt32Array([1, 0, 1, 38]),
		"cycle results: never finalized twice; the session totals add the cycle once (cycles, won, map wins, points)")
	# Final: a player leaving keeps its line and the winners stay.
	Session.roster.erase("uc")
	L._on_roster()
	var kept := C.rows.has("uc") and C.name_of("uc") == C.DEPARTED and C.placement("uc") == 3 and C.winners == ["ub"] and not L.rows.has("uc")
	Session.roster["uc"] = {user_id = "uc", name = "n-uc", order = 0}
	check(kept, "cycle results: a player leaving during the cycle results keeps its finalized line; the winners stay")
	# Replication; a new host keeps its finalized state; one whose replica missed it finalizes once, late.
	var data: Dictionary = C._capture_state()
	Session.is_host = false
	C._reset_state()
	C._restore_state(data, false)
	var replicated: bool = C.order() == ["ub", "ua", "uc"] and C.winners == ["ub"] and C.by == 1 and C.totals.get("ua") == PackedInt32Array([1, 0, 4, 41])
	Session.is_host = true
	var late_before: int = C.stats.late
	C._restore_state(data, true)
	var kept_once := C.finalized == 1 and int(C.stats.late) == late_before
	C._reset_state()
	C._restore_state(before, true)
	var late_once: bool = C.finalized == 1 and int(C.stats.late) == late_before + 1 and C.winners == ["ub"] and C.totals.get("ub") == PackedInt32Array([1, 1, 4, 48])
	C._restore_state(before, true)
	check(C.validate(data) == "" and replicated and kept_once and late_once and C.finalized == 1 and int(C.stats.late) == late_before + 1,
		"cycle results: replicated; a new host keeps the finalized cycle; one whose replica missed it finalizes it once")
	# An exact tie on map wins and points is shared.
	var row: PackedInt32Array = L.rows["ua"]
	row[L.STATS + S.POINTS] = 48
	L.rows["ua"] = row
	C.last_round = 0
	C.host_finalize()
	check(C.winners == ["ua", "ub"] and C.by == 2 and C.placement("ua") == 1 and C.placement("ub") == 1 and C.placement("uc") == 3
		and C.result_text() == "Shared victory: n-ua and n-ub (4 map wins, 48 points)",
		"cycle results: an exact tie on map wins and points is shared, with a shared placement (%s)" % C.result_text())
	# Team play, a two-map cycle (maps per cycle from the configuration): the team with more map wins.
	L._reset_state()
	C._reset_state()
	GameState.ids.reset()
	Groups.config.teams_enabled = true
	Groups.teams = {"ua": 0, "ub": 1, "uc": 0}
	MatchPhases.machine.maps = 2
	var team_early: int = play.call([["ua", 9], ["uc", 7]])
	check(team_early == 0 and C.finalized == 1 and C.team_play and C.winners == [0] and C.by == 0 and C.team_order() == [0, 1]
		and C.team_placement(0) == 1 and C.team_placement(1) == 2 and C.is_winner("uc") and C.is_winner("ua") and not C.is_winner("ub")
		and C.team_at_end("ub") == 1 and C.team_totals.get(0) == PackedInt32Array([1, 2, 18]) and C.totals.get("uc") == PackedInt32Array([1, 1, 2, 8])
		and C.result_text() == "%s wins the cycle with 2 map wins" % Groups.team_name(0),
		"cycle results: team play, the team with the most map wins; its members at the end share the win (%s)" % C.result_text())
	# Endless play never finalizes; a match launch clears everything.
	L._reset_state()
	C.host_reset()
	var cleared := not C.has_result() and C.totals.is_empty() and C.team_totals.is_empty() and C.hud_text() == ""
	GameState.ids.reset()
	MatchPhases.machine.maps = 1
	MatchPhases.machine.endless = true
	play.call([["ua", 3]])
	check(cleared and not C.has_result(), "cycle results: a match launch clears the results and totals; endless play never finalizes")
	MatchPhases.machine.endless = false
	# Wire: malformed forms; eight players and ten teams fit one EOS packet.
	var hy: PackedInt64Array = (data.h as PackedInt64Array).duplicate()
	hy[7] = 1
	var ht: PackedInt64Array = (data.h as PackedInt64Array).duplicate()
	ht[6] = 1
	var bad: Array = [null, {}, data.merged({h = PackedInt64Array([1, 1, 0, 5, 1])}, true), data.merged({h = PackedInt64Array([1, 0, 0, 5, 1, 0, 0, 0])}, true),
		data.merged({h = PackedInt64Array([1, 1, 0, 5, 3, 0, 0, 0])}, true), data.merged({u = PackedStringArray(["ua", "ua", "uc"])}, true),
		data.merged({r = PackedInt32Array([0, 0])}, true), data.merged({r = PackedInt32Array([7])}, true), data.merged({s = PackedByteArray([1])}, true),
		data.merged({w = PackedInt32Array([9])}, true), data.merged({t = PackedInt32Array([0, 1, 2])}, true),
		data.merged({h = hy, y = L.pack_uints(PackedInt32Array([11, 1, 1, 1]))}, true), data.merged({h = ht, t = L.pack_uints(PackedInt32Array([0, 1, 2]))}, true),
		data.merged({h = hy, y = L.pack_uints(PackedInt32Array([1, 1, 1]))}, true), data.merged({x = PackedByteArray()}, true), data.merged({r = [0, 1, 2]}, true)]
	var refused := bad.filter(func(form: Variant) -> bool: return C.validate(form) != "").size()
	C._reset_state()
	C.finalized = 3
	C.cycle = 2
	C.last_round = 30
	C.by = 0
	C.team_play = true
	for i in 8:
		var user := "0123456789abcdef0123456789abcde%d" % i
		var record := PackedInt32Array()
		record.resize(C.RECORD)
		for k in C.RECORD:
			record[k] = (i % GroupConfig.MAX_TEAMS) + 1 if k == 0 else (40000 + k * 977 if k == 1 + S.POINTS else 300 + k)
		C.rows[user] = record
		C.totals[user] = PackedInt32Array([3, 2, 30, 120000])
	for team in GroupConfig.MAX_TEAMS:
		C.teams[team] = PackedInt32Array([10, 900000])
		C.team_totals[team] = PackedInt32Array([3, 30, 2700000])
	C.winners = [0, 1]
	var full: Dictionary = C._capture_state()
	var size := var_to_bytes(full).size()
	print("  cycle results, 8 players and 10 teams: %d bytes" % size)
	check(refused == bad.size() and C.validate(full) == "" and size + RPC_HEADROOM <= EOS_PACKET_LIMIT,
		"cycle results: %d of %d malformed forms refused; 8 players and 10 teams fit one EOS packet (%d bytes)" % [refused, bad.size(), size])
	C._reset_state()
	L._reset_state()
	Economy._reset_state()
	GameState.ids.restore(saved_ids)
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	MatchPhases.machine.maps = saved_maps
	MatchPhases.machine.endless = saved_endless
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


func test_round_settlement() -> void:
	var L := ScoreLedger
	var E := BalanceIds.ScoreEvent
	var S := ScoreLedger.Stat
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var saved_phase := MatchPhases.machine.phase
	var saved_phase_round := MatchPhases.machine.round_id
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	GameState.ids.reset()
	GameState.ids.begin_round()
	L._reset_state()
	Groups.config.teams_enabled = false
	var score := func(actor: String, amount: int) -> bool:
		return L.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = actor, victim = "ub",
			parts = {E.HIT: amount}, points = amount})
	var next_round := func() -> void:
		GameState.ids.begin_round()
		L._host_sync_round()
	check(L.leaders({"a": [2, 17], "b": [2, 17], "c": [1, 40], "d": [2, 16]}) == ["a", "b"] and L.leaders({"a": [3], "b": [1]}) == ["a"]
		and L.leaders({}) == [] and L.leaders({2: [0], 0: [0], 1: [0]}) == [0, 1, 2], "round settlement: leaders compare in order, an exact tie is shared, sorted")
	# Free-for-all: the highest round score wins the map.
	score.call("ua", 5)
	score.call("ub", 3)
	var counted := L.stats.duplicate()
	var settled := L.host_settle_round(GameState.round_id())
	check(settled and L.is_frozen() and L.result == L.RESULT_PLAYER and L.round_winners() == ["ua"] and L.stat("ua", S.MAP_WINS) == 1
		and L.stat("ua", S.MAP_WINS, true) == 1 and L.stat("ub", S.MAP_WINS, true) == 0 and L.result_text() == "n-ua wins the map",
		"round settlement: free-for-all, the highest round score wins the map (%s)" % L.result_text())
	var after_ok: bool = not score.call("ub", 50) and L.points("ub") == 3
	var death := GameState.host_next_event()
	L._on_eliminated("ua", "ub", &"hits", death)
	L.host_note_aura("ub", 4)
	check(after_ok and L.stat("ua", S.DEATHS) == 0 and L.stat("ub", S.BEST_AURA) == 0 and int(L.stats.after_end) == int(counted.after_end) + 3,
		"round settlement: the round's scores freeze at its end; a later event, death or aura of that round is refused")
	check(not L.host_settle_round(GameState.round_id()) and not L.host_settle_round(GameState.round_id() + 1) and L.stat("ua", S.MAP_WINS, true) == 1
		and int(L.stats.duplicate_settlements) == int(counted.duplicate_settlements) + 2 and int(L.stats.settled) == int(counted.settled) + 1,
		"round settlement: a round is settled once; another round's end is refused")
	next_round.call()
	check(not L.is_frozen() and L.stat("ua", S.MAP_WINS) == 0 and L.stat("ua", S.MAP_WINS, true) == 1 and L.round_winners().is_empty()
		and score.call("ub", 1), "round settlement: a new round is live again; the cycle keeps the map win")
	score.call("ua", 4)
	score.call("ub", 3)
	L.host_settle_round(GameState.round_id())
	var tie_ok := L.result == L.RESULT_DRAW and L.round_winners().is_empty() and L.stat("ua", S.MAP_WINS, true) == 1 and L.stat("ub", S.MAP_WINS, true) == 0
	next_round.call()
	L.host_settle_round(GameState.round_id())
	check(tie_ok and L.result == L.RESULT_DRAW and L.round_winners().is_empty() and L.result_text() == "Draw: no map winner"
		and int(L.stats.draws) == int(counted.draws) + 2, "round settlement: an exact tie (4 to 4, and 0 to 0 to 0) is a draw: no map win for anyone")
	next_round.call()
	score.call("ub", 10)
	L.host_settle_round(GameState.round_id())
	var cycle_by_points := L.cycle_winners()
	next_round.call()
	score.call("ua", 8)
	L.host_settle_round(GameState.round_id())
	var cycle_by_wins := L.cycle_winners()
	check(cycle_by_points.users == ["ub"] and cycle_by_points.by == "points" and cycle_by_wins.users == ["ua"] and cycle_by_wins.by == "wins"
		and L.stat("ua", S.MAP_WINS, true) == 2 and L.points("ua", true) == 17 and L.points("ub", true) == 17,
		"round settlement: the cycle winner has the most map wins, then the most cycle points (%s, %s)" % [str(cycle_by_points), str(cycle_by_wins)])
	var row: PackedInt32Array = L.rows["ub"]
	row[L.STATS + S.MAP_WINS] = 2
	L.rows["ub"] = row
	var shared := L.cycle_winners()
	check(shared.users == ["ua", "ub"] and shared.by == "shared" and shared.teams == [], "round settlement: an exact cycle tie on wins and points is shared (%s)" % str(shared))
	# Team play: the highest team score wins; its members at the round's end receive the map win.
	L._reset_state()
	GameState.ids.reset()
	GameState.ids.begin_round()
	Groups.config.teams_enabled = true
	Groups.teams = {"ua": 0, "ub": 1, "uc": 0}
	score.call("ua", 6)
	score.call("ub", 5)
	L.host_settle_round(GameState.round_id())
	var team_ok := L.result == 0 and L.round_winners() == ["ua", "uc"] and L.team_wins(0) == 1 and L.team_wins(1) == 0
	next_round.call()
	score.call("ua", 2)
	score.call("ub", 9)
	Groups.teams["uc"] = 1
	L.host_settle_round(GameState.round_id())
	check(team_ok and L.result == 1 and L.round_winners() == ["ub", "uc"] and L.team_wins(1) == 1 and L.stat("uc", S.MAP_WINS, true) == 2
		and L.result_text() == "%s wins the map" % Groups.team_name(1),
		"round settlement: team play, the higher team score wins; its members at the round's end (a switched player too) get the map win")
	next_round.call()
	score.call("ua", 4)
	score.call("ub", 4)
	L.host_settle_round(GameState.round_id())
	var team_tie := L.result == L.RESULT_DRAW and L.round_winners().is_empty() and L.team_wins(0) == 1 and L.team_wins(1) == 1
	var cycle_teams := L.cycle_winners()
	check(team_tie and cycle_teams.teams == [1] and cycle_teams.by == "points" and cycle_teams.users == [],
		"round settlement: a team tie is a draw; the cycle goes to the team with the most wins, then points (%s)" % str(cycle_teams))
	# The round's authoritative end (MatchPhases.round_ended) settles it.
	next_round.call()
	score.call("ub", 1)
	MatchPhases.round_ended.emit(GameState.round_id())
	check(L.is_frozen() and L.result == 1 and L.team_wins(1) == 2, "round settlement: MatchPhases.round_ended settles the round")
	# Replication: validation, a client, a new host settling a round its replica saw end unsettled.
	var data: Dictionary = L._capture_state()
	var h: PackedInt64Array = data.h
	var bad: Array = [data.merged({h = PackedInt64Array([1, 2, 0, 0, 0, 3, 1])}, true), data.merged({h = PackedInt64Array([1, 2, 0, 0, 0, 2, 10])}, true),
		data.merged({h = PackedInt64Array([1, 2, 0, 0, 0, 0, -1])}, true), data.merged({h = PackedInt64Array([1, 2, 0, 0, 0, 2, -3])}, true),
		data.merged({h = PackedInt64Array([1, 2, 0, 0, 0, 2, -4])}, true), data.merged({h = PackedInt64Array([1, 2, 0, 0, 0])}, true),
		data.merged({t = PackedInt32Array([0, 1, 1, -1])}, true), data.merged({t = PackedInt32Array([0, 1, 1])}, true)]
	var refused := 0
	for form: Variant in bad:
		if L.validate(form) != "":
			refused += 1
	check(L.validate(data) == "" and L.validate(bytes_to_var(var_to_bytes(data))) == "" and refused == bad.size() and h[5] == GameState.round_id() and h[6] == 1,
		"round settlement: the settlement replicates in the header; %d malformed forms refused" % refused)
	var winners_host := L.round_winners()
	Session.is_host = false
	L._reset_state()
	L._restore_state(data, false)
	var client_ok := L.is_frozen() and L.result == 1 and L.round_winners() == winners_host and L.team_wins(1) == 2 and L.result_text() != ""
	# The client saw the round end (RESULTS) but not the previous host's settlement.
	var unsettled := data.merged({h = PackedInt64Array([0, h[1], h[2], h[3], h[4], h[5] - 1, 1])}, true)
	var unsettled_teams: PackedInt32Array = (unsettled.t as PackedInt32Array).duplicate()
	for i in range(0, unsettled_teams.size(), L.TEAM_FIELDS):
		if unsettled_teams[i] == 1:
			unsettled_teams[i + 3] -= 1
	unsettled.t = unsettled_teams
	var unsettled_values: PackedInt32Array = L.unpack_uints(data.s, (data.u as PackedStringArray).size() * L.ROW)
	for i in (data.u as PackedStringArray).size():
		if unsettled_values[i * L.ROW + S.MAP_WINS] > 0:
			unsettled_values[i * L.ROW + S.MAP_WINS] = 0
			unsettled_values[i * L.ROW + L.STATS + S.MAP_WINS] -= 1
	unsettled.s = L.pack_uints(unsettled_values)
	L._reset_state()
	L._restore_state(unsettled, false)
	var before_takeover := not L.is_frozen() and L.team_wins(1) == 1
	MatchPhases.machine.phase = PhaseMachine.Phase.RESULTS
	MatchPhases.machine.round_id = GameState.round_id()
	Session.is_host = true
	var late := int(L.stats.late_settlements)
	L._restore_state(unsettled.merged({h = PackedInt64Array([0, h[1], h[2], h[3], h[4], h[5] - 1, 1])}, true), true)
	var settled_once := L.is_frozen() and L.result == 1 and L.team_wins(1) == 2 and L.round_winners() == winners_host and int(L.stats.late_settlements) == late + 1
	L._restore_state(data.merged({h = PackedInt64Array([0, h[1], h[2], h[3], h[4], h[5], 1])}, true), true)
	check(client_ok and before_takeover and settled_once and L.team_wins(1) == 2 and int(L.stats.late_settlements) == late + 1,
		"round settlement: a client follows it; a new host settles a round that ended unsettled in its replica, once")
	MatchPhases.machine.phase = saved_phase
	MatchPhases.machine.round_id = saved_phase_round
	L._reset_state()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


func test_economy_rewards() -> void:
	var L := ScoreLedger
	var M := Economy
	var E := BalanceIds.ScoreEvent
	var P := Economy.Part
	var b := Balance.active()
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.roster["uc"].away = true  # a reserved, reconnecting player
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	GameState.ids.reset()
	GameState.ids.begin_round()
	L._reset_state()
	M._reset_state()
	Groups.config.teams_enabled = false
	var paid: Array = []
	var on_paid := func(round_id: int) -> void: paid.append(round_id)
	M.rewards_paid.connect(on_paid)
	var score := func(actor: String, kind: int, amount: int) -> void:
		L.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = kind, actor = actor, victim = "ub",
			parts = {kind: amount}, points = amount})
	var settle := func() -> void:
		L.host_settle_round(GameState.round_id())
	var next_round := func() -> void:
		GameState.ids.begin_round()
		L._host_sync_round()
	# ECO-01: the guaranteed reward buys at least one first upgrade; a winner receives more.
	var cheapest := -1
	for id: int in BalanceIds.Upgrade.values():
		var price := b.next_price(id as BalanceIds.Upgrade, 0) if id != BalanceIds.Upgrade.NONE else -1
		if price > 0 and (cheapest < 0 or price < cheapest):
			cheapest = price
	check(cheapest > 0 and b.participation_reward >= cheapest and b.winner_reward > 0 and b.participation_reward + b.winner_reward >= 200,
		"economy: the participation reward (%d) buys the cheapest first upgrade (%d); a winner receives at least 200" % [b.participation_reward, cheapest])
	check(M.money("ua") == 0 and M.paid_round == 0 and not M.host_pay_round(GameState.round_id()),
		"economy: no money before the first round is settled (no initial shop)")
	# Round 1: ua wins with 45 combat points and 30 objective points; ub 10; uc nothing (away).
	score.call("ua", E.HIT, 45)
	score.call("ua", E.OBJECTIVE_SECOND, 30)
	score.call("ub", E.HIT, 10)
	settle.call()
	var fighter_a := b.fighter_reward(45)
	check(paid == [GameState.round_id()] and M.paid_round == GameState.round_id() and M.reward("ua", P.PARTICIPATION) == b.participation_reward
		and M.reward("ua", P.WINNER) == b.winner_reward and M.reward("ua", P.FIGHTER) == fighter_a and fighter_a == 2
		and M.money("ua") == b.participation_reward + b.winner_reward + fighter_a and M.money("ub") == b.participation_reward + b.fighter_reward(10)
		and M.money("uc") == b.participation_reward and M.reward("uc", P.WINNER) == 0,
		"economy: the settled round pays participation to everyone (an away player too), the winner bonus and the fighter reward from combat points only (%s)" % M.describe())
	var before_a := M.money("ua")
	check(not M.host_pay_round(GameState.round_id()) and not M.host_pay_round(GameState.round_id() + 1) and M.money("ua") == before_a and paid.size() == 1,
		"economy: a round pays once; an unsettled round pays nothing")
	# Round 2: nobody scores: a draw, participation only.
	next_round.call()
	settle.call()
	check(M.money("ua") == before_a + b.participation_reward and M.reward("ua") == b.participation_reward and M.reward("ub", P.WINNER) == 0,
		"economy: a draw pays participation only")
	# Round 3: the fighter reward is capped.
	next_round.call()
	score.call("ub", E.DIRECT_ELIMINATION, 5000)
	settle.call()
	check(M.reward("ub", P.FIGHTER) == b.fighter_reward_cap and b.fighter_reward(5000) == b.fighter_reward_cap and M.reward("ub", P.WINNER) == b.winner_reward,
		"economy: the fighter reward is capped (%d)" % M.reward("ub", P.FIGHTER))
	# Team play: the winning team's members at the end, a member without points too, get the winner bonus.
	Groups.config.teams_enabled = true
	Groups.teams = {"ua": 0, "ub": 1, "uc": 0}
	next_round.call()
	score.call("ua", E.HIT, 4)
	score.call("ub", E.HIT, 3)
	settle.call()
	check(M.reward("ua", P.WINNER) == b.winner_reward and M.reward("uc", P.WINNER) == b.winner_reward and M.reward("ub", P.WINNER) == 0,
		"economy: team play pays the winner bonus to every member of the winning team, directly (not shared)")
	Groups.config.teams_enabled = false
	# Saturation at the money limit.
	M.host_credit("ua", b.money_limit - 10 - M.money("ua"))
	next_round.call()
	settle.call()
	check(M.money("ua") == b.money_limit, "economy: a wallet saturates at the money limit")
	# A departed player's wallet goes.
	Session.roster.erase("ub")
	M._on_roster()
	check(not M.wallets.has("ub") and not M.rewards.has("ub"), "economy: a departed player's wallet goes")
	Session.roster["ub"] = {user_id = "ub", name = "n-ub", order = 0}
	# Replication.
	var data: Dictionary = M._capture_state()
	var bad: Array = [null, {}, data.merged({h = PackedInt64Array([1])}, true), data.merged({h = PackedInt64Array([-1, 0])}, true),
		data.merged({u = PackedStringArray(["ua", "ua"])}, true), data.merged({u = PackedStringArray(["bad id", "uc"])}, true),
		data.merged({m = PackedInt64Array([1])}, true), data.merged({m = PackedInt64Array([-1, 0])}, true),
		data.merged({m = PackedInt64Array([M.MAX_MONEY + 1, 0])}, true), data.merged({r = PackedInt32Array([1, 2])}, true),
		data.merged({r = PackedInt32Array([-1, 0, 0, 0, 0, 0])}, true), data.merged({m = [] as Array}, true)]
	var refused := 0
	for form: Variant in bad:
		if M.validate(form) != "":
			refused += 1
	check((data.u as PackedStringArray).size() == 2 and M.validate(data) == "" and M.validate(bytes_to_var(var_to_bytes(data))) == ""
		and refused == bad.size(), "economy: the capture validates; %d of %d malformed forms refused" % [refused, bad.size()])
	var wallets_host := M.wallets.duplicate()
	var round_host := M.paid_round
	Session.is_host = false
	M._reset_state()
	paid.clear()
	M._restore_state(data, false)
	var followed := M.wallets == wallets_host and M.paid_round == round_host and paid == [round_host]
	M._restore_state(data.merged({h = PackedInt64Array([0, 1]), u = PackedStringArray(), m = PackedInt64Array(), r = PackedInt32Array()}, true), false)
	check(followed and M.wallets == wallets_host, "economy: a client follows (announcing the paid round once) and ignores an older message")
	# A new host pays a settled round its replica has not paid, once.
	Session.is_host = true
	M._restore_state(data, true)
	next_round.call()
	var unpaid: Dictionary = M._capture_state()
	score.call("ub", E.HIT, 5)
	settle.call()  # the previous host settled and paid; this replica never received the payment
	Session.is_host = false
	M._reset_state()
	M._restore_state(unpaid, false)
	var replica_round := M.paid_round
	var ub_before := M.money("ub")
	Session.is_host = true
	M._restore_state(unpaid.merged({h = PackedInt64Array([0, replica_round])}, true), true)
	var late_paid := M.paid_round == GameState.round_id() and M.money("ub") == ub_before + b.participation_reward + b.winner_reward
	M._restore_state(M._capture_state().merged({h = PackedInt64Array([0, M.paid_round])}, true), true)
	check(replica_round != GameState.round_id() and late_paid and M.money("ub") == ub_before + b.participation_reward + b.winner_reward,
		"economy: a new host pays a settled round its replica has not paid, once")
	# PBZ-113: a real takeover restores before this peer is the host; the payment follows when it
	# becomes the authority, once.
	Session.is_host = false
	M._reset_state()
	M._restore_state(unpaid, false)
	Session.is_host = false
	M._restore_state(unpaid.merged({h = PackedInt64Array([0, replica_round])}, true), true)
	var waited := M.paid_round == replica_round and M.money("ub") == ub_before
	Session.is_host = true
	M._authority_hook(true)
	var paid_after := M.paid_round == GameState.round_id() and M.money("ub") == ub_before + b.participation_reward + b.winner_reward
	M._authority_hook(true)
	check(waited and paid_after and M.money("ub") == ub_before + b.participation_reward + b.winner_reward,
		"economy: a takeover restored before this peer is the host pays the round once it is the host, once (PBZ-113)")
	# A match launch starts everyone at 0.
	M.host_reset_all()
	check(M.wallets.is_empty() and M.paid_round == 0, "economy: a match launch starts everyone at 0")
	# Size: eight players with 32-character ids.
	var saved_wallets := M.wallets
	var saved_rewards := M.rewards
	M.wallets = {}
	M.rewards = {}
	var saved_credited := M.credited
	var saved_claims := M.claimed
	for i in 8:
		var user := "0123456789abcdef0123456789abcde%d" % i
		M.wallets[user] = b.money_limit
		M.rewards[user] = PackedInt32Array([120, 80, 40])
	M.credited = 8 * b.money_limit + M.spent + M.removed
	M.claimed = _bytes(M.MAX_LOOT / 8)
	var full: Dictionary = M._capture_state()
	var size := var_to_bytes(full).size()
	print("  economy, 8 players: %d bytes" % size)
	check(M.validate(full) == "" and size + RPC_HEADROOM <= EOS_PACKET_LIMIT, "economy: 8 players fit one EOS packet (%d bytes)" % size)
	M.wallets = saved_wallets
	M.rewards = saved_rewards
	M.credited = saved_credited
	M.claimed = saved_claims
	check(M.audit(), "economy: the conservation audit holds after every reward")
	M.rewards_paid.disconnect(on_paid)
	M._reset_state()
	L._reset_state()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


func test_wallet_accounting() -> void:
	var M := Economy
	var b := Balance.active()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_phase := MatchPhases.machine.phase
	var saved_ids := GameState.ids.capture()
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	GameState.ids.reset()
	GameState.ids.begin_round()
	ScoreLedger._reset_state()
	ScoreLedger._host_sync_round()
	M._reset_state()
	# Atomic transfers: all entries or none; no wallet goes negative.
	check(M.host_credit("ua", 100) and M.host_credit("ub", 30) and M.money("ua") == 100 and M.audit(), "wallets: credits")
	var refusals := int(M.stats.refused)
	var refused := M.host_transfer({"ua": 50, "ub": -31})
	check(refused == "insufficient money" and M.money("ua") == 100 and M.money("ub") == 30 and int(M.stats.refused) == refusals + 1,
		"wallets: a transfer with one debit beyond its wallet applies none of its entries")
	check(not M.host_spend("ub", 31) and M.money("ub") == 30 and M.host_spend("ub", 30) and M.money("ub") == 0 and not M.host_spend("ub", 1)
		and M.money("ub") == 0, "wallets: spending more than the wallet is refused; exactly the balance empties it; never negative")
	check(M.host_transfer({"ua": -40, "uc": 40}) == "" and M.money("ua") == 60 and M.money("uc") == 40 and M.audit(), "wallets: a two-entry transfer moves money without creating any")
	check(M.host_transfer({"zz": 5}) != "" and M.host_transfer({"ua": 1.5}) != "" and M.host_transfer({7: 5}) != "" and not M.host_credit("ua", -5)
		and not M.host_spend("ua", -5) and M.money("ua") == 60 and M.audit(), "wallets: unknown players, non-integer amounts and negative credits or spends are refused")
	# Saturation: the excess is never credited.
	var saturated_before := int(M.stats.saturated)
	check(M.host_credit("uc", b.money_limit) and M.money("uc") == b.money_limit and int(M.stats.saturated) == saturated_before + 40 and M.audit(),
		"wallets: credits saturate at the money limit without breaking the audit")
	# Loot claims: once per item and arena, in live combat only; the claim and the credit together.
	M.host_begin_loot(7)
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	var ua_before := M.money("ua")
	var first := M.host_claim_loot("ua", 7, 3, b.loot_chest_value)
	var second := M.host_claim_loot("ub", 7, 3, b.loot_chest_value)  # the same item in the same frame
	var repeated := M.host_claim_loot("ua", 7, 3, b.loot_chest_value)  # a repeated message
	check(first and not second and not repeated and M.is_claimed(3) and not M.is_claimed(2) and M.money("ua") == ua_before + b.loot_chest_value
		and M.money("ub") == 0 and M.audit(), "wallets: a loot item is collected once: a simultaneous second pickup and a repeated claim are refused")
	check(not M.host_claim_loot("ua", 6, 4, 10) and not M.host_claim_loot("ua", 7, M.MAX_LOOT, 10) and not M.host_claim_loot("ua", 7, -1, 10)
		and not M.host_claim_loot("zz", 7, 4, 10) and not M.host_claim_loot("ua", 7, 4, -10) and M.host_claim_loot("ub", 7, M.MAX_LOOT - 1, 15)
		and M.is_claimed(M.MAX_LOOT - 1), "wallets: claims for another arena, out of range, by an unknown player or of a negative value are refused")
	MatchPhases.machine.phase = PhaseMachine.Phase.SHOP
	var shop_refused := not M.host_claim_loot("ua", 7, 5, 10)
	MatchPhases.machine.phase = PhaseMachine.Phase.ENDLESS
	var endless_refused := not M.host_claim_loot("ua", 7, 5, 10)
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	ScoreLedger.host_settle_round(GameState.round_id())
	var frozen_refused := not M.host_claim_loot("ua", 7, 5, 10)
	check(shop_refused and endless_refused and frozen_refused and not M.is_claimed(5), "wallets: no loot outside live combat (shop, endless, after the round's end)")
	M.host_begin_loot(8)
	check(not M.is_claimed(3) and M.loot_arena == 8 and not M.host_claim_loot("ua", 7, 4, 10), "wallets: a new arena starts with nothing claimed; the old arena's claims are refused")
	# Departed players take their money out of the audit; replication keeps claims and wallets together.
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	GameState.ids.begin_round()
	ScoreLedger._host_sync_round()
	check(M.host_claim_loot("ua", 8, 0, 15), "wallets: a claim in the new arena")
	Session.roster.erase("uc")
	M._on_roster()
	check(not M.wallets.has("uc") and M.removed == b.money_limit and M.audit(), "wallets: a departed player's money leaves the audit as removed")
	Session.roster["uc"] = {user_id = "uc", name = "n-uc", order = 0}
	var data: Dictionary = M._capture_state()
	var h: PackedInt64Array = data.h
	var bad: Array = [data.merged({h = PackedInt64Array([h[0], h[1], h[2], h[3] + 1, h[4], h[5], h[6], h[7]])}, true),
		data.merged({h = PackedInt64Array([h[0], h[1], h[2], h[3], h[3] + 1, h[5], h[6], h[7]])}, true),
		data.merged({h = PackedInt64Array([h[0], h[1], -1, h[3], h[4], h[5], h[6], h[7]])}, true),
		data.merged({c = [] as Array}, true),
		data.merged({c = _bytes(M.MAX_LOOT / 8 + 1)}, true),
		data.merged({h = PackedInt64Array([h[0], h[1], h[2], h[3], h[4]])}, true)]
	var refused_forms := 0
	for form: Variant in bad:
		if M.validate(form) != "":
			refused_forms += 1
	check(M.validate(data) == "" and refused_forms == bad.size(), "wallets: the capture validates; %d malformed forms refused (wallets not adding up among them)" % refused_forms)
	var host_wallets := M.wallets.duplicate()
	Session.is_host = false
	M._reset_state()
	M._restore_state(data, false)
	var client_ok := M.wallets == host_wallets and M.is_claimed(0) and M.loot_arena == 8 and M.audit()
	Session.is_host = true
	M._restore_state(data.merged({h = PackedInt64Array([0, h[1], h[2], h[3], h[4], h[5], h[6], h[7]])}, true), true)
	check(client_ok and not M.host_claim_loot("ub", 8, 0, 15) and M.wallets == host_wallets and M.audit(),
		"wallets: a client holds the same wallets and claims; a new host refuses a claim its replica already holds")
	M._reset_state()
	ScoreLedger._reset_state()
	MatchPhases.machine.phase = saved_phase
	GameState.ids.restore(saved_ids)
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


func _bytes(count: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(count)
	return out


## PBZ-067 (ECO-08): the shop's ready set. Requests count for the current shop phase only and from
## connected roster players; away players never hold the shop; a disconnect re-evaluates; a new
## phase clears the set; recovery keeps the set of the same shop only.
func test_shop_ready() -> void:
	var P := PhaseMachine.Phase
	var R := BalanceIds.Refusal
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_phase := MatchPhases.machine.phase
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.roster["uc"].away = true
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Shop._reset_state()
	var clock := Session.host_msec()
	MatchPhases.machine.enter(P.SHOP, GameState.round_id(), 90000, clock)
	var shop := MatchPhases.machine.serial
	Shop._on_phase_changed(P.SHOP, P.RESULTS)
	var opened := Shop.ready_phase == shop and Shop.ready_users.is_empty() and Shop.ready_counts() == Vector2i(0, 2) and not Shop.everyone_ready()
	var a1 := Shop.host_ready("ua", shop, true)
	var again := Shop.host_ready("ua", shop, true)
	var stale := Shop.host_ready("ub", shop - 1, true)
	var future := Shop.host_ready("ub", shop + 1, true)
	var away := Shop.host_ready("uc", shop, true)
	var stranger := Shop.host_ready("zz", shop, true)
	check(opened and a1 == R.OK and again == R.OK and stale == R.CLOSED and future == R.CLOSED and away == R.CLOSED and stranger == R.CLOSED
		and Shop.ready_users.keys() == ["ua"] and Shop.ready_counts() == Vector2i(1, 2) and not Shop.everyone_ready() and Shop.is_open(),
		"shop ready: only connected roster players, for the current shop phase; a repeat changes nothing; one not ready holds the shop")
	var off := Shop.host_ready("ua", shop, false)
	var off_state := Shop.ready_users.is_empty() and not Shop.everyone_ready()
	Shop.host_ready("ua", shop, true)
	Shop.host_ready("ub", shop, true)
	check(off == R.OK and off_state and Shop.everyone_ready() and Shop.ready_counts() == Vector2i(2, 2) and Shop.is_open(),
		"shop ready: a player may take its ready back; every connected player ready ends the shop, the away one never holds it; ready does not close the shop to purchases")
	Shop.host_ready("ub", shop, false)
	var held := not Shop.everyone_ready()
	Session.roster["ub"].away = true
	var after_leave := Shop.everyone_ready() and Shop.ready_counts() == Vector2i(1, 1)
	Session.roster["ub"].erase("away")
	check(held and after_leave and not Shop.everyone_ready(),
		"shop ready: the last player not ready disconnecting leaves everyone ready; its return holds the shop again")
	# Recovery: replication, and a takeover of the same shop keep the set; another phase's is dropped.
	var data: Dictionary = Shop._capture_state()
	Session.is_host = false
	Shop._reset_state()
	Shop._restore_state(data, false)
	var replicated := Shop.ready_users.keys() == ["ua"] and Shop.ready_phase == shop and Shop.is_ready() == (Session.local_user_id() == "ua")
	Session.is_host = true
	Shop._reset_state()
	Shop._restore_state(data, true)
	var kept := Shop.ready_users.keys() == ["ua"] and Shop.ready_phase == shop
	Shop._restore_state(data.merged({p = shop - 1}, true), true)
	var dropped := Shop.ready_users.is_empty() and Shop.ready_phase == shop
	check(replicated and kept and dropped, "shop ready: replicated; a new host keeps the set of the same shop and drops another phase's")
	Shop.ready_phase = 0
	var healed := Shop.host_ready("ub", shop, true) == R.OK and Shop.ready_phase == shop and Shop.ready_users.keys() == ["ub"]
	MatchPhases.machine.enter(P.LOADING, GameState.round_id(), PhaseMachine.NO_DEADLINE, clock)
	Shop._on_phase_changed(P.LOADING, P.SHOP)
	var cleared := Shop.ready_users.is_empty() and Shop.ready_phase == 0
	var closed := Shop.host_ready("ua", MatchPhases.machine.serial, true) == R.CLOSED and Shop.ready_text() == "" and not Shop.everyone_ready()
	check(healed and cleared and closed and not MatchPhases.host_end_shop(),
		"shop ready: a host without this shop's set starts it at the first request; a new phase clears it; refused outside the shop; no early end outside it")
	# Wire form: eight ready players fit easily; malformed forms are refused.
	Shop.ready_phase = shop
	Shop.ready_users = {}
	for i in 8:
		Shop.ready_users["0123456789abcdef0123456789abcde%d" % i] = true
	var full: Dictionary = Shop._capture_state()
	var size := var_to_bytes(full).size()
	var many := PackedStringArray()
	for i in Shop.MAX_READY + 1:
		many.append("u%d" % i)
	var bad: Array = [null, {}, full.merged({p = -1}, true), full.merged({p = "1"}, true), full.merged({r = ["ua"]}, true),
		full.merged({r = PackedStringArray(["ua", "ua"])}, true), full.merged({r = PackedStringArray([""])}, true),
		full.merged({r = PackedStringArray(["a b"])}, true), {p = 0, r = PackedStringArray(["ua"])}, full.merged({r = many}, true)]
	var refused := bad.filter(func(form: Variant) -> bool: return Shop.validate(form) != "").size()
	print("  shop ready set, 8 players: %d bytes" % size)
	check(Shop.validate(full) == "" and refused == bad.size() and size + RPC_HEADROOM <= EOS_PACKET_LIMIT,
		"shop ready: %d of %d malformed forms refused; %d bytes" % [refused, bad.size(), size])
	Shop._reset_state()
	MatchPhases._reset_state()
	MatchPhases.machine.phase = saved_phase
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


## PBZ-066 (ECO-07, ECO-10, EQ-11): purchases are host decisions in the shop phase only; each
## accepted request takes exactly its price and raises exactly one level, atomically; repeated,
## stale, skipped, unaffordable, excess and closed-shop requests change nothing; no refunds; a new
## host completes a charged purchase its builds missed, never charging it twice.
func test_purchases() -> void:
	var M := Economy
	var R := BalanceIds.Refusal
	var U := BalanceIds.Upgrade
	var b := Balance.active()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_phase := MatchPhases.machine.phase
	Session.roster.clear()
	for user: String in ["ua", "ub"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Builds.reset()
	M._reset_state()
	ScoreLedger._reset_state()
	MatchPhases.machine.phase = PhaseMachine.Phase.SHOP
	M.host_credit("ua", 1000)
	var answers: Array = []
	var on_answer := func(id: int, from_level: int, code: int) -> void: answers.append([id, from_level, code])
	Shop.purchase_result.connect(on_answer)
	var buy := func(user: String, id: int, from_level: int) -> int: return Shop.host_purchase(user, id, from_level)
	var marker := b.next_price(U.MARKER_TIER, 0)
	var first: int = buy.call("ua", U.MARKER_TIER, 0)
	check(first == R.OK and M.money("ua") == 1000 - marker and Builds.level_of("ua", U.MARKER_TIER) == 1
		and M.purchases.get("ua") == PackedInt32Array([U.MARKER_TIER, 1]) and M.audit(),
		"purchases: one accepted request takes exactly its price and raises exactly one level")
	# ECO-07: the same message again, a skipped tier, an older level: nothing changes.
	var repeated: int = buy.call("ua", U.MARKER_TIER, 0)
	var skipped: int = buy.call("ua", U.MARKER_TIER, 2)
	check(repeated == R.NOT_NEXT_LEVEL and skipped == R.NOT_NEXT_LEVEL and M.money("ua") == 1000 - marker and Builds.level_of("ua", U.MARKER_TIER) == 1,
		"purchases: ECO-07, a repeated message and a skipped tier are refused without charge")
	# ECO-10: charges stop at three; the excess request is refused without charge.
	var c1: int = buy.call("ua", U.JUMP_CHARGES, 0)
	var c2: int = buy.call("ua", U.JUMP_CHARGES, 1)
	var after_charges := M.money("ua")
	var c3: int = buy.call("ua", U.JUMP_CHARGES, 2)
	check(c1 == R.OK and c2 == R.OK and c3 == R.MAXED and M.money("ua") == after_charges and after_charges == 1000 - marker - 180 - 320
		and Builds.loadout("ua").marker_tier == 1 and b.jump_charges_at(Builds.level_of("ua", U.JUMP_CHARGES)) == 3,
		"purchases: ECO-10, the third jump is the limit; a fourth is refused without charge")
	# EQ-11: unaffordable, unknown, invalid; nothing changes.
	var money_before := M.money("ua")
	var build_before := Builds.levels_of("ua").duplicate()
	var poor: int = buy.call("ub", U.MARKER_TIER, 0)
	var unknown: int = buy.call("ua", 999, 0)
	var none_id: int = buy.call("ua", U.NONE, 0)
	var negative: int = buy.call("ua", U.MOVE_SPEED, -1)
	var stranger: int = buy.call("zz", U.MOVE_SPEED, 0)
	check(poor == R.UNAFFORDABLE and unknown == R.UNKNOWN_UPGRADE and none_id == R.UNKNOWN_UPGRADE and negative == R.INVALID_LEVEL and stranger == R.CLOSED
		and M.money("ua") == money_before and M.money("ub") == 0 and Builds.levels_of("ua") == build_before and Builds.levels_of("ub").is_empty()
		and not Builds.levels.has("zz"),
		"purchases: EQ-11, unaffordable, unknown, invalid and outsider requests change no wallet or build")
	# The shop phase of a live match only.
	var closed := true
	for phase: PhaseMachine.Phase in [PhaseMachine.Phase.COMBAT, PhaseMachine.Phase.RESULTS, PhaseMachine.Phase.OVERVIEW, PhaseMachine.Phase.CYCLE_RESULTS, PhaseMachine.Phase.NONE]:
		MatchPhases.machine.phase = phase
		closed = closed and buy.call("ua", U.MOVE_SPEED, 0) == R.CLOSED and not Shop.is_open()
	MatchPhases.machine.phase = PhaseMachine.Phase.SHOP
	Session.state = Session.State.LOBBY
	closed = closed and buy.call("ua", U.MOVE_SPEED, 0) == R.CLOSED
	Session.state = Session.State.ACTIVE
	Session.roster["ua"].away = true
	closed = closed and buy.call("ua", U.MOVE_SPEED, 0) == R.CLOSED
	Session.roster["ua"].erase("away")
	check(closed and M.money("ua") == money_before and Builds.levels_of("ua") == build_before and Shop.is_open(),
		"purchases: refused outside the shop phase (combat, results, overview, cycle end, no match), outside a live match and for an away player")
	# The local request path answers on this peer.
	var speed := b.next_price(U.MOVE_SPEED, 0)
	var sent := Shop.request_purchase(U.MOVE_SPEED)
	check(sent == "Not in a match." or (answers.size() > 0 and answers[-1] == [U.MOVE_SPEED, 0, R.OK]),
		"purchases: a host's own request answers through purchase_result (%s, %s)" % [sent, str(answers)])
	if sent == "Not in a match.":
		buy.call("ua", U.MOVE_SPEED, 0)
	check(Builds.level_of("ua", U.MOVE_SPEED) == 1 and M.money("ua") == money_before - speed and M.spent == 1000 - M.money("ua") and M.audit(),
		"purchases: spending is counted by the audit (credited - spent = wallets)")
	# No refunds or selling: levels only rise; nothing credits a purchase back.
	check(not Shop.has_method("host_sell") and not Shop.has_method("host_refund") and not M.has_method("host_refund") and M.credited == 1000,
		"purchases: no selling, refund or respec entry exists; credited money is only what was given")
	# Atomic recovery: a new host whose builds replica missed the last purchase completes it, once.
	var data: Dictionary = M._capture_state()
	var levels_full := Builds.levels_of("ua").duplicate()
	var levels_missing := levels_full.duplicate()
	levels_missing.erase(U.MOVE_SPEED)
	Builds.set_levels("ua", levels_missing)
	var money_now := M.money("ua")
	var completed_before: int = M.stats.completed
	M._restore_state(data.merged({h = PackedInt64Array([0, data.h[1], data.h[2], data.h[3], data.h[4], data.h[5], data.h[6], data.h[7]])}, true), true)
	var completed_once := Builds.levels_of("ua") == levels_full and M.money("ua") == money_now and int(M.stats.completed) - completed_before == 1
	M._restore_state(data.merged({h = PackedInt64Array([0, data.h[1], data.h[2], data.h[3], data.h[4], data.h[5], data.h[6], data.h[7]])}, true), true)
	check(completed_once and int(M.stats.completed) - completed_before == 1 and M.money("ua") == money_now and M.audit(),
		"purchases: a new host completes a charged purchase its builds missed, once, without charging again")
	# PBZ-113: in a real takeover the restore precedes hosting (Builds refuses changes until then).
	Builds.set_levels("ua", levels_missing)
	Session.is_host = false
	M._restore_state(data.merged({h = PackedInt64Array([0, data.h[1], data.h[2], data.h[3], data.h[4], data.h[5], data.h[6], data.h[7]])}, true), true)
	var waited_purchase := Builds.levels_of("ua") == levels_missing and int(M.stats.completed) - completed_before == 1
	Session.is_host = true
	M._authority_hook(true)
	var completed_later := Builds.levels_of("ua") == levels_full and int(M.stats.completed) - completed_before == 2
	M._authority_hook(true)
	check(waited_purchase and completed_later and int(M.stats.completed) - completed_before == 2 and M.money("ua") == money_now and M.audit(),
		"purchases: a takeover restored before this peer is the host completes the purchase once it is the host, once (PBZ-113)")
	# Replication and validation of the purchase records.
	var q: PackedInt32Array = data.q
	var bad: Array = [data.merged({q = PackedInt32Array([0, 20])}, true), data.merged({q = PackedInt32Array([5, 20, 1])}, true),
		data.merged({q = PackedInt32Array([0, 20, 1, 0, 21, 1])}, true), data.merged({q = PackedInt32Array([0, 999, 1])}, true),
		data.merged({q = PackedInt32Array([0, 0, 1])}, true), data.merged({q = PackedInt32Array([0, 20, 0])}, true),
		data.merged({q = [0, 20, 1]}, true), data.merged({q = PackedInt32Array([-1, 20, 1])}, true)]
	var refused := 0
	for form: Variant in bad:
		if M.validate(form) != "":
			refused += 1
	Session.is_host = false
	M._reset_state()
	M._restore_state(data, false)
	var client_ok: bool = M.purchases.get("ua") == PackedInt32Array([U.MOVE_SPEED, 1]) and M.money("ua") == money_now
	Session.is_host = true
	check(q.size() == 3 and M.validate(data) == "" and refused == bad.size() and client_ok,
		"purchases: records replicate; %d of %d malformed forms refused" % [refused, bad.size()])
	# Size: eight players, each with a purchase record, four fighter buckets, ten cursors, every loot claimed.
	M.wallets = {}
	M.rewards = {}
	M.fighter_points = {}
	M.purchases = {}
	for i in 8:
		var user := "0123456789abcdef0123456789abcde%d" % i
		M.wallets[user] = b.money_limit
		M.rewards[user] = PackedInt32Array([120, 80, 40])
		M.fighter_points[user] = {0: 100000, 3: 100000, 6: 100000, 9: 100000}
		M.purchases[user] = PackedInt32Array([U.MOVE_SPEED, Builds.MAX_STORED_LEVEL])
	M.cursors = {}
	for team in GroupConfig.MAX_TEAMS:
		M.cursors[team] = 1000000
	M.credited = 8 * b.money_limit
	M.spent = 0
	M.removed = 0
	M.claimed = _bytes(M.MAX_LOOT / 8)
	var full: Dictionary = M._capture_state()
	var size := var_to_bytes(full).size()
	print("  economy with every record, 8 players: %d bytes" % size)
	check(M.validate(full) == "" and size + RPC_HEADROOM <= EOS_PACKET_LIMIT, "purchases: the whole economy section still fits one EOS packet (%d bytes)" % size)
	Shop.purchase_result.disconnect(on_answer)
	M._reset_state()
	ScoreLedger._reset_state()
	Builds.reset()
	MatchPhases.machine.phase = saved_phase
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


func test_shared_income() -> void:
	var M := Economy
	var L := ScoreLedger
	var E := BalanceIds.ScoreEvent
	var P := Economy.Part
	var b := Balance.active()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	var saved_options := MatchSetup.options
	var saved_phase := MatchPhases.machine.phase
	var saved_ids := GameState.ids.capture()
	Session.roster.clear()
	for user: String in ["ua", "ub", "uc", "ud"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Groups.config.teams_enabled = true
	var shared := MatchOptions.new()
	shared.shared_income = true
	MatchSetup.options = shared
	GameState.ids.reset()
	GameState.ids.begin_round()
	L._reset_state()
	L._host_sync_round()
	M._reset_state()
	M.host_begin_loot(3)
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	# The split and the proportional fighter parts.
	var abc := ["ua", "ub", "uc"]
	check(M.split(100, abc, 0) == {"ua": 34, "ub": 33, "uc": 33} and M.split(100, abc, 1) == {"ua": 33, "ub": 34, "uc": 33}
		and M.split(100, abc, 5) == {"ua": 33, "ub": 33, "uc": 34} and M.split(2, abc, 2) == {"ua": 1, "ub": 0, "uc": 1}
		and M.split(0, abc, 0) == {"ua": 0, "ub": 0, "uc": 0} and M.split(5, [], 0).is_empty(),
		"shared income: equal split, the remainder one unit each from the rotating cursor in stable-id order")
	check(M.bucket_shares(4, {0: 40, 1: 40}) == {0: 2, 1: 2} and M.bucket_shares(5, {1: 10, 0: 10}) == {1: 2, 0: 3}
		and M.bucket_shares(40, {0: 1, 1: 2}) == {0: 13, 1: 27} and M.bucket_shares(3, {-1: 7}) == {-1: 3} and M.bucket_shares(0, {0: 5}).is_empty(),
		"shared income: fighter money divided across teams in proportion to the points (largest remainder, ties to the lower team)")
	# ECO-03: two teammates collect 800 and 200: each receives 500.
	Groups.teams = {"ua": 0, "ub": 0, "uc": 1, "ud": 1}
	var eco3 := M.host_claim_loot("ua", 3, 0, 800) and M.host_claim_loot("ub", 3, 1, 200)
	check(eco3 and M.money("ua") == 500 and M.money("ub") == 500 and M.money("uc") == 0 and M.audit(), "shared income: ECO-03, 800 and 200 collected by two teammates give each 500")
	# ECO-04: three teammates share 100 chests: 34/33/33, the remainder rotating, money conserved.
	Groups.teams = {"ua": 0, "ub": 0, "uc": 0, "ud": 1}
	var before := {"ua": M.money("ua"), "ub": M.money("ub"), "uc": M.money("uc")}
	M.host_claim_loot("ua", 3, 2, 100)
	var first := [M.money("ua") - int(before.ua), M.money("ub") - int(before.ub), M.money("uc") - int(before.uc)]
	M.host_claim_loot("ub", 3, 3, 100)
	M.host_claim_loot("uc", 3, 4, 100)
	check(first == [34, 33, 33] and M.money("ua") - int(before.ua) == 100 and M.money("ub") - int(before.ub) == 100
		and M.money("uc") - int(before.uc) == 100 and M.money("ud") == 0 and int(M.cursors[0]) == 3 and M.audit(),
		"shared income: ECO-04, 34/33/33 first, the remainder rotates so three chests give each exactly 100")
	# ECO-05: shared income off: the collector keeps the loot.
	MatchSetup.options = MatchOptions.new()
	var ua_before := M.money("ua")
	M.host_claim_loot("ua", 3, 5, 40)
	check(M.money("ua") == ua_before + 40 and M.money("ub") - int(before.ub) == 100, "shared income: ECO-05, off: the collector keeps the loot")
	MatchSetup.options = shared
	# Fighter income: divided among the earner's team; participation and the winner bonus are direct.
	var event := func(actor: String, kind: int, amount: int) -> void:
		L.host_record({id = GameState.host_next_event(), round = GameState.round_id(), kind = kind, actor = actor, victim = "ud",
			parts = {kind: amount}, points = amount})
	event.call("ua", E.HIT, 45)
	event.call("ua", E.OBJECTIVE_SECOND, 100)
	check(M.fighter_points == {"ua": {0: 45}}, "shared income: combat points are kept per team at event time, objective points excluded (%s)" % str(M.fighter_points))
	var wallets_before := M.wallets.duplicate()
	L.host_settle_round(GameState.round_id())
	var gained := func(user: String) -> int: return M.money(user) - int(wallets_before.get(user, 0))
	check(M.reward("ua", P.FIGHTER) == 1 and M.reward("ub", P.FIGHTER) == 1 and M.reward("uc", P.FIGHTER) == 0 and M.reward("ud", P.FIGHTER) == 0
		and gained.call("ua") == b.participation_reward + b.winner_reward + 1 and gained.call("ub") == b.participation_reward + b.winner_reward + 1
		and gained.call("uc") == b.participation_reward + b.winner_reward and gained.call("ud") == b.participation_reward and int(M.cursors[0]) == 5
		and M.fighter_points.is_empty() and M.audit(),
		"shared income: ua's fighter reward (2) is divided in its team from the cursor; participation and the winner bonus are paid directly")
	# A team switch during the round: points per team at event time; a team without members leaves its part to the earner.
	GameState.ids.begin_round()
	L._host_sync_round()
	event.call("ud", E.HIT, 40)
	Groups.teams["ud"] = 0
	event.call("ud", E.HIT, 40)
	check(M.fighter_points == {"ud": {1: 40, 0: 40}}, "shared income: a switched player's points are kept per team (%s)" % str(M.fighter_points))
	L.host_settle_round(GameState.round_id())
	check(M.reward("ud", P.FIGHTER) == 2 and M.reward("ub", P.FIGHTER) == 1 and M.reward("uc", P.FIGHTER) == 1 and M.reward("ua", P.FIGHTER) == 0
		and M.reward("ud", P.WINNER) == 0 and int(M.cursors[0]) == 7 and M.audit(),
		"shared income: the fighter reward (4) is split 2/2 across both teams: the empty team's part to the earner, the other divided from the cursor")
	# At most MAX_BUCKETS teams per player and round; an older one merges into the newest.
	GameState.ids.begin_round()
	L._host_sync_round()
	for team in 5:
		Groups.teams["ua"] = team
		event.call("ua", E.HIT, 10)
	var own: Dictionary = M.fighter_points.get("ua", {})
	var kept := 0
	for team: int in own:
		kept += int(own[team])
	check(own.size() == M.MAX_BUCKETS and kept == 50 and not own.has(0) and int(own[4]) == 20, "shared income: buckets bounded, points conserved (%s)" % str(own))
	Groups.teams["ua"] = 0
	# Replication and recovery keep the buckets and the cursors.
	var data: Dictionary = M._capture_state()
	var h: PackedInt64Array = data.h
	var bad: Array = [data.merged({h = h.slice(0, 6)}, true), data.merged({f = PackedByteArray([0x80])}, true),
		data.merged({h = PackedInt64Array([h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7] + 1])}, true),
		data.merged({h = PackedInt64Array([h[0], h[1], h[2], h[3], h[4], h[5], -1, h[7]])}, true),
		data.merged({f = ScoreLedger.pack_uints(PackedInt32Array([9, 1, 5]) + PackedInt32Array(ScoreLedger.unpack_uints(data.f, int(h[7]) * 3)).slice(3))}, true),
		data.merged({f = ScoreLedger.pack_uints(PackedInt32Array([0, 11, 5]) + PackedInt32Array(ScoreLedger.unpack_uints(data.f, int(h[7]) * 3)).slice(3))}, true),
		data.merged({k = PackedInt32Array([0])}, true), data.merged({k = PackedInt32Array([0, -1])}, true), data.merged({k = PackedInt32Array([0, 1, 0, 2])}, true),
		data.merged({k = PackedInt32Array([10, 1])}, true)]
	var refused := 0
	for form: Variant in bad:
		if M.validate(form) != "":
			refused += 1
	check(M.validate(data) == "" and M.validate(bytes_to_var(var_to_bytes(data))) == "" and refused == bad.size(),
		"shared income: buckets and cursors validate; %d of %d malformed forms refused" % [refused, bad.size()])
	var host_cursors := M.cursors.duplicate()
	var host_points := M.fighter_points.duplicate(true)
	Session.is_host = false
	M._reset_state()
	M._restore_state(data, false)
	var client_ok := M.cursors == host_cursors and M.fighter_points == host_points
	Session.is_host = true
	M._restore_state(data.merged({h = PackedInt64Array([0, h[1], h[2], h[3], h[4], h[5], h[6], h[7]])}, true), true)
	var ub_before := M.money("ub")
	M.host_claim_loot("ua", 3, 6, 4)  # 4 among four teammates now: one each, no remainder
	M.host_claim_loot("ua", 3, 7, 3)  # 3 among four from cursor 7: positions 3, 0, 1 -> ud, ua, ub
	check(client_ok and M.cursors[0] == 10 and M.money("ub") == ub_before + 2 and M.audit(),
		"shared income: a client and a new host keep the cursors and buckets; the rotation continues from them")
	# Size: eight players with four buckets each, ten cursors, every loot claimed.
	var saved_points := M.fighter_points
	var saved_cursors := M.cursors
	var saved_wallets := M.wallets
	var saved_rewards := M.rewards
	var saved_credited := M.credited
	var saved_claims := M.claimed
	M.wallets = {}
	M.rewards = {}
	M.fighter_points = {}
	for i in 8:
		var user := "0123456789abcdef0123456789abcde%d" % i
		M.wallets[user] = b.money_limit
		M.rewards[user] = PackedInt32Array([120, 80, 40])
		M.fighter_points[user] = {0: 100000, 3: 100000, 6: 100000, 9: 100000}
	M.cursors = {}
	for team in GroupConfig.MAX_TEAMS:
		M.cursors[team] = 1000000
	M.credited = 8 * b.money_limit + M.spent + M.removed
	M.claimed = _bytes(M.MAX_LOOT / 8)
	var full: Dictionary = M._capture_state()
	var size := var_to_bytes(full).size()
	print("  economy with shared income, 8 players: %d bytes" % size)
	check(M.validate(full) == "" and size + RPC_HEADROOM <= EOS_PACKET_LIMIT, "shared income: eight players, four buckets each and ten cursors fit one EOS packet (%d bytes)" % size)
	M.fighter_points = saved_points
	M.cursors = saved_cursors
	M.wallets = saved_wallets
	M.rewards = saved_rewards
	M.credited = saved_credited
	M.claimed = saved_claims
	M._reset_state()
	L._reset_state()
	MatchPhases.machine.phase = saved_phase
	MatchSetup.options = saved_options
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	GameState.ids.restore(saved_ids)
	Session.roster = saved_roster
	Session.state = was_state
	Session.is_host = was_host


func test_combat_feedback() -> void:
	var F := CombatFeedback
	var T := FeedbackCodec.Type
	# Codec.
	var record := {type = T.HIT, flags = FeedbackCodec.FLAG_HEAD | FeedbackCodec.FLAG_DOUBLE_HIT, other = 3, count = FeedbackCodec.pack_chain(4, 2),
		points = 70000, event = (1 << 33) + 17}
	var decoded := FeedbackCodec.decode_batch(FeedbackCodec.encode(record))
	check(decoded.size() == 1 and int(decoded[0].type) == T.HIT and int(decoded[0].flags) == 3 and int(decoded[0].other) == 3
		and FeedbackCodec.chain_hits(int(decoded[0].count)) == 4 and FeedbackCodec.chain_heads(int(decoded[0].count)) == 2
		and int(decoded[0].points) == FeedbackCodec.MAX_POINTS and int(decoded[0].event) == 17, "feedback: record round trip (points saturate, event low 32 bits)")
	var full := PackedByteArray()
	for i in FeedbackCodec.MAX_PER_PACKET:
		full.append_array(FeedbackCodec.encode({type = T.CHAIN_END, other = -1}))
	check(FeedbackCodec.decode_batch(full).size() == FeedbackCodec.MAX_PER_PACKET and var_to_bytes(full).size() + RPC_HEADROOM <= EOS_PACKET_LIMIT,
		"feedback: a full batch fits one EOS packet (%d bytes)" % var_to_bytes(full).size())
	var bad_type := FeedbackCodec.encode(record)
	bad_type[0] = 9
	check(FeedbackCodec.decode_batch(PackedByteArray()).is_empty() and FeedbackCodec.decode_batch(full.slice(1)).is_empty()
		and FeedbackCodec.decode_batch(full + FeedbackCodec.encode(record)).is_empty() and FeedbackCodec.decode_batch(bad_type).is_empty(),
		"feedback: malformed batches refused (empty, partial, too many, unknown type)")
	# Host: the stream from Combat's outcomes.
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	Session.roster.clear()
	Session.roster["ua"] = {user_id = "ua", name = "Ann", order = 0, peer_id = 0}
	Session.roster["ub"] = {user_id = "ub", name = "Bob", order = 1, peer_id = 0}
	Groups.config.teams_enabled = false
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	GameState.ids.reset()
	GameState.ids.begin_round()
	Combat._reset()
	F._forget()
	F.sent_log.clear()
	var b := Balance.active()
	var E := BalanceIds.ScoreEvent
	Combat.begin_life("ub")
	for head: bool in [false, false, false, true, false]:
		Combat.apply("ua", Combat.Outcome.ENEMY_HIT, "ub", head)
	var log_a: PackedStringArray = F.sent_log.get("ua", PackedStringArray())
	var expect := ["hit 1/0 +%d" % b.score_for(E.HIT), "hit 2/0 double-hit +%d" % (b.score_for(E.HIT) + b.score_for(E.DOUBLE_HIT)),
		"hit 3/0 triple-hit +%d" % (b.score_for(E.HIT) + b.score_for(E.TRIPLE_HIT)), "hit 4/1 head +%d" % (b.score_for(E.HIT) + b.score_for(E.HEADSHOT_BONUS)),
		"hit 5/0 +%d" % b.score_for(E.HIT), "kill +%d" % b.score_for(E.DIRECT_ELIMINATION), "chain end"]
	var matched := log_a.size() == expect.size()
	for i in mini(log_a.size(), expect.size()):
		matched = matched and log_a[i].begins_with(str(expect[i])) and (i == 6 or log_a[i].ends_with("@1"))
	check(matched, "feedback: hits carry the chain and milestones, the kill its points, then the chain ends (%s)" % ", ".join(log_a))
	Combat.begin_life("ua")
	Combat.begin_life("ub")
	for i in 5:
		Combat.apply("ub", Combat.Outcome.ENEMY_HIT, "ua", false)
	var log_b: PackedStringArray = F.sent_log.get("ub", PackedStringArray())
	check(log_b.size() >= 2 and log_b[log_b.size() - 2].begins_with("kill") and "revenge" in log_b[log_b.size() - 2] and int(F.stats.revenges) >= 1,
		"feedback: eliminating the last opponent who eliminated you is a revenge (%s)" % log_b[log_b.size() - 2])
	Combat.apply("ua", Combat.Outcome.ENEMY_HIT, "ub", false)
	Combat.apply("ua", Combat.Outcome.MISS, "", false)
	log_a = F.sent_log.get("ua", PackedStringArray())
	check(log_a[log_a.size() - 1] == "chain end" and log_a[log_a.size() - 2].begins_with("hit 1/0"), "feedback: a miss ends the counter")
	Combat.attribution.hit("ub", "ua", GameState.life_of("ub"), Session.host_msec())
	Combat._environmental_death("ub", &"void")
	log_a = F.sent_log.get("ua", PackedStringArray())
	check(log_a[log_a.size() - 1].begins_with("ring-out") and "revenge" in log_a[log_a.size() - 1],
		"feedback: a credited environmental death is a ring-out (%s)" % log_a[log_a.size() - 1])
	for i in 2:
		F._on_scored({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.OBJECTIVE_REMOVAL, actor = "ua", victim = "ub",
			parts = {E.OBJECTIVE_REMOVAL: 8}, points = 8})
	var before_seconds := (F.sent_log.get("ua", PackedStringArray()) as PackedStringArray).size()
	F._on_scored({id = GameState.host_next_event(), round = GameState.round_id(), kind = E.OBJECTIVE_SECOND, actor = "ua", parts = {E.OBJECTIVE_SECOND: 1}, points = 1})
	log_a = F.sent_log.get("ua", PackedStringArray())
	check(log_a[log_a.size() - 2].begins_with("removal x1 +8") and log_a[log_a.size() - 1].begins_with("removal x2 +8") and log_a.size() == before_seconds,
		"feedback: successive removals count up; objective seconds send nothing")
	# Clients: once per event id, unknown players and malformed batches refused.
	Session.is_host = false
	var got: Array = []
	var on_feedback := func(entry: Dictionary) -> void: got.append(entry)
	F.feedback.connect(on_feedback)
	var counted := F.stats.duplicate()
	var hit := {type = T.HIT, flags = FeedbackCodec.FLAG_HEAD, other = 1, count = FeedbackCodec.pack_chain(2, 1), points = 3, event = 900001}
	F._rpc_feedback(FeedbackCodec.encode(hit) + FeedbackCodec.encode(hit) + FeedbackCodec.encode({type = T.CHAIN_END, other = -1})
		+ FeedbackCodec.encode({type = T.CHAIN_END, other = -1}) + FeedbackCodec.encode(hit.merged({other = 7, event = 900002}, true)))
	F._rpc_feedback(PackedByteArray([1, 2, 3]))
	F._rpc_feedback("text")
	check(got.size() == 3 and str(got[0].other) == "ub" and int(got[0].hits) == 2 and int(got[0].heads) == 1 and int(got[1].type) == T.CHAIN_END
		and int(F.stats.duplicates) == int(counted.duplicates) + 1 and int(F.stats.unknown) == int(counted.unknown) + 1
		and int(F.stats.bad) == int(counted.bad) + 2, "feedback: a client delivers each event once; chain ends always; unknown players and malformed batches refused")
	F.feedback.disconnect(on_feedback)
	# Announcer: aggregation at a high rate.
	var A := FeedbackAnnouncer.new()
	var now := 1000
	for i in 20:
		A.push({type = T.HIT, flags = 0, hits = (i % 4) + 1, heads = 0, points = 1, other = "ub"}, now)
		now += 50
		A.update(now)
	check(A.announcement == "" and A.marker == FeedbackAnnouncer.Marker.BODY and A.points == 20 and A.chain_hits == 4,
		"feedback: 20 body hits at 20/s: no announcement, one body marker, +20 in one pop-up, the counter follows")
	A.push({type = T.HIT, flags = FeedbackCodec.FLAG_HEAD, points = 3}, now)
	A.push({type = T.HIT, flags = FeedbackCodec.FLAG_HEAD, points = 3}, now + 50)
	A.push({type = T.HIT, flags = FeedbackCodec.FLAG_HEAD, points = 3}, now + 100)
	check(A.text() == "HEADSHOT x3" and A.marker == FeedbackAnnouncer.Marker.HEAD, "feedback: repeated headshots count up on one line (%s)" % A.text())
	now += 150
	A.push({type = T.KILL, flags = 0, points = 15, other = "ub"}, now)
	var kill_text := A.text()
	A.push({type = T.HIT, flags = 0, points = 1}, now + 20)
	var marker_kept := A.marker == FeedbackAnnouncer.Marker.KILL
	A.push({type = T.HIT, flags = FeedbackCodec.FLAG_DOUBLE_HIT, points = 3}, now + 40)
	A.push({type = T.HIT, flags = FeedbackCodec.FLAG_TRIPLE_HIT, points = 4}, now + 60)
	A.push({type = T.HIT, flags = FeedbackCodec.FLAG_DOUBLE_HEADSHOT | FeedbackCodec.FLAG_HEAD, points = 6}, now + 80)
	check(kill_text == "KILL" and A.subtitle == "Bob" and marker_kept and A.queue.size() == FeedbackAnnouncer.MAX_QUEUE and int(A.stats.dropped) == 1
		and int(A.stats.replaced) >= 1, "feedback: a kill replaces a lesser line and keeps its marker; the queue stays bounded (%d)" % A.queue.size())
	A.update(now + FeedbackAnnouncer.SHOW_MS + 100)
	check(A.announcement == "DOUBLE HEADSHOT", "feedback: the most important waiting line comes next (%s)" % A.announcement)
	A.push({type = T.KILL, flags = FeedbackCodec.FLAG_DOUBLE_KILL | FeedbackCodec.FLAG_REVENGE, other = "ub"}, now + 2000)
	var multi := A.text()
	A.push({type = T.CHAIN_END}, now + 2010)
	check(multi == "DOUBLE KILL + REVENGE" and A.chain_hits == 0 and FeedbackAnnouncer.announcement_of({type = T.RING_OUT, flags = 0}).text == "RING OUT"
		and FeedbackAnnouncer.announcement_of({type = T.KILL, flags = FeedbackCodec.FLAG_HEAD}).text == "HEADSHOT KILL"
		and FeedbackAnnouncer.announcement_of({type = T.REMOVAL, count = 2}).text == "DOUBLE REMOVAL", "feedback: kill, ring-out and removal lines (%s)" % multi)
	var sounds := {}
	for type: int in [T.HIT, T.KILL, T.RING_OUT, T.REMOVAL]:
		sounds[FeedbackAnnouncer.sound_of(type, 0)] = true
	sounds[FeedbackAnnouncer.sound_of(T.HIT, FeedbackCodec.FLAG_HEAD)] = true
	var all_present := true
	for id: StringName in sounds:
		all_present = all_present and Audio.has_sound(id)
	check(sounds.size() == 5 and all_present and FeedbackAnnouncer.sound_of(T.CHAIN_END, 0) == &"", "feedback: five distinct sounds, all in the audio library")
	# The view shows an entry.
	var view := HitFeedbackView.new()
	add_child(view)
	F.feedback.emit({type = T.KILL, flags = FeedbackCodec.FLAG_HEAD, other = "ub", count = 0, hits = 0, heads = 0, points = 15, event = 0})
	view._process(0.0)
	var shown := view._title.text == "HEADSHOT KILL" and view._sub.text == "Bob" and view._points.text == "+15"
	F.feedback.emit({type = T.HIT, flags = 0, other = "ub", count = 0, hits = 3, heads = 1, points = 1, event = 0})
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	view._process(0.0)
	var chain := view.chain_text()
	MatchPhases.machine.phase = PhaseMachine.Phase.NONE
	check(shown and chain.begins_with("Chain 3/%d · Heads 1/%d · Bob" % [b.hits_to_eliminate, b.headshots_to_eliminate]),
		"feedback: the view shows the line, the name, the points and the counter (%s)" % chain)
	view.queue_free()
	Combat._reset()
	F._forget()
	F.sent_log.clear()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


func test_auras() -> void:
	var A := Auras
	var E := BalanceIds.ScoreEvent
	var b := Balance.active()
	# Units per event (BALANCE.md §8) and tiers.
	check(A.units_for({E.HIT: 1}, b) == b.aura_hit and A.units_for({E.HIT: 1, E.HEADSHOT_BONUS: 2}, b) == b.aura_hit + b.aura_headshot_bonus
		and A.units_for({E.HIT: 1, E.DOUBLE_HIT: 2}, b) == b.aura_hit + b.aura_double_hit and A.units_for({E.HIT: 1, E.TRIPLE_HIT: 3}, b) == b.aura_hit + b.aura_triple_hit
		and A.units_for({E.DIRECT_ELIMINATION: 15}, b) == b.aura_elimination and A.units_for({E.ENVIRONMENTAL_ELIMINATION: 20, E.DOUBLE_KILL: 5}, b) == b.aura_elimination + b.aura_double_kill
		and A.units_for({E.DIRECT_ELIMINATION: 15, E.TRIPLE_KILL: 10, E.SHUTDOWN: 50}, b) == b.aura_elimination + b.aura_triple_kill
		and A.units_for({E.OBJECTIVE_REMOVAL: 8}, b) == b.aura_objective_removal and A.units_for({E.OBJECTIVE_SECOND: 1}, b) == 0
		and A.units_for({E.HIT: 1, E.HEADSHOT_BONUS: 2, E.DOUBLE_HEADSHOT: 3}, b) == b.aura_hit + b.aura_headshot_bonus,
		"auras: units per achievement; none from a shutdown bounty, objective seconds or the double headshot")
	var order_ok := true
	for tier in BalanceIds.AuraTier.size():
		order_ok = order_ok and int(b.aura_tier_for(b.aura_thresholds[tier])) == tier
		if tier > 0:
			order_ok = order_ok and int(b.aura_tier_for(b.aura_thresholds[tier] - 1)) == tier - 1
	check(order_ok and not "Super Strong Man 2!" in b.aura_tier_names and b.aura_tier_name(BalanceIds.AuraTier.SUPER_GOD_MAN) == "Super God Man!"
		and int(b.aura_tier_for(100000)) == BalanceIds.AuraTier.SUPER_GOD_MAN and b.aura_tier_names.size() == 8,
		"auras: eight ordered tiers, no Super Strong Man 2, Super God Man the highest")
	# Host: gains, announcements, resets and the bounty.
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_teams := Groups.teams.duplicate()
	var saved_enabled := Groups.config.teams_enabled
	Session.roster.clear()
	Session.roster["ua"] = {user_id = "ua", name = "Ann", order = 0}
	Session.roster["ub"] = {user_id = "ub", name = "Bob", order = 1}
	Groups.config.teams_enabled = false
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	GameState.ids.reset()
	GameState.ids.begin_round()
	Combat._reset()
	A._reset_state()
	ScoreLedger._reset_state()
	Respawns._clear_all()
	var changes: Array = []
	var on_tier := func(user: String, tier: int, previous: int) -> void: changes.append("%s:%d>%d" % [user, previous, tier])
	A.tier_changed.connect(on_tier)
	var ev := func(actor: String, parts: Dictionary) -> Dictionary:
		return {id = GameState.host_next_event(), round = GameState.round_id(), kind = E.HIT, actor = actor, victim = "ub", parts = parts,
			points = CombatScoring.total(parts)}
	for i in 5:
		A._on_scored(ev.call("ua", {E.HIT: 1}))
	check(A.units_of("ua") == 5 * b.aura_hit and A.tier_of("ua") == 1 and changes == ["ua:0>1"], "auras: crossing Impressive! announces it once (%s)" % str(changes))
	var dup: Dictionary = ev.call("ua", {E.HIT: 1})
	A._on_scored(dup)
	A._on_scored(dup)
	A._apply_units({"ua": 11}, false)
	changes.clear()
	A._on_scored(ev.call("ua", {E.HIT: 1, E.HEADSHOT_BONUS: 2, E.TRIPLE_HIT: 3, E.DIRECT_ELIMINATION: 15, E.TRIPLE_KILL: 10}))
	check(A.units_of("ua") == 22 and A.tier_of("ua") == BalanceIds.AuraTier.MAJESTIC and changes == ["ua:1>3"]
		and ScoreLedger.stat("ua", ScoreLedger.Stat.BEST_AURA) == 3 and ScoreLedger.stat("ua", ScoreLedger.Stat.BEST_AURA, true) == 3,
		"auras: one event crossing two thresholds announces only the highest; the ledger keeps the best tier (%s)" % str(changes))
	A._on_scored(ev.call("ub", {E.HIT: 1}))
	Combat.apply("ua", Combat.Outcome.MISS, "", false)
	check(A.units_of("ua") == 22, "auras: a miss and being hit change nothing")
	Respawns.counting["ub"] = Time.get_ticks_msec() + 60000
	var before_b := A.units_of("ub")
	A._on_scored(ev.call("ub", {E.HIT: 1}))
	Respawns.counting.erase("ub")
	check(A.units_of("ub") == before_b, "auras: nothing while counting down to a respawn")
	# Combat: ub eliminates ua (tier Majestic): the shutdown bounty once, then ua's aura resets.
	Combat.begin_life("ua")
	var scored: Array = []
	var on_scored := func(event: Dictionary) -> void: scored.append(event)
	Combat.scored.connect(on_scored)
	var b_before := A.units_of("ub")
	for i in 5:
		Combat.apply("ub", Combat.Outcome.ENEMY_HIT, "ua", false)
	Combat.scored.disconnect(on_scored)
	var kill: Dictionary = scored[scored.size() - 1]
	var b_gain := 5 * b.aura_hit + b.aura_double_hit + b.aura_triple_hit + b.aura_elimination
	check(int(kill.kind) == E.DIRECT_ELIMINATION and int((kill.parts as Dictionary).get(E.SHUTDOWN, 0)) == b.bounty_for(BalanceIds.AuraTier.MAJESTIC)
		and A.units_of("ua") == 0 and A.tier_of("ua") == 0 and A.units_of("ub") == b_before + b_gain,
		"auras: eliminating a Majestic! player earns its bounty (%d) once, adds no aura, and resets the victim" % int((kill.parts as Dictionary).get(E.SHUTDOWN, 0)))
	Combat.begin_life("ua")
	A._apply_units({"ua": 40, "ub": A.units_of("ub")}, false)
	var bounties := int(A.stats.bounties)
	Combat._environmental_death("ua", &"void")
	check(A.units_of("ua") == 0 and int(A.stats.bounties) == bounties, "auras: an uncredited death resets without a bounty")
	changes.clear()
	MatchPhases.round_ended.emit(GameState.round_id())
	check(A.units.is_empty() and changes.size() == 1 and str(changes[0]).ends_with(">0"), "auras: the round's end resets every aura (%s)" % str(changes))
	A._apply_units({"ua": 30, "ub": 7}, false)
	Session.roster.erase("ub")
	A._on_roster()
	Session.roster["ub"] = {user_id = "ub", name = "Bob", order = 1}
	check(not A.units.has("ub") and A.units_of("ua") == 30, "auras: a departed player's aura goes")
	# The cosmetic contract: nothing gameplay reads it.
	var loadout_before := Builds.loadout("ua")
	var impact_before := Combat.impact_for("ub", "ua", Vector3(10, 0, 0))
	A._apply_units({"ua": 100000}, false)
	var loadout_after := Builds.loadout("ua")
	var same_loadout := true
	for prop: Dictionary in loadout_before.get_property_list():
		if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			same_loadout = same_loadout and str(loadout_before.get(prop.name)) == str(loadout_after.get(prop.name))
	var readers := PackedStringArray()
	var bounty_only := true
	var audit_only := true
	for path in _gd_files(["res://game", "res://net"]):
		var text := FileAccess.get_file_as_string(path)
		if text.contains("Auras.") and path != "res://game/match/auras.gd":
			readers.append(path.get_file())
			if path == "res://game/combat/combat.gd":
				bounty_only = text.count("Auras.") == text.count("Auras.bounty_of(")
			elif path == "res://game/match/match_cleanup.gd":
				# PBZ-072: the cleanup audit (tests, F3) only asks whether any aura is left.
				audit_only = text.count("Auras.") == text.count("Auras.units.is_empty()") + text.count("Auras.units.size()")
	readers.sort()
	check(same_loadout and Combat.impact_for("ub", "ua", Vector3(10, 0, 0)) == impact_before
		and readers == PackedStringArray(["combat.gd", "match_cleanup.gd"]) and bounty_only and audit_only,
		"auras: cosmetic only: build and knockback unchanged at Super God Man; game and network code read only the bounty and the cleanup audit whether any aura is left (%s)" % ", ".join(readers))
	# Replication.
	var data: Dictionary = A._capture_state()
	var bad: Array = [null, {}, data.merged({n = -1}, true), data.merged({e = "1"}, true), data.merged({a = []}, true), data.merged({a = {"bad id": 3}}, true),
		data.merged({a = {"ua": -1}}, true), data.merged({a = {"ua": Auras.MAX_UNITS + 1}}, true)]
	var refused := 0
	for form: Variant in bad:
		if A.validate(form) != "":
			refused += 1
	check(A.validate(data) == "" and A.validate(bytes_to_var(var_to_bytes(data))) == "" and refused == bad.size(), "auras: state validates; %d malformed forms refused" % refused)
	Session.is_host = false
	A._reset_state()
	changes.clear()
	A._restore_state({n = 5, e = 9, a = {"ua": 60}}, false)
	var silent := changes == ["ua:5>5"]
	A._restore_state({n = 6, e = 9, a = {"ua": 80, "ub": 13}}, false)
	A._restore_state({n = 4, e = 9, a = {}}, false)
	check(silent and changes.size() == 3 and changes[1] == "ua:5>6" and changes[2] == "ub:0>2" and A.units_of("ua") == 80,
		"auras: a client restores silently first, then follows (and announces) every increase; an older message is ignored (%s)" % str(changes))
	Session.is_host = true
	A._restore_state({n = 2, e = 99, a = {}}, true)
	var kept := A.units_of("ua") == 80 and A.applied == 99
	A._restore_state({n = 20, e = 5, a = {"ub": 1}}, true)
	check(kept and A.units_of("ua") == 0 and A.units_of("ub") == 1 and A.applied == 99, "auras: a new host keeps its replica unless the capture is newer")
	A.tier_changed.disconnect(on_tier)
	A._reset_state()
	ScoreLedger._reset_state()
	Combat._reset()
	Groups.teams = saved_teams
	Groups.config.teams_enabled = saved_enabled
	Session.roster = saved_roster
	GameState.ids.restore(saved_ids)
	Session.state = was_state
	Session.is_host = was_host


## Every .gd file under the given folders (recursive).
func _gd_files(roots: Array) -> PackedStringArray:
	var found := PackedStringArray()
	var pending: Array = roots.duplicate()
	while not pending.is_empty():
		var dir_path: String = pending.pop_back()
		for sub in DirAccess.get_directories_at(dir_path):
			pending.append(dir_path.path_join(sub))
		for file in DirAccess.get_files_at(dir_path):
			if file.ends_with(".gd"):
				found.append(dir_path.path_join(file))
	return found


## PBZ-083 (GEN-06; presentation.md "Rendering foundation"): the shared look foundation. The toon,
## sky and outline shaders compile (the headless renderer runs the shader compiler); every biome of
## the selection stage has a profile styling every material key the generators use; generated
## terrain builds with toon materials only (no development material) in every biome; the
## environment carries the stylized sky, tinted ambient, grading and arena-scaled fog and honours the
## graphics settings; the sun stands 35–70° high with shadows over the arena; the outline pass
## follows the graphics setting live and is darker than every surface of its biome.
func test_arena_look() -> void:
	var names_of := func(shader: Shader) -> Array:
		return shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u["name"]))
	var toon: Array = names_of.call(ArenaLook.TOON_SHADER)
	var sky: Array = names_of.call(ArenaLook.SKY_SHADER)
	var lines: Array = names_of.call(OutlinePass.SHADER)
	check(["top_color", "side_color", "band_mid", "tile_size", "sparkle", "emission_strength"].all(func(n: String) -> bool: return toon.has(n))
		and ["zenith_color", "abyss_color", "cloud_sea", "planet_size", "ring_strength"].all(func(n: String) -> bool: return sky.has(n))
		and ["outline_color", "thickness", "use_normals", "fade_end"].all(func(n: String) -> bool: return lines.has(n)),
		"look: the toon, sky and outline shaders compile (%d, %d, %d uniforms)" % [toon.size(), sky.size(), lines.size()])
	var biomes: Array = BiomeLooks.PROFILES.keys()
	biomes.sort()
	var expected: Array = Array(GenSelectionStage.BIOME_IDS).duplicate()
	expected.sort()
	check(str(biomes) == str(expected), "look: one profile per biome (%s)" % str(biomes))
	# Material keys the generators actually use, over every family.
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var used := {}
	var generated := 0
	var sample_terrain: Array = []
	for f in GenTopologyStage.FAMILY_IDS.size():
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[f] = 1.0
		cfg.topology_weights = weights
		var gen := _terrain_generator()
		for k in 3:
			var result := gen.generate(GenDescriptor.create(4100 + f * 31 + k, 2 + (f + k) % 7))
			if not result.ok():
				continue
			generated += 1
			for piece: Dictionary in result.definition["terrain"]:
				used[str(piece["material"])] = true
			if GenTopologyStage.FAMILY_IDS[f] == "city" and sample_terrain.is_empty():
				sample_terrain = result.definition["terrain"]
	cfg.topology_weights = saved
	check(generated == GenTopologyStage.FAMILY_IDS.size() * 3 and used.keys().all(func(k: String) -> bool: return BiomeLooks.MATERIAL_KEYS.has(k)),
		"look: every material key the generators use has a style (%s)" % ", ".join(PackedStringArray(used.keys())))
	# Every biome: complete materials, toon-only terrain, readable outline, sane sun.
	var problems: PackedStringArray = []
	var luminance := func(c: Color) -> float: return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	for biome: String in GenSelectionStage.BIOME_IDS:
		var materials := ArenaLook.materials(biome)
		var profile := BiomeLooks.profile(biome)
		if materials != ArenaLook.materials(biome) or materials.size() != BiomeLooks.MATERIAL_KEYS.size():
			problems.append("%s: materials not cached or incomplete" % biome)
		var darkest := INF
		for key in BiomeLooks.MATERIAL_KEYS:
			var material := materials.get(key) as ShaderMaterial
			if material == null or material.shader != ArenaLook.TOON_SHADER or not (profile["materials"] as Dictionary).has(key):
				problems.append("%s: no toon material for %s" % [biome, key])
				continue
			darkest = minf(darkest, minf(luminance.call(material.get_shader_parameter("top_color")), luminance.call(material.get_shader_parameter("side_color"))))
		var outline: Color = profile["outline"]
		if luminance.call(outline) > 0.25 or luminance.call(outline) > darkest - 0.15:
			problems.append("%s: outline %.2f not darker than the surfaces (darkest %.2f)" % [biome, luminance.call(outline), darkest])
		var node := TerrainBuilder.build(sample_terrain, materials)
		for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if not (mesh.material_override is ShaderMaterial and (mesh.material_override as ShaderMaterial).shader == ArenaLook.TOON_SHADER):
				problems.append("%s: %s without a toon material" % [biome, mesh.name])
		node.free()
		var sun := ArenaLook.sun(biome, 80.0)
		var elevation := rad_to_deg(asin(clampf(sun.transform.basis.z.y, -1.0, 1.0)))
		if elevation < 35.0 or elevation > 70.0 or not sun.shadow_enabled or not is_equal_approx(sun.directional_shadow_max_distance, 80.0 * ArenaLook.SHADOW_DISTANCE_PER_EXTENT):
			problems.append("%s: sun elevation %.1f°, shadows %s" % [biome, elevation, sun.shadow_enabled])
		sun.free()
	check(problems.is_empty(), "look: every biome styles every material key, builds toon-only terrain, outlines darker than its surfaces, sun high with shadows (%s)"
		% "; ".join(problems.slice(0, 5)))
	# Environment.
	var env := ArenaLook.environment("alien", 100.0)
	var sky_material := env.sky.sky_material as ShaderMaterial if env.sky else null
	check(env.background_mode == Environment.BG_SKY and sky_material != null and sky_material.shader == ArenaLook.SKY_SHADER
		and float(sky_material.get_shader_parameter("planet_size")) > 0.0 and env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR
		and env.reflected_light_source == Environment.REFLECTION_SOURCE_DISABLED and env.tonemap_mode == Environment.TONE_MAPPER_LINEAR
		and env.adjustment_enabled and env.adjustment_saturation > 1.0 and env.fog_enabled and is_equal_approx(env.fog_density, ArenaLook.AERIAL_FOG / 100.0)
		and ArenaLook.environment("alien", 200.0).fog_density < env.fog_density and is_zero_approx(env.fog_sky_affect),
		"look: environment with the stylized sky (planet for alien), colour ambient, no reflections, linear tone mapping, grading and arena-scaled fog")
	GraphicsSettings.apply_environment(env)
	check(env.glow_enabled == bool(Settings.get_setting("graphics/bloom")) and is_equal_approx(env.adjustment_brightness, float(Settings.get_setting("video/brightness"))),
		"look: the graphics settings switch bloom and set brightness on the arena environment")
	# Outline pass follows graphics/outlines live.
	var look := ArenaLook.build("snow", 90.0)
	add_child(look)
	var pass_node := look.get_node("Outline") as OutlinePass
	var saved_level: Variant = Settings.get_setting("graphics/outlines")
	var saved_preset: Variant = Settings.get_setting("graphics/preset")
	Settings.set_setting("graphics/outlines", "off")
	var off_ok := not pass_node.visible
	Settings.set_setting("graphics/outlines", "low")
	var low_ok: bool = pass_node.visible and pass_node.shader_material().get_shader_parameter("use_normals") == false
	Settings.set_setting("graphics/outlines", "high")
	var high_ok: bool = pass_node.visible and pass_node.shader_material().get_shader_parameter("use_normals") == true
	Settings.set_setting("graphics/outlines", saved_level)
	Settings.set_setting("graphics/preset", saved_preset)
	check(off_ok and low_ok and high_ok and pass_node.shader_material().get_shader_parameter("outline_color") == BiomeLooks.profile("snow")["outline"]
		and look.get_node("Environment") is WorldEnvironment and look.get_node("Sun") is DirectionalLight3D
		and GraphicsSettings.PRESETS.values().all(func(p: Dictionary) -> bool: return OutlinePass.LEVELS.has(p["graphics/outlines"])),
		"look: the outline pass follows graphics/outlines (off hidden, low depth only, high with creases) with the biome's colour; presets choose a level")
	look.free()


## PBZ-084 (GEN-05, CMB-16; generation.md "Hazards and the void boundary"): the void boundary of
## every family, lava pool placement and records, the lethal volume, determinism, the fallback
## and the configuration.
func test_gen_hazards() -> void:
	var cfg := Balance.active()
	var saved_weights := cfg.topology_weights
	var saved_chance := cfg.lava_chance
	var saved_pools := cfg.lava_max_pools
	var H := GenHazardStage
	var T := GenTopologyStage
	var problems: PackedStringArray = []
	var report: PackedStringArray = []
	var world := MatchWorld.new()
	var pooled_by_family := {}
	cfg.lava_chance = 1.0
	cfg.lava_max_pools = 6
	for family: String in T.FAMILY_IDS:
		var weights := PackedFloat64Array()
		weights.resize(T.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[T.FAMILY_IDS.find(family)] = 1.0
		cfg.topology_weights = weights
		var gen := _terrain_generator()
		var arenas_with := 0
		var pools := 0
		for i in 20:
			var result := gen.generate(GenDescriptor.create(9100 + i * 6151, 2 + i % 7))
			if not result.ok():
				problems.append("%s seed %d: %s" % [family, i, result.error])
				continue
			var def := result.definition
			var terrain: Array = def["terrain"]
			var playable := GenGeometry.bounds_aabb(def["bounds"])
			var lowest := GenGeometry.lowest_walkable(terrain)
			var geo := GenGeometry.of(terrain)
			# Void boundary (CMB-16): ground and the sky above it are inside; below the floor and
			# beside the bounds is the void (a gameplay elimination), never INVALID.
			world.playable_bounds = playable
			var main: Dictionary = def["main_area"]
			var m: Vector3 = (main["points"] as Array)[0]
			var ground: Variant = geo.ground_at(m.x, m.z, playable.end.y, playable.position.y)
			if H.boundary_error(terrain, def["bounds"]) != "" or absf(playable.position.y - (lowest - GenGeometry.VOID_DEPTH)) > 0.003 or ground == null:
				problems.append("%s seed %d: void floor %.2f for lowest ground %.2f" % [family, i, playable.position.y, lowest])
				continue
			var g: Vector3 = ground
			if world.classify(g + Vector3.UP) != MatchWorld.Zone.INSIDE or world.classify(Vector3(g.x, playable.end.y + 30.0, g.z)) != MatchWorld.Zone.INSIDE \
					or world.classify(Vector3(g.x, playable.position.y - 0.01, g.z)) != MatchWorld.Zone.VOID \
					or world.classify(Vector3(playable.end.x + 0.5, g.y + 1.0, g.z)) != MatchWorld.Zone.VOID \
					or world.classify(Vector3(g.x, lowest - GenGeometry.VOID_DEPTH + 0.05, g.z)) != MatchWorld.Zone.INSIDE:
				problems.append("%s seed %d: classification around the void floor" % [family, i])
			# Ramp wedges sink a few centimetres into the floor, so their slopes start just below it.
			if family in ["open", "irregular", "donut", "temple", "city"] and (playable.position.y > -GenGeometry.VOID_DEPTH + 0.003 or playable.position.y < -GenGeometry.VOID_DEPTH - 0.1):
				problems.append("%s seed %d: floor-level arena's void floor at %.3f" % [family, i, playable.position.y])
			# Lava pools.
			var hazards: Array = def["hazards"]
			var list_problem := HazardKit.hazards_error(hazards)
			if list_problem != "":
				problems.append("%s seed %d: %s" % [family, i, list_problem])
				continue
			if not hazards.is_empty():
				arenas_with += 1
			pools += hazards.size()
			var covered := 0.0
			var access := H.access_points(def["topology"])
			for k in hazards.size():
				var pool: Dictionary = hazards[k]
				var pool_problem := _lava_problem(pool, k, terrain, geo, playable, main, access)
				if pool_problem != "":
					problems.append("%s seed %d: %s" % [family, i, pool_problem])
				for j in k:
					var other: Dictionary = hazards[j]
					var a: Vector3 = pool["center"]
					var b: Vector3 = other["center"]
					if Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)) < HazardKit.radius(pool) + HazardKit.radius(other) + H.LAVA_GAP - 0.01:
						problems.append("%s seed %d: pools %d and %d too close" % [family, i, j, k])
				covered += HazardKit.area(pool)
			var diameter: float = def["size"]["diameter"]
			if covered > H.LAVA_MAX_SHARE * PI * diameter * diameter * 0.25 + 0.01 or hazards.size() > cfg.lava_max_pools:
				problems.append("%s seed %d: %d pools cover %.0f m²" % [family, i, hazards.size(), covered])
		pooled_by_family[family] = arenas_with
		report.append("%s %d/20 (%d pools)" % [family, arenas_with, pools])
	check(problems.is_empty(), "hazards: void floor VOID_DEPTH below the lowest walkable ground in every family (inside above it, void below and beside, never invalid); lava pools valid, level natural ground under them, a walkable ring around them, clear of the main area, access points and each other, within the area share (%s)%s"
		% [", ".join(report), "" if problems.is_empty() else ": " + "; ".join(problems.slice(0, 6))])
	# Mountains have no flat natural ground for lava; donuts, islands and temples little beside
	# their main area and access points.
	check(int(pooled_by_family["open"]) >= 15 and int(pooled_by_family["irregular"]) >= 12 and int(pooled_by_family["city"]) >= 4
		and int(pooled_by_family["donut"]) + int(pooled_by_family["islands"]) + int(pooled_by_family["temple"]) >= 5,
		"hazards: lava finds sites on open floors, city ground, islands, donuts and temples when selected (%s)" % ", ".join(report))
	# Determinism, and the default density: some arenas with lava, many without.
	cfg.lava_chance = saved_chance
	cfg.lava_max_pools = saved_pools
	cfg.topology_weights = saved_weights
	var gen := _terrain_generator()
	var first := gen.generate(GenDescriptor.create(424242, 6))
	var again := _terrain_generator().generate(GenDescriptor.create(424242, 6))
	var with_lava := 0
	var most := 0
	for i in 120:  # PBZ-086: 120 arenas (about 11 % get lava by default; 40 left the bound at chance)
		var result := gen.generate(GenDescriptor.create(31337 + i * 977, 2 + i % 7))
		if result.ok():
			var count := (result.definition["hazards"] as Array).size()
			with_lava += 1 if count > 0 else 0
			most = maxi(most, count)
	check(first.ok() and again.ok() and str(first.definition["hazards"]) == str(again.definition["hazards"]) and first.descriptor.signature == again.descriptor.signature,
		"hazards: the same request places the same hazards (signature equal)")
	check(with_lava >= 4 and with_lava <= 42 and most <= saved_pools,
		"hazards: default density: %d of 120 arenas with lava, at most %d pools (the generator may select none)" % [with_lava, most])
	# The fallback places none; the stage refuses an incomplete configuration.
	var fallback_ctx := GenContext.create(GenDescriptor.create(5, 4), 0, true, 1000000)
	fallback_ctx.definition = first.definition.duplicate(true)
	fallback_ctx.values = cfg.generation_values()
	var fallback_ok := H.new().run(fallback_ctx) == "" and (fallback_ctx.definition["hazards"] as Array).is_empty()
	var bare_ctx := GenContext.create(GenDescriptor.create(5, 4), 0, false, 1000000)
	bare_ctx.definition = first.definition.duplicate(true)
	var bare_refused := H.new().run(bare_ctx) == "hazard configuration incomplete"
	var moved_ctx := GenContext.create(GenDescriptor.create(5, 4), 0, false, 1000000)
	moved_ctx.definition = first.definition.duplicate(true)
	moved_ctx.values = cfg.generation_values()
	var moved_bounds: Dictionary = moved_ctx.definition["bounds"]
	moved_bounds["center"] = (moved_bounds["center"] as Vector3) + Vector3(0.0, 3.0, 0.0)
	var moved_refused := H.new().run(moved_ctx) == "void floor misplaced"
	check(fallback_ok and bare_refused and moved_refused, "hazards: the fallback places none; missing configuration and a misplaced void floor reject the candidate")
	# Records and the lethal volume.
	var square := [Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2)]
	var lava := HazardKit.lava("lava0", Vector3(10, 1, 0), square.map(func(p: Vector2) -> Vector2: return p + Vector2(10, 0)), 0.5)
	var bowtie := HazardKit.lava("lava1", Vector3.ZERO, [Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1)], 0.5)
	var odd := lava.duplicate(true)
	odd["kind"] = "acid rain"
	var thin := HazardKit.lava("lava2", Vector3.ZERO, [Vector2(0, 0), Vector2(1, 0)], 0.5)
	var nan_center := lava.duplicate(true)
	nan_center["center"] = Vector3(NAN, 0, 0)
	check(HazardKit.hazard_error(lava) == "" and HazardKit.hazard_error(bowtie) != "" and HazardKit.hazard_error(odd) != "" and HazardKit.hazard_error(thin) != ""
		and HazardKit.hazard_error(nan_center) != "" and HazardKit.hazards_error([lava, lava]) != "" and HazardKit.hazard_error("lava") != "",
		"hazards: records validated (kind, polygon, simple outline, finite centre, unique ids)")
	check(HazardKit.lethal_at([lava], Vector3(10, 0.96, 0)).get("id") == "lava0" and HazardKit.lethal_at([lava], Vector3(11.5, 1.25, 1.5)).get("id") == "lava0"
		and HazardKit.lethal_at([lava], Vector3(10, 1.35, 0)).is_empty() and HazardKit.lethal_at([lava], Vector3(10, 0.45, 0)).is_empty()
		and HazardKit.lethal_at([lava], Vector3(12.2, 1.0, 0)).is_empty() and is_equal_approx(HazardKit.area(lava), 16.0)
		and is_equal_approx(HazardKit.horizontal_distance(lava, Vector2(15, 0)), 3.0) and is_zero_approx(HazardKit.horizontal_distance(lava, Vector2(10, 1))),
		"hazards: the lethal volume spans the footprint from depth below the surface to LETHAL_HEIGHT above it; distances and area")
	# Configuration: validated and part of the generation profile.
	var digest := GenProfile.current().digest()
	cfg.lava_chance = 0.5
	var changed := GenProfile.current().digest() != digest
	cfg.lava_chance = 1.5
	var refused := Array(cfg.validate()).any(func(e: String) -> bool: return e.begins_with("lava_chance"))
	cfg.lava_chance = saved_chance
	check(changed and refused and cfg.validate().is_empty(), "hazards: lava_chance and lava_max_pools are validated generation-profile values")
	world.free()


## "" when lava pool `pool` (index `k`) is well placed, otherwise the reason.
func _lava_problem(pool: Dictionary, k: int, terrain: Array, geo: GenGeometry, playable: AABB, main: Dictionary, access: Array) -> String:
	var H := GenHazardStage
	if str(pool["id"]) != "lava%d" % k or str(pool["kind"]) != "lava":
		return "pool %d id %s" % [k, pool["id"]]
	var c: Vector3 = pool["center"]
	var level := c.y - H.LAVA_RAISE
	var radius := HazardKit.radius(pool)
	for p: Vector3 in main["points"]:
		if Vector2(c.x, c.z).distance_to(Vector2(p.x, p.z)) < float(main["radius"]) + radius + H.MAIN_CLEARANCE - 0.01:
			return "pool %d in the main area" % k
	for p: Vector3 in access:
		if Vector3(c.x, level, c.z).distance_to(p) < radius + H.ACCESS_CLEARANCE - 0.01:
			return "pool %d on an access point %s" % [k, p]
	var ring := HazardKit.footprint(pool)
	var step := 0.5
	var x := c.x - radius
	while x <= c.x + radius:
		var z := c.z - radius
		while z <= c.z + radius:
			var flat := Vector2(x, z)
			if Geometry2D.is_point_in_polygon(flat, ring):
				var hit := geo.segment_hit(Vector3(x, playable.end.y, z), Vector3(x, playable.position.y, z))
				if hit.is_empty() or absf((hit["normal"] as Vector3).y) < 0.999 or absf((hit["position"] as Vector3).y - level) > 0.021 \
						or str((terrain[geo.piece_of_face(int(hit["face_index"]))] as Dictionary)["material"]) != "ground":
					return "pool %d not on level ground at %s" % [k, flat]
				if HazardKit.lethal_at([pool], Vector3(x, level, z)).is_empty():
					return "pool %d not lethal on its ground at %s" % [k, flat]
			z += step
		x += step
	for i in 24:
		var angle := TAU * i / 24.0
		var outside := Vector2(c.x, c.z) + Vector2(cos(angle), sin(angle)) * (radius + 1.0)
		var around: Variant = geo.ground_at(outside.x, outside.y, playable.end.y, playable.position.y)
		if around == null or absf((around as Vector3).y - level) > 0.021:
			return "pool %d has no walkable ring at %s" % [k, outside]
		if not HazardKit.lethal_at([pool], Vector3(outside.x, level, outside.y)).is_empty():
			return "pool %d lethal outside its footprint" % k
	return ""


## PBZ-085 (GEN-05, EQ-07; generation.md "Spawn slots and refill stations"): the walk grid on a
## synthetic layout, and spawn slots of every family: placement on stable open ground with a
## standing capsule clear, off lava, inside the bounds, a refill station around each, a clear
## respawn view, facing the main area, spread apart, and a walking route to the main area whose
## every step is re-checked on the geometry.
func test_gen_spawns() -> void:
	# Walk grid: floor, a roof on a pillar, a low overhang, a step and a tall block.
	var floor_piece := TerrainKit.box(Vector3(0, -1, 0), Vector3(20, 2, 20))
	var roof := TerrainKit.box(Vector3(5, 3.5, 0), Vector3(6, 0.5, 6), 0.0, "stone", "structure")
	var pillar := TerrainKit.box(Vector3(5, 1.75, 0), Vector3(1, 3.5, 1), 0.0, "stone", "structure")
	var overhang := TerrainKit.box(Vector3(-5, 1.6, 0), Vector3(4, 0.4, 4), 0.0, "stone", "structure")
	var step := TerrainKit.box(Vector3(0, 0.25, -6), Vector3(4, 0.5, 4))
	var block := TerrainKit.box(Vector3(0, 0.5, 6), Vector3(4, 1.0, 4))
	var lava := HazardKit.lava("lava0", Vector3(-6, 0.05, -6), [Vector2(-7.5, -7.5), Vector2(-4.5, -7.5), Vector2(-4.5, -4.5), Vector2(-7.5, -4.5)], 0.5)
	var grid := GenWalkGrid.build([floor_piece, roof, pillar, overhang, step, block], [lava])
	var main := grid.main_component({"points": [Vector3.ZERO], "radius": 2.0})
	var layers_at := func(p: Vector2) -> Array:
		var cell := grid.cell_at(p)
		var out: Array = []
		for layer in range(grid.cell_start[cell], grid.cell_start[cell + 1]):
			out.append([snappedf(grid.layer_height[layer], 0.01), grid.open_sky(layer), grid.usable[layer] == 1, grid.component[layer] == main])
		return out
	var under_roof: Array = layers_at.call(Vector2(3.25, 1.75))
	var in_pillar: Array = layers_at.call(Vector2(5.25, 0.25))
	var under_overhang: Array = layers_at.call(Vector2(-5.25, 0.25))
	var on_step: Array = layers_at.call(Vector2(0.25, -5.75))
	var on_block: Array = layers_at.call(Vector2(0.25, 6.25))
	var in_lava: Array = layers_at.call(Vector2(-5.75, -5.75))
	check(str(under_roof) == str([[3.75, true, true, false], [0.0, false, true, true]]) and str(in_pillar) == str([[3.75, true, true, false]])
		and str(under_overhang) == str([[1.8, true, true, false], [0.0, false, false, false]]) and str(on_step) == str([[0.5, true, true, true]])
		and str(on_block) == str([[1.0, true, true, false]]) and str(in_lava) == str([[0.0, true, false, false]]),
		"spawns: walk grid layers (roof over a usable floor joined to the main area, nothing inside a pillar, no headroom under a low overhang, a 0.5 m step joined, a 1 m block apart, lava unusable): %s %s %s %s %s %s"
		% [under_roof, in_pillar, under_overhang, on_step, on_block, in_lava])
	check(GenSpawnStage.SLOTS == Session.SPAWN_COUNT, "spawns: one slot per session spawn index (%d)" % GenSpawnStage.SLOTS)
	# Spawns of every family.
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var saved_chance := cfg.lava_chance
	cfg.lava_chance = 0.6
	var S := GenSpawnStage
	var problems: PackedStringArray = []
	var report: PackedStringArray = []
	var world := MatchWorld.new()
	for family: String in GenTopologyStage.FAMILY_IDS:
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[GenTopologyStage.FAMILY_IDS.find(family)] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		var slots := 0
		var nearest_pair := INF
		for i in 8:
			var players := 2 + (i * 3) % 7
			var result := gen.generate(GenDescriptor.create(7700 + i * 3571, players))
			if not result.ok():
				problems.append("%s seed %d: %s" % [family, i, result.error])
				continue
			var def := result.definition
			var spawns: Array = def["spawns"]
			slots += spawns.size()
			world.playable_bounds = GenGeometry.bounds_aabb(def["bounds"])
			var arena_problems := _spawn_problems(def, spawns, players, world)
			for problem in arena_problems:
				problems.append("%s seed %d: %s" % [family, i, problem])
			for a in spawns.size():
				for b in range(a + 1, spawns.size()):
					nearest_pair = minf(nearest_pair, ((spawns[a] as Dictionary)["position"] as Vector3).distance_to((spawns[b] as Dictionary)["position"]))
		report.append("%s %d slots, closest %.1f m" % [family, slots, nearest_pair])
	cfg.topology_weights = saved
	cfg.lava_chance = saved_chance
	world.free()
	check(problems.is_empty(), "spawns: every family's slots (at least the players, at most %d, in order) on stable open ground with a clear standing capsule, off lava, inside the bounds, in a refill station of their own, with a clear respawn view, facing the main area, spread apart, and a walking route to the main area re-checked step by step on the geometry (%s)%s"
		% [S.SLOTS, ", ".join(report), "" if problems.is_empty() else ": " + "; ".join(problems.slice(0, 6))])
	var first := ArenaGenerator.standard().generate(GenDescriptor.create(123457, 5))
	var again := ArenaGenerator.standard().generate(GenDescriptor.create(123457, 5))
	check(first.ok() and str(first.definition["spawns"]) == str(again.definition["spawns"]), "spawns: the same request places the same slots")


## Problems of one arena's spawn slots (see test_gen_spawns).
func _spawn_problems(def: Dictionary, spawns: Array, players: int, world: MatchWorld) -> PackedStringArray:
	var S := GenSpawnStage
	var problems: PackedStringArray = []
	var terrain: Array = def["terrain"]
	var hazards: Array = def["hazards"]
	var main: Dictionary = def["main_area"]
	var geo := GenGeometry.of(terrain)
	if spawns.size() < players or spawns.size() > S.SLOTS:
		problems.append("%d slots for %d players" % [spawns.size(), players])
	var boxes: Array[AABB] = []
	for k in spawns.size():
		var spawn: Dictionary = spawns[k]
		var pos: Vector3 = spawn["position"]
		var ground := pos - Vector3(0.0, S.LIFT, 0.0)
		if str(spawn["id"]) != "spawn%d" % k or int(spawn["slot"]) != k:
			problems.append("slot %d named %s" % [k, spawn["id"]])
		var hit := geo.segment_hit(ground + Vector3(0.0, 0.5, 0.0), ground - Vector3(0.0, 0.5, 0.0))
		if hit.is_empty() or absf((hit["position"] as Vector3).y - ground.y) > 0.01 or geo.outward_normal(int(hit["face_index"])).y < S.SITE_NORMAL_Y - 0.001:
			problems.append("slot %d not on gentle ground" % k)
		if not geo.segment_hit(ground + Vector3(0.0, 0.05, 0.0), ground + Vector3(0.0, 40.0, 0.0)).is_empty():
			problems.append("slot %d under cover" % k)
		for height: float in [0.3, 1.0, 1.7]:
			for d in 8:
				var out := Vector2(0.4, 0.0).rotated(TAU * d / 8.0)
				if not geo.segment_hit(ground + Vector3(0.0, height, 0.0), ground + Vector3(out.x, height, out.y)).is_empty():
					problems.append("slot %d capsule touches geometry at %.1f m" % [k, height])
					break
		if not HazardKit.lethal_at(hazards, ground).is_empty() or hazards.any(func(h: Dictionary) -> bool: return HazardKit.horizontal_distance(h, Vector2(pos.x, pos.z)) < S.LAVA_CLEARANCE - 0.01):
			problems.append("slot %d on or near lava" % k)
		if world.classify(pos + Vector3.UP) != MatchWorld.Zone.INSIDE:
			problems.append("slot %d outside the bounds" % k)
		var refill: Dictionary = spawn["refill"]
		var box := AABB((refill["center"] as Vector3) - (refill["size"] as Vector3) * 0.5, refill["size"])
		if not box.has_point(pos + Vector3.UP * 0.1) or not box.has_point(pos + Vector3.UP * 1.5):
			problems.append("slot %d outside its refill station" % k)
		for other in boxes:
			if other.intersects(box):
				problems.append("slot %d refill station overlaps another" % k)
		boxes.append(box)
		var view: Vector3 = spawn["view"]
		if not geo.segment_hit(view, ground + Vector3(0.0, 1.2, 0.0)).is_empty() or view.distance_to(ground) < 2.0:
			problems.append("slot %d respawn view blocked" % k)
		var forward := Vector2(-sin(float(spawn["yaw"])), -cos(float(spawn["yaw"])))
		var target := Vector2.ZERO
		var best := INF
		for p: Vector3 in main["points"]:
			if Vector2(pos.x, pos.z).distance_to(Vector2(p.x, p.z)) < best:
				best = Vector2(pos.x, pos.z).distance_to(Vector2(p.x, p.z))
				target = Vector2(p.x, p.z)
		if best > 1.0 and forward.dot((target - Vector2(pos.x, pos.z)).normalized()) < 0.99:
			problems.append("slot %d does not face the main area" % k)
		for j in k:
			if pos.distance_to((spawns[j] as Dictionary)["position"]) < S.MIN_SPACING - 0.01:
				problems.append("slots %d and %d too close" % [j, k])
	# Walking routes: one search from the main area, each spawn's path re-checked on the geometry.
	var grid := GenWalkGrid.build(terrain, hazards)
	var main_component := grid.main_component(main)
	var parent := PackedInt32Array()
	parent.resize(grid.layer_cell.size())
	parent.fill(-2)
	var queue := PackedInt32Array()
	for p: Vector3 in main["points"]:
		for cell in grid.cells_within(Vector2(p.x, p.z), maxf(float(main["radius"]), GenWalkGrid.CELL)):
			for layer in range(grid.cell_start[cell], grid.cell_start[cell + 1]):
				if grid.component[layer] == main_component and parent[layer] == -2:
					parent[layer] = -1
					queue.append(layer)
	var head := 0
	while head < queue.size():
		var a := queue[head]
		head += 1
		var cell := grid.layer_cell[a]
		for j: int in [cell + 1, cell - 1, cell + grid.nx, cell - grid.nx]:
			if j < 0 or j >= grid.nx * grid.nz or absi((j % grid.nx) - (cell % grid.nx)) > 1:
				continue
			for b in range(grid.cell_start[j], grid.cell_start[j + 1]):
				if parent[b] == -2 and grid.joined(a, b):
					parent[b] = a
					queue.append(b)
	for k in spawns.size():
		var pos: Vector3 = (spawns[k] as Dictionary)["position"]
		var layer := grid.top_layer(grid.cell_at(Vector2(pos.x, pos.z)))
		if layer < 0 or parent[layer] == -2:
			problems.append("slot %d has no walking route to the main area" % k)
			continue
		var steps := 0
		while layer >= 0:
			var at := grid.point(layer)
			var down := geo.segment_hit(at + Vector3(0.0, 0.3, 0.0), at - Vector3(0.0, 0.3, 0.0))
			var up := geo.segment_hit(at + Vector3(0.0, 0.05, 0.0), at + Vector3(0.0, GenWalkGrid.HEADROOM, 0.0))
			var previous := parent[layer]
			if down.is_empty() or absf((down["position"] as Vector3).y - at.y) > 0.01 or not up.is_empty() or not HazardKit.lethal_at(hazards, at).is_empty() \
					or (previous >= 0 and absf(grid.layer_height[previous] - at.y) > GenWalkGrid.RISE + 0.001):
				problems.append("slot %d route step at %s not walkable on the geometry" % [k, at])
				break
			layer = previous
			steps += 1
	return problems


## The standard pipeline up to its hazards (selection, topology, hazards): for terrain and hazard
## sweeps that do not need spawn slots (test_gen_spawns covers the full pipeline).
func _terrain_generator() -> ArenaGenerator:
	var stage_list: Array[GenStage] = [GenSelectionStage.new(), GenTopologyStage.new(), GenHazardStage.new()]
	return ArenaGenerator.create(stage_list)



## PBZ-086 (GEN-05, GEN-11; generation.md "Reachability and route tags"): the movement model's
## modes, the route graph on a synthetic layout (ledges, a tall block, a spire, islands across
## gaps, an enclosed courtyard) at three gravities, the reach stage's rejections, and generated
## arenas of every family.
func test_gen_reach() -> void:
	var cfg := Balance.active()
	var movement := cfg.reach_movement()
	var R := GenReach
	# Model: one running jump climbs 0.85 × 1.78 m and clears 5.3 m on the flat at 1× gravity.
	var normal := R.mode_table(movement, 1.0)
	var heavy := R.mode_table(movement, 2.5)
	var light := R.mode_table(movement, 0.1)
	var modes := [R.easiest(normal, 0.0, 5.0), R.easiest(normal, 0.0, 6.0), R.easiest(normal, 1.4, 1.0), R.easiest(normal, 1.6, 1.0),
		R.easiest(normal, -10.0, 7.9), R.easiest(normal, 0.0, 8.5), R.easiest(normal, 7.5, 1.0), R.easiest(heavy, 0.65, 0.5),
		R.easiest(heavy, 0.5, 1.5), R.easiest(heavy, 0.5, 2.0), R.easiest(light, 10.0, 3.0)]
	check(absf(float((normal[R.BASELINE] as Array)[0]) - 0.85 * 64.0 / 36.0) < 0.001
		and str(modes) == str([R.BASELINE, R.SKILLED, R.BASELINE, R.UPGRADE, R.BASELINE, R.NONE, R.NONE, R.UPGRADE, R.BASELINE, R.SKILLED, R.BASELINE]),
		"reach: modes of the movement model (flat 5 m baseline, 6 m with a dodge, 1.4 m ledge baseline, 1.6 m upgrade, long drop baseline, beyond the search radius none, 7.5 m none, 0.65 m at 2.5× upgrade, 0.5 m up over 1.5 m at 2.5× baseline and over 2 m skilled, 10 m at 0.1× baseline): %s" % [modes])
	check(movement["upgrade_jumps"] == 3 and movement["upgrade_dodges"] == 3 and is_equal_approx(float(movement["upgrade_jump_speed"]), cfg.jump_speed_at(99))
		and cfg.generation_values()["movement"] == movement, "reach: the purchasable maximum (3 jumps at the highest jump height, 3 dodges) is part of the generation profile")
	# Synthetic layout: a 20 m floor (main), a 1.2 m block, a 3 m block, a 12 m spire, islands
	# across 2.5 m and 6 m gaps; optionally a courtyard walled in 3 m high.
	var terrain: Array = [
		TerrainKit.box(Vector3(0, -1, 0), Vector3(20, 2, 20)),
		TerrainKit.box(Vector3(-5, 0.6, -5), Vector3(3, 1.2, 3), 0.0, "stone", "structure"),
		TerrainKit.box(Vector3(5, 1.5, -5), Vector3(2, 3, 2), 0.0, "stone", "structure"),
		TerrainKit.box(Vector3(0, 6, -7), Vector3(2, 12, 2), 0.0, "stone", "structure"),
		TerrainKit.box(Vector3(14.5, -1, 0), Vector3(4, 2, 4)),
		TerrainKit.box(Vector3(-18, -1, 0), Vector3(4, 2, 4))]
	var courtyard: Array = terrain.duplicate()
	for wall: Array in [[Vector3(5, 1.5, 2.75), Vector3(5, 3, 0.5)], [Vector3(5, 1.5, 7.25), Vector3(5, 3, 0.5)], [Vector3(2.75, 1.5, 5), Vector3(0.5, 3, 4)], [Vector3(7.25, 1.5, 5), Vector3(0.5, 3, 4)]]:
		courtyard.append(TerrainKit.box(wall[0], wall[1], 0.0, "stone", "structure"))
	var main_area := {"points": [Vector3.ZERO], "radius": 2.0}
	var spots := {"block": Vector3(-5, 1.2, -5), "tall": Vector3(5, 3, -5), "spire": Vector3(0, 12, -7), "near": Vector3(14.5, 0, 0), "far": Vector3(-18, 0, 0)}
	var expected := {1.0: {"block": "baseline", "tall": "upgrade", "spire": "none", "near": "baseline", "far": "skilled"},
		2.5: {"block": "upgrade", "tall": "upgrade", "spire": "none", "near": "skilled", "far": "upgrade"},
		0.1: {"block": "baseline", "tall": "baseline", "spire": "baseline", "near": "baseline", "far": "baseline"}}
	var grid := GenWalkGrid.build(terrain, [])
	for gravity: float in [1.0, 2.5, 0.1]:
		var reach := R.analyze(grid, grid.main_component(main_area), movement, gravity)
		var tags := {}
		var escapes := true
		for spot: String in spots:
			var p: Vector3 = spots[spot]
			var r := reach.region_of_layer(grid.top_layer(grid.cell_at(Vector2(p.x + 0.25, p.z + 0.25))))
			tags[spot] = R.MODE_NAMES[reach.tag(r)] if r >= 0 else "no region"
			escapes = escapes and reach.escapable(r)
		check(str(tags) == str(expected[gravity]) and escapes and reach.region_size.size() == 6 and reach.tag(reach.main_region) == R.WALK,
			"reach: synthetic layout at %.1f× gravity tagged %s (expected %s), every region escapable, 6 regions" % [gravity, tags, expected[gravity]])
	var walled := GenWalkGrid.build(courtyard, [])
	var walled_reach := R.analyze(walled, walled.main_component(main_area), movement, 1.0)
	var inside := walled_reach.region_of_layer(walled.top_layer(walled.cell_at(Vector2(5.25, 5.25))))
	check(inside >= 0 and walled_reach.tag(inside) == R.UPGRADE and not walled_reach.escapable(inside) and walled_reach.region_void_edge[inside] == 0
		and walled_reach.region_void_edge[walled_reach.main_region] == 1,
		"reach: a courtyard walled in 3 m high is reached over its walls only with upgrades and has no escape (a trap)")
	var geo := GenGeometry.of(courtyard)
	check(R._flight_clear(geo, Vector3(0, 0, 0), Vector3(-5, 1.2, -5)) and not R._flight_clear(geo, Vector3(0, 0, 5), Vector3(5, 0, 5)),
		"reach: a flight path over open floor is clear, through a 3 m wall it is not")
	# The stage: passes the open layout, rejects the trap, a spawn without a walking exit and a main
	# area that is only a corner of the arena.
	var spawn := {"id": "spawn0", "slot": 0, "position": Vector3(-5.25, 0.05, 5.25), "yaw": 0.0, "refill": {"center": Vector3(-5.25, 1.2, 5.25), "size": Vector3(4, 3, 4)}, "view": Vector3(-5.25, 3, 9)}
	var stage_run := func(pieces: Array, area: Dictionary, spawn_list: Array, gravity: float) -> Array:
		var ctx := GenContext.create(GenDescriptor.create(1, 2), 0, false, 10000000)
		ctx.values = {"movement": movement}
		ctx.definition = {"terrain": pieces, "hazards": [], "main_area": area, "spawns": spawn_list, "gravity": gravity}
		ctx.stage = "reach"
		return [GenReachStage.new().run(ctx), ctx.definition.get("reach", {})]
	var passed: Array = stage_run.call(terrain, main_area, [spawn], 1.0)
	var record: Dictionary = passed[1]
	var listed: Array = record.get("regions", [])
	var shares: Dictionary = record.get("shares", {})
	check(passed[0] == "" and float(record.get("gravity", 0.0)) == 1.0 and listed.size() == 6 and str(listed[0]["id"]) == "r0" and str(listed[0]["tag"]) == "walk"
		and float(shares.get("main", 0.0)) > 0.8 and float(shares["main"]) <= float(shares["baseline"]) and float(shares["baseline"]) <= float(shares["skilled"])
		and float(shares["skilled"]) <= float(shares["upgrade"]) and float(shares["upgrade"]) < 1.0,
		"reach: the stage passes the open layout and writes its record (%s: %s)" % [passed[0], record])
	var trapped: Array = stage_run.call(courtyard, main_area, [spawn], 1.0)
	var heavy_run: Array = stage_run.call(terrain, main_area, [spawn], 2.5)
	var lifted := spawn.duplicate(true)
	lifted["position"] = Vector3(-5.25, 1.25, -5.25)
	lifted["refill"]["center"] = Vector3(-5.25, 2.4, -5.25)
	var stranded: Array = stage_run.call(terrain, main_area, [spawn, lifted], 1.0)
	var island_spawn := spawn.duplicate(true)
	island_spawn["position"] = Vector3(14.25, 0.05, 0.25)
	island_spawn["refill"]["center"] = Vector3(14.25, 1.2, 0.25)
	var cornered: Array = stage_run.call(terrain, {"points": [Vector3(14.5, 0, 0)], "radius": 1.0}, [island_spawn], 1.0)
	check(str(trapped[0]).begins_with("trap region") and heavy_run[0] == "" and float((heavy_run[1] as Dictionary)["gravity"]) == 2.5
		and str(stranded[0]).contains("no walking exit") and str(cornered[0]).begins_with("main region only"),
		"reach: the stage rejects a trap, a spawn without a walking exit and a cornered main area, and reads the arena gravity (%s | %s | %s)" % [trapped[0], stranded[0], cornered[0]])
	# Generated arenas: every family passes with its record; the record rebuilt from the definition
	# alone (its terrain without the pieces placed after the reach stage) is identical (no hidden
	# state); no trap; every spawn on the main region.
	var saved := cfg.topology_weights
	var problems: PackedStringArray = []
	var report: PackedStringArray = []
	var heavy_traps := 0
	for family: String in GenTopologyStage.FAMILY_IDS:
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[GenTopologyStage.FAMILY_IDS.find(family)] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		var tag_counts := [0, 0, 0, 0, 0]
		for i in 4:
			var result := gen.generate(GenDescriptor.create(4400 + i * 6151, 2 + (i * 5) % 7))
			if not result.ok():
				problems.append("%s seed %d: %s" % [family, i, result.error])
				continue
			var def := result.definition
			var rec: Dictionary = def.get("reach", {})
			var again := GenReachStage.new()
			var ctx := GenContext.create(GenDescriptor.create(1, 2), 0, false, 100000000)
			ctx.values = {"movement": movement}
			# The record describes the terrain the reach stage saw (PBZ-100: before pads and portal frames).
			ctx.definition = {"terrain": _reach_terrain(def), "hazards": def["hazards"], "main_area": def["main_area"], "spawns": def["spawns"],
				"gravity": def["gravity"]}
			ctx.stage = "reach"
			var why := again.run(ctx)
			if why != "" or str(ctx.definition.get("reach")) != str(rec):
				problems.append("%s seed %d: record not reproduced (%s)" % [family, i, why])
				continue
			var reach: GenReach = ctx.cache["reach"]
			var rec_shares: Dictionary = rec["shares"]
			if float(rec_shares["main"]) < GenReachStage.MIN_MAIN_SHARE or not is_equal_approx(float(rec["gravity"]), float(def["gravity"])):
				problems.append("%s seed %d: main share %s" % [family, i, rec_shares["main"]])
			var last := -1
			for entry: Dictionary in rec["regions"]:
				var r := int(str(entry["id"]).substr(1))
				var at: Vector3 = entry["point"]
				var layer := -1
				var cell := reach.grid.cell_at(Vector2(at.x, at.z))
				for l in range(reach.grid.cell_start[cell], reach.grid.cell_start[cell + 1]):
					if absf(reach.grid.layer_height[l] - at.y) < 0.01:
						layer = l
				if r <= last or int(entry["cells"]) < GenReachStage.TAG_CELLS or R.MODE_NAMES.find(str(entry["tag"])) < 0 or layer < 0 or reach.region_of_layer(layer) != r:
					problems.append("%s seed %d: region entry %s" % [family, i, entry])
				last = r
				tag_counts[R.MODE_NAMES.find(str(entry["tag"]))] += 1
			for r in reach.region_size.size():
				if not reach.escapable(r) and reach.region_size[r] >= GenReachStage.TRAP_CELLS:
					problems.append("%s seed %d: trap region %d" % [family, i, r])
			for s: Dictionary in def["spawns"]:
				if GenReachStage.spawn_error(reach.grid, reach, s) != "":
					problems.append("%s seed %d: %s" % [family, i, GenReachStage.spawn_error(reach.grid, reach, s)])
			var heavy_reach := R.analyze(reach.grid, reach.region_component[reach.main_region], movement, 2.5)
			for r in heavy_reach.region_size.size():
				if not heavy_reach.escapable(r) and heavy_reach.region_size[r] >= GenReachStage.TRAP_CELLS:
					heavy_traps += 1
		report.append("%s %s" % [family, tag_counts])
	cfg.topology_weights = saved
	check(problems.is_empty(), "reach: generated arenas of every family pass with a reproducible record, no trap, spawns on the main region (listed region tags walk/baseline/skilled/upgrade/none: %s; traps at 2.5× gravity, which PBZ-093 validates: %d)%s"
		% [", ".join(report), heavy_traps, "" if problems.is_empty() else ": " + "; ".join(problems.slice(0, 6))])



## PBZ-087 (GEN-04; generation.md "Rejections, fallback and diagnostics"): rejected candidates fall
## back to the validated fallback of the same seed for every player count, failures stay failures,
## and the diagnostics (summary, report, notices, per-stage counts, times, sweeps) say what happened.
func test_gen_diagnostics() -> void:
	var veto := GenStage.of("veto", func(ctx: GenContext) -> String: return "" if ctx.fallback else "vetoed candidate %d at (1.5, -2)" % ctx.attempt)
	var refuse := GenStage.of("refuse", func(_ctx: GenContext) -> String: return "always refused")
	var real: Array[GenStage] = [GenSelectionStage.new(), GenTopologyStage.new(), GenHazardStage.new(), GenSpawnStage.new(), GenReachStage.new()]
	var vetoed: Array[GenStage] = real.duplicate()
	vetoed.append(veto)
	var fallback_gen := ArenaGenerator.create(vetoed)
	var attempts := fallback_gen.attempts
	# The fallback of the real pipeline, for every generation player count: plain open grassland
	# floor, no lava, enough spawn slots, reach validated, reproducible and identical when repeated.
	var problems: PackedStringArray = []
	for players in range(2, 9):
		var result := fallback_gen.generate(GenDescriptor.create(70000 + players, players))
		if result.status != GenResult.Status.FALLBACK:
			problems.append("%d players: %s" % [players, result.describe()])
			continue
		var def := result.definition
		var again := fallback_gen.generate(GenDescriptor.create(70000 + players, players))
		var rebuilt := ArenaGenerator.create(vetoed).reproduce(result.descriptor)
		if str(def["topology"]["family"]) != "open" or str(def["biome"]) != "grassland" or not (def["hazards"] as Array).is_empty() \
				or (def["spawns"] as Array).size() < players or float(def["reach"]["shares"]["main"]) != 1.0 \
				or again.descriptor.signature != result.descriptor.signature or not rebuilt.ok() or rebuilt.descriptor.signature != result.descriptor.signature \
				or result.rejections.size() != attempts or result.descriptor.attempt != attempts or not result.descriptor.fallback:
			problems.append("%d players: fallback %s %s, %d spawns, reach %s, reproduced %s" % [players, def["topology"]["family"], def["biome"], (def["spawns"] as Array).size(), def.get("reach", {}).get("shares"), rebuilt.describe()])
	check(problems.is_empty(), "diagnostics: every player count's fallback is the plain open grassland floor without lava, with enough spawns and validated reach, identical when repeated and reproduced%s" % ("" if problems.is_empty() else ": " + "; ".join(problems)))
	# Diagnostics of a fallback, a failure and a first-candidate success. The fallback's comes from
	# the selection and the veto alone: the real stages' own rejections depend on the generation
	# profile (PBZ-100: the portal values gave seed 4242 a reach rejection among its candidates);
	# the real pipeline's fallback is checked above.
	var veto_only: Array[GenStage] = [GenSelectionStage.new(), veto]
	var fell := ArenaGenerator.create(veto_only).generate(GenDescriptor.create(4242, 4))
	var by_stage := fell.rejections_by_stage()
	var lines := fell.report()
	check(fell.status == GenResult.Status.FALLBACK and fell.notice() == GenResult.FALLBACK_NOTICE and str(by_stage) == str([["veto", attempts]])
		and fell.summary().contains("FALLBACK (%d rejected: veto ×%d)" % [attempts, attempts]) and fell.summary().begins_with("seed %s · 4 players" % GenDescriptor.seed_text(4242))
		and fell.candidate_work.size() == attempts + 1 and fell.elapsed_usec == 0 and not fell.summary().contains(" ms") and lines.size() >= 1 + attempts
		and lines[1].contains("candidate 0 · veto: vetoed candidate 0") and lines[1].contains("(work %d)" % fell.candidate_work[0]),
		"diagnostics: a fallback's notice, summary, per-stage rejections, report and work per candidate, untimed by the generator (%s)" % fell.summary())
	var refused_list: Array[GenStage] = [GenSelectionStage.new(), refuse]
	var failed := ArenaGenerator.create(refused_list).generate(GenDescriptor.create(4242, 4))
	var plain := ArenaGenerator.standard().generate(GenDescriptor.create(4243, 3))
	check(failed.status == GenResult.Status.FAILED and failed.notice() == GenResult.FAILURE_NOTICE and failed.summary().contains("FAILED: no valid arena")
		and failed.rejections.size() == attempts + 1 and failed.candidate_work.size() == attempts + 1 and failed.definition.is_empty(),
		"diagnostics: a failure's notice and summary (%s)" % failed.summary().left(160))
	var untimed := plain.summary()
	plain.elapsed_usec = 182400  # set by a caller that timed the call
	check(plain.ok() and plain.notice() == "" and untimed.contains("candidate %d" % plain.descriptor.attempt) and not untimed.contains(" ms")
		and plain.summary().ends_with(" · 182 ms") and plain.report()[0] == plain.summary() and plain.report().size() >= 2,
		"diagnostics: a generated arena's summary (the time only when timed by the caller) and report (%s)" % plain.summary())
	var stale := plain.descriptor.copy()
	stale.signature[0] ^= 0xFF
	var mismatch := ArenaGenerator.standard().reproduce(stale)
	check(mismatch.status == GenResult.Status.FAILED and mismatch.summary().contains("signature mismatch"),
		"diagnostics: a reproduction mismatch is a failure with its reason (%s)" % mismatch.summary().left(160))
	# Sweeps: counts add up, rejections grouped by stage and by reason kind, fallbacks listed. Only
	# the veto may reject here (selection, then veto): the real stages' own rejections depend on
	# the generation profile (PBZ-096: a new profile value made seed 900's last candidate an
	# islands topology rejection), and the real pipeline's fallback is checked above.
	var sweep := GenSweep.run(ArenaGenerator.create(veto_only), 900, 3, 2, 8)
	var text := sweep.report("veto")
	check(sweep.arenas == 3 and sweep.fallback == 3 and sweep.generated == 0 and sweep.failed == 0 and sweep.retries == 3 * attempts
		and str(sweep.stage_names) == str(["veto"]) and str(sweep.reason_names) == str(["veto: vetoed candidate # at (#, #)"]) and sweep.reason_counts[0] == 3 * attempts
		and sweep.fallback_seeds.size() == 3 and sweep.times.size() == 3 and text.contains("3 arenas · generated 0 · fallback 3 · failed 0")
		and GenSweep.reason_kind("trap region 12 (4 m², (1.25, -0.5, 3))") == "trap region # (# m², (#, #, #))",
		"diagnostics: sweep counts, rejection kinds and report:\n%s" % text)
	var mixed := GenSweep.run(ArenaGenerator.standard(), 500, 8)
	var stats := mixed.time_stats()
	check(mixed.arenas == 8 and mixed.generated + mixed.fallback + mixed.failed == 8 and mixed.failed == 0 and stats.x > 0.0 and stats.x <= stats.z and stats.y <= stats.z
		and mixed.slowest(3).size() == 3 and mixed.work_names.has("reach"),
		"diagnostics: a mixed sweep of the standard pipeline:\n%s" % mixed.report("mixed"))


## PBZ-088 (GEN-15; generation.md "Arena instantiation and teardown"): a generated arena becomes a
## match world with the definition's spawns, refill stations, respawn views, hazards, bounds,
## gravity, look and terrain collision; freeing it leaves nothing in physics or the scene and
## repeated builds do not grow anything; ArenaLoader generates off the frame, cancels and refuses.
func test_generated_arena() -> void:
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var problems: PackedStringArray = []
	var timings: PackedStringArray = []
	var built := 0
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(5200 + index * 7919, 2 + index % 7))
		if not result.ok():
			problems.append("%s: %s" % [family, result.error])
			continue
		var def := result.definition
		var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
		var why := arena.setup(result.descriptor, def, result.summary())
		if why != "":
			problems.append("%s: setup %s" % [family, why])
			arena.free()
			continue
		var spawns: Array = def["spawns"]
		var hazards: Array = def["hazards"]
		var stats: Dictionary = (arena.get_node("Terrain") as Node).get_meta(&"terrain_stats")
		var shapes_ok := int(stats["pieces"]) == (def["terrain"] as Array).size() and int(stats["shapes"]) == (def["terrain"] as Array).size()
		var look_ok := arena.get_node_or_null("Look/Environment") is WorldEnvironment and str(arena.get_node("Look").get_meta(&"biome")) == str(def["biome"])
		var lava_ok := arena.get_node("Hazards").get_child_count() == hazards.size()
		var bounds_ok := arena.playable_bounds.is_equal_approx(GenGeometry.bounds_aabb(def["bounds"])) and is_equal_approx(arena.gravity_multiplier, float(def.get("gravity", 1.0)))
		add_child(arena)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var space := arena.get_world_3d().direct_space_state
		var spawn_ok := arena.spawn_points.size() == spawns.size() and WorldSync.world == arena and arena.get_node("SpawnPads").get_child_count() == spawns.size()
		var ground_ok := true
		var refill_ok := true
		var view_ok := true
		for k in spawns.size():
			var record: Dictionary = spawns[k]
			var at := arena.spawn_transform(k)
			spawn_ok = spawn_ok and at.origin.is_equal_approx(record["position"]) and absf(angle_difference(at.basis.get_euler().y, float(record["yaw"]))) < 0.001
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at.origin + Vector3.UP * 3.0, at.origin + Vector3.DOWN * 1.0))
			ground_ok = ground_ok and not hit.is_empty() and arena.is_ancestor_of(hit.collider) and absf((hit.position as Vector3).y - (at.origin.y - GenSpawnStage.LIFT)) < 0.35
			refill_ok = refill_ok and arena.has_refill_zone(k) and arena.in_refill_zone(k, at.origin + Vector3.UP * 0.1) \
				and not arena.in_refill_zone(k, at.origin + Vector3(6.0, 0.1, 0.0))
			var view := arena.respawn_view(k)
			var chest := at.origin + Vector3.UP * (GenSpawnStage.VIEW_TARGET - GenSpawnStage.LIFT)
			view_ok = view_ok and view.origin.is_equal_approx(record["view"]) and (-view.basis.z).dot((chest - view.origin).normalized()) > 0.999
			ground_ok = ground_ok and arena.classify(at.origin) == MatchWorld.Zone.INSIDE
		var lava_ground := true
		for record: Dictionary in hazards:
			var c: Vector3 = record["center"]
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(c + Vector3.UP * 3.0, c + Vector3.DOWN * 1.0))
			# The surface floats LAVA_RAISE above its ground (compared with a margin: PBZ-093 found arenas where
			# the old "< 0.05 of the surface" sat exactly on the raise).
			lava_ground = (lava_ground and not hit.is_empty() and absf((hit.position as Vector3).y - (c.y - GenHazardStage.LAVA_RAISE)) < 0.02
				and (hit.collider as Node).get_parent().name == "Bodies")
		var probe := arena.spawn_transform(0).origin
		timings.append("%s %.0f ms" % [family, arena.build_usec / 1000.0])
		arena.queue_free()
		await get_tree().process_frame
		await get_tree().physics_frame
		await get_tree().physics_frame
		var gone := space.intersect_ray(PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 3.0, probe + Vector3.DOWN * 1.0)).is_empty() and WorldSync.world == null
		if not (shapes_ok and look_ok and lava_ok and bounds_ok and spawn_ok and ground_ok and refill_ok and view_ok and lava_ground and gone):
			problems.append("%s: shapes %s look %s lava %s bounds %s spawns %s ground %s refill %s view %s lava ground %s gone %s" % [family, shapes_ok, look_ok,
				lava_ok, bounds_ok, spawn_ok, ground_ok, refill_ok, view_ok, lava_ground, gone])
		built += 1
	cfg.topology_weights = saved
	check(problems.is_empty() and built == GenTopologyStage.FAMILY_IDS.size(),
		"generated arena: every family builds its spawns, stations, views, lava, bounds, gravity, look and collision and leaves nothing after teardown (build %s)%s" % [", ".join(timings),
		"" if problems.is_empty() else ": " + "; ".join(problems)])
	# Repeated builds of the same arena: objects, nodes, resources and orphans return to the same
	# counts (shared biome, lava and pad materials are created by the first build).
	var again := ArenaGenerator.standard().generate(GenDescriptor.create(5301, 6))
	var counts: Array = []
	for cycle in 5:
		var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
		arena.setup(again.descriptor, again.definition)
		add_child(arena)
		await get_tree().physics_frame
		arena.queue_free()
		await get_tree().process_frame
		await get_tree().physics_frame
		counts.append([Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
	var steady: Array = counts[1]
	var last: Array = counts[-1]
	check(again.ok() and int(last[1]) == int(steady[1]) and int(last[2]) == int(steady[2]) and int(last[3]) == int(steady[3]) and int(last[0]) <= int(steady[0]) + 8,
		"generated arena: five builds and teardowns of one arena leave the object, node, resource and orphan counts unchanged (%s)" % str(counts))
	# Definitions the arena cannot build.
	var good := again.definition
	var refused := [good.merged({spawns = []}, true), good.merged({bounds = {center = Vector3.ZERO, size = Vector3(-1, 1, 1)}}, true),
		good.merged({gravity = NAN}, true), good.merged({terrain = [{kind = "box"}]}, true), {biome = "grassland"}]
	var reasons := refused.map(func(d: Dictionary) -> String: return GeneratedArena.definition_error(d))
	check(GeneratedArena.definition_error(good) == "" and reasons.all(func(r: String) -> bool: return r != ""),
		"generated arena: incomplete definitions are refused (%s)" % str(reasons))
	# The default respawn view of a hand-made map: behind and above the spawn, looking at the chest.
	var graybox := (load("res://world/graybox/graybox_arena.tscn") as PackedScene).instantiate() as MatchWorld
	add_child(graybox)
	var at0 := graybox.spawn_transform(0)
	var v0 := graybox.respawn_view(0)
	var target := at0.origin + Vector3.UP * (GenSpawnStage.VIEW_TARGET - GenSpawnStage.LIFT)
	check(is_equal_approx(v0.origin.y - at0.origin.y, GenSpawnStage.VIEW_UP) and (v0.origin - at0.origin).dot(at0.basis.z) > 4.0
		and (-v0.basis.z).dot((target - v0.origin).normalized()) > 0.999, "generated arena: the default respawn view of a hand-made map (%s)" % str(v0.origin - at0.origin))
	graybox.queue_free()
	await get_tree().process_frame
	# ArenaLoader: generation off the frame (frames keep running), the same arena as a direct
	# generation, reproduction of a resolved descriptor, scenes, cancel and refusals.
	var request := GenDescriptor.create(5302, 4)
	var direct := ArenaGenerator.standard().generate(request)
	var outcome := await _load_arena({serial = 1, scene = GeneratedArena.SCENE, descriptor = request.to_bytes()})
	var world := outcome[0] as GeneratedArena
	check(world != null and outcome[1] == "" and world.descriptor.signature == direct.descriptor.signature and int(outcome[2]) >= 3
		and float(outcome[3]) > 0.0 and world.generation_summary == world.generation_summary.strip_edges() and world.generation_summary.contains("seed "),
		"generated arena: the loader generates on a worker while frames run (%d frames, %.0f ms generation, %.0f ms nodes) and builds the same arena" % [int(outcome[2]),
			float(outcome[3]), float(outcome[4])])
	if world != null:
		world.free()
	var replayed := await _load_arena({serial = 2, scene = GeneratedArena.SCENE, descriptor = direct.descriptor.to_bytes()})
	check(replayed[0] is GeneratedArena and (replayed[0] as GeneratedArena).descriptor.signature == direct.descriptor.signature
		and (replayed[0] as GeneratedArena).descriptor.attempt == direct.descriptor.attempt,
		"generated arena: the loader reproduces a resolved descriptor (%s)" % str(replayed[1]))
	if replayed[0] != null:
		(replayed[0] as Node).free()
	var scene_load := await _load_arena({serial = 3, scene = "res://world/graybox/graybox_arena.tscn"})
	check(scene_load[0] is MatchWorld and not scene_load[0] is GeneratedArena and (scene_load[0] as Node).scene_file_path == "res://world/graybox/graybox_arena.tscn",
		"generated arena: the loader loads a hand-made scene (%s)" % str(scene_load[1]))
	if scene_load[0] != null:
		(scene_load[0] as Node).free()
	var bad_bytes := request.to_bytes()
	bad_bytes[0] = 99
	var bad := await _load_arena({serial = 4, scene = GeneratedArena.SCENE, descriptor = bad_bytes})
	var missing := await _load_arena({serial = 5, scene = GeneratedArena.SCENE})
	check(bad[0] == null and str(bad[1]).contains("descriptor") and missing[0] == null and str(missing[1]) != "",
		"generated arena: the loader refuses a broken descriptor and a generated scene without one (%s | %s)" % [bad[1], missing[1]])
	var emitted := [0]
	var cancelled := ArenaLoader.new()
	cancelled.finished.connect(func(_w: MatchWorld, _e: String) -> void: emitted[0] += 1)
	add_child(cancelled)
	cancelled.start({serial = 6, scene = GeneratedArena.SCENE, descriptor = GenDescriptor.create(5303, 8).to_bytes()})
	await get_tree().process_frame
	cancelled.cancel()
	var waited := 0
	var deadline := Time.get_ticks_msec() + 20000
	while is_instance_valid(cancelled) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		waited += 1
	check(not is_instance_valid(cancelled) and emitted[0] == 0 and WorldSync.world == null,
		"generated arena: a cancelled load finishes its generation in the background, delivers nothing and frees itself (%d frames)" % waited)


## PBZ-089 (GEN-17): the wire form of an arena layout (ArenaLayout): an arena survives encoding,
## chunking and decoding with its signature; hostile forms are refused before anything is built.
func test_arena_layout() -> void:
	var made := ArenaGenerator.standard().generate(GenDescriptor.create(8901, 6))
	var sig := made.descriptor.signature
	var raw_size := var_to_bytes(made.definition).size()
	var bytes := ArenaLayout.encode(made.definition)
	var chunks := SnapshotTransfer.split(bytes, 5)
	var receiver := SnapshotTransfer.Receiver.new()
	var status := SnapshotTransfer.Status.PROGRESS
	for chunk in chunks:
		status = receiver.push(chunk, 0)
	var back := ArenaLayout.decode(receiver.result(), sig)
	check(made.ok() and not bytes.is_empty() and status == SnapshotTransfer.Status.COMPLETE and back.has("definition")
		and CanonicalWriter.signature_of(back.definition) == sig and bytes.size() < raw_size,
		"layout: an arena survives encoding, chunking and decoding with its signature (%d bytes in %d chunks, %d encoded)" % [bytes.size(),
		chunks.size(), raw_size])
	var huge := bytes.duplicate()
	huge.encode_u32(0, ArenaLayout.MAX_ENCODED + 1)
	var zero := bytes.duplicate()
	zero.encode_u32(0, 0)
	var lies := bytes.duplicate()
	lies.encode_u32(0, bytes.decode_u32(0) + 10)
	var oversized := PackedByteArray()
	oversized.resize(SnapshotTransfer.MAX_TOTAL + 1)
	var hostile := {
		empty = PackedByteArray(), header_only = PackedByteArray([0, 0, 0, 0]), huge = huge, zero = zero, lies = lies,
		truncated = bytes.slice(0, bytes.size() >> 1), garbage = PackedByteArray(range(256)), oversized = oversized,
		list = _layout_of(var_to_bytes([1, 2, 3])), not_arena = _layout_of(var_to_bytes({biome = 5})),
		with_object = _layout_of(var_to_bytes_with_objects({biome = "rocky", thing = RefCounted.new()})),
	}
	var refused := PackedStringArray()
	for key: String in hostile:
		var got := ArenaLayout.decode(hostile[key], sig)
		if got.has("error") and not got.has("definition"):
			refused.append(key)
	var wrong_sig := ArenaLayout.decode(bytes, PackedByteArray(range(16)))
	var no_sig := ArenaLayout.decode(bytes, PackedByteArray())
	var too_big := ArenaLayout.encode({blob = "x".repeat(ArenaLayout.MAX_ENCODED)})
	check(refused.size() == hostile.size() and str(wrong_sig.get("error", "")).contains("signature") and no_sig.has("error") and too_big.is_empty(),
		"layout: %d of %d hostile forms refused, another signature and none refused, an oversized definition not encoded (%s)" % [refused.size(),
		hostile.size(), str(wrong_sig.get("error", ""))])


## Header + Zstandard of `raw` (a hand-made layout for hostile cases).
func _layout_of(raw: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(ArenaLayout.HEADER)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


## PBZ-089 (GEN-01, GEN-04, GEN-17): ArenaLoader's verification against the host's resolution,
## with a scripted arbiter: a client builds its own result only when it equals the resolved
## descriptor, after waiting for it; a mismatch gets the host's layout once; a refused or late
## layout, or no resolution, fails the load through the arbiter; a replaced request is
## reproduced; the host's loader follows host_resolved (a new seed, giving up) and a client
## promoted while it waits decides the arena itself.
func test_arena_verification() -> void:
	var gen := ArenaGenerator.standard()
	var request := GenDescriptor.create(8902, 4)
	var host_made := gen.generate(request)
	var host_bytes := host_made.descriptor.to_bytes()
	var other := GenDescriptor.create(8903, 4)
	var other_made := gen.generate(other)
	var G := ArenaLoader.Stage.GENERATING
	var C := ArenaLoader.Stage.CHECKING
	var T := ArenaLoader.Stage.TRANSFERRING
	var record := func(serial: int, d: GenDescriptor) -> Dictionary:
		return {serial = serial, scene = GeneratedArena.SCENE, descriptor = d.to_bytes()}
	# The client's own result, once the host's resolution arrives.
	var f1 := FakeArbiter.new()
	var waited := [0]
	var r1 := await _verify_load(record.call(41, request), f1, func(_frame: int) -> void:
			if f1.stages.has(C) and f1.resolved.is_empty():
				waited[0] += 1
				if waited[0] >= 5:
					f1.resolved = host_bytes)
	var w1 := r1.world as GeneratedArena
	check(w1 != null and r1.error == "" and w1.descriptor.to_bytes() == host_bytes and not w1.from_layout and f1.requests == 0
		and f1.stages == [G, C] and waited[0] >= 5 and f1.failures.is_empty(),
		"verification: a client builds its own result once the host's identical resolution arrives (waited %d frames; %s)" % [waited[0], r1.error])
	_free_world(r1)
	# A mismatch (simulated): one layout request, the host's layout is built.
	ArenaLoader.test_mismatch = [42]
	var f2 := FakeArbiter.new()
	f2.resolved = host_bytes
	var r2 := await _verify_load(record.call(42, request), f2, func(_frame: int) -> void:
			if f2.requests > 0 and f2.layout_answer.is_empty():
				f2.layout_answer = {definition = host_made.definition, bytes = 4321})
	var w2 := r2.world as GeneratedArena
	check(w2 != null and w2.from_layout and r2.from_layout and w2.descriptor.to_bytes() == host_bytes and f2.requests == 1 and f2.stages == [G, C, T]
		and ArenaLoader.test_mismatch.is_empty() and str(r2.mismatch).contains("simulated") and w2.generation_summary.contains("layout received"),
		"verification: a mismatch builds the host's layout after one request (%s)" % (w2.generation_summary if w2 else str(r2.error)))
	_free_world(r2)
	# A real mismatch (the host resolved another signature) whose layout is refused: an explicit failure.
	var f3 := FakeArbiter.new()
	f3.resolved = request.resolved(host_made.descriptor.attempt, host_made.descriptor.fallback, PackedByteArray(range(16))).to_bytes()
	f3.layout_answer = {serial = 43, error = "refused: test"}
	var r3 := await _verify_load(record.call(43, request), f3)
	check(r3.world == null and str(r3.error).contains("refused: test") and f3.requests == 1 and f3.failures.size() == 1
		and int(f3.failures[0][0]) == 43 and str(r3.mismatch).contains("signature"),
		"verification: a signature mismatch whose layout is refused fails the load through the arbiter (%s; %s)" % [r3.error, r3.mismatch])
	# The host replaced the request (a new seed): the client reproduces the resolved arena.
	var f4 := FakeArbiter.new()
	f4.resolved = other_made.descriptor.to_bytes()
	var r4 := await _verify_load(record.call(44, request), f4)
	var w4 := r4.world as GeneratedArena
	check(w4 != null and w4.descriptor.seed_value == 8903 and w4.descriptor.to_bytes() == f4.resolved and int(r4.restarts) == 1
		and f4.stages == [G, C, G, C] and f4.requests == 0,
		"verification: a client reproduces the host's replaced request (%s)" % str(r4.error))
	_free_world(r4)
	# The host: a failed generation (simulated) gets a new seed from host_resolved, then builds it.
	ArenaLoader.test_fail_generation = 1
	var f5 := FakeArbiter.new()
	f5.host = true
	f5.answers = [{retry = other.to_bytes()}]
	var r5 := await _verify_load(record.call(45, request), f5)
	var w5 := r5.world as GeneratedArena
	check(w5 != null and w5.descriptor.seed_value == 8903 and w5.descriptor.is_resolved() and f5.host_results.size() == 2
		and not bool(f5.host_results[0][1]) and str(f5.host_results[0][2]).contains("simulated") and bool(f5.host_results[1][1])
		and ArenaLoader.test_fail_generation == 0 and f5.stages == [G, G],
		"verification: the host's failed seed is replaced through host_resolved and the new one built (%s)" % str(f5.host_results))
	_free_world(r5)
	# The host gives up: an explicit error through the arbiter.
	var f6 := FakeArbiter.new()
	f6.host = true
	f6.answers = [{error = "no playable arena (test)"}]
	var r6 := await _verify_load(record.call(46, request), f6)
	check(r6.world == null and r6.error == "no playable arena (test)" and f6.failures.size() == 1,
		"verification: the host's loader stops when no playable arena is left")
	# Promoted while waiting for the resolution: this PC decides the arena.
	var f7 := FakeArbiter.new()
	var r7 := await _verify_load(record.call(47, request), f7, func(_frame: int) -> void:
			if f7.stages.has(C):
				f7.host = true)
	var w7 := r7.world as GeneratedArena
	check(w7 != null and f7.host_results.size() == 1 and w7.descriptor.to_bytes() == host_bytes and f7.requests == 0,
		"verification: a client promoted while it waits decides the arena with its own result (%s)" % str(r7.error))
	_free_world(r7)
	# No resolution, no layout: bounded waits.
	var f8 := FakeArbiter.new()
	var r8 := await _verify_load(record.call(48, request), f8, Callable(), 300)
	ArenaLoader.test_mismatch = [49]
	var f9 := FakeArbiter.new()
	f9.resolved = host_bytes
	var r9 := await _verify_load(record.call(49, request), f9, Callable(), 20000, 300)
	var f10 := FakeArbiter.new()
	f10.resolved = PackedByteArray([1, 2, 3])
	var r10 := await _verify_load(record.call(50, request), f10)
	ArenaLoader.test_mismatch = []
	check(str(r8.error).contains("did not confirm") and str(r9.error).contains("did not arrive") and f9.requests == 1
		and str(r10.error).contains("invalid") and f8.failures.size() == 1 and f9.failures.size() == 1 and f10.failures.size() == 1,
		"verification: no resolution, no layout or an invalid resolution end the load with an error (%s | %s | %s)" % [r8.error, r9.error, r10.error])


## Runs an ArenaLoader with `arbiter` on `record`; `on_frame(frame)` runs every frame while it loads.
## {world, error, from_layout, restarts, mismatch, frames}.
func _verify_load(record: Dictionary, arbiter: ArenaLoader.Arbiter, on_frame := Callable(), resolution_ms := 20000,
		layout_ms := 20000) -> Dictionary:
	var loader := ArenaLoader.new()
	loader.arbiter = arbiter
	loader.resolution_timeout_msec = resolution_ms
	loader.layout_timeout_msec = layout_ms
	var out := {world = null, error = "timed out", from_layout = false, restarts = 0, mismatch = "", done = false}
	loader.finished.connect(func(w: MatchWorld, e: String) -> void:
		out.world = w
		out.error = e
		out.from_layout = loader.from_layout
		out.restarts = loader.restarts
		out.mismatch = loader.mismatch
		out.done = true)
	add_child(loader)
	loader.start(record)
	var frames := 0
	var deadline := Time.get_ticks_msec() + 30000
	while not out.done and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		frames += 1
		if on_frame.is_valid():
			on_frame.call(frames)
	out.frames = frames
	return out


func _free_world(load_result: Dictionary) -> void:
	if load_result.world is Node:
		(load_result.world as Node).free()


## PBZ-089 (GEN-04, GEN-14, GEN-17): MatchArena's resolution and transfer, host and client: the
## host's own result resolves the arena (replicated, valid); the host serves its layout in chunks
## that a client reassembles and verifies; another arena's layout and broken chunks are rejected;
## each player's loading stage shows in the loading line; a failed seed is replaced in place a
## bounded number of times, a resolved arena the host cannot build by a new arena; a client's
## second failure of one arena leaves instead of reconnecting again.
func test_arena_resolution() -> void:
	var A := MatchArena
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_user := Online.provider.local_user_id if Online.provider else ""
	var saved_seed := MatchArena.test_seed
	var saved_match := Session.match_id
	var saved_timings := MatchPhases.test_timings.duplicate()
	if Online.provider:
		Online.provider.local_user_id = "ua"
	var me := Session.local_user_id()
	Session.roster.clear()
	for entry: Array in [[me, 0], ["ub", 1], ["uc", 2]]:
		Session.roster[str(entry[0])] = {user_id = str(entry[0]), name = "n-" + str(entry[0]), order = int(entry[1])}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Session.match_id = 5150
	MatchArena.test_seed = 8910
	MatchPhases.test_timings = {arena = 30.0}
	A._reset_state()
	var requested: Array = []
	var on_requested := func(arena: Dictionary) -> void: requested.append(int(arena.serial))
	A.arena_requested.connect(on_requested)
	var resolved_before := int(A.stats.resolved)
	var chat_before := Session.chat_history.size()
	A._host_new_arena(false)
	var first := A.serial
	var request := GenDescriptor.from_bytes(A.descriptor)
	var unresolved := A.resolution(first).is_empty()
	var made := ArenaGenerator.standard().generate(request)
	made.status = GenResult.Status.FALLBACK  # as if the fallback had been used: announced to everyone
	var answer := A.host_resolved(first, made)
	var announced := Session.chat_history.slice(chat_before).any(func(e: Dictionary) -> bool:
			return str(e.get("kind", "")) == "system" and str(e.get("text", "")).contains("fallback"))
	check(unresolved and answer.is_empty() and A.resolution(first) == made.descriptor.to_bytes() and A.resolution(first + 1).is_empty()
		and int(A.stats.resolved) == resolved_before + 1 and MatchArena.validate(A._capture_state()) == "" and A.describe().contains("resolved")
		and announced,
		"resolution: the host's own result resolves the arena's request, a fallback is announced to everyone (%s)" % A.describe())
	# The host's layout: chunks that reassemble into the resolved arena; refusals with a reason.
	var chunks: Variant = A.host_layout_chunks(first)
	var receiver := SnapshotTransfer.Receiver.new()
	var layout_bytes := PackedByteArray()
	if chunks is Array:
		for chunk: PackedByteArray in chunks:
			receiver.push(chunk, 0)
		layout_bytes = receiver.result()
	var decoded := ArenaLayout.decode(layout_bytes, made.descriptor.signature)
	var stale_refused: Variant = A.host_layout_chunks(first + 1)
	MatchArena.test_refuse_layout = true
	var test_refused: Variant = A.host_layout_chunks(first)
	MatchArena.test_refuse_layout = false
	check(chunks is Array and decoded.has("definition") and stale_refused is String and test_refused is String,
		"resolution: the host serves its resolved arena's layout in chunks; another arena or a refusal gives a reason (%s)" % str(stale_refused))
	# Loading stages in the loading line; a loaded player has none.
	A._host_progress("ub", ArenaLoader.Stage.TRANSFERRING)
	A._host_progress("uc", ArenaLoader.Stage.GENERATING)
	var line := A.waiting_text()
	var valid_with_progress := MatchArena.validate(A._capture_state()) == ""
	A._host_mark("ub")
	check(line.contains("n-ub (receiving the layout)") and line.contains("n-uc (generating)") and valid_with_progress
		and not A.progress.has("ub") and A.progress.has("uc"),
		"resolution: each loading player's stage shows in the loading line (%s)" % line)
	# A client: the replicated resolution, the layout completing into the arena, rejected transfers.
	var host_state: Dictionary = A._capture_state()
	Session.is_host = false
	A._restore_state(host_state, false)
	A._layout_wanted = first
	A._layout_result = {}
	A._layout_receiver = SnapshotTransfer.Receiver.new()
	for chunk: Variant in (chunks if chunks is Array else []):
		A.receive_layout_chunk(chunk)
	var got := A.layout(first)
	var not_this := A.layout(first + 1)
	var wrong := ArenaGenerator.standard().generate(GenDescriptor.create(8911, 3))
	A._layout_result = {}
	A._layout_receiver = SnapshotTransfer.Receiver.new()
	for chunk in SnapshotTransfer.split(ArenaLayout.encode(wrong.definition), 77):
		A.receive_layout_chunk(chunk)
	var wrong_got := A.layout(first)
	A._layout_result = {}
	A._layout_receiver = SnapshotTransfer.Receiver.new()
	A.receive_layout_chunk(PackedByteArray([1, 2, 3]))
	var broken_got := A.layout(first)
	A.request_layout(first)
	var offline := A.layout(first)
	check(got.has("definition") and int(got.get("bytes", 0)) == layout_bytes.size() and not_this.is_empty()
		and CanonicalWriter.signature_of(got.get("definition", {})) == made.descriptor.signature
		and str(wrong_got.get("error", "")).contains("signature") and broken_got.has("error") and str(offline.get("error", "")).contains("no connection"),
		"resolution: a client verifies the received layout against the resolution; another arena's, a broken chunk and no host are errors (%s | %s)" % [
		str(wrong_got.get("error", "")), str(broken_got.get("error", ""))])
	# The failure policy: never a second reconnection for the same arena, none during the match load.
	A._failed_key = ""
	var first_action := A.failure_action(first)
	var second_action := A.failure_action(first)
	Session.state = Session.State.LOADING
	var match_load_action := A.failure_action(first + 5)
	Session.state = Session.State.ACTIVE
	A._failed_key = ""
	check(first_action in ["reconnect", "leave"] and second_action == "leave" and match_load_action == "leave",
		"resolution: a client's failed arena reconnects at most once, never during the match load (%s, %s, %s)" % [first_action, second_action, match_load_action])
	# Host: a failed seed is replaced in place (same arena) at most MAX_REGENERATIONS times.
	Session.is_host = true
	A._host_new_arena(false)
	var second := A.serial
	var original := A.descriptor
	var answers: Array = []
	for k in MatchArena.MAX_REGENERATIONS + 1:
		var failed := GenResult.new()
		failed.descriptor = GenDescriptor.from_bytes(A.descriptor)
		failed.error = "test failure %d" % k
		answers.append(A.host_resolved(second, failed))
	var retried := answers.slice(0, MatchArena.MAX_REGENERATIONS).all(func(a: Dictionary) -> bool: return a.has("retry"))
	var new_seed: bool = retried and GenDescriptor.from_bytes(answers[0].retry).seed_value != GenDescriptor.from_bytes(original).seed_value
	var another := A.host_resolved(second, wrong)
	check(A.serial == second and retried and new_seed and (answers[-1] as Dictionary).has("error") and not GenDescriptor.from_bytes(A.descriptor).is_resolved()
		and A.regenerations == MatchArena.MAX_REGENERATIONS + 1 and another.get("retry", PackedByteArray()) == A.descriptor,
		"resolution: a failed seed gets a new seed in place %d times, then the host gives up; another request's result is regenerated (%s)" % [
		MatchArena.MAX_REGENERATIONS, str(answers[-1].get("error", ""))])
	# Host: a resolved arena it cannot build (a new host's mismatch) is replaced by a new arena.
	A._host_new_arena(false)
	var third := A.serial
	var third_made := ArenaGenerator.standard().generate(GenDescriptor.from_bytes(A.descriptor))
	A.host_resolved(third, third_made)
	requested.clear()
	var corrupt := GenResult.new()
	corrupt.descriptor = GenDescriptor.from_bytes(A.descriptor)
	corrupt.error = "signature mismatch (test)"
	var replaced := A.host_resolved(third, corrupt)
	var stale := A.host_resolved(third, third_made)
	check(replaced.has("error") and A.serial == third + 1 and requested == [third + 1] and A.regenerations == 1 and A.resolution(third + 1).is_empty()
		and stale.is_empty(),
		"resolution: a resolved arena the host cannot build is replaced by a new arena for everyone (requested %s)" % str(requested))
	A.arena_requested.disconnect(on_requested)
	A._reset_state()
	A._failed_key = ""
	MatchArena.test_seed = saved_seed
	MatchPhases.test_timings = saved_timings
	Session.match_id = saved_match
	Session.is_host = was_host
	Session.state = was_state
	Session.roster = saved_roster
	if Online.provider:
		Online.provider.local_user_id = saved_user
	GameState.ids.restore(saved_ids)
	WorldSync.clear_teleport_carry()


## PBZ-094 (GEN-08, MOV-10): ice sheets and water basins. The densities are generation profile
## values; with ice and water forced on every family generates; each record is valid with its
## terrain pieces (a slippery "ice" prism flush with level natural ground; a stone rim with steps),
## basins lie outside the main area, every feature keeps clear of lava, the others, access points
## and spawn stations, and every basin floor is in the walking component of the main area (entered
## and left by walking at any gravity); placement is deterministic, chance 0 and the fallback place
## none; malformed records are refused; the built arena holds one water volume per basin that
## MovementEnvironment samples, and ice sheets read as a slippery floor.
func test_gen_features() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var keys_ok := true
	for key: String in ["ice_chance", "ice_snow_chance", "ice_max_patches", "water_chance", "water_max_pools", "wind_chance", "wind_max_zones",
			"fan_chance", "fan_max_units"]:
		keys_ok = keys_ok and values.has(key) and values[key] == cfg.get(key)
	keys_ok = keys_ok and values.get("force_range") == cfg.fan_acceleration_range
	var bad := cfg.duplicate() as BalanceConfig
	bad.ice_chance = 1.5
	bad.water_max_pools = 17
	bad.wind_chance = -0.1
	bad.fan_max_units = -1
	bad.fan_acceleration_range = Vector2(5.0, 2.0)
	var refused := " | ".join(bad.validate())
	check(keys_ok and refused.contains("ice_chance") and refused.contains("water_max_pools") and refused.contains("wind_chance")
		and refused.contains("fan_max_units") and refused.contains("fan_acceleration_range"),
		"features: densities and the airflow range in the generation profile, out-of-range values refused")
	# PBZ-095: fans only where they never lift a standing player and still matter.
	var base_g := cfg.gravity
	var fan_gravity := PackedStringArray()
	for m: float in cfg.gravity_multipliers:
		if GenFeatureStage.fans_suit(cfg.fan_acceleration_range, base_g * m):
			fan_gravity.append(GenSelectionStage.gravity_text(m))
	check(fan_gravity == PackedStringArray(["0.5", "1", "1.5"]) and not GenFeatureStage.fans_suit(Vector2(3, 10), 0.0)
		and not GenFeatureStage.fans_suit(Vector2(3, 10), NAN),
		"features: fans suit the gravities ×%s of the table (not ×0.1, where any fan lifts, nor ×2.5, where it barely helps)" % ", ×".join(fan_gravity))
	var saved := [cfg.ice_chance, cfg.ice_snow_chance, cfg.water_chance, cfg.topology_weights, cfg.wind_chance, cfg.fan_chance]
	cfg.ice_chance = 1.0
	cfg.ice_snow_chance = 1.0
	cfg.water_chance = 1.0
	cfg.wind_chance = 1.0
	cfg.fan_chance = 1.0
	var problems: PackedStringArray = []
	var counts := {}
	var sample_water: GenResult = null
	var sample_ice: GenResult = null
	var sample_air: GenResult = null
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for s in 5:
			var d := GenDescriptor.create(61000 + index * 101 + s * 13, 2 + (index + s) % 7)
			var result := gen.generate(d)
			if not result.ok() or result.status == GenResult.Status.FALLBACK:
				problems.append("%s seed %d: %s %s" % [family, d.seed_value, GenResult.Status.keys()[result.status], result.error])
				continue
			var why := _features_problem(result.definition)
			# PBZ-098: platforms and bridges among the forced features keep their own swept-volume rules.
			if why == "":
				why = _platforms_problem(result.definition, {away = 0, platforms = 0})
			if why == "":
				why = _collapses_problem(result.definition, {away = 0, tiles = 0, timers = 0, bridges = 0})
			if why != "":
				problems.append("%s seed %d: %s" % [family, d.seed_value, why])
			var features: Array = result.definition["features"]
			for f: Dictionary in features:
				counts[f["kind"]] = int(counts.get(f["kind"], 0)) + 1
			if sample_water == null and not FeatureKit.of_kind(features, "water").is_empty():
				sample_water = result
			if sample_ice == null and not FeatureKit.of_kind(features, "ice").is_empty():
				sample_ice = result
			if sample_air == null and not FeatureKit.of_kind(features, "wind").is_empty() and not FeatureKit.of_kind(features, "fan").is_empty():
				sample_air = result
			var arena_g := cfg.gravity * float(result.definition["gravity"])
			if not FeatureKit.of_kind(features, "fan").is_empty() and not GenFeatureStage.fans_suit(cfg.fan_acceleration_range, arena_g):
				problems.append("%s seed %d: fans at gravity %.1f" % [family, d.seed_value, arena_g])
			if s == 0 and str(gen.generate(d).definition) != str(result.definition):
				problems.append("%s seed %d: not deterministic" % [family, d.seed_value])
	cfg.topology_weights = saved[3]
	check(problems.is_empty() and sample_water != null and sample_ice != null and sample_air != null,
		"features: every family generates with ice, water, wind and fans forced on; records, pieces, clearances and walking access hold (%s) %s" % [str(counts), "; ".join(problems)])
	if sample_water == null or sample_ice == null or sample_air == null:
		_restore_feature_chances(cfg, saved)
		return
	# None: chance 0, and the fallback.
	cfg.ice_chance = 0.0
	cfg.ice_snow_chance = 0.0
	cfg.water_chance = 0.0
	cfg.wind_chance = 0.0
	cfg.fan_chance = 0.0
	var none := ArenaGenerator.standard().generate(GenDescriptor.create(61005, 4))
	_restore_feature_chances(cfg, saved)
	var ctx := GenContext.create(GenDescriptor.create(61005, 4), 0, true, 1000000)
	ctx.values = cfg.generation_values()
	ctx.definition = {terrain = [TerrainKit.box(Vector3.ZERO, Vector3(20, 1, 20))], bounds = {center = Vector3.ZERO, size = Vector3(70, 60, 70)},
		size = {diameter = 20.0}, hazards = []}
	var fallback_why := GenFeatureStage.new().run(ctx)
	var none_kinds := (none.definition["features"] as Array).filter(func(f: Dictionary) -> bool: return str(f["kind"]) in ["ice", "water", "wind", "fan"])
	check(none.ok() and none_kinds.is_empty() and fallback_why == "" and (ctx.definition["features"] as Array).is_empty()
		and (ctx.definition["terrain"] as Array).size() == 1,
		"features: chance 0 and the fallback place none")
	# Records: malformed ones are refused, and a definition carrying them is not built.
	var ice := FeatureKit.ice("ice0", Vector3(0, 0.05, 0), [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)])
	var water := FeatureKit.water("water0", Vector3(10, 0, 0), Vector3(5, 0.8, 4), 0.3)
	var wind := FeatureKit.wind("wind0", Vector3(-20, 0, 0), Vector3(6, 4, 10), PI * 0.5, 5.0)
	var fan := FeatureKit.fan("fan0", Vector3(0, 0.25, 20), Vector3(2.5, 8, 2.5), 0.0, 9.0)
	var hostile: Array = [
		[FeatureKit.wind("w", Vector3.ZERO, Vector3(6, 4, 10), 0.0, 0.0)], [FeatureKit.fan("f", Vector3.ZERO, Vector3(2.5, 25, 2.5), 0.0, 9.0)],
		[FeatureKit.fan("f", Vector3.ZERO, Vector3(2.5, 8, 2.5), 0.0, INF)], [{id = "w", kind = "wind", center = Vector3.ZERO, size = Vector3(6, 4, 10), yaw = 0.0}],
		[ice, ice], [{id = "x", kind = "lava", center = Vector3.ZERO}], [FeatureKit.water("w", Vector3.ZERO, Vector3(5, 4, 4), 0.0)],
		[FeatureKit.water("w", Vector3.ZERO, Vector3(-1, 0.8, 4), 0.0)], [FeatureKit.ice("i", Vector3.ZERO, [Vector2(0, 0), Vector2(1, 1)])],
		[FeatureKit.ice("i", Vector3.ZERO, [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1)])], [{id = "w", kind = "water", center = Vector3(NAN, 0, 0),
		size = Vector3(5, 0.8, 4), yaw = 0.0}], ["water"]]
	var refused_all := FeatureKit.features_error([ice, water, wind, fan]) == ""
	for list: Array in hostile:
		refused_all = refused_all and FeatureKit.features_error(list) != ""
	var built := sample_water.definition.duplicate(true)
	built["features"] = [ice, ice]
	check(refused_all and GeneratedArena.definition_error(built).begins_with("features:") and FeatureKit.in_water(water, Vector3(10, 0.4, 0))
		and not FeatureKit.in_water(water, Vector3(10, 0.9, 0)) and FeatureKit.on_ice(ice, Vector2(0.2, 0.2)) and not FeatureKit.on_ice(ice, Vector2(2, 0))
		and FeatureKit.in_airflow(wind, Vector3(-15.1, 3.9, 2.9)) and not FeatureKit.in_airflow(wind, Vector3(-20, 4.1, 0)) and not FeatureKit.in_airflow(wind, Vector3(-20, 1, 3.1))
		and FeatureKit.airflow_direction(wind).distance_to(Vector3.LEFT) < 0.001 and FeatureKit.airflow_direction(fan).is_equal_approx(Vector3.UP)
		and FeatureKit.in_airflow(fan, Vector3(0, 8.2, 20)) and not FeatureKit.in_airflow(fan, Vector3(0, 0.2, 20)) and not FeatureKit.in_airflow(water, Vector3(10, 0.4, 0)),
		"features: valid records accepted, %d malformed lists refused, an arena with them is not built" % hostile.size())
	# Built: a water volume per basin, sampled as water; ice sheets read as slippery.
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var setup_why := arena.setup(sample_water.descriptor, sample_water.definition, sample_water.summary())
	add_child(arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := arena.get_world_3d().direct_space_state
	var basins := FeatureKit.of_kind(sample_water.definition["features"], "water")
	var volumes_ok := arena.get_node("Features").get_children().filter(func(n: Node) -> bool: return n is WaterVolume).size() == basins.size()
	for basin: Dictionary in basins:
		var volume := arena.get_node_or_null("Features/Water_%s" % str(basin["id"])) as WaterVolume
		var floor_at: Vector3 = basin["center"]
		volumes_ok = (volumes_ok and volume != null and ((volume.get_child(0) as CollisionShape3D).shape as BoxShape3D).size.is_equal_approx(basin["size"])
			and MovementEnvironment.sample(space, floor_at + Vector3.UP * 0.05).water
			and not MovementEnvironment.sample(space, floor_at + Vector3.UP * (GenFeatureStage.RIM_HEIGHT + 0.1)).water)
	var spawn_dry := not MovementEnvironment.sample(space, arena.spawn_transform(0).origin).water
	var ground_plain := not MovementEnvironment.surface_below(space, arena.spawn_transform(0).origin, PlayerCharacter.WORLD_LAYER).slippery
	arena.queue_free()
	await get_tree().process_frame
	var ice_ok := sample_ice != null
	if ice_ok:
		var ice_arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
		ice_ok = ice_arena.setup(sample_ice.descriptor, sample_ice.definition, sample_ice.summary()) == ""
		add_child(ice_arena)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var ice_space := ice_arena.get_world_3d().direct_space_state
		for sheet: Dictionary in FeatureKit.of_kind(sample_ice.definition["features"], "ice"):
			var hit := ice_space.intersect_ray(PhysicsRayQueryParameters3D.create((sheet["center"] as Vector3) + Vector3.UP * 2.0, (sheet["center"] as Vector3) + Vector3.DOWN))
			ice_ok = (ice_ok and MovementEnvironment.surface_below(ice_space, sheet["center"], PlayerCharacter.WORLD_LAYER).slippery and not hit.is_empty()
				and absf((hit.position as Vector3).y - (sheet["center"] as Vector3).y) < 0.01)
		ice_arena.queue_free()
		await get_tree().process_frame
	# Built: a ForceVolume per wind zone and fan, sampled with the record's acceleration inside and
	# nothing outside; fan housings are terrain.
	var air_arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var air_ok := air_arena.setup(sample_air.descriptor, sample_air.definition, sample_air.summary()) == ""
	add_child(air_arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var air_space := air_arena.get_world_3d().direct_space_state
	var airflow := GeneratedArena.arena_airflow(sample_air.definition["features"])
	for record: Dictionary in airflow:
		var fan_kind := str(record["kind"]) == "fan"
		var node := air_arena.get_node_or_null("Features/%s_%s" % ["Fan" if fan_kind else "Wind", str(record["id"])]) as ForceVolume
		var c: Vector3 = record["center"]
		var s: Vector3 = record["size"]
		var expected := FeatureKit.airflow_direction(record) * clampf(float(record["strength"]), cfg.fan_acceleration_range.x, cfg.fan_acceleration_range.y)
		var inside := MovementEnvironment.sample(air_space, c + Vector3.UP * 0.2).force
		var above := MovementEnvironment.sample(air_space, c + Vector3.UP * (s.y + 0.2)).force
		var hit := air_space.intersect_ray(PhysicsRayQueryParameters3D.create(c + Vector3.UP * 0.5, c + Vector3.DOWN * 0.5))
		air_ok = (air_ok and node != null and node.kind == (ForceVolume.Kind.FAN if fan_kind else ForceVolume.Kind.WIND)
			and inside.is_equal_approx(expected) and above == Vector3.ZERO
			and (not fan_kind or (not hit.is_empty() and absf((hit.position as Vector3).y - c.y) < 0.01)))
	var spawn_calm := MovementEnvironment.sample(air_space, air_arena.spawn_transform(0).origin).force == Vector3.ZERO
	air_arena.queue_free()
	await get_tree().process_frame
	check(setup_why == "" and volumes_ok and spawn_dry and ground_plain and ice_ok and air_ok and spawn_calm,
		"features: the built arena holds one sampled water volume per basin (%d), slippery ice sheets at their records' height, one ForceVolume per wind zone and fan (%d) with the record's acceleration inside only, fan housings under the updraft" % [basins.size(), airflow.size()])
	print("  features: forced on, 40 arenas: %s" % str(counts))


func _restore_feature_chances(cfg: BalanceConfig, saved: Array) -> void:
	cfg.ice_chance = saved[0]
	cfg.ice_snow_chance = saved[1]
	cfg.water_chance = saved[2]
	cfg.topology_weights = saved[3]
	cfg.wind_chance = saved[4]
	cfg.fan_chance = saved[5]


## "" when the features of a generated definition keep every PBZ-094 and PBZ-095 rule, otherwise
## the first broken one. Pads, platforms and collapse bridges have their own checks (_pads_problem,
## _platforms_problem, _collapses_problem); here they count only as neighbours (PBZ-097/PBZ-098: a
## platform or a bridge by its swept path), and the level-site rule below does not apply to them
## (their docks may stand higher than the middle of their path).
func _features_problem(def: Dictionary) -> String:
	var features: Array = def["features"]
	var terrain: Array = def["terrain"]
	var problem := FeatureKit.features_error(features)
	if problem != "":
		return problem
	var next := {ice = 0, water = 0, wind = 0, fan = 0}
	for f: Dictionary in features:
		if not next.has(str(f["kind"])):
			continue
		if str(f["id"]) != "%s%d" % [f["kind"], next[f["kind"]]]:
			return "ids out of order: %s" % f["id"]
		next[f["kind"]] += 1
		var pieces := GenFeatureStage.feature_pieces(f)
		for piece: Dictionary in pieces:
			if not terrain.has(piece):
				return "%s: a piece is missing from the terrain" % f["id"]
		if f["kind"] == "ice" and (pieces[0]["surface"] != "ice" or pieces[0]["material"] != "ice"):
			return "%s: sheet is not ice" % f["id"]
		if f["kind"] == "fan":
			var arena_g := Balance.active().gravity * float(def["gravity"])
			var top: float = TerrainKit.aabb(pieces[0]).end.y
			if absf(top - float((f["center"] as Vector3).y)) > 0.01 or top - GenFeatureStage.feature_ground(f) > PlayerConfig.load_default().step_height \
					or float(f["strength"]) > arena_g * GenFeatureStage.FAN_SHARE.y + 0.01:
				return "%s: housing or strength wrong (strength %.2f at gravity %.1f)" % [f["id"], float(f["strength"]), arena_g]
		if f["kind"] == "wind":
			var range_ := Balance.active().fan_acceleration_range
			if float(f["strength"]) < range_.x - 0.01 or float(f["strength"]) > lerpf(range_.x, range_.y, GenFeatureStage.WIND_STRENGTH_SHARE.y) + 0.01:
				return "%s: strength %.2f out of the wind share" % [f["id"], float(f["strength"])]
		var c: Vector3 = f["center"]
		var c2 := Vector2(c.x, c.z)
		var reach := GenFeatureStage.feature_reach(f)
		for lava: Dictionary in def["hazards"]:
			if HazardKit.horizontal_distance(lava, c2) < reach + GenFeatureStage.FEATURE_GAP - 0.01:
				return "%s: too close to %s" % [f["id"], lava["id"]]
		for other: Dictionary in features:
			if other == f:
				continue
			if str(other["kind"]) == "platform" or str(other["kind"]) == "collapse":
				var other_ends := FeatureKit.sweep_ends(other)
				var fa := other_ends[0]
				var fb := other_ends[1]
				if (GenPlatformStage.segment_distance(c2, Vector2(fa.x, fa.z), Vector2(fb.x, fb.z))
						< reach + GenPlatformStage.slab_reach() + GenPlatformStage.FEATURE_GAP - 0.01):
					return "%s: too close to the path of %s" % [f["id"], other["id"]]
			elif c2.distance_to(Vector2((other["center"] as Vector3).x, (other["center"] as Vector3).z)) < reach + GenFeatureStage.feature_reach(other) + GenFeatureStage.FEATURE_GAP - 0.01:
				return "%s: too close to %s" % [f["id"], other["id"]]
		for p: Vector3 in GenHazardStage.access_points(def.get("topology", {})):
			if c2.distance_to(Vector2(p.x, p.z)) < reach + GenFeatureStage.ACCESS_CLEARANCE - 0.01:
				return "%s: on an access point" % f["id"]
		if f["kind"] == "water":
			var main: Dictionary = def["main_area"]
			for p: Vector3 in main["points"]:
				if c2.distance_to(Vector2(p.x, p.z)) < float(main["radius"]) + reach + GenFeatureStage.MAIN_CLEARANCE - 0.01:
					return "%s: in the main area" % f["id"]
		for spawn: Dictionary in def["spawns"]:
			var at: Vector3 = spawn["position"]
			if c2.distance_to(Vector2(at.x, at.z)) < reach + GenSpawnStage.FEATURE_CLEARANCE - 0.01:
				return "%s: spawn %s too close" % [f["id"], spawn["id"]]
	# No solid piece of the arena (the features' own pieces aside) stands on a feature or its margin.
	var own: Array = []
	for f: Dictionary in features:
		own.append_array(GenFeatureStage.feature_pieces(f))
	var raised := GenHazardStage.obstacles(terrain.filter(func(piece: Dictionary) -> bool: return not own.has(piece)))
	for f: Dictionary in features:
		if str(f["kind"]) == "platform" or str(f["kind"]) == "collapse":
			continue
		var c: Vector3 = f["center"]
		if not GenHazardStage.clear_of_obstacles(raised, Vector2(c.x, c.z), GenFeatureStage.site_reach(f) - 0.01, GenFeatureStage.feature_ground(f)):
			return "%s: a solid piece stands on or over it" % f["id"]
	# Every basin floor lies in the walking component of the main area.
	var basins := FeatureKit.of_kind(features, "water")
	if not basins.is_empty():
		var grid := GenWalkGrid.build(terrain, def["hazards"])
		var main_component := grid.main_component(def["main_area"])
		for basin: Dictionary in basins:
			var c: Vector3 = basin["center"]
			var layer := grid.top_layer(grid.cell_at(Vector2(c.x, c.z)))
			if layer < 0 or absf(grid.layer_height[layer] - c.y) > 0.05 or grid.component[layer] != main_component:
				return "%s: floor not walkable from the main area (layer %d)" % [basin["id"], layer]
	return ""


## PBZ-096 (GEN-08, MOV-10): directional launch pads: the densities and the speed range are in the
## generation profile; the ballistic solver hits its target within the speed range and lift; pads
## forced on in every family keep their site, destination, flight and clearance rules; malformed
## records are refused; the built arena launches with the record's velocity.
func test_gen_pads() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var bad := cfg.duplicate() as BalanceConfig
	bad.pad_chance = 2.0
	bad.pad_max_units = 17
	bad.launch_pad_speed_range = Vector2(30.0, 10.0)
	var refused := " | ".join(bad.validate())
	check(values.get("pad_chance") == cfg.pad_chance and values.get("pad_max_units") == cfg.pad_max_units
		and values.get("pad_speed_range") == cfg.launch_pad_speed_range and refused.contains("pad_chance") and refused.contains("pad_max_units")
		and refused.contains("launch_pad_speed_range"),
		"pads: densities and the speed range in the generation profile, out-of-range values refused")
	# Solver: both arcs reach the target within the range and lift; impossible ones are refused.
	var speeds := cfg.launch_pad_speed_range
	var solved := 0
	var solver_ok := true
	for case: Array in [[Vector3.ZERO, Vector3(12, 0, 5), 18.0], [Vector3(1, 2, 3), Vector3(-8, 6, 20), 18.0], [Vector3.ZERO, Vector3(20, -3, 0), 9.0],
			[Vector3.ZERO, Vector3(0, 1, -9), 27.0], [Vector3.ZERO, Vector3(30, 0, 30), 1.8]]:
		var from: Vector3 = case[0]
		var to: Vector3 = case[1]
		var g: float = case[2]
		for high: bool in [false, true]:
			var v := GenPadStage.solve_launch(from, to, g, speeds, high)
			if v == Vector3.ZERO:
				continue
			solved += 1
			var t := GenPadStage.descent_time(from, v, g, to.y)
			var at := from + v * t + Vector3.DOWN * 0.5 * g * t * t
			solver_ok = (solver_ok and at.distance_to(to) < 0.01 and v.length() >= speeds.x - 0.001 and v.length() <= speeds.y + 0.001
				and v.normalized().y >= LaunchPad.MIN_LIFT)
	var refused_far := GenPadStage.solve_launch(Vector3.ZERO, Vector3(80, 0, 0), 18.0, speeds, false) == Vector3.ZERO
	var refused_near := GenPadStage.solve_launch(Vector3.ZERO, Vector3(0.2, 0, 0), 18.0, speeds, false) == Vector3.ZERO
	check(solver_ok and solved >= 7 and refused_far and refused_near,
		"pads: the solver lands on its target (%d arcs) within the speed range and lift; unreachable and too-close targets refused" % solved)
	# Forced on, 5 arenas per family.
	var saved := [cfg.pad_chance, cfg.topology_weights]
	cfg.pad_chance = 1.0
	var problems: PackedStringArray = []
	var pads := 0
	var away := 0
	var sample: GenResult = null
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for s in 5:
			var d := GenDescriptor.create(63000 + index * 101 + s * 13, 2 + (index + s) % 7)
			var result := gen.generate(d)
			if not result.ok() or result.status == GenResult.Status.FALLBACK:
				problems.append("%s seed %d: %s %s" % [family, d.seed_value, GenResult.Status.keys()[result.status], result.error])
				continue
			var stats := {pads = 0, away = 0}
			var why := _pads_problem(result.definition, stats)
			if why != "":
				problems.append("%s seed %d: %s" % [family, d.seed_value, why])
			pads += int(stats["pads"])
			away += int(stats["away"])
			if sample == null and int(stats["pads"]) > 0:
				sample = result
			if s == 0 and str(gen.generate(d).definition) != str(result.definition):
				problems.append("%s seed %d: not deterministic" % [family, d.seed_value])
	cfg.topology_weights = saved[1]
	check(problems.is_empty() and sample != null and pads > 0,
		"pads: every family generates with pads forced on; sites, launches, flights, landing areas and clearances hold (%d pads, %d off the main region) %s" % [pads, away, "; ".join(problems)])
	print("  pads: forced on, 40 arenas: %d pads, %d landing off the main region" % [pads, away])
	# None: chance 0.
	cfg.pad_chance = 0.0
	var none := ArenaGenerator.standard().generate(GenDescriptor.create(63005, 4))
	cfg.pad_chance = saved[0]
	check(none.ok() and FeatureKit.of_kind(none.definition["features"], "pad").is_empty(), "pads: chance 0 places none")
	if sample == null:
		return
	# Records: malformed ones are refused.
	var good: Dictionary = FeatureKit.of_kind(sample.definition["features"], "pad")[0]
	var hostile: Array = []
	for change: Array in [["launch", Vector3(5, 0, 0)], ["launch", Vector3(0, 120, 0)], ["launch", Vector3(NAN, 5, 0)], ["target", Vector3(0, INF, 0)],
			["target", Vector3(0, 0, 1.0e6)], ["region", 3], ["size", Vector3(1.6, 25, 1.6)], ["launch", null]]:
		var record := good.duplicate()
		if change[1] == null:
			record.erase(change[0])
		else:
			record[change[0]] = change[1]
		hostile.append(record)
	var all_refused := FeatureKit.feature_error(good) == ""
	for record: Dictionary in hostile:
		all_refused = all_refused and FeatureKit.feature_error(record) != ""
	check(all_refused, "pads: a valid pad record accepted, %d malformed ones refused" % hostile.size())
	# Built: one LaunchPad per record with the record's launch, found by the environment queries.
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var setup_why := arena.setup(sample.descriptor, sample.definition, sample.summary())
	add_child(arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := arena.get_world_3d().direct_space_state
	var built_ok := setup_why == ""
	var records := FeatureKit.of_kind(sample.definition["features"], "pad")
	for record: Dictionary in records:
		var node := arena.get_node_or_null("Features/Pad_%s" % str(record["id"])) as LaunchPad
		var top: Vector3 = record["center"]
		var env := MovementEnvironment.sample(space, top)
		var near := MovementEnvironment.pads_near(space, top + Vector3(0.5, 0.0, 0.5), WorldSync.PAD_REACH)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top + Vector3.UP * 0.5, top + Vector3.DOWN * 0.5))
		built_ok = (built_ok and node != null and node.launch_velocity().distance_to(record["launch"]) < 0.01 and env.pad == node and near.has(node)
			and not hit.is_empty() and absf((hit.position as Vector3).y - top.y) < 0.01
			and (node.get_node("Landing") as Node3D).global_position.distance_to((record["target"] as Vector3) + Vector3.UP * GeneratedArena.LANDING_LIFT) < 0.01)
	arena.queue_free()
	await get_tree().process_frame
	check(built_ok, "pads: the built arena holds one LaunchPad per record (%d) launching with its velocity, found by the host's pad search, on a solid pad, with its landing ring" % records.size())


## "" when the pads of a generated definition keep every PBZ-096 rule, otherwise the first broken
## one; counts pads and pads landing off the main region into `stats`.
func _pads_problem(def: Dictionary, stats: Dictionary) -> String:
	var features: Array = def["features"]
	var records := FeatureKit.of_kind(features, "pad")
	if records.is_empty():
		return ""
	var problem := FeatureKit.features_error(features)
	if problem != "":
		return problem
	var terrain: Array = def["terrain"]
	var own: Array = []
	for record: Dictionary in records:
		own.append(GenPadStage.pad_piece(record))
	var before := _reach_terrain(def)
	var geometry := GenGeometry.of(before)
	var grid := GenWalkGrid.build(before, def["hazards"])
	var reach := GenReach.analyze(grid, grid.main_component(def["main_area"]), Balance.active().reach_movement(), float(def["gravity"]))
	var gravity := Balance.active().gravity * float(def["gravity"])
	var speeds := Balance.active().launch_pad_speed_range
	var ceiling := GenGeometry.bounds_aabb(def["bounds"]).end.y - GenPadStage.HEADROOM
	var step := PlayerConfig.load_default().step_height
	for k in records.size():
		var record: Dictionary = records[k]
		if str(record["id"]) != "pad%d" % k:
			return "ids out of order: %s" % record["id"]
		if not terrain.has(own[k]):
			return "%s: pad piece missing" % record["id"]
		var top: Vector3 = record["center"]
		var target: Vector3 = record["target"]
		var launch: Vector3 = record["launch"]
		if TerrainKit.aabb(own[k]).end.y - GenFeatureStage.feature_ground(record) > step or absf(TerrainKit.aabb(own[k]).end.y - top.y) > 0.01:
			return "%s: pad not a step at its record height" % record["id"]
		if launch.length() < speeds.x - 0.01 or launch.length() > speeds.y + 0.01 or launch.normalized().y < LaunchPad.MIN_LIFT:
			return "%s: launch %s out of range" % [record["id"], str(launch)]
		var t := GenPadStage.descent_time(top, launch, gravity, target.y)
		if is_nan(t) or FeatureKit.flight_point(record, gravity, t).distance_to(target) > 0.05:
			return "%s: the flight misses its target" % record["id"]
		var flat := Vector2(target.x - top.x, target.z - top.z).length()
		if flat < GenPadStage.DISTANCE.x - 0.01 or flat > GenPadStage.DISTANCE.y + 0.01:
			return "%s: target %.1f m away" % [record["id"], flat]
		if not GenPadStage.flight_clear(geometry, top, launch, target, gravity, ceiling):
			return "%s: the flight is blocked" % record["id"]
		var pad_layer := grid.top_layer(grid.cell_at(Vector2(top.x, top.z)))
		if pad_layer < 0 or reach.region_of_layer(pad_layer) != reach.main_region:
			return "%s: not on the main region" % record["id"]
		var land_layer := grid.top_layer(grid.cell_at(Vector2(target.x, target.z)))
		if land_layer < 0 or not GenPadStage.landing_area_ok(grid, land_layer) or absf(grid.layer_height[land_layer] - target.y) > 0.01:
			return "%s: landing area not level open ground" % record["id"]
		var region := reach.region_of_layer(land_layer)
		if region < 0 or (region != reach.main_region and reach.return_mode[region] > GenReach.SKILLED):
			return "%s: no way back from the landing area" % record["id"]
		stats["away"] = int(stats["away"]) + (1 if region != reach.main_region else 0)
		for spawn: Dictionary in def["spawns"]:
			var at: Vector3 = spawn["position"]
			if Vector2(top.x, top.z).distance_to(Vector2(at.x, at.z)) < GenPadStage.pad_reach() + GenPadStage.PAD_SPAWN_GAP - 0.01:
				return "%s: too close to spawn %s" % [record["id"], spawn["id"]]
			if Vector2(target.x, target.z).distance_to(Vector2(at.x, at.z)) < GenPadStage.SPAWN_GAP - 0.01:
				return "%s: lands on spawn %s" % [record["id"], spawn["id"]]
		for lava: Dictionary in def["hazards"]:
			if HazardKit.horizontal_distance(lava, Vector2(target.x, target.z)) < GenPadStage.LAVA_GAP + GenPadStage.LANDING_RADIUS - 0.01:
				return "%s: lands by %s" % [record["id"], lava["id"]]
		for other: Dictionary in features:
			if other == record:
				continue
			# Moving platforms and bridges by their swept path (a circle around the path's middle would
			# also cover ground beside a long path: seed 63658 since PBZ-109's profile change).
			if GenObjectiveStage.feature_distance(other, Vector2(target.x, target.z)) < GenPadStage.FEATURE_GAP + GenPadStage.LANDING_RADIUS - 0.01:
				return "%s: lands on %s" % [record["id"], other["id"]]
	stats["pads"] = int(stats["pads"]) + records.size()
	return ""


## PBZ-097 (GEN-09, MOV-10; generation.md "Moving platforms"): chance, count, speed range and dwell
## in the generation profile; the motion (rests at both docks, cosine move, period, velocity, peak
## speed); forced on in every family each record keeps the stage's rules (docks on usable open
## ground, a clear path never inside terrain, timing, clearances), deterministically; none at
## chance 0; malformed records refused; the built arena's bodies follow the arena clock.
func test_gen_platforms() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var bad := cfg.duplicate() as BalanceConfig
	bad.platform_chance = 1.5
	bad.platform_max_units = 17
	bad.moving_platform_speed_range = Vector2(4.0, 25.0)
	bad.platform_dwell_seconds = 11.0
	var refused := " | ".join(bad.validate())
	check(values.get("platform_chance") == cfg.platform_chance and values.get("platform_max_units") == cfg.platform_max_units
		and values.get("platform_speed_range") == cfg.moving_platform_speed_range and values.get("platform_dwell") == cfg.platform_dwell_seconds
		and refused.contains("platform_chance") and refused.contains("platform_max_units") and refused.contains("moving_platform_speed_range")
		and refused.contains("platform_dwell_seconds"),
		"platforms: chance, count, speed range and dwell in the generation profile, out-of-range values refused")
	# Motion: offset 2 s, dwell 1.5 s, move 4 s; t0 = when the dwell at `from` begins.
	var a := Vector3(0, 2, 0)
	var b := Vector3(10, 4, 0)
	var rec := FeatureKit.platform("plat0", a, b, Vector3(3, 0.4, 3), 0.0, 4.0, 1.5, 2.0, "r0")
	var period := FeatureKit.platform_period(rec)
	var t0 := fposmod(-2.0, period)
	var half := a.lerp(b, 0.5)
	var motion_ok := (FeatureKit.feature_error(rec) == "" and is_equal_approx(period, 11.0)
		and FeatureKit.platform_top(rec, t0).is_equal_approx(a) and FeatureKit.platform_top(rec, t0 + 1.4).is_equal_approx(a)
		and FeatureKit.platform_top(rec, t0 + 3.5).is_equal_approx(half) and FeatureKit.platform_top(rec, t0 + 5.5).is_equal_approx(b)
		and FeatureKit.platform_top(rec, t0 + 6.9).is_equal_approx(b) and FeatureKit.platform_top(rec, t0 + 9.0).is_equal_approx(half)
		and FeatureKit.platform_top(rec, t0 + period).is_equal_approx(a) and FeatureKit.platform_top(rec, t0 - 3.0 * period).is_equal_approx(a)
		and FeatureKit.platform_velocity(rec, t0 + 0.5) == Vector3.ZERO and FeatureKit.platform_velocity(rec, t0 + 6.0) == Vector3.ZERO)
	var derivative_ok := true
	for t: float in [t0 + 1.6, t0 + 2.3, t0 + 3.5, t0 + 5.4, t0 + 7.1, t0 + 8.8, t0 + 10.9, -41.3]:
		var h := 0.0005
		var numeric := (FeatureKit.platform_top(rec, t + h) - FeatureKit.platform_top(rec, t - h)) / (2.0 * h)
		derivative_ok = derivative_ok and numeric.distance_to(FeatureKit.platform_velocity(rec, t)) < 0.01
	var peak := FeatureKit.platform_peak_speed(rec)
	check(motion_ok and derivative_ok and absf(FeatureKit.platform_velocity(rec, t0 + 3.5).length() - peak) < 0.001
		and absf(peak - a.distance_to(b) * PI / 8.0) < 0.001 and FeatureKit.platform_velocity(rec, t0 + 9.0).dot(b - a) < 0.0,
		"platforms: rest at each dock for the dwell, cosine move with the peak speed in the middle (%.2f m/s), back again; velocity matches the motion" % peak)
	# Records: malformed ones are refused.
	var hostile: Array = []
	for change: Array in [["from", Vector3(NAN, 0, 0)], ["to", Vector3(0, 0, 1.0e6)], ["move", 0.1], ["dwell", 100.0], ["offset", 11.0], ["offset", -1.0],
			["to", Vector3(70, 2, 0)], ["move", 0.5], ["region", 3], ["size", Vector3(10, 0.4, 10)], ["move", null], ["to", Vector3(0.1, 2, 0)]]:
		var record := rec.duplicate()
		if change[1] == null:
			record.erase(change[0])
		else:
			record[change[0]] = change[1]
		hostile.append(record)
	var all_refused := true
	for record: Dictionary in hostile:
		all_refused = all_refused and FeatureKit.feature_error(record) != ""
	check(all_refused, "platforms: %d malformed records refused (bad ends, timing, offset, path length, speed, size, region)" % hostile.size())
	# Forced on, 5 arenas per family.
	var saved := [cfg.platform_chance, cfg.topology_weights, cfg.platform_max_units]
	cfg.platform_chance = 1.0
	cfg.platform_max_units = 3
	var problems: PackedStringArray = []
	var stats := {platforms = 0, away = 0}
	var sample: GenResult = null
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for s in 5:
			var d := GenDescriptor.create(97000 + index * 101 + s * 13, 2 + (index + s) % 7)
			var result := gen.generate(d)
			if not result.ok() or result.status == GenResult.Status.FALLBACK:
				problems.append("%s seed %d: %s %s" % [family, d.seed_value, GenResult.Status.keys()[result.status], result.error])
				continue
			var before := int(stats["platforms"])
			var why := _platforms_problem(result.definition, stats)
			if why != "":
				problems.append("%s seed %d: %s" % [family, d.seed_value, why])
			if sample == null and int(stats["platforms"]) > before:
				sample = result
			if s == 0 and str(gen.generate(d).definition) != str(result.definition):
				problems.append("%s seed %d: not deterministic" % [family, d.seed_value])
	cfg.topology_weights = saved[1]
	cfg.platform_max_units = saved[2]
	check(problems.is_empty() and sample != null and int(stats["platforms"]) >= 5,
		"platforms: every family generates with platforms forced on; docks, paths, timing and clearances hold (%d platforms, %d docking off the main region) %s" % [
			stats["platforms"], stats["away"], "; ".join(problems)])
	print("  platforms: forced on, 40 arenas: %d platforms, %d docking off the main region" % [stats["platforms"], stats["away"]])
	# None: chance 0.
	cfg.platform_chance = 0.0
	var none := ArenaGenerator.standard().generate(GenDescriptor.create(97005, 4))
	cfg.platform_chance = saved[0]
	check(none.ok() and FeatureKit.of_kind(none.definition["features"], "platform").is_empty(), "platforms: chance 0 places none")
	if sample == null:
		return
	# Built: one MovingPlatform per record, solid at its record's place for the clock it follows.
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var setup_why := arena.setup(sample.descriptor, sample.definition, sample.summary())
	var records := FeatureKit.of_kind(sample.definition["features"], "platform")
	for body in arena.moving_platforms():
		body.clock = func() -> float: return 3.25
	add_child(arena)
	for i in 3:
		await get_tree().physics_frame
	var space := arena.get_world_3d().direct_space_state
	var built_ok := setup_why == "" and arena.moving_platforms().size() == records.size() and arena.moving_platform(records.size()) == null
	for k in records.size():
		var node := arena.moving_platform(k)
		var top := FeatureKit.platform_top(records[k], 3.25)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top + Vector3.UP * 0.5, top + Vector3.DOWN * 0.5))
		built_ok = (built_ok and node != null and node.index == k and node.record == records[k] and node.global_position.distance_to(top) < 0.001
			and node.collision_layer == PlayerCharacter.WORLD_LAYER and not hit.is_empty() and hit.collider == node
			and absf((hit.position as Vector3).y - top.y) < 0.01 and node.carries(top, top + Vector3(1.0, 0.02, -1.0), 0.6, 0.6)
			and not node.carries(top, top + Vector3(3.0, 0.0, 0.0), 0.6, 0.6) and not node.carries(top, top + Vector3.UP, 0.6, 0.6))
	arena.queue_free()
	await get_tree().process_frame
	check(built_ok, "platforms: the built arena holds one solid MovingPlatform per record (%d) at its record's place for its clock, found by index" % records.size())


## "" when the platforms of a generated definition keep every PBZ-097 rule, otherwise the first
## broken one; counts platforms and those docking off the main region into `stats`.
func _platforms_problem(def: Dictionary, stats: Dictionary) -> String:
	var features: Array = def["features"]
	var records := FeatureKit.of_kind(features, "platform")
	if records.is_empty():
		return ""
	var problem := FeatureKit.features_error(features)
	if problem != "":
		return problem
	var before := _reach_terrain(def)
	var grid := GenWalkGrid.build(before, def["hazards"])
	var reach := GenReach.analyze(grid, grid.main_component(def["main_area"]), Balance.active().reach_movement(), float(def["gravity"]))
	var speeds := Balance.active().moving_platform_speed_range
	var half := GenPlatformStage.SIDE * 0.5
	for k in records.size():
		var record: Dictionary = records[k]
		var id := str(record["id"])
		if id != "plat%d" % k:
			return "ids out of order: %s" % id
		var from: Vector3 = record["from"]
		var to: Vector3 = record["to"]
		var flat := Vector2(to.x - from.x, to.z - from.z)
		if (record["size"] as Vector3) != Vector3(GenPlatformStage.SIDE, GenPlatformStage.THICKNESS, GenPlatformStage.SIDE):
			return "%s: size %s" % [id, str(record["size"])]
		if flat.length() < GenPlatformStage.LENGTH.x - 0.01 or flat.length() > GenPlatformStage.LENGTH.y + 1.0 or absf(to.y - from.y) > GenPlatformStage.MAX_RISE + 0.01:
			return "%s: path %.1f m long, %.1f m rise" % [id, flat.length(), to.y - from.y]
		var peak := FeatureKit.platform_peak_speed(record)
		if peak < speeds.x - 0.02 or peak > speeds.y + 0.02 or absf(float(record["dwell"]) - Balance.active().platform_dwell_seconds) > 0.001:
			return "%s: peak speed %.2f m/s, dwell %.2f s" % [id, peak, record["dwell"]]
		var d := flat.normalized()
		var near := _dock_layer(grid, Vector2(from.x, from.z), -d, from.y)
		var far := _dock_layer(grid, Vector2(to.x, to.z), d, to.y)
		if near < 0 or reach.region_of_layer(near) != reach.main_region:
			return "%s: no main-region dock at its start" % id
		var region := reach.region_of_layer(far) if far >= 0 else -1
		if region < 0 or (region != reach.main_region and reach.return_mode[region] > GenReach.SKILLED):
			return "%s: no far dock with a way back" % id
		if str(record["region"]) != "r%d" % region:
			return "%s: region %s, far dock on r%d" % [id, record["region"], region]
		if not GenPlatformStage.path_clear(grid, grid.geometry, from, to):
			return "%s: the path is not clear" % id
		for spawn: Dictionary in def["spawns"]:
			var at: Vector3 = spawn["position"]
			if GenPlatformStage.segment_distance(Vector2(at.x, at.z), Vector2(from.x, from.z), Vector2(to.x, to.z)) < GenPlatformStage.slab_reach() + GenPlatformStage.SPAWN_GAP - 0.01:
				return "%s: passes spawn %s" % [id, spawn["id"]]
		for lava: Dictionary in def["hazards"]:
			for end: Vector3 in [from, to]:
				var dock := Vector2(end.x, end.z) + (-d if end == from else d) * (half + GenPlatformStage.MAX_DOCK_GAP)
				if HazardKit.horizontal_distance(lava, dock) < GenPlatformStage.LAVA_GAP - 0.01:
					return "%s: docks by %s" % [id, lava["id"]]
		var a := Vector2(from.x, from.z)
		var b := Vector2(to.x, to.z)
		var own := GenPlatformStage.slab_reach()
		for other: Dictionary in features:
			if other == record:
				continue
			var gap := GenPlatformStage.FEATURE_GAP - 0.01
			var c: Vector3 = other["center"]
			match str(other["kind"]):
				"platform", "collapse":
					var other_ends := FeatureKit.sweep_ends(other)
					var fa := other_ends[0]
					var fb := other_ends[1]
					if GenPlatformStage.segments_distance(a, b, Vector2(fa.x, fa.z), Vector2(fb.x, fb.z)) < own * 2.0 + gap:
						return "%s: its path meets the path of %s" % [id, other["id"]]
				"pad":
					var target: Vector3 = other["target"]
					if GenPlatformStage.segments_distance(a, b, Vector2(c.x, c.z), Vector2(target.x, target.z)) < own + GenPadStage.LANDING_RADIUS + gap:
						return "%s: its path crosses the flight of %s" % [id, other["id"]]
				_:
					if GenPlatformStage.segment_distance(Vector2(c.x, c.z), a, b) < own + GenFeatureStage.feature_reach(other) + gap:
						return "%s: its path passes %s" % [id, other["id"]]
		stats["away"] = int(stats["away"]) + (1 if region != reach.main_region else 0)
	stats["platforms"] = int(stats["platforms"]) + records.size()
	return ""


## The dock layer of a platform end at `end` (x/z) whose top is at `height`: the usable open-sky
## top layer at that height whose cell centre lies DOCK_GAP to MAX_DOCK_GAP plus half the side
## beyond it in direction `out`; -1 when there is none.
func _dock_layer(grid: GenWalkGrid, end: Vector2, out: Vector2, height: float) -> int:
	var gap := GenPlatformStage.DOCK_GAP
	while gap <= GenPlatformStage.MAX_DOCK_GAP + 0.001:
		var p := end + out * (gap + GenPlatformStage.SIDE * 0.5)
		gap += GenPlatformStage.GAP_STEP
		var cell := grid.cell_at(p)
		if cell < 0 or grid.center(cell).distance_to(p) > 0.01:
			continue
		var layer := grid.top_layer(cell)
		if layer >= 0 and grid.usable[layer] == 1 and grid.open_sky(layer) and absf(grid.layer_height[layer] - height) < 0.01:
			return layer
	return -1


## PBZ-098 (GEN-09): breaking and collapsing bridges: densities, schedule range, warning and reset
## are in the generation profile; tile geometry and the state of a tile over time ("step": from its
## trigger, "timer": the schedule); malformed records are refused; bridges forced on in every family
## keep their dock, slope, tile, path, timing and clearance rules; the built arena holds one bridge
## per record whose tiles are solid while intact or shaking and let everything through while down.
func test_gen_collapses() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	var bad := cfg.duplicate() as BalanceConfig
	bad.collapse_chance = 1.5
	bad.collapse_max_units = 17
	bad.collapse_timer_share = -0.1
	bad.collapse_up_range = Vector2(8.0, 4.0)
	bad.collapse_warning_seconds = 11.0
	bad.collapse_reset_seconds = 121.0
	var refused := " | ".join(bad.validate())
	check(values.get("collapse_chance") == cfg.collapse_chance and values.get("collapse_max_units") == cfg.collapse_max_units
		and values.get("collapse_timer_share") == cfg.collapse_timer_share and values.get("collapse_up_range") == cfg.collapse_up_range
		and values.get("collapse_warning") == cfg.collapse_warning_seconds and values.get("collapse_reset") == cfg.collapse_reset_seconds
		and refused.contains("collapse_chance") and refused.contains("collapse_max_units") and refused.contains("collapse_timer_share")
		and refused.contains("collapse_up_range") and refused.contains("collapse_warning_seconds") and refused.contains("collapse_reset_seconds"),
		"collapses: chance, count, timer share, schedule range, warning and reset in the generation profile, out-of-range values refused")
	# Geometry: a 10 m bridge rising 1 m in 5 tiles.
	var a := Vector3(0, 2, 0)
	var b := Vector3(10, 3, 0)
	var rec := FeatureKit.collapse("bridge0", "step", a, b, 3.0, 0.4, 5, 0.8, 8.0, 0.0, 0.0, "r0")
	var tile := FeatureKit.collapse_tile(rec, 1)
	var along := (b - a).normalized()
	var geometry_ok := (FeatureKit.feature_error(rec) == "" and absf((rec["size"] as Vector3).z * 5.0 - a.distance_to(b)) < 0.01
		and tile.origin.is_equal_approx(a.lerp(b, 0.3)) and (-tile.basis.z).normalized().is_equal_approx(along) and tile.basis.y.dot(Vector3.UP) > 0.99
		and FeatureKit.collapse_tile_holds(rec, 1, tile.origin + tile.basis.y * 0.05, 0.3, 0.3)
		and FeatureKit.collapse_tile_holds(rec, 1, tile.origin + tile.basis.x * 1.7, 0.3, 0.3)
		and not FeatureKit.collapse_tile_holds(rec, 1, tile.origin + tile.basis.x * 2.0, 0.3, 0.3)
		and not FeatureKit.collapse_tile_holds(rec, 1, tile.origin + Vector3.UP, 0.3, 0.3)
		and not FeatureKit.collapse_tile_holds(rec, 1, tile.origin + Vector3.DOWN * 0.5, 0.3, 0.3)
		and not FeatureKit.collapse_tile_holds(rec, 2, tile.origin, 0.3, 0.3)
		and FeatureKit.sweep_ends(rec)[0].is_equal_approx(a.lerp(b, 0.15)) and FeatureKit.sweep_ends(rec)[1].is_equal_approx(b.lerp(a, 0.15)))
	check(geometry_ok, "collapses: tiles share the bridge equally, pitch with its slope; feet stand on one tile within its length and width plus a margin")
	# State over time.
	const I := FeatureKit.Collapse.INTACT
	const W := FeatureKit.Collapse.WARNING
	const D := FeatureKit.Collapse.DOWN
	var step_states := [FeatureKit.collapse_state(rec, 50.0), FeatureKit.collapse_state(rec, 9.9, 10.0), FeatureKit.collapse_state(rec, 10.5, 10.0),
		FeatureKit.collapse_state(rec, 10.9, 10.0), FeatureKit.collapse_state(rec, 18.7, 10.0), FeatureKit.collapse_state(rec, 18.9, 10.0)]
	var forever := rec.duplicate()
	forever["reset"] = 0.0
	var timer := FeatureKit.collapse("bridge1", "timer", a, b, 3.0, 0.4, 5, 0.8, 8.0, 5.0, 6.0, "r0")
	var timer_states := [FeatureKit.collapse_state(timer, -10.0), FeatureKit.collapse_state(timer, 4.9), FeatureKit.collapse_state(timer, 5.5),
		FeatureKit.collapse_state(timer, 6.0), FeatureKit.collapse_state(timer, 13.7), FeatureKit.collapse_state(timer, 13.9),
		FeatureKit.collapse_state(timer, 19.7), FeatureKit.collapse_state(timer, 19.9), FeatureKit.collapse_state(timer, 20.7),
		FeatureKit.collapse_state(timer, 5.5 + 14.8 * 40.0, 1.0)]
	var once := timer.duplicate()
	once["reset"] = 0.0
	check(step_states == [I, I, W, D, D, I] and FeatureKit.collapse_over(rec, 18.81, 10.0) and not FeatureKit.collapse_over(rec, 18.7, 10.0)
		and FeatureKit.collapse_state(forever, 1000.0, 10.0) == D and not FeatureKit.collapse_over(forever, 1000.0, 10.0)
		and timer_states == [I, I, W, D, D, I, I, W, D, W] and FeatureKit.collapse_state(once, 500.0) == D and FeatureKit.collapse_state(once, 5.5) == W,
		"collapses: a step tile is intact until its trigger, shakes for the warning, is down for the reset, then intact again (down for good with reset 0); a timer bridge follows its schedule %s %s" % [
			str(step_states), str(timer_states)])
	# Records: malformed ones are refused.
	var hostile: Array = []
	for change: Array in [["trigger", "sometimes"], ["tiles", 0], ["tiles", 40], ["tiles", 5.0], ["warning", -1.0], ["warning", 11.0], ["reset", 121.0],
			["first", 2.0], ["to", Vector3(10, 9, 0)], ["size", Vector3(3, 0.4, 3)], ["region", 3], ["from", Vector3(NAN, 0, 0)], ["reset", null],
			["to", Vector3(0.2, 2, 0)]]:
		var record := rec.duplicate()
		if change[1] == null:
			record.erase(change[0])
		else:
			record[change[0]] = change[1]
		hostile.append(record)
	var short_stand := timer.duplicate()
	short_stand["up"] = 0.2
	hostile.append(short_stand)
	var all_refused := true
	for record: Dictionary in hostile:
		all_refused = all_refused and FeatureKit.feature_error(record) != ""
	check(all_refused and FeatureKit.feature_error(timer) == "",
		"collapses: %d malformed records refused (trigger, tiles, timing, schedule, slope, tile length, region, ends)" % hostile.size())
	# Forced on, 5 arenas per family.
	var saved := [cfg.collapse_chance, cfg.topology_weights, cfg.collapse_max_units]
	cfg.collapse_chance = 1.0
	cfg.collapse_max_units = 3
	var problems: PackedStringArray = []
	var stats := {bridges = 0, timers = 0, tiles = 0, away = 0}
	var sample: GenResult = null
	for index in GenTopologyStage.FAMILY_IDS.size():
		var family: String = GenTopologyStage.FAMILY_IDS[index]
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var gen := ArenaGenerator.standard()
		for s in 5:
			var d := GenDescriptor.create(98000 + index * 101 + s * 13, 2 + (index + s) % 7)
			var result := gen.generate(d)
			if not result.ok() or result.status == GenResult.Status.FALLBACK:
				problems.append("%s seed %d: %s %s" % [family, d.seed_value, GenResult.Status.keys()[result.status], result.error])
				continue
			var why := _collapses_problem(result.definition, stats)
			if why != "":
				problems.append("%s seed %d: %s" % [family, d.seed_value, why])
			var kinds := FeatureKit.of_kind(result.definition["features"], "collapse").map(func(f: Dictionary) -> String: return str(f["trigger"]))
			if (sample == null or not FeatureKit.of_kind(sample.definition["features"], "collapse").any(func(f: Dictionary) -> bool: return f["trigger"] == "step")) \
					and kinds.has("step"):
				sample = result
			if s == 0 and str(gen.generate(d).definition) != str(result.definition):
				problems.append("%s seed %d: not deterministic" % [family, d.seed_value])
	cfg.topology_weights = saved[1]
	cfg.collapse_max_units = saved[2]
	check(problems.is_empty() and sample != null and int(stats["bridges"]) >= 5 and int(stats["timers"]) >= 1 and int(stats["timers"]) < int(stats["bridges"]),
		"collapses: every family generates with bridges forced on; docks, slope, tiles, paths, timing and clearances hold (%d bridges, %d on a schedule, %d tiles, %d docking off the main region) %s" % [
			stats["bridges"], stats["timers"], stats["tiles"], stats["away"], "; ".join(problems)])
	print("  collapses: forced on, 40 arenas: %d bridges (%d on a schedule), %d tiles, %d docking off the main region" % [stats["bridges"], stats["timers"],
		stats["tiles"], stats["away"]])
	# None: chance 0.
	cfg.collapse_chance = 0.0
	var none := ArenaGenerator.standard().generate(GenDescriptor.create(98005, 4))
	cfg.collapse_chance = saved[0]
	check(none.ok() and FeatureKit.of_kind(none.definition["features"], "collapse").is_empty(), "collapses: chance 0 places none")
	if sample == null:
		return
	# Built: one CollapseBridge per record; a step tile triggered at 1 s is solid until 1.8 s, then
	# down (no collision, hidden, rays pass) until 9.8 s, then solid again.
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var setup_why := arena.setup(sample.descriptor, sample.definition, sample.summary())
	var records := FeatureKit.of_kind(sample.definition["features"], "collapse")
	var clock := [0.5]
	var step_index := -1
	for bridge in arena.collapse_bridges():
		bridge.clock = func() -> float: return clock[0]
		bridge.trigger_source = func(i: int) -> float: return 1.0 if i == 0 else NAN
		if step_index < 0 and bridge.step_triggered():
			step_index = bridge.index
	add_child(arena)
	var space := arena.get_world_3d().direct_space_state
	var built_ok := setup_why == "" and arena.collapse_bridges().size() == records.size() and step_index >= 0
	var seen: Array = []
	for t: float in [0.5, 1.5, 2.0, 9.7, 9.9]:
		clock[0] = t
		for i in 3:
			await get_tree().physics_frame
		var bridge := arena.collapse_bridges()[step_index]
		var top := FeatureKit.collapse_tile(bridge.record, 0).origin
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top + Vector3.UP * 0.5, top + Vector3.DOWN * 0.3))
		var down := bridge.states[0] == FeatureKit.Collapse.DOWN
		seen.append([bridge.states[0], bridge.states[1]])
		built_ok = (built_ok and bridge.tiles.size() == int(bridge.record["tiles"]) and bridge.record == records[step_index]
			and bridge.tiles[0].collision_layer == (0 if down else PlayerCharacter.WORLD_LAYER) and (hit.is_empty() == down)
			and (down or hit.collider == bridge.tiles[0]) and bridge.states[1] == FeatureKit.Collapse.INTACT
			and str(bridge.tiles[0].get_meta(&"surface")) == GenCollapseStage.SURFACE
			and not SurfaceLibrary.get_default().find(&"crumble").stable)
	arena.queue_free()
	await get_tree().process_frame
	check(built_ok and seen.map(func(s: Array) -> int: return s[0]) == [I, W, D, D, I],
		"collapses: the built arena holds one CollapseBridge per record (%d); a triggered tile shakes, drops out (no collision, rays pass) and stands up again; its surface is not stable ground %s" % [
			records.size(), str(seen)])


## "" when the collapse bridges of a generated definition keep every PBZ-098 rule, otherwise the
## first broken one; counts bridges, timers, tiles and far docks off the main region into `stats`.
func _collapses_problem(def: Dictionary, stats: Dictionary) -> String:
	var features: Array = def["features"]
	var records := FeatureKit.of_kind(features, "collapse")
	if records.is_empty():
		return ""
	var problem := FeatureKit.features_error(features)
	if problem != "":
		return problem
	var before := _reach_terrain(def)
	var grid := GenWalkGrid.build(before, def["hazards"])
	var reach := GenReach.analyze(grid, grid.main_component(def["main_area"]), Balance.active().reach_movement(), float(def["gravity"]))
	var cfg := Balance.active()
	var half := GenCollapseStage.WIDTH * 0.5
	var step_tiles := 0
	for k in records.size():
		var record: Dictionary = records[k]
		var id := str(record["id"])
		if id != "bridge%d" % k:
			return "ids out of order: %s" % id
		var from: Vector3 = record["from"]
		var to: Vector3 = record["to"]
		var flat := Vector2(to.x - from.x, to.z - from.z)
		var length := from.distance_to(to)
		var tiles := int(record["tiles"])
		if (absf((record["size"] as Vector3).x - GenCollapseStage.WIDTH) > 0.001 or absf((record["size"] as Vector3).y - GenCollapseStage.THICKNESS) > 0.001
				or tiles != ceili(length / GenCollapseStage.TILE_LENGTH - 0.0001) or (record["size"] as Vector3).z > GenCollapseStage.TILE_LENGTH + 0.001):
			return "%s: %d tiles of %s over %.2f m" % [id, tiles, str(record["size"]), length]
		if flat.length() < GenPlatformStage.LENGTH.x + GenCollapseStage.WIDTH - 0.01 or absf(to.y - from.y) > flat.length() * GenCollapseStage.MAX_SLOPE + 0.01:
			return "%s: %.1f m long, %.2f m rise" % [id, flat.length(), to.y - from.y]
		if (absf(float(record["warning"]) - cfg.collapse_warning_seconds) > 0.001 or absf(float(record["reset"]) - cfg.collapse_reset_seconds) > 0.001):
			return "%s: warning %.2f s, reset %.2f s" % [id, record["warning"], record["reset"]]
		if str(record["trigger"]) == "timer":
			for key: String in ["first", "up"]:
				if float(record[key]) < cfg.collapse_up_range.x - 0.001 or float(record[key]) > cfg.collapse_up_range.y + 0.001:
					return "%s: %s %.2f s outside the schedule range" % [id, key, record[key]]
			stats["timers"] = int(stats["timers"]) + 1
		else:
			step_tiles += tiles
		var d := flat.normalized()
		var near := _dock_layer(grid, Vector2(from.x, from.z) + d * half, -d, from.y)
		var far := _dock_layer(grid, Vector2(to.x, to.z) - d * half, d, to.y)
		if near < 0 or reach.region_of_layer(near) != reach.main_region:
			return "%s: no main-region dock at its start" % id
		var region := reach.region_of_layer(far) if far >= 0 else -1
		if region < 0 or (region != reach.main_region and reach.return_mode[region] > GenReach.SKILLED):
			return "%s: no far dock with a way back" % id
		if str(record["region"]) != "r%d" % region:
			return "%s: region %s, far dock on r%d" % [id, record["region"], region]
		var ends := FeatureKit.sweep_ends(record)
		if not GenPlatformStage.path_clear(grid, grid.geometry, ends[0], ends[1]):
			return "%s: its volume is not clear" % id
		var a := Vector2(ends[0].x, ends[0].z)
		var b := Vector2(ends[1].x, ends[1].z)
		var own := GenPlatformStage.slab_reach()
		for spawn: Dictionary in def["spawns"]:
			var at: Vector3 = spawn["position"]
			if GenPlatformStage.segment_distance(Vector2(at.x, at.z), a, b) < own + GenPlatformStage.SPAWN_GAP - 0.01:
				return "%s: passes spawn %s" % [id, spawn["id"]]
		for lava: Dictionary in def["hazards"]:
			for end: Vector3 in [from, to]:
				var dock := Vector2(end.x, end.z) + (-d if end == from else d) * GenPlatformStage.MAX_DOCK_GAP
				if HazardKit.horizontal_distance(lava, dock) < GenPlatformStage.LAVA_GAP - 0.01:
					return "%s: docks by %s" % [id, lava["id"]]
		for other: Dictionary in features:
			if other == record:
				continue
			var gap := GenPlatformStage.FEATURE_GAP - 0.01
			var c: Vector3 = other["center"]
			match str(other["kind"]):
				"platform", "collapse":
					var other_ends := FeatureKit.sweep_ends(other)
					if GenPlatformStage.segments_distance(a, b, Vector2(other_ends[0].x, other_ends[0].z), Vector2(other_ends[1].x, other_ends[1].z)) < own * 2.0 + gap:
						return "%s: it meets %s" % [id, other["id"]]
				"pad":
					var target: Vector3 = other["target"]
					if GenPlatformStage.segments_distance(a, b, Vector2(c.x, c.z), Vector2(target.x, target.z)) < own + GenPadStage.LANDING_RADIUS + gap:
						return "%s: it crosses the flight of %s" % [id, other["id"]]
				_:
					if GenPlatformStage.segment_distance(Vector2(c.x, c.z), a, b) < own + GenFeatureStage.feature_reach(other) + gap:
						return "%s: it passes %s" % [id, other["id"]]
		stats["away"] = int(stats["away"]) + (1 if region != reach.main_region else 0)
		stats["tiles"] = int(stats["tiles"]) + tiles
	if step_tiles > GenCollapseStage.MAX_STEP_TILES:
		return "%d step tiles" % step_tiles
	stats["bridges"] = int(stats["bridges"]) + records.size()
	return ""


## PBZ-098 (GEN-09, PROCEDURAL_GENERATION.md §15): the host's collapse triggers. Detection triggers
## an intact step tile under grounded feet at the arena time, once, ignores scheduled bridges and
## times outside the 32-bit range, forgets a trigger that ran its course and may trigger the tile
## again; the wire form round-trips and hostile forms are refused; clients ignore older arenas and
## late changes; a new host adopts the snapshot of the current arena; triggers of another arena
## never reach this peer's tiles.
func test_collapses_state() -> void:
	var step := FeatureKit.collapse("bridge0", "step", Vector3(0, 2, 0), Vector3(10, 2, 0), 3.0, 0.4, 5, 0.8, 8.0, 0.0, 0.0, "r0")
	var timer := FeatureKit.collapse("bridge1", "timer", Vector3(0, 2, 20), Vector3(10, 2, 20), 3.0, 0.4, 5, 0.8, 8.0, 5.0, 6.0, "r0")
	var material := StandardMaterial3D.new()
	var bridges: Array[CollapseBridge] = [CollapseBridge.build(step, 0, material), CollapseBridge.build(timer, 1, material)]
	var on_tile2 := FeatureKit.collapse_tile(step, 2).origin + Vector3.UP * 0.02
	var on_timer := FeatureKit.collapse_tile(timer, 2).origin + Vector3.UP * 0.02
	var keep := [Collapses.arena, Collapses.serial, Collapses.triggers.duplicate(), Collapses.stats.duplicate()]
	Collapses._reset_state()
	var base := MatchArena.local_serial
	Collapses.arena = base
	var feet := PackedVector3Array([on_tile2, on_timer, Vector3(50, 0, 50)])
	var first: bool = Collapses.detect(bridges, feet, 1000.0)
	var key := Collapses.key_of(0, 2)
	var again: bool = Collapses.detect(bridges, feet, 1500.0)
	var held: bool = Collapses.detect(bridges, PackedVector3Array(), 9700.0)
	var over: bool = Collapses.detect(bridges, PackedVector3Array(), 9850.0)
	var retrigger: bool = Collapses.detect(bridges, feet, 10000.0)
	var refused: bool = not Collapses.detect(bridges, feet, NAN) and not Collapses.detect(bridges, feet, -5.0) and not Collapses.detect(bridges, feet, 3.0e9)
	var detect_ok: bool = (first and Collapses.triggers == {key: 10000} and not again and not held and over and retrigger and refused
		and Collapses.serial == 3 and Collapses.stats.triggered == 2 and Collapses.stats.forgotten == 1
		and absf(Collapses.trigger_seconds(0, 2) - 10.0) < 0.0001 and is_nan(Collapses.trigger_seconds(0, 1)) and is_nan(Collapses.trigger_seconds(1, 2)))
	check(detect_ok, "collapse state: feet on a step tile trigger it once at the arena time; a timer bridge is never triggered; the trigger is forgotten once the tile stood up again, then triggered anew; times outside the range trigger nothing %s" % [
		str(Collapses.triggers)])
	# Wire form.
	var data: Dictionary = Collapses._capture_state()
	var round_ok: bool = Collapses.validate(data) == "" and data.k == PackedInt32Array([key]) and data.m == PackedInt32Array([10000])
	var hostile: Array = ["x", {n = -1, a = 0, k = PackedInt32Array(), m = PackedInt32Array()}, {n = 0, a = "0", k = PackedInt32Array(), m = PackedInt32Array()},
		{n = 0, a = 0, k = [1], m = PackedInt32Array([5])}, {n = 0, a = 0, k = PackedInt32Array([1, 2]), m = PackedInt32Array([5])},
		{n = 0, a = 0, k = PackedInt32Array([Collapses.KEY_LIMIT]), m = PackedInt32Array([5])}, {n = 0, a = 0, k = PackedInt32Array([3, 3]), m = PackedInt32Array([5, 6])},
		{n = 0, a = 0, k = PackedInt32Array([3]), m = PackedInt32Array([-5])}]
	var many_keys := PackedInt32Array()
	var many_times := PackedInt32Array()
	for i in Collapses.MAX_TRIGGERS + 1:
		many_keys.append(i)
		many_times.append(1000)
	hostile.append({n = 0, a = 0, k = many_keys, m = many_times})
	var all_refused := true
	for form: Variant in hostile:
		all_refused = all_refused and Collapses.validate(form) != ""
	var bytes := var_to_bytes({n = 1, a = 1, k = many_keys.slice(0, Collapses.MAX_TRIGGERS), m = many_times.slice(0, Collapses.MAX_TRIGGERS)}).size()
	check(round_ok and all_refused and bytes < 700, "collapse state: the wire form round-trips, %d hostile forms are refused, the largest is %d bytes (one packet)" % [
		hostile.size(), bytes])
	# Clients: newer replaces, late and older arenas are ignored, other arenas never reach the tiles.
	Collapses._reset_state()
	Collapses._restore_state({n = 4, a = base, k = PackedInt32Array([key]), m = PackedInt32Array([2000])}, false)
	var adopted: bool = Collapses.triggers == {key: 2000} and absf(Collapses.trigger_seconds(0, 2) - 2.0) < 0.0001
	Collapses._restore_state({n = 3, a = base, k = PackedInt32Array(), m = PackedInt32Array()}, false)
	var late_ignored: bool = Collapses.triggers == {key: 2000} and Collapses.serial == 4
	Collapses._restore_state({n = 1, a = base + 5, k = PackedInt32Array([key]), m = PackedInt32Array([3000])}, false)
	var other_arena: bool = Collapses.arena == base + 5 and is_nan(Collapses.trigger_seconds(0, 2))
	Collapses._restore_state({n = 9, a = base + 4, k = PackedInt32Array(), m = PackedInt32Array()}, false)
	var older_ignored: bool = Collapses.arena == base + 5 and Collapses.triggers == {key: 3000}
	# A new host (as_host): adopts the current arena's snapshot when at least as new; another arena's is
	# dropped.
	Collapses._reset_state()
	Collapses._restore_state({n = 2, a = MatchArena.serial, k = PackedInt32Array([key]), m = PackedInt32Array([4000])}, true)
	var host_adopted: bool = Collapses.triggers == {key: 4000} and Collapses.arena == MatchArena.serial
	Collapses._restore_state({n = 1, a = MatchArena.serial, k = PackedInt32Array(), m = PackedInt32Array()}, true)
	var host_kept: bool = Collapses.triggers == {key: 4000}
	Collapses._restore_state({n = 7, a = MatchArena.serial + 3, k = PackedInt32Array(), m = PackedInt32Array()}, true)
	var host_other: bool = Collapses.triggers == {key: 4000} and Collapses.serial == 7
	check(adopted and late_ignored and other_arena and older_ignored and host_adopted and host_kept and host_other,
		"collapse state: clients adopt newer changes and ignore late ones and older arenas; triggers of another arena never reach this peer's tiles; a new host adopts the current arena's snapshot and drops another's")
	Collapses._reset_state()
	Collapses.arena = keep[0]
	Collapses.serial = keep[1]
	Collapses.triggers = keep[2]
	Collapses.stats = keep[3]
	for bridge in bridges:
		bridge.free()


## PBZ-093 (GEN-07, MOV-10): every arena selects its gravity multiplier from the weighted table of
## the generation profile (stream "gravity", independent of size and biome; the fallback 1.0);
## arenas at the extremes (0.1 and 2.5) generate in every family with their routes validated at
## that gravity; the built arena, the players' movement and the paintballs use the same factor;
## every fall reaches the elimination floor in finite time.
func test_gen_gravity() -> void:
	var cfg := Balance.active()
	var values := cfg.generation_values()
	check(values.get("gravity_multipliers") == cfg.gravity_multipliers and values.get("gravity_weights") == cfg.gravity_weights,
		"gravity: the gravity table is part of the generation profile")
	# Selection: the table's distribution, deterministic, independent of size and biome.
	var counts := {}
	var deterministic := true
	var independent := true
	var normal_only := values.duplicate(true)
	var one_hot := PackedFloat64Array()
	one_hot.resize(cfg.gravity_multipliers.size())
	one_hot.fill(0.0)
	one_hot[cfg.gravity_multipliers.find(1.0)] = 1.0
	normal_only["gravity_weights"] = one_hot
	const N := 400
	for i in N:
		var d := GenDescriptor.create(70000 + i * 7919, 2 + i % 7)
		var a := _select_definition(d, values, false)
		var again := _select_definition(d, values, false)
		var normal := _select_definition(d, normal_only, false)
		var g := float(a.get("gravity", -1.0))
		counts[g] = int(counts.get(g, 0)) + 1
		deterministic = deterministic and a == again
		independent = independent and normal.get("size") == a.get("size") and normal.get("biome") == a.get("biome") and float(normal.get("gravity", -1.0)) == 1.0
	var total_weight := 0.0
	for w in cfg.gravity_weights:
		total_weight += w
	var shares_ok := true
	var shares := PackedStringArray()
	for k in cfg.gravity_multipliers.size():
		var expected := N * cfg.gravity_weights[k] / total_weight
		var got := int(counts.get(cfg.gravity_multipliers[k], 0))
		shares.append("×%s %d (%.0f)" % [GenSelectionStage.gravity_text(cfg.gravity_multipliers[k]), got, expected])
		shares_ok = shares_ok and absf(got - expected) <= maxf(12.0, expected * 0.25)
	var fallback := _select_definition(GenDescriptor.create(5, 4), values, true)
	var broken := values.duplicate(true)
	broken["gravity_weights"] = PackedFloat64Array([1.0])
	var zero := values.duplicate(true)
	var zeros := PackedFloat64Array()
	zeros.resize(cfg.gravity_weights.size())
	zeros.fill(0.0)
	zero["gravity_weights"] = zeros
	check(deterministic and independent and shares_ok and counts.size() == cfg.gravity_multipliers.size() and float(fallback.get("gravity", -1.0)) == 1.0
		and str(_select_definition(GenDescriptor.create(6, 4), broken, false).get("error", "")).contains("gravity configuration")
		and str(_select_definition(GenDescriptor.create(6, 4), zero, false).get("error", "")).contains("no gravity"),
		"gravity: drawn from the weighted table (%s), deterministic, independent of size and biome; the fallback is 1" % ", ".join(shares))
	# Extremes: every family generates at 0.1 and 2.5 with routes validated at that gravity; the
	# arena, the players and the paintballs use the factor; falls end in finite time.
	var saved_topology := cfg.topology_weights
	var saved_gravity := cfg.gravity_weights
	var problems: PackedStringArray = []
	var longest_fall := 0.0
	var built_ok := true
	for m: float in [cfg.gravity_multipliers[0], cfg.gravity_multipliers[cfg.gravity_multipliers.size() - 1]]:
		var forced := PackedFloat64Array()
		forced.resize(cfg.gravity_multipliers.size())
		forced.fill(0.0)
		forced[cfg.gravity_multipliers.find(m)] = 1.0
		cfg.gravity_weights = forced
		for family: String in GenTopologyStage.FAMILY_IDS:
			var weights := PackedFloat64Array()
			weights.resize(GenTopologyStage.FAMILY_IDS.size())
			weights.fill(0.0)
			weights[GenTopologyStage.FAMILY_IDS.find(family)] = 1.0
			cfg.topology_weights = weights
			var gen := ArenaGenerator.standard()
			for i in 2:
				var result := gen.generate(GenDescriptor.create(81000 + i * 3571 + int(m * 10), 2 + i * 5))
				if not result.ok():
					problems.append("%s ×%s seed %d: %s" % [family, m, i, result.error])
					continue
				var def := result.definition
				var reach: Dictionary = def.get("reach", {})
				if float(def.get("gravity", -1.0)) != m or not is_equal_approx(float(reach.get("gravity", -1.0)), m) or result.status == GenResult.Status.FALLBACK:
					problems.append("%s ×%s seed %d: gravity %s, reach %s, %s" % [family, m, i, def.get("gravity"), reach.get("gravity"), result.summary()])
				var bounds := GenGeometry.bounds_aabb(def["bounds"])
				# From the top of the bounds at rest to the elimination floor at this gravity.
				var fall := sqrt(2.0 * bounds.size.y / (cfg.gravity * m))
				longest_fall = maxf(longest_fall, fall)
				if family == GenTopologyStage.FAMILY_IDS[0] and i == 0:
					var world := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
					var why := world.setup(result.descriptor, def, result.summary())
					var stats := MovementStats.resolve(cfg, {}, world.gravity_multiplier_value())
					built_ok = (built_ok and why == "" and is_equal_approx(world.gravity_multiplier_value(), m) and is_equal_approx(stats.gravity, cfg.gravity * m)
						and Ballistics.gravity(cfg, world.gravity_multiplier_value()).is_equal_approx(Vector3(0, -cfg.projectile_gravity * m, 0))
						and is_equal_approx(stats.jump_height(), cfg.jump_speed * cfg.jump_speed / (2.0 * cfg.gravity * m))
						and world.describe().contains("gravity ×%s" % GenSelectionStage.gravity_text(m)))
					world.free()
	cfg.topology_weights = saved_topology
	cfg.gravity_weights = saved_gravity
	check(problems.is_empty(), "gravity: every family generates at the extreme gravities with routes validated at them (%s)" % "; ".join(problems))
	check(built_ok and longest_fall > 0.0 and longest_fall < cfg.projectile_lifetime * 4.0,
		"gravity: the built arena, the players' movement and the paintballs use the arena's factor; the longest fall to the floor takes %.1f s" % longest_fall)
	print("  gravity: selection %s; longest fall from the top of the bounds at the lowest gravity %.1f s" % [", ".join(shares), longest_fall])


## The selection stage alone for `d` with generation `values`: its definition, or {error}.
func _select_definition(d: GenDescriptor, values: Dictionary, fallback: bool) -> Dictionary:
	var ctx := GenContext.create(d, 0, fallback, 1000000)
	ctx.values = values
	ctx.stage = "selection"
	var why := GenSelectionStage.new().run(ctx)
	return ctx.definition if why == "" else {error = why}


## PBZ-071 (SES-10): the endless arena's seed: the host's choice at the cycle results (a saved
## arena's exact request) or a random seed; during endless play only the host may load a new arena
## (random, saved, entered or of another version: a new generation announced), as a new round of
## the endless cycle, with the economy still frozen, money and builds unchanged, no cycle result
## and never the rotation; refused elsewhere; the lobby clears the pending choice.
func test_endless_arena() -> void:
	var P := PhaseMachine.Phase
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_user := Online.provider.local_user_id if Online.provider else ""
	var saved_enabled := Groups.config.teams_enabled
	var saved_phase := MatchPhases.machine.phase
	var saved_seed := MatchArena.test_seed
	var saved_match := Session.match_id
	var saved_options := MatchSetup.options
	if Online.provider:
		Online.provider.local_user_id = "ua"
	var me := Session.local_user_id()
	Session.roster.clear()
	for user: String in [me, "ub"]:
		Session.roster[user] = {user_id = user, name = "n-" + user, order = 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Session.match_id = 5152
	Groups.config.teams_enabled = false
	GameState.ids.reset()
	GameState.ids.begin_round(true)
	MatchArena._reset_state()
	MatchArena.test_seed = 8930
	CycleResults._reset_state()
	Economy._reset_state()
	Builds.reset()
	MatchPhases.machine.endless = false
	Economy.host_credit(me, 500)
	var rotation := MatchOptions.new()
	rotation.set_rotation([GenDescriptor.create(9399, 2).to_bytes()] as Array[PackedByteArray])
	MatchSetup.options = rotation
	var saved_arena := ArenaGenerator.standard().generate(GenDescriptor.create(9301, 4)).descriptor
	var older := GenDescriptor.create(9302, 3)
	older.version = GenDescriptor.CURRENT_VERSION + 1
	var chat_before := Session.chat_history.size()
	# Refused outside endless play and from a client.
	MatchPhases.machine.phase = P.COMBAT
	var in_combat := MatchPhases.host_endless_arena()
	MatchPhases.machine.phase = P.CYCLE_RESULTS
	var at_results := MatchPhases.host_endless_arena()
	# The host's choice at the cycle results: the saved arena's exact request.
	var cycle_before := GameState.ids.cycle
	var started := MatchPhases.host_endless(saved_arena)
	var first := GenDescriptor.from_bytes(MatchArena.descriptor)
	var first_serial := MatchArena.serial
	check(in_combat != "" and at_results != "" and started == "" and MatchPhases.machine.endless and MatchPhases.phase() == P.LOADING
		and GameState.ids.cycle == cycle_before + 1 and first != null and first.request_bytes() == saved_arena.request_bytes() and first.players == 4
		and MatchArena.endless_choice.is_empty(),
		"endless arena: the host's saved arena at the cycle results is its exact request; changes are refused outside endless play")
	MatchPhases.machine.phase = P.ENDLESS
	MatchPhases.machine.duration_ms = PhaseMachine.NO_DEADLINE
	Session.is_host = false
	var as_client := MatchPhases.host_endless_arena()
	Session.is_host = true
	# A random new arena: a new round of the endless cycle, frozen economy, nothing else changes.
	var money := Economy.money(me)
	var round_before := GameState.ids.round_in_cycle
	var arenas_before := int(MatchPhases.stats.endless_arenas)
	var random_answer := MatchPhases.host_endless_arena()
	var second := GenDescriptor.from_bytes(MatchArena.descriptor)
	var told := _system_since(chat_before).any(func(t: String) -> bool: return t.contains("new endless arena") and t.contains("a random seed"))
	check(as_client != "" and random_answer == "" and MatchPhases.phase() == P.LOADING and MatchPhases.machine.endless and Economy.frozen()
		and GameState.ids.cycle == cycle_before + 1 and GameState.ids.round_in_cycle == round_before + 1 and MatchArena.serial == first_serial + 1
		and second.seed_value == (8930 + MatchArena.serial - 1) and second.players == 2 and second.seed_value != 9399 and told
		and Economy.money(me) == money and Builds.levels_of(me).is_empty() and not CycleResults.has_result()
		and int(MatchPhases.stats.endless_arenas) == arenas_before + 1,
		"endless arena: a random new arena is a new round of the endless cycle (never the rotation), announced; money, builds and results unchanged")
	MatchPhases.machine.phase = P.LOADING
	var while_loading := MatchPhases.host_endless_arena()
	# Another version: a new generation from the same seed, announced; an entered seed: its request.
	MatchPhases.machine.phase = P.ENDLESS
	var older_answer := MatchPhases.host_endless_arena(older)
	var third := GenDescriptor.from_bytes(MatchArena.descriptor)
	var told_older := _system_since(chat_before).any(func(t: String) -> bool: return t.contains(GenDescriptor.seed_text(9302)) and t.contains("not a reproduction"))
	MatchPhases.machine.phase = P.ENDLESS
	var entered := GenDescriptor.create(GenDescriptor.parse_seed("lava party"), 2)
	var entered_answer := MatchPhases.host_endless_arena(entered)
	var fourth := GenDescriptor.from_bytes(MatchArena.descriptor)
	check(while_loading != "" and older_answer == "" and third.seed_value == 9302 and third.version == GenDescriptor.CURRENT_VERSION and told_older
		and entered_answer == "" and fourth.request_bytes() == entered.request_bytes() and Economy.money(me) == money and Economy.frozen(),
		"endless arena: another version's seed is a new generation, announced; an entered seed is its request; refused while loading")
	# The lobby ends endless play and clears any pending choice.
	MatchArena.endless_choice = saved_arena.to_bytes()
	MatchPhases._on_match_state(Session.State.LOBBY)
	MatchArena._reset_state()
	check(not MatchPhases.machine.endless and MatchArena.endless_choice.is_empty() and MatchArena._endless_saved == null and not Economy.frozen(),
		"endless arena: the lobby ends endless play and clears the pending choice")
	MatchSetup.options = saved_options
	MatchArena.test_seed = saved_seed
	Session.match_id = saved_match
	CycleResults._reset_state()
	ScoreLedger._reset_state()
	Economy._reset_state()
	Builds.reset()
	GameState.ids.restore(saved_ids)
	Groups.config.teams_enabled = saved_enabled
	MatchPhases._reset_state()
	MatchPhases.machine.phase = saved_phase
	Session.roster = saved_roster
	Session.is_host = was_host
	Session.state = was_state
	if Online.provider:
		Online.provider.local_user_id = saved_user


## PBZ-092 (GEN-03, GEN-15): random, custom and mixed rotations: slots of saved arenas (empty =
## random) on the wire within one packet, hostile forms refused; each cycle plays the slots from
## the first, repeating them; the host uses a saved arena's exact request (its original player
## count) when version and profile match, otherwise a new generation from the same seed announced
## as not a reproduction; too few spawns for the roster regenerates the same seed for the roster;
## a saved arena that generates differently is announced; library entries become slots and
## configuration warnings.
func test_match_rotation() -> void:
	var arena := ArenaGenerator.standard().generate(GenDescriptor.create(9201, 4))
	var saved_a := arena.descriptor
	var request_b := GenDescriptor.create(9202, 3)
	var older := GenDescriptor.create(9203, 5)
	older.version = GenDescriptor.CURRENT_VERSION + 1
	var small := GenDescriptor.create(9204, 2)
	var none := PackedByteArray()
	# Options: slots, kinds and texts; the cycle index loops over the slots.
	var o := MatchOptions.new()
	var mixed_ok := o.set_rotation([saved_a.to_bytes(), none, request_b.to_bytes()] as Array[PackedByteArray]) == ""
	var mixed_text := o.describe()
	var loop := [o.slot_for(0) == saved_a.to_bytes(), o.slot_for(1).is_empty(), o.slot_for(2) == request_b.to_bytes(), o.slot_for(3) == saved_a.to_bytes(),
		o.slot_for(-1).is_empty()]
	var back := MatchOptions.from_wire(o.to_wire())
	var custom := MatchOptions.new()
	custom.set_rotation([saved_a.to_bytes(), request_b.to_bytes()] as Array[PackedByteArray])
	var all_random := MatchOptions.new()
	all_random.set_rotation([none, none] as Array[PackedByteArray])
	var eleven: Array[PackedByteArray] = []
	for k in MatchOptions.MAX_SLOTS + 1:
		eleven.append(saved_a.to_bytes())
	var refusals := [MatchOptions.new().set_rotation(eleven), MatchOptions.new().set_rotation([PackedByteArray([1, 2, 3])] as Array[PackedByteArray])]
	check(mixed_ok and o.rotation == MatchOptions.Rotation.CUSTOM and o.rotation_text() == "Mixed rotation (2 saved, 1 random)" and mixed_text.contains("Mixed rotation")
		and loop.all(func(b: bool) -> bool: return b) and back != null and back.equals(o) and custom.rotation_text() == "Custom rotation (2 saved arenas)"
		and all_random.rotation == MatchOptions.Rotation.RANDOM and all_random.slots.is_empty() and all_random.rotation_text() == "Random seeds"
		and refusals.all(func(e: String) -> bool: return e != "") and MatchOptions.new().slot_for(0).is_empty(),
		"rotation: random, custom and mixed rotations from slots; each cycle loops over them; too many or invalid slots refused (%s)" % str(loop))
	# The wire: hostile forms refused; ten resolved arenas fit one packet.
	var good: Dictionary = o.to_wire()
	var hostile: Array = []
	for change: Dictionary in [{rs = null}, {rs = "x"}, {rs = eleven}, {rs = [1]}, {rs = [PackedByteArray([9, 9, 9])]}, {rs = [_bytes_of(GenDescriptor.MAX_BYTES + 1)]},
			{ro = 0}, {ro = 1, rs = []}, {ro = 1, rs = [none, none]}, {ro = 0, rs = [none]}]:
		hostile.append(good.merged(change, true))
	var no_rs := good.duplicate()
	no_rs.erase("rs")
	hostile.append(no_rs)
	var refused := 0
	for bad: Dictionary in hostile:
		if MatchOptions.validate(bad) != "" and MatchOptions.from_wire(bad) == null:
			refused += 1
	var biggest := MatchOptions.new()
	biggest.mode = MatchOptions.Mode.FFA
	biggest.dev_solo = true
	var ten := eleven.slice(0, MatchOptions.MAX_SLOTS)
	biggest.set_rotation(ten)
	var size := var_to_bytes(biggest.to_wire()).size()
	print("  match options with %d resolved rotation slots: %d bytes" % [MatchOptions.MAX_SLOTS, size])
	check(refused == hostile.size() and MatchOptions.validate(good) == "" and size < EOS_PACKET_LIMIT - RPC_HEADROOM,
		"rotation: %d hostile option forms refused; ten resolved arenas fit one packet (%d bytes)" % [refused, size])
	# The host: each map's request from its slot.
	var saved_ids := GameState.ids.capture()
	var was_host := Session.is_host
	var was_state := Session.state
	var saved_roster := Session.roster.duplicate(true)
	var saved_user := Online.provider.local_user_id if Online.provider else ""
	var saved_seed := MatchArena.test_seed
	var saved_match := Session.match_id
	var saved_options := MatchSetup.options
	if Online.provider:
		Online.provider.local_user_id = "ua"
	var me := Session.local_user_id()
	Session.roster.clear()
	for entry: Array in [[me, 0], ["ub", 1], ["uc", 2]]:
		Session.roster[str(entry[0])] = {user_id = str(entry[0]), name = "n-" + str(entry[0]), order = int(entry[1])}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Session.match_id = 5151
	MatchArena.test_seed = 8920
	var A := MatchArena
	A._reset_state()
	var rotation := MatchOptions.new()
	rotation.set_rotation([saved_a.to_bytes(), older.to_bytes(), none, small.to_bytes()] as Array[PackedByteArray])
	MatchSetup.options = rotation
	var chat_before := Session.chat_history.size()
	var stats_before: Dictionary = A.stats.duplicate()
	# Map 1: the saved arena's exact request (its own 4 players, not the roster's 3), reproduced.
	GameState.ids.round_in_cycle = 0
	A._host_new_arena(false)
	var first := GenDescriptor.from_bytes(A.descriptor)
	var made_first := ArenaGenerator.standard().generate(first)
	var first_answer := A.host_resolved(A.serial, made_first)
	check(first.request_bytes() == saved_a.request_bytes() and first.players == 4 and not first.is_resolved() and first_answer.is_empty()
		and A.resolution(A.serial) == saved_a.to_bytes() and int(A.stats.rotation_saved) == int(stats_before.rotation_saved) + 1,
		"rotation: a matching saved arena is its exact request with its original player count and reproduces exactly")
	# Map 2: another generator version: a new generation from the same seed, announced.
	GameState.ids.round_in_cycle = 1
	A._host_new_arena(false)
	var second := GenDescriptor.from_bytes(A.descriptor)
	var told_version := _system_since(chat_before).any(func(t: String) -> bool: return (t.contains(GenDescriptor.seed_text(older.seed_value))
		and t.contains("another generator version") and t.contains("not a reproduction")))
	check(second.seed_value == older.seed_value and second.version == GenDescriptor.CURRENT_VERSION and second.players == 5 and told_version,
		"rotation: a saved arena of another generator version becomes a new generation from the same seed, announced")
	# Map 3: a random slot.
	GameState.ids.round_in_cycle = 2
	A._host_new_arena(false)
	var third := GenDescriptor.from_bytes(A.descriptor)
	check(third.seed_value == (8920 + A.serial - 1) and third.players == 3 and not [saved_a.seed_value, older.seed_value, small.seed_value].has(third.seed_value),
		"rotation: a random slot is a random seed for the roster")
	# Map 4: a saved request for 2 players with 2 spawns: the same seed regenerated for the 3 players.
	GameState.ids.round_in_cycle = 3
	A._host_new_arena(false)
	var fourth := GenDescriptor.from_bytes(A.descriptor)
	var made_small := ArenaGenerator.standard().generate(fourth)
	made_small.definition["spawns"] = (made_small.definition["spawns"] as Array).slice(0, 2)
	var small_answer := A.host_resolved(A.serial, made_small)
	var regenerated := GenDescriptor.from_bytes(A.descriptor)
	var told_spawns := _system_since(chat_before).any(func(t: String) -> bool: return t.contains("has 2 spawns for 3 players"))
	check(fourth.request_bytes() == small.request_bytes() and small_answer.has("retry") and regenerated.seed_value == small.seed_value
		and regenerated.players == 3 and not regenerated.is_resolved() and A.resolution(A.serial).is_empty() and told_spawns,
		"rotation: too few spawns for the roster regenerates the same seed for the roster in place, announced")
	var made_again := ArenaGenerator.standard().generate(regenerated)
	check(A.host_resolved(A.serial, made_again).is_empty() and not A.resolution(A.serial).is_empty(),
		"rotation: the regenerated arena resolves normally")
	# Map 5 (the next cycle position loops): a saved arena that generates differently here is announced.
	GameState.ids.round_in_cycle = 4
	A._host_new_arena(false)
	var fifth := GenDescriptor.from_bytes(A.descriptor)
	var made_other := ArenaGenerator.standard().generate(fifth)
	made_other.descriptor = made_other.descriptor.resolved(made_other.descriptor.attempt, made_other.descriptor.fallback, _bytes_of(CanonicalWriter.SIGNATURE_BYTES))
	var other_answer := A.host_resolved(A.serial, made_other)
	var told_differs := _system_since(chat_before).any(func(t: String) -> bool: return t.contains("did not reproduce exactly"))
	check(fifth.request_bytes() == saved_a.request_bytes() and other_answer.is_empty() and A.resolution(A.serial) == made_other.descriptor.to_bytes()
		and told_differs and MatchArena.validate(A._capture_state()) == "" and A.describe().contains("saved arenas"),
		"rotation: the list loops into the next maps; a saved arena that generates differently is kept and announced (%s)" % A.describe())
	A._reset_state()
	MatchSetup.options = saved_options
	MatchArena.test_seed = saved_seed
	Session.match_id = saved_match
	Session.is_host = was_host
	Session.state = was_state
	Session.roster = saved_roster
	if Online.provider:
		Online.provider.local_user_id = saved_user
	GameState.ids.restore(saved_ids)
	# The library: entries become slots; configuration warnings for non-exact entries.
	var lib := SeedLibrary.new(Profile.data_dir.path_join("unit_rotation").path_join(SeedLibrary.FILE))
	var sky := SeedLibrary.new_entry(saved_a, "Sky", {spawns = 4})
	var old_entry := SeedLibrary.new_entry(older, "Old")
	var plain := SeedLibrary.new_entry(request_b, "Plain")
	for e: Dictionary in [sky, old_entry, plain]:
		lib.add(e)
	var slots := lib.rotation_slots(PackedStringArray([sky.id, SeedLibrary.RANDOM_SLOT, plain.id, "gone"]))
	var warnings := lib.rotation_warnings(PackedStringArray([sky.id, old_entry.id, plain.id]), 6)
	var no_warnings := lib.rotation_warnings(PackedStringArray([sky.id, plain.id]), 4)
	check(slots.size() == 4 and slots[0] == saved_a.to_bytes() and slots[1].is_empty() and slots[2] == request_b.to_bytes() and slots[3].is_empty()
		and warnings.size() == 2 and warnings[0].contains("Sky") and warnings[0].contains("spawns") and warnings[1].contains("another generator version")
		and no_warnings.is_empty(),
		"rotation: library entries become slots in order; entries that would not reproduce exactly are warned (%s)" % str(warnings))


func _bytes_of(count: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(count)
	b.fill(7)
	return b


## System chat lines since history index `from`.
func _system_since(from: int) -> Array:
	return Session.chat_history.slice(from).filter(func(e: Dictionary) -> bool: return str(e.get("kind", "")) == "system") \
		.map(func(e: Dictionary) -> String: return str(e.get("text", "")))


## PBZ-090 (GEN-03): the persistent seed library: entries survive a save and a fresh load exactly
## (labels, tokens with the whole descriptor, favorites, times, metadata); compatibility is exact
## only with the same generator version and profile and enough spawns; saves replace the file
## through a temporary file and an interrupted save is recovered; malformed entries are skipped
## with the original kept; an unreadable file is set aside for a new library; a newer schema is
## read-only and never overwritten; an older schema is migrated step by step with its original
## kept; limits hold.
func test_seed_library() -> void:
	var dir := Profile.data_dir.path_join("unit_seed_library")
	_clear_dir(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var file := dir.path_join(SeedLibrary.FILE)
	var made := ArenaGenerator.standard().generate(GenDescriptor.create(9001, 5))
	var spawns := (made.definition["spawns"] as Array).size()
	var older := GenDescriptor.create(9002, 3)
	older.version = GenDescriptor.CURRENT_VERSION + 1
	var other_profile := GenDescriptor.create(9003, 4)
	other_profile.profile_digest = PackedByteArray(range(other_profile.profile_digest.size()))
	# Missing file: an empty library. Entries, then a save and a fresh load.
	var lib := SeedLibrary.new(file)
	lib.load_file()
	var empty_ok := lib.loaded and lib.entries.is_empty() and lib.problem == "" and not lib.read_only
	var arena := SeedLibrary.new_entry(made.descriptor, "  Lava\ttemple\u0007 ", {biome = "rocky", family = "temple", size = 76.5,
		gravity = 1.0, spawns = spawns, secret = "x", trap = {a = 1}})
	var request := SeedLibrary.new_entry(GenDescriptor.create(9004, 8))
	request.favorite = true
	var errors := [lib.add(arena), lib.add(request), lib.add(SeedLibrary.new_entry(older, "Old")), lib.add(SeedLibrary.new_entry(other_profile, "Tuned")),
		lib.add(arena)]
	var saved := lib.save_file()
	var again := SeedLibrary.new(file)
	again.load_file()
	var same := again.entries.size() == 4 and again.problem == ""
	for k in mini(again.entries.size(), lib.entries.size()):
		same = same and again.entries[k] == lib.entries[k]
	var first: Dictionary = again.entries[0] if not again.entries.is_empty() else {}
	check(empty_ok and errors.slice(0, 4).all(func(e: String) -> bool: return e == "") and str(errors[4]).contains("already") and saved == ""
		and same and str(first.get("label", "")) == "Lava temple" and SeedLibrary.descriptor_of(first).equals(made.descriptor)
		and first.get("meta", {}) == {biome = "rocky", family = "temple", size = 76.5, gravity = 1.0, spawns = spawns}
		and bool(again.entries[1].favorite) and str(again.entries[1].label).begins_with("Seed ") and not FileAccess.file_exists(file + ".tmp"),
		"seed library: entries survive a save and a fresh load exactly; labels and metadata cleaned; a duplicate id refused (%s)" % str(errors))
	# Compatibility: exact only with the same version and profile and enough spawns.
	var compat := [SeedLibrary.compat(again.entries[0], spawns), SeedLibrary.compat(again.entries[0], spawns + 1),
		SeedLibrary.compat(again.entries[1], 8), SeedLibrary.compat(again.entries[2], 2), SeedLibrary.compat(again.entries[3], 2)]
	check(compat == [GenDescriptor.Compat.EXACT, GenDescriptor.Compat.ROSTER_EXCEEDS, GenDescriptor.Compat.EXACT, GenDescriptor.Compat.VERSION_DIFFERS,
		GenDescriptor.Compat.PARAMETERS_DIFFER] and SeedLibrary.compat_text(again.entries[2], 2).contains("not a reproduction"),
		"seed library: exact reproduction only with the same generator version and profile and enough spawns (%s)" % str(compat))
	# The file: plain data with its format and schema; an interrupted save is recovered.
	var stored: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	var plain: bool = stored is Dictionary and stored.get("format") == SeedLibrary.FORMAT and int(stored.get("schema", 0)) == SeedLibrary.SCHEMA \
		and (stored.get("entries") as Array).size() == 4
	DirAccess.rename_absolute(file, file + ".tmp")
	var recovered := SeedLibrary.new(file)
	recovered.load_file()
	check(plain and recovered.entries.size() == 4 and FileAccess.file_exists(file) and not FileAccess.file_exists(file + ".tmp"),
		"seed library: a versioned plain file; an interrupted save is recovered from its temporary file")
	# Malformed entries: skipped and counted, the original kept, the rest normalized.
	var good: Dictionary = lib.entries[0].duplicate(true)
	var bad_token := good.merged({id = "aaaa01", token = "PBZ-NOT-A-SEED"}, true)
	var bad_id := good.merged({id = "../../x"}, true)
	var dup := good.duplicate(true)
	var odd := good.merged({id = "aaaa02", label = 5, favorite = "yes", saved = -3, meta = {size = INF, spawns = 2.5, biome = "a\nb"}}, true)
	_write_json(file, {format = SeedLibrary.FORMAT, schema = SeedLibrary.SCHEMA, entries = [good, bad_token, bad_id, dup, "x", null, odd]})
	var mixed := SeedLibrary.new(file)
	mixed.load_file()
	var normalized: Dictionary = mixed.entries[1] if mixed.entries.size() > 1 else {}
	check(mixed.entries.size() == 2 and mixed.skipped == 5 and mixed.kept_copy != "" and FileAccess.file_exists(mixed.kept_copy)
		and mixed.problem.contains("5 seed library entries") and not mixed.read_only and str(normalized.get("label", "")).begins_with("Seed ")
		and normalized.get("favorite") == false and int(normalized.get("saved", -1)) == 0 and (normalized.get("meta", {}) as Dictionary).is_empty(),
		"seed library: malformed entries skipped and counted with the original kept; odd fields normalized (%s)" % mixed.problem)
	# Unreadable files: set aside, a new library starts and can be saved.
	var unreadable := PackedStringArray()
	for content: String in ["not json {", JSON.stringify({format = "something else", schema = 1, entries = []}), JSON.stringify([1, 2]),
			JSON.stringify({format = SeedLibrary.FORMAT, schema = "one", entries = []}), JSON.stringify({format = SeedLibrary.FORMAT, schema = 0, entries = []}),
			JSON.stringify({format = SeedLibrary.FORMAT, schema = 1, entries = "none"})]:
		_write_text(file, content)
		var broken := SeedLibrary.new(file)
		broken.load_file()
		if broken.entries.is_empty() and not broken.read_only and broken.problem.contains("could not be read") and FileAccess.file_exists(broken.kept_copy) \
				and not FileAccess.file_exists(file) and broken.add(SeedLibrary.new_entry(made.descriptor)) == "" and broken.save_file() == "":
			unreadable.append(broken.kept_copy.get_file())
	var big := PackedByteArray()
	big.resize(SeedLibrary.MAX_FILE_BYTES + 1)
	big.fill(32)
	var handle := FileAccess.open(file, FileAccess.WRITE)
	handle.store_buffer(big)
	handle.close()
	var oversized := SeedLibrary.new(file)
	oversized.load_file()
	check(unreadable.size() == 6 and oversized.problem.contains("larger than") and oversized.entries.is_empty(),
		"seed library: unreadable files (not JSON, another format, no schema, no migration path, no list, too large) are set aside for a new library (%d of 6)" % unreadable.size())
	# A newer schema: read-only, never overwritten.
	var newer_doc := {format = SeedLibrary.FORMAT, schema = SeedLibrary.SCHEMA + 1, entries = [good], future = {x = 1}}
	_write_json(file, newer_doc)
	var before := FileAccess.get_file_as_string(file)
	var newer := SeedLibrary.new(file)
	newer.load_file()
	var refusals := [newer.add(SeedLibrary.new_entry(made.descriptor)), newer.save_file()]
	check(newer.read_only and newer.entries.size() == 1 and newer.problem.contains("newer version") and not newer.remove(str(good.id))
		and refusals.all(func(e: String) -> bool: return e.contains("read-only")) and FileAccess.get_file_as_string(file) == before,
		"seed library: a newer schema is read as far as it validates and never overwritten")
	# An older schema: migrated step by step, the original kept, saved in the current schema.
	_write_json(file, {format = SeedLibrary.FORMAT, schema = 0, items = [good]})
	var old_lib := SeedLibrary.new(file)
	old_lib.migrations = {0: func(doc: Dictionary) -> Dictionary: return {format = doc.format, schema = 1, entries = doc.get("items", [])}}
	old_lib.load_file()
	var migrated_save := old_lib.save_file()
	var after: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	check(old_lib.migrated and old_lib.entries.size() == 1 and old_lib.kept_copy.get_file().contains("schema0") and FileAccess.file_exists(old_lib.kept_copy)
		and migrated_save == "" and after is Dictionary and int(after.get("schema", 0)) == SeedLibrary.SCHEMA,
		"seed library: an older schema is migrated, its original kept, and saved in the current schema (%s)" % old_lib.kept_copy.get_file())
	# Limits: a full library refuses more; extra entries in a file are skipped.
	var full := SeedLibrary.new(dir.path_join("full.json"))
	full.max_entries = 2
	var adds := [full.add(SeedLibrary.new_entry(made.descriptor)), full.add(SeedLibrary.new_entry(made.descriptor)), full.add(SeedLibrary.new_entry(made.descriptor))]
	full.save_file()
	var capped := SeedLibrary.new(dir.path_join("full.json"))
	capped.max_entries = 1
	capped.load_file()
	check(adds[0] == "" and adds[1] == "" and str(adds[2]).contains("full") and capped.entries.size() == 1 and capped.skipped == 1,
		"seed library: a full library refuses more entries and a file's extra entries are skipped")
	_clear_dir(dir)


## PBZ-091 (GEN-03): seed operations: save the arena being played (with its metadata) or a seed,
## rename, favorite and delete, each saved at once and undone when the save fails; copy gives the
## token alone; export and import round-trip the exact descriptors and labels; a bare seed imports
## as a new generation with this version's settings, labelled as such; duplicates and invalid
## input are reported; a read-only library refuses every change.
func test_seed_operations() -> void:
	var dir := Profile.data_dir.path_join("unit_seed_ops")
	_clear_dir(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var file := dir.path_join(SeedLibrary.FILE)
	var made := ArenaGenerator.standard().generate(GenDescriptor.create(9101, 6))
	var lib := SeedLibrary.new(file)
	lib.load_file()
	var changes := [0]
	lib.changed.connect(func() -> void: changes[0] += 1)
	# Save: the played arena with its metadata, then a request; the same token twice is refused.
	var saves := [lib.save_descriptor(made.descriptor, "Arena one", made.definition), lib.save_descriptor(GenDescriptor.create(77, 4)),
		lib.save_descriptor(made.descriptor, "again", made.definition), lib.save_descriptor(null)]
	var arena_id := str(lib.entries[0].id) if lib.entries.size() > 0 else ""
	var request_id := str(lib.entries[1].id) if lib.entries.size() > 1 else ""
	var meta: Dictionary = lib.entries[0].get("meta", {}) if lib.entries.size() > 0 else {}
	var expected_meta := SeedLibrary.clean_meta({biome = made.definition["biome"], family = (made.definition["topology"] as Dictionary)["family"],
		size = (made.definition["size"] as Dictionary)["diameter"], gravity = made.definition.get("gravity", 1.0), spawns = (made.definition["spawns"] as Array).size()})
	check(saves[0] == "" and saves[1] == "" and str(saves[2]).contains("Arena one") and saves[3] != "" and lib.entries.size() == 2
		and meta == expected_meta and meta.size() == 5 and _reloaded(file).size() == 2,
		"seed operations: the played arena is saved with its metadata, a request without; the same token is not saved twice (%s)" % str(saves))
	# Rename, favorite, delete: saved at once; unknown ids are reported.
	lib.entries[0].saved = 100
	lib.entries[1].saved = 200
	var edits := [lib.rename(arena_id, "  Sky\tbridge  "), lib.set_favorite(arena_id, true), lib.rename(request_id, " \u0007 "), lib.rename("nothere", "x"),
		lib.set_favorite("nothere", true)]
	var stored := _reloaded(file)
	var by_id := {}
	for e: Dictionary in stored:
		by_id[str(e.id)] = e
	check(edits.slice(0, 3).all(func(e: String) -> bool: return e == "") and str(edits[3]).contains("no longer") and str(edits[4]).contains("no longer")
		and str(by_id.get(arena_id, {}).get("label", "")) == "Sky bridge" and bool(by_id.get(arena_id, {}).get("favorite", false))
		and str(by_id.get(request_id, {}).get("label", "")) == "Seed " + GenDescriptor.seed_text(77) and changes[0] >= 5,
		"seed operations: rename (cleaned; empty becomes the seed text) and favorite are saved at once; unknown ids are reported (%s)" % str(edits))
	var newest := lib.save_descriptor(GenDescriptor.create(78, 4), "Newest")
	var order := lib.ordered_ids()
	check(newest == "" and order.size() == 3 and order[0] == arena_id and order[1] == str(lib.entries[2].id) and order[2] == request_id,
		"seed operations: display order is favorites first, then the newest")
	var deleted := [lib.delete(request_id), lib.delete(request_id)]
	check(deleted[0] == "" and str(deleted[1]).contains("no longer") and lib.index_of(request_id) < 0 and _reloaded(file).size() == 2,
		"seed operations: delete is saved at once; deleting twice is reported")
	# Copy: the token alone, which reproduces the exact descriptor.
	var copied := SeedLibrary.copy_text(made.descriptor)
	check(copied == made.descriptor.to_token() and GenDescriptor.from_token(copied).equals(made.descriptor) and not copied.contains(" ")
		and SeedLibrary.copy_text(null) == "" and SeedLibrary.copy_to_clipboard(null) != "",
		"seed operations: a copied seed is the token alone and reproduces the exact descriptor")
	# Export and import round trip into another library; duplicates are reported, not added.
	var exported := lib.export_text(lib.ordered_ids())
	var other := SeedLibrary.new(dir.path_join("other.json"))
	other.load_file()
	var first_import := other.import_text(exported, 4)
	var second_import := other.import_text(exported + "\n" + exported, 4)
	var round_trip := other.entries.size() == lib.entries.size()
	for k in mini(other.entries.size(), lib.entries.size()):
		var src: Dictionary = lib.entries[lib.index_of(str(lib.ordered_ids()[k]))]
		round_trip = round_trip and str(other.entries[k].token) == str(src.token) and str(other.entries[k].label) == str(src.label)
	check(round_trip and (first_import.added as PackedStringArray).size() == 2 and (first_import.errors as PackedStringArray).is_empty()
		and (first_import.notes as PackedStringArray).is_empty() and (second_import.added as PackedStringArray).is_empty()
		and (second_import.duplicates as PackedStringArray).size() == 4 and _reloaded(dir.path_join("other.json")).size() == 2,
		"seed operations: export and import round-trip exact tokens and labels; duplicates are reported, not added (%s)" % str(second_import))
	# A bare seed: this version's settings for the given players, not claimed as a reproduction.
	var parsed := [SeedLibrary.parse_import(GenDescriptor.seed_text(4242), 5), SeedLibrary.parse_import("12345", 9), SeedLibrary.parse_import("  lava party ", 1)]
	var bare_ok := true
	for item: Array[Dictionary] in parsed:
		bare_ok = bare_ok and item.size() == 1 and item[0].has("descriptor") and item[0].exact == false and str(item[0].note).contains("generation settings")
	var p0: GenDescriptor = parsed[0][0].descriptor
	var p1: GenDescriptor = parsed[1][0].descriptor
	var p2: GenDescriptor = parsed[2][0].descriptor
	check(bare_ok and p0.seed_value == 4242 and p0.players == 5 and not p0.is_resolved() and p1.seed_value == 12345 and p1.players == GenDescriptor.MAX_PLAYERS
		and p2.seed_value == GenDescriptor.parse_seed("lava party") and p2.players == GenDescriptor.MIN_PLAYERS
		and str(parsed[0][0].note).contains("5 players"),
		"seed operations: a bare seed (code, number or phrase) is a request with this version's settings, noted as not a reproduction")
	var seed_import := other.import_text("lava party", 3)
	check((seed_import.added as PackedStringArray).size() == 1 and (seed_import.notes as PackedStringArray).size() == 1,
		"seed operations: importing a bare seed saves it with its note")
	# Invalid input is reported line by line; nothing invalid is saved.
	var damaged := copied.substr(0, 10) + ("0" if copied[10] != "0" else "1") + copied.substr(11)  # a full 5-bit character
	var many := PackedStringArray()
	for k in SeedLibrary.IMPORT_MAX_LINES + 1:
		many.append(copied)
	var bad := [SeedLibrary.parse_import("", 4), SeedLibrary.parse_import(damaged, 4), SeedLibrary.parse_import("PBZ-%s\nnot a token" % "0".repeat(10), 4),
		SeedLibrary.parse_import("x".repeat(GenDescriptor.MAX_PHRASE + 1), 4), SeedLibrary.parse_import("\n".join(many), 4),
		SeedLibrary.parse_import("y".repeat(SeedLibrary.IMPORT_MAX_CHARS + 1), 4), SeedLibrary.parse_import("PBZ-" + "Z".repeat(300), 4)]
	var reported := 0
	for item: Array[Dictionary] in bad:
		if item.all(func(i: Dictionary) -> bool: return i.has("error") and str(i.error) != ""):
			reported += 1
	var mixed := other.import_text("%s\nnonsense line" % GenDescriptor.create(5150, 2).to_token(), 4)
	check(reported == bad.size() and str(bad[1][0].error).contains("checksum") and (bad[2] as Array).size() == 2
		and (mixed.added as PackedStringArray).size() == 1 and (mixed.errors as PackedStringArray).size() == 1
		and str((mixed.errors as PackedStringArray)[0]).contains("Line 2"),
		"seed operations: empty, damaged, unknown, overlong and oversized input is reported line by line; valid lines are still imported (%d of %d)" % [reported, bad.size()])
	# A failed save undoes the change: memory and file never disagree.
	var blocker := dir.path_join("blocker")
	_write_text(blocker, "a file, not a folder")
	var stuck := SeedLibrary.new(blocker.path_join(SeedLibrary.FILE))
	stuck.load_file()
	var stuck_save := stuck.save_descriptor(made.descriptor, "x", made.definition)
	stuck.entries.append(SeedLibrary.clean_entry(SeedLibrary.new_entry(made.descriptor, "kept")))
	var kept_id := str(stuck.entries[0].id)
	var stuck_ops := [stuck_save, stuck.rename(kept_id, "renamed"), stuck.set_favorite(kept_id, true), stuck.delete(kept_id),
		str(stuck.import_text(GenDescriptor.create(1, 2).to_token(), 2).errors)]
	check(stuck_ops.all(func(e: String) -> bool: return e.contains("could not be saved")) and stuck.entries.size() == 1
		and str(stuck.entries[0].label) == "kept" and stuck.entries[0].favorite == false,
		"seed operations: a failed save undoes each change and reports it (%s)" % str(stuck_ops))
	# A read-only library refuses every change.
	_write_text(file, JSON.stringify({format = SeedLibrary.FORMAT, schema = SeedLibrary.SCHEMA + 1, entries = []}))
	var newer := SeedLibrary.new(file)
	newer.load_file()
	newer.entries.append(SeedLibrary.clean_entry(SeedLibrary.new_entry(made.descriptor, "future")))
	var future_id := str(newer.entries[0].id)
	var refused := [newer.save_descriptor(GenDescriptor.create(2, 2)), newer.rename(future_id, "y"), newer.set_favorite(future_id, true), newer.delete(future_id),
		str(newer.import_text(GenDescriptor.create(3, 2).to_token(), 2).errors)]
	check(refused.all(func(e: String) -> bool: return e.contains("read-only")) and newer.entries.size() == 1 and str(newer.entries[0].label) == "future",
		"seed operations: a read-only library refuses every change (%s)" % str(refused))
	_clear_dir(dir)


## The entries a fresh SeedLibrary reads from `file_path`.
func _reloaded(file_path: String) -> Array[Dictionary]:
	var again := SeedLibrary.new(file_path)
	again.load_file()
	return again.entries


func _write_json(file_path: String, data: Variant) -> void:
	_write_text(file_path, JSON.stringify(data))


func _write_text(file_path: String, content: String) -> void:
	var f := FileAccess.open(file_path, FileAccess.WRITE)
	f.store_string(content)
	f.close()


func _clear_dir(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	for name in DirAccess.get_files_at(dir_path):
		DirAccess.remove_absolute(dir_path.path_join(name))
	DirAccess.remove_absolute(dir_path)


## Runs an ArenaLoader on `record`: [world or null, error, frames while loading, generation ms, nodes ms].
func _load_arena(record: Dictionary) -> Array:
	var loader := ArenaLoader.new()
	var out: Array = [null, "", 0, 0.0, 0.0]
	var done := [false]
	loader.finished.connect(func(w: MatchWorld, e: String) -> void:
		out[0] = w
		out[1] = e
		out[3] = loader.generate_ms
		out[4] = loader.build_ms
		done[0] = true)
	add_child(loader)
	loader.start(record)
	var frames := 0
	var deadline := Time.get_ticks_msec() + 20000
	while not done[0] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		frames += 1
	out[2] = frames
	if not done[0]:
		out[1] = "timed out"
	return out


## PBZ-089: a scripted arena authority for ArenaLoader tests (test_arena_verification).
class FakeArbiter:
	extends ArenaLoader.Arbiter
	var host := false
	var resolved := PackedByteArray()
	var answers: Array = []  # host_resolved answers in order (then {})
	var layout_answer: Dictionary = {}
	var host_results: Array = []  # [descriptor bytes, ok, error] per host_resolved call
	var stages: Array = []
	var requests := 0
	var failures: Array = []

	func is_host() -> bool:
		return host

	func host_resolved(_arena_serial: int, made: GenResult) -> Dictionary:
		host_results.append([made.descriptor.to_bytes() if made.descriptor != null else PackedByteArray(), made.ok(), made.error])
		var next: Dictionary = answers.pop_front() if not answers.is_empty() else {}
		return next

	func resolution(_arena_serial: int) -> PackedByteArray:
		return resolved

	func request_layout(_arena_serial: int) -> void:
		requests += 1

	func layout(_arena_serial: int) -> Dictionary:
		return layout_answer

	func progress(_arena_serial: int, loading_stage: int) -> void:
		stages.append(loading_stage)

	func failed(arena_serial: int, error: String) -> void:
		failures.append([arena_serial, error])


## PBZ-124 (UI-01, ART_DIRECTION.md §3, §7, §8, §15.5): the branding and the shared theme. The
## display face (original, drawn by tools/art/make_font.py) has every letter, digit and the common
## punctuation, lower case mapping to the capitals; the logo and the icon have transparent
## backgrounds; the icon file holds six sizes; every branding path the project uses exists and none
## points into concept_art/ (kept out of the build); the theme keeps the inherited type variations,
## uses the display face for titles and buttons, gives controller focus a thick ring, and its text
## colours meet WCAG contrast on their backgrounds (4.5:1 for body text, 3:1 for large titles).
func test_pbz_branding() -> void:
	var theme := ThemeDB.get_project_theme()
	var display := load("res://ui/theme/fonts/pbz_display.ttf") as FontFile
	var missing := PackedStringArray()
	if display != null:
		for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!?.,:;-+=_/'\"()%#<>*$·":  # PBZ-130: $ and ·
			if not display.has_char(ch.unicode_at(0)):
				missing.append(ch)
	var upper := display.get_string_size("PAINTING BALL Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 40) if display != null else Vector2.ZERO
	var lower := display.get_string_size("painting ball z", HORIZONTAL_ALIGNMENT_LEFT, -1, 40) if display != null else Vector2.ONE
	check(display != null and missing.is_empty() and upper.x > 200.0 and upper == lower,
		"branding: the display face has every letter, digit and common sign, lower case as capitals (missing: %s; width %.0f px at 40)" % [
			", ".join(missing), upper.x])
	var logo := Product.logo()
	var logo_image := logo.get_image() if logo != null else null
	var icon := load(str(ProjectSettings.get_setting("application/config/icon"))) as Texture2D
	var icon_image := icon.get_image() if icon != null else null
	var transparent := logo_image != null and icon_image != null and logo_image.get_pixel(0, 0).a < 0.05 \
		and logo_image.get_pixel(logo_image.get_width() - 1, logo_image.get_height() - 1).a < 0.05 \
		and logo_image.get_pixel(logo_image.get_width() / 2, logo_image.get_height() / 2).a > 0.95 \
		and icon_image.get_pixel(0, 0).a < 0.05 and icon_image.get_pixel(128, 128).a > 0.95
	var ico := FileAccess.get_file_as_bytes("res://ui/branding/pbz_icon.ico")
	var ico_sizes := ico.decode_u16(4) if ico.size() > 6 and ico.decode_u16(2) == 1 else 0
	var preset := ConfigFile.new()
	preset.load("res://export_presets.cfg")
	var paths := [str(ProjectSettings.get_setting("application/config/icon")), str(ProjectSettings.get_setting("application/boot_splash/image")),
		str(ProjectSettings.get_setting("product/logo")), str(ProjectSettings.get_setting("gui/theme/custom")),
		str(preset.get_value("preset.0.options", "application/icon", ""))]
	var bad_paths := paths.filter(func(p: String) -> bool: return not ResourceLoader.exists(p) and not FileAccess.file_exists(p) or p.contains("concept_art"))
	check(transparent and logo_image.get_width() == 1280 and icon_image.get_width() == 256 and ico_sizes == 6 and bad_paths.is_empty()
		and FileAccess.file_exists("res://concept_art/.gdignore"),
		"branding: transparent logo (1280 px) and icon (256 px), a six-size icon file, every branding path present and outside concept_art (%s)" % [
			", ".join(bad_paths)])
	var variations := ["TitleLabel", "HeaderLabel", "SectionLabel", "DimLabel", "FeedbackLabel", "HudLabel"]
	var kept := variations.all(func(v: String) -> bool: return theme.get_type_variation_base(v) == &"Label")
	var focus := theme.get_stylebox("focus", "Button") as StyleBoxFlat
	var display_used := theme.get_font("font", "TitleLabel") == display and theme.get_font("font", "Button") == display \
		and not theme.has_font("font", "LineEdit")
	check(theme != null and kept and display_used and focus != null and not focus.draw_center and focus.border_width_left >= 3,
		"branding: the theme keeps the inherited type variations, the display face on titles and buttons, body text on the default font, a thick focus ring")
	var panel := (theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat).bg_color
	var pairs := {
		"label on a panel": [theme.get_color("font_color", "Label"), panel, 4.5],
		"dim label on a panel": [theme.get_color("font_color", "DimLabel"), panel, 4.5],
		"button text": [theme.get_color("font_color", "Button"), (theme.get_stylebox("normal", "Button") as StyleBoxFlat).bg_color, 4.5],
		"hovered button text": [theme.get_color("font_hover_color", "Button"), (theme.get_stylebox("hover", "Button") as StyleBoxFlat).bg_color, 4.5],
		"pressed button text": [theme.get_color("font_pressed_color", "Button"), (theme.get_stylebox("pressed", "Button") as StyleBoxFlat).bg_color, 3.0],
		"field text": [theme.get_color("font_color", "LineEdit"), (theme.get_stylebox("normal", "LineEdit") as StyleBoxFlat).bg_color, 4.5],
		"selected list text": [theme.get_color("font_selected_color", "ItemList"), (theme.get_stylebox("selected", "ItemList") as StyleBoxFlat).bg_color, 4.5],
		"title": [theme.get_color("font_color", "TitleLabel"), panel, 3.0],
		"section": [theme.get_color("font_color", "SectionLabel"), panel, 3.0],
	}
	var low := PackedStringArray()
	for name: String in pairs:
		var ratio := _contrast(pairs[name][0], pairs[name][1])
		if ratio < float(pairs[name][2]):
			low.append("%s %.1f" % [name, ratio])
	check(low.is_empty(), "branding: theme text contrast meets WCAG (below: %s)" % ", ".join(low))


static func _luminance(c: Color) -> float:
	var channel := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * channel.call(c.r) + 0.7152 * channel.call(c.g) + 0.0722 * channel.call(c.b)


static func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


## PBZ-126 (UI-01, UI-03; ART_DIRECTION.md §7–8): the menu components and the reskinned main
## menu, host, join, progress and lobby screens. Theme: MainMenuButton, AccentButton and StripPanel
## variations (the built-in MenuButton keeps the ordinary look), readable accent and strip text;
## swatches cached with a dark border; the backdrop's splashes fixed; the screens draw no colours
## of their own. Main menu: column slides in to its margin, every control fades in, focus lands on
## a usable button, the player card and footer never overlap the buttons or leave the screen at
## 16:9, 21:9 and 4:3. Host: painted title that paints in, Create Lobby accented and focused.
## Progress: the busy stroke runs. Lobby: colour chips beside player, team and colour names, the
## status word coloured, the accent leaving Ready once ready.
func test_menu_screens() -> void:
	var theme := ThemeDB.get_project_theme()
	var accent_bg := (theme.get_stylebox("normal", "AccentButton") as StyleBoxFlat).bg_color
	var accent_pressed := (theme.get_stylebox("pressed", "AccentButton") as StyleBoxFlat).bg_color
	var strip_bg := UIPalette.SKY_TOP.blend((theme.get_stylebox("panel", "StripPanel") as StyleBoxFlat).bg_color)
	var ratios := [_contrast(theme.get_color("font_color", "AccentButton"), accent_bg),
		_contrast(theme.get_color("font_pressed_color", "AccentButton"), accent_pressed),
		_contrast(theme.get_color("font_color", "DimLabel"), strip_bg),
		_contrast(theme.get_color("font_color", "MainMenuButton"), (theme.get_stylebox("normal", "MainMenuButton") as StyleBoxFlat).bg_color)]
	check(theme.get_type_variation_base(&"MainMenuButton") == &"Button" and theme.get_type_variation_base(&"AccentButton") == &"Button"
		and theme.get_type_variation_base(&"StripPanel") == &"PanelContainer" and not theme.has_stylebox("normal", "MenuButton")
		and theme.get_font_size("font_size", "MainMenuButton") == 28 and ratios.all(func(r: float) -> bool: return r >= 4.5),
		"menu screens: MainMenuButton, AccentButton and StripPanel variations, the built-in MenuButton unstyled, text contrast ≥ 4.5 (%s)" % str(ratios))
	var chip := UIKit.swatch(Color.RED)
	var chip_image := chip.get_image()
	check(chip == UIKit.swatch(Color(1, 0, 0, 0.5)) and chip.get_width() == UIKit.SWATCH_SIZE
		and chip_image.get_pixel(0, 0).to_html(false) == UIPalette.INK.to_html(false) and chip_image.get_pixel(8, 8).to_html(false) == "ff0000"
		and str(MenuBackdrop.splashes()) == str(MenuBackdrop.splashes()) and MenuBackdrop.splashes().size() == 4,
		"menu screens: colour chips cached per colour with a dark border; backdrop splashes the same every run")
	var colour_code := PackedStringArray()
	for path in ["res://ui/screens/main_menu.gd", "res://ui/screens/host_screen.gd", "res://ui/screens/join_screen.gd", "res://ui/screens/lobby_screen.gd",
			"res://ui/screens/progress_screen.gd", "res://ui/lobby_groups_panel.gd", "res://ui/lobby_code_field.gd"]:
		var source := FileAccess.get_file_as_string(path)
		for pattern in ["Color(", "Color.", "add_theme_color_override", "add_theme_stylebox_override", "add_theme_font"]:
			if source.contains(pattern):
				colour_code.append("%s: %s" % [path.get_file(), pattern])
	check(colour_code.is_empty(), "menu screens: no colour, style or font of their own (theme and UIPalette only): %s" % ", ".join(colour_code))
	# Main menu.
	var holder := Control.new()
	holder.size = Vector2(1152, 648)
	add_child(holder)
	var menu: Control = load("res://ui/screens/main_menu.gd").new()
	holder.add_child(menu)
	await get_tree().create_timer(0.9).timeout
	var buttons: Array[Button] = []
	for child in menu._column.get_children():
		if child is Button:
			buttons.append(child)
	var footer: Control = null
	for child in menu.get_children():
		if child is PanelContainer and (child as Control).theme_type_variation == &"StripPanel":
			footer = child
	var card := menu._name_edit.get_parent().get_parent().get_parent() as Control
	var shown := card.modulate.a == 1.0 and footer != null and footer.modulate.a == 1.0
	for b in buttons:
		shown = shown and is_equal_approx(b.modulate.a, 1.0) and b.theme_type_variation == &"MainMenuButton" and b.alignment == HORIZONTAL_ALIGNMENT_LEFT
	var focus := get_viewport().gui_get_focus_owner()
	check(buttons.size() >= 4 and shown and is_equal_approx(menu._column.position.x, menu.MARGIN)
		and (focus == menu._host or focus == menu._settings_button) and not (focus as Button).disabled,
		"main menu: the column slides in to its margin, every button (large, left-aligned) and both cards fade in, focus on a usable button (%s)" % [
			focus.name if focus else "none"])
	var overlaps := PackedStringArray()
	for screen_size: Vector2 in [Vector2(1152, 648), Vector2(1512, 648), Vector2(1152, 864)]:
		holder.size = screen_size
		await get_tree().process_frame
		await get_tree().process_frame
		var area := Rect2(holder.global_position, screen_size)
		var stack := buttons[0].get_global_rect()
		for b in buttons:
			stack = stack.merge(b.get_global_rect())
		for named: Array in [["buttons", stack], ["player card", card.get_global_rect()], ["footer", footer.get_global_rect()]]:
			if not area.encloses(named[1]):
				overlaps.append("%s outside at %s" % [named[0], screen_size])
		for pair: Array in [["card", card], ["footer", footer]]:
			if (pair[1] as Control).get_global_rect().intersects(stack):
				overlaps.append("%s over the buttons at %s" % [pair[0], screen_size])
		if card.get_global_rect().intersects(footer.get_global_rect()):
			overlaps.append("card over footer at %s" % screen_size)
	check(overlaps.is_empty(), "main menu: buttons, player card and footer inside the screen and apart at 16:9, 21:9 and 4:3 (%s)" % ", ".join(overlaps))
	menu.queue_free()
	# Host screen.
	holder.size = Vector2(1152, 648)
	var host: Control = load("res://ui/screens/host_screen.gd").new()
	holder.add_child(host)
	await get_tree().create_timer(0.8).timeout
	var stripes := host.find_children("*", "PaintStripe", true, false)
	var accented := host.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.theme_type_variation == &"AccentButton")
	focus = get_viewport().gui_get_focus_owner()
	check(stripes.size() == 1 and is_equal_approx((stripes[0] as PaintStripe).progress, 1.0) and accented.size() == 1
		and (accented[0] as Button).text == "Create Lobby" and focus == accented[0],
		"host screen: painted title painted in, Create Lobby the one accented action and focused")
	host.queue_free()
	# Progress screen: the busy stroke sweeps.
	var progress: Control = load("res://ui/screens/progress_screen.gd").new()
	progress.title = "Creating lobby"
	progress.cancel_text = ""
	holder.add_child(progress)
	await get_tree().create_timer(0.3).timeout
	var busy := progress.find_children("*", "PaintStripe", true, false)
	check(busy.size() == 1 and (busy[0] as PaintStripe).loop and (busy[0] as PaintStripe)._phase > 0.0, "progress screen: the busy paint stroke runs")
	progress.queue_free()
	# Lobby: three players, team colours on, the local player ready.
	var saved := {roster = Session.roster.duplicate(true), lobby = Session.lobby.duplicate(true), state = Session.state, host = Session.is_host,
		teams = Groups.teams.duplicate(), enabled = Groups.config.teams_enabled, override = Groups.config.color_override}
	var me := Session.local_user_id()
	Session.roster.clear()
	Session.roster[me] = {user_id = me, name = "Me", order = 0, host = true, peer_id = 1, ready = true, loaded = false}
	Session.roster["ub"] = {user_id = "ub", name = "Other", order = 1, host = false, peer_id = 2, ready = false, loaded = false}
	Session.roster["uc"] = {user_id = "uc", name = "Third", order = 2, host = false, peer_id = 3, ready = false, loaded = false, away = true}
	Session.lobby = {name = "Paint party", public = true, capacity = 8, late_join = false, code = "ABC123"}
	Session.state = Session.State.LOBBY
	Session.is_host = true
	Groups.config.teams_enabled = true
	Groups.config.color_override = true
	Groups.teams = {me: 0, "ub": 1, "uc": 1}
	var lobby: Control = load("res://ui/screens/lobby_screen.gd").new()
	holder.add_child(lobby)
	await get_tree().create_timer(0.3).timeout
	var tree: Tree = lobby._roster
	var columns: Array = tree.get_meta(&"columns", [])
	var team_column := columns.find("Team")
	var status_column := columns.size() - 1
	var rows := {}
	var item := tree.get_root().get_first_child() if tree.get_root() else null
	while item:
		rows[item.get_text(0).strip_edges()] = item
		item = item.get_next()
	var mine: TreeItem = null
	for key: String in rows:
		if key.contains("Me"):
			mine = rows[key]
	var team_colour := Groups.palette().color_at(Groups.config.team_colors[0])
	var chips := mine != null and mine.get_icon(0) == UIKit.swatch(team_colour) and team_column > 0 and mine.get_icon(team_column) == UIKit.swatch(team_colour) \
		and mine.get_text(team_column) == Groups.team_name(0)
	var away_row: TreeItem = null
	for key: String in rows:
		if key.contains("Third"):
			away_row = rows[key]
	var status_colours := mine != null and mine.get_text(status_column).begins_with("Ready") and mine.get_custom_color(status_column) == UIPalette.READY \
		and away_row != null and away_row.get_text(status_column).begins_with("Away") and away_row.get_custom_color(status_column) == UIPalette.AWAY
	var team_option: OptionButton = lobby._groups._team
	check(chips and status_colours and lobby._ready_button.text == "Unready" and lobby._ready_button.theme_type_variation == &"Button"
		and lobby._start_button.theme_type_variation == &"AccentButton" and team_option.get_item_icon(0) != null,
		"lobby: team colour chips beside the player and team names and in the team choices, Ready green and Away amber beside their words, the accent off Unready")
	lobby.queue_free()
	holder.queue_free()
	await get_tree().process_frame
	Session.roster = saved.roster
	Session.lobby = saved.lobby
	Session.state = saved.state
	Session.is_host = saved.host
	Groups.teams = saved.teams
	Groups.config.teams_enabled = saved.enabled
	Groups.config.color_override = saved.override


## PBZ-127 (UI-01, UI-12, SES-12): the reskinned settings window, in-match menu and dialogs, and the
## hidden unsupported options. SideTab variation (the open category gold with dark text, readable
## in every state); settings: painted title, every category a SideTab with only the open one
## pressed, Save Settings accented, the page's rows fading in; in-match menu: painted title saying
## the match keeps running, Resume accented and focused; dialogs: painted title; the three overlay
## scripts draw no colours of their own (UIKit.scrim). Unsupported: no interaction key on the
## Keybinds or Controller page (the action stays bound for the test fixtures), no voice or
## microphone wording in any visible setting's label or help, the Voice category hidden.
func test_settings_and_match_menu() -> void:
	var theme := ThemeDB.get_project_theme()
	var ratios := [
		_contrast(theme.get_color("font_color", "SideTab"), (theme.get_stylebox("normal", "SideTab") as StyleBoxFlat).bg_color),
		_contrast(theme.get_color("font_hover_color", "SideTab"), (theme.get_stylebox("hover", "SideTab") as StyleBoxFlat).bg_color),
		_contrast(theme.get_color("font_pressed_color", "SideTab"), (theme.get_stylebox("pressed", "SideTab") as StyleBoxFlat).bg_color),
		_contrast(theme.get_color("font_hover_pressed_color", "SideTab"), (theme.get_stylebox("hover_pressed", "SideTab") as StyleBoxFlat).bg_color)]
	check(theme.get_type_variation_base(&"SideTab") == &"Button" and (theme.get_stylebox("pressed", "SideTab") as StyleBoxFlat).bg_color == UIPalette.GOLD
		and ratios.all(func(r: float) -> bool: return r >= 4.5), "settings: SideTab variation, the open category gold, text contrast ≥ 4.5 in every state (%s)" % str(ratios))
	var holder := Control.new()
	holder.size = Vector2(1152, 648)
	add_child(holder)
	var panel := SettingsPanel.new()
	holder.add_child(panel)
	await get_tree().create_timer(0.6).timeout
	var tabs: Array = panel._tabs.values()
	var pressed := tabs.filter(func(t: Button) -> bool: return t.button_pressed)
	var all_side := tabs.all(func(t: Button) -> bool: return t.theme_type_variation == &"SideTab" and t.toggle_mode)
	var save := panel.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Save Settings")
	var stripes := panel.find_children("*", "PaintStripe", true, false)
	var rows_shown := panel._page.get_children().all(func(c: Node) -> bool: return not (c is CanvasItem) or is_equal_approx((c as CanvasItem).modulate.a, 1.0))
	check(tabs.size() == Settings.visible_categories().size() and all_side and pressed.size() == 1 and pressed[0] == panel._tabs[panel.current_category]
		and save.size() == 1 and (save[0] as Button).theme_type_variation == &"AccentButton" and stripes.size() == 1 and rows_shown,
		"settings: painted title, %d SideTab categories with only the open one pressed, Save Settings accented, rows faded in" % tabs.size())
	panel.show_category("audio")
	await get_tree().create_timer(0.5).timeout
	check(panel._tabs["audio"].button_pressed and not panel._tabs[Settings.visible_categories()[0].id].button_pressed
		and panel._page.get_children().all(func(c: Node) -> bool: return not (c is CanvasItem) or is_equal_approx((c as CanvasItem).modulate.a, 1.0)),
		"settings: switching category moves the gold to it and its rows fade in")
	panel.queue_free()
	var menu := EscapeMenu.new()
	holder.add_child(menu)
	await get_tree().create_timer(0.6).timeout
	var resume := menu.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Resume")
	var subtitle := menu.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text.contains("keeps running"))
	check(resume.size() == 1 and (resume[0] as Button).theme_type_variation == &"AccentButton" and get_viewport().gui_get_focus_owner() == resume[0]
		and subtitle.size() == 1 and menu.find_children("*", "PaintStripe", true, false).size() == 1,
		"match menu: painted title saying the match keeps running, Resume accented and focused")
	menu.queue_free()
	var dialog_source := FileAccess.get_file_as_string("res://ui/modal_dialog.gd")
	var own_colours := PackedStringArray()
	for path in ["res://ui/settings_panel.gd", "res://ui/escape_menu.gd", "res://ui/modal_dialog.gd"]:
		if FileAccess.get_file_as_string(path).contains("Color("):
			own_colours.append(path.get_file())
	check(own_colours.is_empty() and dialog_source.contains("UIKit.title_block(title)"),
		"overlays: settings, match menu and dialogs use UIKit.scrim and the palette, dialogs a painted title (%s)" % ", ".join(own_colours))
	# Unsupported options hidden.
	var listed := PackedStringArray()
	for controller in [false, true]:
		for def in InputActions.listed(controller):
			listed.append(str(def.id))
	var voice_words := PackedStringArray()
	for category: Dictionary in Settings.visible_categories():
		for id in Settings.ids_in(category.id):
			if not Settings.is_visible(id):
				continue
			var def := Settings.definition(id)
			var text := (str(def.get("label", "")) + " " + str(def.get("help", ""))).to_lower()
			if text.contains("voice") or text.contains("microphone"):
				voice_words.append(id)
	check(not listed.has("interact") and InputMap.has_action(&"interact") and not InputMap.action_get_events(&"interact").is_empty()
		and voice_words.is_empty() and not Settings.visible_categories().any(func(c: Dictionary) -> bool: return c.id == "voice"),
		"settings: no interaction key listed (still bound for fixtures), no voice or microphone wording in visible settings (%s), Voice category hidden" % ", ".join(voice_words))
	holder.queue_free()
	await get_tree().process_frame


## PBZ-128 (UI-01, NET-08, GAME.md 14): the Tab panel as the match scoreboard. During a match: title
## "Scoreboard" with the phase line, one strip per team (round points, map wins, cycle points), the
## statistic columns from ScoreLedger (round values, the cycle's in the tooltip; map wins for the
## cycle) aligned under their headings, rows ordered by team then score, the local row gold-edged,
## skin and team chips; every management control still in the focus chain, focus back on Close
## when a rebuild frees the focused control; outside a match the plain "Players" list; it fits a
## 1152 x 648 window and draws no colours of its own.
func test_scoreboard() -> void:
	var S := ScoreLedger.Stat
	var saved := {roster = Session.roster.duplicate(true), state = Session.state, host = Session.is_host, teams = Groups.teams.duplicate(),
		enabled = Groups.config.teams_enabled, override = Groups.config.color_override, rows = ScoreLedger.rows.duplicate(true),
		team_rows = ScoreLedger.teams.duplicate(true), phase = MatchPhases.machine.phase}
	var me := Session.local_user_id()
	Session.roster.clear()
	Session.roster[me] = {user_id = me, name = "Me", order = 0, host = true, peer_id = 1}
	Session.roster["ub"] = {user_id = "ub", name = "Other", order = 1, host = false, peer_id = 2}
	Session.roster["uc"] = {user_id = "uc", name = "Third", order = 2, host = false, peer_id = 3}
	Session.roster["ud"] = {user_id = "ud", name = "Fourth", order = 3, host = false, peer_id = 4}
	Groups.config.teams_enabled = true
	Groups.config.color_override = true
	Groups.teams = {me: 0, "ub": 1, "uc": 1, "ud": 0}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	ScoreLedger.rows.clear()
	var values := {me: [30, 70, 3, 2, 1], "ub": [10, 10, 1, 0, 0], "uc": [50, 80, 5, 1, 2], "ud": [40, 40, 4, 0, 0]}  # points, cycle points, kills, ring-outs, map wins
	for user: String in values:
		var v: Array = values[user]
		var row := PackedInt32Array()
		row.resize(ScoreLedger.ROW)
		row[S.POINTS] = v[0]
		row[ScoreLedger.STATS + S.POINTS] = v[1]
		row[S.KILLS] = v[2]
		row[ScoreLedger.STATS + S.KILLS] = v[2] + 6
		row[S.RING_OUTS] = v[3]
		row[ScoreLedger.STATS + S.MAP_WINS] = v[4]
		ScoreLedger.rows[user] = row
	ScoreLedger.teams = {0: PackedInt32Array([70, 150, 2]), 1: PackedInt32Array([60, 90, 1])}
	var holder := Control.new()
	holder.size = Vector2(1152, 648)
	add_child(holder)
	var panel := PlayerManagementPanel.new()
	holder.add_child(panel)
	panel._update()
	await get_tree().create_timer(0.6).timeout
	var strips := PackedStringArray()
	for team: int in panel._team_strips:
		strips.append((panel._team_strips[team] as Label).text)
	check(panel._title.text == "Scoreboard" and panel._subtitle.text.begins_with("Round ") and panel._teams_box.visible and strips.size() == 2
		and "70 pts" in strips[0] and "2 map wins" in strips[0] and "cycle 150 pts" in strips[0] and "60 pts" in strips[1] and "1 map win ·" in strips[1],
		"scoreboard: title, phase subtitle (%s), team strips (%s)" % [panel._subtitle.text, " | ".join(strips)])
	var order := PackedStringArray()
	for child in panel._rows_box.get_children():
		for user: String in panel._rows:
			if panel._rows[user].panel == child:
				order.append(user)
	var own: Dictionary = panel._rows[me]
	var labels: Array[Label] = own.stats
	var variations := panel._rows.keys().all(func(u: String) -> bool:
		return (panel._rows[u].panel as PanelContainer).theme_type_variation == (&"RowPanelSelf" if u == me else &"RowPanel"))
	check(order == PackedStringArray(["ud", me, "uc", "ub"]) and variations,
		"scoreboard: rows by team then score (%s), the local row gold-edged" % ", ".join(order))
	check(labels.size() == 6 and labels[0].text == "30" and labels[0].tooltip_text == "Cycle: 70" and labels[1].text == "3" and labels[1].tooltip_text == "Cycle: 9"
		and labels[2].text == "2" and labels[5].text == "1" and labels[5].tooltip_text == "",
		"scoreboard: score, kills, ring-outs and map wins from the ledger, cycle totals in the tooltips (%s)" % ", ".join(labels.map(func(l: Label) -> String: return l.text)))
	var headings := PackedStringArray()
	for child in panel._headings.get_children():
		if child is Label:
			headings.append((child as Label).text)
	var heading_score: Label = panel._headings.get_child(2)
	var aligned := absf(heading_score.global_position.x - labels[0].global_position.x) < 1.0 and absf(heading_score.size.x - labels[0].size.x) < 1.0
	check(", ".join(headings) == "Player, Score, Kills, Ring-outs, Headshots, Removals, Map wins, Ping, Team" and aligned,
		"scoreboard: headings (%s), Score heading over its values (%.0f / %.0f)" % [", ".join(headings), heading_score.global_position.x, labels[0].global_position.x])
	var skin: Variant = Groups.skin_color(me)
	var team_button := own.team as MenuButton
	check(skin is Color and (own.chip as TextureRect).texture == UIKit.swatch(skin) and team_button.icon != null
		and team_button.icon == UIKit.swatch(Groups.palette().color_at(Groups.config.team_colors[0])),
		"scoreboard: skin chip beside the name, team chip on the team button")
	var area := Rect2(holder.global_position, holder.size)
	var outside := PackedStringArray()
	if not area.encloses(panel._window.get_global_rect()):
		outside.append("window %s" % panel._window.get_global_rect())
	for user: String in panel._rows:
		var rect: Rect2 = (panel._rows[user].panel as Control).get_global_rect()
		var row_box := (panel._rows[user].panel as Control).get_child(0) as Control
		if not panel._window.get_global_rect().encloses(rect) or row_box.get_combined_minimum_size().x > rect.size.x + 0.5:
			outside.append(user)
	check(outside.is_empty(), "scoreboard: fits 1152 x 648, every row inside the window (%s; window %.0f wide)" % [", ".join(outside), panel._window.size.x])
	var other: Dictionary = panel._rows["ub"]
	var seen := {}
	var current: Control = panel._close_button
	for i in 160:
		if current == null or seen.has(current):
			break
		seen[current] = true
		current = current.find_next_valid_focus()
	var chain := [own.team, other.team, other.get("vote"), other.get("host_menu"), panel._to_lobby].all(func(c: Variant) -> bool: return c != null and seen.has(c))
	(other.team as Control).grab_focus()
	panel._rebuild()
	await get_tree().process_frame
	check(chain and get_viewport().gui_get_focus_owner() == panel._close_button,
		"scoreboard: management controls in the focus chain (%d stops), focus back on Close after a rebuild" % seen.size())
	MatchPhases.machine.phase = PhaseMachine.Phase.NONE
	panel._update()
	await get_tree().process_frame
	check(panel._title.text == "Players" and not panel._teams_box.visible and panel._rows.values().all(func(w: Dictionary) -> bool: return not w.has("stats"))
		and is_equal_approx(panel._window.custom_minimum_size.x, PlayerManagementPanel.PLAYERS_WIDTH),
		"scoreboard: outside a match the plain Players list (no statistics, no team strips)")
	var source := FileAccess.get_file_as_string("res://ui/player_management_panel.gd")
	check(not "Color(" in source and not "add_theme_color_override" in source and not "add_theme_stylebox_override" in source,
		"scoreboard: no colours of its own (theme and UIPalette only)")
	holder.queue_free()
	await get_tree().process_frame
	MatchPhases.machine.phase = saved.phase
	ScoreLedger.rows = saved.rows
	ScoreLedger.teams = saved.team_rows
	Session.roster = saved.roster
	Session.state = saved.state
	Session.is_host = saved.host
	Groups.teams = saved.teams
	Groups.config.teams_enabled = saved.enabled
	Groups.config.color_override = saved.override


## PBZ-129 (GAME.md 8.3, ECO-08, UI-01): the shop. ShopOffers: categories cover the catalogue once
## (an unknown entry goes to "Other"); an offer's level, current and next value, price, state and
## reason (buyable, too expensive, highest level, technical limit); the marker and hopper
## bottleneck and the compatibility notes; money text. ShopPanel in a shop phase (this peer the
## host, a real purchase through Shop): categories as SideTabs, rows with level and price, the
## firing summary, selecting previews without spending, Buy disabled when unaffordable, Buy
## spends exactly the price and raises one level with feedback, Ready toggles the shop's ready
## set, the focus chain row -> Buy -> row, closing when the phase ends, no colours of its own.
func test_shop_panel() -> void:
	var U := BalanceIds.Upgrade
	var b := Balance.active()
	var cats := ShopOffers.categories(b)
	var covered := {}
	var duplicate := false
	for c: Dictionary in cats:
		for id: int in c.ids:
			duplicate = duplicate or covered.has(id)
			covered[id] = true
	var extra := BalanceConfig.new()
	extra.upgrades.append(UpgradeSpec.make(99 as BalanceIds.Upgrade, &"unit_extra", "Unit Extra", 50, 3, 0.1))
	var extra_cats := ShopOffers.categories(extra)
	var last: Dictionary = extra_cats[extra_cats.size() - 1]
	check(cats.size() == 4 and cats[0].title == "Marker" and cats[0].ids.size() == 7 and covered.size() == b.upgrades.size() and not duplicate
		and last.title == "Other" and last.ids.size() == 1 and last.ids[0] == 99,
		"shop offers: four categories cover the catalogue once (%d of %d), an unknown entry under Other" % [covered.size(), b.upgrades.size()])
	var price := b.next_price(U.MARKER_TIER, 0)
	var poor := ShopOffers.offer(U.MARKER_TIER, {}, price - 20, b)
	var buy := ShopOffers.offer(U.MOVE_SPEED, {}, 10000, b)
	var top := ShopOffers.offer(U.ELECTRIC_FEED, {U.ELECTRIC_FEED: 1}, 10000, b)
	var limit := ShopOffers.offer(U.MOVE_SPEED, {U.MOVE_SPEED: 100000}, 1 << 40, b)
	check(poor.state == ShopOffers.State.POOR and poor.price == price and poor.reason == "Not enough money: $20 more needed." and poor.level_text == "Level 0 of 6"
		and poor.current == "%s marker · 1/s" % Loadout.MARKER_NAMES[0] and poor.next == "%s marker · 3/s" % Loadout.MARKER_NAMES[1],
		"shop offers: too expensive shows the price, the missing money and the preview (%s -> %s; %s)" % [poor.current, poor.next, poor.reason])
	check(buy.state == ShopOffers.State.BUY and buy.reason == "" and buy.next != buy.current and buy.level_text == "Level 0" and "No level limit" in buy.note
		and top.state == ShopOffers.State.MAX and top.next == "" and top.price == -1 and top.reason == "Highest level reached."
		and limit.state == ShopOffers.State.LIMIT and limit.reason != "",
		"shop offers: buyable (%s -> %s), highest level, technical limit (%s)" % [buy.current, buy.next, limit.reason])
	var limited := ShopOffers.note(U.MARKER_TIER, {U.MARKER_TIER: 3}, b)
	var freed := ShopOffers.note(U.MARKER_TIER, {U.MARKER_TIER: 3, U.ELECTRIC_FEED: 1}, b)
	var needs := ShopOffers.note(U.MARKER_TIER, {U.MARKER_TIER: 2}, b)
	var lift := ShopOffers.note(U.ELECTRIC_FEED, {U.MARKER_TIER: 3}, b)
	check(limited.begins_with("Limited: your gravity-fed hopper feeds only 5/s, so you fire 5/s, not 8/s.") and not freed.begins_with("Limited")
		and needs.begins_with("Needs the Electric Hopper to fire faster than 5/s") and "lifts the limit" in lift
		and ShopOffers.fire_summary({U.MARKER_TIER: 3}, b).ends_with("(limits the rate)") and not "limits" in ShopOffers.fire_summary({U.MARKER_TIER: 3, U.ELECTRIC_FEED: 1}, b)
		and "reloads slower" in ShopOffers.note(U.HOPPER_CAPACITY, {}, b) and "Keeps the tank size" in ShopOffers.note(U.COMPRESSED_AIR, {}, b),
		"shop offers: the hopper bottleneck and compatibility notes (%s | %s)" % [limited, needs])
	check(ShopOffers.money_text(0) == "$0" and ShopOffers.money_text(1240) == "$1,240" and ShopOffers.money_text(1234567) == "$1,234,567"
		and ShopOffers.money_text(-50) == "-$50" and not ShopOffers.anything_affordable({}, 0, b) and ShopOffers.anything_affordable({}, 80, b),
		"shop offers: money text and the affordable test")
	# The panel in a shop phase, this peer the host.
	var saved := {roster = Session.roster.duplicate(true), state = Session.state, host = Session.is_host, phase = MatchPhases.machine.phase,
		user = Online.provider.local_user_id}
	Online.provider.local_user_id = "ua"
	Session.roster.clear()
	Session.roster["ua"] = {user_id = "ua", name = "Me", order = 0, host = true}
	Session.roster["ub"] = {user_id = "ub", name = "Other", order = 1}
	Session.is_host = true
	Session.state = Session.State.ACTIVE
	Builds.reset()
	Economy._reset_state()
	Shop._reset_state()
	MatchPhases.machine.phase = PhaseMachine.Phase.SHOP
	Shop.ready_phase = MatchPhases.machine.serial
	Economy.host_credit("ua", price + 30)
	var holder := Control.new()
	holder.size = Vector2(1152, 648)
	add_child(holder)
	var panel := ShopPanel.new()
	holder.add_child(panel)
	await get_tree().create_timer(0.5).timeout
	var row: Dictionary = panel._rows.get(int(U.MARKER_TIER), {})
	check(panel._tabs.size() == 4 and panel._tabs[0].button_pressed and panel._tabs[0].theme_type_variation == &"SideTab" and panel._rows.size() == 7
		and panel._fire.visible and panel._fire.text.begins_with("Fires 1/s") and (row.level as Label).text == "0/6"
		and (row.price as Label).text == ShopOffers.money_text(price) and (row.price as Label).theme_type_variation == &"PriceLabel"
		and panel._money.text == ShopOffers.money_text(price + 30) and panel._ready_count.text == "Ready 0 of 2",
		"shop panel: categories, rows with level and price, firing summary, wallet, ready count (%s · %s)" % [panel._money.text, panel._ready_count.text])
	var focused := get_viewport().gui_get_focus_owner()
	check(focused == row.button and panel._selected == U.MARKER_TIER and not panel._buy.disabled and panel._buy.text == "Buy for %s" % ShopOffers.money_text(price)
		and (row.button as Button).focus_neighbor_right == (row.button as Button).get_path_to(panel._buy) and panel._buy.focus_neighbor_left == panel._buy.get_path_to(row.button),
		"shop panel: the first upgrade focused and previewed, Buy beside it in the focus chain (%s)" % panel._buy.text)
	panel.select(U.ELECTRIC_FEED)
	await get_tree().process_frame
	var electric_price := b.next_price(U.ELECTRIC_FEED, 0)
	check(panel._buy.disabled and panel._detail_reason.text.begins_with("Not enough money") and Economy.money("ua") == price + 30
		and ((panel._rows[int(U.ELECTRIC_FEED)].price as Label).theme_type_variation == &"DimLabel") and electric_price > price + 30,
		"shop panel: selecting previews without spending; an unaffordable upgrade cannot be bought (%s)" % panel._detail_reason.text)
	# PBZ-133: the detail card renders the marker after the selected equipment purchase.
	var electric_shown := bool(panel._preview.model.parts.electric) and panel._preview_caption.text == "YOUR MARKER AFTER THIS PURCHASE"
	panel.select(U.MARKER_TIER)
	await get_tree().process_frame
	var tier_shown := int(panel._preview.model.parts.marker) == 1 and not bool(panel._preview.model.parts.electric)
	check(electric_shown and tier_shown and panel._preview.viewport.own_world_3d and panel._preview.model.get_child_count() > 10
		and MarkerPreview.preview_levels(U.JUMP_CHARGES, {}, true).is_empty() and MarkerPreview.preview_levels(U.BARREL_TIER, {}, false).is_empty(),
		"shop panel: the card shows the marker after the selected equipment purchase in its own world (%s, %s)" % [electric_shown, tier_shown])
	panel._buy.pressed.emit()
	await get_tree().process_frame
	check(Economy.money("ua") == 30 and Builds.level_of("ua", U.MARKER_TIER) == 1 and panel._status.text.begins_with("Bought Marker:")
		and (row.level as Label).text == "1/6" and panel._fire.text.begins_with("Fires 3/s") and panel._pending == -1,
		"shop panel: Buy spends exactly the price and raises one level, with feedback (%s)" % panel._status.text)
	panel._ready_button.pressed.emit()
	await get_tree().process_frame
	var readied := Shop.is_ready() and panel._ready_button.text == "Not Ready" and panel._ready_count.text == "Ready 1 of 2"
	panel._ready_button.pressed.emit()
	await get_tree().process_frame
	check(readied and not Shop.is_ready() and panel._ready_button.text == "Ready" and panel._ready_button.theme_type_variation == &"AccentButton",
		"shop panel: Ready toggles this player's ready state")
	panel._tabs[2].pressed.emit()
	await get_tree().process_frame
	check(panel._category == 2 and not panel._fire.visible and panel._rows.has(int(U.DODGE_CHARGES)) and panel._tabs[2].button_pressed,
		"shop panel: switching category")
	var area := Rect2(holder.global_position, holder.size)
	var window := (panel._list.get_parent().get_parent().get_parent() as Control)
	check(area.encloses(window.get_global_rect()), "shop panel: fits 1152 x 648 (%s)" % window.get_global_rect())
	MatchPhases.machine.phase = PhaseMachine.Phase.LOADING
	await get_tree().process_frame
	await get_tree().process_frame
	var source := FileAccess.get_file_as_string("res://ui/shop/shop_panel.gd")
	check(not is_instance_valid(panel) or panel.is_queued_for_deletion(), "shop panel: closes when the shop phase ends")
	check(not "Color(" in source and not "add_theme_color_override" in source and not "add_theme_stylebox_override" in source,
		"shop panel: no colours of its own (theme only)")
	holder.queue_free()
	await get_tree().process_frame
	Builds.reset()
	Economy._reset_state()
	Shop._reset_state()
	MatchPhases.machine.phase = saved.phase
	Session.roster = saved.roster
	Session.state = saved.state
	Session.is_host = saved.host
	Online.provider.local_user_id = saved.user


## PBZ-130 (UI-04, GAME.md 14): the arcade HUD. Warnings (out of gas, empty hopper with the reload
## key or reloading, low gas, low paint, none); charge pips (size, clamping, progress only while a
## charge is missing); round label and team or free-for-all score entries; the reward line; the
## status plates inside a 1152 x 648 screen during a match and hidden outside one; readable plate
## text over the brightest background (WCAG); no colours of their own in the HUD scripts.
func test_arcade_hud() -> void:
	var ammo := MarkerAmmo.full(Loadout.starting())
	var key := PlayerInput.action_label(&"reload").to_upper()
	var texts := PackedStringArray()
	texts.append(HudStatus.warning_text(ammo))
	ammo.paint = 8
	texts.append(HudStatus.warning_text(ammo))
	ammo.gas = 9
	texts.append(HudStatus.warning_text(ammo))
	ammo.paint = 0
	texts.append(HudStatus.warning_text(ammo))
	ammo.start_reload(0, 1000)
	texts.append(HudStatus.warning_text(ammo))
	ammo.gas = 0
	texts.append(HudStatus.warning_text(ammo))
	check(texts == PackedStringArray(["", "LOW PAINT · %s TO RELOAD" % key, "LOW GAS", "HOPPER EMPTY · %s TO RELOAD" % key, "HOPPER EMPTY · RELOADING",
		"OUT OF GAS · REFILL AT YOUR SPAWN"]), "arcade HUD: ammunition warnings by urgency (%s)" % " | ".join(texts))
	var pips := ChargePips.new()
	pips.set_state(3, 1, 0.5)
	var wide := pips.custom_minimum_size
	var first := [pips.total(), pips.available(), pips._progress]
	pips.set_state(2, 5, 0.3)
	check(first == [3, 1, 0.5] and is_equal_approx(wide.x, 3 * (2 * ChargePips.RADIUS + ChargePips.GAP) - ChargePips.GAP + 2 * ChargePips.OUTLINE)
		and pips.total() == 2 and pips.available() == 2 and pips._progress == 0.0,
		"arcade HUD: charge pips size by count, clamp, and show progress only while a charge is missing")
	pips.free()
	var saved := {roster = Session.roster.duplicate(true), state = Session.state, host = Session.is_host, teams = Groups.teams.duplicate(),
		enabled = Groups.config.teams_enabled, override = Groups.config.color_override, rows = ScoreLedger.rows.duplicate(true),
		team_rows = ScoreLedger.teams.duplicate(true), phase = MatchPhases.machine.phase, user = Online.provider.local_user_id}
	Online.provider.local_user_id = "ua"
	Session.roster.clear()
	Session.roster["ua"] = {user_id = "ua", name = "Me", order = 0, host = true}
	Session.roster["ub"] = {user_id = "ub", name = "Bo", order = 1}
	Session.roster["uc"] = {user_id = "uc", name = "Cyrus", order = 2}
	Session.state = Session.State.ACTIVE
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	ScoreLedger.rows.clear()
	for user: String in {"ua": 12, "ub": 30, "uc": 7}:
		var row := PackedInt32Array()
		row.resize(ScoreLedger.ROW)
		row[ScoreLedger.Stat.POINTS] = {"ua": 12, "ub": 30, "uc": 7}[user]
		ScoreLedger.rows[user] = row
	Groups.config.teams_enabled = false
	var ffa := HudStatus.score_entries("ua")
	Groups.config.teams_enabled = true
	Groups.config.color_override = true
	Groups.teams = {"ua": 1, "ub": 0, "uc": 1}
	ScoreLedger.teams = {0: PackedInt32Array([30, 30, 0]), 1: PackedInt32Array([19, 19, 1])}
	var teams := HudStatus.score_entries("ua")
	check(ffa.size() == 2 and ffa[0].caption == "YOU" and ffa[0].value == 12 and ffa[1].caption == "BO" and ffa[1].value == 30
		and teams.size() == Groups.config.team_count and teams[1].caption == "YOU" and teams[1].own and teams[1].value == 19 and teams[0].value == 30
		and teams[0].chip != null and HudStatus.round_text() == "ROUND %d/%d" % [GameState.ids.round_in_cycle + 1, MatchPhases.machine.maps],
		"arcade HUD: round label, free-for-all (you and the best opponent) and team score entries with chips")
	var holder := Control.new()
	holder.size = Vector2(1152, 648)
	add_child(holder)
	var status := HudStatus.new()
	holder.add_child(status)
	await get_tree().process_frame
	status.refresh()
	await get_tree().process_frame
	var area := Rect2(holder.global_position, holder.size)
	var plates := [status._clock_plate, status._score_plate]
	var inside := plates.all(func(p: Control) -> bool: return p.visible and area.encloses(p.get_global_rect()))
	var cells := status._left_scores.get_child_count() + status._right_scores.get_child_count()
	check(status.visible and inside and cells == teams.size() and status._score.text == "12" and status._money.text == "$0"
		and not status._gear_plate.visible and not status._move_plate.visible and status.warning.text == "",
		"arcade HUD: clock and score plates inside the screen, one score cell per team, gear and charges hidden without a player")
	MatchPhases.machine.phase = PhaseMachine.Phase.NONE
	status.refresh()
	check(not status.visible, "arcade HUD: hidden outside a match")
	holder.queue_free()
	var theme := ThemeDB.get_project_theme()
	var plate := (theme.get_stylebox("panel", "HudPlate") as StyleBoxFlat).bg_color
	var worst := Color.WHITE.blend(plate)  # the plate over a white sky
	var ratios := [_contrast(theme.get_color("font_color", "HudCaption"), worst), _contrast(theme.get_color("font_color", "HudValue"), worst),
		_contrast(theme.get_color("font_color", "HudMoney"), worst), _contrast(theme.get_color("font_color", "HudWarning"), worst)]
	check(ratios[0] >= 4.5 and ratios[1] >= 4.5 and ratios[2] >= 4.5 and ratios[3] >= 3.0,
		"arcade HUD: plate text readable over a white sky (caption, value, money ≥ 4.5; large warning ≥ 3: %s)" % str(ratios))
	var colours := PackedStringArray()
	for path in ["res://ui/hud/hud_status.gd", "res://ui/hud/match_hud.gd"]:
		var source := FileAccess.get_file_as_string(path)
		if "add_theme_color_override" in source or "add_theme_stylebox_override" in source:
			colours.append(path.get_file())
	check(colours.is_empty() and not "Color(" in FileAccess.get_file_as_string("res://ui/hud/hud_status.gd"),
		"arcade HUD: the status plates draw no colours of their own (%s)" % ", ".join(colours))
	await get_tree().process_frame
	MatchPhases.machine.phase = saved.phase
	ScoreLedger.rows = saved.rows
	ScoreLedger.teams = saved.team_rows
	Session.roster = saved.roster
	Session.state = saved.state
	Session.is_host = saved.host
	Groups.teams = saved.teams
	Groups.config.teams_enabled = saved.enabled
	Groups.config.color_override = saved.override
	Online.provider.local_user_id = saved.user


## PBZ-131 (UI-05, GAME.md §14): arcade hitmarkers, streak counters and announcements. Every line
## has a kind for its colour (head, kill, ring-out, removal, aura, hit); the banner takes the kind's
## theme variation and stroke colour, punches in and pulses on a repeat; a 20/s burst keeps one
## banner; the chain meter fills a cell per hit and a diamond per headshot and pops the new one; the
## points rise and fade; the streak view and text; banner, chain and warning stay apart and inside
## 1152 x 648; the palette's feedback colours differ and the theme has every announcement style.
func test_arcade_feedback() -> void:
	var T := FeedbackCodec.Type
	var kinds := [FeedbackAnnouncer.announcement_of({type = T.HIT, flags = FeedbackCodec.FLAG_HEAD}).kind,
		FeedbackAnnouncer.announcement_of({type = T.HIT, flags = FeedbackCodec.FLAG_DOUBLE_HIT}).kind,
		FeedbackAnnouncer.announcement_of({type = T.HIT, flags = FeedbackCodec.FLAG_DOUBLE_HEADSHOT}).kind,
		FeedbackAnnouncer.announcement_of({type = T.KILL, flags = 0}).kind,
		FeedbackAnnouncer.announcement_of({type = T.RING_OUT, flags = FeedbackCodec.FLAG_DOUBLE_KILL}).kind,
		FeedbackAnnouncer.announcement_of({type = T.REMOVAL, count = 1}).kind]
	check(kinds == [&"head", &"hit", &"head", &"kill", &"ring_out", &"removal"] and kinds.all(func(k: StringName) -> bool: return HitFeedbackView.KINDS.has(k))
		and HitFeedbackView.KINDS.has(&"aura"), "arcade feedback: every announcement has a kind with a style (%s)" % str(kinds))
	var theme := ThemeDB.get_project_theme()
	var styles_ok := true
	var colours := {}
	for k: StringName in HitFeedbackView.KINDS:
		var variation: StringName = HitFeedbackView.KINDS[k][0]
		styles_ok = styles_ok and theme.get_type_variation_base(variation) == &"Label" and theme.has_color("font_color", variation)
		colours[theme.get_color("font_color", variation)] = true
	var hits := [UIPalette.HIT_BODY, UIPalette.HIT_HEAD, UIPalette.HIT_KILL, UIPalette.HIT_RING_OUT, UIPalette.HIT_REMOVAL]
	var distinct := {}
	for c: Color in hits:
		distinct[c] = true
	check(styles_ok and colours.size() == HitFeedbackView.KINDS.size() and distinct.size() == hits.size()
		and theme.get_type_variation_base(&"PointsLabel") == &"Label" and theme.get_type_variation_base(&"HudBarAura") == &"ProgressBar",
		"arcade feedback: a distinct announcement colour per kind, distinct hit colours, points and streak styles")
	var meter := ChainMeter.new()
	add_child(meter)
	meter.set_chain(2, 5, 0, 3)
	var wide := meter.custom_minimum_size.x
	meter.set_chain(3, 5, 1, 3)
	var popped := meter.popping()
	meter.set_chain(9, 5, 7, 3)
	check(meter.hits() == 5 and meter.heads() == 3 and popped and wide > 5 * ChainMeter.CELL.x + 3 * ChainMeter.DIAMOND,
		"arcade feedback: the chain meter clamps, sizes for both chains and pops a new cell")
	meter.queue_free()
	var b := Balance.active()
	var saved_units: Dictionary = Auras.units.duplicate()
	Auras.units["ua"] = b.aura_thresholds[2] + 1
	var mid := HudStatus.streak_view("ua")
	Auras.units["ua"] = b.aura_thresholds[b.aura_thresholds.size() - 1] + 10
	var top := HudStatus.streak_view("ua")
	Auras.units.erase("ua")
	var none := HudStatus.streak_view("ua")
	Auras.units = saved_units
	var span := float(b.aura_thresholds[3] - b.aura_thresholds[2])
	check(mid.tier == 2 and mid.next == b.aura_thresholds[3] and is_equal_approx(mid.fraction, 1.0 / span)
		and HudStatus.streak_text(mid) == "%d/%d TO %s" % [b.aura_thresholds[2] + 1, b.aura_thresholds[3], b.aura_tier_name(3).to_upper()]
		and top.next == -1 and top.fraction == 1.0 and HudStatus.streak_text(top).ends_with("TOP TIER")
		and none.tier == 0 and none.fraction == 0.0 and none.name == b.aura_tier_name(0).to_upper(),
		"arcade feedback: streak view at a middle tier, the top tier and none (%s, %s)" % [HudStatus.streak_text(mid), HudStatus.streak_text(top)])
	# The view: a burst at 20/s, kinds on the banner, the punch, the chain, points.
	var saved_roster := Session.roster.duplicate(true)
	Session.roster["ub"] = {user_id = "ub", name = "Bob", order = 1}
	var holder := Control.new()
	holder.size = Vector2(1152, 648)
	add_child(holder)
	var view := HitFeedbackView.new()
	holder.add_child(view)
	await get_tree().process_frame
	var F := CombatFeedback
	F.feedback.emit({type = T.KILL, flags = FeedbackCodec.FLAG_DOUBLE_KILL, other = "ub", count = 0, hits = 0, heads = 0, points = 20, event = 0})
	view._process(0.0)
	var kill_style := view._title.theme_type_variation == &"AnnounceKill" and view._stripe.color == UIPalette.HIT_KILL and view._banner.visible
	var punched := view._banner.scale.x > 1.2
	await get_tree().create_timer(HitFeedbackView.PUNCH_SEC + 0.1).timeout
	var settled := is_equal_approx(view._banner.scale.x, 1.0)
	view.announcer.reset()
	var banners := 0
	MatchPhases.machine.phase = PhaseMachine.Phase.COMBAT
	for i in 20:
		F.feedback.emit({type = T.HIT, flags = FeedbackCodec.FLAG_HEAD, other = "ub", count = 0, hits = mini(i + 1, 4), heads = mini(i + 1, 2), points = 3, event = 0})
		view._process(0.0)
		banners += 1 if view._banner.visible else 0
	var repeat_text := view._title.text
	var head_style := view._title.theme_type_variation == &"AnnounceHead"
	var chain_ok := view._chain_box.visible and view._meter.hits() == 4 and view._meter.heads() == 2 and view._chain.text.begins_with("Chain 4/")
	var points_ok := view._points.visible and view._points.text == "+60"
	var rects := view.feedback_rects()
	var area := Rect2(holder.global_position, holder.size)
	var apart: bool = not (rects.banner as Rect2).intersects(rects.chain) and area.encloses(rects.banner) and area.encloses(rects.chain)
	MatchPhases.machine.phase = PhaseMachine.Phase.NONE
	check(kill_style and punched and settled and head_style and repeat_text == "HEADSHOT x20" and banners == 20 and chain_ok and points_ok and apart,
		"arcade feedback: kill style and punch (%s, %s, %s); a 20/s headshot burst keeps one line (%s), the chain meter (%s) and one points pop-up (%s); banner and chain apart (%s)"
		% [kill_style, punched, settled, repeat_text, view._chain.text, view._points.text, apart])
	holder.queue_free()
	view.announcer.reset()
	Session.roster = saved_roster
	F._forget()
	F.sent_log.clear()


## PBZ-132 (UI-07, GAME.md 5, ART_DIRECTION.md 10): aura stages and effects. Eight stages, Normal
## empty, each more spectacular than the last (taller or equal flames, more sparks, a larger glow;
## flames from Fantastic!, swirls from Majestic!, rocks from Super Strong Man!, lightning from Super
## Strong Man 3!, halo and rainbow only at Super God Man!); the aura shaders compile; an effect per
## tier builds its stage's parts within the effects budget, casts no shadow and has no collision;
## Low has fewer sparkles and no rocks; lightning builds bolts; a tier increase flares; Normal
## empties it; a remote character gets the effect through set_aura with its own materials untouched,
## the local character none; the first-person sparkles stay inside the edge bands.
func test_aura_effects() -> void:
	var T := BalanceIds.AuraTier
	var stages := AuraLook.STAGES
	var growing := stages.size() == T.size() and stages[0].is_empty()
	var features := true
	for tier in range(1, stages.size()):
		var s: Dictionary = stages[tier]
		if tier >= 2:
			var a: Dictionary = stages[tier - 1]
			growing = growing and float(s.flame) >= float(a.flame) and int(s.sparks) > int(a.sparks) and float(s.glow) > float(a.glow) and float(s.width) >= float(a.width)
		features = (features and (float(s.flame) > 0.0) == (tier >= T.FANTASTIC) and (int(s.swirls) > 0) == (tier >= T.MAJESTIC)
			and (int(s.rocks) > 0) == (tier >= T.SUPER_STRONG_MAN) and (float(s.lightning) > 0.0) == (tier >= T.SUPER_STRONG_MAN_3)
			and bool(s.halo) == (tier == T.SUPER_GOD_MAN) and (float(s.rainbow) > 0.0) == (tier == T.SUPER_GOD_MAN))
	check(growing and features, "auras look: eight stages, each more spectacular than the last, features from their tiers")
	var uniforms := func(path: String) -> Array:
		return (load(path) as Shader).get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u["name"]))
	var flame_u: Array = uniforms.call("res://game/player/aura_flame.gdshader")
	var ring_u: Array = uniforms.call("res://game/player/aura_ring.gdshader")
	var spark_code := (load("res://game/player/aura_spark.gdshader") as Shader).code
	check("color_outer" in flame_u and "rainbow" in flame_u and "mode" in ring_u and "spin" in ring_u and "blend_add" in spark_code,
		"auras look: the flame, ring and sparkle shaders compile (%s; %s)" % [flame_u, ring_u])
	var high: Dictionary = GraphicsSettings.EFFECTS.high
	var low: Dictionary = GraphicsSettings.EFFECTS.low
	var holder := Node3D.new()
	add_child(holder)
	var fx := AuraEffect.new()
	holder.add_child(fx)
	var wrong := PackedStringArray()
	for tier in range(1, stages.size()):
		fx.setup(tier, 1.8, high)
		var s := AuraLook.stage(tier)
		var ok := (fx.ground != null and (fx.flame != null) == (float(s.flame) > 0.0) and fx.swirls.size() == int(s.swirls)
			and fx.sparks != null and fx.sparks.amount == int(s.sparks) and (fx.rocks != null) == (int(s.rocks) > 0)
			and (fx.bolts != null) == (float(s.lightning) > 0.0) and (fx.halo != null) == bool(s.halo))
		for child in fx.get_children():
			ok = ok and child is GeometryInstance3D and (child as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ok = ok and fx.find_children("*", "CollisionObject3D", true, false).is_empty()
		if not ok:
			wrong.append(str(tier))
	fx._build_bolts()
	var bolts_built := fx._bolt_mesh.get_surface_count() == 1
	fx.setup(T.SUPER_GOD_MAN, 1.8, low)
	var low_ok := fx.sparks.amount < int(stages[T.SUPER_GOD_MAN].sparks) and fx.sparks.amount > 0 and fx.rocks == null
	fx.setup(T.UNSTOPPABLE, 1.8, high)
	var lower_burst := fx._burst
	fx.setup(T.SUPER_STRONG_MAN, 1.8, high)
	var higher_burst := fx._burst
	fx.setup(T.NORMAL, 1.8, high)
	await get_tree().process_frame
	check(wrong.is_empty() and bolts_built and low_ok and is_zero_approx(lower_burst) and is_equal_approx(higher_burst, 1.0) and fx.get_child_count() == 0,
		"auras look: every stage's parts with the budget, no shadow or collision (wrong at %s); bolts %s; Low lighter %s; a rise flares (%.2f, %.2f); Normal empty (%d)"
		% [", ".join(wrong), bolts_built, low_ok, lower_burst, higher_burst, fx.get_child_count()])
	holder.queue_free()
	# On characters: remote gets the effect, the local one none; the character's materials are untouched.
	var scene := load("res://game/player/player.tscn") as PackedScene
	var remote := scene.instantiate() as PlayerCharacter
	remote.setup("aura-remote", false)
	add_child(remote)
	var meshes_before := PackedStringArray()
	for mesh: MeshInstance3D in remote.find_children("*", "MeshInstance3D", true, false):
		meshes_before.append("%s %s" % [mesh.name, mesh.material_override])
	remote.set_aura(T.SUPER_STRONG_MAN_3)
	var effect := remote.get_node_or_null("Aura") as AuraEffect
	var meshes_after := PackedStringArray()
	for mesh: MeshInstance3D in remote.find_children("*", "MeshInstance3D", true, false):
		if not effect.is_ancestor_of(mesh):
			meshes_after.append("%s %s" % [mesh.name, mesh.material_override])
	var shown := effect != null and effect.tier == T.SUPER_STRONG_MAN_3 and effect.bolts != null
	remote.set_aura(T.NORMAL)
	await get_tree().process_frame
	var cleared := remote.get_node_or_null("Aura") == null
	var local := scene.instantiate() as PlayerCharacter
	local.setup("aura-local", true, PlayerConfig.load_default())
	local.input.scripted = true
	add_child(local)
	local.set_aura(T.SUPER_GOD_MAN)
	check(shown and meshes_after == meshes_before and cleared
		and local.get_node_or_null("Aura") == null and local.aura_tier == T.SUPER_GOD_MAN,
		"auras look: a remote character shows its aura without recolouring, Normal removes it, the local character has none (%s, %s, %s; %s, %s)"
		% [shown, meshes_after == meshes_before, cleared, local.get_node_or_null("Aura") == null, local.aura_tier])
	remote.queue_free()
	local.queue_free()
	await get_tree().process_frame
	var view := Vector2(1152, 648)
	var band := minf(view.x, view.y) * HitFeedbackView.EDGE_SHARE
	var inside := true
	var points := PackedVector2Array()
	for sec in [0.0, 0.7, 3.3, 11.9]:
		points.append_array(HitFeedbackView.edge_sparkles(view, sec, int(high.screen_sparkles)))
	for p in points:
		inside = inside and (p.x <= band or p.x >= view.x - band) and p.y >= 0.0 and p.y <= view.y
	check(inside and points.size() == 4 * int(high.screen_sparkles) and HitFeedbackView.edge_sparkles(view, 0.0, int(low.screen_sparkles)).is_empty()
		and AuraLook.edge_color(T.SUPER_GOD_MAN, 0.0) != AuraLook.edge_color(T.SUPER_GOD_MAN, 1.0) and AuraLook.edge_color(T.FANTASTIC, 0.0) == stages[T.FANTASTIC].outer,
		"auras look: first-person sparkles stay inside the side bands; Low has none; the edge takes the stage's colour (rainbow cycles)")


## PBZ-133 (UI-06, ART_DIRECTION.md §4-§5): the stickman of the character sheet and the tiered
## marker, hopper, tank and barrel models: procedural meshes face outward (Godot's winding, like
## its own SphereMesh); the cel shader compiles; the mask stays on the head volume, gloves on theirs,
## boots on the ground; team colour on head, torso, gloves, boots and marker of one character only;
## every tier of every part looks different; the held marker follows the right glove and the aim;
## the first-person view model is on its own layer, clear of the crosshair, and the world-view arms
## leave the player's camera; a build change updates the marker.
func test_character_models() -> void:
	var facing := func(mesh: Mesh) -> int:  # triangles facing against their normals (0 = all right)
		var wrong := 0
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				var c := (v[idx[t + 1]] - v[idx[t]]).cross(v[idx[t + 2]] - v[idx[t]])
				if c.length_squared() > 1e-16 and c.dot(n[idx[t]] + n[idx[t + 1]] + n[idx[t + 2]]) >= 0.0:
					wrong += 1
		return wrong
	var shapes: Array[Mesh] = [MeshKit.rounded_box(Vector3(0.1, 0.05, 0.2), 0.3), MeshKit.rounded_box(Vector3(0.05, 0.05, 0.05), 1.0),
		MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.03, 0.0), Vector2(0.03, 0.2), Vector2(0.01, 0.25), Vector2(0.0, 0.25)])),
		MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.02, 0.0), Vector2(0.02, 0.3), Vector2(0.01, 0.3), Vector2(0.01, 0.27), Vector2(0.0, 0.27)]), 12, true),
		MeshKit.shell(0.3, 0.33, -0.2, 0.6, -1.0, 1.0), MeshKit.prism(MeshKit.splat_outline(7, 3), 0.01), MeshKit.prism(MeshKit.bolt_outline(), 0.01)]
	var wrong_faces := 0
	var empty := 0
	for mesh in shapes:
		empty += 1 if mesh.get_surface_count() == 0 else 0
		wrong_faces += facing.call(mesh)
	var box := MeshKit.rounded_box(Vector3(0.1, 0.05, 0.2), 0.3).get_aabb()
	var cached := MeshKit.rounded_box(Vector3(0.1, 0.05, 0.2), 0.3) == shapes[0]
	check(empty == 0 and wrong_faces == 0 and facing.call(SphereMesh.new()) == 0 and cached
		and box.size.is_equal_approx(Vector3(0.2, 0.1, 0.4)) and box.get_center().is_zero_approx(),
		"models: kit meshes face outward like Godot's own (%d wrong, %d empty), sized as asked (%s), cached" % [wrong_faces, empty, box.size])
	var names := (load(CharacterLook.SHADER_PATH) as Shader).get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u["name"]))
	var dark_a := CharacterLook.material("dark")
	var team_a := CharacterLook.team(Color.RED)
	var team_b := CharacterLook.team(Color.RED)
	check("skin_color" in names and "gloss" in names and "emission_strength" in names and dark_a == CharacterLook.material("dark") and team_a != team_b
		and CharacterRig.material_color(team_a) == Color.RED,
		"models: the cel character shader compiles (%s); fixed parts share materials, team materials are per character" % [names])
	# The character.
	_groups_lobby(["host", "p2"])
	Groups.colors["p2"] = 1
	var scene := load("res://game/player/player.tscn") as PackedScene
	var remote := scene.instantiate() as PlayerCharacter
	remote.setup("p2", false)
	add_child(remote)
	var other := scene.instantiate() as PlayerCharacter
	other.setup("p3", false)
	add_child(other)
	await get_tree().process_frame
	var rig := remote.rig as ProceduralHumanoidRig
	var p := rig.proportions
	var r := p.head_radius
	var reach := func(origin: Node3D) -> float:  # farthest vertex of the meshes under `origin` from its origin
		var far := 0.0
		for mesh: MeshInstance3D in origin.find_children("*", "MeshInstance3D", true, false):
			var to_origin := origin.global_transform.affine_inverse() * mesh.global_transform
			for surface in mesh.mesh.get_surface_count():
				for v: Vector3 in mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
					far = maxf(far, (to_origin * v).length())
		return far
	var farthest: float = reach.call(rig._head)
	var mask_parts := rig._head.find_children("*", "MeshInstance3D", true, false).size()
	var glove_far: float = reach.call(rig._limbs["arm_1"][2] as Node3D)
	var sole_low := INF
	var boot := rig._limbs["leg_1"][2] as Node3D
	for mesh: MeshInstance3D in boot.find_children("*", "MeshInstance3D", true, false):
		var aabb := mesh.global_transform * mesh.mesh.get_aabb()
		sole_low = minf(sole_low, aabb.position.y - remote.global_position.y)
	check(mask_parts >= 16 and farthest <= r * 1.075 and glove_far <= p.glove_radius * 1.08 and absf(sole_low) < 0.02,
		"models: masked head of %d parts within %.3f m of its centre (head %.3f), glove within %.3f m (volume %.3f), soles on the ground (%.3f)"
		% [mask_parts, farthest, r, glove_far, p.glove_radius, sole_low])
	var team := CharacterRig.material_color(rig._top)
	var marker := rig._marker
	var team_parts := 0
	for mesh: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		team_parts += 1 if mesh.material_override == rig._top else 0
	var marker_team := marker.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.material_override == rig._top).size()
	check(team == SkinPalette.configured().color_at(1) and rig._top is ShaderMaterial and team_parts >= 10 and marker_team >= 2
		and (other.rig as ProceduralHumanoidRig)._top != rig._top and CharacterRig.material_color((other.rig as ProceduralHumanoidRig)._top) != team,
		"models: the player's colour on head, torso, gloves, boots and marker (%d parts, %d on the marker), not on another character" % [team_parts, marker_team])
	# Every tier of every part looks different.
	var b := Balance.active()
	var tables := MarkerModel.MARKER_TIERS.size() == b.marker_rates.size() and MarkerModel.BARRELS.size() == b.barrel_speeds.size() \
		and MarkerModel.HOPPER_SIZES.size() == b.hopper_capacities.size() and MarkerModel.TANKS.size() == b.gas_capacities.size()
	var holder := Node3D.new()
	add_child(holder)
	var model := MarkerModel.new()
	holder.add_child(model)
	var seen := {}
	var muzzles := PackedFloat32Array()
	var lids := PackedFloat32Array()
	var bottles := PackedFloat32Array()
	var kinds := {}
	for part: String in ["marker", "barrel", "hopper", "gas", "electric", "air"]:
		var count := {marker = MarkerModel.MARKER_TIERS.size(), barrel = MarkerModel.BARRELS.size(), hopper = MarkerModel.HOPPER_SIZES.size(),
			gas = MarkerModel.TANKS.size(), electric = 2, air = 2}[part] as int
		for tier in count:
			var lo := Loadout.new()
			match part:
				"marker": lo.marker_tier = tier
				"barrel": lo.barrel_tier = tier
				"hopper": lo.hopper_tier = tier
				"gas": lo.gas_tier = tier
				"electric": lo.electric_feed = tier == 1
				"air": lo.compressed_air = tier == 1
			model.build(lo, team_a)
			seen[model.signature] = true
			if part == "barrel":
				muzzles.append(model.muzzle().z)
			for child in model.get_children():
				var n := str(child.name)
				if part == "hopper" and n.begins_with("lid"):
					lids.append((child as MeshInstance3D).mesh.get_aabb().size.z)
				if part == "gas" and n.begins_with("bottle"):
					bottles.append((child as MeshInstance3D).mesh.get_aabb().size.y)
				if part in ["electric", "air"]:
					kinds["%s%d:%s" % [part, tier, n.get_slice("_", 0)]] = true
	var longer := func(values: PackedFloat32Array, sign_: float) -> bool:
		for i in range(1, values.size()):
			if (values[i] - values[i - 1]) * sign_ <= 0.0:
				return false
		return values.size() > 1
	var distinct := 7 + 5 + 3 + 3 + 2 + 2 - 5  # the starting set recurs once per part after the first
	check(tables and seen.size() == distinct and longer.call(muzzles, -1.0) and longer.call(lids, 1.0) and longer.call(bottles, 1.0)
		and kinds.has("electric1:motor") and kinds.has("electric1:bolt") and not kinds.has("electric0:motor")
		and kinds.has("air1:gauge") and kinds.has("air1:bottle") and not kinds.has("air0:gauge") and model.find_children("*", "CollisionObject3D", true, false).is_empty(),
		"models: every marker, barrel, hopper and tank tier looks different (%d of %d), barrels longer %s, hoppers and tanks larger %s %s, electric feed and compressed air recognizable"
		% [seen.size(), distinct, muzzles, lids, bottles])
	holder.queue_free()
	# Held in the world view: the grip in the right glove, the barrel ahead along the aim.
	remote.pitch = 0.0
	await get_tree().process_frame
	rig.update_pose(0.0)
	var glove_r := (rig._limbs["arm_1"][2] as Node3D).position
	var muzzle_level: Vector3 = rig.to_local(rig.muzzle_position())
	var grip_ok := marker.position.is_equal_approx(glove_r + ProceduralHumanoidRig.MARKER_OFFSET)
	rig.look_pitch = 0.8
	rig.update_pose(0.0)
	var muzzle_up: Vector3 = rig.to_local(rig.muzzle_position())
	rig.look_pitch = 0.0
	rig.update_pose(0.0)
	check(grip_ok and muzzle_level.z < -0.6 and absf(muzzle_level.y - p.shoulder_height) < 0.2 and muzzle_up.y > muzzle_level.y + 0.3,
		"models: the world-view marker sits in the right glove (%s), its muzzle ahead at shoulder height (%s) and raised with the aim (%s)" % [grip_ok, muzzle_level, muzzle_up])
	# First person: the view model in front of the camera, clear of the crosshair; world arms hidden.
	var biggest := Loadout.new()  # the largest hopper and the longest barrel, still clear of the crosshair
	biggest.marker_tier = 6
	biggest.barrel_tier = 4
	biggest.hopper_tier = 2
	biggest.electric_feed = true
	biggest.gas_tier = 2
	biggest.compressed_air = true
	rig.set_equipment(biggest)
	rig.view_transform = rig.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.7, -0.12))
	rig.set_view_mode(true)
	rig.update_pose(0.0)
	var gear := rig.get_node_or_null("ViewModel") as Node3D
	var nearest := 180.0
	var nearest_part := ""
	var within := 0
	var layered := gear != null
	if gear != null:
		var to_view := rig.view_transform.affine_inverse()
		for mesh: MeshInstance3D in gear.find_children("*", "MeshInstance3D", true, false):
			layered = layered and mesh.layers == PlayerCamera.VIEW_MODEL_LAYER and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for i in 8:
				var at := to_view * (mesh.global_transform * mesh.mesh.get_aabb().get_endpoint(i))
				if at.z < -0.05:
					if rad_to_deg(Vector3.FORWARD.angle_to(at)) < nearest:
						nearest = rad_to_deg(Vector3.FORWARD.angle_to(at))
						nearest_part = str(mesh.name)
					within += 1 if rad_to_deg(Vector3.FORWARD.angle_to(at)) < 40.0 else 0
	var arms_hidden := rig._arm_meshes.size() >= 10 and rig._arm_meshes.all(func(m: GeometryInstance3D) -> bool: return m.layers == PlayerCamera.SELF_LAYER) \
		and rig._marker.get_children().all(func(m: Node) -> bool: return (m as GeometryInstance3D).layers == PlayerCamera.SELF_LAYER)
	var fp_muzzle: Vector3 = rig.view_transform.affine_inverse() * rig.muzzle_position()
	check(layered and arms_hidden and nearest >= 10.0 and within > 0 and fp_muzzle.z < -0.6 and fp_muzzle.x > 0.0 and fp_muzzle.y < 0.0
		and (PlayerCamera.VIEW_MODEL_LAYER & (PlayerCamera.SELF_LAYER | PortalViews.LIVE_LAYER | TerrainBuilder.RENDER_LAYER | Door.PANEL_RENDER_LAYER)) == 0,
		"models: the first-person view model on its own layer without shadow, %.1f° from the crosshair at the nearest (%s), the muzzle lower right ahead (%s); world arms and marker leave the player's camera"
		% [nearest, nearest_part, fp_muzzle])
	rig.set_view_mode(false)
	var restored := rig.get_node_or_null("ViewModel") == null or rig.get_node("ViewModel").is_queued_for_deletion()
	restored = restored and rig._arm_meshes.all(func(m: GeometryInstance3D) -> bool: return m.layers == 1)
	# A build change updates the held marker.
	var lo := Loadout.new()
	lo.marker_tier = 3
	lo.barrel_tier = 4
	lo.electric_feed = true
	lo.compressed_air = true
	Builds.levels["p2"] = lo.to_levels()
	Builds.changed.emit("p2")
	var updated: bool = int(marker.parts.marker) == 3 and int(marker.parts.barrel) == 4 and bool(marker.parts.electric) and bool(marker.parts.air)
	Builds.levels.erase("p2")
	Builds.changed.emit("p2")
	check(restored and updated and int(marker.parts.marker) == 0, "models: leaving first person restores the arms; a build change rebuilds the held marker (%s)" % [updated])
	remote.queue_free()
	other.queue_free()
	await get_tree().process_frame
	Session._reset_session()
	Groups._reset()


## PBZ-134 (UI-06, UI-08): animations of the world and first-person views and the movement effects.
func test_movement_animations() -> void:
	_groups_lobby(["host", "p2"])
	Groups.colors["p2"] = 1
	var scene := load("res://game/player/player.tscn") as PackedScene
	var remote := scene.instantiate() as PlayerCharacter
	remote.setup("p2", false)
	add_child(remote)
	await get_tree().process_frame
	var rig := remote.rig as ProceduralHumanoidRig
	rig.breathing_rate = 0.0  # poses compared over time: no breathing between them
	var still := func() -> void:  # standing still on the ground, looking level
		rig.velocity_local = Vector3.ZERO
		rig.gait = PlayerCharacter.Gait.IDLE
		rig.grounded = true
		rig.crouch_amount = 0.0
		rig.sliding = false
		rig.lowered = false
		rig.look_pitch = 0.0
		for i in 40:
			rig.update_pose(0.05)
	still.call()
	# Firing: the marker kicks back toward the body and returns.
	var rest: Vector3 = rig.to_local(rig.muzzle_position())
	rig.play_action(&"fire")
	rig.update_pose(0.02)
	var kicked: Vector3 = rig.to_local(rig.muzzle_position())
	for i in 10:
		rig.update_pose(0.03)
	var back: Vector3 = rig.to_local(rig.muzzle_position())
	check(kicked.z > rest.z + 0.015 and kicked.z < rest.z + 0.06 and back.distance_to(rest) < 0.002,
		"animation: a shot kicks the held marker back %.3f m and it returns (%.4f m off)" % [kicked.z - rest.z, back.distance_to(rest)])
	# Dodging to the right: the body leans into it (bounded) and the legs trail.
	var head_rest := rig._head.global_position
	var foot_rest := (rig._limbs["leg_1"][2] as Node3D).position
	rig.velocity_local = Vector3(9.0, 0.0, 0.0)
	rig.gait = PlayerCharacter.Gait.WALK
	rig.play_action(&"dodge")
	rig.update_pose(0.08)
	var lean := rig._spine.rotation.z
	var head_shift := Vector2(rig._head.global_position.x - head_rest.x, rig._head.global_position.z - head_rest.z).length()
	var trailing := (rig._limbs["leg_1"][2] as Node3D).position.x < foot_rest.x + 0.05
	check(lean < -0.08 and lean >= -ProceduralHumanoidRig.DODGE_LEAN - 0.001 and head_shift < 0.15 and trailing,
		"animation: a dodge to the right leans into it (%.2f rad, head %.2f m off its volume) with trailing legs (%s)" % [lean, head_shift, trailing])
	still.call()
	# Sliding: lower, leaning back, the right leg reaching ahead and the left folded under.
	rig.crouch_amount = 1.0
	rig.velocity_local = Vector3(0.0, 0.0, -7.0)
	rig.gait = PlayerCharacter.Gait.CROUCH
	for i in 10:
		rig.update_pose(0.05)
	var crouch_lean := rig._spine.rotation.x
	rig.sliding = true
	for i in 10:
		rig.update_pose(0.05)
	var ahead := (rig._limbs["leg_1"][2] as Node3D).position.z
	var under := (rig._limbs["leg_-1"][2] as Node3D).position.z
	check(rig._spine.rotation.x > crouch_lean + 0.2 and ahead < under - 0.4,
		"animation: a slide leans back (%.2f → %.2f rad), the right foot %.2f m ahead of the left" % [crouch_lean, rig._spine.rotation.x, under - ahead])
	still.call()
	# Jumping: the knees tuck in the air.
	rig.grounded = false
	for i in 10:
		rig.update_pose(0.05)
	var air_foot := (rig._limbs["leg_1"][2] as Node3D).position.y
	rig.play_action(&"jump")
	rig.update_pose(0.1)
	var tucked := (rig._limbs["leg_1"][2] as Node3D).position.y
	check(tucked > air_foot + 0.08, "animation: a jump tucks the knees (%.2f m higher)" % (tucked - air_foot))
	# A hit from the front: the body is pushed back; airborne afterwards the arms flail.
	still.call()
	rig.play_action(&"hit", rig.to_global(Vector3(0.0, 1.0, -2.0)))
	rig.update_pose(0.06)
	var pushed := rig._spine.rotation.x > 0.05 and rig._hit_dir.z > 0.9
	rig.grounded = false
	for i in 6:
		rig.update_pose(0.05)
	var hand_a := (rig._limbs["arm_-1"][2] as Node3D).position
	rig.update_pose(0.05)
	var flailing := rig._flail_blend > 0.9 and (rig._limbs["arm_-1"][2] as Node3D).position.distance_to(hand_a) > 0.01
	for i in 30:
		rig.update_pose(0.05)
	check(pushed and flailing and rig._flail_blend < 0.01,
		"animation: a hit from the front pushes the body back (%s), the arms flail in the knocked flight (%s) and stop after it" % [pushed, flailing])
	still.call()
	# New equipment: the marker is shown off; an unchanged build plays nothing.
	rig.set_equipment(rig._equipment)
	var replayed := rig._equip_t < 1.0
	var better := Loadout.new()
	better.marker_tier = 3
	better.barrel_tier = 2
	rig.set_equipment(better)
	rig.update_pose(0.5)
	var shown := rig._marker.basis.get_euler().y > 0.3
	check(not replayed and shown, "animation: new equipment is shown off (marker turned %.2f rad); an unchanged build plays nothing" % rig._marker.basis.get_euler().y)
	still.call()
	# First person: the view model kicks toward the camera, lowers while respawning and rises at the
	# new life; the aim (view transform) never moves.
	rig.view_transform = rig.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.7, -0.12))
	rig.set_view_mode(true)
	still.call()
	var gear := rig.get_node("ViewModel") as Node3D
	var to_view := rig.view_transform.affine_inverse()
	var fp_rest := (to_view * gear.global_transform).origin
	var aim_before := rig.view_transform
	rig.play_action(&"fire")
	rig.update_pose(0.02)
	var fp_kick := (to_view * gear.global_transform).origin
	rig.lowered = true
	for i in 20:
		rig.update_pose(0.05)
	var fp_low := (to_view * gear.global_transform).origin
	rig.lowered = false
	rig.play_action(&"raise")
	rig.update_pose(0.02)
	var fp_rising := (to_view * gear.global_transform).origin
	for i in 20:
		rig.update_pose(0.05)
	var fp_up := (to_view * gear.global_transform).origin
	check(fp_kick.z > fp_rest.z + 0.01 and fp_kick.z < fp_rest.z + 0.05 and fp_low.y < fp_rest.y - 0.35 and fp_rising.y < fp_rest.y - 0.3
		and fp_up.distance_to(fp_rest) < 0.002 and rig.view_transform == aim_before,
		"animation: the view model kicks %.3f m with a shot, is %.2f m lower while respawning and back after the raise (%.4f m off); the aim never moves"
		% [fp_kick.z - fp_rest.z, fp_rest.y - fp_low.y, fp_up.distance_to(fp_rest)])
	rig.set_view_mode(false)
	still.call()
	# Movement effects: dust bursts on jumps and landings, slide dust, streaks in fast flight, the
	# per-peer burst cap.
	var effects := remote.get_node_or_null("MovementEffects") as MovementEffects
	var alive := MovementEffects.alive()
	remote.jumped.emit()
	remote.landed.emit(0.8)
	remote.landed.emit(0.05)  # a soft landing: no dust
	var dust := MovementEffects.alive() - alive
	var world_bursts := remote.get_parent().find_children("Burst_*", "GPUParticles3D", false, false).size()
	remote.sliding = true
	remote.grounded = true
	remote.velocity = Vector3(0.0, 0.0, -8.0)
	effects._process(0.016)
	var slide_on := effects.slide_dust.emitting
	remote.sliding = false
	remote.grounded = false
	remote.velocity = Vector3(16.0, 2.0, 0.0)
	effects._process(0.016)
	var streaking := effects.streaks != null and effects.streaks.emitting and effects.streaks.global_basis.y.dot(Vector3(-1, 0, 0)) > 0.9
	remote.velocity = Vector3.ZERO
	remote.grounded = true
	effects._process(0.016)
	var capped := 0
	for i in MovementEffects.MAX_BURSTS + 10:
		if MovementEffects.burst(remote.get_parent(), Vector3(0, 1, 0), &"dust", Color.WHITE, 1.0) != null:
			capped += 1
	check(effects != null and dust == 2 and world_bursts >= 2 and slide_on and streaking and not effects.streaks.emitting
		and MovementEffects.alive() == MovementEffects.MAX_BURSTS and capped < MovementEffects.MAX_BURSTS + 10,
		"effects: dust at a jump and a hard landing only (%d), slide dust %s, streaks trailing a fast flight %s, bursts capped at %d"
		% [dust, slide_on, streaking, MovementEffects.MAX_BURSTS])
	# Elimination: the paint burst and the popping stickman where the player died (before its
	# teleport), none for the void; the pop shrinks away and frees itself.
	var died_at := Vector3(3.0, 0.0, -4.0)
	remote.global_position = died_at
	remote.reset_net_state(Vector3(-20.0, 0.0, 10.0), 0.0)  # the death's teleport to the spawn
	var place := remote.death_position()
	effects._on_eliminated("p2", "host", &"void", 1)
	var none := remote.get_parent().find_children("EliminationPop", "EliminationPop", false, false).is_empty()
	effects._on_eliminated("p2", "host", &"hits", 2)
	var pops := remote.get_parent().find_children("EliminationPop", "EliminationPop", false, false)
	var pop := pops[0] as EliminationPop if pops.size() == 1 else null
	var start_ok := pop != null and pop.global_position.distance_to(died_at) < 0.01 and pop.rig != null and pop.rig.muzzle_position() != null
	await get_tree().create_timer(EliminationPop.LIFE_SEC * 0.5).timeout
	var rising := pop != null and is_instance_valid(pop) and pop.global_position.y > died_at.y + 0.5 and pop.global_basis.get_scale().x < 1.0
	await get_tree().create_timer(EliminationPop.LIFE_SEC * 0.5 + 0.2).timeout
	var gone := pop == null or not is_instance_valid(pop)
	check(place.distance_to(died_at) < 0.01 and none and start_ok and rising and gone,
		"effects: the elimination shows where the player died (%s), not for the void (%s); the stickman with its marker pops up and shrinks (%s) and is gone after %.1f s (%s)"
		% [place, none, rising, EliminationPop.LIFE_SEC, gone])
	# Every peer: shots kick the shooter's marker, hits make the target flinch (Projectiles).
	var saved := WorldSync.players.duplicate()
	WorldSync.players["p2"] = remote
	rig._hit_t = 10.0
	Projectiles._on_shot_result("host", 7, {kind = 1, target = "p2", index = 0, point = remote.global_position + Vector3(0, 1.2, -1)})
	var flinched := rig._hit_t < 0.01
	rig._hit_t = 10.0
	Projectiles._on_shot_result("host", 8, {kind = 0, target = "", index = -1, point = Vector3.ZERO})
	var missed := rig._hit_t > 9.0
	WorldSync.players = saved
	# First-person speed lines: at the edges only, more with the Effects level, none when slow.
	var view := Vector2(1920, 1080)
	var lines := HitFeedbackView.speed_lines(view, 12.34, int(GraphicsSettings.EFFECTS.high.speed_lines), 1.0)
	var clear := true
	for line: Array in lines:
		var p := ((line[0] as Vector2) - view * 0.5) / (view * 0.5)
		clear = clear and p.length() >= HitFeedbackView.SPEED_LINES_CLEAR - 0.001
	check(flinched and missed and lines.size() == int(GraphicsSettings.EFFECTS.high.speed_lines) and clear
		and HitFeedbackView.speed_lines(view, 1.0, 14, 0.0).is_empty()
		and int(GraphicsSettings.EFFECTS.low.speed_lines) < int(GraphicsSettings.EFFECTS.high.speed_lines),
		"effects: a hit makes its target flinch on every peer (%s), a miss none (%s); %d speed lines, all outside the clear ellipse (%s)"
		% [flinched, missed, lines.size(), clear])
	remote.queue_free()
	await get_tree().process_frame
	Session._reset_session()
	Groups._reset()


## PBZ-135 (UI-08, EQ-04): the one-handed pod reload in the world and first-person views.
func test_pod_reload() -> void:
	_groups_lobby(["host", "p2"])
	Groups.colors["p2"] = 1
	var scene := load("res://game/player/player.tscn") as PackedScene
	var remote := scene.instantiate() as PlayerCharacter
	remote.setup("p2", false)
	add_child(remote)
	await get_tree().process_frame
	var rig := remote.rig as ProceduralHumanoidRig
	rig.breathing_rate = 0.0
	var left := rig._limbs["arm_-1"][2] as Node3D
	var right := rig._limbs["arm_1"][2] as Node3D
	var pose := func(progress: float, steps: int = 6) -> void:
		rig.velocity_local = Vector3.ZERO
		rig.gait = PlayerCharacter.Gait.IDLE
		rig.grounded = true
		rig.look_pitch = 0.0
		rig.reload_progress = progress
		for i in steps:
			rig.update_pose(0.05)
	pose.call(-1.0, 30)
	var left_rest := left.position
	var right_rest := right.position
	var pod_hidden := not rig._pod.visible and rig._balls.all(func(b: MeshInstance3D) -> bool: return not b.visible)
	# Grab: the left hand goes down to the pod at the left hip; the pod appears in it.
	pose.call(ProceduralHumanoidRig.RELOAD_GRAB)
	var at_hip := left.position
	var grabbed := at_hip.y < left_rest.y - 0.2 and at_hip.x < -0.1 and rig._pod.visible
	# Pour: the pod tipped over the hopper, paintballs falling from its mouth into it.
	pose.call(0.6)
	var top := rig._marker.transform * rig._marker.hopper_top()
	var mouth := rig._pod.transform * MarkerModel.POD_MOUTH
	var falling := rig._balls.filter(func(b: MeshInstance3D) -> bool: return b.visible)
	var between := falling.all(func(b: MeshInstance3D) -> bool:
		return b.position.y <= mouth.y + 0.001 and b.position.y >= top.y - 0.001)
	var pour_ok := rig._pod.visible and mouth.y > top.y and mouth.y - top.y < 0.12 and Vector2(mouth.x - top.x, mouth.z - top.z).length() < 0.06 \
		and falling.size() == ProceduralHumanoidRig.POD_BALLS and between
	# One-handed: the right hand keeps the marker where it was; firing still kicks it.
	var right_kept := right.position.distance_to(right_rest) < 0.01
	var muzzle_before: Vector3 = rig.to_local(rig.muzzle_position())
	rig.play_action(&"fire")
	rig.update_pose(0.02)
	var kicked := (rig.to_local(rig.muzzle_position()) as Vector3).z > muzzle_before.z + 0.015 and rig._pod.visible
	# The end: the pod put away, the left hand back on the fore grip.
	pose.call(0.97)
	var stowed := not rig._pod.visible
	pose.call(-1.0, 10)
	var back := left.position.distance_to(left_rest) < 0.01 and not rig._pod.visible
	check(pod_hidden and grabbed and pour_ok and right_kept and kicked and stowed and back,
		"reload: pod hidden at rest (%s), the left hand at the left hip with the pod (%s), the pod tipped %.2f m over the hopper with %d paintballs falling into it (%s), the right hand keeps the marker (%s) and its shots still kick it (%s), the pod put away (%s) and the hand back on the grip (%s)"
		% [pod_hidden, grabbed, mouth.y - top.y, falling.size(), pour_ok, right_kept, kicked, stowed, back])
	# First person: the raised pod and hand cover part of the view next to the crosshair, never the
	# crosshair itself; at rest the view model stays clear as before.
	rig.view_transform = rig.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.7, -0.12))
	rig.set_view_mode(true)
	var nearest := func() -> Dictionary:  # nearest angle to the crosshair (deg) of the marker, the pod and the hands
		var to_view := rig.view_transform.affine_inverse()
		var best := {marker = 180.0, pod = 180.0, hands = 180.0}
		for mesh: MeshInstance3D in rig.get_node("ViewModel").find_children("*", "MeshInstance3D", true, false):
			if not mesh.is_visible_in_tree():
				continue
			var group := "marker" if rig._fp_marker.is_ancestor_of(mesh) else ("pod" if rig._fp_pod.is_ancestor_of(mesh) else "hands")
			for i in 8:
				var at := to_view * (mesh.global_transform * mesh.mesh.get_aabb().get_endpoint(i))
				if at.z < -0.05:
					best[group] = minf(float(best[group]), rad_to_deg(Vector3.FORWARD.angle_to(at)))
		return best
	pose.call(-1.0, 30)
	var rest_view: Dictionary = nearest.call()
	pose.call(0.6)
	var pour_view: Dictionary = nearest.call()
	var fp_pod_shown := rig._fp_pod != null and rig._fp_pod.visible and rig._fp_balls.all(func(b: MeshInstance3D) -> bool: return b.visible)
	pose.call(-1.0, 30)
	var after_view: Dictionary = nearest.call()
	var rest_min := minf(float(rest_view.marker), float(rest_view.hands))
	var pour_min := minf(minf(float(pour_view.marker), float(pour_view.pod)), float(pour_view.hands))
	check(rest_min >= 10.0 and float(pour_view.marker) >= 8.0 and float(pour_view.pod) < 8.0 and pour_min >= 3.0 and fp_pod_shown
		and absf(minf(float(after_view.marker), float(after_view.hands)) - rest_min) < 0.5,
		"reload: in first person the pod comes within %.1f° of the crosshair while pouring (hand %.1f°, marker kept %.1f° away), never onto it; %.1f° at rest before, %s after"
		% [float(pour_view.pod), float(pour_view.hands), float(pour_view.marker), rest_min, str(after_view)])
	rig.set_view_mode(false)
	# Progress: the owner's from its predicted ammunition, others' from the replicated action and the
	# build's reload duration, stopped by a death; the action survives the state codec.
	var saved_ammo := Markers.local_ammo
	var ammo := MarkerAmmo.full(remote.loadout)
	ammo.paint = 0
	var total := Markers.reload_msec(remote.loadout)
	ammo.start_reload(roundi(Session.host_msec()) - roundi(total * 0.5), total)
	Markers.local_ammo = ammo
	remote.is_local = true
	var own := remote.reload_progress()
	Markers.local_ammo = null
	var own_none := remote.reload_progress()
	remote.is_local = false
	Markers.local_ammo = saved_ammo
	remote._reload_since = Time.get_ticks_msec() - roundi(remote.loadout.reload_seconds() * 250.0)
	remote._reload_len = remote.loadout.reload_seconds()
	var other := remote.reload_progress()
	remote.end_reload_view()
	var ended := remote.reload_progress()
	var coded := PlayerStateCodec.decode(PlayerStateCodec.encode({order = 1, seq = 1, tp = 0, t = 1, pos = Vector3.ZERO, vel = Vector3.ZERO,
		yaw = 0.0, pitch = 0.0, flags = 0, jump = 0, dodge = 0, land = 0, land_strength = 0.0, action_seq = 3, action = &"reload", impulse = 0}))
	check(absf(own - 0.5) < 0.05 and own_none == -1.0 and absf(other - 0.25) < 0.05 and ended == -1.0 and coded.action == &"reload" and coded.action_seq == 3,
		"reload: progress %.2f from the owner's ammunition (none without: %s), %.2f for another player from the action, -1 after its death (%s); the action crosses the codec"
		% [own, own_none, other, ended])
	remote.queue_free()
	await get_tree().process_frame
	Session._reset_session()
	Groups._reset()


## PBZ-136 (UI-08, EQ-08; presentation.md "Propellant and refill presentation"): another player's CO2
## shots roll vapour out of its drawn barrel and compressed-air shots pop a faint ring instead; the
## local player's own first-person vapour is a cel cloud on the marker's side, larger and more opaque
## with the pooled intensity, never reaching the crosshair; the spawn pad glows while its player stands
## in the gas refill zone (with a frost puff for another player entering it, once) and returns to its
## resting look after; the HUD flashes the gas row at a refill.
func test_vapor_and_refill() -> void:
	_groups_lobby(["host", "p2"])
	Groups.colors["p2"] = 1
	var scene := load("res://game/player/player.tscn") as PackedScene
	var remote := scene.instantiate() as PlayerCharacter
	remote.setup("p2", false)
	add_child(remote)
	await get_tree().process_frame
	var effects := remote.get_node_or_null("MovementEffects") as MovementEffects
	var co2 := Loadout.from_levels({})
	var air := Loadout.from_levels({BalanceIds.Upgrade.COMPRESSED_AIR: 1})
	# CO2: the vapour rolls out of the drawn muzzle along the aim.
	remote.loadout = co2
	remote.vapor.clear()
	remote.draw_shot()
	effects._process(0.016)
	var muzzle: Variant = remote.rig.muzzle_position()
	var co2_cloud := effects.vapor_cloud.emitting and not effects.air_rings.emitting and muzzle is Vector3 \
		and effects.vapor_cloud.global_position.distance_to(muzzle) < 0.001 \
		and (-effects.vapor_cloud.global_basis.z).dot(remote.aim_forward()) > 0.99
	var puffed := remote.vapor_intensity()
	# Compressed air: no vapour, a short ring.
	remote.loadout = air
	remote.vapor.clear()
	remote.draw_shot()
	effects._process(0.016)
	var air_ring := effects.air_rings.emitting and not effects.vapor_cloud.emitting and remote.vapor_intensity() == 0.0
	effects._process(0.1)
	var ring_ends := not effects.air_rings.emitting
	check(effects != null and co2_cloud and puffed > 0.2 and air_ring and ring_ends,
		"propellant: another player's CO2 shot rolls vapour out of its drawn barrel (%s, intensity %.2f); compressed air pops a short ring (%s, ended %s) and no vapour"
		% [co2_cloud, puffed, air_ring, ring_ends])
	# First-person vapour: grows with the intensity and keeps the crosshair clear.
	var view := Vector2(1920, 1080)
	var cover := func(amount: float) -> float:
		var sum := 0.0
		for lobe: Array in VaporOverlay.cloud_lobes(view, amount, 0.7):
			sum += pow(float(lobe[1]), 2.0) * float(lobe[2])
		return sum
	var nearest := INF
	var lower_right := true
	for amount: float in [0.1, 0.3, 0.6, 1.0]:
		for step in 40:
			for lobe: Array in VaporOverlay.cloud_lobes(view, amount, step * 0.1):
				nearest = minf(nearest, (lobe[0] as Vector2).distance_to(view * 0.5) - float(lobe[1]))
				lower_right = lower_right and (lobe[0] as Vector2).x > view.x * 0.5 and (lobe[0] as Vector2).y > view.y * 0.4
	check(VaporOverlay.cloud_lobes(view, 0.0, 0.0).is_empty() and cover.call(1.0) > cover.call(0.3) * 1.8 and cover.call(0.3) > 0.0
		and nearest >= view.y * VaporOverlay.CLEAR_SHARE - 0.5 and lower_right,
		"propellant: the first-person cloud is empty without vapour, covers %.1fx more at the bound than one puff, stays on the marker's side (%s) and %.0f px clear of the crosshair"
		% [cover.call(1.0) / maxf(1.0, cover.call(0.3)), lower_right, nearest])
	# Refill: the spawn pad glows while the player stands in its zone.
	var result := ArenaGenerator.standard().generate(GenDescriptor.create(5200, 2))
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := "generation: %s" % result.error if not result.ok() else arena.setup(result.descriptor, result.definition, result.summary())
	if why != "":
		check(false, "refill: arena %s" % why)
		arena.free()
		remote.queue_free()
		return
	add_child(arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var index := arena.assigned_spawn("p2")
	var pad := arena.get_node("SpawnPads/Pad%d" % (posmod(index, arena.spawn_points.size()) + 1)) as Decal
	# The arena's own characters for the roster: driven by hand below (the world's "p2" as the subject).
	for character: PlayerCharacter in WorldSync.players.values():
		(character.get_node("MovementEffects") as MovementEffects).set_process(false)
	for k in arena.spawn_points.size():
		arena.set_refill_glow(k, 0.0)
	var subject := WorldSync.players["p2"] as PlayerCharacter
	var fx := subject.get_node("MovementEffects") as MovementEffects
	subject.global_position = arena.spawn_transform(index).origin + Vector3(12.0, 0.0, 0.0)
	fx._process(0.016)
	var resting := pad.modulate
	subject.global_position = arena.spawn_transform(index).origin
	var bursts := MovementEffects.alive()
	fx._process(0.016)
	var entered := fx.in_refill and pad.modulate.g > resting.g + 0.3 and MovementEffects.alive() == bursts + 1
	fx._process(0.016)
	var once := MovementEffects.alive() == bursts + 1
	subject.global_position = arena.spawn_transform(index).origin + Vector3(12.0, 0.0, 0.0)
	fx._process(0.016)
	var left := not fx.in_refill and pad.modulate == resting and resting == GeneratedArena.PAD_COLOUR
	check(entered and once and left,
		"refill: the spawn pad glows while its player stands in the zone (%s, a frost puff once: %s) and returns to its resting look after (%s)"
		% [entered, once, left])
	# HUD: a refill flashes the gas row.
	var status := HudStatus.new()
	add_child(status)
	await get_tree().process_frame
	Markers.local_gas_refill.emit(1)
	var flashed := status.refill_flash
	status._process(HudStatus.REFILL_FLASH_SEC + 0.1)
	check(is_equal_approx(flashed, HudStatus.REFILL_FLASH_SEC) and status.refill_flash == 0.0
		and HudStatus.gas_caption("CO2", true) == "GAS · CO2 · REFILLED" and HudStatus.gas_caption("Compressed air", false) == "GAS · COMPRESSED AIR",
		"refill: the HUD's gas row flashes \"REFILLED\" for %.1f s after a refill" % HudStatus.REFILL_FLASH_SEC)
	status.queue_free()
	remote.queue_free()
	arena.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	Session._reset_session()
	Groups._reset()


## PBZ-137 (GEN-16, PERF-03; presentation.md "Paint trails and splats"): each drawn ball has a streak
## from where it was 40 ms earlier on its leg (capped, never behind the muzzle); a ball ending on the
## scenery leaves a splat on the surface through Projectiles (static bodies only); the splat pool is
## bounded by the effects level's decal budget, replaces the oldest when full, holds, fades and empties
## on the configured times, is the same on every peer for the same shot and is cleared with a new
## arena; hits leave a few splats on the character's body parts that go at its elimination.
func test_paint_trails_and_splats() -> void:
	var cfg := Balance.active()
	# Trails.
	var view := PaintballView.new()
	view.add_ball(1000.0, Vector3.ZERO, Vector3(30, 0, 0), Vector3.ZERO, Vector3.ZERO, Color.RED, "a/1")
	view.add_ball(1000.0, Vector3(0, 0, 5), Vector3(60, 0, 0), Vector3.ZERO, Vector3.ZERO, Color.BLUE, "a/2")
	var young := view.trail_transform(0, 1010.0)
	var slow := view.trail_transform(0, 1200.0)
	var fast := view.trail_transform(1, 1200.0)
	view.update_instances(1200.0)
	var slow_ok := absf(slow.basis.y.length() - 1.2) < 0.01 and slow.basis.y.normalized().dot(Vector3.RIGHT) > 0.999 \
		and slow.origin.distance_to(Vector3(6.0 - 0.6, 0, 0)) < 0.01
	check(absf(young.basis.y.length() - 0.3) < 0.01 and slow_ok and absf(fast.basis.y.length() - PaintballView.MAX_TRAIL_M) < 0.01
		and view.trails.multimesh.visible_instance_count == 2,
		"paint: each ball streaks behind it: 1.2 m at 30 m/s, %.2f m 10 ms after the muzzle, capped at %.1f m at 60 m/s, in its colour"
		% [young.basis.y.length(), PaintballView.MAX_TRAIL_M])
	view.free()
	# The pool: budgets per effects level, the oldest replaced, hold and fade, the same splat for a shot.
	var budgets := []
	for level: String in ["low", "medium", "high"]:
		var probe := PaintMarks.new()
		probe.configure(cfg, level)
		budgets.append(probe.budget)
		probe.free()
	var pool := PaintMarks.new()
	pool.configure(cfg, "low")
	for i in pool.budget + 44:
		pool.add_splat(Vector3(i * 0.01, 0, 0), Vector3.UP, Color.RED, "p1/%d" % i, float(i) * 0.01)
	var replaced := pool.splat(0)
	var lifted: Transform3D = replaced.transform
	var on_surface := lifted.basis.z.is_equal_approx(Vector3.UP) and lifted.origin.y > 0.0 and lifted.origin.y < 0.012 \
		and lifted.basis.x.length() >= PaintMarks.SIZE_MIN - 0.001 and lifted.basis.x.length() <= PaintMarks.SIZE_MAX + 0.001
	var bounded := pool.active() == pool.budget and pool.added == pool.budget + 44 and is_equal_approx(float(replaced.born), float(pool.budget) * 0.01)
	pool.update_fade(cfg.decal_hold_seconds * 0.5)
	var held: bool = pool.splat(100).color.a == 1.0
	pool.update_fade(lerpf(cfg.decal_hold_seconds, cfg.decal_fade_end_seconds, 0.5) + 1.0)
	var half := absf(float(pool.splat(100).color.a) - 0.5) < 0.05
	pool.update_fade(cfg.decal_fade_end_seconds + 4.0)
	var gone := pool.active() == 0 and pool.splat(100).is_empty() and pool.drawn_transform(100).basis.determinant() == 0.0
	var twin := PaintMarks.new()
	twin.configure(cfg, "low")
	var other := PaintMarks.new()
	other.configure(cfg, "low")
	twin.add_splat(Vector3(1, 2, 3), Vector3(0, 0, 1), Color.RED, "p2/7", 0.0)
	other.add_splat(Vector3(1, 2, 3), Vector3(0, 0, 1), Color.RED, "p2/7", 0.0)
	var same: bool = twin.splat(0).transform == other.splat(0).transform
	check(budgets == [cfg.decal_budgets[0], cfg.decal_budgets[1], cfg.decal_budgets[2]] and bounded and on_surface and held and half and gone and same,
		"paint: splat pool %s by effects level; the oldest replaced when full (%s); a splat lies on its surface (%s); full for %.0f s, half faded midway (%s), gone after %.0f s (%s); the same splat for the same shot on every peer (%s)"
		% [str(budgets), bounded, on_surface, cfg.decal_hold_seconds, half, cfg.decal_fade_end_seconds, gone, same])
	pool.free()
	twin.free()
	other.free()
	var wrong := cfg.duplicate() as BalanceConfig
	wrong.decal_budgets = PackedInt32Array([256, 0, 9000])
	check(Array(wrong.validate()).any(func(e: String) -> bool: return e.begins_with("decal_budgets")), "paint: decal budgets out of range are refused")
	# Paintable surfaces.
	var bodies := [StaticBody3D.new(), AnimatableBody3D.new(), StaticBody3D.new(), CharacterBody3D.new()]
	(bodies[2] as Node).set_meta(&"collapse_tile", 0)
	var paintable := bodies.map(func(b: Object) -> bool: return PaintMarks.paintable(b))
	for b: Node in bodies:
		b.free()
	check(paintable == [true, false, false, false], "paint: splats on static scenery only, not moving bodies, collapsing tiles or characters (%s)" % str(paintable))
	# Through Projectiles in a generated arena: a ball fired at the ground leaves one splat on it.
	_groups_lobby(["host", "p2"])
	Groups.colors["p2"] = 1
	var result := ArenaGenerator.standard().generate(GenDescriptor.create(5200, 2))
	var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := "generation: %s" % result.error if not result.ok() else arena.setup(result.descriptor, result.definition, result.summary())
	if why != "":
		check(false, "paint: arena %s" % why)
		arena.free()
		return
	add_child(arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var v := Projectiles.view()
	var marks := Projectiles.marks()
	var spawn := arena.spawn_transform(0).origin
	var space := arena.get_world_3d().direct_space_state
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(spawn + Vector3.UP * 2.0, spawn + Vector3.DOWN * 5.0, PlayerCharacter.WORLD_LAYER))
	var start := Session.host_msec() if is_finite(Session.host_msec()) else 0.0
	v.add_ball(start, spawn + Vector3.UP * 1.5, Vector3(0, -20, 0), Vector3.ZERO, Vector3.ZERO, Color.GREEN, "p2/9")
	v.step(space, start + 500.0)
	var landed: bool = marks != null and marks.active() == 1 and not down.is_empty() and PaintMarks.paintable(down.collider) \
		and marks.splat(0).transform.origin.distance_to(down.position) < 0.05 and marks.splat(0).transform.basis.z.dot(down.normal) > 0.99
	Projectiles._reset()
	check(landed and marks.active() == 0 and v.count() == 0,
		"paint: a ball reaching the ground leaves one splat on it through Projectiles (%s); a reset (new arena) clears the paint" % landed)
	# Characters: splats on the hit body part, bounded, gone at the elimination.
	var remote := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	remote.setup("p2", false)
	add_child(remote)
	await get_tree().process_frame
	var paint := CharacterPaint.of(remote)
	var rig := remote.rig as ProceduralHumanoidRig
	var head := rig._head.global_position
	var first := paint.add_hit(head + Vector3(0, 0, -0.2), Color.RED, "host/1")
	var on_head := first != null and first.get_parent() is MeshInstance3D and (first.get_parent() as Node3D).global_position.distance_to(head) < 0.3 \
		and first.layers == (first.get_parent() as MeshInstance3D).layers and first.global_position.distance_to(head) < 0.4
	for i in 8:
		paint.add_hit(remote.global_position + Vector3(0, 1.0, -0.1), Color.RED, "host/%d" % (i + 2))
	var capped := paint.count() == CharacterPaint.MAX_SPLATS
	paint._on_eliminated("host", "p2", &"hits", 1)
	var kept := paint.count() == CharacterPaint.MAX_SPLATS
	paint._on_eliminated("p2", "host", &"hits", 2)
	check(on_head and capped and kept and paint.count() == 0,
		"paint: a hit leaves a splat on the character's nearest body part (%s), at most %d (%s), all gone at its elimination"
		% [on_head, CharacterPaint.MAX_SPLATS, capped])
	remote.queue_free()
	arena.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	Session._reset_session()
	Groups._reset()


## PBZ-180: the environment art: the biome prop kits, the seeded set dressing of generated arenas
## (deterministic, never where play needs room, bounded by the effects level, the backdrop outside
## the playable bounds, nothing with collision) and the finished feature looks.
func test_arena_dressing() -> void:
	# Kits: every prop builds, scatter props stay low.
	var kit_problems: PackedStringArray = []
	for biome: String in PropKit.KITS:
		for group: String in ["scatter", "backdrop"]:
			for entry: Dictionary in PropKit.kit(biome)[group]:
				var mesh := PropKit.mesh(str(entry["kind"]), biome)
				if mesh == null or mesh.get_surface_count() != 1:
					kit_problems.append("%s/%s: no mesh" % [biome, entry["kind"]])
					continue
				var arrays := mesh.surface_get_arrays(0)
				var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
				if colours.size() != (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
					kit_problems.append("%s/%s: colours" % [biome, entry["kind"]])
				var top := mesh.get_aabb().end.y * float((entry["scale"] as Array)[1])
				if group == "scatter" and top > PropKit.SCATTER_MAX_HEIGHT:
					kit_problems.append("%s/%s: %.2f m tall" % [biome, entry["kind"]])
	check(kit_problems.is_empty() and PropKit.mesh("no such prop", "snow") == null and PropKit.kit("unknown") == PropKit.KITS["grassland"],
		"dressing: every biome kit's props build with vertex colours, scatter props at most %.1f m tall%s" % [PropKit.SCATTER_MAX_HEIGHT,
		"" if kit_problems.is_empty() else ": " + ", ".join(kit_problems)])
	# Generated arenas: deterministic, clear of play, bounded, outside the bounds, no collision.
	var problems: PackedStringArray = []
	var timings: PackedStringArray = []
	var scattered := 0
	for seed_number: int in [7101, 7202, 7303, 7404]:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(seed_number, 4))
		if not result.ok():
			problems.append("%d: %s" % [seed_number, result.error])
			continue
		var def := result.definition
		var request := result.descriptor.request_bytes()
		var started := Time.get_ticks_usec()
		var full := ArenaDressing.build(def, request, 1.0)
		timings.append("%.0f ms" % ((Time.get_ticks_usec() - started) / 1000.0))
		var again := ArenaDressing.build(def, request, 1.0)
		var low := ArenaDressing.build(def, request, 0.35)
		var stats: Dictionary = full.get_meta(&"dressing_stats")
		var low_stats: Dictionary = low.get_meta(&"dressing_stats")
		var same := _dressing_transforms(full) == _dressing_transforms(again)
		var bounded := int(stats.scatter) == int(stats.candidates) and int(stats.scatter) <= ArenaDressing.MAX_SCATTER \
			and int(low_stats.scatter) == roundi(int(stats.candidates) * 0.35) and int(stats.candidates) > 0
		scattered += int(stats.scatter)
		# Clear of spawns, zones, loot, features and lava; low enough.
		var clear := true
		var tall := 0.0
		for node: Node in full.get_node("Scatter").get_children():
			var mmi := node as MultiMeshInstance3D
			var height := mmi.multimesh.mesh.get_aabb().end.y
			for xf: Transform3D in mmi.get_meta(&"transforms"):
				tall = maxf(tall, height * xf.basis.get_scale().y)
				var p := xf.origin
				for s: Dictionary in def["spawns"]:
					clear = clear and not _near(p, s["position"], ArenaDressing.SPAWN_CLEAR - 0.01)
				for zone: Dictionary in (def.get("objectives", ObjectiveKit.none()) as Dictionary)["zones"]:
					clear = clear and not _near(p, zone["center"], float(zone["radius"]))
				for item: Dictionary in (def.get("loot", LootKit.none()) as Dictionary)["items"]:
					clear = clear and not _near(p, item["point"], ArenaDressing.LOOT_CLEAR - 0.01)
				for f: Dictionary in def.get("features", []):
					clear = clear and not _near(p, f["center"], FeatureKit.reach(f))
				for h: Dictionary in def["hazards"]:
					clear = clear and (HazardKit.lethal_at([h], p + Vector3.UP * 0.05) as Dictionary).is_empty()
		# Backdrop outside the bounds' circle.
		var bounds := GenGeometry.bounds_aabb(def["bounds"])
		var half := Vector2(bounds.size.x, bounds.size.z).length() * 0.5
		var outside := full.get_node("Backdrop").get_child_count() > 0
		for node: Node in full.get_node("Backdrop").get_children():
			var mmi := node as MultiMeshInstance3D
			var reach := 0.0
			for v: Vector3 in mmi.multimesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				reach = maxf(reach, Vector2(v.x, v.z).length())
			for xf: Transform3D in mmi.get_meta(&"transforms"):
				var d := Vector2(xf.origin.x - bounds.get_center().x, xf.origin.z - bounds.get_center().z).length()
				outside = outside and d - reach * xf.basis.get_scale().x > half
		var void_node := full.get_node_or_null("Void") as MeshInstance3D
		var void_ok := void_node != null and is_equal_approx(void_node.position.y, bounds.position.y + ArenaDressing.VOID_LIFT)
		var solid := _collision_objects(full) + _collision_objects(low)
		if not (same and bounded and clear and tall <= PropKit.SCATTER_MAX_HEIGHT + 0.001 and outside and void_ok and solid == 0):
			problems.append("%d: same %s bounded %s (%s/%s) clear %s tallest %.2f outside %s void %s solid %d" % [seed_number, same, bounded,
				low_stats.scatter, stats.scatter, clear, tall, outside, void_ok, solid])
		full.free()
		again.free()
		low.free()
	check(problems.is_empty() and scattered > 0,
		"dressing: four arenas dress identically twice, %d scatter props clear of spawns, zones, loot, features and lava, at most %.1f m tall, a 35%% prefix at low effects, the backdrop outside the bounds, the void mist, no collision (build %s)%s" % [
		scattered, PropKit.SCATTER_MAX_HEIGHT, ", ".join(timings), "" if problems.is_empty() else ": " + "; ".join(problems)])
	# The arena nodes (one arena of each family): dressing, stations, no extra collision and no
	# geometry left with the default material (TESTING.md GEN-06).
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var arena_problems: PackedStringArray = []
	for index in GenTopologyStage.FAMILY_IDS.size():
		var weights := PackedFloat64Array()
		weights.resize(GenTopologyStage.FAMILY_IDS.size())
		weights.fill(0.0)
		weights[index] = 1.0
		cfg.topology_weights = weights
		var sample := ArenaGenerator.standard().generate(GenDescriptor.create(7101 + index * 613, 4))
		if not sample.ok():
			arena_problems.append("%s: %s" % [GenTopologyStage.FAMILY_IDS[index], sample.error])
			continue
		var arena := (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
		var why := arena.setup(sample.descriptor, sample.definition, sample.summary())
		var stations := arena.get_node_or_null("Stations")
		var spawns: Array = sample.definition["spawns"]
		var station_ok := stations != null and stations.get_child_count() == spawns.size() and _collision_objects(stations) == 0
		if station_ok:
			for k in spawns.size():
				var at := (stations.get_child(k) as Node3D).position
				station_ok = station_ok and _near(at, spawns[k]["position"], GenSpawnStage.SPAWN_PAD) and not _near(at, spawns[k]["position"], 1.0)
		var dressed := arena.get_node_or_null("Dressing") != null and _collision_objects(arena.get_node("Dressing")) == 0
		var bare := _bare_geometry(arena)
		if not (why == "" and station_ok and dressed and bare.is_empty()):
			arena_problems.append("%s: setup '%s' stations %s dressing %s bare %s" % [GenTopologyStage.FAMILY_IDS[index], why, station_ok, dressed, ", ".join(bare)])
		arena.free()
	cfg.topology_weights = saved
	check(arena_problems.is_empty(), "dressing: an arena of every family holds its dressing and one gas rack per spawn within its level pad, none with collision, and no geometry with the default material%s" % [
		"" if arena_problems.is_empty() else ": " + "; ".join(arena_problems)])
	# Feature looks.
	var bridge := CollapseBridge.build(FeatureKit.collapse("b0", "timer", Vector3(0, 2, 0), Vector3(10, 2, 0), 3.0, 0.4, 5, 0.8, 8.0, 0.0, 0.0, "r0"), 0, null)
	bridge.dress()
	var cracked := bridge.tiles.all(func(t: StaticBody3D) -> bool: return t.get_node_or_null("Slab/Cracks") is MeshInstance3D)
	bridge.free()
	var looks := [FeatureLooks.pad_model(Vector3(3, 1, 3)), FeatureLooks.fan_rotor(Vector3(4, 8, 4)), FeatureLooks.platform_trim(Vector3(4, 0.5, 4)),
		FeatureLooks.portal_trim(Vector3(2.2, 3.0, 0.9), Color.MAGENTA), FeatureLooks.refill_station(), FeatureLooks.zone_lamps(5.0, 0.0)]
	for kind: String in ["loose", "chest", "locker", "stash", "treasure"]:
		looks.append(FeatureLooks.loot_model(kind))
	var modelled := looks.all(func(n: Node3D) -> bool: return _collision_objects(n) == 0 and _vertex_count(n) > 0)
	var spinning := looks[1].get_node_or_null("Blades") is Spinner and (looks[6] as Node).get_node_or_null("Coins") is Spinner
	var small := FeatureLooks.airflow_streaks(Vector3(2, 2, 2), Vector3.UP, 1.0)
	var large := FeatureLooks.airflow_streaks(Vector3(30, 30, 30), Vector3.FORWARD, 1.0)
	var streaks_ok := small.amount == FeatureLooks.AIRFLOW_COUNT.x and large.amount == FeatureLooks.AIRFLOW_COUNT.y and small.lifetime > 0.0
	for n: Node in looks + [small, large]:
		n.free()
	check(cracked and modelled and spinning and streaks_ok, "dressing: cracked collapse tiles, pad, fan, platform, portal, station, zone and loot models without collision, turning blades and coins, bounded airflow streaks")


static func _near(p: Vector3, c: Vector3, radius: float) -> bool:
	return absf(p.y - c.y) < ArenaDressing.EXCLUSION_HEIGHT and Vector2(p.x - c.x, p.z - c.z).length() < radius


static func _dressing_transforms(root: Node) -> Array:
	var out := []
	for group: String in ["Scatter", "Backdrop"]:
		for node: Node in root.get_node(group).get_children():
			out.append([str(node.name), node.get_meta(&"transforms")])
	return out


static func _collision_objects(root: Node) -> int:
	var count := 1 if root is CollisionObject3D else 0
	for child in root.get_children():
		count += _collision_objects(child)
	return count


## Paths of geometry under `root` drawn with the default material (no override, no surface or
## draw-pass material).
static func _bare_geometry(root: Node, out: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	var bare := false
	if root is GPUParticles3D:
		var pass_mesh := (root as GPUParticles3D).draw_pass_1
		bare = (root as GPUParticles3D).material_override == null and (pass_mesh == null or pass_mesh.surface_get_material(0) == null)
	elif root is GeometryInstance3D and not root is Label3D:
		var mesh: Mesh = null
		if root is MeshInstance3D:
			mesh = (root as MeshInstance3D).mesh
		elif root is MultiMeshInstance3D and (root as MultiMeshInstance3D).multimesh != null:
			mesh = (root as MultiMeshInstance3D).multimesh.mesh
		if mesh != null and (root as GeometryInstance3D).material_override == null:
			for s in mesh.get_surface_count():
				var own := (root as MeshInstance3D).get_surface_override_material(s) if root is MeshInstance3D else null
				bare = bare or (mesh.surface_get_material(s) == null and own == null)
	if bare and out.size() < 8:
		out.append(str(root.name))
	for child in root.get_children():
		_bare_geometry(child, out)
	return out


static func _vertex_count(root: Node) -> int:
	var count := 0
	if root is MeshInstance3D and (root as MeshInstance3D).mesh != null:
		var mesh := (root as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			count += (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	for child in root.get_children():
		count += _vertex_count(child)
	return count


## PBZ-125: the live main-menu scene (islands bobbing, waterfalls, drifting clouds, stickmen trading
## paint arcs), its viewport, and the animated logo.
func test_menu_scene() -> void:
	var world := MenuWorld.new()
	world.running = false
	add_child(world)
	await get_tree().process_frame
	var built := (world.islands.size() == MenuWorld.ISLANDS.size() and world.waterfalls.size() == 4 and world.clouds.size() == MenuWorld.CLOUD_COUNT
		and world.fighters.size() == MenuWorld.FIGHTERS.size() and _collision_objects(world) == 0)
	var bases: Array[Vector3] = []
	for island in world.islands:
		bases.append(island.position)
	var cloud_x := world.clouds[0].position.x
	var eye := world.camera.global_position
	var lowest := INF
	var highest := -INF
	var most_balls := 0
	for frame in 600:  # 20 s
		world.step(1.0 / 30.0)
		most_balls = maxi(most_balls, world.balls.size())
		var y := world.islands[0].position.y - bases[0].y
		lowest = minf(lowest, y)
		highest = maxf(highest, y)
	var armed := (world.fighters as Array).all(func(f: Dictionary) -> bool: return (f["rig"] as CharacterRig).muzzle_position() is Vector3)
	var playing := world.shots >= 8 and world.hits > 0 and world.splats_made > 0 and world.hops > 0 and most_balls <= MenuWorld.MAX_BALLS \
		and world.splat_count() > 0 and world.splat_count() <= MenuWorld.MAX_SPLATS
	var moving := highest - lowest > float(MenuWorld.ISLANDS[0]["bob"]) and not is_equal_approx(world.clouds[0].position.x, cloud_x) \
		and world.camera.global_position.distance_to(eye) > 0.1
	var bare := _bare_geometry(world)
	var counts := [world.waterfalls.size(), world.clouds.size(), world.shots, world.hits, world.splats_made, world.hops]
	# The arcs land where they were aimed.
	var ball := {"from": Vector3(1, 2, 3), "velocity": (Vector3(9, -1, -12) - Vector3(1, 2, 3)) / 1.2 + Vector3.UP * 0.5 * MenuWorld.GRAVITY * 1.2, "t": 1.2}
	var aimed := MenuWorld.ball_position(ball).distance_to(Vector3(9, -1, -12)) < 0.001
	# Long play stays bounded: ball nodes and splats reused.
	for frame in 3600:  # two more minutes
		world.step(1.0 / 30.0)
	var balls := world.find_children("Ball*", "MeshInstance3D", true, false).size()
	var splats := world.find_children("Splat*", "MeshInstance3D", true, false).size()
	var bounded := balls <= MenuWorld.MAX_BALLS and splats <= MenuWorld.MAX_SPLATS
	# Fixed seed: the same play every launch.
	var other := MenuWorld.new()
	other.running = false
	add_child(other)
	await get_tree().process_frame
	var twin := MenuWorld.new()
	twin.running = false
	add_child(twin)
	await get_tree().process_frame
	for frame in 300:
		other.step(1.0 / 30.0)
		twin.step(1.0 / 30.0)
	var same := other.shots == twin.shots and other.hits == twin.hits and other.splats_made == twin.splats_made
	world.queue_free()
	other.queue_free()
	twin.queue_free()
	await get_tree().process_frame
	check(built and armed and playing and moving and bare.is_empty() and aimed and bounded and same,
		"menu scene: %d islands, %d waterfalls, %d clouds and 4 armed stickmen without collision or default materials; in 20 s %d shots, %d hits, %d splats, %d hops (%d balls at most); islands bob %.2f m, clouds drift, the camera moves; arcs land on their aim; after 2 more minutes %d ball and %d splat nodes; the same play twice%s" % [
		MenuWorld.ISLANDS.size(), counts[0], counts[1], counts[2], counts[3], counts[4], counts[5], most_balls,
		highest - lowest, balls, splats, "" if bare.is_empty() else " · default material: " + ", ".join(bare)])
	# The viewport: its own transparent world, drawn and played only while visible.
	var holder := Control.new()
	holder.size = Vector2(640, 360)
	add_child(holder)
	var scene := MenuScene.new()
	holder.add_child(scene)
	await get_tree().process_frame
	# Shown: the container keeps the viewport drawing; hidden: it disables it (SubViewportContainer).
	var shown := scene.world.running and scene.viewport.render_target_update_mode != SubViewport.UPDATE_DISABLED
	holder.visible = false
	await get_tree().process_frame
	var hidden_stops := not scene.world.running and scene.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED
	var level := str(GraphicsSettings.effects().get("level", "medium"))
	var viewport_ok := (scene.viewport.own_world_3d and scene.viewport.transparent_bg
		and scene.stretch and scene.stretch_shrink == int(MenuScene.SHRINK[level]) and scene.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and scene.viewport.gui_disable_input)
	holder.queue_free()
	check(shown and hidden_stops and viewport_ok, "menu scene: in its own transparent viewport (shrink %d at the %s effects level, no input), drawn and playing while shown, neither while hidden" % [scene.stretch_shrink, level])
	# The logo: shine, pulse, glint, bob and bounded splashes.
	var timing := (AnimatedLogo.shine_at(0.0) < 0.0 and AnimatedLogo.shine_at(AnimatedLogo.SHINE_SEC * 0.5) > 0.3 and AnimatedLogo.shine_at(AnimatedLogo.SHINE_SEC + 0.5) == -1.0
		and is_equal_approx(AnimatedLogo.pulse_at(AnimatedLogo.SHINE_SEC * 0.5), 1.0 + AnimatedLogo.PULSE) and AnimatedLogo.pulse_at(AnimatedLogo.SHINE_SEC + 0.5) == 1.0
		and AnimatedLogo.glint_at(AnimatedLogo.GLINT_PERIOD * 0.25) > AnimatedLogo.glint_at(0.0))
	var logo := AnimatedLogo.new(Product.logo())
	logo.size = Vector2(470, 200)
	add_child(logo)
	var most := 0
	var any_splash := false
	var bob := 0.0
	for frame in 600:
		logo._process(1.0 / 60.0)
		most = maxi(most, logo.splashes.size())
		any_splash = any_splash or not logo.splashes.is_empty()
		bob = maxf(bob, absf(logo.texture_rect.position.y))
	var lit := logo.texture_rect.material is ShaderMaterial and logo.texture_rect.texture != null
	logo.queue_free()
	check(timing and any_splash and most <= AnimatedLogo.MAX_SPLASHES and bob > 1.0 and bob <= AnimatedLogo.BOB + 0.001 and lit,
		"menu logo: shine sweeps with a pulse then rests, the glint runs round, the logo bobs %.1f px, splashes pop (at most %d at once)" % [bob, most])
