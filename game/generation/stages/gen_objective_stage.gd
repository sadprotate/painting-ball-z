class_name GenObjectiveStage
extends GenStage
## PBZ-105 (PROCEDURAL_GENERATION.md §3 step 6 and §10, GAME.md §10, BALANCE.md §9, GEN-12,
## OBJ-01; generation.md "Objective zones"): the arena's optional scoring zones (stream
## "objectives"), the last stage, on the finished arena. Writes `objectives` (ObjectiveKit).
##   - Mode: drawn from `objective_mode_weights` (none, single, sequential, multiple); a single
##     hill has one zone, a sequential hill `sequential_zone_count` locations active
##     `sequential_zone_seconds` each in turn, multiple hills `multiple_zone_count` zones at once.
##     Every draw (mode, count, each zone's elevated wish, the placement salt) comes first, so the
##     stream's use does not depend on the terrain. "none" is a combat-only arena: zones are never
##     mandatory and never decide a round alone (combat scoring applies everywhere).
##   - Ground: the reach model of the finished arena (the routes model when it has portals, else
##     the reach stage's): any usable layer of a region with a route there and back (tag below
##     NONE) that is escapable (no trap). Sites lie on a lattice (SITE_STRIDE cells, wider on huge
##     arenas: at most about MAX_SITES), with their free radius: the room clear of lava
##     (LAVA_GAP), of every feature's reach (FEATURE_GAP; platforms and bridges along their whole
##     path) and of every spawn slot (SPAWN_CLEARANCE: no zone over a spawn or its refill station).
##   - Radius: `hill_radius` plus `hill_radius_per_player` per player beyond two; where the zones
##     do not all fit, smaller radii in RADIUS_STEP steps down to `hill_min_radius` (every zone of
##     an arena has the same radius); the radius placing the most zones wins, the largest first.
##   - Cover: the disc must be standable ground for at least MIN_COVER of its cells: a usable layer
##     of the site's own walking component within STAND_RISE of the site's height (cover and small
##     gaps inside are fine). The zone's cylinder spans the standable ground from ZONE_DEPTH below
##     its lowest to ZONE_HEIGHT above its highest point, cut at the lowest ceiling over it (never
##     below MIN_TOP above the highest ground): no zone inside geometry or outside usable space.
##   - Choice: zone 0 is a random site of the main area when one fits (the main fight; the main
##     area first at every preference below), later
##     zones random sites at least SPREAD_SHARE of the arena's width from the earlier ones where
##     possible (farther is not better beyond that), always 2 × radius + ZONE_GAP apart. A zone
##     wishing to be elevated (`elevated_hill_chance`) takes a site raised above its surroundings
##     (ELEVATED_RISE below it on at least ELEVATED_SHARE of a ring ELEVATED_SPAN beyond the
##     zone, or the void) when one fits; the others prefer ground with a basic route there and back
##     (walk or baseline tags); difficult zones remain possible where nothing else fits.
##   - Geometry that fits fewer zones than drawn keeps the zones placed: a sequential or multiple
##     draw with one zone becomes a single hill, with none a combat-only arena (noted). Never a
##     rejection: objectives are optional.

## Site lattice (cells) and the most sites one arena considers (a wider lattice on huge arenas).
const SITE_STRIDE := 4
const MAX_SITES := 3000
## Standable ground of a zone: within this height of its centre, at least this share of the disc.
const STAND_RISE := 1.5
const MIN_COVER := 0.6
## Scoring cylinder: below the lowest and above the highest standable ground (m).
const ZONE_DEPTH := 0.5
const ZONE_HEIGHT := 3.0
const MIN_TOP := 1.9
## Radius steps where the zones do not fit (m).
const RADIUS_STEP := 0.5
## Clearances from the zone's edge (m).
const LAVA_GAP := 1.5
const FEATURE_GAP := 1.0
const SPAWN_CLEARANCE := 3.0
## Between the edges of two zones (m), and the spread later zones look for (share of the width).
const ZONE_GAP := 4.0
const SPREAD_SHARE := 0.3
## Elevated sites: the ground ELEVATED_RISE lower (or void) on ELEVATED_SHARE of ELEVATED_SAMPLES
## points ELEVATED_SPAN beyond the zone's largest radius.
const ELEVATED_RISE := 2.0
const ELEVATED_SPAN := 3.0
const ELEVATED_SAMPLES := 8
const ELEVATED_SHARE := 0.75
## Sites per zone whose cover check may fail before the zone gives up at that radius, and the
## best sites one pass over the lattice ranks for the cover check (bounded passes, no sorting).
const MAX_COVER_FAILS := 48
const TOP := 16
## Random score per site (m) among equally good sites.
const JITTER := 4.0

## Site flags.
const CENTRAL := 1
const EASY := 2
const ELEVATED := 4


func _init() -> void:
	stage_name = "objectives"


func run(ctx: GenContext) -> String:
	var weights: Variant = ctx.values.get("objective_mode_weights")
	var multiple: Variant = ctx.values.get("multiple_zone_count")  # [least, most]
	var sequence := int(ctx.values.get("sequential_zone_count", -1))
	var period := float(ctx.values.get("sequential_zone_seconds", -1.0))
	var base := float(ctx.values.get("hill_radius", -1.0))
	var per_player := float(ctx.values.get("hill_radius_per_player", -1.0))
	var smallest := float(ctx.values.get("hill_min_radius", -1.0))
	var elevated_chance := float(ctx.values.get("elevated_hill_chance", -1.0))
	if not (weights is PackedFloat64Array or weights is Array) or not multiple is Array or (multiple as Array).size() != 2 or sequence < 2 or period <= 0.0 \
			or base <= 0.0 or per_player < 0.0 or smallest <= 0.0 or smallest > base or elevated_chance < 0.0:
		return "objective configuration incomplete"
	var reach: GenReach = ctx.cache.get("routes", ctx.cache.get("reach"))
	if reach == null or not ctx.definition.get("spawns") is Array or not ctx.definition.get("bounds") is Dictionary:
		return "reach model or spawns missing"
	var r := ctx.rng("objectives")
	var mode := maxi(r.weighted_index(Array(weights)), BalanceIds.ObjectiveMode.NONE)
	var count := 0
	match mode:
		BalanceIds.ObjectiveMode.SINGLE:
			count = 1
		BalanceIds.ObjectiveMode.SEQUENTIAL:
			count = sequence
		BalanceIds.ObjectiveMode.MULTIPLE:
			count = r.range_int(int(multiple[0]), int(multiple[1]))
	count = clampi(count, 0, ObjectiveKit.MAX_ZONES)
	var wishes: Array[bool] = []
	for k in count:
		wishes.append(r.chance(elevated_chance))
	var salt := r.next_u32()
	if count == 0:
		ctx.definition["objectives"] = ObjectiveKit.none()
		ctx.note("objectives: none (combat only)")
		return ""
	var radii: Array[float] = []
	var radius := minf(base + per_player * maxi(ctx.descriptor.players - 2, 0), ObjectiveKit.MAX_RADIUS)
	while radius > smallest + 0.001:
		radii.append(radius)
		radius -= RADIUS_STEP
	radii.append(smallest)
	var sites := _sites(ctx, reach, radii[0])
	if sites.is_empty():
		return "work budget exhausted"
	var bounds_size: Vector3 = (ctx.definition["bounds"] as Dictionary).get("size", Vector3.ZERO)
	var spread := SPREAD_SHARE * maxf(bounds_size.x, bounds_size.z)
	var best: Array = []
	var best_radius := radii[0]
	for zone_radius in radii:
		var zones: Variant = _place(ctx, reach.grid, sites, zone_radius, wishes, salt, spread)
		if zones == null:
			return "work budget exhausted"
		if (zones as Array).size() > best.size():
			best = zones
			best_radius = zone_radius
		if best.size() == count:
			break
	var placed := mode
	if best.is_empty():
		placed = BalanceIds.ObjectiveMode.NONE
	elif best.size() == 1:
		placed = BalanceIds.ObjectiveMode.SINGLE
	var record := ObjectiveKit.none()
	record["mode"] = ObjectiveKit.MODES[placed]
	record["period"] = TerrainKit.q(period) if placed == BalanceIds.ObjectiveMode.SEQUENTIAL else 0.0
	record["zones"] = best
	ctx.definition["objectives"] = record
	var elevated := best.filter(func(z: Dictionary) -> bool: return z["elevated"]).size()
	var tags := ",".join(PackedStringArray(best.map(func(z: Dictionary) -> String: return str(z["tag"]))))
	ctx.note("objectives: %s%s, %d zones of %.1f m (%d elevated; %s), %d sites" % [record["mode"],
		"" if placed == mode else " (drawn %s)" % ObjectiveKit.MODES[mode], best.size(), best_radius, elevated, tags,
		(sites["layer"] as PackedInt32Array).size()])
	return ""


## The candidate sites: {layer, point, free, flags} (packed, lattice order); {} when the work
## budget ran out. Sites whose free radius is below the smallest radius are left out.
static func _sites(ctx: GenContext, reach: GenReach, largest: float) -> Dictionary:
	var grid := reach.grid
	var hazards: Array = ctx.definition.get("hazards", [])
	var features: Array = ctx.definition.get("features", [])
	var spawns: Array = ctx.definition["spawns"]
	var main: Dictionary = ctx.definition.get("main_area", {})
	var main_radius := float(main.get("radius", 0.0))
	var smallest := float(ctx.values.get("hill_min_radius", 0.0))
	var stride := maxi(SITE_STRIDE, ceili(sqrt(float(grid.nx * grid.nz) / MAX_SITES)))
	var layers := PackedInt32Array()
	var points := PackedVector3Array()
	var free := PackedFloat32Array()
	var flags := PackedByteArray()
	var tags := PackedByteArray()
	for iz in range(stride / 2, grid.nz, stride):
		if not ctx.work(grid.nx / stride + 1):
			return {}
		for ix in range(stride / 2, grid.nx, stride):
			var i := iz * grid.nx + ix
			for layer in range(grid.cell_start[i], grid.cell_start[i + 1]):
				if grid.usable[layer] == 0:
					continue
				var region := reach.region_of_layer(layer)
				if region < 0:
					continue
				var tag := reach.tag(region)
				if tag == GenReach.NONE or not reach.escapable(region):
					continue
				var c := grid.center(i)
				var room := _free_radius(c, hazards, features, spawns, largest + 1.0)
				if room < smallest:
					continue
				var flag := EASY if tag <= GenReach.BASELINE else 0
				if _main_distance(c, main) <= main_radius:
					flag |= CENTRAL
				if _elevated(grid, layer, largest + ELEVATED_SPAN):
					flag |= ELEVATED
				layers.append(layer)
				points.append(grid.point(layer))
				free.append(room)
				flags.append(flag)
				tags.append(tag)
	return {"layer": layers, "point": points, "free": free, "flags": flags, "tag": tags}


## The zones placed at `radius` (as many of `wishes` as fit, in order), or null when the work
## budget ran out.
static func _place(ctx: GenContext, grid: GenWalkGrid, sites: Dictionary, radius: float, wishes: Array[bool], salt: int, spread: float) -> Variant:
	var layers: PackedInt32Array = sites["layer"]
	var points: PackedVector3Array = sites["point"]
	var flags: PackedByteArray = sites["flags"]
	var n := layers.size()
	var nearest := PackedFloat32Array()
	nearest.resize(n)
	nearest.fill(INF)
	var failed := PackedByteArray()
	failed.resize(n)
	var spacing := 2.0 * radius + ZONE_GAP
	var zones: Array = []
	for k in wishes.size():
		# Preference tiers (flag masks a site must all have): the wish, then easier fallbacks; zone 0
		# keeps to the main area through every fallback before leaving it.
		var wish := ELEVATED if wishes[k] else EASY
		var tiers: Array[int] = []
		for mask: int in ([wish | CENTRAL, wish, EASY | CENTRAL, EASY, CENTRAL, 0] if k == 0 else [wish, EASY, 0]):
			if mask not in tiers:
				tiers.append(mask)
		var fails := 0
		var found := -1
		var cover := {}
		for mask in tiers:
			while found < 0 and fails < MAX_COVER_FAILS:
				if not ctx.work(n):
					return null
				var ranked := _ranked(sites, failed, nearest, mask, radius, spacing, salt, k, spread)
				if ranked.is_empty():
					break
				for pick in ranked:
					if not ctx.work(ceili(PI * radius * radius / (GenWalkGrid.CELL * GenWalkGrid.CELL))):
						return null
					cover = _cover(grid, layers[pick], radius)
					if not cover.is_empty():
						found = pick
						break
					failed[pick] = 1
					fails += 1
					if fails >= MAX_COVER_FAILS:
						break
			if found >= 0:
				break
		if found < 0:
			break
		var top := maxf(minf(float(cover["hi"]) + ZONE_HEIGHT, float(cover["ceiling"])), float(cover["hi"]) + MIN_TOP)
		zones.append(ObjectiveKit.zone("zone%d" % k, points[found], radius, float(cover["lo"]) - ZONE_DEPTH, top, k,
			(flags[found] & ELEVATED) != 0, GenReach.MODE_NAMES[(sites["tag"] as PackedByteArray)[found]]))
		var at := Vector2(points[found].x, points[found].z)
		for s in n:
			nearest[s] = minf(nearest[s], at.distance_to(Vector2(points[s].x, points[s].z)))
	return zones


## Up to TOP untried sites with every flag of `mask`, room for `radius` and `spacing` from the
## zones placed so far, best first: zone 0 by jitter alone (a random site), later zones by their
## distance to the nearest earlier zone up to `spread`, plus jitter.
static func _ranked(sites: Dictionary, failed: PackedByteArray, nearest: PackedFloat32Array, mask: int, radius: float, spacing: float,
		salt: int, k: int, spread: float) -> PackedInt32Array:
	var free: PackedFloat32Array = sites["free"]
	var flags: PackedByteArray = sites["flags"]
	var top := PackedInt32Array()
	var scores := PackedFloat32Array()
	for s in free.size():
		if failed[s] == 1 or free[s] < radius or nearest[s] < spacing or (flags[s] & mask) != mask:
			continue
		var score := _jitter(salt, s, k) + (minf(nearest[s], spread) if k > 0 else 0.0)
		if top.size() == TOP and score <= scores[TOP - 1]:
			continue
		var at := top.size()
		while at > 0 and scores[at - 1] < score:
			at -= 1
		top.insert(at, s)
		scores.insert(at, score)
		if top.size() > TOP:
			top.resize(TOP)
			scores.resize(TOP)
	return top


## {lo, hi, ceiling} of the standable ground of a zone of `radius` at `layer`, or {} when less
## than MIN_COVER of its disc is standable.
static func _cover(grid: GenWalkGrid, layer: int, radius: float) -> Dictionary:
	var c := grid.center(grid.layer_cell[layer])
	var h := grid.layer_height[layer]
	var own := grid.component[layer]
	var cells := grid.cells_within(c, radius)
	var standable := 0
	var lo := h
	var hi := h
	var ceiling := INF
	for i in cells:
		var best := -1
		var best_d := INF
		for other in range(grid.cell_start[i], grid.cell_start[i + 1]):
			if grid.usable[other] == 0 or grid.component[other] != own:
				continue
			var d := absf(grid.layer_height[other] - h)
			if d <= STAND_RISE and d < best_d:
				best = other
				best_d = d
		if best < 0:
			continue
		standable += 1
		lo = minf(lo, grid.layer_height[best])
		hi = maxf(hi, grid.layer_height[best])
		ceiling = minf(ceiling, grid.layer_ceiling[best])
	if cells.is_empty() or float(standable) < MIN_COVER * cells.size():
		return {}
	return {"lo": lo, "hi": hi, "ceiling": ceiling}


## The largest zone radius at `c` clear of lava, features and spawn slots, at most `cap`.
static func _free_radius(c: Vector2, hazards: Array, features: Array, spawns: Array, cap: float) -> float:
	var room := cap
	for hazard: Dictionary in hazards:
		var at: Vector3 = hazard["center"]
		if c.distance_to(Vector2(at.x, at.z)) - HazardKit.radius(hazard) - LAVA_GAP >= room:
			continue
		room = minf(room, HazardKit.horizontal_distance(hazard, c) - LAVA_GAP)
	for feature: Dictionary in features:
		room = minf(room, feature_distance(feature, c) - FEATURE_GAP)
	for spawn: Dictionary in spawns:
		var p: Vector3 = spawn["position"]
		room = minf(room, c.distance_to(Vector2(p.x, p.z)) - SPAWN_CLEARANCE)
	return room


## Horizontal distance from `c` to what a feature occupies: platforms and collapse bridges along
## their whole path, every other kind its reach around its centre (GenFeatureStage.feature_reach).
static func feature_distance(feature: Dictionary, c: Vector2) -> float:
	var kind := str(feature["kind"])
	if kind == "platform" or kind == "collapse":
		var a: Vector3 = feature["from"]
		var b: Vector3 = feature["to"]
		var s: Vector3 = feature["size"]
		var closest := Geometry2D.get_closest_point_to_segment(c, Vector2(a.x, a.z), Vector2(b.x, b.z))
		return c.distance_to(closest) - Vector2(s.x, s.z).length() * 0.5
	var at: Vector3 = feature["center"]
	return c.distance_to(Vector2(at.x, at.z)) - GenFeatureStage.feature_reach(feature)


## True when the ground around `layer` (ELEVATED_SAMPLES points at `distance`) lies ELEVATED_RISE
## lower, or is void, on at least ELEVATED_SHARE of them.
static func _elevated(grid: GenWalkGrid, layer: int, distance: float) -> bool:
	var c := grid.center(grid.layer_cell[layer])
	var h := grid.layer_height[layer]
	var lower := 0
	for k in ELEVATED_SAMPLES:
		var angle := TAU * k / ELEVATED_SAMPLES
		var cell := grid.cell_at(c + Vector2(cos(angle), sin(angle)) * distance)
		var top := grid.top_layer(cell) if cell >= 0 else -1
		if top < 0 or grid.layer_height[top] <= h - ELEVATED_RISE:
			lower += 1
	return lower >= ceili(ELEVATED_SHARE * ELEVATED_SAMPLES)


static func _main_distance(c: Vector2, main: Dictionary) -> float:
	var best := INF
	for p: Vector3 in main.get("points", []):
		best = minf(best, c.distance_to(Vector2(p.x, p.z)))
	return best


## Deterministic jitter in [0, JITTER) for site `s` and zone `k` (integer mixing of the salt).
static func _jitter(salt: int, s: int, k: int) -> float:
	var x := (salt ^ ((s + 1) * 0x9E3779B1) ^ ((k + 1) * 0x85EBCA6B)) & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	x = x ^ (x >> 16)
	return float(x) / 4294967296.0 * JITTER
