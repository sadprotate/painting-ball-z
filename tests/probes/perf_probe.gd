## Batch 06 performance probe: runs the real app (ui/app.tscn) windowed and prints comparable
## frame, memory and object measurements per phase. Use the same arguments before and after a change.
## Run (windowed, not headless; ENet keeps it offline and reproducible):
##   godot --path . --resolution 1280x720 res://tests/probes/perf_probe.tscn -- --profile=dev8 --provider=enet [--perf-uncapped] [--perf-sec=10]
##   --perf-uncapped   V-Sync off and no FPS limit for this run only (nothing saved): frame-time headroom.
##                     Without it the profile's saved video settings apply (V-Sync on by default): realistic CPU/GPU load.
##   --perf-role=host  host a lobby, write its code to <--perf-dir>/code.txt, start the match when a client is ready
##   --perf-role=client --perf-dir=<dir>  join that code, ready up, measure the match as a client
## Output lines: "PERF phase=<menu|lobby|match|match_walk> …" and "PERF_TIME <name>=<seconds>".
## CPU and GPU utilisation are sampled outside the process (tests/perf_run.ps1).
extends Node

var _sec := 10.0
var _role := "solo"
var _dir := ""


func _ready() -> void:
	MatchPhases.test_timings = {overview = 0.0, countdown = 0.0, round = 3600.0}  # PBZ-051: play at once (developer test timings)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--perf-sec="):
			_sec = float(arg.get_slice("=", 1))
		elif arg.begins_with("--perf-role="):
			_role = arg.get_slice("=", 1)
		elif arg.begins_with("--perf-dir="):
			_dir = arg.get_slice("=", 1)
	var t0 := Time.get_ticks_msec()
	add_child(load("res://ui/app.tscn").instantiate())
	while not Online.is_ready():
		if Time.get_ticks_msec() - t0 > 60000:
			_finish("provider not ready after 60 s", 2)
			return
		await get_tree().process_frame
	_time("provider_ready", t0)
	print("PERF_ENV screen=%d refresh_hz=%.0f window=%s vsync=%d max_fps=%d renderer=%s adapter=%s" % [
		DisplayServer.window_get_current_screen(), DisplayServer.screen_get_refresh_rate(DisplayServer.window_get_current_screen()),
		DisplayServer.window_get_size(), DisplayServer.window_get_vsync_mode(), Engine.max_fps,
		RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_name()])
	if "--perf-uncapped" in OS.get_cmdline_user_args():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	await get_tree().create_timer(2.0).timeout
	if _role != "client":
		await _measure("menu")
	if _role == "client":
		await _run_client()
	else:
		await _run_host()
	_finish("done", 0)


func _run_host() -> void:
	Session.host_lobby({name = "Perf lobby", public = false, capacity = 8, late_join = true})
	while Session.state != Session.State.LOBBY:
		await get_tree().process_frame
	if _dir != "":
		var f := FileAccess.open(_dir.path_join("code.txt"), FileAccess.WRITE)
		f.store_string(Session.lobby_code())
		f.close()
	await get_tree().create_timer(1.0).timeout
	await _measure("lobby")
	Session.set_ready(true)
	if _role == "host":
		var wait_until := Time.get_ticks_msec() + 60000
		while not Session.all_ready() or Session.connected_count() < 2:
			if Time.get_ticks_msec() > wait_until:
				_finish("client never became ready", 2)
				return
			await get_tree().process_frame
	await _start_and_measure_match()


func _run_client() -> void:
	var path := _dir.path_join("code.txt")
	var wait_until := Time.get_ticks_msec() + 60000
	while not FileAccess.file_exists(path):
		if Time.get_ticks_msec() > wait_until:
			_finish("no lobby code", 2)
			return
		await get_tree().create_timer(0.5).timeout
	var t0 := Time.get_ticks_msec()
	Session.join_by_code(FileAccess.get_file_as_string(path).strip_edges())
	while Session.state != Session.State.LOBBY:
		if Time.get_ticks_msec() - t0 > 30000:
			_finish("join timed out", 2)
			return
		await get_tree().process_frame
	_time("join", t0)
	Session.set_ready(true)
	t0 = Time.get_ticks_msec()
	while Session.state != Session.State.ACTIVE:
		await get_tree().process_frame
	_time("match_entered_after_ready", t0)
	await _measure_match()


func _start_and_measure_match() -> void:
	var t0 := Time.get_ticks_msec()
	MatchSetup.solo_cli = true  # PBZ-177: this probe starts alone (development-only solo start)
	Session.start_match()
	while Session.state != Session.State.ACTIVE:
		if Time.get_ticks_msec() - t0 > 60000:
			_finish("match never became active", 2)
			return
		await get_tree().process_frame
	_time("match_startup", t0)
	await _measure_match()


func _measure_match() -> void:
	await get_tree().create_timer(2.0).timeout
	var me := WorldSync.local_player()
	if me:
		me.input.scripted = true
	await _measure("match")
	if me:
		# Walk forward and turn slowly across the arena: footsteps, acoustics, animation, sync traffic.
		me.input.move = Vector2(0.0, 1.0)
		var turn := create_tween().set_loops()
		turn.tween_method(func(y: float) -> void: me.rotation.y = y, 0.0, TAU, 8.0)
		await _measure("match_walk")
		turn.kill()
		me.input.move = Vector2.ZERO


func _measure(phase: String) -> void:
	var frames := PackedFloat32Array()
	var phys := 0.0
	var n := 0
	var enet := _enet_host()
	if enet:
		enet.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		enet.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA)
	print("PERF_MARK %s start unix=%.3f" % [phase, Time.get_unix_time_from_system()])
	var end := Time.get_ticks_usec() + int(_sec * 1000000.0)
	var last := Time.get_ticks_usec()
	while Time.get_ticks_usec() < end:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		n += 1
	print("PERF_MARK %s end unix=%.3f" % [phase, Time.get_unix_time_from_system()])
	if enet:
		print("PERF_NET phase=%s sent_kbps=%.2f received_kbps=%.2f (ENet, all peers)" % [phase,
			enet.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) * 8.0 / 1000.0 / _sec,
			enet.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA) * 8.0 / 1000.0 / _sec])
	var sorted := frames.duplicate()
	sorted.sort()
	var total := 0.0
	for f in frames:
		total += f
	var mean := total / maxf(1.0, frames.size())
	var p99: float = sorted[mini(sorted.size() - 1, int(sorted.size() * 0.99))] if sorted.size() > 0 else 0.0
	var mx: float = sorted[sorted.size() - 1] if sorted.size() > 0 else 0.0
	var stutters := 0
	for f in frames:
		if f > mean * 2.0 and f > 20.0:
			stutters += 1
	print("PERF phase=%s fps=%.1f ft_mean_ms=%.2f ft_p99_ms=%.2f ft_max_ms=%.2f stutters=%d physics_step_ms=%.2f static_mem_mb=%.1f objects=%d nodes=%d orphans=%d draw_calls=%d primitives=%d vram_mb=%.1f" % [
		phase, 1000.0 / mean if mean > 0.0 else 0.0, mean, p99, mx, stutters, phys / maxf(1, n),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])


func _enet_host() -> ENetConnection:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return peer.host if peer and peer.host else null


func _time(name: String, t0: int) -> void:
	print("PERF_TIME %s=%.2f" % [name, (Time.get_ticks_msec() - t0) / 1000.0])


func _finish(text: String, code: int) -> void:
	print("PERF_RESULT %s %s" % ["PASS" if code == 0 else "FAIL", text])
	if Session.is_in_session():
		Session.leave()
	await get_tree().create_timer(1.0).timeout
	get_tree().quit(code)
