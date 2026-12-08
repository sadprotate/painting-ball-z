## PBZ-097 (GEN-09, MOV-10): headless physics checks of generated moving platforms with a scripted
## local character, no session (the arena clock is MatchPhases.offline_arena_ms, physics time):
##   godot --headless --fixed-fps 60 --path . res://tests/probes/platform_probe.tscn -- --profile=dev7 --provider=none
## For arenas with platforms forced on at gravity ×1 (a city), ×0.5, ×2.5 and ×0.1 when one exists:
##   - boarding: placed on a platform resting at its near dock, the character stands on it
##     (`on_platform`);
##   - ride: the platform carries it to the far dock: its offset from the slab's top centre stays
##     put, it stays on the platform, and the host's platform allowance (WorldSync._platform_carrier)
##     and ride check (WorldSync.ride_claim) accept every sampled state; a forged ride (wrong arena
##     time or a place off the slab) is refused;
##   - display: a remote proxy fed the rider's encoded state keeps its place on the platform while
##     the platform moves on without new states (ride-relative presentation);
##   - paintballs (GEN-09 "no paintball destruction"): a ball falling onto the slab ends there as
##     a world hit on the platform itself, which is left unchanged;
##   - leaving: at the far dock the character jumps forward onto the dock's ground (at gravity
##     below ×1, where a full jump would sail over the small dock area, it walks across);
##   - momentum: a jump on the platform at its peak speed keeps the platform's motion and, at
##     gravity ×1 and above (a flight short against the move; in a long low-gravity flight the
##     platform slows down under the jumper, as it should), lands back on it.
## Exit 0 = all checks passed.
extends Node3D

const SEARCH_SEEDS := 60
## Largest drift of the rider's offset on the slab while carried (m).
const DRIFT := 0.15

var arena: GeneratedArena
var player: PlayerCharacter
var proxy: PlayerCharacter
var _failures := PackedStringArray()
var _checks := 0


func _ready() -> void:
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("platform-probe", true, PlayerConfig.load_default())
	player.input.scripted = true
	proxy = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	proxy.setup("platform-proxy", false, PlayerConfig.load_default())
	var first := true
	for case: Array in [["city", 1.0], ["islands", 0.5], ["temple", 2.5], ["donut", 0.1]]:
		var family: String = case[0]
		var m: float = case[1]
		var result := _generate(family, m)
		if result == null and m != 0.1:
			for other: String in ["donut", "islands", "city", "temple", "open"]:
				result = _generate(other, m)
				if result != null:
					break
		if result == null:
			_check(m == 0.1, "an arena with a platform at gravity ×%s" % GenSelectionStage.gravity_text(m), "none in %d seeds" % SEARCH_SEEDS)
			continue
		await _enter(result)
		if first:
			add_child(player)
			add_child(proxy)
			# The proxy stands where the rider stands (on a real peer a rider and its own proxy
			# never meet): it must neither collide nor push (player separation, PBZ-023).
			proxy.collision_layer = 0
			proxy.collision_mask = 0
			proxy.remove_from_group(PlayerCharacter.PLAYER_GROUP)
			first = false
		player.refresh_movement_stats({}, m)
		await _frames(5)
		await _run(FeatureKit.of_kind(arena.features, "platform")[0], m)
		arena.queue_free()
		await _frames(2)
	print("PLATFORM_PROBE %d checks, %d failures %s" % [_checks, _failures.size(), str(_failures)])
	player.queue_free()
	proxy.queue_free()
	await Audio.shutdown()
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run(record: Dictionary, m: float) -> void:
	var platform: MovingPlatform = arena.moving_platforms()[0]
	var label := "×%s %s (%.1f m, %.1f m rise, peak %.1f m/s)" % [GenSelectionStage.gravity_text(m), str(record["id"]),
		(record["from"] as Vector3).distance_to(record["to"]), (record["to"] as Vector3).y - (record["from"] as Vector3).y,
		FeatureKit.platform_peak_speed(record)]
	var period := FeatureKit.platform_period(record)
	var move := float(record["move"])
	var dwell := float(record["dwell"])
	var t0 := fposmod(-float(record["offset"]), period)  # resting at `from`, its dwell beginning
	# Boarding.
	MatchPhases.offline_arena_ms = t0 * 1000.0
	await _frames(1)
	var from: Vector3 = record["from"]
	var to: Vector3 = record["to"]
	var along := Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
	player.teleport(from + Vector3.UP * 0.05, atan2(-along.x, -along.z))
	for f in 60:  # ×0.1 gravity settles the 5 cm drop in about 14 frames
		await get_tree().physics_frame
		if f >= 4 and player.grounded and player.on_platform == platform:
			break
	var boarded := player.grounded and player.on_platform == platform
	_check(boarded, "%s: a character placed on the resting platform stands on it" % label,
		"grounded %s, on %s, at %s (platform %s)" % [player.grounded, str(player.on_platform), str(player.global_position), str(platform.global_position)])
	if not boarded:
		return
	# Ride to the far dock.
	var offset := player.global_position - platform.global_position
	var drift := 0.0
	var off_frames := 0
	var frames := 0
	var refused := 0
	var claims := 0
	var shown := 0.0
	var previous := player.global_position
	var until := t0 + dwell + move + 0.2
	while MatchPhases.offline_arena_ms / 1000.0 < until:
		await get_tree().physics_frame
		frames += 1
		drift = maxf(drift, (player.global_position - platform.global_position - offset).length())
		if player.on_platform != platform:
			off_frames += 1
		if frames % 3 == 0:
			if WorldSync._platform_carrier(previous, player.global_position).is_empty():
				refused += 1
			var s := PlayerStateCodec.decode(PlayerStateCodec.encode(WorldSync._local_state(player)))
			claims += 1 if WorldSync.ride_claim(s) == platform.index + 1 else 0
			previous = player.global_position
			if frames % 30 == 0:
				shown = maxf(shown, await _proxy_error(s, platform))
	var samples := frames / 3
	_check(drift < DRIFT and off_frames <= 2 and player.global_position.distance_to(to + offset) < 0.3,
		"%s: carried to the far dock, keeping its place on the slab" % label,
		"offset drift %.3f m, %d of %d frames off the platform, %.2f m from the far end" % [drift, off_frames, frames, player.global_position.distance_to(to + offset)])
	_check(refused == 0 and claims == samples, "%s: the host's platform allowance and ride check accept the ride" % label,
		"%d of %d samples outside the allowance, %d of %d rides accepted" % [refused, samples, claims, samples])
	_check(shown < 0.05, "%s: a remote proxy keeps its place on the moving platform between states" % label, "largest error %.3f m" % shown)
	var forged := PlayerStateCodec.decode(PlayerStateCodec.encode(WorldSync._local_state(player)))
	var late := forged.duplicate()
	late.rt = maxi(0, int(late.rt) - 3000)
	var away := forged.duplicate()
	away.pos = (away.pos as Vector3) + Vector3(5.0, 0.0, 5.0)
	_check(WorldSync.ride_claim(forged) == platform.index + 1 and WorldSync.ride_claim(late) == 0 and WorldSync.ride_claim(away) == 0,
		"%s: a forged ride (old arena time, off the slab) is refused" % label, "honest %d, late %d, away %d" % [WorldSync.ride_claim(forged),
			WorldSync.ride_claim(late), WorldSync.ride_claim(away)])
	# Paintballs: a ball falling onto the slab beside the rider hits the platform like any world
	# surface (the host's flight, ProjectileFlight); the platform keeps its record and its place.
	var drop := platform.global_position + Vector3(1.0, 2.0, 1.0)
	var ball := ProjectileFlight.launch("platform-probe", 1, 0.0, drop, Vector3.DOWN * 30.0, Vector3.DOWN * 18.0, 2.0)
	var splat := ball.advance(get_world_3d().direct_space_state, 2000.0, arena)
	var intact := platform.record == record and is_instance_valid(platform) and platform.global_position.distance_to(platform.top_at(platform.last_t)) < 0.001
	_check(int(splat.get("kind", -1)) == ProjectileFlight.Kind.WORLD and splat.get("collider") == platform
		and absf((splat.get("point", Vector3.INF) as Vector3).y - platform.global_position.y) < 0.05 and intact,
		"%s: a paintball hits the slab like any world surface and leaves the platform unchanged" % label,
		"%s on %s at %s, platform kept %s" % [ProjectileFlight.KIND_NAMES[int(splat.get("kind", ProjectileFlight.Kind.EXPIRED))], str(splat.get("collider")),
			str(splat.get("point")), intact])
	# Leaving: walk to the slab's far edge and jump (or, below ×1, walk) onto the far dock while
	# the platform rests there; the stick is released a metre past the edge.
	var jump := m >= 1.0
	player.input.move = Vector2(0, 1)
	var left := false
	var landed := false
	for f in 600:
		await get_tree().physics_frame
		var ahead := (player.global_position - platform.global_position).dot(along)
		if ahead > GenPlatformStage.SIDE * 0.5 + 1.0:
			player.input.move = Vector2.ZERO
		if not left and jump and ahead >= GenPlatformStage.SIDE * 0.5 - 0.5:
			player.input.press("jump")
			left = true
		elif not left and not jump and player.on_platform == null:
			left = true
		if left and f > 5 and player.grounded and player.on_platform == null:
			landed = true
			break
	player.input.move = Vector2.ZERO
	await _frames(5)
	var beyond := (player.global_position - to).dot(along)
	_check(landed and player.on_platform == null and beyond > GenPlatformStage.SIDE * 0.5 and absf(player.global_position.y - to.y) < 0.4,
		"%s: a %s forward at the far dock lands on the dock's ground" % [label, "jump" if jump else "walk"],
		"landed %s, on %s, %.2f m beyond the slab's centre, height %.2f m" % [landed, str(player.on_platform), beyond, player.global_position.y - to.y])
	# Momentum: board again and jump at the peak speed of the next move (back toward `from`).
	MatchPhases.offline_arena_ms = (t0 + dwell + move) * 1000.0  # resting at `to`, its dwell beginning
	await _frames(1)
	player.teleport(to + Vector3.UP * 0.05, atan2(-along.x, -along.z))
	var peak_at := t0 + 2.0 * dwell + move * 1.5
	while MatchPhases.offline_arena_ms / 1000.0 < peak_at:
		await get_tree().physics_frame
	var carried := player.on_platform == platform
	var platform_velocity := platform.velocity_at(platform.last_t)
	player.input.press("jump")
	var kept := INF
	for f in 10:
		await get_tree().physics_frame
		if not player.grounded:
			kept = Vector2(player.velocity.x - platform_velocity.x, player.velocity.z - platform_velocity.z).length()
			break
	var back_on := false
	for f in 180:
		await get_tree().physics_frame
		if player.grounded:
			back_on = player.on_platform == platform
			break
	_check(carried and kept < 0.3 and (back_on or m < 1.0), "%s: a jump at the platform's peak speed keeps its motion%s" % [label,
		" and lands back on it" if m >= 1.0 else ""],
		"carried %s, horizontal velocity %.2f m/s from the platform's (%.2f m/s), landed on it %s" % [carried, kept,
			Vector2(platform_velocity.x, platform_velocity.z).length(), back_on])


## Feeds the decoded rider state `s` to the remote proxy, then lets the platform move on for 20
## frames without new states: the proxy's largest distance from the rider's place on the slab (m).
func _proxy_error(s: Dictionary, platform: MovingPlatform) -> float:
	proxy.reset_net_state(s.pos, float(s.yaw))
	var state := s.duplicate()
	state.t = Time.get_ticks_msec()
	proxy.push_net_state(state)
	var local := (s.pos as Vector3) - platform.top_at(float(s.rt) / 1000.0)
	var worst := 0.0
	for f in 20:
		await get_tree().physics_frame
		proxy._remote_update(1.0 / 60.0)
		worst = maxf(worst, proxy.global_position.distance_to(platform.global_position + local))
	return worst


## Builds `result` as the probe's arena (before the characters in the tree order).
func _enter(result: GenResult) -> void:
	arena = (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	_check(why == "", "the arena builds", why)
	add_child(arena)
	move_child(arena, 0)
	await _frames(2)
	print("  arena %s (%s, gravity ×%s): %s" % [GenDescriptor.seed_text(result.descriptor.seed_value), str((result.definition["topology"] as Dictionary).get("family", "?")),
		GenSelectionStage.gravity_text(float(result.definition["gravity"])),
		", ".join(PackedStringArray(FeatureKit.of_kind(arena.features, "platform").map(func(f: Dictionary) -> String: return str(f["id"]))))])


## The first arena of `family` (4 players, gravity × `gravity`) with a platform, platforms forced on.
func _generate(family: String, gravity: float) -> GenResult:
	var cfg := Balance.active()
	var saved := {topology_weights = cfg.topology_weights, gravity_weights = cfg.gravity_weights, platform_chance = cfg.platform_chance}
	cfg.platform_chance = 1.0
	cfg.topology_weights = _one_hot(GenTopologyStage.FAMILY_IDS.size(), GenTopologyStage.FAMILY_IDS.find(family))
	cfg.gravity_weights = _one_hot(cfg.gravity_multipliers.size(), cfg.gravity_multipliers.find(gravity))
	var found: GenResult = null
	for s in SEARCH_SEEDS:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(9700 + s, 4))
		if result.ok() and not FeatureKit.of_kind(result.definition["features"], "platform").is_empty():
			found = result
			break
	for key: String in saved:
		cfg.set(key, saved[key])
	return found


static func _one_hot(n: int, index: int) -> PackedFloat64Array:
	var weights := PackedFloat64Array()
	weights.resize(n)
	weights.fill(0.0)
	weights[index] = 1.0
	return weights


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _check(ok: bool, what: String, detail: String) -> void:
	_checks += 1
	print("  %s %s: %s" % ["ok" if ok else "FAILED", what, detail])
	if not ok:
		_failures.append("%s: %s" % [what, detail])
		push_error("PLATFORM_PROBE CHECK FAILED: %s: %s" % [what, detail])
