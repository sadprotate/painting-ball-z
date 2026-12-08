class_name GenHazardStage
extends GenStage
## PBZ-084 (PROCEDURAL_GENERATION.md §2.2 "environmental death boundaries, hazard definitions",
## §3 step 4 and §6 "Floating islands, holes, cliffs" and "Lava / lethal surfaces", GEN-05,
## CMB-16; generation.md "Hazards and the void boundary"): places the arena's lethal surfaces
## after its terrain (stream "hazards") and checks its environmental death boundary.
##   - Void boundary: the topology stage's `bounds` (GenGeometry.playable_bounds) are the
##     elimination boundary; this stage rejects a candidate whose bounds do not hold every piece
##     sideways and above or whose floor is not VOID_DEPTH below its lowest walkable surface.
##     Holes, gaps, cliffs and island edges therefore all lead into the same void.
##   - Lethal surfaces: with the profile's `lava_chance`, up to `lava_max_pools` lava pools
##     (HazardKit records, ids "lava0", "lava1", … in placement order) on flat natural ground
##     (material "ground": never roofs, structures, paths or rock), each surrounded by a flat
##     walkable ring of LAVA_CLEARANCE so a way around it always exists, clear of the main area,
##     of each other and of every recorded access point (ramp feet, stair and bridge ends), clear of
##     every solid piece standing above the ground within the ring (PBZ-094: cars, cover, posts
##     thinner than the 1 m samples), and
##     together covering at most LAVA_MAX_SHARE of the arena's disc. A pool that finds no site
##     in LAVA_TRIES is skipped: an arena may have fewer pools or none (the generator may select
##     none). The fallback places none.
## Writes `hazards` (always, possibly empty).

## Pool radius range (m); the upper end also scales with the arena (LAVA_RADIUS_PER_DIAMETER).
const LAVA_RADIUS := Vector2(2.5, 8.0)
const LAVA_RADIUS_PER_DIAMETER := 0.07
## At most one pool per this many metres of diameter (plus one), capped by lava_max_pools.
const LAVA_DIAMETER_PER_POOL := 30.0
## Largest share of the arena's disc (π (diameter / 2)²) all pools may cover.
const LAVA_MAX_SHARE := 0.1
## Flat walkable ground required around a pool (m).
const LAVA_CLEARANCE := 2.0
## Room between two pools beyond their radii (m).
const LAVA_GAP := 4.0
## Room between a pool and the main area's edge, and between a pool and an access point (m).
const MAIN_CLEARANCE := 3.0
const ACCESS_CLEARANCE := 3.0
## Candidate sites tried per pool.
const LAVA_TRIES := 24
## Footprint: LAVA_POINTS corners at angles jittered by up to LAVA_ANGLE_JITTER of a step and
## radii between LAVA_SHAPE × the radius and the radius.
const LAVA_POINTS := 10
const LAVA_ANGLE_JITTER := 0.3
const LAVA_SHAPE := 0.72
## The lava surface sits this far above the ground it covers (no z-fighting); its lethal volume
## reaches LAVA_DEPTH below the surface.
const LAVA_RAISE := 0.05
const LAVA_DEPTH := 0.5
## Site sampling: the ground must be level (normal y at least FLAT_NORMAL_Y, height within
## LEVEL_TOLERANCE of the centre) at every SAMPLE_STEP grid point and every ring point.
const FLAT_NORMAL_Y := 0.999
const LEVEL_TOLERANCE := 0.02
const SAMPLE_STEP := 1.0
const RING_SAMPLES := 16
## Terrain material keys lava may cover (natural ground only).
const LAVA_GROUND: Array[String] = ["ground"]
## Topology record keys whose Vector3 values (or arrays of them) are access points to keep clear.
const ACCESS_KEYS: Array[String] = ["ramp_feet", "foot", "top", "roof", "low", "high", "from", "to", "stones"]


func _init() -> void:
	stage_name = "hazards"


func run(ctx: GenContext) -> String:
	var terrain: Array = ctx.definition.get("terrain", [])
	var bounds: Dictionary = ctx.definition.get("bounds", {})
	var size: Dictionary = ctx.definition.get("size", {})
	if terrain.is_empty() or not bounds.has("size") or not size.has("diameter"):
		return "topology missing"
	var boundary_problem := boundary_error(terrain, bounds)
	if boundary_problem != "":
		return boundary_problem
	var hazards: Array = []
	ctx.definition["hazards"] = hazards
	if ctx.fallback:
		ctx.note("hazards: none (fallback)")
		return ""
	var chance: float = float(ctx.values.get("lava_chance", -1.0))
	var max_pools: int = int(ctx.values.get("lava_max_pools", -1))
	if chance < 0.0 or max_pools < 0:
		return "hazard configuration incomplete"
	var r := ctx.rng("hazards")
	if max_pools == 0 or not r.chance(chance):
		ctx.note("hazards: none")
		return ""
	var diameter := float(size["diameter"])
	var target := r.range_int(1, clampi(1 + int(diameter / LAVA_DIAMETER_PER_POOL), 1, max_pools))
	var radius_cap := clampf(diameter * LAVA_RADIUS_PER_DIAMETER, LAVA_RADIUS.x, LAVA_RADIUS.y)
	var area_left := LAVA_MAX_SHARE * PI * diameter * diameter * 0.25
	var geo := GenGeometry.of(terrain)
	var box := GenGeometry.terrain_aabb(terrain)
	var access := access_points(ctx.definition.get("topology", {}))
	var main: Dictionary = ctx.definition.get("main_area", {})
	var raised := obstacles(terrain)
	for n in target:
		var pool_rng := r.fork("lava %d" % n)
		for attempt in LAVA_TRIES:
			if not ctx.work():
				return "work budget exhausted"
			var radius := pool_rng.range_float(LAVA_RADIUS.x, radius_cap)
			var c := Vector2(pool_rng.range_float(box.position.x, box.end.x), pool_rng.range_float(box.position.z, box.end.z))
			var outline := _outline(pool_rng, c, radius)
			if PI * radius * radius * LAVA_SHAPE > area_left or not _clear(c, radius, hazards, main):
				continue
			var level := _site_level(ctx, geo, terrain, box, c, radius)
			if is_nan(level):
				if ctx.exhausted():
					return "work budget exhausted"
				continue
			if not _access_clear(Vector3(c.x, level, c.y), radius, access) or not clear_of_obstacles(raised, c, radius + LAVA_CLEARANCE, level):
				continue
			var pool := HazardKit.lava("lava%d" % hazards.size(), Vector3(c.x, level + LAVA_RAISE, c.y), outline, LAVA_DEPTH)
			area_left -= HazardKit.area(pool)
			hazards.append(pool)
			break
	var problem := HazardKit.hazards_error(hazards)
	if problem != "":
		return problem
	ctx.note("hazards: %d of %d lava pools" % [hazards.size(), target])
	return ""


## "" when `bounds` hold every terrain piece sideways and above and their floor lies VOID_DEPTH
## below the lowest walkable surface (±2 quanta), otherwise the reason.
static func boundary_error(terrain: Array, bounds: Dictionary) -> String:
	var playable := GenGeometry.bounds_aabb(bounds)
	var box := GenGeometry.terrain_aabb(terrain)
	if box.position.x < playable.position.x or box.position.z < playable.position.z or box.end.x > playable.end.x \
			or box.end.z > playable.end.z or box.end.y > playable.end.y:
		return "bounds do not hold the terrain"
	var expected := GenGeometry.lowest_walkable(terrain) - GenGeometry.VOID_DEPTH
	if absf(playable.position.y - expected) > TerrainKit.QUANTUM * 2.0:
		return "void floor misplaced"
	return ""


## PBZ-094: the solid pieces that may stand on a site (boxes, wedges, prisms), each as {top, rect
## (world x/z bounds), ring (world x/z footprint)}. Sampled surface tests every SAMPLE_STEP miss
## pieces thinner than a step (a car 0.8 m deep); this list catches them exactly. Heightfields are
## left to the sampled test (their cells are at least a metre and never level).
static func obstacles(terrain: Array) -> Array:
	var out: Array = []
	for piece: Dictionary in terrain:
		var kind := str(piece["kind"])
		if kind == "heightfield":
			continue
		var bounds := TerrainKit.aabb(piece)
		var pos: Vector3 = piece["pos"]
		var basis := Basis(Vector3.UP, float(piece["yaw"]))
		var local: Array = []
		if kind == "prism":
			local = piece["points"]
		else:
			var s: Vector3 = piece["size"]
			local = [Vector2(-s.x, -s.z) * 0.5, Vector2(s.x, -s.z) * 0.5, Vector2(s.x, s.z) * 0.5, Vector2(-s.x, s.z) * 0.5]
		var ring := PackedVector2Array()
		for q: Vector2 in local:
			var w := pos + basis * Vector3(q.x, 0.0, q.y)
			ring.append(Vector2(w.x, w.z))
		out.append({top = bounds.end.y, rect = Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z), ring = ring})
	return out


## True when no obstacle (obstacles()) rising more than LEVEL_TOLERANCE above `level` comes within
## `reach` of `c` horizontally.
static func clear_of_obstacles(raised: Array, c: Vector2, reach: float, level: float) -> bool:
	for o: Dictionary in raised:
		if float(o["top"]) <= level + LEVEL_TOLERANCE or not (o["rect"] as Rect2).grow(reach).has_point(c):
			continue
		var ring: PackedVector2Array = o["ring"]
		if Geometry2D.is_point_in_polygon(c, ring):
			return false
		for i in ring.size():
			if c.distance_to(Geometry2D.get_closest_point_to_segment(c, ring[i], ring[(i + 1) % ring.size()])) < reach:
				return false
	return true


## Access points of a topology record: Vector3 values under ACCESS_KEYS, at any depth.
static func access_points(record: Variant) -> Array:
	var found: Array = []
	_collect_access(record, false, found)
	return found


static func _collect_access(value: Variant, wanted: bool, found: Array) -> void:
	if value is Vector3:
		if wanted:
			found.append(value)
	elif value is Array:
		for item: Variant in value:
			_collect_access(item, wanted, found)
	elif value is Dictionary:
		var record: Dictionary = value
		for key: Variant in record:
			_collect_access(record[key], wanted or str(key) in ACCESS_KEYS, found)


## Star-shaped footprint around `c` of radius at most `radius` (draws the same values whatever
## the site turns out to be).
static func _outline(r: GenRandom, c: Vector2, radius: float) -> Array:
	var points: Array = []
	var step := TAU / LAVA_POINTS
	for i in LAVA_POINTS:
		var angle := step * i + r.range_float(-LAVA_ANGLE_JITTER, LAVA_ANGLE_JITTER) * step
		var reach := radius * r.range_float(LAVA_SHAPE, 1.0)
		points.append(c + Vector2(cos(angle), sin(angle)) * reach)
	return points


## Clear of earlier pools and of the main area (horizontal distances).
static func _clear(c: Vector2, radius: float, hazards: Array, main: Dictionary) -> bool:
	for pool: Dictionary in hazards:
		var other: Vector3 = pool["center"]
		if c.distance_to(Vector2(other.x, other.z)) < radius + HazardKit.radius(pool) + LAVA_GAP:
			return false
	var main_radius := float(main.get("radius", 0.0))
	for p: Vector3 in main.get("points", []):
		if c.distance_to(Vector2(p.x, p.z)) < main_radius + radius + MAIN_CLEARANCE:
			return false
	return true


static func _access_clear(site: Vector3, radius: float, access: Array) -> bool:
	for p: Vector3 in access:
		if site.distance_to(p) < radius + ACCESS_CLEARANCE:
			return false
	return true


## The ground level of a pool site of `radius` around `c`, or NAN: the topmost surface at the
## centre, on a ring at radius + LAVA_CLEARANCE and at every SAMPLE_STEP grid point within it
## must be level natural ground (LAVA_GROUND) at the centre's height.
static func _site_level(ctx: GenContext, geo: GenGeometry, terrain: Array, box: AABB, c: Vector2, radius: float) -> float:
	var top := box.end.y + 1.0
	var bottom := box.position.y - 1.0
	var centre := level_natural_ground(geo, terrain, c, top, bottom)
	if is_nan(centre):
		return NAN
	var reach := radius + LAVA_CLEARANCE
	var points: Array[Vector2] = []
	for i in RING_SAMPLES:
		var angle := TAU * i / RING_SAMPLES
		points.append(c + Vector2(cos(angle), sin(angle)) * reach)
	var cells := int(ceilf(reach / SAMPLE_STEP))
	for ix in range(-cells, cells + 1):
		for iz in range(-cells, cells + 1):
			var offset := Vector2(ix, iz) * SAMPLE_STEP
			if offset.length() <= reach and (ix != 0 or iz != 0):
				points.append(c + offset)
	for p in points:
		if not ctx.work():
			return NAN
		var level := level_natural_ground(geo, terrain, p, top, bottom)
		if is_nan(level) or absf(level - centre) > LEVEL_TOLERANCE:
			return NAN
	return centre


## Height of the topmost surface at (p.x, p.y) if it is level natural ground, otherwise NAN (also
## the site test of the environmental features, GenFeatureStage). PBZ-100: with `natural` false any
## level surface counts (floors and roofs too: portals).
static func level_natural_ground(geo: GenGeometry, terrain: Array, p: Vector2, top: float, bottom: float, natural := true) -> float:
	var hit := geo.segment_hit(Vector3(p.x, top, p.y), Vector3(p.x, bottom, p.y))
	if hit.is_empty() or absf((hit["normal"] as Vector3).y) < FLAT_NORMAL_Y:
		return NAN
	var piece: Dictionary = terrain[geo.piece_of_face(int(hit["face_index"]))]
	if natural and str(piece.get("material", "")) not in LAVA_GROUND:
		return NAN
	return (hit["position"] as Vector3).y
