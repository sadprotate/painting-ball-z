## Headless movement checks for the local PlayerCharacter on a generated test course.
## Run: godot --headless --fixed-fps 60 --path . res://tests/probes/player_probe.tscn -- --profile=dev7 --provider=none
## Exit 0 = all checks passed. Prints one line per check with the measured values.
extends Node3D

const FPS := 60.0

var player: PlayerCharacter
var cfg: PlayerConfig
var _failures := PackedStringArray()
var _steps := 0
var _step_gaits: Array[int] = []
var _landings: Array[float] = []


func _ready() -> void:
	_build_course()
	cfg = PlayerConfig.load_default()
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("probe-user", true, cfg)
	player.input.scripted = true
	add_child(player)
	player.footstep.connect(func(_foot: int, gait: int) -> void:
		_steps += 1
		_step_gaits.append(gait))
	player.landed.connect(func(s: float) -> void: _landings.append(s))
	await _run()
	print("PLAYER_PROBE %d failures %s" % [_failures.size(), str(_failures)])
	Audio.stop_all()  # release playing streams before exit (no leak report)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	await _place(Vector3(0, 0.05, 0))
	await _frames(30)
	_check(player.grounded, "grounded on spawn", "y=%.3f" % player.global_position.y)

	# Walk forward, then diagonal (must not be faster).
	player.input.move = Vector2(0, 1)
	await _frames(90)
	var walk := player.horizontal_speed()
	_check(absf(walk - cfg.walk_speed) < 0.05, "walk speed", "%.2f m/s" % walk)
	_steps = 0
	await _frames(120)
	_check(_steps >= 3 and _steps <= 6, "walk footsteps in 2 s", "%d steps" % _steps)
	player.input.move = Vector2(1, 1)
	await _frames(60)
	_check(absf(player.horizontal_speed() - cfg.walk_speed) < 0.05, "diagonal normalized", "%.2f m/s" % player.horizontal_speed())

	# Standing still: decelerates and makes no footsteps.
	player.input.move = Vector2.ZERO
	await _frames(30)
	_steps = 0
	await _frames(60)
	_check(player.horizontal_speed() < 0.01 and _steps == 0, "stop, no footsteps when still", "%.3f m/s, %d steps" % [player.horizontal_speed(), _steps])

	# Sprint until exhausted.
	await _place(Vector3(0, 0.05, 0))
	player.input.move = Vector2(0, 1)
	player.input.sprint = true
	await _frames(60)
	var sprint := player.horizontal_speed()
	var s0 := player.stamina.value
	await _frames(60)
	var drain := s0 - player.stamina.value
	_check(absf(sprint - cfg.sprint_speed) < 0.05 and player.sprinting, "sprint speed", "%.2f m/s" % sprint)
	_check(absf(drain - cfg.stamina_sprint_cost) < 0.6, "stamina drain per second", "%.2f" % drain)
	_step_gaits.clear()
	var waited := 0
	while not player.stamina.exhausted and waited < int(FPS * 8.0):
		await get_tree().physics_frame
		waited += 1
	_check(player.stamina.exhausted and not player.sprinting and player.stamina.value == 0.0, "exhaustion stops sprint", "after %.1f s" % (2.0 + waited / FPS))
	await _frames(int(FPS * 0.5))
	_check(absf(player.horizontal_speed() - cfg.walk_speed) < 0.05 and not player.sprinting, "walk continues when exhausted", "%.2f m/s" % player.horizontal_speed())
	_check(player.stamina.value == 0.0, "regeneration delay", "%.2f after 0.5 s" % player.stamina.value)
	_check(_step_gaits.has(PlayerCharacter.Gait.SPRINT), "sprint footsteps", str(_step_gaits.slice(0, 6)))
	await _frames(int(FPS * 1.0))
	var regen_start := player.stamina.value
	await _frames(int(FPS))
	_check(absf(player.stamina.value - regen_start - cfg.stamina_regen) < 0.6, "regeneration rate", "%.2f/s" % (player.stamina.value - regen_start))
	_check(not player.sprinting and player.stamina.value < cfg.stamina_resume_threshold, "no sprint below resume threshold", "stamina %.1f, sprint held" % player.stamina.value)
	await _frames(int(FPS * 1.5))
	_check(player.sprinting, "sprint resumes above threshold", "stamina %.1f" % player.stamina.value)
	player.input.sprint = false
	player.input.move = Vector2.ZERO
	player.stamina.value = cfg.stamina_max
	player.stamina.exhausted = false

	# Jump: height, landing event, stamina cost.
	await _place(Vector3(0, 0.05, 0))
	await _frames(20)
	var y0 := player.global_position.y
	var peak := y0
	_landings.clear()
	var jumps := player.jump_count
	player.input.press("jump")
	for i in 70:
		await get_tree().physics_frame
		peak = maxf(peak, player.global_position.y)
	var expected := cfg.jump_velocity * cfg.jump_velocity / (2.0 * cfg.gravity)
	_check(absf((peak - y0) - expected) < 0.08, "jump height", "%.2f m (expected %.2f)" % [peak - y0, expected])
	_check(player.jump_count == jumps + 1 and _landings.size() == 1 and player.grounded, "landing detected", "landings %s" % str(_landings))
	player.input.press("jump")
	player.input.press("jump")
	await _frames(2)
	await _frames(5)
	_check(not player.grounded, "jumps again after landing", "")
	await _frames(60)
	_check(player.jump_count == jumps + 2, "no double jump in the air", "count %d" % (player.jump_count - jumps))

	# Crouch: speed, height, blocked standing under the low ceiling, stand after leaving.
	await _place(Vector3(40, 0.05, 0))
	player.input.crouch = true
	await _frames(30)
	player.input.move = Vector2(0, 1)
	await _frames(45)
	_check(player.crouched and absf(player.horizontal_speed() - cfg.crouch_speed) < 0.05, "crouch speed", "%.2f m/s" % player.horizontal_speed())
	await _frames(int(FPS * 2.5))
	player.input.move = Vector2.ZERO
	player.input.crouch = false
	await _frames(30)
	_check(player.crouched and player.global_position.z < -3.5, "cannot stand under low ceiling", "z=%.2f crouched=%s" % [player.global_position.z, player.crouched])
	player.input.press("jump")
	await _frames(10)
	_check(player.crouched and player.grounded, "cannot jump under low ceiling", "")
	player.input.move = Vector2(0, -1)
	await _frames(int(FPS * 4.0))
	player.input.move = Vector2.ZERO
	await _frames(30)
	_check(not player.crouched and player.crouch_amount < 0.05, "stands up when clear", "z=%.2f" % player.global_position.z)

	# Stairs (0.2 m steps) up to a 1.0 m landing.
	await _place(Vector3(10, 0.05, 0))
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 2.0))
	player.input.move = Vector2.ZERO
	await _frames(20)
	_check(player.global_position.y > 0.95 and player.grounded, "climbs stairs", "y=%.2f z=%.2f" % [player.global_position.y, player.global_position.z])
	# Walk back down the stairs: stays on the ground (no airborne frames, no landing events).
	player.input.move = Vector2(0, -1)
	_landings.clear()
	var airborne := 0
	for i in int(FPS * 2.0):
		await get_tree().physics_frame
		if not player.grounded:
			airborne += 1
	player.input.move = Vector2.ZERO
	await _frames(20)
	_check(player.global_position.y < 0.1 and player.grounded, "descends stairs", "y=%.2f" % player.global_position.y)
	_check(airborne <= 1 and _landings.is_empty(), "stair descent keeps ground contact", "%d airborne frames, %d landings" % [airborne, _landings.size()])

	# Walkable 30° slope, too steep 60° slope.
	await _place(Vector3(20, 0.05, 0))
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 2.0))
	var slope_y := player.global_position.y
	_check(slope_y > 1.5, "walks up 30° slope", "y=%.2f" % slope_y)
	player.input.move = Vector2.ZERO
	await _frames(60)
	_check(absf(player.global_position.y - slope_y) < 0.1, "stands on slope without sliding", "y=%.2f" % player.global_position.y)
	await _place(Vector3(30, 0.05, 0))
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 2.0))
	player.input.move = Vector2.ZERO
	await _frames(60)
	_check(player.global_position.y < 0.4, "cannot walk up 60° slope", "y=%.2f" % player.global_position.y)

	# Wall: cannot pass through, sprinting into it.
	await _place(Vector3(50, 0.05, 0))
	player.input.move = Vector2(0, 1)
	player.input.sprint = true
	await _frames(int(FPS * 2.0))
	player.input.move = Vector2.ZERO
	player.input.sprint = false
	_check(player.global_position.z > -5.0 + 0.25, "wall blocks movement", "z=%.2f" % player.global_position.z)

	# Look: pitch limits.
	player.input.look_delta = Vector2(0, -100000)
	await _frames(2)
	_check(absf(player.pitch - deg_to_rad(cfg.pitch_max)) < 0.001, "pitch clamped up", "%.1f°" % rad_to_deg(player.pitch))
	player.input.look_delta = Vector2(300, 100000)
	await _frames(2)
	_check(absf(player.pitch - deg_to_rad(cfg.pitch_min)) < 0.001, "pitch clamped down", "%.1f°" % rad_to_deg(player.pitch))


func _place(at: Vector3) -> void:
	player.input.clear()
	player.global_position = at
	player.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	player.pitch = 0.0
	await _frames(15)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String, detail: String) -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		_failures.append(label)


func _box(size: Vector3, position_: Vector3, rotation_deg := Vector3.ZERO) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = position_
	body.rotation_degrees = rotation_deg
	add_child(body)


func _build_course() -> void:
	_box(Vector3(140, 1, 140), Vector3(30, -0.5, -40))
	for i in 5:  # stairs lane x=10: 0.2 m rise, 0.35 m run, then a landing at 1.0 m
		var top := (i + 1) * 0.2
		_box(Vector3(2, top, 0.35), Vector3(10, top * 0.5, -3.0 - 0.175 - i * 0.35))
	_box(Vector3(2, 1.0, 3), Vector3(10, 0.5, -3.0 - 5 * 0.35 - 1.5))
	for lane in [[20.0, 30.0], [30.0, 60.0]]:  # slopes
		var angle: float = lane[1]
		var length := 8.0
		var r := deg_to_rad(angle)
		_box(Vector3(2, 0.2, length), Vector3(lane[0], length * 0.5 * sin(r) - 0.1, -2.5 - length * 0.5 * cos(r)), Vector3(angle, 0, 0))
	_box(Vector3(3, 0.6, 5), Vector3(40, 1.35 + 0.3, -6.0))  # low ceiling, 1.35 m clearance
	_box(Vector3(4, 3, 0.5), Vector3(50, 1.5, -5.25))  # wall face at z=-5
