## Starts the app's online services headlessly and reports the outcome.
## Run: godot --headless --path . res://tests/probes/online_probe.tscn [-- --profile=dev1]
## Exit code 0 = signed in (READY), 2 = failed, 3 = no result within 60 s.
## Batch 06 Task 08 options:
##   --quit-after-ms=N  quits N ms after launch whatever the state (an interrupted sign-in must shut
##                      down cleanly); exit 0 unless the probe itself fails.
##   --retry=same       after a failure, presses Retry once (same configuration) and reports again.
##   --retry=default    after a failure, restores online/eos_credentials_path to the project default
##                      (the configuration was "fixed") and presses Retry once.
extends Node


func _ready() -> void:
	var quit_after := -1
	var retry := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quit-after-ms="):
			quit_after = int(arg.get_slice("=", 1))
		elif arg.begins_with("--retry="):
			retry = arg.get_slice("=", 1)
	var start := Time.get_ticks_msec()
	await _wait(start + (quit_after if quit_after >= 0 else 60000), quit_after < 0)
	_report()
	if retry != "" and Online.provider.status == NetworkProvider.Status.FAILED:
		if retry == "default":
			ProjectSettings.set_setting("online/eos_credentials_path",
				ProjectSettings.property_get_revert("online/eos_credentials_path"))
		print("PROBE retry (%s)" % retry)
		Online.retry()
		await get_tree().process_frame
		await _wait(Time.get_ticks_msec() + 60000, true)
		_report()
	var p := Online.provider
	var code := 0 if p.status == NetworkProvider.Status.READY else (2 if p.status == NetworkProvider.Status.FAILED else 3)
	if quit_after >= 0:
		print("PROBE interrupted after %d ms" % (Time.get_ticks_msec() - start))
		code = 0
	get_tree().quit(code)


func _wait(deadline: int, stop_on_result: bool) -> void:
	while Time.get_ticks_msec() < deadline:
		var status: int = Online.provider.status
		if stop_on_result and (status == NetworkProvider.Status.READY or status == NetworkProvider.Status.FAILED):
			return
		await get_tree().process_frame


func _report() -> void:
	var p := Online.provider
	print("PROBE profile=%s status=%s puid=%s message=%s" % [
		Profile.display_name(), NetworkProvider.Status.keys()[p.status], p.local_user_id, p.status_message])
