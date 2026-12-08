class_name GenFeatureStage
extends GenStage
## PBZ-094 (PROCEDURAL_GENERATION.md §3 step 4 and §6 "Ice" and "Water", GAME.md §9.2, GEN-08,
## MOV-10; generation.md "Ice and water"): places the arena's environmental movement features
## after its hazards (stream "features"), as FeatureKit records plus the terrain pieces that carry
## them. The generator may select none; the fallback places none.
##   - Water basins first (they need the most room): with the profile's `water_chance`, up to
##     `water_max_pools` rectangular basins (inner WATER_WIDTH × WATER_LENGTH, turned at random) on
##     flat natural ground, outside the main area. A stone rim (RIM_HEIGHT, RIM_WIDTH) holds
##     WATER_DEPTH of water; on both short sides two steps of STEP_RISE lead up to the rim outside
##     and down again inside, so a basin is entered and left by walking (the controller climbs
##     steps of PlayerConfig.step_height) at every gravity, and never traps anyone.
##   - Ice sheets: with `ice_chance` (`ice_snow_chance` in the snow biome), up to `ice_max_patches`
##     star-shaped sheets (ICE_RADIUS, scaled with the arena) flush with flat natural ground
##     (ICE_TOP above it): a slippery floor (surface "ice"). Allowed in the main area: ice changes
##     how players move, never whether they can.
##   - Every feature keeps clear of lava, of the other features and of every recorded access point
##     (ramp feet, stair and bridge ends), and needs level natural ground (material "ground") under
##     its whole footprint and a margin around it, at one height, with no solid piece standing on
##     it (GenHazardStage.obstacles). A feature that finds no site in TRIES is skipped.
## Writes `features` (always, possibly empty) and appends the features' pieces to `terrain`.

## Ice sheet radius range (m); the upper end also scales with the arena (ICE_RADIUS_PER_DIAMETER).
const ICE_RADIUS := Vector2(2.5, 9.0)
const ICE_RADIUS_PER_DIAMETER := 0.08
## At most one sheet per this many metres of diameter (plus one), capped by ice_max_patches.
const ICE_DIAMETER_PER_PATCH := 30.0
## Largest share of the arena's disc all sheets may cover.
const ICE_MAX_SHARE := 0.15
## Flat ground required around a sheet (m) and the sheet's top and bottom relative to it (the
## bottom sinks into the ground: no gap, no coplanar faces).
const ICE_MARGIN := 0.5
const ICE_TOP := 0.05
const ICE_BOTTOM := -0.05
## Sheet footprint: like lava pools (GenHazardStage), a jittered star of ICE_POINTS corners.
const ICE_POINTS := 10
const ICE_ANGLE_JITTER := 0.3
const ICE_SHAPE := 0.72
## Water basin: inner width (along the stairs, local x) and length ranges (m), water depth, rim.
const WATER_WIDTH := Vector2(4.5, 7.0)
const WATER_LENGTH := Vector2(3.5, 6.0)
const WATER_DEPTH := 0.8
const RIM_HEIGHT := 0.9
const RIM_WIDTH := 0.6
## Steps on both short sides, outside and inside: STEP_RISE each (three risers from the ground to
## the rim top), STEP_DEPTH deep, STEP_WIDTH wide.
const STEP_RISE := 0.3
const STEP_DEPTH := 0.75
const STEP_WIDTH := 2.0
## Pieces sink this far into the ground they stand on.
const EMBED := 0.05
## Flat ground required around a basin's outer footprint (m).
const WATER_MARGIN := 0.5
## At most one basin per this many metres of diameter (plus one), capped by water_max_pools.
const WATER_DIAMETER_PER_POOL := 45.0
## Room between features (and lava) beyond their reaches, between a basin and the main area's
## edge, and between a feature and an access point (m).
const FEATURE_GAP := 3.0
const MAIN_CLEARANCE := 3.0
const ACCESS_CLEARANCE := 3.0
## Candidate sites tried per feature; ground samples every SAMPLE_STEP metres.
const TRIES := 24
const SAMPLE_STEP := 1.0
const RING_SAMPLES := 16
## Rim and steps: surface and material keys (stone, like bridges).
const RIM_SURFACE := "stone"
const RIM_MATERIAL := "structure"


func _init() -> void:
	stage_name = "features"


func run(ctx: GenContext) -> String:
	var terrain: Array = ctx.definition.get("terrain", [])
	var bounds: Dictionary = ctx.definition.get("bounds", {})
	var size: Dictionary = ctx.definition.get("size", {})
	if terrain.is_empty() or not bounds.has("size") or not size.has("diameter") or not ctx.definition.get("hazards") is Array:
		return "hazards missing"
	var features: Array = []
	ctx.definition["features"] = features
	if ctx.fallback:
		ctx.note("features: none (fallback)")
		return ""
	var water_chance := float(ctx.values.get("water_chance", -1.0))
	var max_pools := int(ctx.values.get("water_max_pools", -1))
	var ice_chance := float(ctx.values.get("ice_snow_chance" if str(ctx.definition.get("biome", "")) == "snow" else "ice_chance", -1.0))
	var max_patches := int(ctx.values.get("ice_max_patches", -1))
	if water_chance < 0.0 or max_pools < 0 or ice_chance < 0.0 or max_patches < 0:
		return "feature configuration incomplete"
	var diameter := float(size["diameter"])
	var r := ctx.rng("features")
	var want_water := r.chance(water_chance) and max_pools > 0
	var want_ice := r.chance(ice_chance) and max_patches > 0
	var pool_target := r.range_int(1, clampi(1 + int(diameter / WATER_DIAMETER_PER_POOL), 1, maxi(max_pools, 1))) if want_water else 0
	var ice_target := r.range_int(1, clampi(1 + int(diameter / ICE_DIAMETER_PER_PATCH), 1, maxi(max_patches, 1))) if want_ice else 0
	if pool_target == 0 and ice_target == 0:
		ctx.note("features: none")
		return ""
	var geo := GenGeometry.of(terrain)
	var box := GenGeometry.terrain_aabb(terrain)
	var site := {geo = geo, terrain = terrain, box = box, ctx = ctx,
		hazards = ctx.definition["hazards"], access = GenHazardStage.access_points(ctx.definition.get("topology", {})),
		raised = GenHazardStage.obstacles(terrain),
		main = ctx.definition.get("main_area", {})}
	var pieces: Array = []
	var pools := 0
	for n in pool_target:
		var pool_rng := r.fork("water %d" % n)
		for attempt in TRIES:
			if not ctx.work():
				return "work budget exhausted"
			var width := pool_rng.range_float(WATER_WIDTH.x, WATER_WIDTH.y)
			var length := pool_rng.range_float(WATER_LENGTH.x, WATER_LENGTH.y)
			var yaw := pool_rng.range_float(-PI, PI)
			var c := Vector2(pool_rng.range_float(box.position.x, box.end.x), pool_rng.range_float(box.position.z, box.end.z))
			var record := FeatureKit.water("water%d" % pools, Vector3(c.x, 0.0, c.y), Vector3(width, WATER_DEPTH, length), yaw)
			var level := _basin_level(site, record, features)
			if is_nan(level):
				if ctx.exhausted():
					return "work budget exhausted"
				continue
			record = FeatureKit.water("water%d" % pools, Vector3(c.x, level, c.y), Vector3(width, WATER_DEPTH, length), yaw)
			pieces.append_array(basin_pieces(record))
			features.append(record)
			pools += 1
			break
	var area_left := ICE_MAX_SHARE * PI * diameter * diameter * 0.25
	var radius_cap := clampf(diameter * ICE_RADIUS_PER_DIAMETER, ICE_RADIUS.x, ICE_RADIUS.y)
	var sheets := 0
	for n in ice_target:
		var ice_rng := r.fork("ice %d" % n)
		for attempt in TRIES:
			if not ctx.work():
				return "work budget exhausted"
			var radius := ice_rng.range_float(ICE_RADIUS.x, radius_cap)
			var c := Vector2(ice_rng.range_float(box.position.x, box.end.x), ice_rng.range_float(box.position.z, box.end.z))
			var outline := _outline(ice_rng, c, radius)
			if PI * radius * radius * ICE_SHAPE > area_left:
				continue
			var record := FeatureKit.ice("ice%d" % sheets, Vector3(c.x, 0.0, c.y), outline)
			var level := _sheet_level(site, record, features)
			if is_nan(level):
				if ctx.exhausted():
					return "work budget exhausted"
				continue
			record = FeatureKit.ice("ice%d" % sheets, Vector3(c.x, level + ICE_TOP, c.y), outline)
			pieces.append(sheet_piece(record))
			area_left -= PI * radius * radius * ICE_SHAPE
			features.append(record)
			sheets += 1
			break
	terrain.append_array(pieces)
	var problem := FeatureKit.features_error(features)
	if problem == "":
		problem = TerrainKit.terrain_error(terrain)
	if problem == "":
		problem = GenHazardStage.boundary_error(terrain, bounds)
	if problem != "":
		return problem
	ctx.note("features: %d of %d water basins, %d of %d ice sheets" % [pools, pool_target, sheets, ice_target])
	return ""


## The terrain piece of an ice sheet record: a prism from ICE_BOTTOM to ICE_TOP around the ground
## level below the record's top.
static func sheet_piece(record: Dictionary) -> Dictionary:
	var c: Vector3 = record["center"]
	var local: Array = []
	for p: Vector2 in record["points"]:
		local.append(p - Vector2(c.x, c.z))
	var ground := c.y - ICE_TOP
	return TerrainKit.prism(Vector3(c.x, ground, c.z), local, ICE_BOTTOM, ICE_TOP, 0.0, "ice", "ice")


## The terrain pieces of a water basin record: the rim (two long walls along local x over the
## corners, two short walls) and on both short sides two steps outside and two inside.
static func basin_pieces(record: Dictionary) -> Array:
	var c: Vector3 = record["center"]
	var s: Vector3 = record["size"]
	var yaw := float(record["yaw"])
	var basis := Basis(Vector3.UP, yaw)
	var pieces: Array = []
	var hw := s.x * 0.5
	var hl := s.z * 0.5
	var add := func(local_center: Vector2, extent: Vector2, height: float) -> void:
		var at := c + basis * Vector3(local_center.x, (height - EMBED) * 0.5, local_center.y)
		pieces.append(TerrainKit.box(at, Vector3(extent.x, height + EMBED, extent.y), yaw, RIM_SURFACE, RIM_MATERIAL))
	for side: float in [-1.0, 1.0]:
		add.call(Vector2(0.0, side * (hl + RIM_WIDTH * 0.5)), Vector2(s.x + RIM_WIDTH * 2.0, RIM_WIDTH), RIM_HEIGHT)
	for side: float in [-1.0, 1.0]:
		add.call(Vector2(side * (hw + RIM_WIDTH * 0.5), 0.0), Vector2(RIM_WIDTH, s.z), RIM_HEIGHT)
		for k in 2:
			# Outside: the higher step against the rim; inside: the higher step against the rim too.
			var height := STEP_RISE * (2 - k)
			var outside := hw + RIM_WIDTH + STEP_DEPTH * (k + 0.5)
			var inside := hw - STEP_DEPTH * (k + 0.5)
			add.call(Vector2(side * outside, 0.0), Vector2(STEP_DEPTH, STEP_WIDTH), height)
			add.call(Vector2(side * inside, 0.0), Vector2(STEP_DEPTH, STEP_WIDTH), height)
	return pieces


## Half extents (local x, local z) of a basin's outer footprint: rim and outside steps.
static func basin_half_extents(record: Dictionary) -> Vector2:
	var s: Vector3 = record["size"]
	return Vector2(s.x * 0.5 + RIM_WIDTH + STEP_DEPTH * 2.0, s.z * 0.5 + RIM_WIDTH)


## Horizontal reach of a feature with everything built around it (basins: rim and steps).
static func feature_reach(record: Dictionary) -> float:
	if str(record["kind"]) == "water":
		return basin_half_extents(record).length()
	return FeatureKit.reach(record)


## Clear of lava, earlier features, access points and (basins) the main area.
static func _clear(site: Dictionary, c: Vector2, reach: float, features: Array, avoid_main: bool) -> bool:
	for pool: Dictionary in site["hazards"]:
		var other: Vector3 = pool["center"]
		if c.distance_to(Vector2(other.x, other.z)) < reach + HazardKit.radius(pool) + FEATURE_GAP:
			return false
	for feature: Dictionary in features:
		var other: Vector3 = feature["center"]
		if c.distance_to(Vector2(other.x, other.z)) < reach + feature_reach(feature) + FEATURE_GAP:
			return false
	for p: Vector3 in site["access"]:
		if c.distance_to(Vector2(p.x, p.z)) < reach + ACCESS_CLEARANCE:
			return false
	if avoid_main:
		var main: Dictionary = site["main"]
		var main_radius := float(main.get("radius", 0.0))
		for p: Vector3 in main.get("points", []):
			if c.distance_to(Vector2(p.x, p.z)) < main_radius + reach + MAIN_CLEARANCE:
				return false
	return true


## Ground level of a basin site, or NAN: level natural ground under the outer footprint widened by
## WATER_MARGIN, sampled on a SAMPLE_STEP grid in the basin's frame and along its edge.
static func _basin_level(site: Dictionary, record: Dictionary, features: Array) -> float:
	var c3: Vector3 = record["center"]
	var c := Vector2(c3.x, c3.z)
	if not _clear(site, c, feature_reach(record) + WATER_MARGIN, features, true):
		return NAN
	var half := basin_half_extents(record) + Vector2(WATER_MARGIN, WATER_MARGIN)
	var turn := -float(record["yaw"])  # Basis(UP, yaw) turns local +x to (cos yaw, −sin yaw) in x/z
	var points: Array[Vector2] = [c]
	var nx := int(ceilf(half.x * 2.0 / SAMPLE_STEP))
	var nz := int(ceilf(half.y * 2.0 / SAMPLE_STEP))
	for ix in nx + 1:
		for iz in nz + 1:
			var local := Vector2(-half.x + half.x * 2.0 * ix / nx, -half.y + half.y * 2.0 * iz / nz)
			points.append(c + local.rotated(turn))
	var level := _level_over(site, points)
	if is_nan(level) or not GenHazardStage.clear_of_obstacles(site["raised"], c, feature_reach(record) + WATER_MARGIN, level):
		return NAN
	return level


## Ground level of an ice sheet site, or NAN: level natural ground at the centre, on a ring at
## the sheet's reach + ICE_MARGIN and at every SAMPLE_STEP grid point within it.
static func _sheet_level(site: Dictionary, record: Dictionary, features: Array) -> float:
	var c3: Vector3 = record["center"]
	var c := Vector2(c3.x, c3.z)
	var reach := FeatureKit.reach(record) + ICE_MARGIN
	if not _clear(site, c, reach, features, false):
		return NAN
	var points: Array[Vector2] = [c]
	for i in RING_SAMPLES:
		var angle := TAU * i / RING_SAMPLES
		points.append(c + Vector2(cos(angle), sin(angle)) * reach)
	var cells := int(ceilf(reach / SAMPLE_STEP))
	for ix in range(-cells, cells + 1):
		for iz in range(-cells, cells + 1):
			var offset := Vector2(ix, iz) * SAMPLE_STEP
			if offset.length() <= reach and (ix != 0 or iz != 0):
				points.append(c + offset)
	var level := _level_over(site, points)
	if is_nan(level) or not GenHazardStage.clear_of_obstacles(site["raised"], c, reach, level):
		return NAN
	return level


## The common level of the topmost surface at `points` (the first is the reference) if it is level
## natural ground everywhere, otherwise NAN.
static func _level_over(site: Dictionary, points: Array[Vector2]) -> float:
	var box: AABB = site["box"]
	var ctx: GenContext = site["ctx"]
	var top := box.end.y + 1.0
	var bottom := box.position.y - 1.0
	var level := NAN
	for p in points:
		if not ctx.work():
			return NAN
		var here := GenHazardStage.level_natural_ground(site["geo"], site["terrain"], p, top, bottom)
		if is_nan(here) or (not is_nan(level) and absf(here - level) > GenHazardStage.LEVEL_TOLERANCE):
			return NAN
		if is_nan(level):
			level = here
	return level


## Star-shaped footprint around `c` of radius at most `radius` (the same draws whatever the site).
static func _outline(r: GenRandom, c: Vector2, radius: float) -> Array:
	var points: Array = []
	var step := TAU / ICE_POINTS
	for i in ICE_POINTS:
		var angle := step * i + r.range_float(-ICE_ANGLE_JITTER, ICE_ANGLE_JITTER) * step
		points.append(c + Vector2(cos(angle), sin(angle)) * radius * r.range_float(ICE_SHAPE, 1.0))
	return points
