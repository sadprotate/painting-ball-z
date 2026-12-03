## Microphone device selection check (round 3, BUG-002), windowed (real WASAPI driver):
##   godot --path . res://tests/probes/mic_device_probe.tscn -- --profile=dev7 --provider=none
## Opens every input device Godot lists for about 3 s through MicCapture and reports, per device,
## the chunks delivered, the highest level and the resulting status (levels only: no audio is
## kept, sent or logged). Then checks the fallback: an explicitly selected device that delivers
## no audio is replaced by the system default with a message. Exit 0 = every check passed.
extends Node

const OPEN_SEC := 3.0
var _failures := PackedStringArray()


func _ready() -> void:
	var devices := MicCapture.input_devices()
	print("INFO driver %s, %d input devices, mix rate %d" % [AudioServer.get_driver_name() if AudioServer.has_method("get_driver_name") else "?", devices.size(), int(AudioServer.get_mix_rate())])
	var mic := Voice.mic
	var named_ok := 0
	for i in devices.size():
		var device := devices[i]
		mic.set_input_device(device)
		var start_chunks := mic.chunks
		var peak := -200.0
		mic.request(&"test", true)
		var deadline := Time.get_ticks_msec() + int(OPEN_SEC * 1000.0)
		while Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			peak = maxf(peak, mic.last_level_db)
		var delivered := mic.chunks - start_chunks
		print("INFO device %d (%s): chunks %d, peak %.0f dB, input %d Hz, status %s, in use %s%s" % [i,
			"default" if device == MicCapture.DEFAULT_DEVICE else "named", delivered, peak, MicCapture.input_rate(),
			MicCapture.Status.keys()[mic.status], "same" if mic.current_input_device() == device else "DEFAULT (fallback)",
			", failed=%s" % (mic.failed_device != "")])
		mic.request(&"test", false)
		if device != MicCapture.DEFAULT_DEVICE and delivered > 200 and peak > -90.0 and mic.current_input_device() == device:
			named_ok += 1
		_check(delivered > 200 or device != MicCapture.DEFAULT_DEVICE, "default device delivers chunks (%d)" % delivered)
	if named_ok == 0:
		print("INFO no named device delivered sound here (no live microphone?): selecting a working named device is HUMAN TEST REQUIRED")
	# A named device that delivers only silence is reported, never replaced (it may be muted on
	# purpose); one that delivers no audio data at all (could not be opened) is replaced by the
	# system default. The second case cannot be produced on purpose: simulated by clearing the
	# chunk clock while the named device is selected.
	var named := ""
	for device in devices:
		if device != MicCapture.DEFAULT_DEVICE:
			named = device
			break
	if named != "":
		mic.set_input_device(named)
		mic.request(&"test", true)
		var heard := false
		var deadline := Time.get_ticks_msec() + 5000
		while Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			heard = heard or mic.last_level_db > -90.0
		if not heard:
			_check(mic.current_input_device() == named and mic.failed_device == "" and mic.status == MicCapture.Status.SILENT,
				"silent named device kept (not replaced) and reported as silent")
			_check(mic.status_message.contains("only silence") and mic.status_message.contains("Default"), "silence message suggests Default")
		else:
			print("INFO named device delivered sound: silence report not exercised")
		mic.set_process(false)
		mic._last_chunk_msec = 0
		mic._started_msec = Time.get_ticks_msec() - 2000
		mic._update_status(Time.get_ticks_msec())
		mic.set_process(true)
		await get_tree().create_timer(1.0).timeout
		print("INFO fallback: in use %s status %s message: %s" % ["default" if mic.current_input_device() == MicCapture.DEFAULT_DEVICE else "named",
			MicCapture.Status.keys()[mic.status], mic.status_message.replace(named, "<device>")])
		_check(mic.failed_device == named and mic.current_input_device() == MicCapture.DEFAULT_DEVICE, "unopenable named device replaced by the system default")
		_check(mic.status_message.contains("could not be opened"), "fallback explained in the microphone status")
		_check(mic.chunks > 0 and mic.is_running(), "capture continues on the default device")
		mic.request(&"test", false)
		mic.set_input_device(named)
		_check(mic.failed_device == "", "selecting the device again clears the fallback")
	mic.set_input_device(MicCapture.DEFAULT_DEVICE)
	_finish()


func _check(ok: bool, label: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		_failures.append(label)


func _finish() -> void:
	print("MIC DEVICES %d failures %s" % [_failures.size(), str(_failures)])
	get_tree().quit(0 if _failures.is_empty() else 1)
