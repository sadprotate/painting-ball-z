class_name GenReach
extends RefCounted
## PBZ-086 (PROCEDURAL_GENERATION.md §5 and §9 "Build a graph or equivalent validation model
## representing usable surfaces and movement transitions", GEN-05, GEN-11; generation.md
## "Reachability and route tags"): the arena's movement graph over the walk grid's regions
## (GenWalkGrid components of at least MIN_CELLS usable layers): inside a region the player walks;
## between regions a jump transition connects a boundary point of one to a boundary point of the
## other when a conservative ballistic model of a movement mode clears the height and the gap at
## the arena's gravity and a box-shaped flight path (up, across at chest height, down) misses
## every terrain triangle.
## Modes, easiest first (the accessibility tags of PROCEDURAL_GENERATION.md §9):
##   - BASELINE: one running jump at the base gait (every player, no upgrade, no timing).
##   - SKILLED: one running jump with one air dodge (momentum and timing, still no upgrade).
##   - UPGRADE: the purchasable maximum (all jump charges at the highest jump height, all dodge
##     charges at the longest dodge).
## Per region: the easiest mode that reaches it from the main region (the walking component of the
## main area, where every spawn lies) and the easiest that returns from it (falls count: no fall
## damage), and whether it borders the void (falling off ends in an environmental death and a
## respawn, so a region with a void edge never traps). Everything follows layer and point order:
## deterministic; dictionaries are only looked up, never iterated.
## PBZ-104 (PROCEDURAL_GENERATION.md §7 "a safe route from each spawn", §9 "Account for ...
## portals"): with portal records, walking into a portal from the ground in front of it leads onto
## the ground in front of its exit: a WALK transition between those regions (front_region), the
## easiest of all, so regions joined through portals count as walking routes (tag walk both ways).

## Regions: walk components with at least this many usable layers (1 m²; smaller ones are cover
## tops, posts and slivers no route depends on).
const MIN_CELLS := 4
## Horizontal search radius for transitions (m) and the spatial buckets of boundary points.
const MAX_REACH := 8.0
const BUCKET := 2.0
## Safety margins of the ballistic model: usable share of the jump height and of the flight distance.
const HEIGHT_MARGIN := 0.85
const DISTANCE_MARGIN := 0.75
## Flight path heights above the feet: the head (vertical legs) and the chest (horizontal leg).
const FEET := 0.1
const CHEST := 1.0
const HEAD := 1.8
## Blocked flight paths tolerated per ordered region pair, and per boundary point and target
## region, before giving up (candidates are tried nearest bucket first). PBZ-104: a candidate
## under a ceiling lower than the flight's top (head height above the higher end) is skipped
## before any path check and counts as no failure: the descent onto it (or the climb from the
## point) is impossible whatever lies between, and a region spanning several levels (a roof
## joined to the ground under it) must not exhaust a point's tries on the ground under the roof.
const MAX_FAILED_PATHS := 16
const MAX_POINT_FAILS := 2
## Most regions analysed (the pair tables grow with their square): beyond, the arena is too
## fragmented to validate and the stage rejects it.
const MAX_REGIONS := 2048
## PBZ-104: the ground in front of a portal lies this close to its sill's level (m; as
## GenPortalStage.GROUND_MATCH).
const FRONT_MATCH := 0.05
## Rings searched around a region's mean for its representative layer.
const REPRESENTATIVE_RING := 8

const WALK := 0
const BASELINE := 1
const SKILLED := 2
const UPGRADE := 3
const NONE := 4
const MODE_NAMES: Array[String] = ["walk", "baseline", "skilled", "upgrade", "none"]

var grid: GenWalkGrid
var main_region := -1
## Per region: its walk component, size (usable layers), representative point (the layer nearest
## its mean x/z), void edge flag, easiest modes there from the main region and back (NONE: no route).
var region_component := PackedInt32Array()
## Region of each walk component (-1: under MIN_CELLS).
var region_of_component := PackedInt32Array()
var region_size := PackedInt32Array()
var region_point := PackedVector3Array()
var region_void_edge := PackedByteArray()
var reach_mode := PackedByteArray()
var return_mode := PackedByteArray()
## Directed transitions with their easiest mode, in discovery order.
var edge_from := PackedInt32Array()
var edge_to := PackedInt32Array()
var edge_mode := PackedByteArray()
## True when the arena has more than MAX_REGIONS regions (nothing analysed).
var overflow := false
## PBZ-104: portal transitions added (ordered region pairs joined by walking through a portal).
var portal_edges := 0
## Diagnostics.
var boundary_points := 0
var pair_checks := 0
var path_checks := 0


## The movement model of `movement` (BalanceConfig.generation_values().movement) at arena
## gravity `gravity_multiplier`: per mode [usable height, rise time, full height, gravity,
## horizontal speed]; index 0 (WALK) unused.
static func mode_table(movement: Dictionary, gravity_multiplier: float) -> Array:
	var g := float(movement["gravity"]) * gravity_multiplier
	var run := float(movement["move_speed"])
	var table: Array = [[]]
	for spec: Array in [
			[1, float(movement["jump_speed"]), run],
			[1, float(movement["jump_speed"]), run + float(movement["dodge_impulse"])],
			[int(movement["upgrade_jumps"]), float(movement["upgrade_jump_speed"]), run + int(movement["upgrade_dodges"]) * float(movement["upgrade_dodge_impulse"])]]:
		var jumps: int = spec[0]
		var v: float = spec[1]
		var height := jumps * v * v / (2.0 * g)
		table.append([height * HEIGHT_MARGIN, jumps * v / g, height, g, float(spec[2])])
	return table


## The longest horizontal distance mode `mode` covers while rising `dh` (negative: drops), at
## most MAX_REACH; -1 when the rise exceeds its usable height.
static func reach_of(table: Array, mode: int, dh: float) -> float:
	var row: Array = table[mode]
	if dh > float(row[0]):
		return -1.0
	var flight := float(row[1]) + sqrt(2.0 * (float(row[2]) - dh) / float(row[3]))
	return minf(float(row[4]) * flight * DISTANCE_MARGIN, MAX_REACH)


## The easiest mode (BASELINE … UPGRADE) that rises `dh` (negative: drops) over horizontal
## distance `d`, or NONE.
static func easiest(table: Array, dh: float, d: float) -> int:
	for m in range(BASELINE, UPGRADE + 1):
		if d <= reach_of(table, m, dh):
			return m
	return NONE


## Builds the graph of `walk_grid` with main walk component `main_component` (spends work through
## `ctx` when given: one unit per boundary point and per 64 pair checks). Null if the budget runs
## out; `overflow` set (and no transitions) beyond MAX_REGIONS regions.
static func analyze(walk_grid: GenWalkGrid, main_component: int, movement: Dictionary, gravity_multiplier: float, ctx: GenContext = null,
		portals: Array = []) -> GenReach:
	var reach := GenReach.new()
	reach.grid = walk_grid
	var nx := walk_grid.nx
	var cells := walk_grid.layer_cell
	var heights := walk_grid.layer_height
	var components := walk_grid.component
	var edges := walk_grid.layer_edge
	# Regions, numbered in component order.
	var region_of := PackedInt32Array()
	region_of.resize(walk_grid.component_sizes.size())
	region_of.fill(-1)
	for c in walk_grid.component_sizes.size():
		if walk_grid.component_sizes[c] >= MIN_CELLS or c == main_component:
			region_of[c] = reach.region_component.size()
			reach.region_component.append(c)
			reach.region_size.append(walk_grid.component_sizes[c])
	var regions := reach.region_component.size()
	reach.region_of_component = region_of
	reach.main_region = region_of[main_component] if main_component >= 0 else -1
	reach.region_void_edge.resize(regions)
	reach.region_void_edge.fill(0)
	if regions > MAX_REGIONS:
		reach.overflow = true
		return reach
	# Boundary points: EDGE layers, thinned to one per region and 1 m square; void edges.
	var first_layer := PackedInt32Array()
	first_layer.resize(regions)
	first_layer.fill(-1)
	var px := PackedFloat32Array()
	var pz := PackedFloat32Array()
	var ph := PackedFloat32Array()
	var pc := PackedFloat32Array()  # ceilings (INF: open sky)
	var pr := PackedInt32Array()
	var taken := {}
	var coarse_x := (nx + 1) >> 1
	var coarse_total := coarse_x * ((walk_grid.nz + 1) >> 1)
	for layer in cells.size():
		var bits := edges[layer]
		if bits == 0:
			continue
		var r := region_of[components[layer]]
		if r < 0:
			continue
		if first_layer[r] < 0:
			first_layer[r] = layer
		if bits & GenWalkGrid.VOID:
			reach.region_void_edge[r] = 1
		var cell := cells[layer]
		var iz := int(float(cell) / nx)
		var ix := cell - iz * nx
		var key := r * coarse_total + (iz >> 1) * coarse_x + (ix >> 1)
		if taken.has(key):
			continue
		taken[key] = true
		px.append(walk_grid.origin.x + ix * GenWalkGrid.CELL)
		pz.append(walk_grid.origin.y + iz * GenWalkGrid.CELL)
		ph.append(heights[layer])
		pc.append(walk_grid.layer_ceiling[layer])
		pr.append(r)
	for r in regions:
		reach.region_point.append(walk_grid.point(_representative(walk_grid, reach.region_component[r], first_layer[r])))
	var points := px.size()
	reach.boundary_points = points
	# Spatial buckets of the boundary points (counting sort: deterministic order inside a bucket).
	var origin := walk_grid.origin - Vector2(GenWalkGrid.CELL, GenWalkGrid.CELL) * 0.5
	var bx := maxi(ceili(nx * GenWalkGrid.CELL / BUCKET), 1)
	var bz := maxi(ceili(walk_grid.nz * GenWalkGrid.CELL / BUCKET), 1)
	var bucket_of := PackedInt32Array()
	bucket_of.resize(points)
	var bucket_start := PackedInt32Array()
	bucket_start.resize(bx * bz + 1)
	bucket_start.fill(0)
	for p in points:
		var b := mini(int((pz[p] - origin.y) / BUCKET), bz - 1) * bx + mini(int((px[p] - origin.x) / BUCKET), bx - 1)
		bucket_of[p] = b
		bucket_start[b + 1] += 1
	for b in bx * bz:
		bucket_start[b + 1] += bucket_start[b]
	var fill := bucket_start.duplicate()
	var bucket_items := PackedInt32Array()
	bucket_items.resize(points)
	for p in points:
		bucket_items[fill[bucket_of[p]]] = p
		fill[bucket_of[p]] += 1
	# The movement model, unpacked for the hot loop.
	var table := mode_table(movement, gravity_multiplier)
	var g := float((table[BASELINE] as Array)[3])
	var limits := PackedFloat64Array()
	var rises := PackedFloat64Array()
	var tops := PackedFloat64Array()
	var speeds := PackedFloat64Array()
	for m in range(BASELINE, UPGRADE + 1):
		var row: Array = table[m]
		limits.append(row[0])
		rises.append(row[1])
		tops.append(row[2])
		speeds.append(float(row[4]) * DISTANCE_MARGIN)
	# Transitions: per ordered region pair the easiest mode with a clear flight path; each point
	# tries the buckets nearest first, so a blocked far candidate does not hide a clear near one.
	var offsets := _bucket_offsets()
	var reach2 := MAX_REACH * MAX_REACH
	var best := PackedByteArray()
	best.resize(regions * regions)
	best.fill(NONE)
	var failed := PackedByteArray()
	failed.resize(regions * regions)
	failed.fill(0)
	var point_failed := PackedByteArray()
	point_failed.resize(regions)
	point_failed.fill(0)
	var touched := PackedInt32Array()
	var pair_keys := PackedInt32Array()
	var checks := 0
	var geometry := walk_grid.geometry
	for p in points:
		if ctx != null and not ctx.work(1):
			return null
		for t in touched:
			point_failed[t] = 0
		touched.clear()
		var rp := pr[p]
		var row_key := rp * regions
		var x := px[p]
		var z := pz[p]
		var h := ph[p]
		var ceiling := pc[p]
		var b := bucket_of[p]
		var cbz := int(float(b) / bx)
		var cbx := b - cbz * bx
		for offset: Vector2i in offsets:
			var qx := cbx + offset.x
			var qz := cbz + offset.y
			if qx < 0 or qz < 0 or qx >= bx or qz >= bz:
				continue
			var qb := qz * bx + qx
			for k in range(bucket_start[qb], bucket_start[qb + 1]):
				var q := bucket_items[k]
				var rq := pr[q]
				if rq == rp:
					continue
				var key := row_key + rq
				var current := best[key]
				if current == BASELINE or failed[key] >= MAX_FAILED_PATHS or point_failed[rq] >= MAX_POINT_FAILS:
					continue
				var dx := px[q] - x
				var dz := pz[q] - z
				var d2 := dx * dx + dz * dz
				if d2 > reach2:
					continue
				checks += 1
				reach.pair_checks += 1
				var dh := ph[q] - h
				var d := sqrt(d2)
				var mode := NONE
				for m in 3:
					if dh <= limits[m] and d <= speeds[m] * (rises[m] + sqrt(2.0 * (tops[m] - dh) / g)):
						mode = m + BASELINE
						break
				if mode >= current:
					continue
				var flight_top := maxf(h, ph[q]) + HEAD
				if pc[q] < flight_top or ceiling < flight_top:
					continue  # a ceiling over either end (PBZ-104): no box flight, not a blocked path
				reach.path_checks += 1
				if _flight_clear(geometry, Vector3(x, h, z), Vector3(px[q], ph[q], pz[q])):
					if current == NONE:
						pair_keys.append(key)
					best[key] = mode
				else:
					failed[key] += 1
					if point_failed[rq] == 0:
						touched.append(rq)
					point_failed[rq] += 1
		if ctx != null and checks >= 64:
			if not ctx.work(checks >> 6):
				return null
			checks &= 63
	# PBZ-104: walking through a portal: from the ground in front of it onto the ground in front of
	# its exit (portal order; the exit looked up by id).
	var index_of := {}
	for i in portals.size():
		index_of[str(portals[i]["id"])] = i
	for record: Dictionary in portals:
		var exit := int(index_of.get(str(record["link"]), -1))
		if exit < 0:
			continue
		var a := reach.front_region(record)
		var b := reach.front_region(portals[exit])
		if a < 0 or b < 0 or a == b:
			continue
		var key := a * regions + b
		if best[key] == NONE:
			pair_keys.append(key)
		best[key] = WALK
		reach.portal_edges += 1
	for key in pair_keys:
		var from := int(float(key) / regions)
		reach.edge_from.append(from)
		reach.edge_to.append(key - from * regions)
		reach.edge_mode.append(best[key])
	reach._solve(regions)
	return reach


## The layer of component `c` nearest its mean x/z: the mean's cell, else the nearest of the rings
## around it within REPRESENTATIVE_RING cells (row order inside a ring), else `fallback`.
static func _representative(walk_grid: GenWalkGrid, c: int, fallback: int) -> int:
	var center := walk_grid.component_center[c]
	var cx := roundi((center.x - walk_grid.origin.x) / GenWalkGrid.CELL)
	var cz := roundi((center.y - walk_grid.origin.y) / GenWalkGrid.CELL)
	for ring in REPRESENTATIVE_RING + 1:
		for iz in range(cz - ring, cz + ring + 1):
			for ix in range(cx - ring, cx + ring + 1):
				if maxi(absi(ix - cx), absi(iz - cz)) != ring or ix < 0 or iz < 0 or ix >= walk_grid.nx or iz >= walk_grid.nz:
					continue
				var cell := iz * walk_grid.nx + ix
				for layer in range(walk_grid.cell_start[cell], walk_grid.cell_start[cell + 1]):
					if walk_grid.component[layer] == c:
						return layer
	return fallback


## Bucket offsets within MAX_REACH, nearest first (by the closest distance between the buckets,
## then row, then column: a total order, so the sort is deterministic).
static func _bucket_offsets() -> Array[Vector2i]:
	var span := ceili(MAX_REACH / BUCKET)
	var offsets: Array[Vector2i] = []
	for dz in range(-span, span + 1):
		for dx in range(-span, span + 1):
			if _gap(Vector2i(dx, dz)) <= MAX_REACH:
				offsets.append(Vector2i(dx, dz))
	offsets.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var ga := _gap(a)
		var gb := _gap(b)
		if ga != gb:
			return ga < gb
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	return offsets


## Closest distance between points of buckets `offset` apart (m).
static func _gap(offset: Vector2i) -> float:
	return Vector2(maxi(absi(offset.x) - 1, 0), maxi(absi(offset.y) - 1, 0)).length() * BUCKET


## Box-shaped flight from feet `a` to feet `b`: up to head height above the higher end, across at
## chest height, down onto `b`; clear when no terrain triangle lies on it.
static func _flight_clear(geometry: GenGeometry, a: Vector3, b: Vector3) -> bool:
	var top := maxf(a.y, b.y)
	if not geometry.segment_hit(a + Vector3(0.0, FEET, 0.0), Vector3(a.x, top + HEAD, a.z)).is_empty():
		return false
	if not geometry.segment_hit(Vector3(a.x, top + CHEST, a.z), Vector3(b.x, top + CHEST, b.z)).is_empty():
		return false
	return geometry.segment_hit(Vector3(b.x, top + HEAD, b.z), b + Vector3(0.0, FEET, 0.0)).is_empty()


## Easiest modes from the main region to every region and back (bottleneck: a route's mode is its
## hardest transition), by one breadth-first search per mode and direction, easiest first.
func _solve(regions: int) -> void:
	reach_mode.resize(regions)
	reach_mode.fill(NONE)
	return_mode.resize(regions)
	return_mode.fill(NONE)
	if main_region < 0:
		return
	reach_mode[main_region] = WALK
	return_mode[main_region] = WALK
	var forward := _adjacency(regions, edge_from, edge_to)
	var backward := _adjacency(regions, edge_to, edge_from)
	for mode in range(WALK, UPGRADE + 1):  # WALK: portal transitions only (PBZ-104)
		reach_mode = _search(regions, mode, forward, reach_mode)
		return_mode = _search(regions, mode, backward, return_mode)


## Compressed adjacency [starts, edge indices] of the edges by their `keys` end.
func _adjacency(regions: int, keys: PackedInt32Array, ends: PackedInt32Array) -> Array:
	var starts := PackedInt32Array()
	starts.resize(regions + 1)
	starts.fill(0)
	for e in keys.size():
		starts[keys[e] + 1] += 1
	for r in regions:
		starts[r + 1] += starts[r]
	var fill := starts.duplicate()
	var items := PackedInt32Array()
	items.resize(keys.size())
	for e in keys.size():
		items[fill[keys[e]]] = e
		fill[keys[e]] += 1
	return [starts, items, ends]


## Marks (in a copy of `marks`) every region the main region reaches through edges of at most
## `mode` along `adjacency`, with `mode` where it was harder.
func _search(regions: int, mode: int, adjacency: Array, marks: PackedByteArray) -> PackedByteArray:
	var starts: PackedInt32Array = adjacency[0]
	var items: PackedInt32Array = adjacency[1]
	var ends: PackedInt32Array = adjacency[2]
	var seen := PackedByteArray()
	seen.resize(regions)
	seen.fill(0)
	var queue := PackedInt32Array([main_region])
	seen[main_region] = 1
	var head := 0
	while head < queue.size():
		var r := queue[head]
		head += 1
		for k in range(starts[r], starts[r + 1]):
			var e := items[k]
			var to := ends[e]
			if edge_mode[e] > mode or seen[to] == 1:
				continue
			seen[to] = 1
			queue.append(to)
			if marks[to] > mode:
				marks[to] = mode
	return marks


## The region's route tag: WALK for the main region; otherwise the harder of the modes there and
## back; NONE when either way has no route.
func tag(r: int) -> int:
	if r == main_region:
		return WALK
	return maxi(reach_mode[r], return_mode[r])


## True when a player on region `r` can always leave it without an upgrade: a route back to the
## main region at SKILLED or easier, or a void edge (falling off respawns).
func escapable(r: int) -> bool:
	return return_mode[r] <= SKILLED or region_void_edge[r] == 1


## PBZ-104: the region of the ground in front of portal `record`: the usable top layer of the cell
## PortalKit.FRONT / 2 before the opening, level with the sill within FRONT_MATCH (the rule the
## portal stage places by, GenPortalStage.region_at), or -1.
func front_region(record: Dictionary) -> int:
	var p := PortalKit.frame(record) * Vector3(0.0, 0.0, PortalKit.FRONT * 0.5)
	var cell := grid.cell_at(Vector2(p.x, p.z))
	var layer := grid.top_layer(cell) if cell >= 0 else -1
	if layer < 0 or grid.usable[layer] != 1 or absf(grid.layer_height[layer] - p.y) > FRONT_MATCH:
		return -1
	return region_of_layer(layer)


## Region of layer `layer`, or -1 (an unusable layer or a component under MIN_CELLS).
func region_of_layer(layer: int) -> int:
	var c := grid.component[layer]
	return region_of_component[c] if c >= 0 else -1
