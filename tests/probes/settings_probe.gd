## Persistence check across two launches of the same profile.
## godot --headless --path . res://tests/probes/settings_probe.tscn -- --profile=dev6 --set
## godot --headless --path . res://tests/probes/settings_probe.tscn -- --profile=dev6 --check   (exit 0 = persisted)
extends Node


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--set" in args:
		Audio.set_volume("Music", 0.3)
		Audio.set_volume("UI", 0.0)
		var error := Settings.set_player_name("  Probe   Näme!! ")
		print("SETTINGS set: name error='%s' name='%s'" % [error, Settings.get_player_name()])
		get_tree().quit(0)
		return
	var music_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))
	var ui_muted := AudioServer.is_bus_mute(AudioServer.get_bus_index("UI"))
	var ok := is_equal_approx(Audio.get_volume("Music"), 0.3) and absf(music_db - linear_to_db(0.3)) < 0.01 \
			and ui_muted and Settings.get_player_name() == "Probe Näme" and AudioServer.bus_count == 6
	print("SETTINGS check: music=%.2f (%.2f dB) ui_muted=%s name='%s' buses=%d -> %s" % [
		Audio.get_volume("Music"), music_db, ui_muted, Settings.get_player_name(), AudioServer.bus_count, "PASS" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)
