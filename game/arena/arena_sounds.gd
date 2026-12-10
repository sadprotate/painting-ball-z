class_name ArenaSounds
extends Node3D
## PBZ-147 (GAME.md §9.2, §15, UI-09; audio.md "Environment sounds"): the sounds of a generated
## arena's features, made by tools/audio/make_sfx.py (group "environment"). Every peer builds its
## own with the arena (GeneratedArena.setup) from the seed-derived features: nothing is sent,
## replicated or recovered.
##   - Looping ambience (SoundEmitter, Ambience bus, shaped by Acoustics): a portal's hum at each
##     opening, lava bubbling at each pool, PBZ-148: a hidden stash's faint twinkle (short range,
##     `quiet` profile; stopped once the stash is collected, show_loot_hint), a fan's motor and
##     blades, wind's gusts, a moving platform's hum (on the body, so it travels with it). At most
##     MAX_EMITTERS, in that order of priority, so a crowded arena stays bounded (every emitter takes
##     a source bus and acoustic rays); the rest stay silent.
##   - A collapsing tile's warning (cracks) and its drop (a thud and rubble) where the tile is, at
##     most one per bridge every BRIDGE_REPEAT_MSEC (a bridge whose tiles go together sounds once),
##     and none for SETTLE_MSEC after the arena appears (a peer catching up with tiles already down
##     hears no burst).
## Under --headless the emitters are built but never started (the dummy audio driver).

const MAX_EMITTERS := 16
## Kind -> [library id, volume dB].
const EMITTERS := {
	portal = [&"env_portal_hum", -10.0],
	lava = [&"env_lava_loop", -5.0],
	fan = [&"env_fan_loop", -8.0],
	wind = [&"env_wind_loop", -9.0],
	platform = [&"env_platform_hum", -12.0],
	stash = [&"loot_stash_hint", -10.0],
}
## Kinds heard only close by (Audio.SPATIAL_PROFILES), the rest use the emitter's ambience profile.
const PROFILES := {stash = &"quiet"}
const TILE_CRACK := &"env_tile_crack"
const TILE_FALL := &"env_tile_fall"
const SETTLE_MSEC := 600
const BRIDGE_REPEAT_MSEC := 150

## The ambience emitters, in priority order.
var emitters: Array[SoundEmitter] = []
## Emitters left out by the cap.
var skipped := 0
## PBZ-148: loot index -> its stash's hint emitter, and whether it is wanted (the stash shown).
var hints := {}
var hint_on := {}
## The last tile sounds: {id, position} (diagnostics and tests).
var played: Array[Dictionary] = []
var _ready_at := 0
var _bridge_at := {}


## The sounds of `arena` (built at the end of its setup).
static func build(arena: GeneratedArena) -> ArenaSounds:
	var portal_spots: Array[Vector3] = []
	for frame in arena.portals.frames:
		portal_spots.append(frame * Vector3(0.0, PortalKit.HEIGHT * 0.5, 0.0))
	var lava_spots: Array[Vector3] = []
	for record: Dictionary in arena.hazards:
		lava_spots.append((record["center"] as Vector3) + Vector3.UP * 0.3)
	var airflow: Array[ForceVolume] = []
	for node in arena.find_children("*", "ForceVolume", true, false):
		airflow.append(node as ForceVolume)
	var bodies: Array[Node3D] = []
	for body in arena.moving_platforms():
		bodies.append(body)
	var stashes := {}
	var items: Array = arena.loot_record().get("items", [])
	for i in items.size():
		if str((items[i] as Dictionary).get("kind", "")) == "stash":
			stashes[i] = (items[i]["point"] as Vector3) + Vector3.UP * 0.4
	return assemble(portal_spots, lava_spots, airflow, bodies, arena.collapse_bridges(), stashes)


## The sounds of features given directly (positions in the arena's space; ForceVolumes placed in
## it; platform bodies, which carry their own emitter; collapse bridges; hidden stashes: loot index
## -> position).
static func assemble(portal_spots: Array[Vector3], lava_spots: Array[Vector3], airflow: Array[ForceVolume],
		platform_bodies: Array[Node3D], bridges: Array[CollapseBridge], stash_spots := {}) -> ArenaSounds:
	var sounds := ArenaSounds.new()
	sounds.name = "ArenaSounds"
	for spot in portal_spots:
		sounds._emit(&"portal", sounds, spot)
	for spot in lava_spots:
		sounds._emit(&"lava", sounds, spot)
	for index: int in stash_spots:
		var hint := sounds._emit(&"stash", sounds, stash_spots[index])
		if hint != null:
			sounds.hints[index] = hint
			sounds.hint_on[index] = true
	for fan in [true, false]:
		for volume in airflow:
			if (volume.kind == ForceVolume.Kind.FAN) == fan:
				sounds._emit(&"fan" if fan else &"wind", sounds, _origin_in_arena(volume))
	for body in platform_bodies:
		sounds._emit(&"platform", body, Vector3.ZERO)
	for bridge in bridges:
		bridge.tile_changed.connect(sounds._on_tile.bind(bridge))
	return sounds


## A node's origin relative to the arena (its ancestors below the arena are not moved).
static func _origin_in_arena(node: Node3D) -> Vector3:
	var at := node.transform
	var parent := node.get_parent() as Node3D
	while parent != null and not parent is GeneratedArena:
		at = parent.transform * at
		parent = parent.get_parent() as Node3D
	return at.origin


func _ready() -> void:
	_ready_at = Time.get_ticks_msec()


func _emit(kind: StringName, parent: Node3D, spot: Vector3) -> SoundEmitter:
	if emitters.size() >= MAX_EMITTERS:
		skipped += 1
		return null
	var spec: Array = EMITTERS[kind]
	var emitter := SoundEmitter.new()
	emitter.name = "%s%d" % [String(kind).capitalize(), emitters.size()]
	emitter.sound_id = spec[0]
	emitter.volume_db = float(spec[1])
	emitter.profile = PROFILES.get(kind, emitter.profile)
	emitter.position = spot
	emitter.start_playing = DisplayServer.get_name() != "headless"
	emitter.set_meta(&"kind", kind)
	parent.add_child(emitter)
	emitters.append(emitter)
	return emitter


## PBZ-148 (GeneratedArena.show_loot): the hint of stash `index` plays while the stash shows.
func show_loot_hint(index: int, on: bool) -> void:
	var hint := hints.get(index) as SoundEmitter
	if hint == null or not is_instance_valid(hint) or bool(hint_on.get(index, false)) == on:
		return
	hint_on[index] = on
	if not on:
		hint.stop()
	elif hint.start_playing and hint.is_inside_tree():
		hint.play()


func _on_tile(tile: int, state: int, _t: float, bridge: CollapseBridge) -> void:
	var now := Time.get_ticks_msec()
	if state == FeatureKit.Collapse.INTACT or now - _ready_at < SETTLE_MSEC or tile < 0 or tile >= bridge.tiles.size():
		return
	if now - int(_bridge_at.get(bridge.get_instance_id(), -100000)) < BRIDGE_REPEAT_MSEC:
		return
	_bridge_at[bridge.get_instance_id()] = now
	var id := TILE_CRACK if state == FeatureKit.Collapse.WARNING else TILE_FALL
	var at := bridge.tiles[tile].global_position if bridge.tiles[tile].is_inside_tree() else bridge.tiles[tile].position
	played.append({id = id, position = at})
	if played.size() > 16:
		played.pop_front()
	Audio.play_at(id, at, -2.0 if id == TILE_FALL else -4.0, 1.0, &"effect")
