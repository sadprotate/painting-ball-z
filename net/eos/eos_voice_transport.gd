class_name EOSVoiceTransport
extends VoiceTransport
## EOS voice: the lobby's RTC room with manual audio input and output (communication.md "Voice
## architecture"). The lobby is created/joined with enable_rtc_room and local_rtc_options
## {use_manual_audio_input, use_manual_audio_output} (EOSProvider), so EOS joins the room with the
## lobby, never opens audio devices and never plays anything: MFT sends its own 10 ms frames and
## renders every participant's decoded PCM itself (audio_before_render, unmixed).
## EOS delivers audio callbacks on its own audio thread (verified: eos_voice_probe --echo): they
## are only counted and queued under a mutex and emitted from _process. Provider-specific: the
## only voice code that calls EOS.
## Room notifications are registered once the room is connected and again after every reconnect
## (round 3, BUG-001): communication.md "Network voice failure (round 3)".
## EOS joins (and rejoins) the lobby's room by itself: EOSG 2.3.1 does not bind JoinRTCRoom, so
## after the timeout MFT keeps checking but cannot start a new attempt. Room queries are accepted
## only with Success and their result codes are kept for diagnostics (round 4, BUG-001).
## Round 5: a voice server certificate the EOS SDK rejects (EOSSdkLog.classify) fails the channel
## at once with its own message, and the timeout message names the most likely cause; the repair
## offered to the player is EOSCertificates.repair (communication.md "Voice certificate failure").

const CONNECT_TIMEOUT_SEC := 20.0
## Player-facing texts of the certificate case (round 6: short and non-technical; the technical
## detail stays in F3, the log and the setup dialog's Details). VoiceRepair shows them.
const CERTIFICATE_MESSAGE := "Voice chat setup needed: a Windows security certificate is missing."
const SETUP_ACTION := "Enable Voice Chat"
const SETUP_TEXT := "Voice chat requires a Windows security certificate that is currently missing. Allow Windows to retrieve the required certificate from Microsoft's trusted certificate service."
const READY_TEXT := "The required security certificate is now available. Restart the game to enable voice communication."
const FAILED_TEXT := "Voice chat setup could not be completed. Check the internet connection or run Windows Update, then try again. You can keep playing without voice chat."
const MAX_QUEUE := 400  # ~0.5 s per participant for eight participants

## Development/diagnostic echo mode (`-- --voice-echo`): the EOS voice server returns this
## player's own audio, which is then played like a remote speaker. Proves the whole EOS path
## (send, server, receive, playback) on one PC. Never on by default.
var echo := false

var _lobby_id := ""
var _room := ""
var _local_user := ""
var _render_id := -1
var _status_id := -1
var _updated_id := -1
var _mutex := Mutex.new()
var _queue: Array = []
## Raw callback counters, written on the EOS audio thread under _mutex.
var _raw := {callbacks = 0, own = 0, foreign_room = 0, bad_buffer = 0, overflow = 0, unknown = 0}
var _events: Array = []  # queued participant notifications (any thread), applied in _process
var _send_opts: EOS.RTCAudio.SendAudioOptions
var _connect_deadline := 0
var _receiving_off: Dictionary = {}
## Room participants seen through EOS RTC notifications: user_id -> {in_room, audio_status,
## speaking, frames, last_msec}. Diagnostics only (never audio).
var participants: Dictionary = {}
var last_error := ""
var _retry_accum := 0.0
var _last_query := ""


func transport_name() -> String:
	return "EOS RTC"


func _ready() -> void:
	echo = EOSProvider.voice_echo_requested()
	IEOS.lobby_interface_rtc_room_connection_changed_callback.connect(_on_room_connection)
	IEOS.rtc_audio_audio_before_render.connect(_on_before_render)
	IEOS.rtc_interface_participant_status_changed.connect(_on_participant_status)
	IEOS.rtc_audio_participant_updated.connect(_on_participant_updated)


func echo_enabled() -> bool:
	return echo


func start() -> void:
	stop()
	_lobby_id = Online.provider.current_lobby_id()
	_mutex.lock()  # read by the EOS audio thread (_on_before_render)
	_local_user = Online.local_user_id()
	_mutex.unlock()
	if _lobby_id == "":
		_set_state(State.FAILED, "No lobby; voice is unavailable.")
		return
	_connect_deadline = Time.get_ticks_msec() + int(CONNECT_TIMEOUT_SEC * 1000.0)
	_set_state(State.CONNECTING, "Connecting to the voice channel.")
	_provider().log_rtc_room("when voice started")
	_resolve_room()


func _provider() -> EOSProvider:
	return Online.provider as EOSProvider


## Reads the lobby's RTC room name (only with Success) and whether EOS reports the room connected;
## retried while connecting (a member who has just joined may not have it yet). A change in the
## result codes is logged, so the log shows what EOS answered while the room did not connect.
func _query_room() -> Dictionary:
	var q := _provider().query_rtc_room()
	var key := "%s/%s/%s" % [q.name_result, q.connected_result, q.connected]
	if key != _last_query:
		_last_query = key
		AppLog.info("voice", "EOS voice room query: name %s (%s), connected %s (%s)." % [q.tag, q.name_result,
			"yes" if q.connected else "no", q.connected_result])
	return q


func _resolve_room() -> void:
	var q := _query_room()
	_mutex.lock()
	_room = q.name
	_mutex.unlock()
	if _room == "":
		last_error = "no voice room name (%s)" % q.name_result
		return
	_send_opts = EOS.RTCAudio.SendAudioOptions.new()
	_send_opts.local_user_id = _local_user
	_send_opts.room_name = _room
	_send_opts.channels = 1
	if last_error.begins_with("no voice room name"):
		last_error = ""
	_check_connected()


func stop() -> void:
	_unregister()
	_mutex.lock()
	_queue.clear()
	_events.clear()
	_mutex.unlock()
	_receiving_off.clear()
	participants.clear()
	last_error = ""
	_mutex.lock()
	_room = ""
	_mutex.unlock()
	_lobby_id = ""
	_connect_deadline = 0
	_last_query = ""
	super.stop()


func send_frames(frames: PackedInt32Array, sample_rate: int) -> void:
	if state != State.CONNECTED:
		stats.frames_not_connected += 1
		return
	_send_opts.frames = frames
	_send_opts.sample_rate = sample_rate
	var result := EOS.RTCAudio.RTCAudioInterface.send_audio(_send_opts)
	if result == EOS.Result.Success:
		stats.frames_sent += 1
	else:
		stats.send_errors += 1
		last_error = "send_audio %s" % EOS.result_str(result)
		if stats.send_errors % 200 == 1:
			AppLog.warn("voice", "Sending voice failed: %s." % EOS.result_str(result))


func set_receiving(user_id: String, enabled: bool) -> void:
	if _room == "" or user_id == "" or user_id == _local_user:
		return
	if enabled == not _receiving_off.has(user_id):
		return
	if enabled:
		_receiving_off.erase(user_id)
	else:
		_receiving_off[user_id] = true
	var o := EOS.RTCAudio.UpdateReceivingOptions.new()
	o.local_user_id = _local_user
	o.room_name = _room
	o.participant_id = user_id
	o.audio_enabled = enabled
	EOS.RTCAudio.RTCAudioInterface.update_receiving(o)


func set_admin_mute(user_id: String, muted: bool) -> void:
	if _lobby_id == "" or user_id == "":
		return
	var o := EOS.Lobby.HardMuteMemberOptions.new()
	o.local_user_id = _local_user
	o.lobby_id = _lobby_id
	o.target_user_id = user_id
	o.hard_mute = muted
	_provider()._log_call("EOS hard mute %s" % ("on" if muted else "off"), IEOS.lobby_interface_hard_mute_member_callback,
		o, EOS.Lobby.LobbyInterface.hard_mute_member)


func _process(delta: float) -> void:
	if state != State.OFF and state != State.CONNECTED and _lobby_id != "" and _provider().rtc.get("failure", "") == "certificate" \
			and status_message != CERTIFICATE_MESSAGE:
		_set_state(State.FAILED, CERTIFICATE_MESSAGE)
		AppLog.warn("voice", "Voice channel failed: the EOS SDK rejected the voice server certificate (%s)." % _provider().certs.summary())
	if status_message == CERTIFICATE_MESSAGE and _provider().certs.server == "":
		_provider().certs.verify_and_log(_provider().sdk_log.voice_host)  # once the SDK has named the server
	if state == State.CONNECTING:
		if _room == "":
			_resolve_room()
		else:
			_check_connected()
		if state == State.CONNECTING and Time.get_ticks_msec() > _connect_deadline:
			_set_state(State.FAILED, _timeout_message())
			_provider().log_rtc_room("after the %d s voice timeout" % int(CONNECT_TIMEOUT_SEC))
			var sdk := _provider().sdk_log
			AppLog.warn("voice", "Voice room not connected after %d s. Most important EOS SDK voice/lobby problem: %s." % [int(CONNECT_TIMEOUT_SEC),
				sdk.voice_problem if sdk and sdk.voice_problem != "" else "none logged"])
	elif state == State.FAILED and _lobby_id != "":
		# Keep checking after a timeout: a late room connection recovers voice by itself.
		_retry_accum += delta
		if _retry_accum >= 1.0:
			_retry_accum = 0.0
			if _room == "":
				_resolve_room()
			else:
				_check_connected()
	_mutex.lock()
	var pending := _queue
	_queue = []
	var events := _events
	_events = []
	_mutex.unlock()
	for e: Array in events:
		_apply_event(e)
	var now := Time.get_ticks_msec()
	for item: Array in pending:
		var user_id: String = item[0]
		if user_id == _local_user:
			stats.echo_frames += 1
		else:
			stats.frames_received += 1
		var p := _participant(user_id)
		p.frames += 1
		p.last_msec = now
		frames_received.emit(user_id, item[1], item[2])


## Why the channel did not connect, as far as MFT can tell (round 5): the player-facing message.
func _timeout_message() -> String:
	var p := _provider()
	var base := "The voice channel did not connect within %d s" % int(CONNECT_TIMEOUT_SEC)
	if EOSProvider.network_status_text() != "online":
		return base + ": this PC is offline for Epic's services (network %s). Check the internet connection." % EOSProvider.network_status_text()
	match str(p.rtc.get("failure", "")):
		"certificate":
			return CERTIFICATE_MESSAGE
		"connection":
			return base + ": Epic's voice server could not be reached (a firewall, proxy, security program or network blocking secure connections). Epic keeps retrying."
	if _room == "":
		return base + ": EOS gives no voice room for this lobby. Leave and join the lobby again."
	if int(p.rtc.get("before_join", 0)) == 0 and (p.sdk_log == null or p.sdk_log.voice_host == ""):
		return base + ": EOS has not started joining the lobby's voice room. Leave and join the lobby again."
	return base + ". Still waiting for Epic's voice service (details in the diagnostics overlay and the log)."


## A repair the player can start for this transport's failure, or "" (VoiceTransport contract).
func repair_action() -> String:
	return SETUP_ACTION if _provider().certs.needs_repair() else ""


func repair_explanation() -> String:
	return SETUP_TEXT


## Runs the validated repair unchanged (EOSCertificates.repair: Windows' curl.exe on Epic's
## documented URL, then a fresh store check) and words the result for the player.
func run_repair() -> Dictionary:
	return repair_result(await _provider().certs.repair())


## Player-facing result of EOSCertificates.repair: {ok, restart, message, detail}. `detail` keeps
## the technical explanation for the setup dialog's Details (also in F3 and the log).
static func repair_result(r: Dictionary) -> Dictionary:
	var ok := bool(r.get("ok", false))
	return {ok = ok, restart = ok, message = READY_TEXT if ok else FAILED_TEXT,
		detail = "%s

The diagnostics overlay (Voice certificates) and the log have the technical details." % str(r.get("message", ""))}


## Before joining: whether this PC can probably reach the voice service ({} when not checked).
func readiness_check() -> Dictionary:
	var certs := _provider().certs
	var s := certs.store if not certs.store.is_empty() else EOSCertificates.read_store()
	return {ok = EOSCertificates.store_ok(s), label = "Windows root certificates for Epic's voice service (%s)" % EOSCertificates.store_text(s),
		detail = "none of them is present: voice will probably fail; use Enable Voice Chat"}


func _check_connected() -> void:
	if _room == "":
		return
	var q := _query_room()
	if q.connected:
		_on_connected()
	elif q.connected_result != "Success":
		last_error = "connected query %s" % q.connected_result


func _on_connected() -> void:
	if state == State.CONNECTED or _room == "":
		return
	_register()
	_set_state(State.CONNECTED, "Connected to the voice channel%s." % (" (echo test: your own voice comes back)" if echo else ""))


func _on_room_connection(data: Dictionary) -> void:
	if _lobby_id == "" or str(data.get("lobby_id", "")) != _lobby_id:
		return
	if bool(data.get("is_connected", false)):
		if _room == "":
			_resolve_room()
		_on_connected()
	elif state != State.OFF:
		var reason := EOS.result_str(int(data.get("disconnect_reason", 0)))
		last_error = "room disconnected (%s)" % reason
		_set_state(State.CONNECTING, "Voice channel interrupted (%s); reconnecting." % reason)
		_connect_deadline = Time.get_ticks_msec() + int(CONNECT_TIMEOUT_SEC * 1000.0)


## Registers the room's audio and participant notifications for the connected room. Called on
## every (re)connection; any earlier registration is removed first, so audio is never delivered
## twice.
func _register() -> void:
	_unregister()
	var render := EOS.RTCAudio.AddNotifyAudioBeforeRenderOptions.new()
	render.local_user_id = _local_user
	render.room_name = _room
	render.unmixed_audio = true
	_render_id = EOS.RTCAudio.RTCAudioInterface.add_notify_audio_before_render(render)
	var status := EOS.RTC.AddNotifyParticipantStatusChangedOptions.new()
	status.local_user_id = _local_user
	status.room_name = _room
	_status_id = EOS.RTC.RTCInterface.add_notify_participant_status_changed(status)
	var updated := EOS.RTCAudio.AddNotifyParticipantUpdatedOptions.new()
	updated.local_user_id = _local_user
	updated.room_name = _room
	_updated_id = EOS.RTCAudio.RTCAudioInterface.add_notify_participant_updated(updated)
	stats.registrations += 1
	if _render_id <= 0:
		last_error = "receive notification refused by EOS"
		AppLog.warn("voice", "EOS refused the voice receive notification (id %d): incoming voice cannot play." % _render_id)
	AppLog.info("voice", "Voice room notifications registered (receive %s, participants %s, audio %s)." % [
		"ok" if _render_id > 0 else "FAILED", "ok" if _status_id > 0 else "failed", "ok" if _updated_id > 0 else "failed"])


func _unregister() -> void:
	if _render_id > 0:
		EOS.RTCAudio.RTCAudioInterface.remove_notify_audio_before_render(_render_id)
	if _status_id > 0:
		EOS.RTC.RTCInterface.remove_notify_participant_status_changed(_status_id)
	if _updated_id > 0:
		EOS.RTCAudio.RTCAudioInterface.remove_notify_participant_updated(_updated_id)
	_render_id = -1
	_status_id = -1
	_updated_id = -1


## Possibly called on an EOS audio thread: copy, count and queue only.
func _on_before_render(data: Dictionary) -> void:
	# B06 O-03: the room, user and echo flag are copied under the mutex (written on the main thread).
	_mutex.lock()
	_raw.callbacks += 1
	var room := _room
	var local_user := _local_user
	var echo_on := echo
	_mutex.unlock()
	var buffer: Variant = data.get("buffer")
	if typeof(buffer) != TYPE_DICTIONARY:
		_count(&"bad_buffer")
		return
	if str(data.get("room_name", "")) != room:
		_count(&"foreign_room")
		return
	var participant := str(data.get("participant_id", ""))
	if participant == "":
		_count(&"unknown")
		return
	if participant == local_user:
		_count(&"own")
		if not echo_on:
			return
	var frames := PackedInt32Array(buffer.get("frames", []))
	var channels := int(buffer.get("channels", 1))
	if channels > 1:
		var mono := PackedInt32Array()
		mono.resize(frames.size() / channels)
		for i in mono.size():
			mono[i] = frames[i * channels]
		frames = mono
	_mutex.lock()
	if _queue.size() < MAX_QUEUE:
		_queue.append([participant, frames, int(buffer.get("sample_rate", 48000))])
	else:
		_raw.overflow += 1
	_mutex.unlock()


func _count(key: StringName) -> void:
	_mutex.lock()
	_raw[key] += 1
	_mutex.unlock()


func _on_participant_status(data: Dictionary) -> void:
	if str(data.get("room_name", "")) != _room or _room == "":
		return
	_mutex.lock()
	_events.append([&"status", str(data.get("participant_id", "")), int(data.get("participant_status", -1))])
	_mutex.unlock()


func _on_participant_updated(data: Dictionary) -> void:
	if str(data.get("room_name", "")) != _room or _room == "":
		return
	_mutex.lock()
	_events.append([&"audio", str(data.get("participant_id", "")), int(data.get("audio_status", -1)), bool(data.get("speaking", false))])
	_mutex.unlock()


func _apply_event(e: Array) -> void:
	var user_id: String = e[1]
	if user_id == "":
		return
	var p := _participant(user_id)
	if e[0] == &"status":
		var joined := int(e[2]) == EOS.RTC.ParticipantStatus.Joined
		if p.in_room != joined:
			AppLog.info("voice", "Voice room participant %s %s." % [_short(user_id), "joined" if joined else "left"])
		p.in_room = joined
	else:
		if p.audio_status != int(e[2]):
			AppLog.info("voice", "Voice room participant %s audio status: %s." % [_short(user_id), _audio_status_text(int(e[2]))])
		p.audio_status = int(e[2])
		p.speaking = bool(e[3])
		p.in_room = true


func _participant(user_id: String) -> Dictionary:
	if not participants.has(user_id):
		participants[user_id] = {in_room = false, audio_status = -1, speaking = false, frames = 0, last_msec = 0}
	return participants[user_id]


## Remote participants EOS reports in the room (the local player excluded), or -1 if unknown.
func participant_count() -> int:
	if state != State.CONNECTED:
		return -1
	var n := 0
	for user_id: String in participants:
		if user_id != _local_user and participants[user_id].in_room:
			n += 1
	return n


func diagnostics_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	_mutex.lock()
	var raw := _raw.duplicate()
	_mutex.unlock()
	var count := participant_count()
	lines.append("EOS voice room: %s · receive %s · others in room %s · audio callbacks %d (own %d, other room %d, invalid %d, overflow %d)%s" % [
		"connected" if state == State.CONNECTED else State.keys()[state].to_lower(),
		"registered" if _render_id > 0 else ("REFUSED" if stats.registrations > 0 else "not registered"),
		str(count) if count >= 0 else "?", raw.callbacks, raw.own, raw.foreign_room,
		raw.bad_buffer + raw.unknown, raw.overflow, " · ECHO TEST" if echo else ""])
	lines.append(_provider().rtc_summary())
	lines.append(_provider().certs.summary())
	var sdk := _provider().sdk_log
	if sdk and sdk.voice_problem != "":
		lines.append("EOS SDK (most important voice/lobby problem): %s" % sdk.voice_problem)
	if last_error != "":
		lines.append("EOS voice error: %s" % last_error)
	return lines


func participant_summary(user_id: String) -> String:
	if not participants.has(user_id):
		return "EOS: not seen in the voice room"
	var p: Dictionary = participants[user_id]
	return "EOS: %s, audio %s%s, rx %d (%s)" % ["in room" if p.in_room else "not in room",
		_audio_status_text(p.audio_status), ", speaking" if p.speaking else "", p.frames,
		"%.1f s ago" % ((Time.get_ticks_msec() - p.last_msec) / 1000.0) if p.last_msec > 0 else "never"]


static func _audio_status_text(status: int) -> String:
	match status:
		0: return "unsupported"
		1: return "enabled"
		2: return "disabled"
		3: return "disabled by the host"
		4: return "not listening"
	return "unknown"


## Last 4 characters of an id: enough to tell participants apart in diagnostics.
static func _short(user_id: String) -> String:
	return "…" + user_id.right(4)

