class_name FlatTopologies
extends RefCounted
## PBZ-079 (PROCEDURAL_GENERATION.md §4.2, GEN-06; generation.md "Topologies"): the open, irregular
## and donut topology families, built from TerrainKit pieces on a floor whose top is at y = 0.
## Arenas float: their edges (and the donut's central void) are falls, eliminated by the void
## boundary (PBZ-084). Every raised level gets a straight ramp at RAMP_SLOPE_DEG, so basic movement
## reaches it (validated by PBZ-086).
##   - open: one broad floor (round, oval or squarish outline, slight noise), optional smooth mounds
##     (heightfields sunk into the floor), small plateaus with ramps and cover; perforated floors
##     (PBZ-082) have distributed holes;
##   - irregular: a strongly noisy main floor with two to five terraces at distinct heights around
##     it, overhanging its edge, each with a straight cut edge carrying its ramp down to the floor;
##   - donut: a ring of segments (inner and outer radius vary smoothly) around a central void,
##     optionally a central island with radial bridges or one chord bridge, and raised ring plateaus.
## Shape parameters below are generator design constants: changing one changes what a seed builds.
## Overlapping helper pieces never share a coplanar top face with a floor (no z-fighting): ramps
## end in the wall they climb, mounds rise out of the floor, bridges sit AUX_DROP below the floors
## they rest on.

const FLOOR_THICKNESS := 2.0
const RAMP_SLOPE_DEG := 20.0
const RAMP_WIDTH := 3.5
const MIN_RAMP_WIDTH := 2.0
const RAMP_OVERLAP := 0.05
## Depth of a raised piece's base below the floor it stands on.
const EMBED := 0.5
const AUX_DROP := 0.04
const MAX_TRIES := 12
## Smallest distance of a ramp foot from a floor edge.
const FOOT_MARGIN := 1.5

const OPEN_POINTS := 36
const OPEN_ROUGHNESS := 0.06
const OPEN_OVAL_ASPECT := Vector2(0.65, 0.9)
const OPEN_MOUNDS_PER_40M := Vector2(0.3, 1.5)
const OPEN_MAX_MOUNDS := 5
const MOUND_RADIUS := Vector2(4.0, 10.0)
const MOUND_HEIGHT := Vector2(1.0, 4.0)
const MOUND_CELL := 1.5
const MOUND_SINK := 0.05
const OPEN_PLATEAUS_PER_40M := Vector2(0.0, 1.2)
const OPEN_MAX_PLATEAUS := 3
const PLATEAU_APOTHEM := Vector2(2.5, 6.0)
const PLATEAU_HEIGHT := Vector2(1.2, 3.0)
## PBZ-082: open floors may be perforated (StructureTopologies.perforated) and carry cover.
const OPEN_PERFORATED_CHANCE := 0.4
const OPEN_COVER_CHANCE := 0.7
const OPEN_COVER_PER_15M := Vector2(0.5, 1.5)
const MAIN_AREA_SHARE := 0.3

const IRREGULAR_RADIUS := 0.42
const IRREGULAR_POINTS := 40
const IRREGULAR_ROUGHNESS := Vector2(0.15, 0.28)
const TERRACE_HEIGHTS: Array[float] = [1.2, 1.9, 2.6, 3.3, 4.0]
const TERRACE_RADIUS := Vector2(0.18, 0.3)
const TERRACE_DISTANCE := Vector2(0.55, 0.95)
const TERRACE_POINTS := 20
const TERRACE_ROUGHNESS := 0.1
const TERRACE_CUT := 0.65

const DONUT_WIDTH := Vector2(0.12, 0.2)
const DONUT_WIDTH_LIMITS := Vector2(6.0, 22.0)
const DONUT_WIDTH_NOISE := 0.3
const DONUT_OUTER_NOISE := 0.04
const DONUT_MIN_VOID := 6.0
const DONUT_SEGMENTS := Vector2i(16, 40)
const DONUT_ISLAND_MIN_VOID := 14.0
const DONUT_ISLAND_CHANCE := 0.5
const DONUT_ISLAND_APOTHEM := Vector2(3.0, 8.0)
const BRIDGE_WIDTH := Vector2(2.5, 4.0)
const BRIDGE_THICKNESS := 0.6
const BRIDGE_OVERLAP := 0.6
const RING_PLATEAU_LENGTH := Vector2(4.0, 8.0)
const RING_PLATEAU_HEIGHT := Vector2(1.0, 2.2)
const RING_PLATEAU_WIDTH := 0.55


static func open(ctx: GenContext, diameter: float, surface: String) -> String:
	var plain := ctx.fallback
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var shape := "round"
	var aspect := 1.0
	if not plain:
		shape = ["round", "oval", "squarish"][choice.range_int(0, 2)]
		if shape == "oval":
			aspect = choice.range_float(OPEN_OVAL_ASPECT.x, OPEN_OVAL_ASPECT.y)
	var radius := diameter * 0.5
	var ring := outline(detail.fork("outline"), radius, OPEN_POINTS, 0.0 if plain else OPEN_ROUGHNESS, shape, aspect)
	var terrain: Array = ctx.definition["terrain"]
	var occupied: Array = []
	var holes: Array = []
	if not plain and choice.chance(OPEN_PERFORATED_CHANCE):
		# PBZ-082: a perforated floor; mounds, plateaus and cover keep clear of its holes.
		holes = StructureTopologies.perforated(ctx, detail.fork("holes"), ring, diameter, radius * MAIN_AREA_SHARE + 2.0, surface)
		for hole: Dictionary in holes:
			var at: Vector3 = hole["center"]
			occupied.append([Vector2(at.x, at.z), float(hole["radius"]) + StructureTopologies.PERFORATED_CELL.y])
	else:
		terrain.append(TerrainKit.prism(Vector3.ZERO, ring, -FLOOR_THICKNESS, 0.0, 0.0, surface, "ground"))
	var safe := inner_radius(ring)
	var feet: Array = []
	var mounds := 0
	var cover := 0
	if not plain:
		var mound_target := mini(OPEN_MAX_MOUNDS, roundi(diameter / 40.0 * choice.range_float(OPEN_MOUNDS_PER_40M.x, OPEN_MOUNDS_PER_40M.y)))
		for i in mound_target:
			if _mound(ctx, detail.fork("mound %d" % i), terrain, safe, occupied, surface):
				mounds += 1
		var plateau_target := mini(OPEN_MAX_PLATEAUS, roundi(diameter / 40.0 * choice.range_float(OPEN_PLATEAUS_PER_40M.x, OPEN_PLATEAUS_PER_40M.y)))
		for i in plateau_target:
			var foot: Variant = _open_plateau(ctx, detail.fork("plateau %d" % i), terrain, safe, occupied, surface)
			if foot != null:
				feet.append(foot)
		if choice.chance(OPEN_COVER_CHANCE):
			var count := roundi(diameter / 15.0 * choice.range_float(OPEN_COVER_PER_15M.x, OPEN_COVER_PER_15M.y))
			cover = StructureTopologies.scatter_cover(ctx, detail.fork("cover"), count, safe - 2.5, occupied)
	(ctx.definition["topology"] as Dictionary).merge({"shape": shape, "mounds": mounds, "plateaus": feet.size(), "ramp_feet": feet, "holes": holes,
		"cover": cover})
	ctx.definition["main_area"] = {"points": [Vector3.ZERO], "radius": TerrainKit.q(radius * MAIN_AREA_SHARE)}
	return ""


static func irregular(ctx: GenContext, diameter: float, surface: String) -> String:
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var main_radius := diameter * IRREGULAR_RADIUS
	var ring := outline(detail.fork("outline"), main_radius, IRREGULAR_POINTS, choice.range_float(IRREGULAR_ROUGHNESS.x, IRREGULAR_ROUGHNESS.y), "round", 1.0)
	var terrain: Array = ctx.definition["terrain"]
	terrain.append(TerrainKit.prism(Vector3.ZERO, ring, -FLOOR_THICKNESS, 0.0, 0.0, surface, "ground"))
	var floor_ring := PackedVector2Array(ring)
	var count := clampi(roundi(diameter / 35.0 * choice.range_float(1.5, 2.5)), 2, TERRACE_HEIGHTS.size())
	var heights: Array = Array(TERRACE_HEIGHTS.duplicate())
	choice.shuffle(heights)
	var base_angle := choice.range_float(0.0, TAU)
	var occupied: Array = []
	var feet: Array = []
	for i in count:
		var r := detail.fork("terrace %d" % i)
		var terrace_radius := main_radius * r.range_float(TERRACE_RADIUS.x, TERRACE_RADIUS.y)
		var angle := base_angle + TAU * i / count + r.range_float(-0.3, 0.3)
		var centre := Vector2(cos(angle), sin(angle)) * main_radius * r.range_float(TERRACE_DISTANCE.x, TERRACE_DISTANCE.y)
		var star := outline(r.fork("outline"), terrace_radius, TERRACE_POINTS, TERRACE_ROUGHNESS, "round", 1.0)
		if not ctx.work(TERRACE_POINTS):
			return "work budget exhausted"
		var foot: Variant = _terrace(terrain, floor_ring, centre, star, terrace_radius, float(heights[i]), occupied, surface)
		if foot != null:
			feet.append(foot)
	(ctx.definition["topology"] as Dictionary).merge({"terraces": feet.size(), "ramp_feet": feet})
	ctx.definition["main_area"] = {"points": [Vector3.ZERO], "radius": TerrainKit.q(main_radius * 0.3)}
	return ""


static func donut(ctx: GenContext, diameter: float, surface: String) -> String:
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var outer := diameter * 0.5
	var width := clampf(diameter * choice.range_float(DONUT_WIDTH.x, DONUT_WIDTH.y), DONUT_WIDTH_LIMITS.x, DONUT_WIDTH_LIMITS.y)
	width = minf(width, (outer * (1.0 - DONUT_OUTER_NOISE) - DONUT_MIN_VOID) / (1.0 + DONUT_WIDTH_NOISE))
	if width < DONUT_WIDTH_LIMITS.x * 0.5:
		return "arena too small for a ring"
	var n := clampi(roundi(diameter / 4.0), DONUT_SEGMENTS.x, DONUT_SEGMENTS.y)
	var outer_noise := _noise_terms(detail.fork("outer"))
	var inner_noise := _noise_terms(detail.fork("inner"))
	var inner_r := PackedFloat64Array()
	var outer_r := PackedFloat64Array()
	for k in n:
		var a := TAU * k / n
		var ro := outer * (1.0 + DONUT_OUTER_NOISE * _noise(outer_noise, a))
		outer_r.append(ro)
		inner_r.append(ro - width * (1.0 + DONUT_WIDTH_NOISE * _noise(inner_noise, a)))
	var terrain: Array = ctx.definition["terrain"]
	for k in n:
		var k1 := (k + 1) % n
		var a0 := TAU * k / n
		var a1 := TAU * k1 / n
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))
		terrain.append(TerrainKit.prism(Vector3.ZERO, [d0 * inner_r[k], d0 * outer_r[k], d1 * outer_r[k1], d1 * inner_r[k1]],
			-FLOOR_THICKNESS, 0.0, 0.0, surface, "ground"))
	var void_radius := Array(inner_r).min() as float
	var island := 0.0
	if void_radius >= DONUT_ISLAND_MIN_VOID and choice.chance(DONUT_ISLAND_CHANCE):
		island = choice.range_float(DONUT_ISLAND_APOTHEM.x, minf(DONUT_ISLAND_APOTHEM.y, void_radius * 0.35))
		var octagon: Array = []
		var circum := island / cos(PI / 8.0)
		for k in 8:
			octagon.append(Vector2(cos(TAU * k / 8.0), sin(TAU * k / 8.0)) * circum)
		terrain.append(TerrainKit.prism(Vector3.ZERO, octagon, -FLOOR_THICKNESS, 0.0, 0.0, surface, "ground"))
	var bridge_count := choice.range_int(1, 4) if island > 0.0 else choice.range_int(0, 1)
	var bridge_segments: Array[int] = []
	var start := choice.range_int(0, n - 1)
	for j in bridge_count:
		var k := (start + floori(j * n / float(bridge_count))) % n
		var theta := TAU * (k + 0.5) / n
		var dir := Vector2(cos(theta), sin(theta))
		var far := maxf(inner_r[k], inner_r[(k + 1) % n]) + BRIDGE_OVERLAP
		var near := island - BRIDGE_OVERLAP
		if island <= 0.0:
			var opposite := (k + (n >> 1)) % n
			near = -(maxf(inner_r[opposite], inner_r[(opposite + 1) % n]) + BRIDGE_OVERLAP)
			bridge_segments.append(opposite)
		bridge_segments.append(k)
		var mid := dir * (near + far) * 0.5
		terrain.append(TerrainKit.box(Vector3(mid.x, -AUX_DROP - BRIDGE_THICKNESS * 0.5, mid.y),
			Vector3(detail.fork("bridge %d" % j).range_float(BRIDGE_WIDTH.x, BRIDGE_WIDTH.y), BRIDGE_THICKNESS, far - near),
			atan2(dir.x, dir.y), GenTopologyStage.STRUCTURE_SURFACE, "structure"))
	var feet: Array = []
	var plateau_target := clampi(roundi(diameter / 60.0 * choice.range_float(0.0, 2.0)), 0, 3)
	var plateau_base := choice.range_float(0.0, TAU)
	for j in plateau_target:
		var r := detail.fork("ring plateau %d" % j)
		if not ctx.work(4):
			return "work budget exhausted"
		var foot: Variant = _ring_plateau(terrain, r, plateau_base + TAU * j / maxf(plateau_target, 1) + r.range_float(-0.2, 0.2),
			inner_r, outer_r, bridge_segments, surface)
		if foot != null:
			feet.append(foot)
	var points: Array = []
	for k in 8:
		var a := TAU * k / 8.0
		var seg := floori(a / (TAU / n)) % n
		var mid_radius := (inner_r[seg] + outer_r[seg]) * 0.5
		points.append(TerrainKit.qv(Vector3(cos(a) * mid_radius, 0.0, sin(a) * mid_radius)))
	if island > 0.0:
		points.append(Vector3.ZERO)
	(ctx.definition["topology"] as Dictionary).merge({"segments": n, "ring_width": TerrainKit.q(width), "void": TerrainKit.q(void_radius), "island": TerrainKit.q(island),
		"bridges": bridge_count, "plateaus": feet.size(), "ramp_feet": feet})
	ctx.definition["main_area"] = {"points": points, "radius": TerrainKit.q(width * 0.5)}
	return ""


## A star-shaped outline around the origin: `count` points at equal angles, radius from the shape
## (round, oval with x scaled by `aspect`, squarish superellipse) times (1 + roughness × smooth noise).
static func outline(r: GenRandom, radius: float, count: int, roughness: float, shape: String, aspect: float) -> Array:
	var terms := _noise_terms(r)
	var points: Array = []
	for k in count:
		var a := TAU * k / count
		var base := 1.0
		if shape == "squarish":
			base = 1.0 / pow(pow(absf(cos(a)), 4.0) + pow(absf(sin(a)), 4.0), 0.25) / pow(2.0, 0.25) * 1.08
		var rad := radius * base * (1.0 + roughness * _noise(terms, a))
		points.append(Vector2(cos(a) * rad * aspect, sin(a) * rad))
	return points


## A radius every point of the floor polygon's interior reaches from the origin (conservative).
static func inner_radius(points: Array) -> float:
	var lowest := INF
	for p: Vector2 in points:
		lowest = minf(lowest, p.length())
	return lowest * cos(PI / points.size()) * 0.99


## A uniformly distributed point in the disc of radius `limit` (none if limit <= 0).
static func disc_point(r: GenRandom, limit: float) -> Vector2:
	var radius := maxf(limit, 0.0) * sqrt(r.next_float())
	var a := r.range_float(0.0, TAU)
	return Vector2(cos(a), sin(a)) * radius


## The ring without points closer than `min_edge` to their predecessor (closing edge included):
## clipping can leave nearly coincident corners, which a prism refuses as a degenerate edge.
static func clean_ring(points: Array, min_edge: float) -> Array:
	var out: Array = []
	for p: Vector2 in points:
		if out.is_empty() or p.distance_to(out[-1]) >= min_edge:
			out.append(p)
	while out.size() > 3 and (out[0] as Vector2).distance_to(out[-1]) < min_edge:
		out.pop_back()
	return out


## True if a circle at `centre` with `radius` keeps `gap` from every occupied circle.
static func free_spot(occupied: Array, centre: Vector2, radius: float, gap: float) -> bool:
	for o: Array in occupied:
		if centre.distance_to(o[0]) < radius + float(o[1]) + gap:
			return false
	return true


## A straight ramp (wedge) whose top edge meets the wall at `edge_point` facing `outward`,
## climbing `rise` from a floor at `floor_y`. Returns the ramp foot (arena x, z).
static func ramp(terrain: Array, edge_point: Vector2, outward: Vector2, rise: float, floor_y: float, width: float, surface: String) -> Vector2:
	var run := rise / tan(deg_to_rad(RAMP_SLOPE_DEG))
	var centre := edge_point + outward * (run * 0.5 - RAMP_OVERLAP)
	terrain.append(TerrainKit.wedge(Vector3(centre.x, floor_y + rise * 0.5, centre.y), Vector3(width, rise, run), atan2(-outward.x, -outward.y),
		surface, "path"))
	return edge_point + outward * (run - RAMP_OVERLAP)


static func ramp_run(rise: float) -> float:
	return rise / tan(deg_to_rad(RAMP_SLOPE_DEG))


static func _mound(ctx: GenContext, r: GenRandom, terrain: Array, safe: float, occupied: Array, surface: String) -> bool:
	var mound_radius := r.range_float(MOUND_RADIUS.x, MOUND_RADIUS.y)
	var peak := r.range_float(MOUND_HEIGHT.x, MOUND_HEIGHT.y)
	var reach := mound_radius * sqrt(2.0)
	for attempt in MAX_TRIES:
		if not ctx.work():
			return false
		var centre := disc_point(r, safe - reach - 1.0)
		if safe - reach - 1.0 <= 0.0 or not free_spot(occupied, centre, reach, 2.0):
			continue
		var cells := ceili(2.0 * mound_radius / MOUND_CELL)
		var cell := 2.0 * mound_radius / cells
		var heights := PackedFloat64Array()
		for j in cells + 1:
			for i in cells + 1:
				var d := Vector2(-mound_radius + i * cell, -mound_radius + j * cell).length() / mound_radius
				var bump := cos(PI * 0.5 * minf(d, 1.0))
				heights.append(peak * bump * bump - MOUND_SINK)
		terrain.append(TerrainKit.heightfield(Vector3(centre.x, 0.0, centre.y), cells, cells, cell, heights, -EMBED * 2.0, 0.0, surface, "ground"))
		occupied.append([centre, reach])
		return true
	return false


static func _open_plateau(ctx: GenContext, r: GenRandom, terrain: Array, safe: float, occupied: Array, surface: String) -> Variant:
	var sides := 6 if r.chance(0.5) else 8
	var apothem := r.range_float(PLATEAU_APOTHEM.x, PLATEAU_APOTHEM.y)
	var top := r.range_float(PLATEAU_HEIGHT.x, PLATEAU_HEIGHT.y)
	var rotation := r.range_float(0.0, TAU)
	var side := r.range_int(0, sides - 1)
	var reach := apothem / cos(PI / sides) + ramp_run(top) + 1.0
	for attempt in MAX_TRIES:
		if not ctx.work():
			return null
		var centre := disc_point(r, safe - reach - FOOT_MARGIN)
		if safe - reach - FOOT_MARGIN <= 0.0 or not free_spot(occupied, centre, reach, 2.0):
			continue
		occupied.append([centre, reach])
		var foot := plateau(terrain, centre, sides, apothem, rotation, top, 0.0, side, surface)
		return TerrainKit.qv(Vector3(foot.x, 0.0, foot.y))
	return null


## A regular-polygon plateau (`sides`, `apothem`, rotated by `rotation`) rising to `top` from a
## floor at `floor_y`, with a ramp leaving side `ramp_side`. Returns the ramp foot.
static func plateau(terrain: Array, centre: Vector2, sides: int, apothem: float, rotation: float, top: float, floor_y: float, ramp_side: int,
		surface: String) -> Vector2:
	var circum := apothem / cos(PI / sides)
	var points: Array = []
	for k in sides:
		var a := rotation + TAU * k / sides
		points.append(Vector2(cos(a), sin(a)) * circum)
	terrain.append(TerrainKit.prism(Vector3(centre.x, 0.0, centre.y), points, floor_y - EMBED, top, 0.0, surface, "rock"))
	var beta := rotation + TAU * (ramp_side + 0.5) / sides
	var dir := Vector2(cos(beta), sin(beta))
	var width := minf(RAMP_WIDTH, 2.0 * apothem * tan(PI / sides) - 0.2)
	return ramp(terrain, centre + dir * apothem, dir, top - floor_y, floor_y, width, surface)


## A terrace: `star` (around the origin) cut by a straight edge facing the arena centre, raised to
## `top` at `centre`, with a ramp from that edge down to the main floor. Null if it does not fit.
static func _terrace(terrain: Array, floor_ring: PackedVector2Array, centre: Vector2, star: Array, terrace_radius: float, top: float,
		occupied: Array, surface: String) -> Variant:
	var inward := -centre.normalized()
	var cut := terrace_radius * TERRACE_CUT
	var run := ramp_run(top)
	var foot := centre + inward * (cut + run - RAMP_OVERLAP)
	var ramp_mid := centre + inward * (cut + run * 0.5)
	if not Geometry2D.is_point_in_polygon(foot, floor_ring) or _edge_distance(foot, floor_ring) < FOOT_MARGIN:
		return null
	if not free_spot(occupied, centre, terrace_radius, 1.5) or not free_spot(occupied, ramp_mid, run * 0.5 + RAMP_WIDTH * 0.5, 1.0):
		return null
	var side := Vector2(-inward.y, inward.x)
	var far := terrace_radius * 4.0
	var half := PackedVector2Array([inward * cut + side * far, inward * cut - side * far, -inward * far - side * far, -inward * far + side * far])
	var clipped := Geometry2D.intersect_polygons(PackedVector2Array(star), half)
	if clipped.size() != 1 or clipped[0].size() < 3 or clipped[0].size() > TerrainKit.MAX_POLYGON_POINTS:
		return null
	# PBZ-084: corners the clip left nearly coincident are dropped (they made ~15 % of irregular
	# candidates fail the prism check and retry).
	var polygon := PackedVector2Array(clean_ring(Array(clipped[0]), MountainTopologies.MIN_EDGE))
	if polygon.size() < 3:
		return null
	var edge := 0.0
	for k in polygon.size():
		var a := polygon[k]
		var b := polygon[(k + 1) % polygon.size()]
		if absf(a.dot(inward) - cut) < 0.01 and absf(b.dot(inward) - cut) < 0.01:
			edge = maxf(edge, a.distance_to(b))
	var width := minf(RAMP_WIDTH, edge - 0.4)
	if width < MIN_RAMP_WIDTH:
		return null
	terrain.append(TerrainKit.prism(Vector3(centre.x, 0.0, centre.y), Array(polygon), top - FLOOR_THICKNESS, top, 0.0, surface, "rock"))
	var landed := ramp(terrain, centre + inward * cut, inward, top, 0.0, width, surface)
	occupied.append([centre, terrace_radius])
	occupied.append([ramp_mid, run * 0.5 + width * 0.5])
	return TerrainKit.qv(Vector3(landed.x, 0.0, landed.y))


## A raised plateau on the ring at angle `phi`, along the ring, with a ramp at one end.
static func _ring_plateau(terrain: Array, r: GenRandom, phi: float, inner_r: PackedFloat64Array, outer_r: PackedFloat64Array,
		bridge_segments: Array[int], surface: String) -> Variant:
	var n := inner_r.size()
	var seg := posmod(floori(phi / (TAU / n)), n)
	for b in bridge_segments:
		var gap := absi(b - seg)
		if mini(gap, n - gap) < 2:
			return null
	var length := r.range_float(RING_PLATEAU_LENGTH.x, RING_PLATEAU_LENGTH.y)
	var top := r.range_float(RING_PLATEAU_HEIGHT.x, RING_PLATEAU_HEIGHT.y)
	var radial := Vector2(cos(phi), sin(phi))
	var tangent := Vector2(-radial.y, radial.x)
	var rc := (_ring_radius(inner_r, phi) + _ring_radius(outer_r, phi)) * 0.5
	var local_width := minf(outer_r[seg] - inner_r[seg], outer_r[(seg + 1) % n] - inner_r[(seg + 1) % n])
	var across := local_width * RING_PLATEAU_WIDTH
	var centre := radial * rc
	var run := ramp_run(top)
	var foot := centre - tangent * (length * 0.5 + run)
	var corners := [centre + tangent * length * 0.5 + radial * across * 0.5, centre + tangent * length * 0.5 - radial * across * 0.5,
		centre - tangent * length * 0.5 + radial * across * 0.5, centre - tangent * length * 0.5 - radial * across * 0.5, foot]
	for p: Vector2 in corners:
		var a := atan2(p.y, p.x)
		if p.length() < _ring_radius(inner_r, a) + 0.5 or p.length() > _ring_radius(outer_r, a) - 0.5:
			return null
	terrain.append(TerrainKit.box(Vector3(centre.x, (top - EMBED) * 0.5, centre.y), Vector3(across, top + EMBED, length), atan2(tangent.x, tangent.y),
		surface, "rock"))
	var landed := ramp(terrain, centre - tangent * length * 0.5, -tangent, top, 0.0, minf(RAMP_WIDTH, across * 0.9), surface)
	return TerrainKit.qv(Vector3(landed.x, 0.0, landed.y))


## Ring radius (inner or outer) at angle `a`, linear between the segment ends; the straight chord
## between them lies up to 2 % of the radius inside, which the placement margins absorb.
static func _ring_radius(radii: PackedFloat64Array, a: float) -> float:
	var n := radii.size()
	var k := posmod(floori(posmod(a, TAU) / (TAU / n)), n)
	return lerpf(radii[k], radii[(k + 1) % n], posmod(a, TAU) / (TAU / n) - floorf(posmod(a, TAU) / (TAU / n)))


static func _edge_distance(p: Vector2, ring: PackedVector2Array) -> float:
	var best := INF
	for k in ring.size():
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, ring[k], ring[(k + 1) % ring.size()])))
	return best


## Three random sine terms (frequencies 2, 3 and 5) for a smooth periodic noise in [-1, 1].
static func _noise_terms(r: GenRandom) -> Array:
	var terms: Array = []
	var total := 0.0
	for frequency in [2.0, 3.0, 5.0]:
		var amplitude := r.range_float(0.2, 1.0)
		terms.append([frequency, amplitude, r.range_float(0.0, TAU)])
		total += amplitude
	for t: Array in terms:
		t[1] = float(t[1]) / total
	return terms


static func _noise(terms: Array, a: float) -> float:
	var value := 0.0
	for t: Array in terms:
		value += float(t[1]) * sin(float(t[0]) * a + float(t[2]))
	return value
