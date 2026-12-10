## PBZ-094/PBZ-095 (GEN-08, MOV-10): headless physics checks of the generated environmental features
## with a scripted local character, no session:
##   godot --headless --fixed-fps 60 --path . res://tests/probes/feature_probe.tscn -- --profile=dev7 --provider=none
## Generates an open arena with ice and water forced on (chances 1, normal gravity), builds it and:
##   - basins: at 1× and 2.5× gravity the character walks from outside a basin over its steps and
##     rim into the water, along its floor (in water, at the water gait) and out over the far
##     steps back onto the ground: no jump, never stuck;
##   - ice: standing on a sheet reports ice (slippery floor), braking from 4 m/s slides several
##     times farther than on the arena's ordinary ground beside a spawn; the sheet has no edge a
##     walking character trips on (walks on and off it).
## Then a second open arena with wind and fans forced on (normal gravity):
##   - fans: standing on the housing never lifts the character; a jump in the updraft rises to
##     about jump_speed² / (2 (g − strength)) (well above an ordinary jump) and lands again; walking
##     off the housing leaves the updraft onto the ground;
##   - wind: standing in a zone drifts little (ground braking); a jump is carried downwind
##     (about strength × air time); walking upwind crosses the whole zone.
## Then PBZ-096 launch pads (pads forced on): at 1× (a city pad landing off the main region when
## one exists), 0.5× and 2.5× gravity the character walks onto a pad from behind and from the
## side: it is launched (the host's pad search finds the pad at the launch point), stays in bounds
## and lands on its feet within the landing area (LANDING_RADIUS, LANDING_STEP). At 0.1× the
## speed range gives no valid arc (too flat to lift or too high for the bounds): none expected.
## Exit 0 = all checks passed.
extends Node3D

const SEARCH_SEEDS := 60
const BASIN_SECONDS := 15.0
const SLIDE_SPEED := 4.0
const STAND_SECONDS := 2.0
const UPWIND_SECONDS := 8.0

var arena: GeneratedArena
var player: PlayerCharacter
var _failures := PackedStringArray()
var _checks := 0


func _ready() -> void:
	var result := _generate({ice_chance = 1.0, water_chance = 1.0}, func(def: Dictionary) -> bool:
		var features: Array = def["features"]
		return not FeatureKit.of_kind(features, "water").is_empty() and FeatureKit.of_kind(features, "ice").any(func(f: Dictionary) -> bool: return FeatureKit.reach(f) >= 2.5))
	if result == null:
		print("FEATURE_PROBE 1 checks, 1 failures [\"no arena with a basin and an ice sheet in %d seeds\"]" % SEARCH_SEEDS)
		get_tree().quit(1)
		return
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("feature-probe", true, PlayerConfig.load_default())
	player.input.scripted = true
	await _enter(result)
	add_child(player)
	await _frames(10)
	await _run()
	arena.queue_free()
	await _frames(2)
	var airy := _generate({ice_chance = 0.0, ice_snow_chance = 0.0, water_chance = 0.0, wind_chance = 1.0, fan_chance = 1.0}, func(def: Dictionary) -> bool:
		var features: Array = def["features"]
		return not FeatureKit.of_kind(features, "wind").is_empty() and not FeatureKit.of_kind(features, "fan").is_empty())
	_check(airy != null, "an open arena with a wind zone and a fan", GenDescriptor.seed_text(airy.descriptor.seed_value) if airy != null else "none in %d seeds" % SEARCH_SEEDS)
	if airy != null:
		await _enter(airy)
		await _frames(10)
		await _run_airflow()
		arena.queue_free()
		await _frames(2)
	await _run_pads()
	print("FEATURE_PROBE %d checks, %d failures %s" % [_checks, _failures.size(), str(_failures)])
	player.queue_free()
	await Audio.shutdown()
	get_tree().quit(0 if _failures.is_empty() else 1)


## Builds `result` as the probe's arena (before the player in the tree order).
func _enter(result: GenResult) -> void:
	arena = (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	_check(why == "", "the arena builds", why)
	add_child(arena)
	move_child(arena, 0)
	await _frames(2)
	print("  arena %s: %s" % [GenDescriptor.seed_text(result.descriptor.seed_value), ", ".join(PackedStringArray(arena.features.map(func(f: Dictionary) -> String: return str(f["id"]))))])


## The first arena of `family` (4 players, gravity × `gravity`) whose definition satisfies `wanted`,
## with the balance values of `chances` forced; every forced value is restored afterwards.
func _generate(chances: Dictionary, wanted: Callable, family := "open", gravity := 1.0) -> GenResult:
	var cfg := Balance.active()
	var saved := {topology_weights = cfg.topology_weights, gravity_weights = cfg.gravity_weights}
	for key: String in chances:
		saved[key] = cfg.get(key)
		cfg.set(key, chances[key])
	cfg.topology_weights = _one_hot(GenTopologyStage.FAMILY_IDS.size(), GenTopologyStage.FAMILY_IDS.find(family))
	cfg.gravity_weights = _one_hot(cfg.gravity_multipliers.size(), cfg.gravity_multipliers.find(gravity))
	var found: GenResult = null
	for s in SEARCH_SEEDS:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(9400 + s, 4))
		if result.ok() and wanted.call(result.definition):
			found = result
			break
	for key: String in saved:
		cfg.set(key, saved[key])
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


## PBZ-095: fans and wind in the second arena.
func _run_airflow() -> void:
	player.refresh_movement_stats({}, 1.0)
	var range_ := Balance.active().fan_acceleration_range
	var g := player.stats.gravity
	var js := player.stats.jump_speed
	var fan: Dictionary = FeatureKit.of_kind(arena.features, "fan")[0]
	var top: Vector3 = fan["center"]
	var s := clampf(float(fan["strength"]), range_.x, range_.y)
	# Standing on the housing: never lifted.
	player.teleport(top + Vector3.UP * 0.05, 0.0)
	await _frames(int(STAND_SECONDS * 60.0))
	var stood := player.grounded and absf(player.global_position.y - top.y) < 0.05
	_check(stood, "fan: standing on the housing (updraft %.2f m/s², gravity %.1f) never lifts the character" % [s, g],
		"grounded %s, height above the housing %.3f m" % [player.grounded, player.global_position.y - top.y])
	# A jump in the updraft: about js² / (2 (g − s)) high, then down again.
	player.input.press("jump")
	var apex := 0.0
	var landed := false
	var left_ground := false
	for f in 300:
		await get_tree().physics_frame
		apex = maxf(apex, player.global_position.y - top.y)
		left_ground = left_ground or not player.grounded
		if left_ground and player.grounded:
			landed = true
			break
	var expected := js * js / (2.0 * (g - s))
	var plain := js * js / (2.0 * g)
	_check(landed and apex > plain * 1.5 and absf(apex - expected) < expected * 0.12 + 0.1,
		"fan: a jump in the updraft rises well above an ordinary jump and lands again",
		"apex %.2f m (expected %.2f m, ordinary %.2f m), landed %s" % [apex, expected, plain, landed])
	# Walking off the housing: out of the updraft and down onto the ground.
	await _frames(10)
	player.input.move = Vector2(0, 1)
	for f in 120:
		await get_tree().physics_frame
		if not FeatureKit.in_airflow(fan, player.global_position + Vector3.UP * MovementEnvironment.SAMPLE_HEIGHT) and player.grounded:
			break
	player.input.move = Vector2.ZERO
	await _frames(30)
	var feet := player.global_position
	var ground := GenFeatureStage.feature_ground(fan)
	_check(player.grounded and not FeatureKit.in_airflow(fan, feet + Vector3.UP * MovementEnvironment.SAMPLE_HEIGHT) and absf(feet.y - ground) < 0.1,
		"fan: walking off the housing leaves the updraft onto the ground",
		"grounded %s at %s (ground %.2f)" % [player.grounded, str(feet), ground])
	# Wind: the largest zone.
	var zones := FeatureKit.of_kind(arena.features, "wind")
	zones.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["size"] as Vector3).z > (b["size"] as Vector3).z)
	var zone: Dictionary = zones[0]
	var c: Vector3 = zone["center"]
	var d := FeatureKit.airflow_direction(zone)
	var w := clampf(float(zone["strength"]), range_.x, range_.y)
	var half_length := (zone["size"] as Vector3).z * 0.5
	player.teleport(c + Vector3.UP * 0.05, 0.0)
	await _frames(10)
	var start := player.global_position
	await _frames(int(STAND_SECONDS * 60.0))
	var drift := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	_check(player.grounded and drift < 0.6, "wind: standing in a %.2f m/s² zone drifts little (ground braking)" % w,
		"drift %.2f m in %.0f s" % [drift, STAND_SECONDS])
	# A jump from the zone's upwind third is carried downwind.
	player.teleport(c - d * half_length * 0.4 + Vector3.UP * 0.05, 0.0)
	await _frames(10)
	start = player.global_position
	player.input.press("jump")
	var air := 0.0
	left_ground = false
	var carried := 0.0
	for f in 240:
		await get_tree().physics_frame
		if not player.grounded:
			left_ground = true
			air += 1.0 / 60.0
		elif left_ground:
			carried = player.velocity.dot(d)
			break
	var moved := (player.global_position - start).dot(d)
	_check(left_ground and moved > 0.25 * w * air * air and carried > 0.0,
		"wind: a jump is carried downwind",
		"air %.2f s, carried %.2f m downwind (pure push %.2f m), downwind speed at landing %.2f m/s" % [air, moved, 0.5 * w * air * air, carried])
	# Walking upwind from the downwind end crosses the zone.
	player.teleport(c + d * (half_length - 0.5) + Vector3.UP * 0.05, float(zone["yaw"]) + PI)
	await _frames(10)
	player.input.move = Vector2(0, 1)
	var crossed := false
	for f in int(UPWIND_SECONDS * 60.0):
		await get_tree().physics_frame
		if (player.global_position - c).dot(d) < -half_length - 0.3:
			crossed = true
			break
	player.input.move = Vector2.ZERO
	_check(crossed, "wind: walking upwind crosses the whole %.1f m zone" % (half_length * 2.0),
		"reached %.2f m from the centre along the wind" % (player.global_position - c).dot(d))


## PBZ-096: flights from generated pads at several gravities.
func _run_pads() -> void:
	var has_pad := func(def: Dictionary) -> bool: return not FeatureKit.of_kind(def["features"], "pad").is_empty()
	var lands_away := func(def: Dictionary) -> bool:
		for pad: Dictionary in FeatureKit.of_kind(def["features"], "pad"):
			if _pad_tag(def, pad) != "walk":
				return true
		return false
	for m: float in [1.0, 0.5, 2.5]:
		var result: GenResult = null
		if m == 1.0:
			result = _generate({pad_chance = 1.0}, lands_away, "city", m)
		if result == null:
			result = _generate({pad_chance = 1.0}, has_pad, "open", m)
		_check(result != null, "pads at gravity ×%s: an arena with a pad" % GenSelectionStage.gravity_text(m),
			GenDescriptor.seed_text(result.descriptor.seed_value) if result != null else "none in %d seeds" % SEARCH_SEEDS)
		if result == null:
			continue
		await _enter(result)
		await _frames(5)
		player.refresh_movement_stats({}, m)
		var pads := FeatureKit.of_kind(arena.features, "pad")
		pads.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _pad_tag(result.definition, a) != "walk" and _pad_tag(result.definition, b) == "walk")
		var pad: Dictionary = pads[0]
		for side: bool in [false, true]:
			var flight := await _fly(pad, side)
			_check(flight["launched"] and flight["found"] and flight["in_bounds"] and flight["landed"] and flight["miss"] <= GenPadStage.LANDING_RADIUS
				and absf(flight["dy"]) <= GenPadStage.LANDING_STEP + 0.15,
				"pad at gravity ×%s (%.1f m/s, landing on %s), entered from the %s: launched, in bounds, lands in the landing area"
					% [GenSelectionStage.gravity_text(m), (pad["launch"] as Vector3).length(), _pad_tag(result.definition, pad), "side" if side else "back"],
				"launched %s (host finds pad %s), %.1f s in the air, landed %s %.2f m from the target, height %.2f m, in bounds %s"
					% [flight["launched"], flight["found"], flight["air"], flight["landed"], flight["miss"], flight["dy"], flight["in_bounds"]])
		arena.queue_free()
		await _frames(2)
	player.refresh_movement_stats({}, 1.0)


## The reach tag ("walk" = the main region) of a pad record's landing region.
static func _pad_tag(def: Dictionary, pad: Dictionary) -> String:
	for region: Dictionary in def.get("reach", {}).get("regions", []):
		if region["id"] == pad["region"]:
			return str(region["tag"])
	return "?"


## Walks onto `pad` along its launch direction (or across it from the side) and flies:
## {launched, found (host pad search at the launch point), air (s), landed, miss (m from the
## target, horizontal), dy (landing height − target height), in_bounds}.
func _fly(pad: Dictionary, from_side: bool) -> Dictionary:
	var top: Vector3 = pad["center"]
	var target: Vector3 = pad["target"]
	var launch: Vector3 = pad["launch"]
	var ahead := Vector3(launch.x, 0.0, launch.z).normalized()
	var approach := ahead.cross(Vector3.UP) if from_side else ahead
	player.teleport(top - approach * 2.2 + Vector3.UP * 0.05, atan2(-approach.x, -approach.z))
	await _frames(10)
	player.input.move = Vector2(0, 1)
	var out := {launched = false, found = false, air = 0.0, landed = false, miss = INF, dy = INF, in_bounds = true}
	for f in 120:
		await get_tree().physics_frame
		if not player.grounded and player.velocity.y > 1.0:
			out["launched"] = true
			var near := MovementEnvironment.pads_near(get_world_3d().direct_space_state, player.global_position, WorldSync.PAD_REACH)
			out["found"] = near.any(func(p: LaunchPad) -> bool: return str(p.get_meta(&"feature_id", "")) == str(pad["id"]))
			break
	player.input.move = Vector2.ZERO
	if not out["launched"]:
		return out
	for f in int((GenPadStage.MAX_FLIGHT + 2.0) * 60.0):
		await get_tree().physics_frame
		out["air"] = float(out["air"]) + 1.0 / 60.0
		out["in_bounds"] = bool(out["in_bounds"]) and arena.playable_bounds.has_point(player.global_position)
		if player.grounded:
			out["landed"] = true
			break
	var at := player.global_position
	out["miss"] = Vector2(at.x - target.x, at.z - target.z).length()
	out["dy"] = at.y - target.y
	return out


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
