## Prints the selected profile, holds the lock for a few seconds, then quits.
## Run several at once: godot --headless --path . res://tests/probes/profile_probe.tscn -- --profile=auto
extends Node


func _ready() -> void:
	print("PROBE profile=%s locked_elsewhere=%s error=%s" % [Profile.display_name(), Profile.is_locked_elsewhere, Profile.startup_error])
	await get_tree().create_timer(4.0).timeout
	get_tree().quit()
