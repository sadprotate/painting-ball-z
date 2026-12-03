## Real-EOS P2P checks with a single identity (playtest C04; no second player needed):
## NAT type (info) and relay setting, what EOS reports when a host is unreachable (time, close reason),
## and that a failed attempt is cleaned up so a retry or a new host on the same socket starts.
## Run: godot --headless --path . res://tests/probes/eos_p2p_probe.tscn -- --profile=dev1
## Exit 0 = all checks passed. Prints one line per check plus PROBE info lines.
extends Node

## A well-formed Product User ID that belongs to nobody (unreachable host).
const NOBODY := "0123456789abcdef0123456789abcdef"
const ATTEMPT_SEC := 30.0

var _failures := 0
var _events: Array[String] = []
var _start_msec := 0


func _ready() -> void:
	if not await _wait(func() -> bool: return Online.is_ready() or Online.provider.status == NetworkProvider.Status.FAILED, 60):
		return _finish()
	_check("signed in", Online.is_ready(), Online.provider.status_message)
	if not Online.is_ready():
		return _finish()
	await _nat_case()
	await _unreachable_case()
	_server_reuse_case()
	await _session_retry_case()
	_finish()


func _nat_case() -> void:
	var nat_type := -1
	var done := func(data: Dictionary) -> void: nat_type = int(data.get("nat_type", 0))
	IEOS.p2p_interface_query_nat_type_callback.connect(done, CONNECT_ONE_SHOT)
	EOS.P2P.P2PInterface.query_nat_type()
	var asked := Time.get_ticks_msec()
	await _wait(func() -> bool: return nat_type >= 0, 20)
	if nat_type >= 0:
		print("PROBE info: NAT query answered after %.1f s" % ((Time.get_ticks_msec() - asked) / 1000.0))
	print("PROBE info: NAT type %s; relay control %s; port range %s" % [
		EOS.P2P.NATType.find_key(nat_type) if nat_type >= 0 else "no answer",
		EOS.P2P.RelayControl.find_key(int(EOS.P2P.P2PInterface.get_relay_control().get("relay_control", -1))),
		EOS.P2P.P2PInterface.get_port_range()])
	# Informational: with EOSG 2.3.1 the query has never answered (60 s tried), so no check.


## Client connecting to a host that never answers: what EOS reports, and how fast.
func _unreachable_case() -> void:
	var peer := EOSGMultiplayerPeer.new()
	_watch(peer)
	_start_msec = Time.get_ticks_msec()
	var err := peer.create_client("SPROBEP2P", NOBODY)
	_check("client peer starts", err == OK, "error %d" % err)
	var deadline := Time.get_ticks_msec() + int(ATTEMPT_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
		peer.poll()
		await get_tree().process_frame
	print("PROBE info: after %.1f s status %d; events: %s" % [
		(Time.get_ticks_msec() - _start_msec) / 1000.0, peer.get_connection_status(), ", ".join(_events) if not _events.is_empty() else "none"])
	_check("unreachable host never connects", peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED, "")
	peer.close()
	await get_tree().process_frame
	var retry := EOSGMultiplayerPeer.new()
	err = retry.create_client("SPROBEP2P", NOBODY)
	_check("retry on the same socket starts after close", err == OK, "error %d" % err)
	retry.close()
	var host := EOSGMultiplayerPeer.new()
	err = host.create_server("SPROBEP2P")
	_check("host on the same socket starts after a failed client", err == OK, "error %d" % err)
	host.close()


func _server_reuse_case() -> void:
	for i in 2:
		var host := EOSGMultiplayerPeer.new()
		var err := host.create_server("SPROBEHOST")
		_check("host socket starts (round %d)" % (i + 1), err == OK, "error %d" % err)
		host.close()


## Session-level: two private lobbies in a row in one process (laptop C04 sequence: a host whose
## first lobby failed must be able to host again without restarting).
func _session_retry_case() -> void:
	for i in 2:
		Session.host_lobby({name = "P2P probe %d" % i, public = false, capacity = 2, late_join = false})
		await _wait(func() -> bool: return Session.state == Session.State.LOBBY or Session.state == Session.State.FAILED, 40)
		_check("private lobby %d hosts" % (i + 1), Session.state == Session.State.LOBBY and Session.connection_status_text() == "Hosting",
				Session.last_error if Session.state != Session.State.LOBBY else Session.connection_status_text())
		await Session.leave()
		_check("private lobby %d left cleanly" % (i + 1), Session.state == Session.State.MAIN_MENU and Online.provider.current_lobby_id() == "", "")


func _watch(peer: EOSGMultiplayerPeer) -> void:
	for signal_name in ["peer_connection_established", "peer_connection_interrupted", "peer_connection_closed",
			"incoming_connection_request"]:
		if peer.has_signal(signal_name):
			peer.connect(signal_name, func(data: Variant = null) -> void:
				_events.append("%s@%.1fs %s" % [signal_name, (Time.get_ticks_msec() - _start_msec) / 1000.0, _describe(data)]))


func _describe(data: Variant) -> String:
	if typeof(data) != TYPE_DICTIONARY:
		return str(data)
	var d: Dictionary = data
	var parts: Array[String] = []
	if d.has("reason"):
		parts.append("reason=%s" % EOS.P2P.ConnectionClosedReason.find_key(int(d.reason)))
	if d.has("network_type"):
		parts.append("network=%s" % EOS.P2P.NetworkType.find_key(int(d.network_type)))
	if d.has("connection_type"):
		parts.append("type=%s" % EOS.P2P.ConnectionEstablishedType.find_key(int(d.connection_type)))
	return "{%s}" % " ".join(parts)


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("PROBE %s %s%s" % ["PASS" if ok else "FAIL", label, (" (" + detail + ")") if detail != "" and not ok else ""])


func _wait(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func _finish() -> void:
	print("PROBE eos_p2p_probe: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(0 if _failures == 0 else 1)
