class_name MicCapture
extends Node
## Microphone capture (docs/features/communication.md "Microphone"). Godot AudioStreamMicrophone
## on a muted bus with an AudioEffectCapture; the OS device is opened only while at least one
## user (session voice, settings test, calibration, recorder) requests capture, and closed
## otherwise. Every 10 ms chunk is mixed to mono, multiplied by the player's gain and converted to
## int16; signal chunk_captured carries the int16 frames (for the voice transport), the raw
## stereo buffer (for local monitoring/recording) and the chunk level (dBFS RMS after gain).
## Detects missing audio (no device, disconnected, blocked by Windows privacy settings) and falls
## back to the system default device when the selected one disappears or cannot be opened (no
## audio data at all; round 3, BUG-002). A selected device that delivers only silence is reported
## but never replaced: it may be muted on purpose, and another microphone must not open behind the
## player's back. Never stores audio.

signal chunk_captured(frames: PackedInt32Array, raw: PackedVector2Array, level_db: float)
signal status_changed(status: Status, message: String)

enum Status { OFF, STARTING, OK, NO_SIGNAL, SILENT }

const BUS := "VoiceCapture"
const DEFAULT_DEVICE := "Default"
const NO_SIGNAL_MS := 1500
const SILENT_MS := 4000
const DEVICE_POLL_SEC := 2.0
const MIN_DB := -96.0

var status: Status = Status.OFF
var status_message := "Microphone off."
var gain_db := 0.0
## Smoothed level for meters (dBFS, after gain).
var meter_db := MIN_DB
var last_level_db := MIN_DB
var sample_rate := 48000
var chunk_frames := 480
## Chunks delivered since the game started (diagnostics).
var chunks := 0
## Explicitly selected device that could not be opened (no audio data) and was replaced by the
## system default ("" when none). Cleared when the player selects a device again.
var failed_device := ""

var _player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _users: Dictionary = {}  # StringName -> true
var _started_msec := 0
var _last_chunk_msec := 0
var _last_sound_msec := 0
var _device_poll := 0.0
var _heard_sound := false


func _ready() -> void:
	var index := AudioServer.get_bus_index(BUS)
	if index == -1:
		AudioServer.add_bus()
		index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, BUS)
	AudioServer.set_bus_send(index, "Master")
	AudioServer.set_bus_mute(index, true)  # capture effects still run on a muted bus; never heard
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.5
	AudioServer.add_bus_effect(index, _capture)
	_player = AudioStreamPlayer.new()
	_player.name = "Microphone"
	_player.bus = BUS
	add_child(_player)


## Requests or releases capture for one user (&"session", &"test", &"recorder", &"calibration").
func request(user: StringName, on: bool) -> void:
	if on:
		_users[user] = true
	else:
		_users.erase(user)
	if _users.is_empty():
		_stop()
	elif not is_running():
		_start()


func is_requested(user: StringName) -> bool:
	return _users.has(user)


func is_running() -> bool:
	return _player.playing


func set_gain_db(value: float) -> void:
	gain_db = value


static func input_devices() -> PackedStringArray:
	return AudioServer.get_input_device_list()


static func output_devices() -> PackedStringArray:
	return AudioServer.get_output_device_list()


## Selects a capture device by name ("Default" = system default). Unknown names fall back.
## A running capture restarts so the new device is checked from the beginning.
func set_input_device(device: String) -> void:
	failed_device = ""
	_apply_device(device)


func _apply_device(device: String) -> void:
	if device == "" or not (device in input_devices()):
		if device != "" and device != DEFAULT_DEVICE:
			AppLog.warn("voice", "The saved microphone is not connected; using the system default.")
		device = DEFAULT_DEVICE
	if AudioServer.input_device != device:
		AudioServer.input_device = device
		AppLog.info("voice", "Microphone device: %s." % ("system default" if device == DEFAULT_DEVICE else "selected device"))
		if is_running():
			_start()


func current_input_device() -> String:
	return AudioServer.input_device


func _start() -> void:
	if not is_inside_tree():
		return  # shutting down (e.g. the voice channel closes during exit)
	sample_rate = int(AudioServer.get_mix_rate())
	chunk_frames = maxi(1, sample_rate / 100)
	if _player.playing:
		_player.stop()
	_capture.clear_buffer()
	_player.stream = AudioStreamMicrophone.new()
	_player.play()
	_started_msec = Time.get_ticks_msec()
	_last_chunk_msec = 0
	_last_sound_msec = _started_msec
	_heard_sound = false
	_set_status(Status.STARTING, "Starting the microphone.")
	AppLog.info("voice", "Microphone capture started (%d Hz, %s, device input %d Hz)." % [sample_rate,
		"system default device" if AudioServer.input_device == DEFAULT_DEVICE else "selected device", input_rate()])


## Sample rate the OS capture device delivers (Godot resamples it to the mix rate).
static func input_rate() -> int:
	return int(AudioServer.get_input_mix_rate())


func _stop() -> void:
	if _player.playing:
		_player.stop()
		AppLog.info("voice", "Microphone capture stopped.")
	_player.stream = null
	_capture.clear_buffer()
	meter_db = MIN_DB
	last_level_db = MIN_DB
	_set_status(Status.OFF, "Microphone off.")


func _process(delta: float) -> void:
	if not is_running():
		return
	var now := Time.get_ticks_msec()
	var available := _capture.get_frames_available()
	while available >= chunk_frames:
		_process_chunk(_capture.get_buffer(chunk_frames))
		available -= chunk_frames
		_last_chunk_msec = now
	meter_db = maxf(last_level_db, meter_db - 40.0 * delta)
	_update_status(now)
	_device_poll += delta
	if _device_poll >= DEVICE_POLL_SEC:
		_device_poll = 0.0
		if not (AudioServer.input_device in input_devices()):
			AppLog.warn("voice", "The selected microphone disappeared; using the system default.")
			set_input_device(DEFAULT_DEVICE)


func _process_chunk(raw: PackedVector2Array) -> void:
	var n := raw.size()
	var frames := PackedInt32Array()
	frames.resize(n)
	var g := db_to_linear(gain_db) * 0.5
	var sum := 0.0
	for i in n:
		var v := raw[i]
		var s := clampf((v.x + v.y) * g, -1.0, 1.0)
		sum += s * s
		frames[i] = int(s * 32767.0)
	last_level_db = maxf(10.0 * log(sum / maxf(n, 1) + 1e-12) / log(10.0), MIN_DB)
	if last_level_db > -90.0:
		_last_sound_msec = Time.get_ticks_msec()
		_heard_sound = true
	chunks += 1
	chunk_captured.emit(frames, raw, last_level_db)


func _update_status(now: int) -> void:
	# An explicitly selected device that delivered no audio data at all after opening could not
	# be opened: fall back to the system default and say so.
	var selected := AudioServer.input_device != DEFAULT_DEVICE
	if selected and _last_chunk_msec == 0 and now - _started_msec > NO_SIGNAL_MS:
		failed_device = AudioServer.input_device
		AppLog.warn("voice", "The selected microphone could not be opened (no audio data); switching to the system default microphone.")
		_apply_device(DEFAULT_DEVICE)
		_set_status(Status.STARTING, fallback_message())
		return
	if selected and not _heard_sound and _last_chunk_msec > 0 and now - _last_sound_msec > SILENT_MS:
		_set_status(Status.SILENT, "The selected microphone (%s) delivers only silence. Unmute it, or choose \"Default\" (the Windows default microphone) or another device in Settings > Voice." % AudioServer.input_device)
		return
	if _last_chunk_msec == 0:
		if now - _started_msec > NO_SIGNAL_MS:
			_set_status(Status.NO_SIGNAL, "No audio from the microphone. Check that one is connected and that Windows allows desktop apps to use the microphone (Settings > Privacy > Microphone).")
		return
	if now - _last_chunk_msec > NO_SIGNAL_MS:
		_set_status(Status.NO_SIGNAL, "The microphone stopped delivering audio (disconnected?). Reconnect it or choose another device.")
	elif now - _last_sound_msec > SILENT_MS:
		_set_status(Status.SILENT, "The microphone delivers only silence (muted, unplugged or blocked by Windows privacy settings?).")
	else:
		_set_status(Status.OK, "Microphone working.")


func fallback_message() -> String:
	return "The selected microphone (%s) could not be opened, so the system default microphone is used instead. Select it again in Settings > Voice to retry, or choose another device." % failed_device


func _set_status(new_status: Status, message: String) -> void:
	if failed_device != "" and new_status == Status.OK:
		message = "Microphone working (system default; %s could not be opened)." % failed_device
	if status == new_status and status_message == message:
		return
	status = new_status
	status_message = message
	if new_status in [Status.NO_SIGNAL, Status.SILENT]:
		AppLog.warn("voice", message.replace(AudioServer.input_device, "selected device") if AudioServer.input_device != DEFAULT_DEVICE else message)
	status_changed.emit(new_status, message)
