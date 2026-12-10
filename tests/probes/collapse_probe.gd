## PBZ-098 (GEN-09): headless physics checks of generated breaking and collapsing bridges with a
## scripted local character, no session. The arena clock is MatchPhases.offline_arena_ms (physics
## time), and the probe plays the host: every physics frame it runs Collapses.detect with the
## character's feet while it stands.
##   godot --headless --fixed-fps 60 --path . res://tests/probes/collapse_probe.tscn -- --profile=dev7 --provider=none
## A breaking ("step") bridge at gravity ×1 and ×0.5:
##   - standing: placed on a middle tile, the character stands on it; the host triggers that tile
##     alone; the tile shakes for the warning while the character still stands on it, and standing
##     on it is not stable ground for fall attribution; then the tile gives way and the character
##     falls through within a second while the neighbouring tiles stay;
##   - paintballs (GEN-09 "no paintball destruction"): a ball dropped on an intact tile ends there as
##     a world hit and changes nothing; one dropped through the fallen tile passes it;
##   - reappearance: after the reset the fallen tile is solid again and its trigger is forgotten;
##   - stable ground: back on the dock the character stands on stable ground;
##   - crossing: walking from the near dock across the whole bridge, the character reaches the far
##     dock while every tile it crossed gives way behind it.
## A collapsing ("timer") bridge at gravity ×1: placed on it before its first collapse, the
## character stands through the schedule's warning, then the whole bridge drops at the scheduled
## time and the character falls; the bridge stands up again after the reset.
## Exit 0 = all checks passed.
extends Node3D

const SEARCH_SEEDS := 60

var arena: GeneratedArena
var player: PlayerCharacter
var _failures := PackedStringArray()
var _checks := 0


func _ready() -> void:
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("collapse-probe", true, PlayerConfig.load_default())
	player.input.scripted = true
	var first := true
	for case: Array in [["step", 1.0], ["step", 0.5], ["timer", 1.0]]:
		var trigger: String = case[0]
		var m: float = case[1]
		var result: GenResult = null
		for family: String in ["donut", "temple", "city", "islands", "open"]:
			result = _generate(family, m, trigger)
			if result != null:
				break
		if result == null:
			_check(false, "an arena with a %s bridge at gravity ×%s" % [trigger, GenSelectionStage.gravity_text(m)], "none in %d seeds" % SEARCH_SEEDS)
			continue
		Collapses._reset_state()
		await _enter(result, trigger)
		if first:
			add_child(player)
			first = false
		player.refresh_movement_stats({}, m)
		var bridge: CollapseBridge = null
		for candidate in arena.collapse_bridges():
			if str(candidate.record["trigger"]) == trigger and (bridge == null or int(candidate.record["tiles"]) > int(bridge.record["tiles"])):
				bridge = candidate
		await _frames(5)
		if trigger == "step":
			await _run_step(bridge, m)
		else:
			await _run_timer(bridge, m)
		arena.queue_free()
		arena = null
		await _frames(2)
	Collapses._reset_state()
	print("COLLAPSE_PROBE %d checks, %d failures %s" % [_checks, _failures.size(), str(_failures)])
	player.queue_free()
	await Audio.shutdown()
	get_tree().quit(0 if _failures.is_empty() else 1)


## The host's part: triggers under the character's feet while it stands (before the bridges update
## in this frame: the probe precedes the arena in the tree).
func _physics_process(_delta: float) -> void:
	if arena == null or player == null or not player.is_inside_tree():
		return
	var feet := PackedVector3Array([player.global_position]) if player.grounded else PackedVector3Array()
	Collapses.detect(arena.collapse_bridges(), feet, MatchPhases.offline_arena_ms)


func _label(bridge: CollapseBridge, m: float) -> String:
	var rec := bridge.record
	return "×%s %s %s (%.1f m, %d tiles, %.2f m rise)" % [GenSelectionStage.gravity_text(m), str(rec["trigger"]), str(rec["id"]),
		(rec["from"] as Vector3).distance_to(rec["to"]), int(rec["tiles"]), (rec["to"] as Vector3).y - (rec["from"] as Vector3).y]


## The direction along the bridge (horizontal) and a point on the near dock's ground.
static func _near_dock(rec: Dictionary) -> Array:
	var from: Vector3 = rec["from"]
	var to: Vector3 = rec["to"]
	var along := Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
	return [along, from - along * (GenPlatformStage.MAX_DOCK_GAP + GenPlatformStage.DOCK_BACK) + Vector3.UP * 0.05]


## Places the character at `at` facing `along` and waits until it stands (at most 60 frames), plus
## two frames so the host's detection (which precedes the character in each frame) has seen it.
func _place(at: Vector3, along: Vector3) -> bool:
	player.teleport(at, atan2(-along.x, -along.z))
	player.velocity = Vector3.ZERO
	for f in 60:
		await get_tree().physics_frame
		if f >= 4 and player.grounded:
			await _frames(2)
			return true
	return player.grounded


func _run_step(bridge: CollapseBridge, m: float) -> void:
	var rec := bridge.record
	var label := _label(bridge, m)
	var tiles := int(rec["tiles"])
	var k := tiles / 2
	var warning := float(rec["warning"])
	var reset := float(rec["reset"])
	var dock: Array = _near_dock(rec)
	var along: Vector3 = dock[0]
	var tile := FeatureKit.collapse_tile(rec, k)
	MatchPhases.offline_arena_ms = 1000.0
	# Standing on tile k.
	var stood := await _place(tile.origin + tile.basis.y * 0.05, along)
	var key := Collapses.key_of(bridge.index, k)
	var only := Collapses.triggers.size() == 1 and Collapses.triggers.has(key)
	_check(stood and only and bridge.states[k] == FeatureKit.Collapse.WARNING,
		"%s: a character placed on tile %d stands on it, and the host triggers that tile alone" % [label, k],
		"grounded %s, triggers %s, state %d" % [player.grounded, str(Collapses.triggers), bridge.states[k]])
	if not only:
		return
	var at := float(Collapses.triggers[key]) / 1000.0
	var stable_seen := false
	var off := 0
	var shaking := 0
	while MatchPhases.offline_arena_ms / 1000.0 < at + warning - 0.05:
		await get_tree().physics_frame
		stable_seen = stable_seen or Combat.on_stable_ground(player)
		off += 0 if player.grounded else 1
		shaking += 1 if bridge.states[k] == FeatureKit.Collapse.WARNING else 0
	_check(off == 0 and shaking > 0 and not stable_seen and bridge.tiles[k].collision_layer == PlayerCharacter.WORLD_LAYER,
		"%s: the tile shakes for the %.1f s warning while the character still stands on it, and it is not stable ground" % [label, warning],
		"%d frames off its feet, %d shaking frames, stable ground seen %s" % [off, shaking, stable_seen])
	var fell := false
	var fell_after := 0.0
	var top := tile.origin.y
	while MatchPhases.offline_arena_ms / 1000.0 < at + warning + 1.0:
		await get_tree().physics_frame
		if player.global_position.y < top - 1.0:
			fell = true
			fell_after = MatchPhases.offline_arena_ms / 1000.0 - at - warning
			break
	var neighbours := (k == 0 or bridge.states[k - 1] == FeatureKit.Collapse.INTACT) and (k == tiles - 1 or bridge.states[k + 1] == FeatureKit.Collapse.INTACT)
	_check(fell and bridge.states[k] == FeatureKit.Collapse.DOWN and bridge.tiles[k].collision_layer == 0 and neighbours,
		"%s: then the tile gives way and the character falls through, its neighbours staying" % label,
		"fell 1 m %.2f s after the warning ended %s, state %d, neighbours intact %s" % [fell_after, fell, bridge.states[k], neighbours])
	# Paintballs while tile k is down.
	var space := get_world_3d().direct_space_state
	var next := k + 1 if k + 1 < tiles else k - 1
	var next_top := FeatureKit.collapse_tile(rec, next).origin
	var onto := ProjectileFlight.launch("collapse-probe", 1, 0.0, next_top + Vector3.UP * 2.0, Vector3.DOWN * 30.0, Vector3.DOWN * 18.0, 2.0)
	var hit := onto.advance(space, 2000.0, arena)
	var through := ProjectileFlight.launch("collapse-probe", 2, 0.0, top_of(rec, k) + Vector3.UP * 2.0, Vector3.DOWN * 30.0, Vector3.DOWN * 18.0, 2.0)
	var passed := through.advance(space, 2000.0, arena)
	await _frames(2)
	var unchanged := bridge.states[next] == FeatureKit.Collapse.INTACT and not Collapses.triggers.has(Collapses.key_of(bridge.index, next))
	_check(int(hit.get("kind", -1)) == ProjectileFlight.Kind.WORLD and hit.get("collider") == bridge.tiles[next]
		and absf((hit.get("point", Vector3.INF) as Vector3).y - next_top.y) < 0.15 and unchanged
		and passed.get("collider") != bridge.tiles[k] and (passed.get("point", Vector3.INF) as Vector3).y < top - 0.3,
		"%s: a paintball ends on an intact tile like any world surface and changes nothing; one dropped through the fallen tile passes it" % label,
		"onto: %s on %s at %s; through: %s at %s; tile %d unchanged %s" % [_kind(hit), str(hit.get("collider")), str(hit.get("point")), _kind(passed),
			str(passed.get("point")), next, unchanged])
	# Back on the dock; the tile stands up again after the reset.
	var on_dock := await _place(dock[1], along)
	await _frames(10)
	var stable := Combat.on_stable_ground(player)
	MatchPhases.offline_arena_ms = (at + warning + reset + 0.1) * 1000.0
	await _frames(3)
	_check(on_dock and stable and bridge.states[k] == FeatureKit.Collapse.INTACT and bridge.tiles[k].collision_layer == PlayerCharacter.WORLD_LAYER
		and bridge._meshes[k].visible and Collapses.triggers.is_empty(),
		"%s: after the %.0f s reset the tile is solid again and its trigger forgotten; the dock is stable ground" % [label, reset],
		"on the dock %s, stable %s, state %d, triggers %s" % [on_dock, stable, bridge.states[k], str(Collapses.triggers)])
	# Crossing: walk from the near dock to the far dock.
	var to: Vector3 = rec["to"]
	var low := minf((rec["from"] as Vector3).y, to.y) - 0.5
	var crossed := false
	var dropped := false
	var triggered_before := int(Collapses.stats.triggered)
	player.input.move = Vector2(0, 1)
	for f in 900:
		await get_tree().physics_frame
		if player.global_position.y < low:
			dropped = true
			break
		var beyond := (player.global_position - to).dot(along)
		if beyond > 1.5 and player.grounded:
			crossed = true
			break
	player.input.move = Vector2.ZERO
	await _frames(int(warning * 60.0) + 10)
	var down := 0
	for i in tiles:
		down += 1 if bridge.states[i] == FeatureKit.Collapse.DOWN else 0
	var triggered := int(Collapses.stats.triggered) - triggered_before
	_check(crossed and not dropped and triggered >= tiles - 1 and down >= tiles - 1,
		"%s: walking across, the character reaches the far dock while the tiles it crossed give way behind it" % label,
		"crossed %s, fell %s, %d tiles triggered, %d of %d down %.1f s later" % [crossed, dropped, triggered, down, tiles, warning + 0.15])


func _run_timer(bridge: CollapseBridge, m: float) -> void:
	var rec := bridge.record
	var label := _label(bridge, m)
	var tiles := int(rec["tiles"])
	var k := tiles / 2
	var first_s := float(rec["first"])
	var warning := float(rec["warning"])
	var reset := float(rec["reset"])
	var dock: Array = _near_dock(rec)
	var tile := FeatureKit.collapse_tile(rec, k)
	MatchPhases.offline_arena_ms = (first_s - 1.5) * 1000.0
	var stood := await _place(tile.origin + tile.basis.y * 0.05, dock[0])
	var off := 0
	var shaking := 0
	while MatchPhases.offline_arena_ms / 1000.0 < first_s + warning - 0.05:
		await get_tree().physics_frame
		off += 0 if player.grounded else 1
		shaking += 1 if bridge.states[k] == FeatureKit.Collapse.WARNING else 0
	_check(stood and off == 0 and shaking >= int(warning * 60.0) - 3 and Collapses.triggers.is_empty(),
		"%s: a character on it stands until the scheduled warning (%.1f s into the arena clock) has passed; nothing is triggered" % [label, first_s],
		"stood %s, %d frames off its feet, %d shaking frames, triggers %s" % [stood, off, shaking, str(Collapses.triggers)])
	var fell := false
	var fell_after := 0.0
	var all_down := false
	while MatchPhases.offline_arena_ms / 1000.0 < first_s + warning + 1.0:
		await get_tree().physics_frame
		if not all_down:
			all_down = Array(bridge.states).all(func(s: int) -> bool: return s == FeatureKit.Collapse.DOWN)
		if player.global_position.y < tile.origin.y - 1.0:
			fell = true
			fell_after = MatchPhases.offline_arena_ms / 1000.0 - first_s - warning
			break
	_check(fell and all_down and fell_after < 1.0, "%s: the whole bridge drops at the scheduled time and the character falls" % label,
		"fell 1 m %.2f s after the warning ended %s, all tiles down %s" % [fell_after, fell, all_down])
	await _place(dock[1], dock[0])
	MatchPhases.offline_arena_ms = (first_s + warning + reset + 0.1) * 1000.0
	await _frames(3)
	var standing := Array(bridge.states).all(func(s: int) -> bool: return s == FeatureKit.Collapse.INTACT)
	_check(standing and bridge.tiles.all(func(t: StaticBody3D) -> bool: return t.collision_layer == PlayerCharacter.WORLD_LAYER),
		"%s: the bridge stands up again after the %.0f s reset" % [label, reset], "states %s" % str(bridge.states))


static func top_of(rec: Dictionary, i: int) -> Vector3:
	return FeatureKit.collapse_tile(rec, i).origin


static func _kind(splat: Dictionary) -> String:
	return ProjectileFlight.KIND_NAMES[int(splat.get("kind", ProjectileFlight.Kind.EXPIRED))]


## Builds `result` as the probe's arena (before the character in the tree order).
func _enter(result: GenResult, trigger: String) -> void:
	arena = (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	_check(why == "", "the arena builds", why)
	add_child(arena)
	move_child(arena, 0)
	await _frames(2)
	print("  arena %s (%s, gravity ×%s): %s bridges %s" % [GenDescriptor.seed_text(result.descriptor.seed_value),
		str((result.definition["topology"] as Dictionary).get("family", "?")), GenSelectionStage.gravity_text(float(result.definition["gravity"])), trigger,
		", ".join(PackedStringArray(FeatureKit.of_kind(arena.features, "collapse").map(func(f: Dictionary) -> String: return "%s %s" % [f["id"], f["trigger"]])))])


## The first arena of `family` (4 players, gravity × `gravity`) with a bridge of `trigger` of at
## least three tiles, bridges forced on (all of that trigger).
func _generate(family: String, gravity: float, trigger: String) -> GenResult:
	var cfg := Balance.active()
	var saved := {topology_weights = cfg.topology_weights, gravity_weights = cfg.gravity_weights, collapse_chance = cfg.collapse_chance,
		collapse_timer_share = cfg.collapse_timer_share}
	cfg.collapse_chance = 1.0
	cfg.collapse_timer_share = 1.0 if trigger == "timer" else 0.0
	cfg.topology_weights = _one_hot(GenTopologyStage.FAMILY_IDS.size(), GenTopologyStage.FAMILY_IDS.find(family))
	cfg.gravity_weights = _one_hot(cfg.gravity_multipliers.size(), cfg.gravity_multipliers.find(gravity))
	var found: GenResult = null
	for s in SEARCH_SEEDS:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(9800 + s, 4))
		if result.ok() and FeatureKit.of_kind(result.definition["features"], "collapse").any(
				func(f: Dictionary) -> bool: return f["trigger"] == trigger and int(f["tiles"]) >= 3):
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
		push_error("COLLAPSE_PROBE CHECK FAILED: %s: %s" % [what, detail])
