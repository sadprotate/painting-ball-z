class_name EOSCertificates
extends Node
## Windows root certificates for Epic's voice service (Batch 03 round 5; communication.md "Voice
## certificate failure"). The EOS SDK (1.19.1.2) connects to Epic's voice signaling servers with
## libwebsockets and OpenSSL, trusting only the root certificates it copies from the Windows
## "ROOT" store; its HTTP requests use Windows' own TLS instead. Epic's voice servers (AWS) chain to
## "Amazon Root CA 1", served cross-signed by "Starfield Services Root Certificate Authority - G2":
## on a PC whose store holds neither, voice fails with "unable to get local issuer certificate"
## (depth 2) while sign-in and lobbies work. Windows adds such roots on demand from Microsoft's
## trusted root program when a Windows TLS client meets them (automatic root certificate update);
## OpenSSL never triggers that.
## This node offers read-only checks (read_store, verify_server) and the repair the player starts
## (never automatic): Epic's documented procedure, a request by Windows' own curl.exe to an Epic
## service with the same chain. MFT never installs certificates, never disables or bypasses
## certificate verification and never changes a Windows setting.

signal changed  ## a check or the repair finished

## Roots that complete the chain of Epic's voice servers, by SHA-256 of the subject public key
## info, as published by Amazon Trust Services (https://www.amazontrust.com/repository/).
## Verified 2026-12-03 against Epic's live voice server chain and a Windows root store.
const VOICE_ROOTS := {
	"Amazon Root CA 1": "fbe3018031f9586bcbf41727e417b7d1c45c2f47f93be372a17b96b50757d5a2",
	"Starfield Services Root CA G2": "2b071c59a0a0ae76b0eadb2bad23bad4580b69c3601b630c2eaf0613afa83f92",
}
## Epic's documented certificate retrieval (knowledge base article "Why are some players reporting
## a certificate issue when connecting to Epic Online Services?", updated 2026-11-18).
const REPAIR_URL := "https://account-public-service-prod03.ol.epicgames.com/account/"
const REPAIR_TIMEOUT_SEC := 30
const VERIFY_TIMEOUT_SEC := 10.0

## Last read of the store: {available, count, found: {root name: bool}}.
var store := {}
## Last voice server check: "" (not run), "trusted", "untrusted", "unreachable", "no address",
## "no root store" or "timeout" (TLS handshake without an answer).
var server := ""
var server_host := ""
## Set when the EOS SDK rejected a voice server certificate in this session.
var failure_seen := false
## "" (not run), "running" or the outcome of the last repair.
var repair_state := ""
var _verifying := false


## Reads the Windows root store (the same list the EOS SDK reads) and logs which voice roots it
## holds. Read-only; no network.
func check_store(context: String) -> Dictionary:
	store = read_store()
	var line := "Windows root certificates for Epic's voice service %s: %s." % [context, store_text(store)]
	if store.available and not store_ok(store):
		AppLog.warn("eos", line + " Voice will probably fail on this PC (missing root certificate).")
	else:
		AppLog.info("eos", line)
	changed.emit()
	return store


## Checks once per host whether this PC's Windows roots verify Epic's voice server, and logs it.
func verify_and_log(host: String) -> void:
	if host == "" or _verifying or (host == server_host and server != ""):
		return
	_verifying = true
	server_host = host
	server = await verify_server(host)
	_verifying = false
	var meaning := {
		trusted = "this PC's Windows roots verify it (restart %s if voice still fails)" % Product.game_name(),
		untrusted = "this PC's Windows roots do not verify it (missing root certificate, or a program intercepting secure connections)",
		unreachable = "no connection to it (firewall, proxy or network)",
	}
	AppLog.info("eos", "Voice server certificate check (%s): %s - %s." % [host, server, meaning.get(server, "no result")])
	changed.emit()


## True when the store holds at least one root that completes the voice server chain.
static func store_ok(s: Dictionary) -> bool:
	return bool(s.get("available", false)) and (s.get("found", {}) as Dictionary).values().has(true)


## True when the repair is worth offering: the SDK rejected a voice certificate, or the store
## lacks every voice root.
func needs_repair() -> bool:
	return failure_seen or (bool(store.get("available", false)) and not store_ok(store))


static func read_store(pem_override := "") -> Dictionary:
	var pem := pem_override if pem_override != "" else OS.get_system_ca_certificates()
	var found := {}
	for root: String in VOICE_ROOTS:
		found[root] = false
	var count := 0
	for der in pem_blocks(pem):
		count += 1
		var digest := spki_sha256(der)
		for root: String in VOICE_ROOTS:
			if VOICE_ROOTS[root] == digest:
				found[root] = true
	return {available = count > 0, count = count, found = found}


static func store_text(s: Dictionary) -> String:
	if not bool(s.get("available", false)):
		return "Windows root store not readable"
	var parts := PackedStringArray()
	var found: Dictionary = s.found
	for root: String in found:
		parts.append("%s %s" % [root, "present" if found[root] else "missing"])
	return "%s (%d roots in the store)" % [", ".join(parts), int(s.count)]


static func pem_blocks(pem: String) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	var re := RegEx.create_from_string("-----BEGIN CERTIFICATE-----([A-Za-z0-9+/=\\s]+)-----END CERTIFICATE-----")
	for m in re.search_all(pem):
		var b64 := m.get_string(1).replace("\r", "").replace("\n", "").replace(" ", "").replace("\t", "")
		var der := Marshalls.base64_to_raw(b64)
		if der.size() > 0:
			out.append(der)
	return out


## SHA-256 (hex) of a DER certificate's subjectPublicKeyInfo, or "" if it cannot be parsed.
## Certificate = SEQUENCE { tbsCertificate SEQUENCE { [0] version?, serialNumber, signature,
## issuer, validity, subject, subjectPublicKeyInfo, ... }, ... } (RFC 5280).
static func spki_sha256(der: PackedByteArray) -> String:
	var cert := _content(der, 0)
	if cert.is_empty():
		return ""
	var tbs := _content(der, cert[0])
	if tbs.is_empty():
		return ""
	var pos: int = tbs[0]
	if pos < der.size() and der[pos] == 0xA0:
		pos = _next(der, pos)
	for i in 5:
		pos = _next(der, pos)
		if pos < 0:
			return ""
	var end := _next(der, pos)
	if end < 0 or der[pos] != 0x30:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(der.slice(pos, end))
	return ctx.finish().hex_encode()


## [content start, content length] of the DER element at `pos`, or [] when out of bounds.
static func _content(der: PackedByteArray, pos: int) -> Array:
	if pos < 0 or pos + 2 > der.size():
		return []
	var first := der[pos + 1]
	var start := pos + 2
	var length := first
	if first & 0x80:
		var n := first & 0x7f
		if n < 1 or n > 4 or start + n > der.size():
			return []
		length = 0
		for i in n:
			length = (length << 8) | der[start + i]
		start += n
	if start + length > der.size():
		return []
	return [start, length]


## Position after the DER element at `pos`, or -1.
static func _next(der: PackedByteArray, pos: int) -> int:
	var c := _content(der, pos)
	return -1 if c.is_empty() else c[0] + c[1]


## Read-only: can this PC's Windows root store verify `host`'s certificate chain and name? Opens a
## TCP connection and a TLS handshake that verifies both, then closes it; sends no data.
## `roots_pem` replaces the store (tests). Never verifies with less than a full check.
func verify_server(host: String, port := 443, roots_pem := "") -> String:
	var deadline := Time.get_ticks_msec() + int(VERIFY_TIMEOUT_SEC * 1000.0)
	var address := host
	if not host.is_valid_ip_address():
		var item := IP.resolve_hostname_queue_item(host, IP.TYPE_ANY)
		while IP.get_resolve_item_status(item) == IP.RESOLVER_STATUS_WAITING and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		address = IP.get_resolve_item_address(item) if IP.get_resolve_item_status(item) == IP.RESOLVER_STATUS_DONE else ""
		IP.erase_resolve_item(item)
		if address == "":
			return "no address"
	var pem := roots_pem if roots_pem != "" else OS.get_system_ca_certificates()
	if pem == "":
		return "no root store"
	var roots := X509Certificate.new()
	if roots.load_from_string(pem) != OK:
		return "no root store"
	var tcp := StreamPeerTCP.new()
	if tcp.connect_to_host(address, port) != OK:
		return "unreachable"
	while tcp.get_status() == StreamPeerTCP.STATUS_CONNECTING and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		tcp.poll()
	if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		tcp.disconnect_from_host()
		return "unreachable"  # refused, or no answer (firewalls often drop silently)
	var tls := StreamPeerTLS.new()
	var result := "timeout"
	if tls.connect_to_stream(tcp, host, TLSOptions.client(roots)) != OK:
		result = "untrusted"
	while result == "timeout" and Time.get_ticks_msec() < deadline:
		tls.poll()
		match tls.get_status():
			StreamPeerTLS.STATUS_CONNECTED:
				result = "trusted"
			StreamPeerTLS.STATUS_ERROR, StreamPeerTLS.STATUS_ERROR_HOSTNAME_MISMATCH:
				result = "untrusted"
			StreamPeerTLS.STATUS_HANDSHAKING:
				await get_tree().process_frame
			_:
				result = "untrusted"
	tls.disconnect_from_stream()
	tcp.disconnect_from_host()
	return result


static func curl_path() -> String:
	var root := OS.get_environment("SystemRoot")
	return "" if root == "" else (root + "\\System32\\curl.exe")


## The repair the player starts (VoiceRepair dialog). Runs Windows' curl.exe on Epic's documented
## URL in a thread (it can take up to REPAIR_TIMEOUT_SEC), then reads the store again.
## `executable`/`arguments` replace the command (tests only). Returns {ok, message, detail}.
func repair(executable := "", arguments := PackedStringArray()) -> Dictionary:
	if repair_state == "running":
		return {ok = false, message = "The repair is already running.", detail = "busy"}
	var exe := executable if executable != "" else curl_path()
	if exe == "" or not FileAccess.file_exists(exe):
		repair_state = "unavailable"
		AppLog.warn("eos", "Voice certificate repair: Windows' curl.exe was not found; nothing was run.")
		changed.emit()
		return {ok = false, detail = "curl.exe not found",
			message = "This version of Windows cannot run the repair (curl.exe is missing). Run Windows Update, then restart %s." % Product.game_name()}
	var args := arguments if not arguments.is_empty() else PackedStringArray(["--silent", "--show-error", "--output", "NUL",
		"--max-time", str(REPAIR_TIMEOUT_SEC), "--write-out", "HTTP %{http_code}", REPAIR_URL])
	repair_state = "running"
	changed.emit()
	AppLog.info("eos", "Voice certificate repair started by the player (Windows' curl.exe, Epic's documented request).")
	var thread := Thread.new()
	thread.start(_execute.bind(exe, args))
	while thread.is_alive():
		await get_tree().process_frame
	var run: Array = thread.wait_to_finish()
	var output := EOSSdkLog.sanitize(str(run[1]).strip_edges()).left(200)
	store = read_store()
	var ok := store_ok(store)
	repair_state = "Windows has the root certificate" if ok else "Windows did not add the root certificate"
	var detail := "exit %d%s" % [int(run[0]), "" if output == "" else ", " + output]
	AppLog.info("eos", "Voice certificate repair finished (curl %s). %s." % [detail, store_text(store)])
	if ok:
		server = ""  # the next check reads the store again
	changed.emit()
	if ok:
		return {ok = true, detail = detail, message = "Windows now has a root certificate that Epic's voice service uses (%s). Restart %s to connect voice." % [_present_roots(), Product.game_name()]}
	return {ok = false, detail = detail, message = ("Windows did not add the missing root certificate (%s). Automatic root certificate updates may be turned off on this PC, "
		+ "or Microsoft's update servers could not be reached. Run Windows Update, then try again.") % detail}


static func _execute(exe: String, args: PackedStringArray) -> Array:
	var output := []
	var code := OS.execute(exe, args, output, true)
	return [code, "\n".join(output)]


func _present_roots() -> String:
	var names := PackedStringArray()
	var found: Dictionary = store.get("found", {})
	for root: String in found:
		if found[root]:
			names.append(root)
	return ", ".join(names)


## One line for F3 and the voice log.
func summary() -> String:
	return "Voice certificates: %s · voice server check %s · repair %s" % [store_text(store) if not store.is_empty() else "not checked",
		("%s (%s)" % [server, server_host]) if server != "" else ("running" if _verifying else "not run"),
		repair_state if repair_state != "" else "not run"]
