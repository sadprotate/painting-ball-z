class_name IslandTopologies
extends RefCounted
## PBZ-080 (PROCEDURAL_GENERATION.md §4.2 "Floating landmasses" and §9, GEN-06, GEN-11;
## generation.md "Topologies"): floating islands over the void. A main island at the centre (the
## main fight area, top at y = 0) and satellites around it at varied heights, each a rough top slab
## over a tapered rock underside (stacked, shrinking layers).
##   - Bridges (basic movement): a spanning tree over the islands, shortest gaps first, never
##     crossing or brushing another bridge and never passing over another island; each bridge is a
##     flat deck at the lower island's height with, when the heights differ, a straight ramp on the
##     deck up to the higher island. Heights are drawn along the tree within what each gap allows
##     (ramp slope plus a landing), so every bridge is walkable. A few extra loop bridges add
##     alternative routes. Islands the tree cannot reach are left out; fewer than two islands
##     rejects the candidate.
##   - Optional parkour (GEN-11): stepping-stone routes across gaps between unbridged islands, and
##     small motes reachable only by stones (later loot spots). Stones are calibrated to the
##     default jump (edge gaps up to STONE_GAP.y, steps up to STONE_MAX_STEP); the reachability
##     validation (PBZ-086) tags them with the arena's actual gravity and movement.
## Shape parameters below are generator design constants: changing one changes what a seed builds.

const ISLAND_POINTS := 24
const ISLAND_ROUGHNESS := Vector2(0.05, 0.12)
const ISLAND_OVAL_CHANCE := 0.35
const ISLAND_OVAL_ASPECT := Vector2(0.7, 0.9)
const ISLAND_THICKNESS := 2.5
## Tapered underside: outline scale and depth (× island radius, at least UNDERSIDE_MIN_DEPTH) of
## each layer below the top slab; each layer reaches EMBED into the one above.
const UNDERSIDE_SCALES: Array[float] = [0.72, 0.42, 0.16]
const UNDERSIDE_DEPTHS: Array[float] = [0.3, 0.3, 0.35]
const UNDERSIDE_MIN_DEPTH := 1.0
## Main island radius (× diameter, at least MAIN_MIN_RADIUS).
const MAIN_RADIUS := Vector2(0.16, 0.22)
const MAIN_MIN_RADIUS := 5.5
const SATELLITE_RADIUS := Vector2(0.07, 0.13)
const SATELLITE_RADIUS_LIMITS := Vector2(3.5, 16.0)
const SATELLITES_PER_40M := Vector2(1.2, 2.0)
const SATELLITE_COUNT := Vector2i(2, 11)
## Angular jitter of a satellite around its even slot (fraction of a slot).
const SATELLITE_JITTER := 0.2
## Distance of a satellite's far edge from the centre (× arena radius) when the main island leaves room.
const SATELLITE_REACH := Vector2(0.85, 1.0)
## Smallest edge-to-edge gap between islands (no seams: a real gap).
const ISLAND_GAP := 2.5
## Added to computed minimum distances so float rounding never rejects an exact fit.
const PLACEMENT_SLACK := 0.05
## Height spread of island tops around the main island (± diameter × HEIGHT_SPREAD, limited).
const HEIGHT_SPREAD := 0.06
const HEIGHT_LIMITS := Vector2(2.5, 9.0)
const BRIDGE_WIDTH := Vector2(2.0, 4.0)
const BRIDGE_MAX_LENGTH := 40.0
const BRIDGE_MAX_RISE := 6.0
## Flat deck left between the lower island and a bridge ramp's foot.
const BRIDGE_LANDING := 1.5
const BRIDGE_CLEARANCE := 1.0
## Height differences up to this are a step onto the higher island (below the controller's step height), not a ramp.
const FLAT_BRIDGE_RISE := 0.25
const ROUTES := Vector2i(0, 3)
const ROUTE_LENGTH := Vector2(6.0, 30.0)
const STONE_POINTS := 8
const STONE_ROUGHNESS := 0.12
const STONE_RADIUS := Vector2(1.0, 1.8)
const STONE_THICKNESS := 1.0
## Edge gap between stones: a route aims for a gap in STONE_GAP and never goes below STONE_MIN_GAP.
const STONE_GAP := Vector2(1.8, 3.2)
const STONE_MIN_GAP := 1.0
const STONE_MAX_STEP := 0.9
const STONE_SIDE_JITTER := 0.5
const STONE_HEIGHT_JITTER := 0.35
const STONE_CLEARANCE := 1.0
const MOTES_MAX := 2
const MOTE_MIN_DIAMETER := 50.0
const MOTE_POINTS := 12
const MOTE_RADIUS := Vector2(2.5, 4.0)
const MOTE_THICKNESS := 1.5
const MOTE_RISE := Vector2(1.5, 4.0)
const MOTE_REACH := 0.95
const MOTE_CLEARANCE := 4.0


static func islands(ctx: GenContext, diameter: float, surface: String) -> String:
	var choice := ctx.rng("topology")
	var detail := ctx.rng("terrain")
	var reach := diameter * 0.5
	var main := _island_shape(detail.fork("island 0"), maxf(MAIN_MIN_RADIUS, diameter * choice.range_float(MAIN_RADIUS.x, MAIN_RADIUS.y)), ISLAND_POINTS)
	main["center"] = Vector2.ZERO
	var planned: Array = [main]
	var satellites := clampi(roundi(diameter / 40.0 * choice.range_float(SATELLITES_PER_40M.x, SATELLITES_PER_40M.y)), SATELLITE_COUNT.x, SATELLITE_COUNT.y)
	var base_angle := choice.range_float(0.0, TAU)
	var main_extent: float = main["max"]
	for k in satellites:
		var r := detail.fork("island %d" % (k + 1))
		var island := _island_shape(r, clampf(diameter * r.range_float(SATELLITE_RADIUS.x, SATELLITE_RADIUS.y), SATELLITE_RADIUS_LIMITS.x,
			SATELLITE_RADIUS_LIMITS.y), ISLAND_POINTS)
		var extent: float = island["max"]
		for attempt in FlatTopologies.MAX_TRIES:
			if not ctx.work():
				return "work budget exhausted"
			var angle := base_angle + TAU * (k + r.range_float(-SATELLITE_JITTER, SATELLITE_JITTER)) / satellites
			var distance := maxf(reach * r.range_float(SATELLITE_REACH.x, SATELLITE_REACH.y) - extent, main_extent + ISLAND_GAP + extent + PLACEMENT_SLACK)
			var centre := Vector2(cos(angle), sin(angle)) * distance
			if _clear_of(planned, centre, extent, ISLAND_GAP):
				island["center"] = centre
				planned.append(island)
				break
	# Candidate links between islands: [gap, i, j, edge point on i, edge point on j], shortest first.
	var n := planned.size()
	var links: Array = []
	for i in n:
		for j in range(i + 1, n):
			if not ctx.work():
				return "work budget exhausted"
			var link := _link(planned[i], planned[j])
			if float(link[0]) <= BRIDGE_MAX_LENGTH and _corridor_clear(planned, [i, j], link[1], link[2], BRIDGE_WIDTH.y * 0.5 + BRIDGE_CLEARANCE):
				links.append([link[0], i, j, link[1], link[2]])
	links = GenOrder.stable_sorted(links, func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	# Spanning tree (Kruskal); the main island's component is kept.
	var group: Array[int] = []
	for i in n:
		group.append(i)
	var bridges: Array = []
	for link: Array in links:
		var gi := _root(group, int(link[1]))
		var gj := _root(group, int(link[2]))
		if gi == gj or not _bridge_clear(bridges, link):
			continue
		group[gi] = gj
		bridges.append(link)
	var keep: Array[int] = []
	var index_of := {}
	for i in n:
		if _root(group, i) == _root(group, 0):
			index_of[i] = keep.size()
			keep.append(i)
	if keep.size() < 2:
		return "no bridgeable islands"
	bridges = bridges.filter(func(link: Array) -> bool: return index_of.has(int(link[1])))
	# Heights along the tree, each within what its bridge's gap allows.
	var spread := clampf(diameter * HEIGHT_SPREAD, HEIGHT_LIMITS.x, HEIGHT_LIMITS.y)
	var tops := {0: 0.0}
	var frontier: Array[int] = [0]
	while not frontier.is_empty():
		var p: int = frontier.pop_front()
		for link: Array in bridges:
			var other := int(link[2]) if int(link[1]) == p else (int(link[1]) if int(link[2]) == p else -1)
			if other < 0 or tops.has(other):
				continue
			var rise := max_rise(float(link[0]))
			tops[other] = TerrainKit.q(clampf(float(tops[p]) + detail.fork("height %d" % other).range_float(-rise, rise), -spread, spread))
			frontier.append(other)
	# Loop bridges: alternative routes between islands whose heights the gap allows.
	var loop_target := choice.range_int(0, keep.size() >> 2)
	var loops := 0
	for link: Array in links:
		if loops >= loop_target:
			break
		var i := int(link[1])
		var j := int(link[2])
		if not index_of.has(i) or not index_of.has(j) or bridges.has(link):
			continue
		if absf(float(tops[i]) - float(tops[j])) > max_rise(float(link[0])) or not _bridge_clear(bridges, link):
			continue
		bridges.append(link)
		loops += 1
	var terrain: Array = ctx.definition["terrain"]
	var built: Array = []
	var island_records: Array = []
	for i in keep:
		var island: Dictionary = planned[i]
		var top := float(tops[i])
		_emit(terrain, island, top, ISLAND_THICKNESS, UNDERSIDE_SCALES.size(), surface, "ground")
		built.append(island)
		var c: Vector2 = island["center"]
		island_records.append({"center": TerrainKit.qv(Vector3(c.x, top, c.y)), "radius": TerrainKit.q(float(island["inner"]))})
	var bridge_records: Array = []
	var feet: Array = []
	var corridors: Array = []  # [a, b, half width]: bridges and stone routes, kept clear of each other
	for link: Array in bridges:
		var i := int(link[1])
		var j := int(link[2])
		var width := detail.fork("bridge %d %d" % [i, j]).range_float(BRIDGE_WIDTH.x, BRIDGE_WIDTH.y)
		var record := _bridge(terrain, link[3], float(tops[i]), link[4], float(tops[j]), width)
		if record.has("foot"):
			feet.append(record["foot"])
			record.erase("foot")
		record.merge({"from": index_of[i], "to": index_of[j]})
		bridge_records.append(record)
		corridors.append([link[3], link[4], BRIDGE_WIDTH.y * 0.5])
	# Stepping-stone routes between unbridged islands.
	var routes: Array = []
	var options: Array = []
	for link: Array in links:
		if index_of.has(int(link[1])) and index_of.has(int(link[2])) and not bridges.has(link) and float(link[0]) >= ROUTE_LENGTH.x and float(link[0]) <= ROUTE_LENGTH.y:
			options.append(link)
	choice.shuffle(options)
	var route_target := choice.range_int(ROUTES.x, ROUTES.y)
	for link: Array in options:
		if routes.size() >= route_target:
			break
		if not ctx.work():
			return "work budget exhausted"
		var i := int(link[1])
		var j := int(link[2])
		var half := STONE_RADIUS.y + STONE_SIDE_JITTER
		if not _corridor_clear(planned, [i, j], link[3], link[4], half + STONE_CLEARANCE) or not _corridors_clear(corridors, link[3], link[4], half + STONE_CLEARANCE):
			continue
		var r := detail.fork("route %d %d" % [i, j])
		var stones: Array = stone_route(r, link[3], float(tops[i]), link[4], float(tops[j]))
		if stones.is_empty():
			continue
		routes.append({"from": index_of[i], "to": index_of[j], "mote": -1, "stones": _emit_stones(terrain, r, stones, surface)})
		corridors.append([link[3], link[4], half])
	# Motes: small islands reachable only by stones from the nearest island.
	var mote_records: Array = []
	var mote_target := choice.range_int(0, MOTES_MAX) if diameter >= MOTE_MIN_DIAMETER else 0
	for m in mote_target:
		var r := detail.fork("mote %d" % m)
		var mote := _island_shape(r.fork("shape"), r.range_float(MOTE_RADIUS.x, MOTE_RADIUS.y), MOTE_POINTS)
		var extent: float = mote["max"]
		for attempt in FlatTopologies.MAX_TRIES:
			if not ctx.work():
				return "work budget exhausted"
			var centre := FlatTopologies.disc_point(r, reach * MOTE_REACH)
			if not _clear_of(built, centre, extent, MOTE_CLEARANCE) or not _corridors_clear(corridors, centre, centre, extent + STONE_CLEARANCE):
				continue
			mote["center"] = centre
			var placed := false
			var nearest: Array = []
			for k in keep.size():
				var link := _link(built[k], mote)
				nearest.append([link[0], k, link[1], link[2]])
			nearest = GenOrder.stable_sorted(nearest, func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
			for candidate: Array in nearest:
				var gap := float(candidate[0])
				var k := int(candidate[1])
				if gap < ROUTE_LENGTH.x or gap > ROUTE_LENGTH.y:
					continue
				var half := STONE_RADIUS.y + STONE_SIDE_JITTER
				if not _corridor_clear(built, [k], candidate[2], candidate[3], half + STONE_CLEARANCE) \
						or not _corridors_clear(corridors, candidate[2], candidate[3], half + STONE_CLEARANCE):
					continue
				var top := TerrainKit.q(float(tops[keep[k]]) + r.range_float(MOTE_RISE.x, MOTE_RISE.y))
				var stones: Array = stone_route(r.fork("stones"), candidate[2], float(tops[keep[k]]), candidate[3], top)
				if stones.is_empty():
					break
				_emit(terrain, mote, top, MOTE_THICKNESS, UNDERSIDE_SCALES.size(), surface, "ground")
				mote_records.append({"center": TerrainKit.qv(Vector3(centre.x, top, centre.y)), "radius": TerrainKit.q(float(mote["inner"]))})
				routes.append({"from": k, "to": -1, "mote": mote_records.size() - 1, "stones": _emit_stones(terrain, r.fork("stones"), stones, surface)})
				corridors.append([candidate[2], candidate[3], half])
				corridors.append([centre, centre, extent])
				built.append(mote)
				placed = true
				break
			if placed:
				break
	(ctx.definition["topology"] as Dictionary).merge({"islands": island_records, "bridges": bridge_records, "loops": loops, "routes": routes,
		"motes": mote_records, "height_spread": TerrainKit.q(spread), "ramp_feet": feet})
	ctx.definition["main_area"] = {"points": [Vector3.ZERO], "radius": TerrainKit.q(float(main["inner"]) * 0.5)}
	return ""


## Largest height difference a bridge over `gap` can climb: its ramp (at the shared ramp slope,
## from the deck AUX_DROP below the lower island) must leave BRIDGE_LANDING of flat deck.
static func max_rise(gap: float) -> float:
	return clampf((gap - BRIDGE_LANDING) * tan(deg_to_rad(FlatTopologies.RAMP_SLOPE_DEG)) - FlatTopologies.AUX_DROP, 0.0, BRIDGE_MAX_RISE)


## Stepping stones from the edge `from` (island top `from_top`) to the edge `to` (top `to_top`):
## [centre, top, radius] per stone, evenly spaced with edge gaps in [STONE_MIN_GAP, STONE_GAP.y],
## every step (including onto and off the islands) at most STONE_MAX_STEP. Empty if impossible.
static func stone_route(r: GenRandom, from: Vector2, from_top: float, to: Vector2, to_top: float) -> Array:
	var length := from.distance_to(to)
	var dir := (to - from).normalized()
	var side := Vector2(-dir.y, dir.x)
	var radius := r.range_float(STONE_RADIUS.x, STONE_RADIUS.y)
	var target := r.range_float(STONE_GAP.x, STONE_GAP.y)
	var count := maxi(1, ceili((length - target) / (2.0 * radius + target)))
	var gap := (length - 2.0 * radius * count) / (count + 1)
	var step := absf(to_top - from_top) / (count + 1)
	if gap < STONE_MIN_GAP or step > STONE_MAX_STEP:
		return []
	var jitter := minf(STONE_HEIGHT_JITTER, (STONE_MAX_STEP - step) * 0.5)
	var stones: Array = []
	for t in count:
		var along := gap * (t + 1) + radius * (2 * t + 1)
		var top := lerpf(from_top, to_top, (t + 1.0) / (count + 1)) + r.range_float(-jitter, jitter)
		stones.append([from + dir * along + side * r.range_float(-STONE_SIDE_JITTER, STONE_SIDE_JITTER), TerrainKit.q(top), radius])
	return stones


## Builds the stones of a route and returns their records ({center (top), radius}).
static func _emit_stones(terrain: Array, r: GenRandom, stones: Array, surface: String) -> Array:
	var records: Array = []
	for t in stones.size():
		var stone: Array = stones[t]
		var shape := {"points": FlatTopologies.outline(r.fork("stone %d" % t), float(stone[2]), STONE_POINTS, STONE_ROUGHNESS, "round", 1.0),
			"center": stone[0], "radius": stone[2]}
		_emit(terrain, shape, float(stone[1]), STONE_THICKNESS, 2, surface, "rock")
		var c: Vector2 = stone[0]
		records.append({"center": TerrainKit.qv(Vector3(c.x, float(stone[1]), c.y)), "radius": TerrainKit.q(float(stone[2]))})
	return records


## An island shape around the origin: a rough round or oval outline turned by a random angle.
## {points, max (largest point distance), inner (conservative inner radius), radius}.
static func _island_shape(r: GenRandom, radius: float, count: int) -> Dictionary:
	var oval := r.chance(ISLAND_OVAL_CHANCE)
	var aspect := r.range_float(ISLAND_OVAL_ASPECT.x, ISLAND_OVAL_ASPECT.y) if oval else 1.0
	var turn := r.range_float(0.0, TAU)
	var roughness := r.range_float(ISLAND_ROUGHNESS.x, ISLAND_ROUGHNESS.y)
	var points: Array = []
	var largest := 0.0
	for p: Vector2 in FlatTopologies.outline(r.fork("outline"), radius, count, roughness, "round", aspect):
		var turned := p.rotated(turn)
		points.append(turned)
		largest = maxf(largest, turned.length())
	return {"points": points, "max": largest, "inner": FlatTopologies.inner_radius(points), "radius": radius}


## A top slab (`thickness` below `top`) and `layers` tapered underside layers of `shape` at its centre.
static func _emit(terrain: Array, shape: Dictionary, top: float, thickness: float, layers: int, surface: String, material: String) -> void:
	var c: Vector2 = shape["center"]
	var pos := Vector3(c.x, 0.0, c.y)
	var points: Array = shape["points"]
	terrain.append(TerrainKit.prism(pos, points, top - thickness, top, 0.0, surface, material))
	var upper := top - thickness
	for k in layers:
		var depth := maxf(UNDERSIDE_MIN_DEPTH, float(shape["radius"]) * UNDERSIDE_DEPTHS[k])
		var scaled: Array = []
		for p: Vector2 in points:
			scaled.append(p * UNDERSIDE_SCALES[k])
		terrain.append(TerrainKit.prism(pos, scaled, upper - depth, upper + FlatTopologies.EMBED, 0.0, surface, "rock"))
		upper -= depth


## A bridge between the edge point `a` (island top `top_a`) and `b` (`top_b`): a flat deck at the
## lower island's height and, past FLAT_BRIDGE_RISE, a ramp on the deck up to the higher island.
## Record: {low (deck start), high (top of the far end), width[, foot]}.
static func _bridge(terrain: Array, a: Vector2, top_a: float, b: Vector2, top_b: float, width: float) -> Dictionary:
	var low_end := a if top_a <= top_b else b
	var high_end := b if top_a <= top_b else a
	var low := minf(top_a, top_b)
	var high := maxf(top_a, top_b)
	var dir := (high_end - low_end).normalized()
	var deck := low - FlatTopologies.AUX_DROP
	var sloped := high - low > FLAT_BRIDGE_RISE
	var start := low_end - dir * FlatTopologies.BRIDGE_OVERLAP
	var end := high_end + dir * (FlatTopologies.RAMP_OVERLAP if sloped else FlatTopologies.BRIDGE_OVERLAP)
	var mid := (start + end) * 0.5
	terrain.append(TerrainKit.box(Vector3(mid.x, deck - FlatTopologies.BRIDGE_THICKNESS * 0.5, mid.y),
		Vector3(width, FlatTopologies.BRIDGE_THICKNESS, start.distance_to(end)), atan2(dir.x, dir.y), GenTopologyStage.STRUCTURE_SURFACE, "structure"))
	var record := {"low": TerrainKit.qv(Vector3(low_end.x, deck, low_end.y)), "high": TerrainKit.qv(Vector3(high_end.x, high, high_end.y)),
		"width": TerrainKit.q(width)}
	if sloped:
		var foot := FlatTopologies.ramp(terrain, high_end, -dir, high - deck, deck, width, GenTopologyStage.STRUCTURE_SURFACE)
		record["foot"] = TerrainKit.qv(Vector3(foot.x, deck, foot.y))
	return record


## [edge gap, edge point on x, edge point on y] along the line between two island centres.
static func _link(x: Dictionary, y: Dictionary) -> Array:
	var cx: Vector2 = x["center"]
	var cy: Vector2 = y["center"]
	var dir := (cy - cx).normalized()
	var a := cx + dir * _boundary(x["points"], dir)
	var b := cy - dir * _boundary(y["points"], -dir)
	return [maxf((b - a).dot(dir), 0.0), a, b]


## Distance from the origin to the star-shaped outline `points` along the unit direction `dir`.
static func _boundary(points: Array, dir: Vector2) -> float:
	var far := dir * 10000.0
	var best := 0.0
	for k in points.size():
		var hit: Variant = Geometry2D.segment_intersects_segment(Vector2.ZERO, far, points[k], points[(k + 1) % points.size()])
		if hit != null:
			best = maxf(best, (hit as Vector2).length())
	return best


## True if a circle at `centre` with `extent` keeps `gap` from every island (by its largest radius).
static func _clear_of(shapes: Array, centre: Vector2, extent: float, gap: float) -> bool:
	for shape: Dictionary in shapes:
		if centre.distance_to(shape["center"]) < extent + float(shape["max"]) + gap:
			return false
	return true


## True if the segment a–b keeps `half` from every island except the indices in `skip`.
static func _corridor_clear(shapes: Array, skip: Array, a: Vector2, b: Vector2, half: float) -> bool:
	for k in shapes.size():
		if k in skip:
			continue
		var c: Vector2 = shapes[k]["center"]
		if c.distance_to(Geometry2D.get_closest_point_to_segment(c, a, b)) < float(shapes[k]["max"]) + half:
			return false
	return true


## True if the segment a–b (a point when a == b) keeps `half` plus each corridor's half width from every corridor.
static func _corridors_clear(corridors: Array, a: Vector2, b: Vector2, half: float) -> bool:
	for corridor: Array in corridors:
		if segment_distance(a, b, corridor[0], corridor[1]) < half + float(corridor[2]):
			return false
	return true


## True if a new bridge link keeps clear of every accepted bridge (crossing, touching or brushing).
static func _bridge_clear(bridges: Array, link: Array) -> bool:
	for other: Array in bridges:
		if segment_distance(link[3], link[4], other[3], other[4]) < BRIDGE_WIDTH.y + BRIDGE_CLEARANCE:
			return false
	return true


## Shortest distance between the segments a–b and c–d (either may be a point).
static func segment_distance(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if a != b and c != d and Geometry2D.segment_intersects_segment(a, b, c, d) != null:
		return 0.0
	return minf(minf(c.distance_to(Geometry2D.get_closest_point_to_segment(c, a, b)), d.distance_to(Geometry2D.get_closest_point_to_segment(d, a, b))),
		minf(a.distance_to(Geometry2D.get_closest_point_to_segment(a, c, d)), b.distance_to(Geometry2D.get_closest_point_to_segment(b, c, d))))


static func _root(group: Array[int], index: int) -> int:
	var at := index
	while group[at] != at:
		group[at] = group[group[at]]
		at = group[at]
	return at
