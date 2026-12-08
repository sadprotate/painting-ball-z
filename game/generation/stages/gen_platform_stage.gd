class_name GenPlatformStage
extends GenStage
## PBZ-097 (PROCEDURAL_GENERATION.md §6 "Moving platforms: predetermined paths and timing;
## synchronized movement and rider behavior", GAME.md §9.2, GEN-09; generation.md "Moving
## platforms"): places moving platforms after the launch pads (stage "platforms", stream
## "platforms") as FeatureKit records (kind "platform", appended to `features`). A platform is a
## SIDE square slab shuttling on a straight path between two docks across a gap (a void, a drop,
## the hole of a donut, the street between roofs). The generator may select none; the fallback
## places none.
##   - Near dock: a main-region layer (everyone walks to it) that is usable, the top of its column,
##     open to the sky and on an edge toward the path (no joined layer in the next cell), with a
##     level dock area of DOCK_RADIUS behind it, clear of lava, features, pad landing areas and spawns.
##   - Far dock: the first such layer along the path LENGTH away, within MAX_RISE of the near dock's
##     height, on the main region or a region left again without upgrades (GenReach return mode
##     SKILLED or easier: a platform never strands anyone), with its own dock area.
##   - Ends: the platform's top is level with each dock, its near edge DOCK_GAP beyond the dock
##     cell's centre (0.1 to 0.6 m from the ground's real edge), or up to MAX_DOCK_GAP where the
##     ledge curves or runs at an angle (the slab's corners keep clear of it: a short hop at most).
##   - Path: no walk-grid layer under the swept footprint (plus FOOT_MARGIN) lies within
##     BELOW_CLEAR (usable ground: a player standing below is never hit) or SOLID_CLEAR (other
##     terrain) under the underside or RIDER_HEADROOM over the top, every column there is empty or
##     free from that band's bottom to its top (the ceiling of the layer under it: never inside a
##     building or under a roof), and segments along the path across its width at the underside,
##     the top, a rider's chest and head hit no terrain triangle. The swept footprint keeps SPAWN_GAP from spawns and FEATURE_GAP from features,
##     other platforms' paths and pad flights.
##   - Timing: a peak speed drawn from moving_platform_speed_range (BALANCE.md §3.2) gives the
##     move time (cosine ease: pi × length / (2 × speed)); it rests `platform_dwell_seconds` at each
##     end; a random offset spreads platforms over their cycle (FeatureKit.platform_progress).
## Platforms add no terrain pieces (MovingPlatform bodies follow the arena clock at runtime) and
## leave region tags unchanged: optional routes. Reads ctx.cache["walk_grid"] and ["reach"].

## The platform slab: side (square), thickness, surface and material.
const SIDE := 3.0
const THICKNESS := 0.4
const SURFACE := "metal"
const MATERIAL := "accent"
## From a dock layer's cell centre to the platform's near edge (m). The ground's real edge lies
## within half a cell beyond the centre, so the gap to it is 0.1 to 0.6 m.
const DOCK_GAP := 0.6
const MAX_DOCK_GAP := 1.2
const GAP_STEP := 0.15
## Distance between the two end positions (m); largest height difference of the docks (m).
const LENGTH := Vector2(4.0, 32.0)
const MAX_RISE := 3.0
## Under the underside along the path: usable ground at least BELOW_CLEAR down (headroom plus a
## margin), other terrain at least SOLID_CLEAR; over the top RIDER_HEADROOM free.
const BELOW_CLEAR := 2.0
const SOLID_CLEAR := 0.15
const RIDER_HEADROOM := 2.2
## Grid footprint margin around the slab (m).
const FOOT_MARGIN := 0.3
## Dock area: radius of level usable open ground on the dock's component (within
## GenPadStage.LANDING_STEP of its height), centred DOCK_BACK behind the dock cell.
const DOCK_RADIUS := 1.0
const DOCK_BACK := 1.0
## Clearances of the swept footprint and the dock areas (m).
const SPAWN_GAP := 4.0
const FEATURE_GAP := 1.5
const LAVA_GAP := 2.0
## At most one platform per this many metres of diameter (plus one), capped by platform_max_units.
const DIAMETER_PER_PLATFORM := 40.0
## Near docks tried per platform; far docks checked per direction.
const TRIES := 40
const PATH_CHECKS := 3
## Exact sweep: lateral offsets (shares of the half side) and heights over the top (m).
const LATERAL: Array[float] = [-1.0, -0.5, 0.0, 0.5, 1.0]
const SWEEP_HEIGHTS: Array[float] = [-0.45, 0.05, 1.0, 1.9]
## Path directions: the grid's axes and diagonals (the slab turns with its path).
const DIRECTIONS: Array[Vector2] = [Vector2(1.0, 0.0), Vector2(0.70710678, 0.70710678), Vector2(0.0, 1.0), Vector2(-0.70710678, 0.70710678),
	Vector2(-1.0, 0.0), Vector2(-0.70710678, -0.70710678), Vector2(0.0, -1.0), Vector2(0.70710678, -0.70710678)]


func _init() -> void:
	stage_name = "platforms"


func run(ctx: GenContext) -> String:
	var features: Variant = ctx.definition.get("features")
	var spawns: Array = ctx.definition.get("spawns", [])
	var bounds: Dictionary = ctx.definition.get("bounds", {})
	var size: Dictionary = ctx.definition.get("size", {})
	if not features is Array or spawns.is_empty() or not bounds.has("size") or not size.has("diameter"):
		return "features or spawns missing"
	if ctx.fallback:
		ctx.note("platforms: none (fallback)")
		return ""
	var chance := float(ctx.values.get("platform_chance", -1.0))
	var max_units := int(ctx.values.get("platform_max_units", -1))
	var speed_value: Variant = ctx.values.get("platform_speed_range")
	var dwell := float(ctx.values.get("platform_dwell", -1.0))
	if chance < 0.0 or max_units < 0 or not speed_value is Vector2 or dwell < 0.0:
		return "platform configuration incomplete"
	var grid: GenWalkGrid = ctx.cache.get("walk_grid")
	var reach: GenReach = ctx.cache.get("reach")
	if grid == null or reach == null:
		return "reach analysis missing"
	var speed_range: Vector2 = speed_value
	var r := ctx.rng("platforms")
	var want := r.chance(chance) and max_units > 0
	var target_count := r.range_int(1, clampi(1 + int(float(size["diameter"]) / DIAMETER_PER_PLATFORM), 1, maxi(max_units, 1))) if want else 0
	if target_count == 0:
		ctx.note("platforms: none")
		return ""
	var listed: Array = features
	var site := GenFeatureStage.site_of(ctx, grid.geometry)
	var docks := dock_layers(grid, reach)
	var regions := {reach.main_region: true}
	for region in GenPadStage.landing_regions(reach):
		regions[region] = true
	var placed := 0
	for n in target_count:
		var rng := r.fork("platform %d" % n)
		var done := false
		for attempt in TRIES:
			if done or docks.is_empty():
				break
			if not ctx.work():
				return "work budget exhausted"
			var layer := docks[rng.range_int(0, docks.size() - 1)]
			var first := rng.range_int(0, DIRECTIONS.size() - 1)
			for k in DIRECTIONS.size():
				var record := _shuttle(ctx, site, grid, reach, regions, layer, DIRECTIONS[(first + k) % DIRECTIONS.size()], listed, spawns, rng,
					speed_range, dwell, "plat%d" % placed)
				if ctx.exhausted():
					return "work budget exhausted"
				if not record.is_empty():
					listed.append(record)
					placed += 1
					done = true
					break
	var problem := FeatureKit.features_error(listed)
	if problem != "":
		return problem
	ctx.note("platforms: %d of %d (%d dock cells)" % [placed, target_count, docks.size()])
	return ""


## One shuttle from the dock `layer` in direction `d`, or {} when none fits: the nearest far dock
## along the path whose path is clear (at most PATH_CHECKS checked).
func _shuttle(ctx: GenContext, site: Dictionary, grid: GenWalkGrid, reach: GenReach, regions: Dictionary, layer: int, d: Vector2,
		listed: Array, spawns: Array, rng: GenRandom, speed_range: Vector2, dwell: float, id: String) -> Dictionary:
	var c := grid.center(grid.layer_cell[layer])
	var h := grid.layer_height[layer]
	var near_area := c - d * DOCK_BACK
	if not edge_toward(grid, layer, d) or not dock_area_ok(grid, layer, near_area) or not dock_clear(site, listed, spawns, near_area):
		return {}
	var half := SIDE * 0.5
	var near_gap := end_gap(grid, c, h, d)
	if is_nan(near_gap):
		return {}
	var start := c + d * (near_gap + half)
	var checks := 0
	var s := LENGTH.x
	while s <= LENGTH.y + 0.001 and checks < PATH_CHECKS:
		if not ctx.work():
			return {}
		var dock := start + d * (s + half + DOCK_GAP)
		s += GenWalkGrid.CELL
		var far := far_dock(grid, reach, regions, dock, h, -d)
		if far < 0:
			continue
		var far_area := grid.center(grid.layer_cell[far]) + d * DOCK_BACK
		if not dock_area_ok(grid, far, far_area) or not dock_clear(site, listed, spawns, far_area):
			continue
		checks += 1
		var far_gap := end_gap(grid, grid.center(grid.layer_cell[far]), grid.layer_height[far], -d)
		var end := grid.center(grid.layer_cell[far]) - d * (far_gap + half)
		if is_nan(far_gap) or start.distance_to(end) < LENGTH.x:
			continue
		var from := Vector3(start.x, h, start.y)
		var to := Vector3(end.x, grid.layer_height[far], end.y)
		if not path_away(listed, spawns, from, to) or not path_clear(grid, site["geo"], from, to, ctx):
			continue
		var speed := rng.range_float(speed_range.x, speed_range.y)
		var move := PI * from.distance_to(to) / (2.0 * speed)
		var period := 2.0 * (TerrainKit.q(move) + TerrainKit.q(dwell))
		var offset := rng.range_float(0.0, maxf(0.0, period - 0.01))
		var record := FeatureKit.platform(id, from, to, Vector3(SIDE, THICKNESS, SIDE), atan2(-d.x, -d.y), move, dwell, offset,
			"r%d" % reach.region_of_layer(far))
		if FeatureKit.feature_error(record) == "":
			return record
	return {}


## Main-region layers a platform may dock at: usable, the top of their column, open to the sky, on
## an edge of the walk grid (PBZ-086 EDGE or VOID bit), in layer order (deterministic).
static func dock_layers(grid: GenWalkGrid, reach: GenReach) -> PackedInt32Array:
	var out := PackedInt32Array()
	for layer in grid.layer_height.size():
		if grid.usable[layer] == 0 or grid.layer_edge[layer] == 0 or not grid.open_sky(layer):
			continue
		if grid.top_layer(grid.layer_cell[layer]) != layer or reach.region_of_layer(layer) != reach.main_region:
			continue
		out.append(layer)
	return out


## True when the cell next to `layer` in direction `d` holds no layer joined to it (or is off the grid).
static func edge_toward(grid: GenWalkGrid, layer: int, d: Vector2) -> bool:
	var next := grid.cell_at(grid.center(grid.layer_cell[layer]) + d * GenWalkGrid.CELL)
	if next < 0:
		return true
	for other in range(grid.cell_start[next], grid.cell_start[next + 1]):
		if grid.joined(layer, other):
			return false
	return true


## The far dock at `p`: its usable open-sky top layer within MAX_RISE of `height`, on an eligible
## region, on an edge toward the path (`back`); -1 when there is none.
static func far_dock(grid: GenWalkGrid, reach: GenReach, regions: Dictionary, p: Vector2, height: float, back: Vector2) -> int:
	var cell := grid.cell_at(p)
	var layer := grid.top_layer(cell) if cell >= 0 else -1
	if layer < 0 or grid.usable[layer] == 0 or not grid.open_sky(layer) or absf(grid.layer_height[layer] - height) > MAX_RISE:
		return -1
	if not regions.has(reach.region_of_layer(layer)) or not edge_toward(grid, layer, back):
		return -1
	return layer


## True when every cell within DOCK_RADIUS of `q` has a usable open-sky top layer of `layer`'s
## component within GenPadStage.LANDING_STEP of its height.
static func dock_area_ok(grid: GenWalkGrid, layer: int, q: Vector2) -> bool:
	var height := grid.layer_height[layer]
	var component := grid.component[layer]
	var cells := grid.cells_within(q, DOCK_RADIUS)
	if cells.is_empty():
		return false
	for i in cells:
		var top := grid.top_layer(i)
		if (top < 0 or grid.usable[top] == 0 or grid.component[top] != component or not grid.open_sky(top)
				or absf(grid.layer_height[top] - height) > GenPadStage.LANDING_STEP):
			return false
	return true


## The gap (DOCK_GAP to MAX_DOCK_GAP, in GAP_STEP) from a dock cell's centre `c` to the near edge
## of a slab beyond it in direction `d` with its top at `height`, the smallest whose footprint is
## clear (footprint_clear); NAN when none is.
static func end_gap(grid: GenWalkGrid, c: Vector2, height: float, d: Vector2) -> float:
	var gap := DOCK_GAP
	while gap <= MAX_DOCK_GAP + 0.001:
		if footprint_clear(grid, c + d * (gap + SIDE * 0.5), height, d):
			return gap
		gap += GAP_STEP
	return NAN


## True when no walk-grid layer under the slab's footprint (plus FOOT_MARGIN) centred at `p` with
## its top at `top`, turned along `d`, lies within BELOW_CLEAR (usable) or SOLID_CLEAR (other)
## under its underside or RIDER_HEADROOM over its top, and every column there is empty or has a
## layer under that band whose ceiling is above it: the band lies in free space. (Pieces are solid
## from their top face down, so a column whose layers all lie above the band may hold it inside a
## solid or under a roof: refused.)
static func footprint_clear(grid: GenWalkGrid, p: Vector2, top: float, d: Vector2) -> bool:
	var side := Vector2(-d.y, d.x)
	var half := SIDE * 0.5 + FOOT_MARGIN
	var low := top - THICKNESS - SOLID_CLEAR
	var high := top + RIDER_HEADROOM
	for i in grid.cells_within(p, Vector2(half, half).length()):
		var o := grid.center(i) - p
		if absf(o.dot(d)) > half or absf(o.dot(side)) > half:
			continue
		var free := grid.cell_start[i] == grid.cell_start[i + 1]
		for layer in range(grid.cell_start[i], grid.cell_start[i + 1]):
			var y := grid.layer_height[layer]
			var below := BELOW_CLEAR if grid.usable[layer] == 1 else SOLID_CLEAR
			if y > top - THICKNESS - below and y < high:
				return false
			if y <= low:
				free = grid.layer_ceiling[layer] >= high  # the first layer under the band (top down)
				break
		if not free:
			return false
	return true


## True when a slab moving from `from` to `to` (top centres) never meets the terrain: its footprint
## is clear (footprint_clear) every half cell along the path, and segments from edge to edge along
## the path at the LATERAL offsets and SWEEP_HEIGHTS hit no terrain triangle.
static func path_clear(grid: GenWalkGrid, geometry: GenGeometry, from: Vector3, to: Vector3, ctx: GenContext = null) -> bool:
	var flat := Vector2(to.x - from.x, to.z - from.z)
	var length := flat.length()
	if length < 0.01:
		return false
	var d := flat / length
	var side := Vector2(-d.y, d.x)
	var steps := int(ceilf(length / (GenWalkGrid.CELL * 0.5)))
	for k in steps + 1:
		if ctx != null and not ctx.work():
			return false
		var f := float(k) / float(steps)
		if not footprint_clear(grid, Vector2(from.x, from.z).lerp(Vector2(to.x, to.z), f), lerpf(from.y, to.y, f), d):
			return false
	var along := Vector3(d.x, 0.0, d.y) * (SIDE * 0.5 + 0.05)
	var across := Vector3(side.x, 0.0, side.y) * SIDE * 0.5
	for share in LATERAL:
		for height in SWEEP_HEIGHTS:
			if ctx != null and not ctx.work():
				return false
			var offset := across * share + Vector3.UP * height
			if not geometry.segment_hit(from - along + offset, to + along + offset).is_empty():
				return false
	return true


## Horizontal half diagonal of the slab: its reach under any rotation.
static func slab_reach() -> float:
	return SIDE * 0.5 * sqrt(2.0)


## Horizontal distance from `p` to the segment `a`–`b`.
static func segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


## Horizontal distance between the segments `a`–`b` and `c`–`d`.
static func segments_distance(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
		return 0.0
	return minf(minf(segment_distance(a, c, d), segment_distance(b, c, d)), minf(segment_distance(c, a, b), segment_distance(d, a, b)))


## The swept footprint keeps SPAWN_GAP from every spawn and FEATURE_GAP from every feature: beyond
## its reach, beyond another platform's path or a collapse bridge (PBZ-098), beyond a pad's flight
## line (pad to landing point). Also GenCollapseStage's check for its bridges.
static func path_away(features: Array, spawns: Array, from: Vector3, to: Vector3) -> bool:
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	var own := slab_reach()
	for spawn: Dictionary in spawns:
		var at: Vector3 = spawn["position"]
		if segment_distance(Vector2(at.x, at.z), a, b) < own + SPAWN_GAP:
			return false
	for feature: Dictionary in features:
		var c: Vector3 = feature["center"]
		match str(feature["kind"]):
			"platform", "collapse":
				var ends := FeatureKit.sweep_ends(feature)
				var fa := ends[0]
				var fb := ends[1]
				if segments_distance(a, b, Vector2(fa.x, fa.z), Vector2(fb.x, fb.z)) < own * 2.0 + FEATURE_GAP:
					return false
			"pad":
				var target: Vector3 = feature["target"]
				if segments_distance(a, b, Vector2(c.x, c.z), Vector2(target.x, target.z)) < own + GenPadStage.LANDING_RADIUS + FEATURE_GAP:
					return false
			_:
				if segment_distance(Vector2(c.x, c.z), a, b) < own + GenFeatureStage.feature_reach(feature) + FEATURE_GAP:
					return false
	return true


## A dock area at `q` keeps clear of lava, features (beyond their reach; other platforms' paths and
## collapse bridges), pad landing areas and spawns. Also GenCollapseStage's check for its docks.
static func dock_clear(site: Dictionary, features: Array, spawns: Array, q: Vector2) -> bool:
	for pool: Dictionary in site["hazards"]:
		if HazardKit.horizontal_distance(pool, q) < LAVA_GAP + DOCK_RADIUS:
			return false
	for feature: Dictionary in features:
		var c: Vector3 = feature["center"]
		match str(feature["kind"]):
			"platform", "collapse":
				var ends := FeatureKit.sweep_ends(feature)
				var fa := ends[0]
				var fb := ends[1]
				if segment_distance(q, Vector2(fa.x, fa.z), Vector2(fb.x, fb.z)) < slab_reach() + FEATURE_GAP + DOCK_RADIUS:
					return false
			"pad":
				var target: Vector3 = feature["target"]
				if (q.distance_to(Vector2(target.x, target.z)) < GenPadStage.LANDING_RADIUS + FEATURE_GAP + DOCK_RADIUS
						or q.distance_to(Vector2(c.x, c.z)) < GenPadStage.pad_reach() + FEATURE_GAP + DOCK_RADIUS):
					return false
			_:
				if q.distance_to(Vector2(c.x, c.z)) < GenFeatureStage.feature_reach(feature) + FEATURE_GAP + DOCK_RADIUS:
					return false
	for spawn: Dictionary in spawns:
		var at: Vector3 = spawn["position"]
		if q.distance_to(Vector2(at.x, at.z)) < SPAWN_GAP:
			return false
	return true
