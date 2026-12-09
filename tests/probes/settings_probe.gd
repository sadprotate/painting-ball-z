## Persistence check across two launches of the same profile.
## godot --headless --path . res://tests/probes/settings_probe.tscn -- --profile=dev6 --set
## godot --headless --path . res://tests/probes/settings_probe.tscn -- --profile=dev6 --check   (exit 0 = persisted)
## Batch 03: also voice settings (mode, gain, threshold, push-to-talk binding, incoming voice
## volume, per-player volume and mute) and the runtime microphone capture bus.
## Painting Ball Z (PBZ-009): voice is retired; with communication/voice_enabled off the probe
## checks instead that the push-to-talk action no longer exists (the Voice bus stays internal).
extends Node

const LAYOUT_BUSES: PackedStringArray = ["Master", "Music", "UI", "Effects", "Ambience", "Voice", "Announcer"]
const PROBE_PLAYER := "probe-player-0001"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var gain := clampf(6.0, Voice.config.gain_min_db, Voice.config.gain_max_db)
	var threshold := clampf(Voice.config.threshold_min_db + 5.0, Voice.config.threshold_min_db, Voice.config.threshold_max_db)
	if "--set" in args:
		Audio.set_volume("Music", 0.3)
		Audio.set_volume("UI", 0.0)
		Audio.set_volume("Voice", 0.6)
		var error := Settings.set_player_name("  Probe   Näme!! ")
		Voice.set_mode(Voice.Mode.PUSH_TO_TALK)
		Voice.set_gain_db(gain)
		Voice.set_threshold_db(threshold)
		if Product.voice_enabled():
			var button := InputEventMouseButton.new()
			button.button_index = MOUSE_BUTTON_XBUTTON1
			Voice.set_ptt_event(button)
		Voice.set_player_volume(PROBE_PLAYER, 1.5)
		Voice.set_player_muted(PROBE_PLAYER, true)
		print("SETTINGS set: name error='%s' name='%s'" % [error, Settings.get_player_name()])
		get_tree().quit(0)
		return
	var music_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))
	var ui_muted := AudioServer.is_bus_mute(AudioServer.get_bus_index("UI"))
	var audio_ok := is_equal_approx(Audio.get_volume("Music"), 0.3) and absf(music_db - linear_to_db(0.3)) < 0.01 \
			and ui_muted and is_equal_approx(Audio.get_volume("Voice"), 0.6) and Settings.get_player_name() == "Probe Näme"
	# Exactly the six layout buses: since round 4 the microphone is read directly from the audio
	# driver, without the capture bus created at startup from Batch 03 Task 07 to round 3.
	var buses_ok := Array(LAYOUT_BUSES).all(func(b: String) -> bool: return AudioServer.get_bus_index(b) != -1) \
			and AudioServer.bus_count == LAYOUT_BUSES.size()
	# Batch 05: push-to-talk is a keybind ([primary, secondary]); the Input Map also holds its
	# controller binding (LB), so check the stored keyboard binding and that the event is mapped.
	var prefs := Voice.player_prefs(PROBE_PLAYER)
	var voice_ok := Voice.mode() == Voice.Mode.PUSH_TO_TALK \
			and is_equal_approx(Voice.gain_db(), gain) and is_equal_approx(Voice.threshold_db(), threshold) \
			and is_equal_approx(float(prefs.volume), 1.5) and bool(prefs.muted)
	if Product.voice_enabled():
		var ptt := InputActions.keyboard_bindings(&"push_to_talk")
		var xbutton := InputEventMouseButton.new()
		xbutton.button_index = MOUSE_BUTTON_XBUTTON1
		voice_ok = voice_ok and Voice.consent() == "granted" and ptt[0] == "mouse:%d" % MOUSE_BUTTON_XBUTTON1 \
				and ptt[1] == "" and InputMap.action_has_event(&"push_to_talk", xbutton)
	else:
		voice_ok = voice_ok and not InputMap.has_action(&"push_to_talk")
	var ok := audio_ok and buses_ok and voice_ok
	print("SETTINGS check: music=%.2f (%.2f dB) ui_muted=%s name='%s' buses=%d (%s) voice=%s -> %s" % [
		Audio.get_volume("Music"), music_db, ui_muted, Settings.get_player_name(), AudioServer.bus_count,
		"ok" if buses_ok else "unexpected", "ok" if voice_ok else "NOT persisted", "PASS" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)
