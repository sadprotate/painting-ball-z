## Runs the real app (ui/app.tscn), optionally drives it, and saves one PNG of the window.
## Run (not headless): godot --path . res://tests/probes/screenshot_probe.tscn -- --shot=<png> [--shot-host] [--shot-diag] [--provider=enet]
extends Node


func _ready() -> void:
	var shot := ""
	var host := false
	var diag := "--shot-diag" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot = arg.get_slice("=", 1)
		host = host or arg == "--shot-host"
	add_child(load("res://ui/app.tscn").instantiate())
	await get_tree().create_timer(2.0).timeout
	if host:
		Session.host_lobby({name = "Screenshot lobby", public = false, capacity = 4, late_join = false})
		await get_tree().create_timer(1.5).timeout
		Session.send_chat("Hello from the lobby chat.")
		Session.set_ready(true)
		await get_tree().create_timer(1.0).timeout
	if diag:
		var toggle := InputEventAction.new()
		toggle.action = &"toggle_diagnostics"
		toggle.pressed = true
		Input.parse_input_event(toggle)
		await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot)
	print("SHOT saved ", shot)
	get_tree().quit()
