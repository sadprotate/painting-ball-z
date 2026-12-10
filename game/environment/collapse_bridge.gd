class_name CollapseBridge
extends Node3D
## PBZ-098 (GAME.md §9.2 "Breaking/collapsing platforms", PROCEDURAL_GENERATION.md §6, GEN-09;
## generation.md "Breaking and collapsing bridges"): the tiles of one collapse record (FeatureKit
## kind "collapse"), each a StaticBody3D on the world layer at FeatureKit.collapse_tile. Every
## physics frame each tile takes its state (FeatureKit.collapse_state) at the arena clock
## (MatchPhases.arena_ms) and, on a "step" bridge, its trigger time, which the host decides and
## replicates (Collapses): intact and shaking (warning) tiles are solid, down tiles have no
## collision and are hidden. Every peer therefore drops and restores a tile at the same arena time,
## and nothing is applied twice after a reconnection or a host change.
## Tiles carry the surface "crumble" (not stable ground: standing on it never clears fall
## attribution, BALANCE.md §7.1); paintballs hit intact tiles like any world surface and never
## break them; a down tile lets them through. Look (PBZ-180, dress()): toon slabs with cracks
## (FeatureLooks.tile_cracks) whose meshes shake during the warning, and a burst of stone dust where
## a tile drops after its warning (MovementEffects.burst, bounded by its MAX_BURSTS).

const GROUP := &"collapse_bridges"
## Gap between neighbouring tile meshes (m, presentation only: the colliders are seamless).
const SEAM := 0.08
## Horizontal shake of a warning tile's mesh: amplitude (m) and frequency (Hz).
const SHAKE := 0.05
const SHAKE_HZ := 17.0

## Every peer: tile `tile` took `state` (FeatureKit.Collapse) at arena time `t` (s).
signal tile_changed(tile: int, state: int, t: float)

## PBZ-180: the dust of a dropping tile.
const DEBRIS_COLOR := Color(0.72, 0.64, 0.54)

## The collapse record this bridge follows.
var record: Dictionary = {}
## Index among the arena's collapse bridges (GeneratedArena.bridges): the Collapses trigger key.
var index := 0
## Optional clock in seconds (tests); default the arena clock.
var clock: Callable
## Optional trigger source (tests): func(tile: int) -> float (s, NAN: none); default Collapses.
var trigger_source: Callable
## The tile bodies, in order from `from` to `to`.
var tiles: Array[StaticBody3D] = []
## Each tile's current state (FeatureKit.Collapse).
var states := PackedInt32Array()
## The arena time (s) of the current states.
var last_t := 0.0
var _meshes: Array[MeshInstance3D] = []
var _rest: Array[Vector3] = []


## The bridge of `rec` with its tiles, in their state for the current arena clock; `material`
## colours them.
static func build(rec: Dictionary, bridge_index: int, material: Material) -> CollapseBridge:
	var bridge := CollapseBridge.new()
	bridge.name = "Bridge_%s" % str(rec["id"])
	bridge.record = rec
	bridge.index = bridge_index
	var size: Vector3 = rec["size"]
	for i in int(rec["tiles"]):
		var body := StaticBody3D.new()
		body.name = "Tile%d" % i
		body.transform = FeatureKit.collapse_tile(rec, i)
		body.collision_layer = PlayerCharacter.WORLD_LAYER
		body.collision_mask = 0
		body.set_meta(&"surface", StringName(GenCollapseStage.SURFACE))
		body.set_meta(&"acoustic_material", &"none")
		body.set_meta(&"feature_id", str(rec["id"]))
		body.set_meta(&"collapse_tile", i)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		shape.position = Vector3.DOWN * size.y * 0.5
		body.add_child(shape)
		var mesh_node := MeshInstance3D.new()
		mesh_node.name = "Slab"
		var mesh := BoxMesh.new()
		mesh.size = Vector3(size.x, size.y, maxf(size.z - SEAM, size.z * 0.5))
		mesh_node.mesh = mesh
		mesh_node.position = shape.position
		mesh_node.material_override = material
		body.add_child(mesh_node)
		bridge.add_child(body)
		bridge.tiles.append(body)
		bridge._meshes.append(mesh_node)
		bridge._rest.append(shape.position)
		bridge.states.append(FeatureKit.Collapse.INTACT)
	bridge.add_to_group(GROUP)
	bridge.update(bridge.arena_seconds())
	return bridge


## PBZ-180: the finished look: cracks over every tile and a dust burst where a tile drops after
## its warning (not when a tile is already down when the bridge is built, e.g. after reconnecting).
func dress() -> void:
	for i in _meshes.size():
		_meshes[i].add_child(FeatureLooks.tile_cracks((_meshes[i].mesh as BoxMesh).size, float(index * 31 + i)))
	if not tile_changed.is_connected(_on_tile_changed):
		tile_changed.connect(_on_tile_changed)


func _on_tile_changed(tile: int, state: int, _t: float) -> void:
	if state == FeatureKit.Collapse.DOWN and is_inside_tree():
		MovementEffects.burst(self, tiles[tile].global_position, &"dust", DEBRIS_COLOR, 1.0)


## The arena clock in seconds (or the test clock).
func arena_seconds() -> float:
	return float(clock.call()) if clock.is_valid() else MatchPhases.arena_ms() / 1000.0


## The trigger time (s, NAN: none) of tile `tile` (a "step" bridge).
func trigger_of(tile: int) -> float:
	if trigger_source.is_valid():
		return float(trigger_source.call(tile))
	return Collapses.trigger_seconds(index, tile)


## Whether feet at `feet` stand on tile `tile` (Collapses' host check: a body's radius over its side,
## up to Collapses.STAND_RISE over its top).
func stands_on(tile: int, feet: Vector3) -> bool:
	return FeatureKit.collapse_tile_holds(record, tile, feet, Collapses.STAND_MARGIN, Collapses.STAND_RISE)


## Whether the bridge breaks under players (a "step" bridge) rather than on its schedule.
func step_triggered() -> bool:
	return str(record.get("trigger", "")) == "step"


## Brings every tile to its state at arena time `t` (s): collision on the world layer unless down,
## the mesh hidden when down and shaking during the warning.
func update(t: float) -> void:
	if not is_finite(t):
		return
	last_t = t
	var step := step_triggered()
	for i in tiles.size():
		var state := FeatureKit.collapse_state(record, t, trigger_of(i) if step else NAN)
		if state != states[i]:
			states[i] = state
			tiles[i].collision_layer = 0 if state == FeatureKit.Collapse.DOWN else PlayerCharacter.WORLD_LAYER
			_meshes[i].visible = state != FeatureKit.Collapse.DOWN
			_meshes[i].position = _rest[i]
			tile_changed.emit(i, state, t)
		if state == FeatureKit.Collapse.WARNING:
			var phase := t * SHAKE_HZ * TAU + float(i) * 1.7
			_meshes[i].position = _rest[i] + Vector3(sin(phase), 0.0, cos(phase * 1.3)) * SHAKE


func _physics_process(_delta: float) -> void:
	update(arena_seconds())
