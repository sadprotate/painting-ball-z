## Integrated voice check with one identity (Batch 03):
##   godot --headless --path . res://tests/probes/voice_solo_probe.tscn -- --profile=dev1 [--provider=enet]
## Hosts a private lobby through Session, waits for the provider's voice channel (EOS: the lobby
## RTC room with manual audio), sends 1 s of synthetic speech through the real Voice pipeline
## (VAD, metadata, transport) and checks every frame was accepted, then leaves and checks the
## channel and microphone are released. Reception needs a second identity: HUMAN TEST REQUIRED.
extends Node

var _failures := PackedStringArray()
## Highest Voice bus output peak seen (dB), sampled every frame: proves received voice is mixed
## by the audio driver (run windowed for the real Windows driver; headless uses a dummy driver).
var _voice_peak_db := -200.0


func _process(_delta: float) -> void:
	var bus := AudioServer.get_bus_index(&"Voice")
	_voice_peak_db = maxf(_voice_peak_db, AudioServer.get_bus_peak_volume_left_db(bus, 0))


func _ready() -> void:
	Settings.set_value("voice", "consent", "granted")
	Settings.set_value("voice", "mode", Voice.Mode.VOICE_ACTIVATION)
	Voice.mic.set_process(false)  # headless: no device; only synthetic chunks
	await _until(func() -> bool: return Online.is_ready(), 60)
	_check(Online.is_ready(), "signed in (%s)" % Online.provider.get_provider_name())
	Session.host_lobby({name = "Voice probe", public = false, capacity = 2, late_join = false})
	await _until(func() -> bool: return Session.state == Session.State.LOBBY, 40)
	_check(Session.state == Session.State.LOBBY, "lobby created")
	_check(Voice.transport != null, "voice transport: %s" % (Voice.transport.transport_name() if Voice.transport else "none"))
	if Voice.transport == null:
		return _finish()
	await _until(func() -> bool: return Voice.transport.is_connected_to_channel(), 25)
	_check(Voice.transport.is_connected_to_channel(), "voice channel connected (%s)" % Voice.channel_status())
	_check(Voice.mic.is_requested(&"session"), "session microphone requested after the notice")
	await _feed(1200)
	await get_tree().create_timer(0.6).timeout
	var stats: Dictionary = Voice.transport.stats
	_check(int(stats.frames_sent) >= 100 and int(stats.send_errors) == 0, "frames accepted by the transport (%s)" % str(stats))
	_check(not Voice.transmitting, "transmission stopped after the hangover")
	if Voice.transport.echo_enabled():
		# --voice-echo (EOS): the voice server returned our own audio and Voice played it.
		var me := Session.local_user_id()
		print("INFO echo: transport %s, voice %s, speakers %s" % [str(stats), str(Voice.stats), str(Voice.speakers.keys().size())])
		for line in Voice.transport.diagnostics_lines():
			print("INFO " + line)
		_check(int(stats.echo_frames) >= 50, "EOS echo: own audio received back through the voice server (%d frames)" % int(stats.echo_frames))
		var speaker: VoiceSpeaker = Voice.speakers.get(me)
		_check(speaker != null and speaker.taps.size() > 0, "EOS echo: played through a voice speaker")
		if speaker != null and speaker.taps.size() > 0:
			var tap: VoiceTap = speaker.taps[0]
			print("INFO echo playback: %s pushed %d refused %d resets %d skipped %d gain %.2f" % [tap.kind_name(), tap.pushed, tap.refused, tap.resets, tap.skipped, tap.gain])
		print("INFO audio driver %s, mix rate %d, Voice bus peak %.1f dB" % [AudioServer.get_driver_name() if AudioServer.has_method("get_driver_name") else "?", int(AudioServer.get_mix_rate()), _voice_peak_db])
		print(Voice.diagnostics_text())
		if DisplayServer.get_name() != "headless":
			_check(_voice_peak_db > -40.0, "EOS echo: received voice mixed on the Voice bus (peak %.1f dB)" % _voice_peak_db)
	# Lifecycle (Task 35): changing the microphone preference mid-transmission stops at once and
	# releases the microphone; choosing voice activation again reopens it.
	await _feed(300)
	_check(Voice.transmitting, "transmitting again")
	Voice.set_mode(Voice.Mode.OFF)
	_check(not Voice.transmitting and not Voice.mic.is_requested(&"session"), "Microphone off mid-transmission: stopped and released")
	Voice.set_mode(Voice.Mode.VOICE_ACTIVATION)
	_check(Voice.mic.is_requested(&"session"), "voice activation again: microphone requested")
	await Session.leave()
	await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)
	_check(Voice.transport.state == VoiceTransport.State.OFF and not Voice.mic.is_requested(&"session"), "voice channel and microphone released")
	_finish()


## Feeds synthetic speech (220 Hz, -28 dB) as real-time 10 ms chunks for the given time.
func _feed(msec: int) -> void:
	var start := Time.get_ticks_msec()
	var sent := 0
	while Time.get_ticks_msec() - start < msec:
		while sent < (Time.get_ticks_msec() - start) / 10:
			var raw := PackedVector2Array()
			raw.resize(Voice.mic.chunk_frames)
			for i in raw.size():
				var v := 0.06 * sin(TAU * 220.0 * float(sent * raw.size() + i) / Voice.mic.sample_rate)
				raw[i] = Vector2(v, v)
			Voice.mic._process_chunk(raw)
			sent += 1
		await get_tree().process_frame


func _until(condition: Callable, timeout_sec: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(0.1).timeout


func _check(condition: bool, label: String) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)


func _finish() -> void:
	print("VOICE SOLO %d failures %s" % [_failures.size(), str(_failures)])
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit(0 if _failures.is_empty() else 1)
