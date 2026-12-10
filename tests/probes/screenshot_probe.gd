## Runs the real app (ui/app.tscn), optionally drives it, and saves one PNG of the window.
## Run (not headless): godot --path . res://tests/probes/screenshot_probe.tscn -- --shot=<png> [--shot-host] [--shot-match] [--shot-diag] [--provider=enet]
## --shot-match hosts alone and starts the match. Then, in order:
##   --shot-hud                 fill the HUD with sample values (prompt, notice)
##   --shot-pos=x,y,z           move the local player (--shot-yaw=deg, --shot-pitch=deg)
##   --shot-use=id[;id...]      host-side use of entities by net_id (doors, switches)
##   --shot-hold                pick up the beach ball      --shot-flashlight   flashlight on
##   --shot-tp                  external review camera      --shot-read         read the sign in view
##   --shot-nohud               hide the HUD                --shot-stats        print image luminance
##   --shot-escape              open the Escape menu
##   --shot-players             Player Management with two sample players and a sample vote
##   --shot-away                with --shot-players: the second sample player is reconnecting (Batch 04)
##   --shot-other=x,y,z,yaw     another (remote-mode) player there with its flashlight on
##   --shot-other=ahead         another player 5 m ahead, facing the camera (nameplate check)
##   --shot-chat                send a message, show a sample received one, open chat with typed text
##   --shot-fire[=air]          hold fire at 20 shots/s during the capture: CO2 vapour (PBZ-036), or none with =air
## With --shot-host:
##   --shot-groups              three sample players with teams, colours, a party, an invitation and a team message
## Any state (main menu, --shot-host lobby or --shot-match):
##   --shot-settings=Audio|Voice  open Settings on that tab   --shot-mic-test  start the microphone test
##   --shot-saved                 save the Music volume again (footer shows "Saved")
extends Node


func _ready() -> void:
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3600.0}  # PBZ-051: play at once (developer test timings)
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
		if opts.has("--shot-groups"):
			_sample_groups()
		Session.set_ready(true)
		await get_tree().create_timer(1.0).timeout
	if match_shot:
		Session.host_lobby({name = "Screenshot match", public = false, capacity = 4, late_join = false})
		await get_tree().create_timer(1.5).timeout
		Session.set_ready(true)
		await get_tree().create_timer(0.5).timeout
		MatchSetup.solo_cli = true  # PBZ-177: this probe starts alone (development-only solo start)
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
		if opts.has("--shot-other"):
			var other := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
			other.setup("shot-other", false)
			other.display_order = 2
			get_tree().current_scene.add_child(other)
			if opts["--shot-other"] == "ahead":
				other.global_position = me.global_position - me.global_basis.z * 5.0
				other.rotation.y = me.rotation.y + PI
			else:
				var o := (opts["--shot-other"] as String).split_floats(",")
				other.global_position = Vector3(o[0], o[1], o[2])
				other.rotation.y = deg_to_rad(o[3])
				other.set_flashlight(true)
			if other.nameplate:
				other.nameplate.text = "Sample Player"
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
		if opts.has("--shot-tp"):  # art review only (no third-person view since PBZ-010)
			me.rig.set_view_mode(false)
			var review := Camera3D.new()
			me.add_child(review)
			review.position = Vector3(0.4, 1.9, 2.8)
			review.look_at(me.global_position + Vector3(0, 1.2, 0))
			review.current = true
		if opts.has("--shot-read"):
			await get_tree().create_timer(0.3).timeout
			me.input.press("interact")
		if opts.has("--shot-hud"):
			me.interaction_prompt = "Open door"
			App.instance.hud().show_notice("Returned to a spawn point (out of bounds).")
		if opts.has("--shot-nohud"):
			App.instance.hud().visible = false
		if opts.has("--shot-escape"):
			App.instance._open_escape_menu()
		if opts.has("--shot-players"):
			for i in 2:
				var id := "sample-%d" % i
				Session.roster[id] = {user_id = id, peer_id = 1000 + i, name = ["Sample Player", "Another Player"][i], ready = true,
					host = false, loaded = true, muted = i == 1, order = 10 + i, spawn = 3 + i,
					away = i == 1 and "--shot-away" in OS.get_cmdline_user_args()}
				Session.pings[id] = 40 + 25 * i
			Session.roster_changed.emit()
			Admin._apply_vote({id = 9, target = "sample-0", target_name = "Sample Player", initiator = "sample-1",
				initiator_name = "Another Player", required = 2, yes = 1, no = 0, remaining_ms = 24000,
				eligible = Session.roster.keys(), voted = ["sample-1"]})
			App.instance.open_player_panel()
		if opts.has("--shot-chat"):
			Session.send_chat("Hello from the match chat.")
			Session.chat_received.emit({kind = "player", user_id = "sample-0", name = "Sample Player", text = "Received from far away."})
			var chat := App.instance.hud().chat
			chat.open()
			chat._field.text = "Typing a reply"
			chat._field.caret_column = chat._field.text.length()
		if opts.has("--shot-fire"):  # PBZ-036: rapid fire, so the capture shows the pooled vapour
			var levels := {BalanceIds.Upgrade.MARKER_TIER: 6, BalanceIds.Upgrade.ELECTRIC_FEED: 1}
			if str(opts["--shot-fire"]) == "air":
				levels[BalanceIds.Upgrade.COMPRESSED_AIR] = 1
			Builds.set_levels(Session.local_user_id(), levels)
			me.input.scripted = true
			me.input.fire = true
		await get_tree().create_timer(1.5).timeout
	if opts.has("--shot-settings"):
		App.instance.open_settings()
		await get_tree().create_timer(0.3).timeout
		var settings: SettingsPanel = App.instance._settings
		settings.show_category(str(opts["--shot-settings"]).to_lower() if opts["--shot-settings"] != "true" else "voice")
		if opts.has("--shot-mic-test"):
			Voice.set_mic_test(true)
		if opts.has("--shot-saved"):
			Audio.set_volume("Music", Audio.get_volume("Music"))
		await get_tree().create_timer(0.8).timeout
	if diag:
		var toggle := InputEventAction.new()
		toggle.action = &"toggle_diagnostics"
		toggle.pressed = true
		Input.parse_input_event(toggle)
		await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(shot)
	print("SHOT saved ", shot)
	if opts.has("--shot-stats"):
		_print_stats(image)
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit()


## Luminance of the frame (Rec. 709, sRGB values 0..1) on a 1/4-size copy: mean, 99th percentile,
## maximum and the share of pixels brighter than 0.02 (visible), for lighting checks.
func _print_stats(image: Image) -> void:
	var small := image.duplicate() as Image
	small.resize(image.get_width() / 4, image.get_height() / 4, Image.INTERPOLATE_BILINEAR)
	var values := PackedFloat32Array()
	var bright := 0
	for y in small.get_height():
		for x in small.get_width():
			var c := small.get_pixel(x, y)
			var lum := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			values.append(lum)
			if lum > 0.02:
				bright += 1
	values.sort()
	var total := 0.0
	for v in values:
		total += v
	print("STATS mean=%.4f p50=%.4f p99=%.4f max=%.4f visible=%.1f%%" % [total / values.size(),
			values[values.size() / 2], values[int(values.size() * 0.99)], values[values.size() - 1],
			100.0 * bright / values.size()])


## Sample lobby groups (v1.1.0): three fake players (no connection), a party with the local player
## as leader, an invitation from another party and one team message.
func _sample_groups() -> void:
	var me := Session.local_user_id()
	var names := ["Sample Player With A Long Name", "Ann", "Bo"]
	for i in names.size():
		Session._add_roster_entry("sample-%d" % i, 10 + i, names[i], false)
	Groups._host_reconcile()
	Groups._host_request(me, Groups.Op.CREATE_PARTY, null, null)
	Groups._host_request(me, Groups.Op.INVITE, "sample-1", null)
	Groups._host_request("sample-1", Groups.Op.RESPOND, Groups.party_of(me), true)
	Groups._host_request("sample-2", Groups.Op.INVITE, me, null)
	Groups._host_request(me, Groups.Op.SET_COLOR, 4, null)
	Session.roster["sample-0"].ready = true
	Session.send_chat("Hello, team.", "team")
