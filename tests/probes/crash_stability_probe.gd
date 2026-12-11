extends Node
## Focused renderer lifecycle regression; run windowed with the original D3D12 driver.
## <godot> --path . res://tests/probes/crash_stability_probe.tscn -- --profile=crash01 --provider=none
## Headless runs check script lifecycle only; they do not validate native rendering.

class ErrorCounter extends Logger:
	var count := 0

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, _error_type: int, backtraces: Array[ScriptBacktrace]) -> void:
		count += 1
		if count <= 3:
			print("CRASH_PROBE ERROR %s %s:%d %s %s" % [function, file, line, code, rationale])
			for trace in backtraces:
				print(trace.format())

	func _log_message(_message: String, _error: bool) -> void:
		pass

var _errors := ErrorCounter.new()

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	OS.add_logger(_errors)
	Engine.max_fps = 60
	print("CRASH_PROBE renderer=%s driver=%s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()])
	var scene := load("res://game/player/player.tscn") as PackedScene
	for cycle in 4:
		var world := Node3D.new()
		add_child(world)
		var camera := Camera3D.new()
		world.add_child(camera)
		camera.position = Vector3(0, 2, 7)
		camera.current = true
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-45, 20, 0)
		world.add_child(light)
		var players: Array[PlayerCharacter] = []
		for i in 4:
			var player := scene.instantiate() as PlayerCharacter
			player.setup("crash_probe%d" % i, false)
			world.add_child(player)
			player.set_physics_process(false)
			player.position.x = float(i) * 1.6 - 2.4
			player.set_aura(i + 4)
			player.set_protected(true)
			player.set_protection_left(0.75)
			var paint := CharacterPaint.of(player)
			paint.add_hit(player.global_position + Vector3(0, 1.7, 0.2), Color.RED, "probe/head")
			paint.add_hit(player.rig.muzzle_position(), Color.BLUE, "probe/marker")
			paint.update_fade(PaintMarks._now() + 40.0)
			players.append(player)
		for frame in 12:
			await get_tree().process_frame
		for player in players:
			# Shop equipment rebuilds and replicated aura/protection changes.
			player.rig.set_equipment(Loadout.from_levels({BalanceIds.Upgrade.MARKER_TIER: cycle + 1}))
			if CharacterPaint.of(player).count() != 1:
				push_error("Equipment rebuild must retire marker paint while preserving body paint.")
			player.set_aura(7)
			player.set_protected(false)
			player.set_protected(true)
		for frame in 12:
			for player in players:
				CharacterPaint.of(player).update_fade(PaintMarks._now() + 40.0)
			await get_tree().process_frame
		world.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		print("CRASH_PROBE cycle=%d errors=%d" % [cycle, _errors.count])
	var menu := MenuWorld.new()
	add_child(menu)
	menu.running = false
	for frame in 30:
		menu.step(0.5)
		await get_tree().process_frame
	menu.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	await Audio.shutdown()
	OS.remove_logger(_errors)
	print("CRASH_PROBE %s errors=%d" % ["PASS" if _errors.count == 0 else "FAIL", _errors.count])
	get_tree().quit(0 if _errors.count == 0 else 1)
