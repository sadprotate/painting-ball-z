## Windowed display and graphics check on this PC (Batch 06 Task 21). Drives only the game's own
## window through the same settings path as the Video and Graphics pages; never changes Windows
## display settings. Needs a real window (not --headless) and no display flags on the command line:
##   godot --path . res://tests/probes/display_probe.tscn -- --profile=dev8 --provider=none
## Windowed sizes, Borderless/Fullscreen and back, the 15 s confirmation timing out (automatic
## rollback), Keep/Revert, a saved monitor that is not connected, a saved size larger than the
## monitor, V-Sync, FPS limit (measured), render scale, every quality preset, anti-aliasing mode,
## shadow and ambient-occlusion level and bloom rendered for a few frames in a lit 3D scene.
## v1.1.0: window sizes up to the monitor size, drag-resize stored as a custom size, fullscreen
## resolution as 3D render size, F3 display line.
## Exit 0 = all checks passed. Restores the video and graphics defaults of the profile.
extends Node3D

var _failures := PackedStringArray()


func _ready() -> void:
	_build_scene()
	await _frames(10)
	if VideoSettings.display_locked():
		_check(false, "display not locked", "run without --headless and without display flags")
		return _finish()
	Settings.reset_category("video")
	Settings.reset_category("graphics")
	var window := get_window()
	var screens := DisplayServer.get_screen_count()
	print("DISPLAY screens=%d primary=%d screen=%s usable=%s refresh=%d" % [screens, DisplayServer.get_primary_screen(),
		DisplayServer.screen_get_size(VideoSettings.screen_index()), DisplayServer.screen_get_usable_rect(VideoSettings.screen_index()),
		VideoSettings.refresh_rate()])

	# Windowed sizes (stored directly: no confirmation path).
	for text in ["1280x720", "1024x768"]:
		Settings.set_setting("video/resolution", text)
		await _frames(10)
		var usable := DisplayServer.screen_get_usable_rect(VideoSettings.screen_index())
		var centred := absi(window.position.x - (usable.position.x + (usable.size.x - window.size.x) / 2)) <= 2
		_check(window.mode == Window.MODE_WINDOWED and window.size == VideoSettings.parse_resolution(text) and centred,
			"windowed %s" % text, "mode %d size %s pos %s" % [window.mode, window.size, window.position])

	# Resolution change through the menu path, no answer: reverts after the real 15 s countdown.
	VideoSettings.request_display_change("video/resolution", "1280x720")
	await _frames(10)
	_check(DisplayConfirm.is_open() and window.size == Vector2i(1280, 720), "pending resolution applied with confirmation", "%s" % window.size)
	var started := Time.get_ticks_msec()
	while DisplayConfirm.is_open() and Time.get_ticks_msec() - started < 20000:
		await get_tree().process_frame
	await _frames(10)
	_check(not DisplayConfirm.is_open() and window.size == Vector2i(1024, 768) and Settings.get_setting("video/resolution") == "1024x768",
		"automatic rollback after the countdown", "after %.1f s, size %s" % [(Time.get_ticks_msec() - started) / 1000.0, window.size])

	# v1.1.0: the monitor's own size is offered; drag-resizing stores a custom size in place.
	var desktop := VideoSettings.desktop_size()
	var offered := VideoSettings.resolution_choices()
	_check(offered.has(VideoSettings.size_text(desktop)) and offered.all(func(t: String) -> bool:
			var size := VideoSettings.parse_resolution(t)
			return size.x <= desktop.x and size.y <= desktop.y), "window sizes up to the monitor size", "%s on %s" % [offered, desktop])
	var before := window.position
	window.size = Vector2i(1100, 700)  # as if the player dragged the window edges
	await _wait(1.2)
	_check(Settings.get_setting("video/resolution") == "1100x700" and window.size == Vector2i(1100, 700) and window.position == before
		and VideoSettings.resolution_label("1100x700").contains("custom"), "drag-resized window stored as a custom size, not moved",
		"%s, size %s, position %s (was %s)" % [Settings.get_setting("video/resolution"), window.size, window.position, before])
	Settings.set_setting("video/resolution", "1024x768")
	await _frames(10)

	# Borderless (kept), Fullscreen (reverted -> Borderless), back to Windowed (kept).
	var screen_size := DisplayServer.screen_get_size(VideoSettings.screen_index())
	VideoSettings.request_display_change("video/display_mode", "borderless")
	await _wait(1.0)
	_check(window.mode == Window.MODE_FULLSCREEN and window.size == screen_size, "borderless covers the monitor", "mode %d size %s" % [window.mode, window.size])
	DisplayConfirm.current().finish(true)
	var lower: Array = VideoSettings.fullscreen_choices()
	if lower.size() > 1:
		Settings.set_setting("video/fullscreen_resolution", lower[1])
		await _frames(5)
		var factor := VideoSettings.fullscreen_factor_for(lower[1], screen_size)
		_check(factor < 1.0 and is_equal_approx(get_viewport().scaling_3d_scale, factor) and window.size == screen_size
			and VideoSettings.diagnostics_text().contains("3D %s" % lower[1]), "fullscreen resolution %s renders the 3D view at that size" % lower[1],
			"scale %.3f, window %s, %s" % [get_viewport().scaling_3d_scale, window.size, VideoSettings.diagnostics_text()])
		Settings.set_setting("video/fullscreen_resolution", "native")
		await _frames(5)
		_check(is_equal_approx(get_viewport().scaling_3d_scale, 1.0), "native fullscreen resolution", "%.3f" % get_viewport().scaling_3d_scale)
	VideoSettings.request_display_change("video/display_mode", "fullscreen")
	await _wait(1.0)
	_check(window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN and window.size == screen_size, "fullscreen", "mode %d size %s" % [window.mode, window.size])
	DisplayConfirm.current().finish(false)
	await _wait(1.0)
	_check(window.mode == Window.MODE_FULLSCREEN and Settings.get_setting("video/display_mode") == "borderless", "Revert returns to borderless",
		"mode %d" % window.mode)
	VideoSettings.request_display_change("video/display_mode", "windowed")
	await _wait(1.0)
	var moved := window.position + Vector2i(37, 23)
	window.position = moved  # the player moves the window while the confirmation is open
	await _frames(5)
	DisplayConfirm.current().finish(true)
	await _frames(10)
	_check(window.mode == Window.MODE_WINDOWED and window.size == Vector2i(1024, 768), "back to windowed with the saved size",
		"mode %d size %s" % [window.mode, window.size])
	_check(window.position == moved, "B06-U17: Keep Changes leaves a moved window where it is", "position %s, moved to %s" % [window.position, moved])

	# A saved monitor that is not connected, and a saved size larger than the monitor.
	Settings.set_setting("video/monitor", screens)
	await _frames(10)
	_check(VideoSettings.screen_index() == DisplayServer.get_primary_screen() and window.current_screen == VideoSettings.screen_index(),
		"missing monitor falls back to the primary", "index %d, window on %d" % [VideoSettings.screen_index(), window.current_screen])
	Settings.set_setting("video/monitor", 0)
	await _frames(10)
	if screens > 1:  # v1.1.0: a real second monitor (windowed, then borderless there, then back)
		var other := 1 if VideoSettings.screen_index() == 0 else 0
		VideoSettings.request_display_change("video/monitor", other)
		await _wait(1.0)
		var rect := Rect2i(DisplayServer.screen_get_position(other), DisplayServer.screen_get_size(other))
		_check(window.current_screen == other and rect.encloses(Rect2i(window.position, window.size)), "window moved to monitor %d" % (other + 1),
			"screen %d, window %s %s, monitor %s" % [window.current_screen, window.position, window.size, rect])
		DisplayConfirm.current().finish(true)
		VideoSettings.request_display_change("video/display_mode", "borderless")
		await _wait(1.0)
		_check(window.mode == Window.MODE_FULLSCREEN and window.current_screen == other and Rect2i(window.position, window.size) == rect,
			"borderless covers monitor %d" % (other + 1), "position %s size %s, monitor %s" % [window.position, window.size, rect])
		DisplayConfirm.current().finish(false)
		await _wait(1.0)
		VideoSettings.request_display_change("video/monitor", 0)
		await _wait(1.0)
		DisplayConfirm.current().finish(true)
		await _frames(10)
		_check(window.current_screen == VideoSettings.screen_index() and window.mode == Window.MODE_WINDOWED, "back to monitor 1, windowed",
			"screen %d mode %d" % [window.current_screen, window.mode])
	Settings.set_setting("video/resolution", "7680x4320")
	await _frames(10)
	var limit := VideoSettings.desktop_size()
	_check(window.size.x <= limit.x and window.size.y <= limit.y and window.mode == Window.MODE_WINDOWED,
		"oversized saved resolution fits the monitor", "size %s, limit %s" % [window.size, limit])
	Settings.set_setting("video/resolution", "1280x720")
	await _frames(10)

	# V-Sync, FPS limit (measured with V-Sync off), render scale.
	Settings.set_setting("video/vsync", false)
	await _frames(5)
	_check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED, "V-Sync off", "")
	Settings.set_setting("video/fps_limit", 30)
	var fps := await _measure_fps(2.0)
	_check(Engine.max_fps == 30 and fps <= 33.0 and fps >= 20.0, "FPS limit 30", "%.1f FPS" % fps)
	Settings.set_setting("video/fps_limit", 0)
	var free_fps := await _measure_fps(2.0)
	print("INFO unlimited, V-Sync off: %.0f FPS" % free_fps)
	Settings.set_setting("video/vsync", true)
	await _frames(5)
	_check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED, "V-Sync on", "")
	var vsync_fps := await _measure_fps(2.0)
	# A window is presented by the Windows compositor, which runs at the fastest connected monitor's
	# rate when monitors differ (v1.1.0: measured 180 FPS on a 60 Hz monitor beside a 240 Hz one).
	var fastest := VideoSettings.refresh_rate()
	for i in DisplayServer.get_screen_count():
		fastest = maxi(fastest, roundi(DisplayServer.screen_get_refresh_rate(i)))
	_check(fastest <= 0 or vsync_fps <= fastest + 3, "V-Sync caps at the refresh rate (fastest monitor in a window)",
		"%.1f FPS; selected monitor %d Hz, fastest %d Hz" % [vsync_fps, VideoSettings.refresh_rate(), fastest])
	Settings.set_setting("video/render_scale", 0.5)
	await _frames(5)
	_check(is_equal_approx(get_viewport().scaling_3d_scale, 0.5) and get_viewport().scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR,
		"render scale 50 % (bilinear)", "%.2f" % get_viewport().scaling_3d_scale)
	Settings.set_setting("video/render_scale", 1.0)

	# Graphics: presets and every individual option rendered for a few frames.
	var env := (find_child("Env", true, false) as WorldEnvironment).environment
	for preset in ["low", "medium", "high", "ultra"]:
		Settings.set_setting("graphics/preset", preset)
		await _frames(5)
		var expect: Dictionary = GraphicsSettings.PRESETS[preset]
		var aa := str(expect["graphics/anti_aliasing"])
		var msaa := Viewport.MSAA_4X if aa == "msaa4" else (Viewport.MSAA_2X if aa == "msaa2" else Viewport.MSAA_DISABLED)
		var shadow: Dictionary = GraphicsSettings.SHADOWS[expect["graphics/shadow_quality"]]
		_check(get_viewport().msaa_3d == msaa and get_viewport().positional_shadow_atlas_size == int(shadow.positional)
			and env.ssao_enabled == (expect["graphics/ambient_occlusion"] != "off") and env.glow_enabled == bool(expect["graphics/bloom"]),
			"preset %s applied and rendered" % preset, "msaa %d atlas %d ssao %s glow %s" % [get_viewport().msaa_3d,
			get_viewport().positional_shadow_atlas_size, env.ssao_enabled, env.glow_enabled])
	for aa in ["off", "fxaa", "smaa", "msaa2", "msaa4", "taa"]:
		Settings.set_setting("graphics/anti_aliasing", aa)
		await _frames(5)
		var vp := get_viewport()
		var ok: bool = (vp.use_taa == (aa == "taa")) and (vp.screen_space_aa == (Viewport.SCREEN_SPACE_AA_FXAA if aa == "fxaa"
			else (Viewport.SCREEN_SPACE_AA_SMAA if aa == "smaa" else Viewport.SCREEN_SPACE_AA_DISABLED)))
		_check(ok, "anti-aliasing %s" % aa, "")
	for q in ["low", "medium", "high", "ultra"]:
		Settings.set_setting("graphics/shadow_quality", q)
		await _frames(5)
		_check(get_viewport().positional_shadow_atlas_size == int(GraphicsSettings.SHADOWS[q].positional), "shadow quality %s" % q, "")
	for ao in ["off", "low", "medium", "high"]:
		Settings.set_setting("graphics/ambient_occlusion", ao)
		await _frames(5)
		_check(env.ssao_enabled == (ao != "off"), "ambient occlusion %s" % ao, "")
	_check(Settings.get_setting("graphics/preset") == "custom", "individual changes select Custom", str(Settings.get_setting("graphics/preset")))
	for bloom in [true, false]:
		Settings.set_setting("graphics/bloom", bloom)
		await _frames(5)
		_check(env.glow_enabled == bloom, "bloom %s" % ("on" if bloom else "off"), "")
	_finish()


func _finish() -> void:
	Settings.reset_category("graphics")
	Settings.reset_category("video")
	Settings.save_now()
	print("DISPLAY_PROBE %d failures %s" % [_failures.size(), str(_failures)])
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit(0 if _failures.is_empty() else 1)


func _build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.2, 0.22)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.3, 0.3)
	var world_env := WorldEnvironment.new()
	world_env.name = "Env"
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sun)
	var lamp := OmniLight3D.new()
	lamp.shadow_enabled = true
	lamp.position = Vector3(1.5, 2.0, 1.0)
	lamp.omni_range = 8.0
	add_child(lamp)
	for i in 5:
		var box := MeshInstance3D.new()
		box.mesh = BoxMesh.new()
		box.position = Vector3(i * 1.2 - 2.4, 0.5, -i * 0.6)
		add_child(box)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	(floor_mesh.mesh as PlaneMesh).size = Vector2(20, 20)
	add_child(floor_mesh)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 2.5, 5.0)
	camera.rotation_degrees = Vector3(-20, 0, 0)
	add_child(camera)
	camera.current = true
	GraphicsSettings.apply_all()


func _measure_fps(seconds: float) -> float:
	await _frames(5)
	var start := Time.get_ticks_usec()
	var count := 0
	while Time.get_ticks_usec() - start < int(seconds * 1000000.0):
		await get_tree().process_frame
		count += 1
	return count / ((Time.get_ticks_usec() - start) / 1000000.0)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _check(ok: bool, label: String, detail: String) -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		_failures.append(label)
