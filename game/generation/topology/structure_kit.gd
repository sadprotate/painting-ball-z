class_name StructureKit
extends RefCounted
## PBZ-082 (PROCEDURAL_GENERATION.md §4.2 "Temple/interior", "City" and "Perforated floor", GEN-06;
## generation.md "Topologies"): reusable modular structure pieces built from TerrainKit pieces:
## flat floors cut to any cell mask (holes, voids), stairs of real steps the controller climbs,
## walls with doorways, pillars and cover. All sizes are generator design constants.
## Pieces that touch share faces edge to edge or overlap inside solids, never coplanar visible
## faces (no z-fighting): walls run between corner pillars, stairs end at the edge they climb to.

const FLOOR_THICKNESS := 2.0
## Stairs: risers at most STEP_RISE (the controller steps up to 0.35 m), treads STEP_RUN long.
const STEP_RISE := 0.3
const STEP_RUN := Vector2(0.32, 0.45)
const WALL_THICKNESS := 0.5
const DOOR_HEIGHT := 3.0
const DOOR_WIDTH := Vector2(2.6, 3.4)
const PILLAR_SIZE := Vector2(0.8, 1.2)
## Cover kinds: crate (cube), low wall (chest high), barrier (long and low), broken pillar (tall).
const COVER_KINDS: Array[String] = ["crate", "low_wall", "barrier", "pillar"]
const COVER_WEIGHTS: Array[float] = [3.0, 3.0, 2.0, 1.5]
const COVER_CLEARANCE := 1.5


## A flat masked floor (top at `top`) over an n × n grid of `cell` metres centred on the origin.
static func flat_floor(n: int, cell: float, mask: PackedByteArray, top: float, surface: String, material: String) -> Dictionary:
	var heights := PackedFloat64Array()
	heights.resize((n + 1) * (n + 1))
	heights.fill(top)
	return TerrainKit.heightfield(Vector3.ZERO, n, n, cell, heights, top - FLOOR_THICKNESS, 0.0, surface, material, mask)


## True if every present cell of the mask is connected (by sides) to every other.
static func connected(mask: PackedByteArray, n: int) -> bool:
	var start := mask.find(1)
	if start < 0:
		return false
	var seen := PackedByteArray()
	seen.resize(n * n)
	seen[start] = 1
	var frontier: Array[int] = [start]
	var reached := 1
	while not frontier.is_empty():
		var at: int = frontier.pop_back()
		var i := at % n
		var j := int(at / float(n))
		for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var ni := i + step.x
			var nj := j + step.y
			if ni < 0 or nj < 0 or ni >= n or nj >= n:
				continue
			var k := nj * n + ni
			if mask[k] == 1 and seen[k] == 0:
				seen[k] = 1
				reached += 1
				frontier.append(k)
	return reached == mask.count(1)


## True if removing the cells of `hole` (indices) keeps the floor whole: no corner-only contacts
## and every remaining cell connected. The mask is changed only when it returns true.
static func try_remove(mask: PackedByteArray, n: int, hole: Array[int]) -> bool:
	var trial := mask.duplicate()
	for k in hole:
		trial[k] = 0
	if trial.count(1) == 0 or corner_contact(trial, n) or not connected(trial, n):
		return false
	for k in hole:
		mask[k] = 0
	return true


## True if two cells of the mask touch only at a corner (TerrainKit refuses such masks).
static func corner_contact(mask: PackedByteArray, n: int) -> bool:
	for j in n - 1:
		for i in n - 1:
			var a := mask[j * n + i]
			var b := mask[j * n + i + 1]
			if a != b and mask[(j + 1) * n + i] == b and mask[(j + 1) * n + i + 1] == a:
				return true
	return false


## Stairs from `foot` (plane point, at `floor_y`) climbing along `dir` to `top`: solid steps of at most
## STEP_RISE with treads `run` long (`width` wide). Returns {length, steps}; appends the pieces.
## Axis-aligned stairs with a foot on the 1 mm grid and a tread from tread() share their step faces
## exactly after quantization (no slits between steps).
static func stairs(terrain: Array, foot: Vector2, dir: Vector2, width: float, floor_y: float, top: float, run: float, surface: String,
		material: String) -> Dictionary:
	var count := step_count(top - floor_y)
	var rise := (top - floor_y) / count
	var yaw := atan2(dir.x, dir.y)
	for k in count:
		var centre := foot + dir * run * (k + 0.5)
		var step_top := floor_y + rise * (k + 1)
		var bottom := floor_y - FlatTopologies.EMBED
		terrain.append(TerrainKit.box(Vector3(centre.x, (step_top + bottom) * 0.5, centre.y), Vector3(width, step_top - bottom, run), yaw, surface, material))
	return {"length": run * count, "steps": count}


## A tread length on the 2 mm grid (at most `run`), so step centres stay on the 1 mm grid.
static func tread(run: float) -> float:
	return floorf(run / 0.002 + 0.0001) * 0.002


## Number of steps stairs need to climb `rise`.
static func step_count(rise: float) -> int:
	return ceili(rise / STEP_RISE - 0.0001)


## A straight wall on the segment a–b (centre line) from `bottom` to `top`, WALL_THICKNESS thick,
## with an optional doorway (`door_width` > 0) centred at `door_at` (0–1 along the wall), DOOR_HEIGHT
## high: two jambs and a lintel. Returns the number of pieces.
static func wall(terrain: Array, a: Vector2, b: Vector2, bottom: float, top: float, door_width: float, door_at: float, surface: String,
		material: String) -> int:
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var yaw := atan2(dir.x, dir.y)
	if door_width <= 0.0 or top - DOOR_HEIGHT < 0.3:
		_wall_box(terrain, a, b, bottom, top, yaw, surface, material)
		return 1
	var centre := clampf(door_at * length, door_width * 0.5 + 0.4, length - door_width * 0.5 - 0.4)
	var left := a + dir * (centre - door_width * 0.5)
	var right := a + dir * (centre + door_width * 0.5)
	_wall_box(terrain, a, left, bottom, top, yaw, surface, material)
	_wall_box(terrain, right, b, bottom, top, yaw, surface, material)
	_wall_box(terrain, left, right, DOOR_HEIGHT, top, yaw, surface, material)
	return 3


static func _wall_box(terrain: Array, a: Vector2, b: Vector2, bottom: float, top: float, yaw: float, surface: String, material: String) -> void:
	var mid := (a + b) * 0.5
	terrain.append(TerrainKit.box(Vector3(mid.x, (bottom + top) * 0.5, mid.y), Vector3(WALL_THICKNESS, top - bottom, a.distance_to(b)), yaw, surface, material))


## A square pillar of side `size` at `pos` from `bottom` to `top`.
static func pillar(terrain: Array, pos: Vector2, size: float, bottom: float, top: float, surface: String, material: String) -> void:
	terrain.append(TerrainKit.box(Vector3(pos.x, (bottom + top) * 0.5, pos.y), Vector3(size, top - bottom, size), 0.0, surface, material))


## One cover piece of a random kind standing on `floor_y` at `pos`; returns its footprint radius.
static func cover(terrain: Array, r: GenRandom, pos: Vector2, floor_y: float, surface: String) -> float:
	var kind := COVER_KINDS[r.weighted_index(Array(COVER_WEIGHTS))]
	var yaw := r.range_float(0.0, PI)
	var bottom := floor_y - FlatTopologies.EMBED
	var size := Vector3.ONE
	match kind:
		"crate":
			var side := r.range_float(1.0, 1.5)
			size = Vector3(side, side, side)
		"low_wall":
			size = Vector3(r.range_float(2.5, 4.0), r.range_float(1.0, 1.25), 0.5)
		"barrier":
			size = Vector3(r.range_float(3.5, 5.5), r.range_float(0.7, 0.9), 0.8)
		_:
			var side := r.range_float(0.9, 1.3)
			size = Vector3(side, r.range_float(1.8, 3.0), side)
	terrain.append(TerrainKit.box(Vector3(pos.x, bottom + (size.y + FlatTopologies.EMBED) * 0.5, pos.y), Vector3(size.x, size.y + FlatTopologies.EMBED, size.z), yaw,
		surface, "accent"))
	return Vector2(size.x, size.z).length() * 0.5
