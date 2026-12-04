## Microphone lifecycle check (round 4, BUG-002), windowed (real WASAPI driver):
##   godot --path . res://tests/probes/mic_device_probe.tscn -- --profile=dev7 --provider=none
## Uses the real input devices through MicCapture and checks, by the audio data Windows delivers
## (frames read, not sound: no speech is needed), that capture stays alive through: opening every
## device, device changes while capturing (the round 3 failure), a stop and start in the same
## frame, extra users joining and leaving, output device switches, a capture that stops delivering
## data (reopened), a selected device that keeps failing (system default fallback) and a device
## that delivers only digital silence (reported, never replaced). Levels only: no audio is kept,
## sent or logged. Exit 0 = every check passed.
extends Node

var _failures := PackedStringArray()
var _mic: MicCapture


func _ready() -> void:
	_mic = Voice.mic
	var devices := MicCapture.input_devices()
	var named := ""
	for device in devices:
		if device != MicCapture.DEFAULT_DEVICE:
			named = device
			break
	print("INFO %d input devices (%d named), %d output devices, mix %d Hz" % [devices.size(), devices.size() - 1,
		MicCapture.output_devices().size(), int(AudioServer.get_mix_rate())])
	_mic.request(&"test", true)
	await _wait(0.5)
	print("INFO input ring buffer %d frames" % AudioServer.get_input_buffer_length_frames())
	_mic.request(&"test", false)
	# 1. Every device opens, is confirmed by the driver and delivers audio data.
	for i in devices.size():
		_mic.set_input_device(devices[i])
		_mic.request(&"test", true)
		var chunks0 := _mic.chunks
		var peak := await _hold(2.5)
		print("INFO device %d (%s): chunks %d, peak %.0f dB, device input %d Hz, status %s, driver %s" % [i,
			"default" if devices[i] == MicCapture.DEFAULT_DEVICE else "named", _mic.chunks - chunks0, peak, MicCapture.input_rate(),
			MicCapture.Status.keys()[_mic.status], "confirmed" if _mic.driver_device() == devices[i] else "OTHER (%s)" % _mic.driver_device().left(12)])
		_check(_mic.chunks - chunks0 > 150, "device %d delivers audio data (%d chunks in 2.5 s)" % [i, _mic.chunks - chunks0])
		_check(_mic.driver_device() == devices[i], "device %d confirmed by the audio driver" % i)
		_mic.request(&"test", false)
		await _wait(0.3)
	# 2. Device changes while capturing (round 3: capture died on digital silence).
	_mic.set_input_device(MicCapture.DEFAULT_DEVICE)
	_mic.request(&"session", true)
	await _wait(1.0)
	_check(await _alive(), "capture alive after opening")
	if named != "":
		for device in [named, MicCapture.DEFAULT_DEVICE, named, MicCapture.DEFAULT_DEVICE]:
			_mic.set_input_device(device)
			await _wait(1.2)
			_check(await _alive() and _mic.driver_device() == device, "alive on the %s device after a change while capturing" % ("named" if device == named else "default"))
	else:
		print("INFO only the default device exists: device changes not exercised")
	# 3. Stop and start in the same frame (round 3: dead input).
	var opens := _mic.opens
	_mic.request(&"session", false)
	_mic.request(&"session", true)
	await _wait(0.8)
	_check(await _alive(), "alive after a stop and start in the same frame")
	# 4. Other users join and leave while open: no reopen, capture continues.
	opens = _mic.opens
	for user in [&"test", &"calibration", &"recorder"]:
		_mic.request(user, true)
		await _wait(0.2)
		_mic.request(user, false)
	await _wait(0.5)
	_check(_mic.opens == opens and await _alive(), "test, calibration and recorder users do not reopen or break capture")
	# 5. Output device switches while capturing.
	var saved_output := Audio.output_device()
	for output in MicCapture.output_devices():
		Audio.set_output_device(output)
		await _wait(0.6)
		if not await _alive():
			_check(false, "alive after switching the output device to %s" % ("default" if output == "Default" else "a named device"))
	Audio.set_output_device(saved_output)
	await _wait(0.5)
	_check(await _alive(), "alive after every output device switch (%d outputs)" % MicCapture.output_devices().size())
	# 6. Capture that stops delivering data (simulated: the input is closed behind MicCapture).
	var rec := _mic.recoveries
	_kill_input()
	await _wait(2.5)
	_check(_mic.recoveries == rec + 1 and await _alive() and _mic.status != MicCapture.Status.NO_SIGNAL,
		"a capture without audio data is reopened once and works again (recoveries %d)" % (_mic.recoveries - rec))
	# 7. A selected device that keeps failing falls back to the system default with a message.
	if named != "":
		_mic.set_input_device(named)
		await _wait(1.2)
		# Keeps failing: no audio data even after the reopen.
		var until := Time.get_ticks_msec() + 3600
		while Time.get_ticks_msec() < until and _mic.current_input_device() == named:
			_kill_input()
			await get_tree().process_frame
		await _wait(1.5)
		print("INFO fallback: in use %s, failed %s, status %s: %s" % ["default" if _mic.current_input_device() == MicCapture.DEFAULT_DEVICE else "named",
			_mic.failed_device != "", MicCapture.Status.keys()[_mic.status], _mic.status_message.replace(named, "<device>")])
		_check(_mic.failed_device == named and _mic.current_input_device() == MicCapture.DEFAULT_DEVICE and _mic.preferred_device() == named,
			"a failing selected device is replaced by the system default (preference kept)")
		_check(_mic.status_message.contains("delivered no audio") and await _alive(), "fallback explained and capture continues on the default")
		_mic.set_input_device(named)
		await _wait(1.2)
		_check(_mic.failed_device == "" and _mic.driver_device() == named and await _alive(), "selecting the device again retries it")
	# 8. Digital silence for more than 4 s: reported, device kept, never reopened. Simulated with a
	# -80 dB gain (every chunk below the -90 dB sound floor) when the device picks up room sound.
	var silent_seen := false
	await _wait(6.0)  # past the 5 s recovery window of section 7
	rec = _mic.recoveries
	var device_before := _mic.current_input_device()
	var saved_gain := _mic.gain_db
	_mic.gain_db = -80.0
	_mic.request(&"session", false)
	_mic.request(&"session", true)
	var heard := false
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		heard = heard or _mic.last_level_db > MicCapture.SOUND_DB
		silent_seen = silent_seen or _mic.status == MicCapture.Status.SILENT
	if not heard:
		_check(silent_seen and _mic.current_input_device() == device_before and _mic.recoveries == rec,
			"digital silence reported (status SILENT), device kept, no reopen")
	else:
		print("INFO the device delivered a real signal: silence report not exercised (status %s)" % MicCapture.Status.keys()[_mic.status])
	_mic.gain_db = saved_gain
	_mic.request(&"session", false)
	_check(not _mic.is_running() and _mic.status == MicCapture.Status.OFF, "released when the last user leaves")
	_mic.set_input_device(MicCapture.DEFAULT_DEVICE)
	print("INFO opens %d, recoveries %d" % [_mic.opens, _mic.recoveries])
	print("RESULT %s (%d failures)" % ["PASS" if _failures.is_empty() else "FAIL", _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


## Closes the OS input behind MicCapture's back (simulates a device that stops delivering data).
func _kill_input() -> void:
	AudioServer.lock()
	AudioServer.set_input_device_active(false)
	AudioServer.unlock()


## True when Windows keeps delivering audio data (frames read grow over 0.3 s).
func _alive() -> bool:
	var before := _mic.frames_read
	await _wait(0.3)
	return _mic.frames_read - before > 4000 and _mic.is_running()


func _hold(seconds: float) -> float:
	var peak := -200.0
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		peak = maxf(peak, _mic.last_level_db)
	return peak


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _check(ok: bool, label: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		_failures.append(label)
