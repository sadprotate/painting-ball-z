## Starts the app's online services headlessly and reports the outcome.
## Run: godot --headless --path . res://tests/probes/online_probe.tscn [-- --profile=dev1]
## Exit code 0 = signed in (READY), 2 = failed, 3 = no result within 60 s.
extends Node


func _ready() -> void:
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		var status: int = Online.provider.status
		if status == NetworkProvider.Status.READY or status == NetworkProvider.Status.FAILED:
			break
		await get_tree().create_timer(0.25).timeout
	var p := Online.provider
	print("PROBE profile=%s status=%s puid=%s message=%s" % [
		Profile.display_name(), NetworkProvider.Status.keys()[p.status], p.local_user_id, p.status_message])
	var code := 0 if p.status == NetworkProvider.Status.READY else (2 if p.status == NetworkProvider.Status.FAILED else 3)
	get_tree().quit(code)
