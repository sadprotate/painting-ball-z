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
	await Audio.shutdown()  # stop and release playing streams before quit
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	await _place(Vector3(0, 0.05, 0))
	await _frames(30)
	_check(player.grounded, "grounded on spawn", "y=%.3f" % player.global_position.y)

	# Walk forward, then diagonal (must not be faster).
	player.input.move = Vector2(0, 1)
	await _frames(90)
	var walk := player.horizontal_speed()
	var stats := player.stats  # PBZ-014: balance values (BALANCE.md §3)
	_check(absf(walk - stats.move_speed) < 0.05 and is_equal_approx(stats.move_speed, Balance.active().move_speed), "walk speed", "%.2f m/s" % walk)
	_steps = 0
	await _frames(120)
	var expected_steps := 2.0 * stats.move_speed / cfg.step_length_walk
	_check(absf(_steps - expected_steps) <= 1.5, "walk footsteps in 2 s", "%d steps (expected about %.1f)" % [_steps, expected_steps])
	player.input.move = Vector2(1, 1)
	await _frames(60)
	_check(absf(player.horizontal_speed() - stats.move_speed) < 0.05, "diagonal normalized", "%.2f m/s" % player.horizontal_speed())
	# Analog: a half-deflected stick walks at half speed (magnitude kept, MOV-01).
	player.input.move = Vector2(0.3, 0.4)
	await _frames(60)
	_check(absf(player.horizontal_speed() - stats.move_speed * 0.5) < 0.05, "analog half deflection", "%.2f m/s" % player.horizontal_speed())
	# Responsiveness: from standing to full speed in about speed / acceleration seconds.
	player.input.move = Vector2.ZERO
	await _frames(40)
	player.input.move = Vector2(0, 1)
	var frames_to_speed := 0
	while player.horizontal_speed() < stats.move_speed - 0.01 and frames_to_speed < 120:
		await get_tree().physics_frame
		frames_to_speed += 1
	_check(absf(frames_to_speed / FPS - stats.move_speed / stats.ground_acceleration) < 0.05, "reaches full speed quickly",
		"%.3f s (expected %.3f s)" % [frames_to_speed / FPS, stats.move_speed / stats.ground_acceleration])

	# Standing still: decelerates and makes no footsteps.
	player.input.move = Vector2.ZERO
	await _frames(30)
	_steps = 0
	await _frames(60)
	_check(player.horizontal_speed() < 0.01 and _steps == 0, "stop, no footsteps when still", "%.3f m/s, %d steps" % [player.horizontal_speed(), _steps])

	# PBZ-010: no sprint or stamina (GAME.md); the retired action no longer exists.
	_check(not InputMap.has_action(&"sprint") and not InputMap.has_action(&"toggle_view"), "sprint and camera switch retired", "")

	# Jump: height, landing event.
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
	var expected := player.stats.jump_height()
	_check(absf((peak - y0) - expected) < 0.08, "jump height", "%.2f m (expected %.2f)" % [peak - y0, expected])
	_check(player.jump_count == jumps + 1 and _landings.size() == 1 and player.grounded, "landing detected", "landings %s" % str(_landings))
	player.input.press("jump")
	player.input.press("jump")
	await _frames(2)
	await _frames(5)
	_check(not player.grounded, "jumps again after landing", "")
	await _frames(60)
	_check(player.jump_count == jumps + 2, "no double jump in the air", "count %d" % (player.jump_count - jumps))

	# Dodge request (PBZ-015): one signal per press, direction from the input under the view yaw.
	var dodges: Array[Vector3] = []
	var on_dodge := func(dir: Vector3) -> void: dodges.append(dir)
	player.dodge_requested.connect(on_dodge)
	player.input.move = Vector2(1, 0)
	player.input.press("dodge")
	await _frames(3)
	player.input.move = Vector2.ZERO
	player.input.press("dodge")
	await _frames(3)
	player.dodge_requested.disconnect(on_dodge)
	var right := player.global_basis.x
	var forward := -player.global_basis.z
	_check(dodges.size() == 2 and dodges[0].is_equal_approx(Vector3(right.x, 0, right.z).normalized())
		and dodges[1].is_equal_approx(Vector3(forward.x, 0, forward.z).normalized()), "dodge request", str(dodges))
	await _frames(30)
	await _dodge_checks()
	await _jump_checks()
	await _air_checks()
	await _slide_checks()
	await _momentum_checks()
	await _bunny_hop_checks()
	await _environment_checks()
	await _gravity_checks()
	await _reach_checks()
	await _contact_checks()
	await _impulse_checks()
	await _embedding_checks()
	await _hitbox_checks()

	# Crouch: speed, height, blocked standing under the low ceiling, stand after leaving.
	await _place(Vector3(40, 0.05, 0))
	player.input.crouch = true
	await _frames(30)
	player.input.move = Vector2(0, 1)
	await _frames(45)
	_check(player.crouched and absf(player.horizontal_speed() - player.stats.crouch_speed) < 0.05, "crouch speed", "%.2f m/s" % player.horizontal_speed())
	await _walk_until(func() -> bool: return player.global_position.z < -6.0, 4.0)  # into the tunnel (z -3.5..-8.5)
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
	await _walk_until(func() -> bool: return player.global_position.z < -6.0, 4.0)  # onto the landing (z -4.75..-7.75)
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
	await _walk_until(func() -> bool: return player.global_position.z < -6.0, 4.0)  # halfway up (slope z -2.5..-9.4)
	player.input.move = Vector2.ZERO
	await _frames(20)  # braking from full speed (speed / braking s)
	var slope_y := player.global_position.y
	_check(slope_y > 1.5, "walks up 30° slope", "y=%.2f" % slope_y)
	await _frames(60)
	_check(absf(player.global_position.y - slope_y) < 0.1, "stands on slope without sliding", "y=%.2f" % player.global_position.y)
	await _place(Vector3(30, 0.05, 0))
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 2.0))
	player.input.move = Vector2.ZERO
	await _frames(60)
	_check(player.global_position.y < 0.4, "cannot walk up 60° slope", "y=%.2f" % player.global_position.y)

	# Wall: cannot pass through, walking into it.
	await _place(Vector3(50, 0.05, 0))
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 2.0))
	player.input.move = Vector2.ZERO
	_check(player.global_position.z > -5.0 + 0.25, "wall blocks movement", "z=%.2f" % player.global_position.z)

	# Look: pitch limits.
	player.input.look_delta = Vector2(0, -100000)
	await _frames(2)
	_check(absf(player.pitch - deg_to_rad(cfg.pitch_max)) < 0.001, "pitch clamped up", "%.1f°" % rad_to_deg(player.pitch))
	player.input.look_delta = Vector2(300, 100000)
	await _frames(2)
	_check(absf(player.pitch - deg_to_rad(cfg.pitch_min)) < 0.001, "pitch clamped down", "%.1f°" % rad_to_deg(player.pitch))


## PBZ-016 (MOV-02 to MOV-04, MOV-06): impulse, distance, diagonal, charges, minimum interval,
## sequential recovery, air dodge, landing does not refill. Open floor west of the course.
func _dodge_checks() -> void:
	player.refresh_movement_stats()
	await _place(Vector3(-20, 0.05, 0))
	player.rotation.y = 0.0
	player.reset_dodges()
	await _frames(20)
	var st := player.stats
	_check(player.dodge_charges == 1, "one dodge charge at start", "%d" % player.dodge_charges)
	var count := player.dodge_count
	var z0 := player.global_position.z
	player.input.press("dodge")  # idle: forward (-Z)
	await _frames(2)
	var burst := player.horizontal_speed()
	_check(absf(burst - st.dodge_impulse) < 0.3 and player.velocity.z < 0.0, "dodge impulse forward from standstill", "%.2f m/s" % burst)
	player.input.press("dodge")
	await _frames(2)
	_check(player.dodge_charges == 0 and player.dodge_count == (count + 1) % 256, "exhausted charge refuses a dodge", "count +%d" % (player.dodge_count - count))
	var frames := 4
	while player.dodge_charges == 0 and frames < int(FPS * 5.0):
		await get_tree().physics_frame
		frames += 1
	var dist := z0 - player.global_position.z
	_check(dist > 2.0 and dist < 4.0 and absf(player.global_position.x + 20.0) < 0.05, "dodge distance", "%.2f m" % dist)
	_check(absf(frames / FPS - st.dodge_cooldown) < 0.06, "charge recovered after the cooldown", "%.3f s (expected %.2f s)" % [frames / FPS, st.dodge_cooldown])
	# Straight and diagonal dodges with movement held reach the same speed (normalized direction).
	player.input.move = Vector2(1, 0)
	player.input.press("dodge")
	await _frames(2)
	var straight := player.horizontal_speed()
	player.input.move = Vector2.ZERO
	await _frames(int(FPS * (st.dodge_cooldown + 0.2)))
	var d := sqrt(0.5)
	player.input.move = Vector2(d, d)
	player.input.press("dodge")
	await _frames(2)
	var diagonal := player.horizontal_speed()
	player.input.move = Vector2.ZERO
	_check(absf(straight - diagonal) < 0.1 and straight > st.dodge_impulse, "diagonal dodge not faster than straight", "%.2f / %.2f m/s" % [straight, diagonal])
	await _frames(int(FPS * (st.dodge_cooldown + 0.2)))
	# Triple dodge: three in different directions, a fourth refused, minimum interval, sequential recovery.
	player.refresh_movement_stats({BalanceIds.Upgrade.DODGE_CHARGES: 2})
	player.reset_dodges()
	st = player.stats
	await _place(Vector3(-20, 0.05, -20))
	await _frames(20)
	count = player.dodge_count
	player.input.move = Vector2(1, 0)
	player.input.press("dodge")
	await _frames(2)
	player.input.press("dodge")  # within the minimum interval
	await _frames(2)
	_check(player.dodge_count == (count + 1) % 256 and player.dodge_charges == 2, "minimum interval between dodges", "%d charges" % player.dodge_charges)
	await _frames(8)
	player.input.move = Vector2(-1, 0)
	player.input.press("dodge")
	await _frames(10)
	player.input.move = Vector2(0, -1)
	player.input.press("dodge")
	await _frames(10)
	player.input.press("dodge")
	await _frames(2)
	player.input.move = Vector2.ZERO
	_check(player.dodge_count == (count + 3) % 256 and player.dodge_charges == 0, "three charges, fourth refused", "count +%d" % (player.dodge_count - count))
	var first := 0
	var second := 0
	for i in int(FPS * (st.dodge_cooldown * 2.0 + 0.5)):
		await get_tree().physics_frame
		if first == 0 and player.dodge_charges >= 1: first = i + 1
		if second == 0 and player.dodge_charges >= 2: second = i + 1
	_check(first > 0 and second > first and absf((second - first) / FPS - st.dodge_cooldown) < 0.06, "sequential recovery",
		"first %.2f s, second %.2f s" % [first / FPS, second / FPS])
	# Air dodge works; landing does not refill the spent charge.
	player.reset_dodges()
	player.refresh_movement_stats()
	await _place(Vector3(-20, 0.05, -40))
	await _frames(20)
	player.input.press("jump")
	await _frames(12)
	var air_before := player.horizontal_speed()
	player.input.press("dodge")
	await _frames(2)
	_check(not player.grounded and player.horizontal_speed() > air_before + st.dodge_impulse * 0.8, "air dodge", "%.2f m/s" % player.horizontal_speed())
	var landed := false
	for i in 90:
		await get_tree().physics_frame
		if player.grounded:
			landed = true
			break
	_check(landed and player.dodge_charges == 0, "landing does not refill dodge charges", "%d" % player.dodge_charges)
	player.reset_dodges()
	player.refresh_movement_stats()
	await _frames(int(FPS * 0.5))


## PBZ-017 (MOV-05): ground jump plus purchased air jumps, a fourth refused, landing restores,
## walking off a ledge loses the ground jump, wall contact is not a landing.
func _jump_checks() -> void:
	player.refresh_movement_stats({BalanceIds.Upgrade.JUMP_CHARGES: 2})
	await _place(Vector3(-20, 0.05, -60))
	await _frames(20)
	_check(player.jump_charges_left() == 3, "triple jump available on the ground", "%d" % player.jump_charges_left())
	var jumps := player.jump_count
	var y0 := player.global_position.y
	var peak := y0
	for press in 4:
		player.input.press("jump")
		for i in 14:
			await get_tree().physics_frame
			peak = maxf(peak, player.global_position.y)
	_check(player.jump_count == (jumps + 3) % 256 and player.jump_charges_left() == 0, "three jumps, a fourth refused", "count +%d" % (player.jump_count - jumps))
	_check(peak - y0 > player.stats.jump_height() * 1.5, "air jumps gain height", "peak %.2f m" % (peak - y0))
	var landed := false
	for i in int(FPS * 4.0):
		await get_tree().physics_frame
		if player.grounded:
			landed = true
			break
	await _frames(2)
	_check(landed and player.jump_charges_left() == 3, "landing restores the jumps", "%d" % player.jump_charges_left())
	# Walking off the 1 m landing (stairs lane, x = 10): the ground jump is lost after coyote time.
	await _place(Vector3(10, 1.05, -6.0))
	player.rotation.y = 0.0
	await _frames(20)
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return not player.grounded, 2.0)
	player.input.move = Vector2.ZERO
	await _frames(int(FPS * 0.2))
	_check(not player.grounded and player.jump_charges_left() == 2, "walking off a ledge loses the ground jump", "%d" % player.jump_charges_left())
	jumps = player.jump_count
	player.input.press("jump")
	await _frames(3)
	_check(player.jump_count == (jumps + 1) % 256 and player.velocity.y > 0.0, "air jump after walking off", "vy %.2f" % player.velocity.y)
	await _frames(int(FPS * 2.0))
	# Single jump: walking off and pressing jump in the air does nothing.
	player.refresh_movement_stats()
	await _place(Vector3(10, 1.05, -6.0))
	await _frames(20)
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return not player.grounded, 2.0)
	player.input.move = Vector2.ZERO
	await _frames(int(FPS * 0.2))
	jumps = player.jump_count
	player.input.press("jump")
	await _frames(3)
	_check(player.jump_count == jumps, "single-jump build cannot jump after walking off", "count +%d" % (player.jump_count - jumps))
	await _frames(int(FPS * 1.0))
	# Wall contact in the air is not a landing (wall face at z = -5, x = 50).
	player.refresh_movement_stats({BalanceIds.Upgrade.JUMP_CHARGES: 1})
	await _place(Vector3(50, 0.05, -4.2))
	player.rotation.y = 0.0
	await _frames(20)
	player.input.move = Vector2(0, 1)
	await _frames(10)
	player.input.press("jump")
	var touching := false
	var refilled := false
	for i in 24:
		await get_tree().physics_frame
		if i > 3 and not player.grounded:
			touching = touching or player.is_on_wall()
			refilled = refilled or player.jump_charges_left() > 1
	player.input.move = Vector2.ZERO
	_check(touching and not refilled, "wall contact does not restore jumps", "wall %s, refilled %s" % [touching, refilled])
	player.refresh_movement_stats()
	await _frames(int(FPS * 1.0))


## PBZ-018 (MOV-06): momentum kept in the air without input, opposing input slows it, steering
## turns it, jumps and dodges combine in the air, ground braking resumes after landing.
func _air_checks() -> void:
	player.refresh_movement_stats()
	player.reset_dodges()
	await _place(Vector3(-25, 0.05, 20))
	player.rotation.y = 0.0
	await _frames(20)
	player.input.move = Vector2(0, 1)
	await _frames(40)
	player.input.press("jump")
	await _frames(2)
	player.input.move = Vector2.ZERO
	var launch := player.horizontal_speed()
	await _frames(30)
	_check(not player.grounded and absf(player.horizontal_speed() - launch) < 0.05, "air momentum kept without input",
		"%.2f -> %.2f m/s" % [launch, player.horizontal_speed()])
	player.input.move = Vector2(0, -1)
	await _frames(10)
	player.input.move = Vector2.ZERO
	var slowed := player.horizontal_speed()
	_check(slowed < launch - 2.0, "opposing air input slows momentum", "%.2f m/s" % slowed)
	for i in 120:
		await get_tree().physics_frame
		if player.grounded:
			break
	await _frames(30)
	_check(player.grounded and player.horizontal_speed() < 0.1, "ground braking after landing", "%.2f m/s" % player.horizontal_speed())
	# Combination: jump, dodge, air jump, dodge, steer: every ability works while airborne.
	player.refresh_movement_stats({BalanceIds.Upgrade.JUMP_CHARGES: 1, BalanceIds.Upgrade.DODGE_CHARGES: 1})
	player.reset_dodges()
	await _place(Vector3(-25, 0.05, 20))
	await _frames(20)
	var jumps := player.jump_count
	var dodges := player.dodge_count
	player.input.press("jump")
	await _frames(10)
	player.input.move = Vector2(1, 0)
	player.input.press("dodge")
	await _frames(10)
	player.input.press("jump")
	await _frames(4)
	var vy := player.velocity.y
	player.input.move = Vector2(-1, 0)
	player.input.press("dodge")
	await _frames(2)
	var vx := player.velocity.x
	player.input.move = Vector2(0, 1)
	await _frames(10)
	player.input.move = Vector2.ZERO
	_check(not player.grounded and player.jump_count == (jumps + 2) % 256 and player.dodge_count == (dodges + 2) % 256 and vy > 5.0
		and vx < -player.stats.dodge_impulse + 0.5 and player.velocity.z < -0.5, "jump, dodge, air jump, dodge and steer in the air",
		"jumps +%d dodges +%d vy %.2f vx %.2f vz %.2f" % [player.jump_count - jumps, player.dodge_count - dodges, vy, vx, player.velocity.z])
	for i in 150:
		await get_tree().physics_frame
		if player.grounded:
			break
	player.refresh_movement_stats()
	player.reset_dodges()
	await _frames(60)


## PBZ-019 (MOV-07): crouched on a downhill slope the character accelerates with gravity along
## the slope; standing it stays; below the minimum slide slope nothing happens; crouch-walking uphill
## is the ordinary crouch gait.
func _slide_checks() -> void:
	player.refresh_movement_stats()
	var st := player.stats
	# 30° lane at x = 20 rises 4 m toward -Z from z = -2.5 to z = -9.43.
	await _place(Vector3(20, 3.85, -9.0))
	player.rotation.y = PI  # facing +Z, downhill
	await _frames(30)
	_check(player.grounded and player.horizontal_speed() < 0.2, "standing on a 30° slope does not slide", "%.2f m/s" % player.horizontal_speed())
	player.input.crouch = true
	var slid := false
	for i in int(FPS * 3.0):
		await get_tree().physics_frame
		if player.global_position.z > -3.0:
			slid = true
			break
	var bottom := player.horizontal_speed()
	var expected := sqrt(2.0 * st.slope_factor * st.gravity * sin(deg_to_rad(30.0)) * (6.0 / cos(deg_to_rad(30.0))))
	_check(slid and absf(bottom - expected) < 1.5,
		"crouched slide down 30° accelerates", "%.2f m/s at the bottom (expected about %.2f)" % [bottom, expected])
	player.input.crouch = false
	await _frames(60)
	# 15° lane (x = 70): slower acceleration; 5° lane (x = 60): below the 8° minimum, no slide.
	for lane in [[70.0, 15.0], [60.0, 5.0]]:
		var r := deg_to_rad(float(lane[1]))
		var z := -2.5 - 6.0 * cos(r)
		await _place(Vector3(float(lane[0]), 6.0 * sin(r) + 0.15, z))
		player.rotation.y = PI
		await _frames(30)
		player.input.crouch = true
		await _frames(int(FPS * 1.0))
		var v := player.horizontal_speed()
		var a := st.slope_factor * st.gravity * sin(r) if float(lane[1]) >= st.slide_min_slope_degrees else 0.0
		_check(absf(v - a * 1.0) < 0.6, "crouched on %d° slope: %.1f m/s² slide" % [int(lane[1]), a], "%.2f m/s after 1 s (expected %.2f)" % [v, a])
		player.input.crouch = false
		await _frames(60)
	# Crouch-walking uphill on 30° uses the crouch gait (no slide pushing back).
	await _place(Vector3(20, 0.05, -1.0))
	player.rotation.y = 0.0
	await _frames(20)
	player.input.crouch = true
	player.input.move = Vector2(0, 1)
	var z0 := player.global_position.z
	await _frames(int(FPS * 1.5))
	var climbed := z0 - player.global_position.z
	player.input.move = Vector2.ZERO
	player.input.crouch = false
	_check(climbed > 3.0 and not player.sliding, "crouch-walking uphill is not a slide", "%.2f m in 1.5 s" % climbed)
	await _frames(60)


## PBZ-020 (MOV-08): momentum acquired by a crouch slide is kept on flat ground while crouch is
## held, survives jump - air dodge - landing chains, and ends when crouch is released.
func _momentum_checks() -> void:
	player.refresh_movement_stats()
	player.reset_dodges()
	await _place(Vector3(20, 3.85, -9.0))  # top of the 30° lane, downhill = +Z
	player.rotation.y = PI
	await _frames(20)
	player.input.crouch = true
	await _walk_until(func() -> bool: return player.global_position.z > -1.0, 3.0)
	await _frames(10)
	var v0 := player.horizontal_speed()
	await _frames(int(FPS * 1.5))
	var v1 := player.horizontal_speed()
	_check(player.grounded and player.sliding and v0 > player.stats.crouch_speed + 3.0 and absf(v1 - v0) < 0.3,
		"crouch keeps slide momentum on flat ground", "%.2f -> %.2f m/s over 1.5 s" % [v0, v1])
	player.input.crouch = false
	await _frames(int(FPS * 0.5))
	_check(player.horizontal_speed() < 0.5 and not player.sliding, "releasing crouch ends retention (ordinary braking)", "%.2f m/s" % player.horizontal_speed())
	await _frames(30)
	# Chain on the 15° lane (x = 70): slide, jump with crouch held, air dodge, land crouched.
	var r := deg_to_rad(15.0)
	await _place(Vector3(70, 6.0 * sin(r) + 0.15, -2.5 - 6.0 * cos(r)))
	player.rotation.y = PI
	player.reset_dodges()
	await _frames(20)
	player.input.crouch = true
	await _walk_until(func() -> bool: return player.global_position.z > -1.0, 3.0)
	var before_jump := player.horizontal_speed()
	player.input.press("jump")
	await _frames(8)
	player.input.press("dodge")
	await _frames(2)
	var in_air := not player.grounded and player.crouched
	for i in 120:
		await get_tree().physics_frame
		if player.grounded:
			break
	await _frames(15)
	var landed_speed := player.horizontal_speed()
	await _frames(int(FPS * 0.5))
	var kept := player.horizontal_speed()
	_check(in_air and player.grounded and player.crouched and landed_speed > before_jump + player.stats.dodge_impulse * 0.8 and absf(kept - landed_speed) < 0.3,
		"slide, jump, air dodge, land crouched: momentum kept", "%.2f before jump, %.2f landed, %.2f after 0.5 s" % [before_jump, landed_speed, kept])
	player.input.crouch = false
	await _frames(int(FPS * 0.6))
	_check(player.horizontal_speed() < 0.5, "release after the chain brakes normally", "%.2f m/s" % player.horizontal_speed())
	player.reset_dodges()
	await _frames(30)


## PBZ-021 (MOV-09): timely hops keep 95 % of the landing speed, never gain, settle at the gait
## with forward input; a late jump brakes first. Runs go diagonally across the open floor.
func _bunny_hop_checks() -> void:
	var takeoffs := await _hop_run(false, 5)
	var ratios_ok := takeoffs.size() >= 5
	var ratios: Array[String] = []
	for i in range(1, takeoffs.size()):
		var ratio := takeoffs[i] / takeoffs[i - 1]
		ratios.append("%.3f" % ratio)
		ratios_ok = ratios_ok and absf(ratio - player.stats.bunny_hop_retention) < 0.01
	_check(ratios_ok and takeoffs[0] > 12.0, "timely hops keep 95 % per hop", "takeoffs %s, ratios %s" % [_speeds(takeoffs), str(ratios)])
	# Twelve hops holding forward: the same decay (input cannot hold or add speed), finite.
	takeoffs = await _hop_run(true, 12)
	var decaying := takeoffs.size() >= 12
	for i in range(1, takeoffs.size()):
		decaying = decaying and is_finite(takeoffs[i]) and absf(takeoffs[i] / takeoffs[i - 1] - player.stats.bunny_hop_retention) < 0.01
	_check(decaying, "twelve hops holding forward decay 5 % per hop", _speeds(takeoffs))
	# From the walking gait (no dodge), hopping forward stays at the gait: hops never create speed.
	takeoffs = await _hop_run(true, 8, false)
	var at_gait := takeoffs.size() >= 8
	for v in takeoffs:
		at_gait = at_gait and absf(v - player.stats.move_speed) < 0.3
	_check(at_gait, "hopping from the gait stays at the gait", _speeds(takeoffs))
	# Late jump: land fast, stay on the ground past the window, then jump: braking took the speed.
	await _hop_run(false, 0)
	var landed := 0.0
	for i in 90:
		await get_tree().physics_frame
		if player.grounded:
			landed = player.horizontal_speed()
			break
	await _frames(int(FPS * 0.45))
	player.input.press("jump")
	await _frames(2)
	_check(landed > player.stats.move_speed + 2.0 and player.horizontal_speed() < 1.0, "late jump after the window has braked",
		"%.2f landed, %.2f at the late jump" % [landed, player.horizontal_speed()])
	for i in 90:
		await get_tree().physics_frame
		if player.grounded and i > 5:
			break
	player.reset_dodges()
	await _frames(30)


## PBZ-022 (MOV-10): ice keeps sliding (braking × ice traction), water slows the gait, drains extra
## speed, limits sinking and allows a swim jump, wind pushes an airborne character, an upward fan
## lengthens a jump, a launch pad replaces the velocity once and the flight is ballistic.
func _environment_checks() -> void:
	player.refresh_movement_stats({}, 1.0)
	var st := player.stats
	# Ice: walk onto the rink at the gait, release: stops after v² / (2 × braking × traction).
	await _place(Vector3(88, 0.05, -18))
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return player.global_position.z < -26.0, 3.0)
	var v0 := player.horizontal_speed()
	var z0 := player.global_position.z
	player.input.move = Vector2.ZERO
	await _walk_until(func() -> bool: return player.horizontal_speed() < 0.01, 3.0)
	var ice_stop := z0 - player.global_position.z
	var expected := v0 * v0 / (2.0 * st.ground_braking * st.ice_traction)
	_check(player.on_ice and absf(ice_stop - expected) < 0.35, "ice: long stop (braking × %.2f)" % st.ice_traction,
		"%.2f m from %.2f m/s (expected %.2f; concrete %.2f)" % [ice_stop, v0, expected, v0 * v0 / (2.0 * st.ground_braking)])
	# Water (pool x 83..93, z -53..-43): crouched, a dodge's speed drains to the water crouch gait
	# (no crouch retention in water); walking uses 65 % of the gait; swim jumps repeat.
	await _place(Vector3(84, 0.05, -48))
	player.rotation.y = -PI / 2.0  # forward +X, along the pool
	await _frames(10)
	player.reset_dodges()
	player.input.crouch = true
	await _frames(10)
	player.input.press("dodge")
	await _frames(3)
	var dodge_peak := player.horizontal_speed()
	await _frames(30)
	var crouch_gait := st.crouch_speed * st.water_factor
	var half_second := player.horizontal_speed()
	var expected_half := crouch_gait + (dodge_peak - crouch_gait) * exp(-st.water_drag * 0.5)
	await _frames(int(FPS * 1.0))
	var drained := player.horizontal_speed()
	player.input.crouch = false
	await _frames(20)
	player.rotation.y = PI / 2.0  # back toward -X
	player.input.move = Vector2(0, 1)
	await _frames(36)
	var water_gait := player.horizontal_speed()
	player.input.move = Vector2.ZERO
	_check(player.in_water and absf(water_gait - st.move_speed * st.water_factor) < 0.05 and dodge_peak > crouch_gait + 5.0
			and absf(half_second - expected_half) < 0.3 and drained < crouch_gait + 0.1,
		"water: 65 % gait, dodge speed drains", "gait %.2f m/s; crouched dodge %.2f -> %.2f after 0.5 s (expected %.2f) -> %.2f after 1.5 s (water crouch gait %.2f)" % [
			water_gait, dodge_peak, half_second, expected_half, drained, crouch_gait])
	await _frames(30)
	var jumps := player.jump_count
	for i in 3:
		await _walk_until(func() -> bool: return player.in_water, 2.0)
		player.input.press("jump")
		await _frames(6)
	_check((player.jump_count - jumps + 256) % 256 == 3, "water: repeated swim jumps", "%d jumps" % ((player.jump_count - jumps + 256) % 256))
	await _walk_until(func() -> bool: return player.grounded, 3.0)
	await _place(Vector3(88, 6.0, -48))
	var slowest := 0.0
	for i in int(FPS * 3.0):
		await get_tree().physics_frame
		if player.in_water:
			slowest = minf(slowest, player.velocity.y) if slowest < 0.0 or i > 0 else player.velocity.y
		if player.grounded:
			break
	_check(player.grounded and slowest >= -st.water_sink_speed - 0.01, "water: falling in is limited to the sink speed", "%.2f m/s" % slowest)
	# Wind (+X, 8 m/s²): a jump in place drifts with it; standing barely moves.
	await _place(Vector3(85, 0.05, -66))
	await _frames(30)
	var stand_drift := player.horizontal_speed()
	player.input.press("jump")
	await _frames(3)
	var air_frames := 0
	while not player.grounded and air_frames < int(FPS * 3.0):
		await get_tree().physics_frame
		air_frames += 1
	var push := player.velocity.x
	var air_time := (air_frames + 3) / FPS
	await _frames(1)
	_check(absf(push - 8.0 * air_time) < 1.0 and stand_drift < 0.3, "wind: pushes an airborne character",
		"%.2f m/s after %.2f s in the air (expected %.2f); standing %.2f m/s" % [push, air_time, 8.0 * air_time, stand_drift])
	await _frames(60)
	# Fan (up, 10 m/s²): a jump rises v² / (2 (g - 10)).
	await _place(Vector3(78, 0.05, -50))
	await _frames(20)
	var y0 := player.global_position.y
	player.input.press("jump")
	var apex := y0
	for i in int(FPS * 4.0):
		await get_tree().physics_frame
		apex = maxf(apex, player.global_position.y)
		if player.grounded and i > 10:
			break
	var fan_apex := st.jump_speed * st.jump_speed / (2.0 * (st.gravity - 10.0))
	_check(absf(apex - y0 - fan_apex) < 0.25, "fan: lifts a jump", "%.2f m (expected %.2f, without fan %.2f)" % [apex - y0, fan_apex, st.jump_height()])
	await _frames(30)
	# Launch pad: velocity replaced once, ballistic flight to the predicted landing.
	var launches: Array[Vector3] = []
	var on_launch := func(v: Vector3) -> void: launches.append(v)
	player.launched.connect(on_launch)
	await _place(Vector3(78, 0.05, -26))
	player.input.move = Vector2(0, 1)
	await _walk_until(func() -> bool: return not launches.is_empty(), 3.0)
	player.input.move = Vector2.ZERO
	var from := player.global_position
	var flight := 0
	while not player.grounded or flight < 10:
		await get_tree().physics_frame
		flight += 1
		if flight > int(FPS * 4.0):
			break
	player.launched.disconnect(on_launch)
	var expected_v := Vector3(0, 1, -0.5).normalized() * 18.0
	var t := 2.0 * expected_v.y / st.gravity
	var landed_dz := player.global_position.z - from.z
	_check(launches.size() == 1 and launches[0].is_equal_approx(expected_v) and absf(landed_dz - expected_v.z * t) < 1.0,
		"launch pad: one launch, ballistic landing", "%d launches %s, %.2f m (expected %.2f)" % [launches.size(), str(launches), landed_dz, expected_v.z * t])
	await _frames(30)


## PBZ-023 (MOV-11): another character (a proxy positioned like a remote player) blocks, carries
## a rider through its walking, standing up and jumping (a boost from its apex), lets the character
## under a rider jump and stand up, and overlapping characters separate.
func _contact_checks() -> void:
	player.refresh_movement_stats({}, 1.0)
	var other := (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	other.setup("probe-zz-other", false, cfg)
	add_child(other)
	var base := Vector3(60, 0.05, -95)
	other.global_position = base
	# Block: walking straight into it stops at contact (two radii), it does not move.
	await _place(base + Vector3(0, 0, 5))
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 1.2))
	player.input.move = Vector2.ZERO
	await _frames(10)
	var gap := Vector2(player.global_position.x - base.x, player.global_position.z - base.z).length()
	_check(gap > cfg.radius * 2.0 - 0.03 and gap < cfg.radius * 2.0 + 0.1 and other.global_position == base, "another player blocks", "axes %.3f m apart" % gap)
	# Stand on a crouched head, lifted when it stands up.
	other._set_crouched(true)
	await _place(base + Vector3(0.1, cfg.crouch_height + 0.3, 0))
	await _walk_until(func() -> bool: return player.grounded, 1.0)
	await _frames(5)
	var on_crouched := player.global_position.y - base.y
	var rode := player.riding == other
	other._set_crouched(false)
	await _frames(5)
	var lifted := player.global_position.y - base.y
	_check(rode and absf(on_crouched - cfg.crouch_height) < 0.05 and absf(lifted - cfg.standing_height) < 0.05 and player.riding == other,
		"stands on a crouched head and is lifted when it stands", "feet %.2f m (riding %s), then %.2f m (riding %s, grounded %s)" % [on_crouched, rode, lifted, player.riding == other, player.grounded])
	# Carried while the carrier walks 4 m at 6 m/s.
	for i in int(FPS * 4.0 / 6.0):
		other.global_position += Vector3(6.0 / FPS, 0, 0)
		await get_tree().physics_frame
	await _frames(3)
	var drift := Vector2(player.global_position.x - other.global_position.x, player.global_position.z - other.global_position.z).length()
	_check(player.riding == other and player.grounded and drift < 0.2, "carried while the carrier walks", "offset %.2f m (riding %s, grounded %s)" % [drift, player.riding == other, player.grounded])
	# Carried through a dodge-like burst: 17 m/s, then braking at 65 m/s² to rest; the carrier moves
	# on process frames like a network proxy.
	var burst_offset := player.global_position - other.global_position
	var v := 17.0
	var lost := 0
	for i in int(FPS * 0.6):
		await get_tree().process_frame
		other.global_position += Vector3(v / FPS, 0, 0)
		if i >= int(FPS * 0.2):
			v = maxf(0.0, v - 65.0 / FPS)
		if player.riding != other:
			lost += 1
	await _frames(3)
	var burst_drift := (player.global_position - other.global_position - burst_offset).length()
	_check(player.riding == other and lost == 0 and burst_drift < 0.1, "carried through a dodge burst", "drift %.2f m, %d frames without carrier" % [burst_drift, lost])
	# Boost: ride the carrier's jump and jump from its apex.
	var start := other.global_position
	var st := player.stats
	var t := 0.0
	var peak := 0.0
	var jumped := false
	for i in int(FPS * 2.5):
		t += 1.0 / FPS
		other.global_position = start + Vector3.UP * maxf(0.0, st.jump_speed * t - 0.5 * st.gravity * t * t)
		if not jumped and t >= st.jump_speed / st.gravity:
			player.input.press("jump")
			jumped = true
		await get_tree().physics_frame
		peak = maxf(peak, player.global_position.y - start.y)
	var expected_peak := cfg.standing_height + 2.0 * st.jump_height()
	_check(absf(peak - expected_peak) < 0.25, "boost: jump from the carrier's apex", "peak feet %.2f m (expected %.2f; a ground jump %.2f)" % [peak, expected_peak, st.jump_height()])
	await _walk_until(func() -> bool: return player.grounded and player.global_position.y < 0.5, 3.0)
	# Under a rider: jumping and standing up are not blocked by the character resting on the head.
	await _place(base + Vector3(-6, 0, 0))
	other.global_position = player.global_position + Vector3.UP * cfg.standing_height
	await _frames(3)
	var y0 := player.global_position.y
	player.input.press("jump")
	var top := y0
	for i in int(FPS * 1.2):
		other.global_position = player.global_position + Vector3.UP * cfg.standing_height  # rider rides along
		await get_tree().physics_frame
		top = maxf(top, player.global_position.y)
	player.input.crouch = true
	await _frames(20)
	other.global_position = player.global_position + Vector3.UP * cfg.crouch_height
	player.input.crouch = false
	await _frames(20)
	_check(absf(top - y0 - st.jump_height()) < 0.1 and not player.crouched, "jumps and stands up under a rider", "jump %.2f m, crouched %s" % [top - y0, player.crouched])
	# Overlap (shared spawn): pushed apart, the lower user id toward +X.
	other.global_position = base + Vector3(0, 0, 10)
	await _place(base + Vector3(0, 0, 10))
	await _frames(int(FPS * 0.5))
	var apart := player.global_position - other.global_position
	_check(Vector2(apart.x, apart.z).length() > cfg.radius * 2.0 - 0.05 and apart.x > 0.0, "overlapping players separate", "%.2f m apart along %s" % [Vector2(apart.x, apart.z).length(), str(apart)])
	other.queue_free()
	await _frames(5)


## PBZ-022 (MOV-10): jump apex and air time follow v² / 2g and 2v / g at gravity × 0.1, 1 and 2.5,
## landing is detected in each band; gravity returns to 1 afterwards.
## PBZ-024 (GAME.md §4.3, MOV-12): external impulses push along their 3D direction with agency
## kept; extreme impulses and speeds stay inside the safety envelope (diagnostic counted) and do not
## pass through thin walls or floors; nonfinite impulses are ignored.
func _impulse_checks() -> void:
	player.refresh_movement_stats()
	var b := Balance.active()
	var events: Array = []
	var on_impulse := func(dv: Vector3, clamped: bool) -> void: events.append([dv, clamped])
	player.impulsed.connect(on_impulse)
	# Grounded push: the knockback burst carries it, then ordinary braking.
	await _place(Vector3(-25, 0.05, -60))
	var x0 := player.global_position.x
	var applied := player.apply_impulse(Vector3(5, 0, 0))
	_check(applied.is_equal_approx(Vector3(5, 0, 0)) and is_equal_approx(player.velocity.x, 5.0) and events.size() == 1 and not events[0][1],
		"impulse adds its velocity change", str(player.velocity))
	await _frames(int(FPS * 1.0))
	var pushed := player.global_position.x - x0
	var expected := 5.0 * player.stats.knockback_burst_seconds + 25.0 / (2.0 * player.stats.ground_braking)
	_check(player.grounded and absf(pushed - expected) < 0.25 and player.horizontal_speed() < 0.05,
		"grounded knockback travels through its burst", "%.2f m (expected about %.2f)" % [pushed, expected])
	# Agency: opposing input recovers during the burst.
	await _place(Vector3(-25, 0.05, -64))
	player.apply_impulse(Vector3(5, 0, 0))
	player.input.move = Vector2(-1, 0)
	await _frames(int(FPS * 0.3))
	player.input.move = Vector2.ZERO
	_check(player.velocity.x < -2.0, "input recovers from knockback", "%.2f m/s along the push after 0.3 s" % player.velocity.x)
	await _frames(30)
	# Upward impulse lifts off the ground (v² / 2g).
	await _place(Vector3(-30, 0.05, -60))
	var y0 := player.global_position.y
	player.apply_impulse(Vector3(0, 10, 0))
	var apex := y0
	await _frames(2)
	for i in int(FPS * 3.0):
		await get_tree().physics_frame
		apex = maxf(apex, player.global_position.y)
		if player.grounded:
			break
	var h := 100.0 / (2.0 * player.stats.gravity)
	_check(absf(apex - y0 - h) < h * 0.03 + 0.05 and player.grounded, "upward knockback height", "%.2f m (expected %.2f)" % [apex - y0, h])
	# A push with a downward part on the ground keeps the player on the floor and moves it.
	await _place(Vector3(-30, 0.05, -64))
	player.apply_impulse(Vector3(3, -4, 0))
	await _frames(int(FPS * 0.5))
	_check(player.grounded and absf(player.global_position.y - 0.0) < 0.05 and player.global_position.x > -29.5,
		"downward knockback stays on the floor", "y %.3f, x %.2f" % [player.global_position.y, player.global_position.x])
	# In the air the push is kept as momentum until landing (air control does not brake it).
	await _place(Vector3(-35, 0.05, -60))
	player.input.press("jump")
	await _frames(int(FPS * 0.3))
	player.apply_impulse(Vector3(0, 0, -6))
	var air_speed := 0.0
	for i in int(FPS * 2.0):
		await get_tree().physics_frame
		if player.grounded:
			break
		air_speed = player.horizontal_speed()
	_check(absf(air_speed - 6.0) < 0.05, "air knockback kept until landing", "%.2f m/s just before landing" % air_speed)
	await _frames(60)
	# Extreme impulses: limited to max_impact_delta_v, then to max_safe_speed (diagnostics), and a
	# 10 cm wall still stops the character.
	await _place(Vector3(-25, 0.05, -70))
	events.clear()
	var clamps := player.safety_clamps
	var first := player.apply_impulse(Vector3(1e9, 0, 0))
	var second := player.apply_impulse(Vector3(b.max_impact_delta_v, 0, 0))
	_check(is_equal_approx(first.length(), b.max_impact_delta_v) and is_equal_approx(player.velocity.length(), b.max_safe_speed)
		and events.size() == 2 and events[0][1] and events[1][1] and player.safety_clamps == clamps + 2,
		"extreme impulses clamped with diagnostics", "Δv %.1f then %.1f, speed %.1f m/s" % [first.length(), second.length(), player.velocity.length()])
	await _frames(int(FPS * 1.0))
	_check(player.global_position.is_finite() and player.global_position.x < -15.05 and player.global_position.y > -0.05,
		"100 m/s into a 10 cm wall does not pass through", str(player.global_position))
	# Straight down at the limit onto a 10 cm slab.
	await _place(Vector3(-30, 3.1, -90))
	await _frames(10)
	player.apply_impulse(Vector3(0, -1e9, 0))
	player.apply_impulse(Vector3(0, -1e9, 0))
	_check(is_equal_approx(player.velocity.y, -b.max_safe_speed), "downward impulse limited", "%.1f m/s" % player.velocity.y)
	await _frames(20)
	_check(player.grounded and player.global_position.y > 3.0, "100 m/s down onto a 10 cm slab does not pass through", "y %.3f" % player.global_position.y)
	# Nonfinite impulse ignored; a velocity beyond the envelope is limited by the simulation itself.
	var before := player.velocity
	_check(player.apply_impulse(Vector3(NAN, 0, 1)) == Vector3.ZERO and player.velocity == before, "nonfinite impulse ignored", str(player.velocity))
	await _place(Vector3(-35, 0.05, -80))
	clamps = player.safety_clamps
	player.velocity = Vector3(0, 0, 500)
	await _frames(1)
	_check(player.velocity.length() <= b.max_safe_speed + 0.001 and player.safety_clamps > clamps, "simulation limits an excessive velocity", "%.1f m/s" % player.velocity.length())
	await _frames(int(FPS * 1.5))
	# Absurd purchased speed: finite, at most the safe speed.
	await _place(Vector3(-35, 0.05, -60))
	player.refresh_movement_stats({BalanceIds.Upgrade.MOVE_SPEED: 2000000000})
	player.input.move = Vector2(0, 1)
	var top := 0.0
	for i in 10:
		await get_tree().physics_frame
		top = maxf(top, player.horizontal_speed())
	player.input.move = Vector2.ZERO
	_check(player.global_position.is_finite() and top <= b.max_safe_speed + 0.001 and top > 50.0 and player.grounded,
		"absurd speed level stays finite and inside the envelope", "%.1f m/s (gait %s m/s)" % [top, str(player.stats.move_speed)])
	player.refresh_movement_stats()
	await _frames(int(FPS * 1.5))
	player.impulsed.disconnect(on_impulse)


## PBZ-025 (MOV-13): the host's embedded test never flags ordinary contact (floor, slope, stairs,
## a wall touched, crouching under a low ceiling) and flags a body inside solid geometry.
func _embedding_checks() -> void:
	var space := player.get_world_3d().direct_space_state
	var r := cfg.radius
	var cases := [
		["flat floor", Vector3(0, 0.05, 0), 0],
		["30° slope", Vector3(20, 2.0, -6.0), 0],
		["stairs", Vector3(10, 0.05, -1.5), 16],
		["against the wall", Vector3(50, 0.05, -4.6), 45],
	]
	for c: Array in cases:
		await _place(c[1])
		if int(c[2]) > 0:
			player.input.move = Vector2(0, 1)
			await _frames(int(c[2]))
			player.input.move = Vector2.ZERO
		await _frames(30)
		var embedded := WorldSync.embedded_in_world(space, player.global_position, player.body_height(), r)
		_check(not embedded, "not embedded: %s" % c[0], str(player.global_position))
	# Crouched under the 1.35 m ceiling: the crouched body is free, a standing body would not be.
	await _place(Vector3(40, 0.05, -2.0))
	player.input.crouch = true
	await _frames(20)
	player.input.move = Vector2(0, 1)
	await _frames(int(FPS * 0.9))
	player.input.move = Vector2.ZERO
	await _frames(10)
	var feet := player.global_position
	_check(player.crouched and feet.z < -4.0 and not WorldSync.embedded_in_world(space, feet, cfg.crouch_height, r)
		and WorldSync.embedded_in_world(space, feet, cfg.standing_height, r), "crouched under a ceiling is not embedded (standing would be)", str(feet))
	player.input.move = Vector2(0, -1)
	await _frames(int(FPS * 1.2))
	player.input.move = Vector2.ZERO
	player.input.crouch = false
	await _frames(30)
	_check(WorldSync.embedded_in_world(space, Vector3(50, 0.0, -5.25), cfg.standing_height, r)
		and WorldSync.embedded_in_world(space, Vector3(-15, 0.0, -70), cfg.standing_height, r), "inside a wall is embedded (even a 10 cm one)", "")
	# PBZ-026: the host's ground footprint: the floor and a body resting on a ledge edge count; 1 m
	# above the floor and right beside a wall in the air do not.
	var reach := WorldSync.GROUND_REACH
	_check(WorldSync.ground_within(space, Vector3(0, 0.0, 0), reach, r) and not WorldSync.ground_within(space, Vector3(0, 1.0, 0), reach, r)
		and WorldSync.ground_within(space, Vector3(-30, 3.05, -90 + 3.0 + r * 0.6), reach, r)
		and not WorldSync.ground_within(space, Vector3(50, 2.0, -5.0 + r + 0.001), reach, r)
		and not WorldSync.ground_within(space, Vector3(-15 - 0.05 - r, 1.0, -70), reach, r),
		"host ground footprint: floor and ledge edge yes; mid-air, beside walls no", "")



## PBZ-027 (UI-06, CMB-09): the visible stickman stands where its hit volumes are (head standing and
## crouched, gloves in the holding pose and when aiming up, ankles), and the player's own hit pose
## follows its crouch and aim.
func _hitbox_checks() -> void:
	await _place(Vector3(40, 0.05, 0))
	var rig := player.rig as ProceduralHumanoidRig
	var was_first_person := rig.first_person
	rig.set_view_mode(false)  # world view: the arms hold the marker instead of first-person hands
	await _frames(10)
	var pose := player.hit_pose()
	var head_err := rig._head.global_position.distance_to(pose.a[0])
	var hand_err := maxf((rig._limbs["arm_1"][2] as Node3D).global_position.distance_to(pose.a[4]),
		(rig._limbs["arm_-1"][2] as Node3D).global_position.distance_to(pose.a[7]))
	var ankle_err := maxf((rig._limbs["leg_1"][2] as Node3D).global_position.distance_to(pose.b[9]),
		(rig._limbs["leg_-1"][2] as Node3D).global_position.distance_to(pose.b[12]))
	_check(head_err < 0.03 and hand_err < 0.03 and ankle_err < 0.03, "visible stickman matches its hit volumes standing",
		"head %.3f, hands %.3f, ankles %.3f m" % [head_err, hand_err, ankle_err])
	player.pitch = 0.8
	await _frames(5)
	var aimed := player.hit_pose()
	hand_err = (rig._limbs["arm_1"][2] as Node3D).global_position.distance_to(aimed.a[4])
	_check(aimed.a[4].y > pose.a[4].y + 0.1 and hand_err < 0.03, "aiming up raises the arms of both", "glove %.2f -> %.2f m, error %.3f m" % [pose.a[4].y, aimed.a[4].y, hand_err])
	player.pitch = 0.0
	player.input.crouch = true
	await _frames(40)
	var low := player.hit_pose()
	head_err = rig._head.global_position.distance_to(low.a[0])
	_check(player.crouch_amount > 0.99 and is_equal_approx(low.a[0].y, pose.a[0].y - (player.config.standing_height - player.config.crouch_height))
		and head_err < 0.03, "crouching lowers the head volume and the visible head together", "head %.2f m, error %.3f m" % [low.a[0].y - player.global_position.y, head_err])
	player.input.crouch = false
	await _frames(40)
	rig.set_view_mode(was_first_person)

func _gravity_checks() -> void:
	for m: float in [0.1, 1.0, 2.5]:
		player.refresh_movement_stats({}, m)
		var st := player.stats
		await _place(Vector3(95, 0.05, -85))
		await _frames(10)
		var y0 := player.global_position.y
		player.input.press("jump")
		var apex := y0
		var frames := 0
		await _frames(2)
		while not player.grounded and frames < int(FPS * 12.0):
			await get_tree().physics_frame
			frames += 1
			apex = maxf(apex, player.global_position.y)
		var air := (frames + 2) / FPS
		var h := st.jump_speed * st.jump_speed / (2.0 * st.gravity)
		var t := 2.0 * st.jump_speed / st.gravity
		_check(player.grounded and absf(apex - y0 - h) < h * 0.03 + 0.05 and absf(air - t) < 0.1,
			"gravity × %.1f: jump apex and air time" % m, "%.2f m in %.2f s (expected %.2f m, %.2f s)" % [apex - y0, air, h, t])
	player.refresh_movement_stats({}, 1.0)
	await _frames(20)


## PBZ-086: the generator's reach model (GenReach) is conservative against the real character: at
## 1× and 2.5× gravity a running jump clears the model's baseline gap and lands on its baseline
## ledge at the model's distance, and a jump with an air dodge clears its skilled gap. Lanes east
## of the course (x 110 and beyond, over the void), one per check.
func _reach_checks() -> void:
	var movement := Balance.active().reach_movement()
	var lane := 0
	for m: float in [1.0, 2.5]:
		var table := GenReach.mode_table(movement, m)
		var ledge := float((table[GenReach.BASELINE] as Array)[0])
		for spec: Array in [[GenReach.BASELINE, 0.0, "baseline gap"], [GenReach.SKILLED, 0.0, "skilled gap"], [GenReach.BASELINE, ledge, "baseline ledge"]]:
			var mode: int = spec[0]
			var rise: float = spec[1]
			var gap := GenReach.reach_of(table, mode, rise)
			var z := 10.0 + lane * 8.0
			lane += 1
			_box(Vector3(20, 1, 4), Vector3(120, -0.5, z))  # takeoff: x 110..130, top 0
			_box(Vector3(12, 1, 4), Vector3(130.0 + gap + 6.0, rise - 0.5, z))  # landing: from 130 + gap, top at the rise
			player.refresh_movement_stats({}, m)
			player.reset_dodges()
			await _place(Vector3(112, 0.05, z))
			player.rotation.y = -PI / 2.0  # forward +X
			player.input.move = Vector2(0, 1)
			await _walk_until(func() -> bool: return player.global_position.x >= 129.7, 5.0)
			player.input.press("jump")
			if mode == GenReach.SKILLED:
				await _frames(3)
				player.input.press("dodge")
			var landed := false
			for i in int(FPS * 4.0):
				await get_tree().physics_frame
				if player.global_position.y < rise - 3.0:
					break
				if player.grounded and player.global_position.x > 130.5:
					landed = true
					break
			var at := player.global_position
			player.input.move = Vector2.ZERO
			_check(landed and at.x > 130.0 + gap and absf(at.y - rise) < 0.1, "reach model × %.1f: %s %.2f m%s" % [m, spec[2], gap, " up %.2f m" % rise if rise > 0.0 else ""],
				"landed at x %.2f y %.2f (edge 130 + %.2f)" % [at.x, at.y, gap])
	player.refresh_movement_stats({}, 1.0)
	player.reset_dodges()
	await _frames(10)


## PBZ-021: from the south-west corner facing north-east, walk, dodge (optional) and jump, then press jump while
## falling (buffered, so it fires on the landing frame) and return the speeds at `hops` + 1 takeoffs
## (the first is the dodge jump). With hops = 0 it returns after the dodge jump, in the air.
func _hop_run(forward_input: bool, hops: int, dodge := true) -> Array[float]:
	player.refresh_movement_stats()
	player.reset_dodges()
	await _place(Vector3(-35, 0.05, 25))
	player.rotation.y = -PI / 4.0  # forward (+X, -Z): 190 m of open floor
	await _frames(20)
	player.input.move = Vector2(0, 1)
	await _frames(30)
	player.input.move = Vector2(0, 1) if forward_input else Vector2.ZERO
	if dodge:
		player.input.press("dodge")
		await _frames(2)
	player.input.press("jump")
	var takeoffs: Array[float] = []
	var jumps := player.jump_count
	for i in int(FPS * 15.0):
		if hops > 0 and not player.grounded and player.velocity.y < 0.0:
			player.input.press("jump")
		await get_tree().physics_frame
		if player.jump_count != jumps:
			jumps = player.jump_count
			takeoffs.append(player.horizontal_speed())
		if takeoffs.size() > hops:
			break
	player.input.move = Vector2.ZERO
	if hops > 0:
		for i in 90:
			await get_tree().physics_frame
			if player.grounded:
				break
		await _frames(20)
	return takeoffs


func _speeds(values: Array[float]) -> String:
	return str(values.map(func(v: float) -> String: return "%.2f" % v))


## PBZ-014: walks (input already set) until `done` or `timeout_sec`, so course checks depend on
## distances, not on the walking speed of the balance configuration.
func _walk_until(done: Callable, timeout_sec: float) -> void:
	for i in int(FPS * timeout_sec):
		if done.call():
			return
		await get_tree().physics_frame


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
	for lane in [[20.0, 30.0], [30.0, 60.0], [60.0, 5.0], [70.0, 15.0]]:  # slopes (PBZ-019: 5° and 15° slide lanes)
		var angle: float = lane[1]
		var length := 8.0
		var r := deg_to_rad(angle)
		_box(Vector3(2, 0.2, length), Vector3(lane[0], length * 0.5 * sin(r) - 0.1, -2.5 - length * 0.5 * cos(r)), Vector3(angle, 0, 0))
	_box(Vector3(3, 0.6, 5), Vector3(40, 1.35 + 0.3, -6.0))  # low ceiling, 1.35 m clearance
	_box(Vector3(4, 3, 0.5), Vector3(50, 1.5, -5.25))  # wall face at z=-5
	# PBZ-022 environment fixtures (north-east corner, clear of the lanes and the hop diagonal).
	var ice := StaticBody3D.new()
	var ice_shape := CollisionShape3D.new()
	var ice_box := BoxShape3D.new()
	ice_box.size = Vector3(12, 0.2, 12)
	ice_shape.shape = ice_box
	ice.add_child(ice_shape)
	ice.position = Vector3(88, -0.09, -28)  # top at y = 0.01
	ice.set_meta(&"surface", &"ice")
	add_child(ice)
	_area(WaterVolume.new(), Vector3(10, 1.4, 10), Vector3(88, 0.7, -48))
	var wind := ForceVolume.new()
	wind.direction = Vector3.RIGHT
	wind.strength = 8.0
	_area(wind, Vector3(10, 8, 10), Vector3(88, 4, -66))
	var fan := ForceVolume.new()
	fan.kind = ForceVolume.Kind.FAN
	fan.direction = Vector3.UP
	fan.strength = 10.0
	_area(fan, Vector3(4, 8, 4), Vector3(78, 4, -50))
	var pad := LaunchPad.new()
	pad.direction = Vector3(0, 1, -0.5)
	pad.speed = 18.0
	_area(pad, Vector3(3, 1.2, 3), Vector3(78, 0.6, -30))
	# PBZ-024 safety-envelope fixtures (south-west, clear of the hop diagonal): a 10 cm wall and a
	# 10 cm floor slab hit at the safe speed limit.
	_box(Vector3(0.1, 4, 10), Vector3(-15, 2, -70))
	_box(Vector3(6, 0.1, 6), Vector3(-30, 3, -90))


func _area(area: Area3D, size: Vector3, center: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	area.add_child(shape)
	area.position = center
	add_child(area)
