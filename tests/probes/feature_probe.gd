## PBZ-094 (GEN-08, MOV-10): headless physics checks of the generated environmental features with a
## scripted local character, no session:
##   godot --headless --fixed-fps 60 --path . res://tests/probes/feature_probe.tscn -- --profile=dev7 --provider=none
## Generates an open arena with ice and water forced on (chances 1, normal gravity), builds it and:
##   - basins: at 1× and 2.5× gravity the character walks from outside a basin over its steps and
##     rim into the water, along its floor (in water, at the water gait) and out over the far
##     steps back onto the ground: no jump, never stuck;
##   - ice: standing on a sheet reports ice (slippery floor), braking from 4 m/s slides several
##     times farther than on the arena's ordinary ground beside a spawn; the sheet has no edge a
##     walking character trips on (walks on and off it).
## Exit 0 = all checks passed.
extends Node3D

const SEARCH_SEEDS := 60
const BASIN_SECONDS := 15.0
const SLIDE_SPEED := 4.0

var arena: GeneratedArena
var player: PlayerCharacter
var _failures := PackedStringArray()
var _checks := 0


func _ready() -> void:
	var result := _generate()
	if result == null:
		print("FEATURE_PROBE 1 checks, 1 failures [\"no arena with a basin and an ice sheet in %d seeds\"]" % SEARCH_SEEDS)
		get_tree().quit(1)
		return
	arena = (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	_check(why == "", "the arena builds", why)
	add_child(arena)
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("feature-probe", true, PlayerConfig.load_default())
	player.input.scripted = true
	add_child(player)
	await _frames(10)
	print("  arena %s: %s" % [GenDescriptor.seed_text(result.descriptor.seed_value), ", ".join(PackedStringArray(arena.features.map(func(f: Dictionary) -> String: return str(f["id"]))))])
	await _run()
	print("FEATURE_PROBE %d checks, %d failures %s" % [_checks, _failures.size(), str(_failures)])
	player.queue_free()
	arena.queue_free()
	await Audio.shutdown()
	get_tree().quit(0 if _failures.is_empty() else 1)


## The first open arena (4 players, normal gravity) with a water basin and an ice sheet, with ice and
## water forced on; the balance values are restored afterwards.
func _generate() -> GenResult:
	var cfg := Balance.active()
	var saved := [cfg.ice_chance, cfg.water_chance, cfg.topology_weights, cfg.gravity_weights]
	cfg.ice_chance = 1.0
	cfg.water_chance = 1.0
	cfg.topology_weights = _one_hot(GenTopologyStage.FAMILY_IDS.size(), GenTopologyStage.FAMILY_IDS.find("open"))
	cfg.gravity_weights = _one_hot(cfg.gravity_multipliers.size(), cfg.gravity_multipliers.find(1.0))
	var found: GenResult = null
	for s in SEARCH_SEEDS:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(9400 + s, 4))
		if result.ok() and not FeatureKit.of_kind(result.definition["features"], "water").is_empty() \
				and FeatureKit.of_kind(result.definition["features"], "ice").any(func(f: Dictionary) -> bool: return FeatureKit.reach(f) >= 2.5):
			found = result
			break
	cfg.ice_chance = saved[0]
	cfg.water_chance = saved[1]
	cfg.topology_weights = saved[2]
	cfg.gravity_weights = saved[3]
	return found


func _run() -> void:
	var basin: Dictionary = FeatureKit.of_kind(arena.features, "water")[0]
	var c: Vector3 = basin["center"]
	var basis := Basis(Vector3.UP, float(basin["yaw"]))
	var hx := GenFeatureStage.basin_half_extents(basin).x
	var gait := player.stats.move_speed
	for m: float in [1.0, 2.5]:
		player.refresh_movement_stats({}, m)
		# Start inside the flat margin the site test guarantees around the steps, facing local +x.
		player.teleport(c + basis * Vector3(-(hx + GenFeatureStage.WATER_MARGIN * 0.9), 0.05, 0.0), float(basin["yaw"]) - PI * 0.5)
		await _frames(5)
		player.input.move = Vector2(0, 1)
		var wet := false
		var floor_speed := -1.0
		var exited := false
		var highest := -INF
		for f in int(BASIN_SECONDS * 60.0):
			await get_tree().physics_frame
			var local := basis.inverse() * (player.global_position - c)
			highest = maxf(highest, local.y)
			wet = wet or player.in_water
			if absf(local.x) < 0.4 and player.grounded and absf(local.y) < 0.1 and player.in_water:
				floor_speed = Vector2(player.velocity.x, player.velocity.z).length()
			if local.x > hx + 0.3 and player.grounded and absf(local.y) < 0.15:
				exited = true
				break
		player.input.move = Vector2.ZERO
		var water_gait := gait * Balance.active().water_movement_factor
		var at := basis.inverse() * (player.global_position - c)
		_check(wet and floor_speed >= 0.0 and floor_speed <= water_gait + 0.3 and exited and highest <= GenFeatureStage.RIM_HEIGHT + 0.2,
			"gravity ×%s: walks over the steps into the basin, along its floor in water and out again" % GenSelectionStage.gravity_text(m),
			"wet %s, floor speed %.2f m/s (water gait %.2f), out %s at %s, highest %.2f m" % [wet, floor_speed, water_gait, exited, str(at), highest])
		await _frames(10)
	player.refresh_movement_stats({}, 1.0)
	# Ice: the largest sheet; braking there against braking beside spawn 0 (ordinary ground).
	var sheets := FeatureKit.of_kind(arena.features, "ice")
	sheets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return FeatureKit.reach(a) > FeatureKit.reach(b))
	var sheet: Dictionary = sheets[0]
	var top: Vector3 = sheet["center"]
	var on_ice := await _slide(top + Vector3.UP * 0.05)
	var ground := await _slide(arena.spawn_transform(0).origin + Vector3.UP * 0.05)
	_check(on_ice[0] and not ground[0] and on_ice[1] > 0.3 and on_ice[1] > ground[1] * 3.0,
		"ice: the sheet is slippery and braking from %.0f m/s slides farther than on ordinary ground" % SLIDE_SPEED,
		"ice %s %.2f m, ground %s %.2f m" % [on_ice[0], on_ice[1], ground[0], ground[1]])
	# Walk across the sheet's edge and back: no step trips the character.
	# From inside the flat margin on the +Z side across the sheet to its -Z side, facing -Z.
	player.teleport(top + Vector3(0.0, 0.05, FeatureKit.reach(sheet) + GenFeatureStage.ICE_MARGIN * 0.8), 0.0)
	await _frames(5)
	player.input.move = Vector2(0, 1)
	var crossed := false
	var was_on := false
	for f in 300:
		await get_tree().physics_frame
		was_on = was_on or player.on_ice
		if player.global_position.z < top.z - FeatureKit.reach(sheet) - 0.2:
			crossed = true
			break
	player.input.move = Vector2.ZERO
	_check(crossed and was_on and player.grounded, "ice: walking onto the sheet and off its far side", "crossed %s, on ice %s" % [crossed, was_on])


## Teleports to `at` (facing -Z), gives the character SLIDE_SPEED forward and lets it brake without
## input: [stood on ice, sliding distance].
func _slide(at: Vector3) -> Array:
	player.teleport(at, 0.0)
	await _frames(10)
	var ice := player.on_ice
	var start := player.global_position
	player.velocity = Vector3.FORWARD * SLIDE_SPEED
	for f in 180:
		await get_tree().physics_frame
		if Vector2(player.velocity.x, player.velocity.z).length() < 0.05:
			break
	var d := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	return [ice, d]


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
		push_error("FEATURE_PROBE CHECK FAILED: %s: %s" % [what, detail])
