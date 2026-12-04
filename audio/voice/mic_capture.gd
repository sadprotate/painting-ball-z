class_name MicCapture
extends Node
## Microphone capture (docs/features/communication.md "Microphone"). Reads the OS capture device
## directly through AudioServer.set_input_device_active / get_input_frames (Godot 4.5+): the device
## opens synchronously only while at least one user (session voice, settings test, calibration,
## recorder) requests capture, and closes otherwise. Every 10 ms chunk (at the output mix rate,
## resampled when the device runs at another rate) is mixed to mono, multiplied by the player's
## gain and converted to int16; signal chunk_captured carries the int16 frames (voice transport),
## the raw stereo buffer (local monitoring/recording) and the chunk level (dBFS RMS after gain).
## Never stores audio.
##
## Round 4 (BUG-002, reproduced on the desktop): until round 3 an AudioStreamMicrophone player was
## stopped and restarted within one frame on device changes; Godot frees the old microphone
## playback later and its stop switched the shared Windows input off, so capture kept "running" on
## digital silence. Now nothing else opens the input, every open/close is synchronous, a device
## change is confirmed by the driver before capture resumes, and a capture that delivers no audio
## data is reopened once, then falls back to the system default (communication.md "Microphone
## lifecycle (round 4)"). A device that delivers only digital silence is reported, never replaced.

signal chunk_captured(frames: PackedInt32Array, raw: PackedVector2Array, level_db: float)
signal status_changed(status: Status, message: String)

enum Status { OFF, STARTING, OK, NO_SIGNAL, SILENT }

const DEFAULT_DEVICE := "Default"
## No audio data from Windows for this long = the capture stalled (an unplugged, refused or dead
## device). A working but quiet microphone still delivers data (zeros), so silence never stalls.
const STALL_MS := 1500
## Only digital silence since the device opened, for this long = reported (muted or blocked?).
const SILENT_MS := 4000
## Longest wait for the Windows audio thread to move to a newly selected device.
const SWITCH_TIMEOUT_MS := 1000
## Reopen attempts while no device delivers audio data.
const RETRY_MS := 5000
const DEVICE_POLL_SEC := 2.0
const MIN_DB := -96.0
## A chunk above this level is a real signal (anything but digital silence).
const SOUND_DB := -90.0
## int16 peak counted as "with sound" (about -50 dBFS; the same threshold as the network counters).
const SOUND_PEAK := 100

var status: Status = Status.OFF
var status_message := "Microphone off."
var gain_db := 0.0
## Smoothed level for meters (dBFS, after gain).
var meter_db := MIN_DB
var last_level_db := MIN_DB
## int16 peak of the last chunk (after gain).
var last_peak := 0
## Chunks are delivered at this rate (the output mix rate), 10 ms each.
var sample_rate := 48000
var chunk_frames := 480
## Diagnostics (per process, counts only).
var chunks := 0
var chunks_with_sound := 0
var frames_read := 0
var opens := 0
var recoveries := 0
var last_open_error: Error = OK
## Explicitly selected device that delivered no audio data and was replaced by the system default
## ("" when none). Cleared when the player selects a device again.
var failed_device := ""

var _preference := DEFAULT_DEVICE  # what the player selected
var _device := DEFAULT_DEVICE  # what capture uses: the preference, or the default after a fallback
var _users: Dictionary = {}  # StringName -> true
var _open := false
var _opened_msec := 0
var _last_frames_msec := 0
var _flow_start_msec := 0  # first audio data since the last stall or open
var _heard_sound := false
var _switch_pending := false
var _switch_deadline := 0
var _stall_stage := 0
var _next_retry_msec := 0
var _device_poll := 0.0
var _in_rate := 48000
var _in_buf := PackedVector2Array()
var _rs_pos := 0.0


## Requests or releases capture for one user (&"session", &"test", &"recorder", &"calibration").
## Several users share one open device; it closes when the last one releases it.
func request(user: StringName, on: bool) -> void:
	if on:
		_users[user] = true
	else:
		_users.erase(user)
	if _users.is_empty():
		_close()
	elif not _open:
		_open_device("start")


func is_requested(user: StringName) -> bool:
	return _users.has(user)


func is_running() -> bool:
	return _open


func set_gain_db(value: float) -> void:
	gain_db = value


static func input_devices() -> PackedStringArray:
	return AudioServer.get_input_device_list()


static func output_devices() -> PackedStringArray:
	return AudioServer.get_output_device_list()


## Selects a capture device by name ("Default" = system default); unknown names use the default.
## Applied at once: a running capture moves to the device and resumes once Windows has opened it.
func set_input_device(device: String) -> void:
	failed_device = ""
	_stall_stage = 0
	_preference = device if device != "" else DEFAULT_DEVICE
	_use_device(_preference)


## The device the player selected (saved preference).
func preferred_device() -> String:
	return _preference


## The device capture uses: the preference, or the system default after a fallback.
func current_input_device() -> String:
	return _device


## The device the Godot audio driver reports as open ("" while closed or still switching).
func driver_device() -> String:
	return AudioServer.input_device if _open and not _switch_pending else ""


## Sample rate the OS capture device delivers (resampled to sample_rate when different).
static func input_rate() -> int:
	return int(AudioServer.get_input_mix_rate())


## Log-safe description: device names are never logged (they can contain a person's name).
static func describe_device(device: String) -> String:
	if device == DEFAULT_DEVICE:
		return "system default"
	var index := Array(input_devices()).find(device)
	return "selected device (%d of %d)" % [index + 1, input_devices().size()] if index >= 0 else "selected device (not connected)"


func _use_device(device: String) -> void:
	if device != DEFAULT_DEVICE and not (device in input_devices()):
		AppLog.warn("voice", "The selected microphone is not connected; using the system default.")
		device = DEFAULT_DEVICE
	var changed := device != _device
	_device = device
	if changed:
		AppLog.info("voice", "Microphone device: %s." % describe_device(device))
	if _open:
		if changed:
			_open_device("device change")
	else:
		AudioServer.input_device = device  # applied by the driver when the input next opens


## (Re)opens the OS input synchronously. Godot's driver first reopens the previously active device
## when a new one is pending; its audio thread then switches, and _process resumes capture only
## once the driver reports the selected device (round 4: the old code labelled and used a stale
## device). The audio-driver lock is held throughout: Godot 4.7's WASAPI input start/stop are not
## synchronised with the audio thread's own device switch (an unlocked reopen during a switch
## crashed the engine in the round 4 probe).
func _open_device(reason: String, quiet := false) -> void:
	if not is_inside_tree():
		return  # shutting down (e.g. the voice channel closes during exit)
	sample_rate = int(AudioServer.get_mix_rate())
	chunk_frames = maxi(1, sample_rate / 100)
	AudioServer.lock()
	AudioServer.set_input_device_active(false)  # also resets Godot's flag after a refused open
	AudioServer.input_device = _device
	last_open_error = AudioServer.set_input_device_active(true)
	AudioServer.unlock()
	_open = true
	opens += 1
	var now := Time.get_ticks_msec()
	_opened_msec = now
	_last_frames_msec = 0
	_flow_start_msec = 0
	_heard_sound = false
	_in_buf.clear()
	_rs_pos = 0.0
	_switch_pending = last_open_error == OK and AudioServer.input_device != _device
	_switch_deadline = now + SWITCH_TIMEOUT_MS
	if reason == "start":
		_set_status(Status.STARTING, "Starting the microphone.")
	if not quiet:
		AppLog.info("voice", "Microphone %s (%s%s; %d Hz, device input %d Hz)%s." % [
			"capture started" if reason == "start" else "reopened (%s)" % reason, describe_device(_device),
			", waiting for Windows to switch device" if _switch_pending else "", sample_rate, input_rate(),
			"" if last_open_error == OK else "; Windows did not open it (%s)" % error_string(last_open_error)])


func _close() -> void:
	if _open:
		AudioServer.lock()
		AudioServer.set_input_device_active(false)
		AudioServer.unlock()
		_open = false
		AppLog.info("voice", "Microphone capture stopped.")
	_switch_pending = false
	_in_buf.clear()
	meter_db = MIN_DB
	last_level_db = MIN_DB
	last_peak = 0
	_set_status(Status.OFF, "Microphone off.")


func _process(delta: float) -> void:
	if not _open:
		return
	var now := Time.get_ticks_msec()
	if _switch_pending:
		if AudioServer.input_device == _device or now > _switch_deadline:
			# Reopen on the device the driver now holds: aligns the read position with the
			# buffer it re-created and confirms the device actually in use.
			var confirmed := AudioServer.input_device == _device
			_open_device("device switch", true)
			_switch_pending = false
			AppLog.info("voice", "Microphone in use: %s (%s)." % [describe_device(_device),
				"confirmed by the audio driver" if confirmed else "driver did not confirm the switch within 1 s"])
		else:
			AudioServer.get_input_frames(AudioServer.get_input_frames_available())  # previous device: discard
			return
	_read_input(now)
	meter_db = maxf(last_level_db, meter_db - 40.0 * delta)
	_update_status(now)
	_device_poll += delta
	if _device_poll >= DEVICE_POLL_SEC:
		_device_poll = 0.0
		if _device != DEFAULT_DEVICE and not (_device in input_devices()):
			AppLog.warn("voice", "The selected microphone disappeared; using the system default.")
			_use_device(DEFAULT_DEVICE)
		elif _device != _preference and failed_device == "" and _preference in input_devices():
			AppLog.info("voice", "The selected microphone is connected again; using it.")
			_use_device(_preference)


func _read_input(now: int) -> void:
	var available := AudioServer.get_input_frames_available()
	if available <= 0:
		return
	var ring := AudioServer.get_input_buffer_length_frames()
	if ring > 0 and available > ring / 2:
		# The driver re-created its buffer (device re-initialised on the audio thread): realign.
		_open_device("audio driver buffer reset")
		return
	var raw := AudioServer.get_input_frames(available)
	if raw.is_empty():
		return
	if _flow_start_msec == 0 or now - _last_frames_msec > 300:
		_flow_start_msec = now
	_last_frames_msec = now
	frames_read += raw.size()
	_feed(raw, input_rate())


## Cuts device audio into 10 ms chunks at sample_rate, resampling linearly when the device rate
## differs (voice quality; Godot's microphone stream did the same).
func _feed(raw: PackedVector2Array, in_rate: int) -> void:
	_in_buf.append_array(raw)
	if in_rate <= 0 or in_rate == sample_rate:
		var pos := 0
		while _in_buf.size() - pos >= chunk_frames:
			_process_chunk(_in_buf.slice(pos, pos + chunk_frames))
			pos += chunk_frames
		_in_buf = _in_buf.slice(pos)
		_rs_pos = 0.0
		return
	var step := float(in_rate) / float(sample_rate)
	while _rs_pos + step * float(chunk_frames - 1) + 1.0 < float(_in_buf.size()):
		var out := PackedVector2Array()
		out.resize(chunk_frames)
		for i in chunk_frames:
			var p := _rs_pos + step * float(i)
			var j := int(p)
			out[i] = _in_buf[j].lerp(_in_buf[j + 1], p - float(j))
		_rs_pos += step * float(chunk_frames)
		var used := int(_rs_pos)
		_in_buf = _in_buf.slice(used)
		_rs_pos -= float(used)
		_process_chunk(out)
	if _in_buf.size() > in_rate:
		_in_buf.clear()  # never keep more than 1 s (cannot happen while chunks are cut)
		_rs_pos = 0.0


func _process_chunk(raw: PackedVector2Array) -> void:
	var n := raw.size()
	var frames := PackedInt32Array()
	frames.resize(n)
	var g := db_to_linear(gain_db) * 0.5
	var sum := 0.0
	var peak := 0
	for i in n:
		var v := raw[i]
		var s := clampf((v.x + v.y) * g, -1.0, 1.0)
		sum += s * s
		var q := int(s * 32767.0)
		frames[i] = q
		peak = maxi(peak, absi(q))
	last_peak = peak
	last_level_db = maxf(10.0 * log(sum / maxf(n, 1) + 1e-12) / log(10.0), MIN_DB)
	if last_level_db > SOUND_DB:
		_heard_sound = true
	if peak > SOUND_PEAK:
		chunks_with_sound += 1
	chunks += 1
	chunk_captured.emit(frames, raw, last_level_db)


func _update_status(now: int) -> void:
	var last := _last_frames_msec if _last_frames_msec > 0 else _opened_msec
	if now - last > STALL_MS:
		_on_stall(now)
		return
	if _last_frames_msec == 0:
		return
	if _stall_stage > 0 and now - _flow_start_msec > 5000:
		_stall_stage = 0  # recovered: audio data has flowed steadily for 5 s
	if _heard_sound:
		_set_status(Status.OK, "Microphone working.")
	elif now - _opened_msec > SILENT_MS:
		_set_status(Status.SILENT, _silence_message())
	else:
		_set_status(Status.STARTING, "Microphone open; waiting for sound.")


## No audio data at all: reopen once, then fall back to the system default (a selected device),
## then report and retry quietly every RETRY_MS. Never triggered by a quiet microphone.
func _on_stall(now: int) -> void:
	if now < _next_retry_msec:
		return
	_stall_stage += 1
	recoveries += 1
	var refused := "" if last_open_error == OK else " (Windows did not open it: %s)" % error_string(last_open_error)
	if _stall_stage == 1:
		AppLog.warn("voice", "The microphone delivers no audio data%s; reopening it." % refused)
		_next_retry_msec = now + STALL_MS
		_open_device("no audio data")
		_set_status(Status.STARTING, "The microphone delivered no audio; reopening it.")
	elif _stall_stage == 2 and _device != DEFAULT_DEVICE:
		failed_device = _device
		AppLog.warn("voice", "The selected microphone delivers no audio data%s; switching to the system default microphone." % refused)
		_next_retry_msec = now + STALL_MS
		_use_device(DEFAULT_DEVICE)
		_set_status(Status.STARTING, fallback_message())
	else:
		_next_retry_msec = now + RETRY_MS
		_set_status(Status.NO_SIGNAL, "No audio from the microphone%s. Check that one is connected and that Windows allows desktop apps to use the microphone (Settings > Privacy > Microphone)." % refused)
		_open_device("retry", true)


func _silence_message() -> String:
	if _device != DEFAULT_DEVICE:
		return "The selected microphone (%s) delivers only digital silence. It may be muted (headset mute switch or Windows) or turned off. Unmute it, or choose \"Default\" (the Windows default microphone) or another device in Settings > Voice." % _device
	return "The microphone delivers only digital silence (muted, turned off, or blocked by Windows privacy settings?)."


func fallback_message() -> String:
	return "The selected microphone (%s) delivered no audio, so the system default microphone is used instead. Select it again in Settings > Voice to retry, or choose another device." % failed_device


## One F3 line: preference, device in use, driver state, rates, level and counters.
func diagnostics_line() -> String:
	if not _open:
		return "Microphone: off · selected %s%s · opens %d, recoveries %d" % [short_name(_preference),
			" (in use: default after a fallback)" if _device != _preference else "", opens, recoveries]
	var driver := "switching" if _switch_pending else short_name(AudioServer.input_device)
	var data := "no data %.1f s" % ((Time.get_ticks_msec() - maxi(_last_frames_msec, _opened_msec)) / 1000.0) \
			if Time.get_ticks_msec() - maxi(_last_frames_msec, _opened_msec) > 300 else "data flowing"
	return "Microphone: %s · selected %s · in use %s · driver %s · %s · %d Hz (device %d Hz) · level %.0f dB · chunks %d (with sound %d) · opens %d, recoveries %d%s" % [
		Status.keys()[status].to_lower(), short_name(_preference), short_name(_device), driver, data, sample_rate, input_rate(),
		meter_db, chunks, chunks_with_sound, opens, recoveries, "" if last_open_error == OK else ", last open error %s" % error_string(last_open_error)]


static func short_name(device: String) -> String:
	return "Default" if device == DEFAULT_DEVICE else "\"%s\"" % (device.left(40) + ("…" if device.length() > 40 else ""))


func _set_status(new_status: Status, message: String) -> void:
	if failed_device != "" and new_status == Status.OK:
		message = "Microphone working (system default; %s delivered no audio)." % failed_device
	elif failed_device != "" and new_status == Status.STARTING:
		message = fallback_message()
	if status == new_status and status_message == message:
		return
	status = new_status
	status_message = message
	if new_status in [Status.NO_SIGNAL, Status.SILENT]:
		var safe := message
		for name in [_device, _preference, failed_device]:
			if name != "" and name != DEFAULT_DEVICE:
				safe = safe.replace(name, "selected device")
		AppLog.warn("voice", safe)
	status_changed.emit(new_status, message)
