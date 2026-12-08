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
##   - PBZ-095 wind zones: with `wind_chance`, up to `wind_max_zones` rectangular zones (WIND_WIDTH
##     × WIND_LENGTH, WIND_HEIGHT high, turned at random) blowing horizontally along their length
##     with a strength in the lower part of fan_acceleration_range (WIND_STRENGTH_SHARE). Allowed
##     in the main area: standing players barely drift (ground braking), jumps are carried.
##   - PBZ-095 fans: with `fan_chance`, up to `fan_max_units` square housings (FAN_SIDE, FAN_BASE
##     high, a step up) with an updraft column (FAN_HEIGHT) above them. The strength is a share of
##     the arena's gravity (FAN_SHARE), so a fan never lifts a standing player (nobody is trapped:
##     walking off the housing leaves it) but multiplies a jump's height by 1 / (1 − share). Arenas
##     whose gravity puts the clamped strength outside [FAN_MIN_SHARE, FAN_SHARE.y] × gravity get
##     no fans (the 0.1× and 2.5× extremes with the default range).
##   - Every feature keeps clear of lava, of the other features and of every recorded access point
##     (ramp feet, stair and bridge ends), and needs level natural ground (material "ground") under
##     its whole footprint and a margin around it, at one height, with no solid piece standing on
##     or over it (GenHazardStage.obstacles). A feature that finds no site in TRIES is skipped.
## Order: water basins, wind zones, fans, ice sheets (largest first). Writes `features` (always,
## possibly empty) and appends the features' pieces to `terrain`.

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
## Wind zone: width (local x) and length (local z, the airflow's axis) ranges, height (m); level
## ground required around it (m); its strength is lerp(range.x, range.y, share) of
## fan_acceleration_range with the share drawn from WIND_STRENGTH_SHARE; at most one zone per
## WIND_DIAMETER_PER_ZONE metres of diameter (plus one), capped by wind_max_zones.
const WIND_WIDTH := Vector2(5.0, 9.0)
const WIND_LENGTH := Vector2(8.0, 14.0)
const WIND_HEIGHT := 4.0
const WIND_MARGIN := 2.0
const WIND_STRENGTH_SHARE := Vector2(0.0, 0.6)
const WIND_DIAMETER_PER_ZONE := 50.0
## Fan: housing side and height (m, below the controller's step height), updraft height above it,
## level ground required around the housing; strength = clamp(gravity × share, range) with the
## share drawn from FAN_SHARE; no fans when the clamped strength is below FAN_MIN_SHARE × gravity
## (too weak to matter) or above FAN_SHARE.y × gravity (it would lift standing players). At most one
## fan per FAN_DIAMETER_PER_FAN metres of diameter (plus one), capped by fan_max_units.
const FAN_SIDE := 2.5
const FAN_BASE := 0.25
const FAN_HEIGHT := 8.0
const FAN_MARGIN := 1.0
const FAN_SHARE := Vector2(0.45, 0.6)
const FAN_MIN_SHARE := 0.3
const FAN_DIAMETER_PER_FAN := 35.0
const FAN_SURFACE := "metal"
const FAN_MATERIAL := "accent"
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
	var wind_chance := float(ctx.values.get("wind_chance", -1.0))
	var max_zones := int(ctx.values.get("wind_max_zones", -1))
	var fan_chance := float(ctx.values.get("fan_chance", -1.0))
	var max_fans := int(ctx.values.get("fan_max_units", -1))
	var force_value: Variant = ctx.values.get("force_range")
	var movement: Dictionary = ctx.values.get("movement", {})
	if (water_chance < 0.0 or max_pools < 0 or ice_chance < 0.0 or max_patches < 0 or wind_chance < 0.0 or max_zones < 0
			or fan_chance < 0.0 or max_fans < 0 or not force_value is Vector2 or float(movement.get("gravity", 0.0)) <= 0.0):
		return "feature configuration incomplete"
	var force_range: Vector2 = force_value
	var diameter := float(size["diameter"])
	var r := ctx.rng("features")
	var want_water := r.chance(water_chance) and max_pools > 0
	var want_ice := r.chance(ice_chance) and max_patches > 0
	var pool_target := r.range_int(1, clampi(1 + int(diameter / WATER_DIAMETER_PER_POOL), 1, maxi(max_pools, 1))) if want_water else 0
	var ice_target := r.range_int(1, clampi(1 + int(diameter / ICE_DIAMETER_PER_PATCH), 1, maxi(max_patches, 1))) if want_ice else 0
	var want_wind := r.chance(wind_chance) and max_zones > 0
	var want_fans := r.chance(fan_chance) and max_fans > 0
	var wind_target := r.range_int(1, clampi(1 + int(diameter / WIND_DIAMETER_PER_ZONE), 1, maxi(max_zones, 1))) if want_wind else 0
	var fan_target := r.range_int(1, clampi(1 + int(diameter / FAN_DIAMETER_PER_FAN), 1, maxi(max_fans, 1))) if want_fans else 0
	var arena_gravity := float(movement["gravity"]) * float(ctx.definition.get("gravity", 1.0))
	if fan_target > 0 and not fans_suit(force_range, arena_gravity):
		ctx.note("features: no fans at gravity %.1f m/s²" % arena_gravity)
		fan_target = 0
	if pool_target == 0 and ice_target == 0 and wind_target == 0 and fan_target == 0:
		ctx.note("features: none")
		return ""
	var site := site_of(ctx)
	var box: AABB = site["box"]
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
			var level := rect_level(site, record, basin_half_extents(record) + Vector2(WATER_MARGIN, WATER_MARGIN), features, true)
			if is_nan(level):
				if ctx.exhausted():
					return "work budget exhausted"
				continue
			record = FeatureKit.water("water%d" % pools, Vector3(c.x, level, c.y), Vector3(width, WATER_DEPTH, length), yaw)
			pieces.append_array(basin_pieces(record))
			features.append(record)
			pools += 1
			break
	var zones := 0
	for n in wind_target:
		var wind_rng := r.fork("wind %d" % n)
		for attempt in TRIES:
			if not ctx.work():
				return "work budget exhausted"
			var width := wind_rng.range_float(WIND_WIDTH.x, WIND_WIDTH.y)
			var length := wind_rng.range_float(WIND_LENGTH.x, WIND_LENGTH.y)
			var yaw := wind_rng.range_float(-PI, PI)
			var strength := lerpf(force_range.x, force_range.y, wind_rng.range_float(WIND_STRENGTH_SHARE.x, WIND_STRENGTH_SHARE.y))
			var c := Vector2(wind_rng.range_float(box.position.x, box.end.x), wind_rng.range_float(box.position.z, box.end.z))
			var record := FeatureKit.wind("wind%d" % zones, Vector3(c.x, 0.0, c.y), Vector3(width, WIND_HEIGHT, length), yaw, strength)
			var level := rect_level(site, record, Vector2(width, length) * 0.5 + Vector2(WIND_MARGIN, WIND_MARGIN), features, false)
			if is_nan(level):
				if ctx.exhausted():
					return "work budget exhausted"
				continue
			features.append(FeatureKit.wind("wind%d" % zones, Vector3(c.x, level, c.y), Vector3(width, WIND_HEIGHT, length), yaw, strength))
			zones += 1
			break
	var fans := 0
	for n in fan_target:
		var fan_rng := r.fork("fan %d" % n)
		for attempt in TRIES:
			if not ctx.work():
				return "work budget exhausted"
			var yaw := fan_rng.range_float(-PI, PI)
			var strength := clampf(arena_gravity * fan_rng.range_float(FAN_SHARE.x, FAN_SHARE.y), force_range.x, force_range.y)
			var c := Vector2(fan_rng.range_float(box.position.x, box.end.x), fan_rng.range_float(box.position.z, box.end.z))
			var record := FeatureKit.fan("fan%d" % fans, Vector3(c.x, 0.0, c.y), Vector3(FAN_SIDE, FAN_HEIGHT, FAN_SIDE), yaw, strength)
			var level := rect_level(site, record, Vector2(FAN_SIDE, FAN_SIDE) * 0.5 + Vector2(FAN_MARGIN, FAN_MARGIN), features, false)
			if is_nan(level):
				if ctx.exhausted():
					return "work budget exhausted"
				continue
			record = FeatureKit.fan("fan%d" % fans, Vector3(c.x, level + FAN_BASE, c.y), Vector3(FAN_SIDE, FAN_HEIGHT, FAN_SIDE), yaw, strength)
			pieces.append(fan_piece(record))
			features.append(record)
			fans += 1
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
	ctx.note("features: %d of %d water basins, %d of %d wind zones, %d of %d fans, %d of %d ice sheets"
		% [pools, pool_target, zones, wind_target, fans, fan_target, sheets, ice_target])
	return ""


## True when fans suit an arena of `gravity` (m/s²): the strongest fan strength the arena could
## draw, clamped to `force_range`, stays at most FAN_SHARE.y × gravity (never lifts a standing
## player) and the weakest at least FAN_MIN_SHARE × gravity (a noticeable boost).
static func fans_suit(force_range: Vector2, gravity: float) -> bool:
	if gravity <= 0.0 or not is_finite(gravity):
		return false
	var weakest := clampf(gravity * FAN_SHARE.x, force_range.x, force_range.y)
	var strongest := clampf(gravity * FAN_SHARE.y, force_range.x, force_range.y)
	return strongest <= gravity * FAN_SHARE.y + 0.001 and weakest >= gravity * FAN_MIN_SHARE - 0.001


## The terrain piece of a fan record: its housing, a FAN_BASE high box under the updraft.
static func fan_piece(record: Dictionary) -> Dictionary:
	var c: Vector3 = record["center"]
	var s: Vector3 = record["size"]
	var at := c + Vector3.DOWN * (FAN_BASE + EMBED) * 0.5
	return TerrainKit.box(at, Vector3(s.x, FAN_BASE + EMBED, s.z), float(record["yaw"]), FAN_SURFACE, FAN_MATERIAL)


## The shared site context of the feature placement stages (features, PBZ-096 pads) over the
## definition's current terrain: its geometry and bounds, raised pieces, lava, access points and
## main area. `geometry`: the terrain's geometry when already built (the walk grid's).
static func site_of(ctx: GenContext, geometry: GenGeometry = null) -> Dictionary:
	var terrain: Array = ctx.definition["terrain"]
	return {geo = geometry if geometry != null else GenGeometry.of(terrain), terrain = terrain, box = GenGeometry.terrain_aabb(terrain), ctx = ctx,
		hazards = ctx.definition["hazards"], access = GenHazardStage.access_points(ctx.definition.get("topology", {})),
		raised = GenHazardStage.obstacles(terrain), main = ctx.definition.get("main_area", {})}


## The terrain pieces a feature record adds (wind zones add none).
static func feature_pieces(record: Dictionary) -> Array:
	match str(record["kind"]):
		"ice":
			return [sheet_piece(record)]
		"water":
			return basin_pieces(record)
		"fan":
			return [fan_piece(record)]
		"pad":
			return [GenPadStage.pad_piece(record)]
		"portal":
			return GenPortalStage.frame_pieces(record)  # PBZ-100
	return []


## The natural ground level under a feature record.
static func feature_ground(record: Dictionary) -> float:
	var y := float((record["center"] as Vector3).y)
	match str(record["kind"]):
		"ice":
			return y - ICE_TOP
		"fan":
			return y - FAN_BASE
		"pad":
			return y - GenPadStage.PAD_BASE
	return y


## The level ground a feature's site test requires around its centre: its reach plus its margin.
static func site_reach(record: Dictionary) -> float:
	match str(record["kind"]):
		"ice":
			return FeatureKit.reach(record) + ICE_MARGIN
		"water":
			return feature_reach(record) + WATER_MARGIN
		"wind":
			return FeatureKit.reach(record) + WIND_MARGIN
		"pad":
			return GenPadStage.pad_reach() + GenPadStage.PAD_MARGIN
		"portal":
			return FeatureKit.reach(record) + GenPortalStage.MARGIN  # PBZ-100: frame and front area
	return FeatureKit.reach(record) + FAN_MARGIN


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


## Horizontal reach of a feature with everything built around it (basins: rim and steps; pads:
## the pad piece under the trigger).
static func feature_reach(record: Dictionary) -> float:
	match str(record["kind"]):
		"water":
			return basin_half_extents(record).length()
		"pad":
			return GenPadStage.pad_reach()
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


## Ground level of a rectangular site (basin, wind zone, fan, pad, portal), or NAN: level natural
## ground under the rectangle of half extents `half` (local x, local z: the footprint widened by
## its margin) around `offset` (its middle in the record's frame; PBZ-100: a portal's footprint
## lies mostly in front of it), sampled on a SAMPLE_STEP grid in the record's frame and along its
## edge, clear of other features (and of the main area when `avoid_main`) and of raised pieces
## within site_reach. With `natural` false (PBZ-100: portals) any level surface counts.
static func rect_level(site: Dictionary, record: Dictionary, half: Vector2, features: Array, avoid_main: bool, offset := Vector2.ZERO,
		natural := true) -> float:
	var c3: Vector3 = record["center"]
	var c := Vector2(c3.x, c3.z)
	if not _clear(site, c, site_reach(record), features, avoid_main):
		return NAN
	var turn := -float(record["yaw"])  # Basis(UP, yaw) turns local +x to (cos yaw, −sin yaw) in x/z
	var points: Array[Vector2] = [c]
	var nx := int(ceilf(half.x * 2.0 / SAMPLE_STEP))
	var nz := int(ceilf(half.y * 2.0 / SAMPLE_STEP))
	for ix in nx + 1:
		for iz in nz + 1:
			var local := offset + Vector2(-half.x + half.x * 2.0 * ix / nx, -half.y + half.y * 2.0 * iz / nz)
			points.append(c + local.rotated(turn))
	var level := _level_over(site, points, natural)
	if is_nan(level) or not GenHazardStage.clear_of_obstacles(site["raised"], c, site_reach(record), level):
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
static func _level_over(site: Dictionary, points: Array[Vector2], natural := true) -> float:
	var box: AABB = site["box"]
	var ctx: GenContext = site["ctx"]
	var top := box.end.y + 1.0
	var bottom := box.position.y - 1.0
	var level := NAN
	for p in points:
		if not ctx.work():
			return NAN
		var here := GenHazardStage.level_natural_ground(site["geo"], site["terrain"], p, top, bottom, natural)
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
