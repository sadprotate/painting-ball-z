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
