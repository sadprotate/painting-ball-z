## Two-instance session test driver (host + client), headless.
## Host:   godot --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev1 --e2e-role=host --e2e-dir=<dir> [--provider=enet] [--e2e-private]
## Client: godot --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev2 --e2e-role=client --e2e-dir=<dir> [--provider=enet]
## Extra client roles: client_badcode (invalid code), client_badproto (protocol mismatch).
## --e2e-with-app also runs the real UI (ui/app.tscn) so screens and world loading are exercised.
## Exit 0 = every step passed; 1 = a step failed (the failing step is printed).
extends Node

var _args := {}
var _chat: Array[String] = []
var _looks := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--e2e-"):
			_args[arg.get_slice("=", 0)] = arg.get_slice("=", 1) if arg.contains("=") else "true"
	Session.chat_received.connect(func(e: Dictionary) -> void: _chat.append(str(e.text)))
	Session.look_received.connect(func(_u: String, _y: float, _p: float) -> void: _looks += 1)
	if _args.has("--e2e-with-app"):
		# Full UI and real world loading (App calls Session.report_loaded itself).
		add_child(load("res://ui/app.tscn").instantiate())
	else:
		Session.state_changed.connect(func(s: Session.State) -> void:
			if s == Session.State.LOADING:
				Session.report_loaded.call_deferred())
	var role := str(_args.get("--e2e-role", ""))
	var ok := false
	match role:
		"host": ok = await _host()
		"host_leave", "host_crash": ok = await _host_early_exit(role == "host_crash")
		"client": ok = await _client()
		"client_hostleft": ok = await _client_hostleft()
		"client_cancel": ok = await _client_cancel()
		"client_badcode": ok = await _client_badcode()
		"client_badproto": ok = await _client_badproto()
		"offline_guard": ok = await _offline_guard()
	_log("RESULT %s %s" % [role, "PASS" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)


func _host() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E lobby", public = not _args.has("--e2e-private"), capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	_log("code %s" % Session.lobby_code())
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	if not await _step("chat from client", func() -> bool: return "hello from client" in _chat, 20): return false
	Session.send_chat("hello from host")
	Session.set_ready(true)
	if not await _step("all ready", func() -> bool: return Session.all_ready(), 20): return false
	if Session.start_match() != "":
		_log("start_match refused")
		return false
	if not await _step("match active", func() -> bool: return Session.state == Session.State.ACTIVE, 30): return false
	if not await _step("unreliable look from client", func() -> bool: return _looks > 0, 15): return false
	if not await _step("ping measured", func() -> bool: return not Session.pings.is_empty(), 10): return false
	_log("pings %s" % str(Session.pings))
	if not await _step("client left", func() -> bool: return Session.roster.size() == 1, 30): return false
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _client() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "": return false
	var error := Session.join_by_code(code)
	if error != "":
		_log("join_by_code refused: %s" % error)
		return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if not await _step("roster received", func() -> bool: return Session.roster.size() == 2, 10): return false
	Session.send_chat("hello from client")
	if not await _step("chat from host", func() -> bool: return "hello from host" in _chat, 20): return false
	for i in 7:
		Session.send_chat("burst %d" % i)
	if not await _step("chat burst limited", func() -> bool: return _chat.any(func(t: String) -> bool: return t.contains("too quickly")), 10): return false
	if Session.start_match() == "":
		_log("client was allowed to start the match")
		return false
	Session.set_ready(true)
	if not await _step("match active", func() -> bool: return Session.state == Session.State.ACTIVE, 40): return false
	for i in 20:
		Session.send_look(0.1 * i, 0.0)
		await get_tree().create_timer(0.1).timeout
	await Session.leave()
	return await _step("back to main menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _host_early_exit(crash: bool) -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.host_lobby({name = "E2E lobby", public = true, capacity = 4, late_join = false})
	if not await _step("lobby created", func() -> bool: return Session.state == Session.State.LOBBY, 40): return false
	var file := FileAccess.open(_dir().path_join("code.txt"), FileAccess.WRITE)
	file.store_string(Session.lobby_code())
	file.close()
	if not await _step("client in roster", func() -> bool: return Session.roster.size() == 2, 90): return false
	await get_tree().create_timer(1.0).timeout
	if crash:
		_log("simulating host crash (process kill)")
		OS.kill(OS.get_process_id())
	await Session.leave()
	return Session.state == Session.State.MAIN_MENU


func _client_hostleft() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var code := await _read_code()
	if code == "" or Session.join_by_code(code) != "": return false
	if not await _step("joined lobby", func() -> bool: return Session.state == Session.State.LOBBY, 60): return false
	if not await _step("host gone detected", func() -> bool: return Session.state == Session.State.FAILED, 40): return false
	_log("host loss -> %s (retry offered: %s)" % [Session.last_error, Session.has_retry()])
	Session.acknowledge_failure()
	return Session.state == Session.State.MAIN_MENU and Online.provider.current_lobby_id() == ""


func _client_cancel() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	Session.join_by_code("ZZZZZZ")
	await get_tree().create_timer(1.5).timeout
	if Session.state != Session.State.JOINING:
		_log("expected JOINING, got %s" % Session.State.keys()[Session.state])
		return false
	await Session.leave()
	if not await _step("cancel returns to menu", func() -> bool: return Session.state == Session.State.MAIN_MENU, 5): return false
	_log("waiting past the connect timeout for late callbacks...")
	await get_tree().create_timer(float(Product.online("p2p_connect_timeout_sec", 20.0)) + 5.0).timeout
	_log("state after wait: %s, error '%s'" % [Session.State.keys()[Session.state], Session.last_error])
	return Session.state == Session.State.MAIN_MENU and Session.last_error == ""


## Run with --provider=none (or a build whose EOS library is missing): no network action may
## enter CREATING/JOINING; each attempt must fail at once with a readable reason.
func _offline_guard() -> bool:
	if not await _step("provider reports failure", func() -> bool: return Online.provider.status == NetworkProvider.Status.FAILED, 10): return false
	var entered := [false]
	Session.state_changed.connect(func(s: Session.State) -> void:
		if s == Session.State.CREATING or s == Session.State.JOINING:
			entered[0] = true)
	Session.host_lobby({name = "x", public = true, capacity = 2, late_join = false})
	_log("host -> %s: %s" % [Session.State.keys()[Session.state], Session.last_error])
	var ok := Session.state == Session.State.FAILED and Session.last_error.begins_with("Cannot create a lobby")
	Session.acknowledge_failure()
	var code_error := Session.join_by_code("7K2QP9")
	_log("join by code -> %s" % code_error)
	ok = ok and code_error.begins_with("Cannot join") and Session.state == Session.State.MAIN_MENU
	Session.join_lobby({code = "7K2QP9", id = "x"})
	_log("join -> %s: %s" % [Session.State.keys()[Session.state], Session.last_error])
	ok = ok and Session.state == Session.State.FAILED and Session.last_error.begins_with("Cannot join a lobby")
	Session.acknowledge_failure()
	_log("provider name '%s', entered CREATING/JOINING: %s" % [Online.provider.get_provider_name(), entered[0]])
	return ok and not entered[0] and Session.state == Session.State.MAIN_MENU


func _client_badcode() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	var format_error := Session.join_by_code("AB")
	_log("short code -> %s" % format_error)
	if format_error == "": return false
	Session.join_by_code("ZZZZZZ")
	if not await _step("unknown code fails", func() -> bool: return Session.state == Session.State.FAILED, 60): return false
	_log("unknown code -> %s" % Session.last_error)
	Session.acknowledge_failure()
	return Session.state == Session.State.MAIN_MENU


func _client_badproto() -> bool:
	if not await _step("online ready", func() -> bool: return Online.is_ready(), 60): return false
	ProjectSettings.set_setting("product/network_protocol_version", 999)
	var code := await _read_code()
	if code == "": return false
	Session.join_by_code(code)
	if not await _step("incompatible join fails", func() -> bool: return Session.state == Session.State.FAILED, 60): return false
	_log("protocol mismatch -> %s" % Session.last_error)
	return Session.last_error.contains("Incompatible")


func _read_code() -> String:
	var path := _dir().path_join("code.txt")
	if not await _step("code file", func() -> bool: return FileAccess.file_exists(path), 90):
		return ""
	return FileAccess.get_file_as_string(path).strip_edges()


func _dir() -> String:
	return str(_args.get("--e2e-dir", OS.get_user_data_dir()))


func _step(label: String, condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			_log("STEP FAIL %s (state %s, error '%s')" % [label, Session.State.keys()[Session.state], Session.last_error])
			return false
		await get_tree().create_timer(0.1).timeout
	_log("step ok: %s" % label)
	return true


func _log(text: String) -> void:
	print("E2E[%s] %s" % [_args.get("--e2e-role", "?"), text])
