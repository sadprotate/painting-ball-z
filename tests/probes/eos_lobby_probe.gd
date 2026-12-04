## Real-EOS lobby checks with a single identity (no second player needed):
## public lobby listed by search + resolvable by code; private lobby absent from search;
## code lookup of a private lobby; attributes; P2P host socket start; leave/destroy.
## Run: godot --headless --path . res://tests/probes/eos_lobby_probe.tscn -- --profile=dev1
## Exit 0 = all checks passed. Prints one line per check.
extends Node

var _failures := 0


func _ready() -> void:
	if not await _wait(func() -> bool: return Online.is_ready() or Online.provider.status == NetworkProvider.Status.FAILED, 60):
		return _finish()
	_check("signed in", Online.is_ready(), Online.provider.status_message)
	if not Online.is_ready():
		return _finish()
	await _lobby_case(true)
	await _lobby_case(false)
	_finish()


func _lobby_case(public: bool) -> void:
	var kind := "public" if public else "private"
	Session.host_lobby({name = "Probe %s" % kind, public = public, capacity = 3, late_join = false})
	await _wait(func() -> bool: return Session.state == Session.State.LOBBY or Session.state == Session.State.FAILED, 40)
	_check("%s lobby created" % kind, Session.state == Session.State.LOBBY, Session.last_error)
	if Session.state != Session.State.LOBBY:
		Session.acknowledge_failure()
		return
	var code := Session.lobby_code()
	_check("%s host peer active" % kind, Session.connection_status_text() == "Hosting", Session.connection_status_text())
	_check("%s attributes" % kind, Session.lobby.get("protocol") == Product.protocol_version() and Session.lobby.get("code") == code \
			and Session.lobby.get("status") == "waiting" and Session.lobby.get("public") == public and int(Session.lobby.get("capacity")) == 3,
			"code=%s status=%s public=%s capacity=%s" % [Session.lobby.get("code"), Session.lobby.get("status"), Session.lobby.get("public"), Session.lobby.get("capacity")])
	var listed := false
	for attempt in 4:
		await get_tree().create_timer(2.0).timeout
		var search := await Online.provider.search_lobbies()
		listed = search.ok and search.lobbies.any(func(l: Dictionary) -> bool: return l.code == code)
		if listed or not public:
			if not search.ok:
				_check("%s search ran" % kind, false, search.error)
			break
	if public:
		_check("public lobby listed by search", listed, "")
	else:
		_check("private lobby absent from search", not listed, "")
	var found := await Online.provider.find_lobby_by_code(code)
	var resolved: bool = found.ok and not found.lobby.get("partial", false) and found.lobby.get("code") == code
	if public:
		_check("public code resolves via search-by-id", resolved, found.get("error", ""))
	else:
		print("PROBE info: private code lookup -> %s" % ("found by search-by-id" if resolved else "not returned by search; join-by-id fallback will be used"))
	# Batch 04 (recovery.md): the lobby owner is this host; a takeover re-hosts on the epoch-1 socket
	# and publishes EPOCH/PLAYERS/RESERVED, which a code lookup reads back.
	var me := Online.provider.local_user_id
	_check("%s lobby owner is the host" % kind, Online.provider.lobby_owner_id() == me, Online.provider.lobby_owner_id())
	var expected: Variant = Session.become_host(1, "", false)
	_check("%s re-hosted on the epoch-1 socket" % kind, expected != null and Session.epoch == 1 and Session.connection_status_text() == "Hosting",
			Session.connection_status_text())
	# The host's heartbeat republishes the real counts (players/reserved), so set what is true.
	var updated := await Online.provider.update_lobby({epoch = 1, players = Session.connected_count(), reserved = Session.reserved_count(), status = "in_match", late_join = true})
	_check("%s recovery attributes updated" % kind, updated.ok, updated.get("error", ""))
	await get_tree().create_timer(2.0).timeout
	var again := await Online.provider.find_lobby_by_code(code)
	if again.ok and not again.lobby.get("partial", false):
		var l: Dictionary = again.lobby
		_check("%s recovery attributes read back" % kind, int(l.get("epoch", -1)) == 1 and int(l.get("players", -1)) == Session.connected_count() \
				and int(l.get("reserved", -1)) == Session.reserved_count() and l.get("late_join") == true and str(l.get("status")) == "in_match",
				"epoch=%s players=%s reserved=%s late_join=%s status=%s" % [l.get("epoch"), l.get("players"), l.get("reserved"), l.get("late_join"), l.get("status")])
	else:
		print("PROBE info: %s lobby not returned by search after the update (%s)" % [kind, again.get("error", "partial")])
	await Session.leave()
	_check("%s lobby left" % kind, Session.state == Session.State.MAIN_MENU and Online.provider.current_lobby_id() == "", "")
	await get_tree().create_timer(2.0).timeout


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("PROBE %s: %s%s" % [label, "PASS" if ok else "FAIL", "" if ok or detail == "" else " (%s)" % detail])


func _wait(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			_check("wait timed out", false, "")
			return false
		await get_tree().create_timer(0.1).timeout
	return true


func _finish() -> void:
	print("PROBE eos_lobby_probe: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(0 if _failures == 0 else 1)
