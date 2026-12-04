## Voice certificate checks on this PC (Batch 03 round 5; communication.md "Voice certificate
## failure"). Read-only: reads the Windows root store, makes TLS handshakes to Epic's voice
## signaling server (no data sent) and runs harmless local commands through the repair runner.
## Never runs the real repair (it can make Windows add a root certificate).
##   godot --headless --path . res://tests/probes/voice_cert_probe.tscn -- --profile=dev7 --provider=none
## Expected on a PC whose store holds a voice root: every check PASS, exit 0.
extends Node

const VOICE_HOST := "signaling-service-prod.use1.live.rtcp.on.epicgames.com"

var _failed := 0
var _certs: EOSCertificates


func _ready() -> void:
	_certs = EOSCertificates.new()
	add_child(_certs)
	var store := _certs.check_store("(probe)")
	_check(EOSCertificates.store_ok(store), "this PC's Windows store holds a voice root: %s" % EOSCertificates.store_text(store))
	_check(await _certs.verify_server(VOICE_HOST) == "trusted", "Epic's voice server verifies with this PC's Windows roots")
	# The laptop's situation: the same store without the two voice roots.
	var reduced := _without_voice_roots(OS.get_system_ca_certificates())
	_check(not EOSCertificates.store_ok(EOSCertificates.read_store(reduced)), "reduced store lacks both voice roots")
	_check(await _certs.verify_server(VOICE_HOST, 443, reduced) == "untrusted", "without the voice roots the voice server does not verify (laptop failure reproduced)")
	_check(await _certs.verify_server("127.0.0.1", 9) == "unreachable", "closed port is reported as unreachable")
	_check(await _certs.verify_server("mft-nonexistent.invalid") == "no address", "unknown host is reported as no address")
	_certs.verify_and_log(VOICE_HOST)
	await _until(func() -> bool: return _certs.server != "", 15.0)
	_check(_certs.server == "trusted" and _certs.summary().contains("voice server check trusted"), "check result logged and summarized: %s" % _certs.summary())
	var curl := EOSCertificates.curl_path()
	_check(FileAccess.file_exists(curl), "Windows' curl.exe exists")
	_check(OS.execute(curl, ["--version"], [], false) == 0, "curl.exe runs (version only, no network)")
	var cmd := OS.get_environment("SystemRoot").path_join("System32").path_join("cmd.exe")
	var r: Dictionary = await _certs.repair(cmd, PackedStringArray(["/c", "exit 3"]))
	_check(r.has("ok") and r.detail.begins_with("exit 3") and _certs.repair_state != "running", "repair runner reports the command's exit code (%s)" % r.detail)
	_check(bool(r.ok) == EOSCertificates.store_ok(_certs.store), "repair result follows the store, not the command")
	var missing: Dictionary = await _certs.repair("C:/nonexistent/curl.exe")
	_check(not bool(missing.ok) and _certs.repair_state == "unavailable", "missing curl.exe: nothing runs, clear message")
	print("CERT_PROBE %s (%d failed)" % ["PASS" if _failed == 0 else "FAIL", _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _without_voice_roots(pem: String) -> String:
	var out := ""
	var re := RegEx.create_from_string("-----BEGIN CERTIFICATE-----[A-Za-z0-9+/=\\s]+-----END CERTIFICATE-----")
	for m in re.search_all(pem):
		var der: Array[PackedByteArray] = EOSCertificates.pem_blocks(m.get_string())
		if der.size() == 1 and not (EOSCertificates.spki_sha256(der[0]) in EOSCertificates.VOICE_ROOTS.values()):
			out += m.get_string() + "\n"
	return out


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed += 1
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _until(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true
