class_name MountainTopologies
extends RefCounted
## PBZ-081 (PROCEDURAL_GENERATION.md §4.2 "Soft mountains" and "Rough mountains", GEN-06, GEN-11;
## generation.md "Topologies"): mountain worlds on one masked heightfield cut to a rough round or
## oval outline (TerrainKit `mask`), its relief kept under a cone that falls to the rim so the world
## ends in a low edge over the void. Every heightfield surface stays walkable: the whole relief is scaled down until
## its steepest triangle is within the family's slope limit (well under the controller's floor angle).
##   - soft_mountains: large smooth hills (cos² bumps) for crouched downhill sliding, in a basin
##     (hills around a central valley), peak (one central mountain and smaller hills) or rolling
##     layout, over a gentle long-wave swell.
##   - rough_mountains: lower, rugged hills and, on flattened pads, stepped rock mesas (two to four
##     irregular tiers; a ramp facing the centre climbs to the first tier, higher tiers are single
##     jumps: vertical parkour) and chains of rising rock spires (optional parkour perches, GEN-11);
##     a flattened central pad is the main area.
## Shape parameters below are generator design constants: changing one changes what a seed builds.

const OUTLINE_POINTS := 48
const OUTLINE_ROUGHNESS := 0.07
const OVAL_CHANCE := 0.3
const OVAL_ASPECT := Vector2(0.75, 0.92)
## Heightfield cell: diameter / CELLS_PER_DIAMETER within CELL_LIMITS (m).
const CELLS_PER_DIAMETER := 64.0
const CELL_LIMITS := Vector2(1.0, 3.0)
const FLOOR_THICKNESS := 3.0
## Towards the rim the relief stays under a cone falling at RIM_SLOPE_DEG to zero at the outline
## (a smooth minimum over RIM_BLEND metres): slopes run out to the edge instead of ending in cliffs.
const RIM_SLOPE_DEG := 26.0
const RIM_BLEND := 2.0
const SWELL_AMPLITUDE := Vector2(0.4, 1.2)
const SWELL_WAVELENGTH := Vector2(18.0, 45.0)
const MAIN_OFFSET := Vector2(0.31, 0.17)

const SOFT_LAYOUTS: Array[String] = ["basin", "peak", "rolling"]
const SOFT_HILLS_PER_40M := Vector2(0.8, 1.6)
const SOFT_HILLS := Vector2i(3, 9)
const SOFT_HILL_RADIUS := Vector2(0.14, 0.3)
const SOFT_HILL_RATIO := Vector2(0.22, 0.5)
const SOFT_PEAK_RADIUS := Vector2(0.3, 0.42)
const SOFT_PEAK_RATIO := Vector2(0.25, 0.45)
const HILL_MAX_HEIGHT := 28.0
const SOFT_MAX_SLOPE_DEG := 36.0
## A soft world needs at least this share of its surface at SLIDE_SLOPE_DEG or steeper (the
## candidate is rejected otherwise: crouched downhill acceleration is the family's purpose).
const SLIDE_SLOPE_DEG := 10.0
const SOFT_MIN_SLIDE_SHARE := 0.25

const ROUGH_HILLS_PER_40M := Vector2(0.8, 1.6)
const ROUGH_HILLS := Vector2i(2, 9)
const ROUGH_HILL_RADIUS := Vector2(0.1, 0.22)
const ROUGH_HILL_RATIO := Vector2(0.15, 0.35)
const RUGGED_AMPLITUDE := Vector2(0.3, 0.8)
const RUGGED_WAVELENGTH := Vector2(5.0, 10.0)
const ROUGH_MAX_SLOPE_DEG := 32.0
## Central main-area pad (× diameter, at least MAIN_PAD_MIN m) from MAIN_PAD_DIAMETER on; smaller
## worlds keep the room for formations.
const MAIN_PAD := 0.08
const MAIN_PAD_MIN := 4.0
const MAIN_PAD_DIAMETER := 60.0
## Pads: flattened ground under formations; the relief blends back over diameter × PAD_BLEND
## (within PAD_BLEND_LIMITS metres).
const PAD_BLEND := 0.06
const PAD_BLEND_LIMITS := Vector2(3.0, 6.0)
## Flat ground kept around a formation: PAD_MARGIN plus 1.5 cells (the cells under a ramp foot stay flat).
const PAD_MARGIN := 1.0
const MESAS_PER_40M := Vector2(0.8, 1.6)
const MESAS := Vector2i(1, 7)
const MESA_RADIUS := Vector2(0.05, 0.09)
const MESA_RADIUS_LIMITS := Vector2(3.5, 10.0)
const MESA_POINTS := 14
const MESA_ROUGHNESS := 0.12
const MESA_TIERS := Vector2i(2, 4)
const MESA_CUT := 0.7
const FIRST_TIER_RISE := Vector2(1.2, 2.2)
## Higher tiers: single jumps at the default jump height (about 1.8 m at normal gravity).
const TIER_RISE := Vector2(1.0, 1.5)
const TIER_SCALE := Vector2(0.6, 0.8)
const LEDGE_MIN := 1.2
## Polygon points closer than this to the previous one are dropped (cut and shrunk outlines).
const MIN_EDGE := 0.15
const TOP_MIN_RADIUS := 1.5
const SPIRE_CHAINS := Vector2i(0, 2)
const SPIRES := Vector2i(3, 5)
const SPIRE_POINTS := 8
const SPIRE_RADIUS := Vector2(0.8, 1.3)
const SPIRE_GAP := Vector2(1.4, 2.6)
const SPIRE_TURN := 0.4
const FIRST_SPIRE_RISE := Vector2(0.8, 1.2)
const SPIRE_STEP := Vector2(0.4, 1.0)
const SPIRE_CLEARANCE := 0.6


static func soft_mountains(ctx: GenContext, diameter: float, surface: String) -> String:
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var shape := _shape(choice, detail, diameter)
	var layout: String = SOFT_LAYOUTS[choice.range_int(0, SOFT_LAYOUTS.size() - 1)]
	var count := clampi(roundi(diameter / 40.0 * choice.range_float(SOFT_HILLS_PER_40M.x, SOFT_HILLS_PER_40M.y)), SOFT_HILLS.x, SOFT_HILLS.y)
	var hills: Array = []
	var base_angle := choice.range_float(0.0, TAU)
	for k in count:
		var r := detail.fork("hill %d" % k)
		var radius := diameter * r.range_float(SOFT_HILL_RADIUS.x, SOFT_HILL_RADIUS.y)
		var ratio := r.range_float(SOFT_HILL_RATIO.x, SOFT_HILL_RATIO.y)
		var centre := Vector2.ZERO
		match layout:
			"basin":
				var angle := base_angle + TAU * (k + r.range_float(-0.25, 0.25)) / count
				centre = Vector2(cos(angle), sin(angle)) * float(shape["safe"]) * r.range_float(0.5, 0.9)
			"peak":
				if k == 0:
					radius = diameter * r.range_float(SOFT_PEAK_RADIUS.x, SOFT_PEAK_RADIUS.y)
					ratio = r.range_float(SOFT_PEAK_RATIO.x, SOFT_PEAK_RATIO.y)
				else:
					var angle := base_angle + TAU * (k + r.range_float(-0.25, 0.25)) / (count - 1)
					centre = Vector2(cos(angle), sin(angle)) * float(shape["safe"]) * r.range_float(0.55, 0.9)
			_:
				centre = FlatTopologies.disc_point(r, float(shape["safe"]) * 0.85)
		hills.append([centre, radius, minf(HILL_MAX_HEIGHT, radius * ratio)])
	var waves := [_waves(detail.fork("swell"), SWELL_AMPLITUDE, SWELL_WAVELENGTH)]
	var grid := _grid(ctx, shape, diameter)
	if grid.is_empty():
		return "mountain outline could not be cut into cells"
	var heights := _heights(ctx, grid, shape, hills, waves, [], 0.0)
	if heights.is_empty():
		return "work budget exhausted"
	var scale := _slope_scale(grid, heights, SOFT_MAX_SLOPE_DEG)
	for i in heights.size():
		heights[i] = TerrainKit.q(heights[i] * scale)
	var share := slope_share(grid, heights, SLIDE_SLOPE_DEG)
	if share < SOFT_MIN_SLIDE_SHARE:
		return "too flat to slide (%.2f of the surface at %.0f° or more)" % [share, SLIDE_SLOPE_DEG]
	var terrain: Array = ctx.definition["terrain"]
	terrain.append(_ground_piece(grid, heights, surface))
	var relief := _relief_range(grid, heights)
	(ctx.definition["topology"] as Dictionary).merge({"layout": layout, "slide_share": TerrainKit.q(share), "hills": count, "relief": TerrainKit.q(relief.y - relief.x),
		"cell": TerrainKit.q(float(grid["cell"])), "slope_limit": SOFT_MAX_SLOPE_DEG, "ramp_feet": []})
	var main := Vector2(MAIN_OFFSET.x, MAIN_OFFSET.y) * float(grid["cell"])
	ctx.definition["main_area"] = {"points": [TerrainKit.qv(Vector3(main.x, surface_height(grid, heights, main.x, main.y), main.y))],
		"radius": TerrainKit.q(float(shape["safe"]) * 0.3)}
	return ""


static func rough_mountains(ctx: GenContext, diameter: float, surface: String) -> String:
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var shape := _shape(choice, detail, diameter)
	var safe: float = shape["safe"]
	var count := clampi(roundi(diameter / 40.0 * choice.range_float(ROUGH_HILLS_PER_40M.x, ROUGH_HILLS_PER_40M.y)), ROUGH_HILLS.x, ROUGH_HILLS.y)
	var hills: Array = []
	for k in count:
		var r := detail.fork("hill %d" % k)
		var radius := diameter * r.range_float(ROUGH_HILL_RADIUS.x, ROUGH_HILL_RADIUS.y)
		hills.append([FlatTopologies.disc_point(r, safe * 0.9), radius, minf(HILL_MAX_HEIGHT, radius * r.range_float(ROUGH_HILL_RATIO.x, ROUGH_HILL_RATIO.y))])
	var waves := [_waves(detail.fork("swell"), SWELL_AMPLITUDE, SWELL_WAVELENGTH), _waves(detail.fork("rugged"), RUGGED_AMPLITUDE, RUGGED_WAVELENGTH)]
	var grid := _grid(ctx, shape, diameter)
	if grid.is_empty():
		return "mountain outline could not be cut into cells"
	var cell: float = grid["cell"]
	var margin := PAD_MARGIN + 1.5 * cell
	var blend := clampf(diameter * PAD_BLEND, PAD_BLEND_LIMITS.x, PAD_BLEND_LIMITS.y)
	# Pads: [centre, flat radius] (levels follow from the relief at their centres); occupied: flat circles.
	var main_pad := maxf(MAIN_PAD_MIN, diameter * MAIN_PAD) if diameter >= MAIN_PAD_DIAMETER else 0.0
	var pads: Array = [[Vector2.ZERO, main_pad]] if main_pad > 0.0 else []
	var occupied: Array = pads.duplicate(true)
	var first_mesa_pad := pads.size()
	# Mesas, planned in the plane.
	var mesas: Array = []
	var mesa_target := clampi(roundi(diameter / 40.0 * choice.range_float(MESAS_PER_40M.x, MESAS_PER_40M.y)), MESAS.x, MESAS.y)
	for m in mesa_target:
		var plan := _plan_mesa(ctx, detail.fork("mesa %d" % m), diameter, shape, main_pad, margin, blend, occupied)
		if plan.is_empty():
			continue
		mesas.append(plan)
		pads.append([plan["pad_center"], plan["pad"]])
		occupied.append([plan["pad_center"], plan["pad"]])
	# Spire chains, planned in the plane.
	var chains: Array = []
	for c in choice.range_int(SPIRE_CHAINS.x, SPIRE_CHAINS.y):
		var chain := _plan_spires(ctx, detail.fork("spires %d" % c), safe, occupied)
		if not chain.is_empty():
			chains.append(chain)
	var pad_levels: Array = []
	for pad: Array in pads:
		pad_levels.append([pad[0], pad[1], _relief(shape, hills, waves, pad[0])])
	var heights := _heights(ctx, grid, shape, hills, waves, pad_levels, blend)
	if heights.is_empty():
		return "work budget exhausted"
	var scale := _slope_scale(grid, heights, ROUGH_MAX_SLOPE_DEG)
	for i in heights.size():
		heights[i] = TerrainKit.q(heights[i] * scale)
	var terrain: Array = ctx.definition["terrain"]
	terrain.append(_ground_piece(grid, heights, surface))
	var feet: Array = []
	var mesa_records: Array = []
	for k in mesas.size():
		var plan: Dictionary = mesas[k]
		var level := TerrainKit.q(float(pad_levels[first_mesa_pad + k][2]) * scale)
		mesa_records.append(_emit_mesa(terrain, plan, level, surface, feet))
	var spire_records: Array = []
	for chain: Array in chains:
		var built := _emit_spires(terrain, chain, grid, heights, surface)
		if not built.is_empty():
			spire_records.append(built)
	var relief := _relief_range(grid, heights)
	(ctx.definition["topology"] as Dictionary).merge({"hills": count, "relief": TerrainKit.q(relief.y - relief.x), "cell": TerrainKit.q(cell),
		"slope_limit": ROUGH_MAX_SLOPE_DEG, "mesas": mesa_records, "spires": spire_records, "ramp_feet": feet})
	var main := Vector2(MAIN_OFFSET.x, MAIN_OFFSET.y) * cell
	ctx.definition["main_area"] = {"points": [TerrainKit.qv(Vector3(main.x, surface_height(grid, heights, main.x, main.y), main.y))],
		"radius": TerrainKit.q(main_pad * 0.8 if main_pad > 0.0 else safe * 0.3)}
	return ""


## The height of the heightfield surface at (x, z), exactly as triangulated (TerrainKit).
static func surface_height(grid: Dictionary, heights: PackedFloat64Array, x: float, z: float) -> float:
	var n: int = grid["n"]
	var cell: float = grid["cell"]
	var x0: float = grid["x0"]
	var i := clampi(floori((x - x0) / cell), 0, n - 1)
	var j := clampi(floori((z - x0) / cell), 0, n - 1)
	var u := (x - x0) / cell - i
	var v := (z - x0) / cell - j
	var row := j * (n + 1) + i
	var h00 := heights[row]
	var h10 := heights[row + 1]
	var h01 := heights[row + n + 1]
	var h11 := heights[row + n + 2]
	if u >= v:
		return h00 + u * (h10 - h00) + v * (h11 - h10)
	return h00 + v * (h01 - h00) + u * (h11 - h01)


## Largest slope (degrees) of the present cells' surface triangles.
static func max_slope(grid: Dictionary, heights: PackedFloat64Array) -> float:
	return rad_to_deg(atan(_max_gradient(grid, heights)))


## Share of the present cells' surface triangles at least `degrees` steep.
static func slope_share(grid: Dictionary, heights: PackedFloat64Array, degrees: float) -> float:
	var n: int = grid["n"]
	var mask: PackedByteArray = grid["mask"]
	var limit := tan(deg_to_rad(degrees))
	var steep := 0
	var total := 0
	for j in n:
		for i in n:
			if mask[j * n + i] == 0:
				continue
			var g := _cell_gradients(grid, heights, i, j)
			total += 2
			steep += int(g.x >= limit) + int(g.y >= limit)
	return steep / maxf(total, 1.0)


## The grid description of a mountain heightfield piece ({n, cell, x0, mask}), for tests and tools.
static func grid_of(piece: Dictionary) -> Dictionary:
	var n: int = piece["nx"]
	return {"n": n, "cell": float(piece["cell"]), "x0": -n * float(piece["cell"]) * 0.5, "mask": piece["mask"]}


## Outline of the world: rough round or oval, turned at random; `safe` is a radius every point of
## which lies inside it.
static func _shape(choice: GenRandom, detail: GenRandom, diameter: float) -> Dictionary:
	var oval := choice.chance(OVAL_CHANCE)
	var aspect := choice.range_float(OVAL_ASPECT.x, OVAL_ASPECT.y) if oval else 1.0
	var turn := choice.range_float(0.0, TAU)
	var radius := diameter * 0.5
	var points: Array = []
	for p: Vector2 in FlatTopologies.outline(detail.fork("outline"), radius, OUTLINE_POINTS, OUTLINE_ROUGHNESS, "round", aspect):
		points.append(p.rotated(turn))
	return {"radius": radius, "aspect": aspect, "turn": turn, "points": points, "safe": radius * aspect * (1.0 - OUTLINE_ROUGHNESS) * 0.98}


## Square grid over the outline with a mask of the cells whose centre lies inside it (corner-only
## contacts filled, only the central connected region kept). Empty on failure.
static func _grid(ctx: GenContext, shape: Dictionary, diameter: float) -> Dictionary:
	var half := float(shape["radius"]) * (1.0 + OUTLINE_ROUGHNESS) + 1.0
	var cell := TerrainKit.q(clampf(diameter / CELLS_PER_DIAMETER, CELL_LIMITS.x, CELL_LIMITS.y))
	var n := ceili(2.0 * half / cell)
	if n > TerrainKit.MAX_GRID:
		n = TerrainKit.MAX_GRID
		cell = TerrainKit.q(2.0 * half / n + TerrainKit.QUANTUM)
	n += n % 2
	if n > TerrainKit.MAX_GRID or not ctx.work(n * n):
		return {}
	var x0 := -n * cell * 0.5
	var ring := PackedVector2Array(shape["points"])
	var mask := PackedByteArray()
	mask.resize(n * n)
	for j in n:
		for i in n:
			mask[j * n + i] = 1 if Geometry2D.is_point_in_polygon(Vector2(x0 + (i + 0.5) * cell, x0 + (j + 0.5) * cell), ring) else 0
	var clean := false
	for attempt in 16:
		var changed := false
		for j in n - 1:
			for i in n - 1:
				var a := mask[j * n + i]
				var b := mask[j * n + i + 1]
				if a != b and mask[(j + 1) * n + i] == b and mask[(j + 1) * n + i + 1] == a:
					if a == 0:
						mask[j * n + i] = 1
						mask[(j + 1) * n + i + 1] = 1
					else:
						mask[j * n + i + 1] = 1
						mask[(j + 1) * n + i] = 1
					changed = true
		if not changed:
			clean = true
			break
	if not clean:
		return {}
	# Keep the region connected (by sides) to the centre cell.
	var centre := (n >> 1) * n + (n >> 1)
	if mask[centre] == 0:
		return {}
	var seen := PackedByteArray()
	seen.resize(n * n)
	seen[centre] = 1
	var frontier: Array[int] = [centre]
	while not frontier.is_empty():
		var at: int = frontier.pop_back()
		var ci := at % n
		var cj := int(at / float(n))
		for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var ni := ci + step.x
			var nj := cj + step.y
			if ni < 0 or nj < 0 or ni >= n or nj >= n:
				continue
			var k := nj * n + ni
			if mask[k] == 1 and seen[k] == 0:
				seen[k] = 1
				frontier.append(k)
	return {"n": n, "cell": cell, "x0": x0, "mask": seen}


## Three sine waves in random directions with weights summing to one, scaled by an amplitude drawn
## from `amplitude`: {amplitude, terms: [[direction, wavenumber, phase, weight]]}.
static func _waves(r: GenRandom, amplitude: Vector2, wavelength: Vector2) -> Dictionary:
	var terms: Array = []
	var total := 0.0
	for k in 3:
		var weight := r.range_float(0.3, 1.0)
		terms.append([Vector2.from_angle(r.range_float(0.0, TAU)), TAU / r.range_float(wavelength.x, wavelength.y), r.range_float(0.0, TAU), weight])
		total += weight
	for t: Array in terms:
		t[3] = float(t[3]) / total
	return {"amplitude": r.range_float(amplitude.x, amplitude.y), "terms": terms}


## Relief at plane point `p` before pads: hills and waves, kept under the rim cone.
static func _relief(shape: Dictionary, hills: Array, waves: Array, p: Vector2) -> float:
	var h := 0.0
	for hill: Array in hills:
		var d := p.distance_to(hill[0]) / float(hill[1])
		if d < 1.0:
			var bump := cos(PI * 0.5 * d)
			h += float(hill[2]) * bump * bump
	for wave: Dictionary in waves:
		var sum := 0.0
		for t: Array in wave["terms"]:
			sum += float(t[3]) * sin((t[0] as Vector2).dot(p) * float(t[1]) + float(t[2]))
		h += float(wave["amplitude"]) * sum
	var q := p.rotated(-float(shape["turn"]))
	var e := Vector2(q.x / float(shape["aspect"]), q.y).length() / float(shape["radius"])
	var cone := (1.0 - e) * float(shape["radius"]) * float(shape["aspect"]) * tan(deg_to_rad(RIM_SLOPE_DEG))
	var t := clampf(0.5 + 0.5 * (cone - h) / RIM_BLEND, 0.0, 1.0)
	return lerpf(cone, h, t) - RIM_BLEND * t * (1.0 - t)


## Grid point heights: the relief, flattened to each pad's level [centre, flat radius, level] within
## its radius and blended back over `blend` metres. Empty if the work budget runs out.
static func _heights(ctx: GenContext, grid: Dictionary, shape: Dictionary, hills: Array, waves: Array, pads: Array,
		blend: float) -> PackedFloat64Array:
	var n: int = grid["n"]
	var cell: float = grid["cell"]
	var x0: float = grid["x0"]
	if not ctx.work((n + 1) * (n + 1) * (hills.size() + 6 + pads.size())):
		return PackedFloat64Array()
	var heights := PackedFloat64Array()
	heights.resize((n + 1) * (n + 1))
	for j in n + 1:
		for i in n + 1:
			var p := Vector2(x0 + i * cell, x0 + j * cell)
			var h := _relief(shape, hills, waves, p)
			for pad: Array in pads:
				var d := p.distance_to(pad[0])
				var flat := float(pad[1])
				if d < flat + blend:
					h = lerpf(h, float(pad[2]), 1.0 - smoothstep(flat, flat + blend, d))
			heights[j * (n + 1) + i] = h
	return heights


## The factor (at most 1) that brings the steepest present triangle to `degrees`.
static func _slope_scale(grid: Dictionary, heights: PackedFloat64Array, degrees: float) -> float:
	var steepest := _max_gradient(grid, heights)
	var allowed := tan(deg_to_rad(degrees)) * 0.995
	return 1.0 if steepest <= allowed else allowed / steepest


static func _max_gradient(grid: Dictionary, heights: PackedFloat64Array) -> float:
	var n: int = grid["n"]
	var mask: PackedByteArray = grid["mask"]
	var steepest := 0.0
	for j in n:
		for i in n:
			if mask[j * n + i] == 1:
				var g := _cell_gradients(grid, heights, i, j)
				steepest = maxf(steepest, maxf(g.x, g.y))
	return steepest


## Gradient magnitudes of a cell's two surface triangles (TerrainKit's diagonal).
static func _cell_gradients(grid: Dictionary, heights: PackedFloat64Array, i: int, j: int) -> Vector2:
	var n: int = grid["n"]
	var cell: float = grid["cell"]
	var row := j * (n + 1) + i
	var h00 := heights[row]
	var h10 := heights[row + 1]
	var h01 := heights[row + n + 1]
	var h11 := heights[row + n + 2]
	return Vector2(Vector2(h10 - h00, h11 - h10).length() / cell, Vector2(h11 - h01, h01 - h00).length() / cell)


## Lowest and highest heights of the present cells' corners.
static func _relief_range(grid: Dictionary, heights: PackedFloat64Array) -> Vector2:
	var n: int = grid["n"]
	var mask: PackedByteArray = grid["mask"]
	var low := INF
	var high := -INF
	for j in n:
		for i in n:
			if mask[j * n + i] == 1:
				for k: int in [j * (n + 1) + i, j * (n + 1) + i + 1, (j + 1) * (n + 1) + i, (j + 1) * (n + 1) + i + 1]:
					low = minf(low, heights[k])
					high = maxf(high, heights[k])
	return Vector2(low, high)


static func _ground_piece(grid: Dictionary, heights: PackedFloat64Array, surface: String) -> Dictionary:
	var lowest := INF
	for h in heights:
		lowest = minf(lowest, h)
	var n: int = grid["n"]
	return TerrainKit.heightfield(Vector3.ZERO, n, n, float(grid["cell"]), heights, lowest - FLOOR_THICKNESS, 0.0, surface, "ground", grid["mask"])


## A mesa in the plane: tier outlines (local to its centre; the first cut by a straight edge facing
## the arena centre that carries the ramp), tier rises, ramp direction and width, and its pad: the
## smallest circle around the tiers and the ramp's footprint, plus `margin`, placed along a random
## direction between the main pad (`keepout`, its blend and the pad itself) and the outline (the
## pad circle, widened by PAD_MARGIN, must lie inside it).
static func _plan_mesa(ctx: GenContext, r: GenRandom, diameter: float, shape: Dictionary, keepout: float, margin: float, blend: float,
		occupied: Array) -> Dictionary:
	var radius := clampf(diameter * r.range_float(MESA_RADIUS.x, MESA_RADIUS.y), MESA_RADIUS_LIMITS.x, MESA_RADIUS_LIMITS.y)
	var star := FlatTopologies.outline(r.fork("outline"), radius, MESA_POINTS, MESA_ROUGHNESS, "round", 1.0)
	var tier_count := r.range_int(MESA_TIERS.x, MESA_TIERS.y)
	var rises: Array = [r.range_float(FIRST_TIER_RISE.x, FIRST_TIER_RISE.y)]
	for k in tier_count - 1:
		rises.append(r.range_float(TIER_RISE.x, TIER_RISE.y))
	var run := FlatTopologies.ramp_run(float(rises[0]))
	var reach := 0.0
	for p: Vector2 in star:
		reach = maxf(reach, p.length())
	for attempt in FlatTopologies.MAX_TRIES:
		if not ctx.work(MESA_POINTS):
			return {}
		var outward := Vector2.from_angle(r.range_float(0.0, TAU))
		var dir := (-outward).rotated(r.range_float(-0.5, 0.5))
		var cut := FlatTopologies.inner_radius(star) * MESA_CUT
		var side := Vector2(-dir.y, dir.x)
		var pad_offset := dir * (cut + run - reach) * 0.5
		var pad := 0.0
		for p: Vector2 in star + [dir * (cut + run) + side * FlatTopologies.RAMP_WIDTH * 0.5, dir * (cut + run) - side * FlatTopologies.RAMP_WIDTH * 0.5]:
			pad = maxf(pad, p.distance_to(pad_offset))
		pad += margin
		var low := keepout + blend + pad if keepout > 0.0 else 0.0
		var high := IslandTopologies.boundary(shape["points"], outward) - pad - PAD_MARGIN
		if high < low:
			continue
		var pad_centre := outward * r.range_float(low, high)
		var centre := pad_centre - pad_offset
		if not _circle_inside(shape["points"], pad_centre, pad + PAD_MARGIN) or not FlatTopologies.free_spot(occupied, pad_centre, pad, blend):
			continue
		var far := radius * 4.0
		var half_plane := PackedVector2Array([dir * cut + side * far, dir * cut - side * far, -dir * far - side * far, -dir * far + side * far])
		var clipped := Geometry2D.intersect_polygons(PackedVector2Array(star), half_plane)
		if clipped.size() != 1 or clipped[0].size() < 3 or clipped[0].size() > TerrainKit.MAX_POLYGON_POINTS:
			continue
		var first := PackedVector2Array(_clean(Array(clipped[0])))
		if first.size() < 3:
			continue
		var edge := 0.0
		for k in first.size():
			var a := first[k]
			var b := first[(k + 1) % first.size()]
			if absf(a.dot(dir) - cut) < 0.01 and absf(b.dot(dir) - cut) < 0.01:
				edge = maxf(edge, a.distance_to(b))
		var width := minf(FlatTopologies.RAMP_WIDTH, edge - 0.4)
		if width < FlatTopologies.MIN_RAMP_WIDTH:
			continue
		# Higher tiers: shrunk and shifted copies of the tier below, leaving a ledge all round.
		var tiers: Array = [Array(first)]
		var centres: Array = [Vector2.ZERO]
		for k in range(1, tier_count):
			var below: Array = tiers[k - 1]
			var below_centre: Vector2 = centres[k - 1]
			var s := r.range_float(TIER_SCALE.x, TIER_SCALE.y)
			var inner := _inner_distance(below, below_centre)
			var room := (1.0 - s) * inner - LEDGE_MIN
			if room < 0.0 or s * inner < TOP_MIN_RADIUS:
				break
			var tier_centre := below_centre + Vector2.from_angle(r.range_float(0.0, TAU)) * r.range_float(0.0, room)
			var points: Array = []
			for p: Vector2 in below:
				points.append(tier_centre + (p - below_centre) * s)
			points = _clean(points)
			if points.size() < 3:
				break
			tiers.append(points)
			centres.append(tier_centre)
		return {"center": centre, "tiers": tiers, "centres": centres, "rises": rises.slice(0, tiers.size()), "dir": dir, "cut": cut, "width": width,
			"pad": pad, "pad_center": pad_centre}
	return {}


## Builds a planned mesa on its pad at `level`; appends its ramp foot; returns its record.
static func _emit_mesa(terrain: Array, plan: Dictionary, level: float, surface: String, feet: Array) -> Dictionary:
	var centre: Vector2 = plan["center"]
	var pos := Vector3(centre.x, 0.0, centre.y)
	var tiers: Array = plan["tiers"]
	var rises: Array = plan["rises"]
	var below := level
	var tops: Array = []
	for k in tiers.size():
		var top := TerrainKit.q(below + float(rises[k]))
		terrain.append(TerrainKit.prism(pos, tiers[k], below - FlatTopologies.EMBED, top, 0.0, surface, "rock"))
		tops.append(top)
		below = top
	var dir: Vector2 = plan["dir"]
	var foot := FlatTopologies.ramp(terrain, centre + dir * float(plan["cut"]), dir, float(rises[0]), level, float(plan["width"]), surface)
	feet.append(TerrainKit.qv(Vector3(foot.x, level, foot.y)))
	var summit: Vector2 = centre + (plan["centres"][tiers.size() - 1] as Vector2)
	return {"center": TerrainKit.qv(Vector3(centre.x, level, centre.y)), "tiers": tops, "summit": TerrainKit.qv(Vector3(summit.x, float(tops[-1]), summit.y))}


## A chain of spire positions in the plane: [radius, positions], or empty if it does not fit.
static func _plan_spires(ctx: GenContext, r: GenRandom, safe: float, occupied: Array) -> Array:
	var radius := r.range_float(SPIRE_RADIUS.x, SPIRE_RADIUS.y)
	var count := r.range_int(SPIRES.x, SPIRES.y)
	for attempt in FlatTopologies.MAX_TRIES:
		if not ctx.work(count):
			return []
		var heading := r.range_float(0.0, TAU)
		var positions: Array = [FlatTopologies.disc_point(r, safe * 0.85)]
		for k in count - 1:
			heading += r.range_float(-SPIRE_TURN, SPIRE_TURN)
			positions.append((positions[k] as Vector2) + Vector2.from_angle(heading) * (2.0 * radius + r.range_float(SPIRE_GAP.x, SPIRE_GAP.y)))
		var fits := true
		for p: Vector2 in positions:
			fits = fits and p.length() + radius + 2.0 <= safe and FlatTopologies.free_spot(occupied, p, radius, SPIRE_CLEARANCE * 2.0)
		if not fits:
			continue
		for p: Vector2 in positions:
			occupied.append([p, radius + SPIRE_CLEARANCE])
		return [radius, positions, r]
	return []


## Builds a spire chain over the ground: the first top a jump above the ground, each next one higher
## by SPIRE_STEP; the chain stops where a spire would not stand clear of the ground (fewer than
## three spires: none). Returns the spires' records ({center (top), radius}).
static func _emit_spires(terrain: Array, chain: Array, grid: Dictionary, heights: PackedFloat64Array, surface: String) -> Array:
	var radius: float = chain[0]
	var positions: Array = chain[1]
	var r: GenRandom = chain[2]
	var planned: Array = []
	var top := 0.0
	for k in positions.size():
		var p: Vector2 = positions[k]
		var ground := _ground_range(grid, heights, p, radius)
		var next := ground.y + r.range_float(FIRST_SPIRE_RISE.x, FIRST_SPIRE_RISE.y) if k == 0 else top + r.range_float(SPIRE_STEP.x, SPIRE_STEP.y)
		if next < ground.y + 0.6:
			break
		top = TerrainKit.q(next)
		planned.append([p, ground.x, top])
	if planned.size() < SPIRES.x:
		return []
	var records: Array = []
	for k in planned.size():
		var spire: Array = planned[k]
		var p: Vector2 = spire[0]
		var points := FlatTopologies.outline(r.fork("spire %d" % k), radius, SPIRE_POINTS, 0.08, "round", 1.0)
		terrain.append(TerrainKit.prism(Vector3(p.x, 0.0, p.y), points, float(spire[1]) - FlatTopologies.EMBED, float(spire[2]), 0.0, surface, "rock"))
		records.append({"center": TerrainKit.qv(Vector3(p.x, float(spire[2]), p.y)), "radius": TerrainKit.q(radius)})
	return records


## Lowest and highest grid heights under a circle (every cell it can touch).
static func _ground_range(grid: Dictionary, heights: PackedFloat64Array, centre: Vector2, radius: float) -> Vector2:
	var n: int = grid["n"]
	var cell: float = grid["cell"]
	var x0: float = grid["x0"]
	var reach := radius + cell * 1.5
	var low := INF
	var high := -INF
	for j in range(maxi(0, floori((centre.y - reach - x0) / cell)), mini(n, ceili((centre.y + reach - x0) / cell)) + 1):
		for i in range(maxi(0, floori((centre.x - reach - x0) / cell)), mini(n, ceili((centre.x + reach - x0) / cell)) + 1):
			low = minf(low, heights[j * (n + 1) + i])
			high = maxf(high, heights[j * (n + 1) + i])
	return Vector2(low, high)


## True if 16 points around the circle lie inside the outline.
static func _circle_inside(points: Array, centre: Vector2, radius: float) -> bool:
	var ring := PackedVector2Array(points)
	for k in 16:
		if not Geometry2D.is_point_in_polygon(centre + Vector2.from_angle(TAU * k / 16.0) * radius, ring):
			return false
	return true


## The ring without points closer than MIN_EDGE to their predecessor (closing edge included).
static func _clean(points: Array) -> Array:
	var out: Array = []
	for p: Vector2 in points:
		if out.is_empty() or p.distance_to(out[-1]) >= MIN_EDGE:
			out.append(p)
	while out.size() > 3 and (out[0] as Vector2).distance_to(out[-1]) < MIN_EDGE:
		out.pop_back()
	return out


## Smallest distance from `centre` to the polygon's edges.
static func _inner_distance(points: Array, centre: Vector2) -> float:
	var best := INF
	for k in points.size():
		best = minf(best, centre.distance_to(Geometry2D.get_closest_point_to_segment(centre, points[k], points[(k + 1) % points.size()])))
	return best
