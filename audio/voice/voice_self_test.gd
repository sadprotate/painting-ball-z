class_name VoiceSelfTest
extends Node
## Network voice self-test for one PC (round 3, BUG-001; communication.md "Voice self-test"):
##   MFT.exe -- --voice-selftest
## Hosts a private one-player lobby whose voice room is joined in EOS echo mode, sends 1.5 s of a
## synthetic 330 Hz tone (never the microphone) through the voice transport, and checks that the
## EOS voice server returned it, that MFT played it through a voice speaker and that the Voice bus
## produced sound (you hear a short tone). Then it leaves the lobby and shows the result.
## Proves sign-in, the voice room connection, sending, the server round trip, receiving and
## playback on this PC and network; it cannot prove that two different players hear each other.
## Never records, stores or sends microphone audio. Result in the log ("[voice-test]") and a dialog.

signal finished(passed: bool, summary: String)

const TONE_SEC := 1.5
const TONE_HZ := 330.0
const TONE_AMPLITUDE := 0.2

var _lines := PackedStringArray()
var _failed := false
var _peak_db := -200.0
var _measure := false


## True when the game was started with --voice-selftest.
static func requested() -> bool:
	return OS.get_cmdline_user_args().has("--voice-selftest")


func _ready() -> void:
	_run.call_deferred()


func _process(_delta: float) -> void:
	if _measure:
		var bus := AudioServer.get_bus_index(&"Voice")
		if bus >= 0:
			_peak_db = maxf(_peak_db, maxf(AudioServer.get_bus_peak_volume_left_db(bus, 0), AudioServer.get_bus_peak_volume_right_db(bus, 0)))


func _run() -> void:
	_log("Voice self-test started (synthetic tone, microphone not used).")
	if not await _until(func() -> bool: return Online.is_ready() or Online.provider.status == NetworkProvider.Status.FAILED, 60):
		return _finish("not signed in after 60 s")
	if not _check(Online.is_ready(), "signed in (%s)" % Online.provider.get_provider_name(), Online.provider.status_message):
		return _finish("sign-in failed")
	if not _check(Voice.transport != null, "voice transport available", "voice is disabled or the provider has none"):
		return _finish("no voice transport")
	if not _check(Voice.transport.echo_enabled(), "echo mode requested for this lobby", "only the EOS provider supports the echo test"):
		return _finish("echo test unsupported")
	# Round 5: provider readiness (EOS: Windows root certificates for the voice service). Not
	# fatal: the room join below is the authoritative result.
	var ready: Dictionary = Voice.transport.readiness_check()
	if not ready.is_empty():
		_check(bool(ready.ok), str(ready.label), str(ready.detail))
	Voice.set_suppressed(&"selftest", true)  # B06-V06: only the synthetic tone is sent, never the microphone
	Session.host_lobby({name = "Voice self-test", public = false, capacity = 1, late_join = false})
	await _until(func() -> bool: return Session.state in [Session.State.LOBBY, Session.State.FAILED], 40)
	if not _check(Session.state == Session.State.LOBBY, "private test lobby created", Session.last_error):
		return _finish("lobby not created")
	await _until(func() -> bool: return Voice.transport.is_connected_to_channel(), 25)
	if not _check(Voice.transport.is_connected_to_channel(), "voice room connected", Voice.transport.status_message):
		await _leave()
		return _finish("voice room not connected")
	var stats: Dictionary = Voice.transport.stats
	var sent0 := int(stats.frames_sent)
	var errors0 := int(stats.send_errors)
	var echo0 := int(stats.echo_frames)
	var sound0 := Voice.frames_with_sound(Session.local_user_id())
	_measure = true
	await _send_tone()
	await get_tree().create_timer(1.5).timeout
	_measure = false
	var sent := int(stats.frames_sent) - sent0
	var refused := int(stats.send_errors) - errors0
	var echoed := int(stats.echo_frames) - echo0
	var sound := Voice.frames_with_sound(Session.local_user_id()) - sound0
	var expected := int(TONE_SEC * 100.0)
	_check(sent >= expected - 5 and refused == 0, "tone sent to EOS (%d/%d frames accepted, %d refused)" % [sent, expected, refused], "")
	_check(echoed > 0, "EOS voice server delivers this player's audio stream (%d frames)" % echoed, "nothing came back: this PC cannot exchange voice with the EOS voice servers")
	_check(sound >= expected / 2, "tone returned by the EOS voice server (%d frames with sound)" % sound, "only silence came back" if echoed > 0 else "")
	var speaker: VoiceSpeaker = Voice.speakers.get(Session.local_user_id())
	var pushed := 0
	if speaker != null:
		for tap in speaker.taps:
			pushed += tap.pushed
	_check(pushed > 0, "returned audio played through a voice speaker (%d frames)" % pushed, "")
	if DisplayServer.get_name() != "headless":
		_check(_peak_db > -60.0, "Voice bus produced sound (peak %s)" % ("%.0f dB" % _peak_db if _peak_db > -100.0 else "silent"),
			"check Settings > Audio: Incoming voice volume and the output device")
	for line in Voice.transport.diagnostics_lines():
		_log(line)
	await _leave()
	_finish("")


## Real-time 10 ms frames of a quiet tone straight into the transport (bypasses the microphone and
## the transmission mode: this tests the network path, not the player's voice settings).
func _send_tone() -> void:
	var rate := int(AudioServer.get_mix_rate())
	var per_chunk := maxi(1, rate / 100)
	var start := Time.get_ticks_msec()
	var sent := 0
	var phase := 0.0
	while sent < int(TONE_SEC * 100.0):
		while sent < (Time.get_ticks_msec() - start) / 10 and sent < int(TONE_SEC * 100.0):
			var frames := PackedInt32Array()
			frames.resize(per_chunk)
			for i in per_chunk:
				frames[i] = int(sin(phase) * TONE_AMPLITUDE * 32767.0)
				phase = fmod(phase + TAU * TONE_HZ / float(rate), TAU)
			Voice.transport.send_frames(frames, rate)
			sent += 1
		await get_tree().process_frame


func _leave() -> void:
	if Session.is_in_session():
		await Session.leave()
		await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 20)


func _check(ok: bool, label: String, detail: String) -> bool:
	if not ok:
		_failed = true
	_log("%s %s%s" % ["PASS" if ok else "FAIL", label, "" if ok or detail == "" else " (%s)" % detail])
	return ok


func _log(text: String) -> void:
	_lines.append(text)
	AppLog.info("voice-test", text)


func _finish(stopped: String) -> void:
	if stopped != "":
		_failed = true
		_log("Stopped: %s." % stopped)
	Voice.set_suppressed(&"selftest", false)
	var passed := not _failed
	_log("Voice self-test result: %s" % ("PASS" if passed else "FAIL"))
	finished.emit(passed, "\n".join(_lines))
	queue_free()


func _until(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().create_timer(0.1).timeout
	return true
