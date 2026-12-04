extends Node
## Autoload "Voice": voice communication orchestrator (docs/features/communication.md).
## Separation: MicCapture (device, gain, level) → VoiceActivity / push-to-talk / device hold
## decide transmission → VoiceTransport (provider voice channel) carries audio → VoiceSpeaker /
## VoiceTap render each remote speaker (global in the lobby, spatial in a match, device routes)
## → Acoustics (positional obstruction). Speaking intensity and routes travel as small host-
## validated P2P metadata; the host turns them into voice noise events (GameNoise).
## Nothing here knows about the player controller beyond reading character head positions.
## Disable all voice with communication/voice_enabled = false (text chat is independent).

signal changed  ## local mode, consent, microphone, transmission or channel state changed
signal speaking_changed(user_id: String, speaking: bool)
signal local_chunk(raw: PackedVector2Array, level_db: float)  ## local microphone (recorder, meters)
signal calibration_finished(ok: bool, message: String)

enum Mode { VOICE_ACTIVATION, PUSH_TO_TALK, OFF }
const MODE_LABELS: PackedStringArray = ["Voice activation", "Push-to-talk", "Microphone off"]
const SECTION := "voice"
const PLAYER_SECTION := "voice_players"
const SESSION_STATES := [Session.State.LOBBY, Session.State.STARTING, Session.State.LOADING, Session.State.ACTIVE]
const NOISE_INTERVAL_MS := 250
const CALIBRATION_SEC := 3.0

var config: VoiceConfig
var mic: MicCapture
var transport: VoiceTransport
var activity := VoiceActivity.new()
var intensity: SpeakingIntensity
## True while microphone audio is being sent.
var transmitting := false
## Smoothed local speaking intensity 0..1 (whisper .. shout).
var local_intensity := 0.0
## Route of the current transmission: "" = direct (lobby/proximity), else a device net_id.
var tx_route := ""
## Settings microphone test running (transmission blocked) and its local loopback.
var mic_test := false
var test_monitor := false
var calibrating := false
## user_id -> VoiceSpeaker (remote players only).
var speakers: Dictionary = {}
## user_id -> {intensity, route, msec}: host-validated speaking metadata of remote speakers.
var remote: Dictionary = {}
const STATS_LOG_SEC := 10.0
var _stats_log_accum := 0.0
var _last_stats_key := ""
var stats := {meta_sent = 0, meta_received = 0, meta_rejected = 0, noise_events = 0, frames_unknown_sender = 0,
	frames_with_sound = 0, frames_sent_with_sound = 0}
## Transmission gate of the last microphone chunk (voice activation above threshold, push-to-talk
## held or a device hold), whether or not the channel allowed sending. Diagnostics.
var gate_open := false
## A received frame whose int16 peak exceeds this (about -50 dBFS) counts as "with sound": EOS keeps
## delivering frames (silence) for room participants who are not talking, so the frame count alone
## does not prove that speech arrived (round 3, BUG-001).
const SOUND_PEAK := 100
## user_id -> [received frames with sound, msec of the last one]. Diagnostics only (never audio).
var _rx_sound: Dictionary = {}

var _preroll: Array[PackedInt32Array] = []
var _ptt_armed := false
var _meta_accum := 0.0
var _relay_accum := 0.0
var _monitor: AudioStreamPlayer
var _monitor_playback: AudioStreamGeneratorPlayback
var _suppress: Dictionary = {}  # reason -> true (e.g. &"recording")
var _device_hold: Node = null
var _calibration_levels := PackedFloat32Array()
var _calibration_left := 0.0
var _prefs_cache: Dictionary = {}
var _noise_msec: Dictionary = {}
var _last_speaking: Dictionary = {}
var _last_chunk_msec := 0


func _ready() -> void:
	config = VoiceConfig.load_default()
	intensity = SpeakingIntensity.new(config)
	intensity.calibration_db = float(Settings.get_value(SECTION, "calibration_db", 0.0))
	activity.configure(config, threshold_db())
	mic = MicCapture.new()
	mic.name = "Mic"
	add_child(mic)
	mic.gain_db = gain_db()
	mic.set_input_device(str(Settings.get_value(SECTION, "input_device", MicCapture.DEFAULT_DEVICE)))
	mic.chunk_captured.connect(_on_chunk)
	mic.status_changed.connect(func(_s: MicCapture.Status, _m: String) -> void: changed.emit())
	_apply_saved_ptt()
	if Product.voice_enabled() and Online.provider != null:
		transport = Online.provider.create_voice_transport()
	if transport != null:
		transport.name = "Transport"
		add_child(transport)
		transport.frames_received.connect(_on_frames)
		transport.state_changed.connect(func(_s: VoiceTransport.State, _m: String) -> void:
			_update_capture()
			changed.emit())
	Session.state_changed.connect(_on_session_state)
	Session.roster_changed.connect(_on_roster)
	Session.recovery.phase_changed.connect(func(_phase: RecoveryState.Phase, _previous: RecoveryState.Phase) -> void:
		if Session.is_frozen():
			end_device_hold(null)  # device routes need a live host; talk again after recovery
		changed.emit())


# --- Preferences ------------------------------------------------------------------------------

func available() -> bool:
	return transport != null


## "" (not asked yet), "granted" or "declined". No microphone audio is sent before "granted".
func consent() -> String:
	return str(Settings.get_value(SECTION, "consent", ""))


func set_consent(granted: bool) -> void:
	Settings.set_value(SECTION, "consent", "granted" if granted else "declined")
	AppLog.info("voice", "Microphone notice: %s." % ("accepted" if granted else "declined"))
	_update_capture()
	changed.emit()


func mode() -> Mode:
	return clampi(int(Settings.get_value(SECTION, "mode", Mode.VOICE_ACTIVATION)), 0, 2) as Mode


## Mode actually in force: OFF until the microphone notice was accepted.
func effective_mode() -> Mode:
	return mode() if consent() == "granted" else Mode.OFF


## Choosing a transmitting mode in Settings counts as accepting the microphone notice.
func set_mode(value: Mode) -> void:
	Settings.set_value(SECTION, "mode", int(value))
	if value != Mode.OFF and consent() != "granted":
		set_consent(true)
	_release_transmission()
	_update_capture()
	changed.emit()


func gain_db() -> float:
	return clampf(float(Settings.get_value(SECTION, "gain_db", config.default_gain_db)), config.gain_min_db, config.gain_max_db)


func set_gain_db(value: float) -> void:
	value = clampf(value, config.gain_min_db, config.gain_max_db)
	Settings.set_value(SECTION, "gain_db", value)
	mic.gain_db = value


func threshold_db() -> float:
	return clampf(float(Settings.get_value(SECTION, "threshold_db", config.default_threshold_db)), config.threshold_min_db, config.threshold_max_db)


func set_threshold_db(value: float) -> void:
	value = clampf(value, config.threshold_min_db, config.threshold_max_db)
	Settings.set_value(SECTION, "threshold_db", value)
	activity.threshold_db = value


func set_input_device(device: String) -> void:
	Settings.set_value(SECTION, "input_device", device)
	mic.set_input_device(device)
	if mic.is_running():  # reopen on the new device
		var users := [&"session", &"test", &"recorder", &"calibration"].filter(func(u: StringName) -> bool: return mic.is_requested(u))
		for u: StringName in users:
			mic.request(u, false)
		for u: StringName in users:
			mic.request(u, true)
	changed.emit()


## Push-to-talk binding: an InputEventKey (physical) or InputEventMouseButton; saved per profile.
func set_ptt_event(event: InputEvent) -> void:
	var saved := {}
	if event is InputEventKey:
		var key := InputEventKey.new()
		key.physical_keycode = (event as InputEventKey).physical_keycode if (event as InputEventKey).physical_keycode != 0 else (event as InputEventKey).keycode
		event = key
		saved = {kind = "key", code = key.physical_keycode}
	elif event is InputEventMouseButton:
		var button := InputEventMouseButton.new()
		button.button_index = (event as InputEventMouseButton).button_index
		event = button
		saved = {kind = "mouse", code = button.button_index}
	else:
		return
	InputMap.action_erase_events(&"push_to_talk")
	InputMap.action_add_event(&"push_to_talk", event)
	Settings.set_value("controls", "push_to_talk", saved)
	changed.emit()


func _apply_saved_ptt() -> void:
	var saved: Variant = Settings.get_value("controls", "push_to_talk", {})
	if typeof(saved) != TYPE_DICTIONARY or saved.is_empty():
		return
	var event: InputEvent
	if saved.get("kind") == "key":
		var key := InputEventKey.new()
		key.physical_keycode = int(saved.get("code", KEY_T)) as Key
		event = key
	elif saved.get("kind") == "mouse":
		var button := InputEventMouseButton.new()
		button.button_index = int(saved.get("code", MOUSE_BUTTON_XBUTTON1)) as MouseButton
		event = button
	if event:
		InputMap.action_erase_events(&"push_to_talk")
		InputMap.action_add_event(&"push_to_talk", event)


## Local listening preferences per stable identity: {volume (0..2), muted}. Never sent anywhere
## and never affect gameplay noise.
func player_prefs(user_id: String) -> Dictionary:
	if not _prefs_cache.has(user_id):
		var saved: Variant = Settings.get_value(PLAYER_SECTION, user_id, [])
		var prefs := {volume = 1.0, muted = false}
		if typeof(saved) == TYPE_ARRAY and saved.size() >= 2:
			prefs.volume = clampf(float(saved[0]), 0.0, 2.0)
			prefs.muted = bool(saved[1])
		_prefs_cache[user_id] = prefs
	return _prefs_cache[user_id]


func set_player_volume(user_id: String, volume: float) -> void:
	var prefs := player_prefs(user_id)
	prefs.volume = clampf(volume, 0.0, 2.0)
	Settings.set_value(PLAYER_SECTION, user_id, [prefs.volume, prefs.muted])


func set_player_muted(user_id: String, muted: bool) -> void:
	var prefs := player_prefs(user_id)
	prefs.muted = muted
	Settings.set_value(PLAYER_SECTION, user_id, [prefs.volume, prefs.muted])
	if transport:
		transport.set_receiving(user_id, not muted)
	AppLog.info("voice", "Local mute %s for a player." % ("on" if muted else "off"))
	changed.emit()


# --- Queries ----------------------------------------------------------------------------------

func is_admin_muted(user_id: String) -> bool:
	return bool(Session.roster.get(user_id, {}).get("muted", false))


func is_speaking(user_id: String) -> bool:
	if user_id == Session.local_user_id():
		return transmitting
	var now := Time.get_ticks_msec()
	var meta: Dictionary = remote.get(user_id, {})
	if not meta.is_empty() and now - int(meta.msec) < config.speaker_timeout_ms:
		return true
	var speaker: VoiceSpeaker = speakers.get(user_id)
	return speaker != null and speaker.audio_active(now)


## Short status for HUD/UI: why the local microphone does or does not transmit.
func local_status() -> String:
	if not Product.voice_enabled():
		return "Voice chat disabled"
	if transport == null:
		return "Voice unavailable"
	if is_admin_muted(Session.local_user_id()):
		return "Muted by the host"
	if consent() != "granted" or mode() == Mode.OFF:
		return "Microphone off"
	if mic.status == MicCapture.Status.NO_SIGNAL:
		return "Microphone problem"
	if mic.status == MicCapture.Status.SILENT:
		return "Microphone silent (muted?)"
	if not _suppress.is_empty():
		return "Not transmitting (%s)" % ("microphone test" if _suppress.has(&"test") or _suppress.has(&"calibration") else "recording")
	if transmitting:
		return "Transmitting" if tx_route == "" else "Transmitting (device)"
	return MODE_LABELS[mode()]


## What actually leaves for the network right now (round 2, correction 02). Always starts with
## "Transmitting" or "Not transmitting" and the reason. The microphone input level, the local test,
## calibration and the recorder never count as transmission (they work in every mode and block
## sending while they run).
func transmission_status() -> String:
	if not Product.voice_enabled():
		return "Not transmitting (voice chat disabled)"
	if transmitting:
		return "Transmitting to the session" if tx_route == "" else "Transmitting through a device"
	if transport == null:
		return "Not transmitting (voice unavailable)"
	if not (Session.state in SESSION_STATES):
		return "Not transmitting (not in a session)"
	if is_admin_muted(Session.local_user_id()):
		return "Not transmitting (muted by the host)"
	if effective_mode() == Mode.OFF:
		return "Not transmitting (microphone off)"
	if _suppress.has(&"test") or _suppress.has(&"calibration"):
		return "Not transmitting (microphone test or calibration running)"
	if _suppress.has(&"recording"):
		return "Not transmitting (recording)"
	if not transport.is_connected_to_channel():
		return "Not transmitting (voice channel not connected)"
	if effective_mode() == Mode.PUSH_TO_TALK:
		var blocked := App.instance.voice_keys_block_reason() if App.instance else ""
		if blocked != "":
			return "Not transmitting (push-to-talk paused: %s)" % blocked
		return "Not transmitting (hold %s to talk)" % ptt_key_text()
	return "Not transmitting (speak above the activation threshold)"


## Display text of the push-to-talk binding (key in the current layout, or mouse button).
func ptt_key_text() -> String:
	for event in InputMap.action_get_events(&"push_to_talk"):
		if event is InputEventKey:
			return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical((event as InputEventKey).physical_keycode))
		if event is InputEventMouseButton:
			return "Mouse button %d" % (event as InputEventMouseButton).button_index
	return "the push-to-talk key (not set)"


func channel_status() -> String:
	if transport == null:
		return "unavailable"
	return "%s: %s%s" % [transport.transport_name(), VoiceTransport.State.keys()[transport.state].to_lower(), " (echo test)" if transport.echo_enabled() else ""]


# --- Session lifecycle --------------------------------------------------------------------------

func _on_session_state(state: Session.State) -> void:
	if state in SESSION_STATES and transport and transport.state == VoiceTransport.State.OFF:
		transport.start()  # lobby, or a late join straight into the match
	if not (state in SESSION_STATES):
		_end_session()
	if state != Session.State.ACTIVE:
		end_device_hold(null)
	_update_capture()
	changed.emit()


## Recovery: this PC rejoined the lobby (EOS: new voice room membership); restarts the channel.
## The certificate repair and its checks are untouched (communication.md).
func restart_transport() -> void:
	if transport == null:
		return
	if transport.state != VoiceTransport.State.OFF:
		transport.stop()
	if Session.state in SESSION_STATES:
		transport.start()


func _end_session() -> void:
	if transport and transport.state != VoiceTransport.State.OFF:
		transport.stop()
	_release_transmission()
	for speaker: VoiceSpeaker in speakers.values():
		speaker.queue_free()
	speakers.clear()
	remote.clear()
	_rx_sound.clear()
	_suppress.erase(&"recording")
	_device_hold = null
	tx_route = ""
	_noise_msec.clear()


func _on_roster() -> void:
	for user_id: String in speakers.keys():
		if not Session.roster.has(user_id):
			(speakers[user_id] as VoiceSpeaker).queue_free()
			speakers.erase(user_id)
			remote.erase(user_id)
	_update_capture()


func _update_capture() -> void:
	var wanted := transport != null and Session.state in SESSION_STATES and effective_mode() != Mode.OFF \
			and not is_admin_muted(Session.local_user_id())
	mic.request(&"session", wanted)
	if not wanted:
		_release_transmission()


func _release_transmission() -> void:
	_ptt_armed = false
	activity.reset()
	_preroll.clear()
	if transmitting:
		_stop_transmit()


# --- Transmission -------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"push_to_talk") and not event.is_echo() and ptt_keys_allowed():
		_ptt_armed = true


## Push-to-talk listens only when no text field, dialog, settings or escape menu has the input
## and the window has focus; any of those releases a held key (no stuck transmission).
func ptt_keys_allowed() -> bool:
	return App.instance != null and App.instance.voice_keys_allowed()


func _ptt_held() -> bool:
	if not Input.is_action_pressed(&"push_to_talk") or not ptt_keys_allowed():
		_ptt_armed = false
	return _ptt_armed


func _can_send() -> bool:
	return transport != null and transport.is_connected_to_channel() and Session.state in SESSION_STATES \
			and effective_mode() != Mode.OFF and not is_admin_muted(Session.local_user_id()) \
			and _suppress.is_empty() and mic.is_requested(&"session")


func _on_chunk(frames: PackedInt32Array, raw: PackedVector2Array, level_db: float) -> void:
	_last_chunk_msec = Time.get_ticks_msec()
	var vad := activity.process(level_db, 10.0)
	local_intensity = intensity.update(level_db, level_db >= activity.effective_threshold(), 0.01)
	if test_monitor:
		_monitor_push(raw)
	if calibrating:
		_calibration_step(level_db)
	local_chunk.emit(raw, level_db)
	var current := effective_mode()
	var want := _device_hold != null or (current == Mode.VOICE_ACTIVATION and vad) \
			or (current == Mode.PUSH_TO_TALK and _ptt_held())
	gate_open = want
	if want and _can_send():
		if not transmitting:
			_start_transmit(current == Mode.VOICE_ACTIVATION and _device_hold == null)
		_send(frames, mic.last_peak)
	elif transmitting:
		_stop_transmit()
	_preroll.append(frames)
	while _preroll.size() > maxi(0, config.preroll_ms / 10):
		_preroll.remove_at(0)


## Sends one frame and counts it when it carries sound (peak < 0: measure it here).
func _send(frames: PackedInt32Array, peak: int) -> void:
	var before: int = transport.stats.frames_sent
	transport.send_frames(frames, mic.sample_rate)
	if transport.stats.frames_sent == before:
		return
	if peak < 0:
		peak = 0
		for v in frames:
			peak = maxi(peak, absi(v))
	if peak > SOUND_PEAK:
		stats.frames_sent_with_sound += 1


func _start_transmit(with_preroll: bool) -> void:
	transmitting = true
	if with_preroll:
		for f in _preroll:
			_send(f, -1)
	_meta_accum = 1.0
	speaking_changed.emit(Session.local_user_id(), true)
	changed.emit()


func _stop_transmit() -> void:
	transmitting = false
	if Session.is_host:
		_host_end(Session.local_user_id())
	elif Session.is_in_session() and Session.link_up():
		_rpc_meta_end.rpc_id(1)
	speaking_changed.emit(Session.local_user_id(), false)
	changed.emit()


## Blocks or unblocks outgoing voice for a local reason (e.g. &"recording" at the recorder).
func set_suppressed(reason: StringName, on: bool) -> void:
	if on:
		_suppress[reason] = true
	else:
		_suppress.erase(reason)
	if on and transmitting:
		_stop_transmit()
	changed.emit()


# --- Device holds (intercoms, radios; communication.md "Remote voice routing") -----------------

## Called by a VoiceDevice while the local player holds its use key. The host validates and
## grants the route (route travels in the metadata); transmission ignores the mode's key.
func begin_device_hold(device: Node) -> void:
	_device_hold = device
	tx_route = str(device.get("net_id")) if device else ""
	changed.emit()


func end_device_hold(device: Node) -> void:
	if device != null and device != _device_hold:
		return
	_device_hold = null
	tx_route = ""
	changed.emit()


func device_hold() -> Node:
	return _device_hold


# --- Metadata (speaking intensity and route; host validated) -----------------------------------

## Stops a transmission whose microphone stopped delivering audio (device lost): no stuck
## speaking indicator or open route.
const CHUNK_WATCHDOG_MS := 300


func _process(delta: float) -> void:
	if transmitting and Time.get_ticks_msec() - _last_chunk_msec > CHUNK_WATCHDOG_MS:
		_release_transmission()
	if transmitting:
		_meta_accum += delta
		if _meta_accum >= 1.0 / config.metadata_rate_hz:
			_meta_accum = 0.0
			var byte := clampi(roundi(local_intensity * 255.0), 0, 255)
			var route := _route_index(tx_route)
			stats.meta_sent += 1
			if Session.is_host:
				_host_meta(Session.local_user_id(), byte, route)
			elif Session.link_up():
				_rpc_meta.rpc_id(1, byte, route)
	if Session.is_host and Session.is_in_session():
		_relay_accum += delta
		if _relay_accum >= 1.0 / config.metadata_rate_hz:
			_relay_accum = 0.0
			_relay_meta()
	_update_speaking()
	_update_playback(delta)
	if transport != null and transport.state != VoiceTransport.State.OFF:
		_stats_log_accum += delta
		if _stats_log_accum >= STATS_LOG_SEC:
			_stats_log_accum = 0.0
			_log_stats()
	if _calibration_left > 0.0:
		_calibration_left -= delta
		if _calibration_left <= 0.0:
			_finish_calibration()


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_meta(byte: Variant, route: Variant) -> void:
	if Session.is_host:
		var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
		if user_id != "":
			_host_meta(user_id, int(byte), int(route))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_meta_end() -> void:
	if Session.is_host:
		var user_id := Session.user_for_peer(multiplayer.get_remote_sender_id())
		if user_id != "":
			_host_end(user_id)


func _host_meta(user_id: String, byte: int, route: int) -> void:
	if not Session.roster.has(user_id) or is_admin_muted(user_id):
		stats.meta_rejected += 1
		return
	var value := clampf(float(byte) / 255.0, 0.0, 1.0)
	var route_key := _host_validate_route(user_id, route)
	stats.meta_received += 1
	remote[user_id] = {intensity = value, route = route_key, msec = Time.get_ticks_msec()} if user_id != Session.local_user_id() else {}
	if user_id == Session.local_user_id():
		remote.erase(user_id)
	_emit_voice_noise(user_id, value, route_key)


func _host_end(user_id: String) -> void:
	remote.erase(user_id)
	var entry: Dictionary = Session.roster.get(user_id, {})
	if not entry.is_empty() and Session.is_in_session() and Session.link_up():
		_rpc_meta_ended.rpc(int(entry.order))


@rpc("authority", "call_remote", "reliable")
func _rpc_meta_ended(order: int) -> void:
	var user_id := _user_for_order(order)
	if user_id != "":
		remote.erase(user_id)


## Host → clients: [order u8, intensity u8, route u16] per transmitting speaker (host included).
func _relay_meta() -> void:
	var now := Time.get_ticks_msec()
	var packet := PackedByteArray()
	var add := func(user_id: String, byte: int, route: int) -> void:
		var entry: Dictionary = Session.roster.get(user_id, {})
		if entry.is_empty():
			return
		var at := packet.size()
		packet.resize(at + 4)
		packet.encode_u8(at, int(entry.order) & 0xFF)
		packet.encode_u8(at + 1, byte)
		packet.encode_u16(at + 2, route)
	for user_id: String in remote.keys():
		var meta: Dictionary = remote[user_id]
		if now - int(meta.msec) > config.speaker_timeout_ms:
			continue
		add.call(user_id, roundi(float(meta.intensity) * 255.0), _route_index(str(meta.route)))
	if transmitting:
		add.call(Session.local_user_id(), roundi(local_intensity * 255.0), _route_index(tx_route))
	if not packet.is_empty() and Session.link_up():
		_rpc_metas.rpc(packet)


@rpc("authority", "call_remote", "unreliable")
func _rpc_metas(packet: PackedByteArray) -> void:
	var now := Time.get_ticks_msec()
	var i := 0
	while i + 4 <= packet.size():
		var user_id := _user_for_order(packet.decode_u8(i))
		if user_id != "" and user_id != Session.local_user_id():
			remote[user_id] = {intensity = clampf(packet.decode_u8(i + 1) / 255.0, 0.0, 1.0),
				route = _route_key(packet.decode_u16(i + 2)), msec = now}
		i += 4


func _user_for_order(order: int) -> String:
	for entry: Dictionary in Session.roster.values():
		if int(entry.order) & 0xFF == order:
			return entry.user_id
	return ""


## Route index on the wire: 0 = direct, n = device entity index + 1 (WorldSync.entities).
func _route_index(route_key: String) -> int:
	if route_key == "":
		return 0
	for i in WorldSync.entities.size():
		var entity := WorldSync.entities[i]
		if is_instance_valid(entity) and str(entity.get("net_id")) == route_key:
			return i + 1
	return 0


func _route_key(index: int) -> String:
	if index <= 0 or index > WorldSync.entities.size():
		return ""
	var entity := WorldSync.entities[index - 1]
	return str(entity.get("net_id")) if is_instance_valid(entity) and entity.has_method("can_transmit") else ""


## Host: a device route is accepted only while that device has granted the hold to this player.
func _host_validate_route(user_id: String, route: int) -> String:
	var key := _route_key(route)
	if key == "":
		return ""
	var entity := WorldSync.entities[route - 1]
	return key if entity.call("is_held_by", user_id) else ""


# --- Gameplay noise (host only, communication.md "Voice noise events") -------------------------

func _emit_voice_noise(user_id: String, value: float, route_key: String) -> void:
	if Session.state != Session.State.ACTIVE:
		return
	var now := Time.get_ticks_msec()
	if now - int(_noise_msec.get(user_id, -100000)) < NOISE_INTERVAL_MS:
		return
	_noise_msec[user_id] = now
	var character: PlayerCharacter = WorldSync.players.get(user_id)
	if character == null:
		return
	var hearing := SpeakingIntensity.range_for(value, config)
	stats.noise_events += 1
	GameNoise.emit_event(character.head.global_position, user_id, &"voice", value, hearing,
		{channel = &"proximity" if route_key == "" else &"device", device = route_key})
	if route_key != "":
		for device in _receivers_of(route_key):
			var r: float = device.call("hearing_range", hearing)
			GameNoise.emit_event(device.call("speaker_position"), user_id, &"voice_device", value, r,
				{channel = &"device", device = str(device.get("net_id")), source_device = route_key})


# --- Playback -----------------------------------------------------------------------------------

func _on_frames(user_id: String, frames: PackedInt32Array, rate: int) -> void:
	if not Session.roster.has(user_id):
		stats.frames_unknown_sender += 1
		return
	if user_id == Session.local_user_id() and not transport.echo_enabled():
		return
	_count_sound(user_id, frames)
	if player_prefs(user_id).muted:
		transport.set_receiving(user_id, false)
		return
	if is_admin_muted(user_id):
		return
	var speaker: VoiceSpeaker = speakers.get(user_id)
	if speaker == null:
		speaker = VoiceSpeaker.new()
		speaker.user_id = user_id
		speaker.name = "Speaker_%d" % int(Session.roster[user_id].order)
		add_child(speaker)
		speakers[user_id] = speaker
	speaker.push(frames, rate, config.playback_max_latency_ms / 1000.0)


func _count_sound(user_id: String, frames: PackedInt32Array) -> void:
	var loud := false
	for v in frames:
		if absi(v) > SOUND_PEAK:
			loud = true
			break
	if not loud:
		return
	stats.frames_with_sound += 1
	var entry: Array = _rx_sound.get(user_id, [0, 0])
	entry[0] += 1
	entry[1] = Time.get_ticks_msec()
	_rx_sound[user_id] = entry


## Received frames with sound from user_id since the session started.
func frames_with_sound(user_id: String) -> int:
	return int(_rx_sound.get(user_id, [0, 0])[0])


func _update_playback(delta: float) -> void:
	if speakers.is_empty():
		return
	var spatial := Session.state == Session.State.ACTIVE and WorldSync.local_player() != null
	var listener := _listener_position()
	var global := not spatial  # lobby (and any non-match state): global voice
	for user_id: String in speakers:
		var speaker: VoiceSpeaker = speakers[user_id]
		var prefs := player_prefs(user_id)
		var volume: float = 0.0 if prefs.muted or is_admin_muted(user_id) else float(prefs.volume)
		var meta: Dictionary = remote.get(user_id, {})
		var route := str(meta.get("route", ""))
		if global:
			speaker.ensure_tap(VoiceTap.Kind.GLOBAL, null).target_gain = volume
			for tap in speaker.taps:
				if tap.kind != VoiceTap.Kind.GLOBAL:
					tap.target_gain = 0.0
		else:
			var g := speaker.tap(VoiceTap.Kind.GLOBAL)
			if g:
				g.target_gain = 0.0
			_update_spatial(speaker, volume, meta, route, listener)
		for tap in speaker.taps:
			tap.update(delta, config.gain_smoothing_sec)


func _update_spatial(speaker: VoiceSpeaker, volume: float, meta: Dictionary, route: String, listener: Vector3) -> void:
	var character: PlayerCharacter = WorldSync.players.get(speaker.user_id)
	var value := float(meta.get("intensity", 0.5))
	var hearing := SpeakingIntensity.range_for(value, config)
	# Direct voice at the speaker's head, and remote device speakers for a device route. When
	# both reach this listener, only the louder route plays (no duplicated voice, no echo).
	var direct := speaker.ensure_tap(VoiceTap.Kind.DIRECT, config.natural_profile)
	var best_gain := 0.0
	var best: VoiceTap = null
	# Distance culling: every acoustic route is at least the straight distance long and the voice
	# is silent beyond its hearing range, so out-of-range speakers cost no ray or portal search.
	if character != null:
		best = direct
		var head := character.head.global_position
		if volume > 0.0 and head.distance_to(listener) < hearing:
			if direct.acoustic_key == "":
				direct.acoustic_key = "v:" + speaker.user_id
			var result := Acoustics.evaluate_cached(direct.acoustic_key, head, listener)
			direct.set_position(result.position)
			direct.cutoff_hz = result.cutoff_hz
			best_gain = volume * float(result.gain) * SpeakingIntensity.distance_gain(float(result.distance), hearing, config)
	var routed: Array[VoiceTap] = []
	if route != "":
		for device in _receivers_of(route):
			var key := str(device.get("net_id"))
			var tap := speaker.ensure_tap(VoiceTap.Kind.DEVICE, device.call("voice_profile"), key)
			routed.append(tap)
			var at: Vector3 = device.call("speaker_position")
			var r: float = device.call("hearing_range", hearing)
			if volume <= 0.0 or at.distance_to(listener) >= r:
				continue
			if tap.acoustic_key == "":
				tap.acoustic_key = "d:%s:%s" % [speaker.user_id, key]
			var result := Acoustics.evaluate_cached(tap.acoustic_key, at, listener)
			tap.set_position(result.position)
			tap.cutoff_hz = result.cutoff_hz
			var g := volume * float(result.gain) * SpeakingIntensity.distance_gain(float(result.distance), r, config) * float(device.get("volume"))
			if g > best_gain:
				best_gain = g
				best = tap
	for tap in speaker.taps:
		if tap.kind == VoiceTap.Kind.GLOBAL:
			continue
		tap.target_gain = best_gain if tap == best else 0.0
	# Drop device taps whose route ended and that faded out (backwards: no copy of the list).
	for i in range(speaker.taps.size() - 1, -1, -1):
		var tap := speaker.taps[i]
		if tap.kind == VoiceTap.Kind.DEVICE and not routed.has(tap) and tap.gain <= 0.0005:
			speaker.remove_tap(tap)


func _receivers_of(route_key: String) -> Array[Node]:
	var out: Array[Node] = []
	for entity in WorldSync.entities:
		if is_instance_valid(entity) and entity.has_method("receives_from") and entity.call("receives_from", route_key):
			out.append(entity)
	return out


func _listener_position() -> Vector3:
	var listener := get_viewport().get_audio_listener_3d()
	if listener != null:
		return listener.global_position
	var camera := get_viewport().get_camera_3d()
	return camera.global_position if camera != null else Vector3.ZERO


func _update_speaking() -> void:
	for entry: Dictionary in Session.roster.values():
		var user_id: String = entry.user_id
		var now_speaking := is_speaking(user_id)
		if bool(_last_speaking.get(user_id, false)) != now_speaking:
			_last_speaking[user_id] = now_speaking
			speaking_changed.emit(user_id, now_speaking)


# --- Local microphone test and calibration -----------------------------------------------------

## Local microphone test (settings): opens the microphone for the level meter and blocks every
## outgoing transmission while it runs (test audio is never sent). loopback = hear yourself.
func set_mic_test(on: bool, loopback: bool = false) -> void:
	mic_test = on
	mic.request(&"test", on)
	set_suppressed(&"test", on)
	_set_loopback(on and loopback)
	changed.emit()


func _set_loopback(on: bool) -> void:
	if on == test_monitor:
		return
	test_monitor = on
	if on:
		if _monitor == null:
			_monitor = AudioStreamPlayer.new()
			_monitor.bus = "Voice"
			add_child(_monitor)
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = maxi(8000, mic.sample_rate)
		gen.buffer_length = 0.3
		_monitor.stream = gen
		_monitor.play()
		_monitor_playback = _monitor.get_stream_playback()
	elif _monitor:
		_monitor.stop()
		_monitor.stream = null
		_monitor_playback = null


func _monitor_push(raw: PackedVector2Array) -> void:
	if _monitor_playback == null:
		return
	var g := db_to_linear(mic.gain_db)
	var scaled := raw
	if absf(g - 1.0) > 0.01:
		scaled = raw.duplicate()
		for i in scaled.size():
			scaled[i] *= g
	if _monitor_playback.can_push_buffer(scaled.size()):
		_monitor_playback.push_buffer(scaled)


## Measures 3 s of ordinary speech and stores the calibration offset (bounded by the config).
func start_calibration() -> void:
	if calibrating:
		return
	calibrating = true
	_calibration_levels.clear()
	_calibration_left = CALIBRATION_SEC
	mic.request(&"calibration", true)
	set_suppressed(&"calibration", true)
	changed.emit()


func _calibration_step(level_db: float) -> void:
	if level_db >= activity.effective_threshold():
		_calibration_levels.append(level_db)


func _finish_calibration() -> void:
	calibrating = false
	mic.request(&"calibration", false)
	set_suppressed(&"calibration", false)
	if _calibration_levels.size() < 40:
		calibration_finished.emit(false, "Not enough speech was detected. Speak normally for the whole 3 seconds.")
		changed.emit()
		return
	var levels := _calibration_levels.duplicate()
	levels.sort()
	var median := levels[levels.size() / 2]
	var offset := SpeakingIntensity.calibration_for(median, config)
	intensity.calibration_db = offset
	Settings.set_value(SECTION, "calibration_db", offset)
	calibration_finished.emit(true, "Calibrated: normal speech at %.0f dB (offset %+.0f dB)." % [median, offset])
	changed.emit()


func reset_calibration() -> void:
	intensity.calibration_db = 0.0
	Settings.set_value(SECTION, "calibration_db", 0.0)
	changed.emit()


# --- Diagnostics --------------------------------------------------------------------------------

func diagnostics_text() -> String:
	var speaking := PackedStringArray()
	for entry: Dictionary in Session.roster.values():
		if is_speaking(entry.user_id):
			speaking.append(str(entry.name))
	var activity := ""
	if transmitting:
		activity = " · intensity %.2f, range %.0f m" % [local_intensity, SpeakingIntensity.range_for(local_intensity, config)]
		if is_instance_valid(_device_hold):
			activity += ", via %s" % str(_device_hold.get("display_name"))
	var lines := PackedStringArray()
	lines.append("Voice: %s · %s · gate %s · %s%s" % [channel_status(), MODE_LABELS[effective_mode()], _gate_text(),
		transmission_status(), activity])
	lines.append(mic.diagnostics_line())
	lines.append("Audio output: selected %s · in use %s" % [MicCapture.short_name(Audio.output_device()), MicCapture.short_name(Audio.active_output_device())])
	if transport != null:
		var t: Dictionary = transport.stats
		lines.append("Voice network (%s): sent %d frames (with sound %d, refused %d, channel down %d) · received %d frames (with sound %d)%s · metadata tx/rx %d/%d" % [
			transport.transport_name(), t.frames_sent, stats.frames_sent_with_sound, t.send_errors, t.frames_not_connected,
			t.frames_received, stats.frames_with_sound, " · echo %d" % t.echo_frames if transport.echo_enabled() else "",
			stats.meta_sent, stats.meta_received])
		lines.append_array(transport.diagnostics_lines())
		for entry: Dictionary in _roster_by_order():
			var user_id: String = entry.user_id
			if user_id == Session.local_user_id() and not transport.echo_enabled():
				continue
			var who := "you (echo)" if user_id == Session.local_user_id() else str(entry.name)
			lines.append("  %s …%s: %s · %s · %s" % [who, user_id.right(4), transport.participant_summary(user_id), _sound_summary(user_id), _playback_summary(user_id)])
	lines.append("Voice output: %s · speakers %d, audible routes %d · speaking: %s%s" % [_output_text(), speakers.size(), _route_count(),
		", ".join(speaking) if not speaking.is_empty() else "-", " · unknown senders %d" % stats.frames_unknown_sender if stats.frames_unknown_sender > 0 else ""])
	if transport != null and transport.state == VoiceTransport.State.FAILED:
		lines.append("Voice error: %s" % transport.status_message)
	elif mic.status == MicCapture.Status.NO_SIGNAL or mic.status == MicCapture.Status.SILENT:
		lines.append("Voice problem: %s" % mic.status_message)
	return "
".join(lines)


## Logs one line of voice counters every STATS_LOG_SEC while they change (playtest diagnosis:
## shows whether audio left this PC, reached it and was played). Counts and states only.
func _log_stats() -> void:
	var t: Dictionary = transport.stats
	var parts := PackedStringArray()
	var key := [t.frames_sent, t.send_errors, t.frames_not_connected, t.frames_received, t.echo_frames,
		mic.status, transport.state, effective_mode(), transport.participant_count(), speakers.size(), mic.chunks_with_sound,
		mic.recoveries, Audio.active_output_device()]
	for entry: Dictionary in _roster_by_order():
		var user_id: String = entry.user_id
		if user_id == Session.local_user_id() and not transport.echo_enabled():
			continue
		var speaker: VoiceSpeaker = speakers.get(user_id)
		var pushed := 0
		var gain := 0.0
		if speaker != null:
			for tap in speaker.taps:
				pushed += tap.pushed
				gain = maxf(gain, tap.gain)
		key.append(pushed)
		var summary: String = transport.participant_summary(user_id)
		key.append(frames_with_sound(user_id))
		parts.append("%s [%s; %s; played %d, gain %.2f]" % [entry.name, summary if summary != "" else "-", _sound_summary(user_id), pushed, gain])
	var line := "Voice stats: channel %s, mic %s %d chunks (with sound %d, opens %d, recoveries %d, %s), mode %s, gate %s, sent %d (with sound %d, refused %d, channel down %d), received %d%s (with sound %d); %s; output %s, device %s" % [
		VoiceTransport.State.keys()[transport.state].to_lower(), MicCapture.Status.keys()[mic.status].to_lower(), mic.chunks,
		mic.chunks_with_sound, mic.opens, mic.recoveries, MicCapture.describe_device(mic.current_input_device()),
		MODE_LABELS[effective_mode()], _gate_text(), t.frames_sent, stats.frames_sent_with_sound, t.send_errors, t.frames_not_connected,
		t.frames_received, ", echo %d" % t.echo_frames if transport.echo_enabled() else "", stats.frames_with_sound,
		"; ".join(parts) if not parts.is_empty() else "no other players", _output_text(),
		"system default" if Audio.output_device() == "Default" else "selected"]
	if str(key) != _last_stats_key:
		_last_stats_key = str(key)
		AppLog.info("voice", line)
		for extra in transport.diagnostics_lines():
			AppLog.info("voice", extra)


func _gate_text() -> String:
	if effective_mode() == Mode.OFF:
		return "off"
	return "open" if gate_open else "closed"


func _roster_by_order() -> Array:
	var entries := Session.roster.values()
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.order) < int(b.order))
	return entries


## Local playback state of one remote speaker (counts only).
func _playback_summary(user_id: String) -> String:
	var prefs := player_prefs(user_id)
	var flags := ""
	if prefs.muted:
		flags += ", muted by you"
	if is_admin_muted(user_id):
		flags += ", muted by the host"
	var speaker: VoiceSpeaker = speakers.get(user_id)
	if speaker == null:
		return "playback: none (no audio yet)%s" % flags
	var parts := PackedStringArray()
	for tap in speaker.taps:
		parts.append("%s %s gain %.2f, %d pushed%s%s" % [tap.kind_name(), "playing" if tap.is_playing() else "stopped", tap.gain, tap.pushed,
			", %d refused" % tap.refused if tap.refused > 0 else "", ", %d resets" % tap.resets if tap.resets > 0 else ""])
	return "playback: %s · volume %d%%%s" % ["; ".join(parts) if not parts.is_empty() else "no route", roundi(float(prefs.volume) * 100.0), flags]


func _sound_summary(user_id: String) -> String:
	var entry: Array = _rx_sound.get(user_id, [0, 0])
	if entry[0] == 0:
		return "with sound 0"
	return "with sound %d (%.1f s ago)" % [entry[0], (Time.get_ticks_msec() - int(entry[1])) / 1000.0]


## Output of the Voice bus (every voice route ends there): its volume and the measured peak.
func _output_text() -> String:
	var bus := AudioServer.get_bus_index(&"Voice")
	if bus < 0:
		return "no Voice bus"
	var volume := roundi(db_to_linear(AudioServer.get_bus_volume_db(bus)) * 100.0)
	var peak := maxf(AudioServer.get_bus_peak_volume_left_db(bus, 0), AudioServer.get_bus_peak_volume_right_db(bus, 0))
	return "Voice bus %d%%%s, peak %s" % [volume, " MUTED" if AudioServer.is_bus_mute(bus) else "",
		"%.0f dB" % peak if peak > -100.0 else "silent"]


func _route_count() -> int:
	var n := 0
	for speaker: VoiceSpeaker in speakers.values():
		for tap in speaker.taps:
			if tap.gain > 0.0005:
				n += 1
	return n
