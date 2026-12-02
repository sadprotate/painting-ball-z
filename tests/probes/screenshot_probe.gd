## Runs the real app (ui/app.tscn), optionally drives it, and saves one PNG of the window.
## Run (not headless): godot --path . res://tests/probes/screenshot_probe.tscn -- --shot=<png> [--shot-host] [--shot-match] [--shot-diag] [--provider=enet]
## --shot-match hosts alone and starts the match. Then, in order:
##   --shot-hud                 fill the HUD with sample values (prompt, stamina, notice)
##   --shot-pos=x,y,z           move the local player (--shot-yaw=deg, --shot-pitch=deg)
##   --shot-use=id[;id...]      host-side use of entities by net_id (doors, switches)
##   --shot-hold                pick up the beach ball      --shot-flashlight   flashlight on
##   --shot-tp                  third-person view           --shot-read         read the sign in view
extends Node


func _ready() -> void:
	var shot := ""
	var host := false
	var diag := "--shot-diag" in OS.get_cmdline_user_args()
	var match_shot := "--shot-match" in OS.get_cmdline_user_args()
	var opts := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot-"):
			opts[arg.get_slice("=", 0)] = arg.get_slice("=", 1) if arg.contains("=") else "true"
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
	if match_shot:
		Session.host_lobby({name = "Screenshot match", public = false, capacity = 4, late_join = false})
		await get_tree().create_timer(1.5).timeout
		Session.set_ready(true)
		await get_tree().create_timer(0.5).timeout
		Session.start_match()
		while Session.state != Session.State.ACTIVE:
			await get_tree().process_frame
		await get_tree().create_timer(1.5).timeout
		var me := WorldSync.local_player()
		me.input.scripted = true
		if opts.has("--shot-pos"):
			var p := (opts["--shot-pos"] as String).split_floats(",")
			WorldSync.teleport_player(me.user_id, Vector3(p[0], p[1], p[2]), deg_to_rad(float(opts.get("--shot-yaw", "0"))))
			me.pitch = deg_to_rad(float(opts.get("--shot-pitch", "0")))
			await get_tree().create_timer(0.5).timeout
		for id in str(opts.get("--shot-use", "")).split(";", false):
			for entity in WorldSync.entities:
				if str(entity.get("net_id")) == id:
					entity.host_interact(me)
		if opts.has("--shot-hold"):
			for entity in WorldSync.entities:
				if entity is NetProp:
					entity.host_interact(me)
					break
		if opts.has("--shot-flashlight"):
			me.input.press("flashlight")
		if opts.has("--shot-tp"):
			me.set_third_person(true)
		if opts.has("--shot-read"):
			await get_tree().create_timer(0.3).timeout
			me.input.press("interact")
		if opts.has("--shot-hud"):
			me.interaction_prompt = "Open door"
			me.stamina.value = 40.0
			App.instance.hud().show_notice("Returned to a spawn point (out of bounds).")
		await get_tree().create_timer(1.5).timeout
	if diag:
		var toggle := InputEventAction.new()
		toggle.action = &"toggle_diagnostics"
		toggle.pressed = true
		Input.parse_input_event(toggle)
		await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot)
	print("SHOT saved ", shot)
	Audio.stop_all()  # release playing streams before exit (no leak report)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()
