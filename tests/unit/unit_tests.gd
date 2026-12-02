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
	get_tree().quit(0 if _failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	if not condition:
		_failures.append(label)
		push_error("CHECK FAILED: " + label)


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
