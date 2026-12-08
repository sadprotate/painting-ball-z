class_name GenPadStage
extends GenStage
## PBZ-096 (PROCEDURAL_GENERATION.md §6 "Launch pads: propel players in configured direction;
## validate destinations", GAME.md §9.2, GEN-08, MOV-10; generation.md "Launch pads"): places
## directional launch pads after the reach analysis (stage "pads", stream "pads"), as FeatureKit
## records (kind "pad", appended to `features`) plus the pad pieces appended to `terrain`. The
## generator may select none; the fallback places none.
##   - Site: like a fan (GenFeatureStage.rect_level): level natural ground under the pad and
##     PAD_MARGIN around it, clear of lava, other features, access points and raised pieces, on
##     the main region (everyone walks to it), PAD_SPAWN_GAP beyond its reach from every spawn,
##     clear of the earlier pads' landing areas.
##   - Destination: a landing area of LANDING_RADIUS on one region of the reach graph (the main
##     region far away, or preferably another region: a roof, a ledge, an island, an area only
##     upgrades reach) that is usable, open to the sky and level within LANDING_STEP, from which
##     the main region is reached again without upgrades (GenReach return mode SKILLED or
##     easier: a pad never sends anyone to a place they can only leave by dying), clear of lava,
##     features and spawns, DISTANCE away horizontally.
##   - Launch: the ballistic velocity from the pad's top to the landing point under the arena's
##     gravity (base × definition gravity) at SPEED_MARGIN × the least speed that reaches it,
##     raised to the range minimum, within launch_pad_speed_range, lifting at least
##     LaunchPad.MIN_LIFT (so LaunchPad never changes it): the flatter arc first, the steeper if
##     the flatter one is blocked. The flight is checked against every terrain triangle at the
##     feet, chest and head on its centre line and at the feet and chest half a trigger to each
##     side (a character enters the trigger anywhere), from the pad to LANDING_CHECK above the
##     landing area, and stays HEADROOM below the bounds' top (out of bounds is elimination).
## The flight is predictable: LaunchPad replaces the velocity, so a character entering the trigger
## anywhere lands within the trigger's half side of the target (the landing area covers it).
## Reads ctx.cache["walk_grid"] and ctx.cache["reach"] (GenReachStage); the pads' own pieces come
## after them (a step-high box on the main region's ground changes no region).

## The pad piece: side and height (a step up), surface and material; the trigger box above it.
const PAD_SIDE := 2.0
const PAD_BASE := 0.1
const TRIGGER_SIDE := 1.6
const TRIGGER_HEIGHT := 1.0
const PAD_SURFACE := "metal"
const PAD_MATERIAL := "accent"
## Pieces sink this far into the ground they stand on.
const EMBED := 0.05
## Level ground required around the pad piece (m), room to every spawn beyond its reach (m).
const PAD_MARGIN := 1.0
const PAD_SPAWN_GAP := 3.0
## At most one pad per this many metres of diameter (plus one), capped by pad_max_units.
const PAD_DIAMETER_PER_PAD := 40.0
## Horizontal distance from the pad to its landing point (m).
const DISTANCE := Vector2(8.0, 40.0)
## Launch speed over the least speed that reaches the target (some arc, never the limit).
const SPEED_MARGIN := 1.12
## Landing area: radius (m) of usable open ground on one component within LANDING_STEP of the
## landing height; its clearances from lava, features (beyond their reach) and spawns.
const LANDING_RADIUS := 1.5
const LANDING_STEP := 0.3
const LAVA_GAP := 2.0
const FEATURE_GAP := 1.5
const SPAWN_GAP := 4.0
## Smallest landing region (usable 0.5 m cells: 4 m²).
const TARGET_CELLS := 16
## Flight check: sample spacing (m), heights above the feet, sideways offset of the side checks
## (half the trigger: where a character may enter it), where the check stops above the landing
## height on the way down, room below the bounds' top, longest flight.
const STEP := 0.5
const FEET := 0.1
const CHEST := 1.0
const HEAD := 1.8
const SIDE := TRIGGER_SIDE * 0.5
const LANDING_CHECK := 0.4
const HEADROOM := 5.0
const MAX_FLIGHT := 20.0
## Pad sites tried per pad; landing points tried per site off the main region, then as many on it.
const TRIES := 16
const TARGET_TRIES := 12


func _init() -> void:
	stage_name = "pads"


func run(ctx: GenContext) -> String:
	var features: Variant = ctx.definition.get("features")
	var spawns: Array = ctx.definition.get("spawns", [])
	var bounds: Dictionary = ctx.definition.get("bounds", {})
	var size: Dictionary = ctx.definition.get("size", {})
	if not features is Array or spawns.is_empty() or not bounds.has("size") or not size.has("diameter"):
		return "features or spawns missing"
	if ctx.fallback:
		ctx.note("pads: none (fallback)")
		return ""
	var chance := float(ctx.values.get("pad_chance", -1.0))
	var max_pads := int(ctx.values.get("pad_max_units", -1))
	var speed_value: Variant = ctx.values.get("pad_speed_range")
	var movement: Dictionary = ctx.values.get("movement", {})
	if chance < 0.0 or max_pads < 0 or not speed_value is Vector2 or float(movement.get("gravity", 0.0)) <= 0.0:
		return "pad configuration incomplete"
	var grid: GenWalkGrid = ctx.cache.get("walk_grid")
	var reach: GenReach = ctx.cache.get("reach")
	if grid == null or reach == null:
		return "reach analysis missing"
	var speed_range: Vector2 = speed_value
	var r := ctx.rng("pads")
	var want := r.chance(chance) and max_pads > 0
	var target_count := r.range_int(1, clampi(1 + int(float(size["diameter"]) / PAD_DIAMETER_PER_PAD), 1, maxi(max_pads, 1))) if want else 0
	if target_count == 0:
		ctx.note("pads: none")
		return ""
	var gravity := float(movement["gravity"]) * float(ctx.definition.get("gravity", 1.0))
	var listed: Array = features
	# The walk grid was sampled from this very terrain (the spawn and reach stages add no pieces).
	var site := GenFeatureStage.site_of(ctx, grid.geometry)
	var box: AABB = site["box"]
	var ceiling := GenGeometry.bounds_aabb(bounds).end.y - HEADROOM
	var away := landing_regions(reach)
	var pieces: Array = []
	var placed := 0
	for n in target_count:
		var pad_rng := r.fork("pad %d" % n)
		var done := false
		for attempt in TRIES:
			if done:
				break
			if not ctx.work():
				return "work budget exhausted"
			var c := Vector2(pad_rng.range_float(box.position.x, box.end.x), pad_rng.range_float(box.position.z, box.end.z))
			var probe := FeatureKit.pad("pad%d" % placed, Vector3(c.x, 0.0, c.y), Vector3(TRIGGER_SIDE, TRIGGER_HEIGHT, TRIGGER_SIDE), 0.0, Vector3.UP, Vector3.ZERO, "")
			# Any rotation of the square fits the circle of its half diagonal.
			var half := Vector2.ONE * (pad_reach() + PAD_MARGIN)
			var level := GenFeatureStage.rect_level(site, probe, half, listed, false)
			if (is_nan(level) or not _on_main(grid, reach, c, level) or not _clear_of_spawns(spawns, c, pad_reach() + PAD_SPAWN_GAP)
					or not _clear_of_landings(listed, c)):
				if ctx.exhausted():
					return "work budget exhausted"
				continue
			var top := Vector3(c.x, level + PAD_BASE, c.y)
			# Landing points off the main region first (roofs, ledges, islands: a random point
			# around a random eligible region's representative point), then on it (a random point
			# DISTANCE away).
			for k in TARGET_TRIES * 2:
				if done:
					break
				if not ctx.work():
					return "work budget exhausted"
				var layer := -1
				if k < TARGET_TRIES:
					if away.is_empty():
						continue
					var region := away[pad_rng.range_int(0, away.size() - 1)]
					var rp := reach.region_point[region]
					var spread := sqrt(float(reach.region_size[region])) * GenWalkGrid.CELL * 0.5
					var p := Vector2(rp.x, rp.z) + Vector2(pad_rng.range_float(-spread, spread), pad_rng.range_float(-spread, spread))
					layer = landing_layer(grid, reach, p, region)
				else:
					var angle := pad_rng.range_float(-PI, PI)
					var p := c + Vector2(cos(angle), sin(angle)) * pad_rng.range_float(DISTANCE.x, DISTANCE.y)
					layer = landing_layer(grid, reach, p, reach.main_region)
				if layer < 0:
					continue
				var land := grid.point(layer)
				var flat := Vector2(land.x - top.x, land.z - top.z).length()
				if flat < DISTANCE.x or flat > DISTANCE.y or not _landing_clear(site, listed, spawns, land) or not landing_area_ok(grid, layer):
					continue
				for high: bool in [false, true]:
					var launch := solve_launch(top, land, gravity, speed_range, high)
					if launch == Vector3.ZERO:
						continue
					launch = TerrainKit.qv(launch)
					if not flight_clear(site["geo"], top, launch, land, gravity, ceiling, ctx):
						if ctx.exhausted():
							return "work budget exhausted"
						continue
					var yaw := atan2(-launch.x, -launch.z)
					var record := FeatureKit.pad("pad%d" % placed, top, Vector3(TRIGGER_SIDE, TRIGGER_HEIGHT, TRIGGER_SIDE), yaw, launch, land,
						"r%d" % reach.region_of_layer(layer))
					pieces.append(pad_piece(record))
					listed.append(record)
					placed += 1
					done = true
					break
	var terrain: Array = ctx.definition["terrain"]
	terrain.append_array(pieces)
	var problem := FeatureKit.features_error(listed)
	if problem == "":
		problem = TerrainKit.terrain_error(terrain)
	if problem == "":
		problem = GenHazardStage.boundary_error(terrain, bounds)
	if problem != "":
		return problem
	ctx.note("pads: %d of %d (%d landing regions off the main region)" % [placed, target_count, away.size()])
	return ""


## Horizontal reach of the pad piece under any rotation.
static func pad_reach() -> float:
	return PAD_SIDE * 0.5 * sqrt(2.0)


## The terrain piece of a pad record: a PAD_BASE high box (plus EMBED into the ground) under the
## trigger, turned with it.
static func pad_piece(record: Dictionary) -> Dictionary:
	var c: Vector3 = record["center"]
	var at := c + Vector3.DOWN * (PAD_BASE + EMBED) * 0.5
	return TerrainKit.box(at, Vector3(PAD_SIDE, PAD_BASE + EMBED, PAD_SIDE), float(record["yaw"]), PAD_SURFACE, PAD_MATERIAL)


## The launch velocity from `from` to `to` (feet) under `gravity` (m/s²): SPEED_MARGIN × the least
## speed reaching it, at least the range minimum; the flatter (`high` false) or steeper arc; ZERO
## when the speed exceeds the range, the target is too close or the arc lifts less than
## LaunchPad.MIN_LIFT.
static func solve_launch(from: Vector3, to: Vector3, gravity: float, speed_range: Vector2, high: bool) -> Vector3:
	var flat := Vector2(to.x - from.x, to.z - from.z)
	var d := flat.length()
	var dh := to.y - from.y
	if d < 0.5 or gravity <= 0.0 or not is_finite(gravity):
		return Vector3.ZERO
	var least := sqrt(gravity * (dh + sqrt(dh * dh + d * d)))
	var s := maxf(least * SPEED_MARGIN, speed_range.x)
	if s > speed_range.y:
		return Vector3.ZERO
	var s2 := s * s
	var disc := s2 * s2 - gravity * (gravity * d * d + 2.0 * dh * s2)
	if disc < 0.0:
		return Vector3.ZERO
	var tangent := (s2 + sqrt(disc)) / (gravity * d) if high else (s2 - sqrt(disc)) / (gravity * d)
	var angle := atan(tangent)
	var dir := flat / d
	var v := Vector3(dir.x * cos(angle), sin(angle), dir.y * cos(angle)) * s
	if v.normalized().y < LaunchPad.MIN_LIFT + 0.01:
		return Vector3.ZERO
	return v


## Seconds until a flight from `from` with `launch` comes down through height `y` (NAN if never).
static func descent_time(from: Vector3, launch: Vector3, gravity: float, y: float) -> float:
	var disc := launch.y * launch.y - 2.0 * gravity * (y - from.y)
	if disc < 0.0:
		return NAN
	return (launch.y + sqrt(disc)) / gravity


## True when a character launched from `from` with `launch` under `gravity` flies to `to` without
## touching the terrain: segments every STEP metres at the feet, the chest and the head, and at
## the feet and chest SIDE to either side, until it comes down to LANDING_CHECK above the landing height; the head
## stays below `ceiling`; the flight lasts at most MAX_FLIGHT.
static func flight_clear(geometry: GenGeometry, from: Vector3, launch: Vector3, to: Vector3, gravity: float, ceiling: float, ctx: GenContext = null) -> bool:
	var landing := descent_time(from, launch, gravity, to.y)
	var stop := descent_time(from, launch, gravity, to.y + LANDING_CHECK)
	if is_nan(landing) or is_nan(stop) or landing > MAX_FLIGHT:
		return false
	var apex_t := maxf(launch.y / gravity, 0.0)
	var apex := from.y + launch.y * apex_t - 0.5 * gravity * apex_t * apex_t
	if apex + HEAD > ceiling:
		return false
	var fastest := Vector2(launch.x, launch.z).length() + maxf(absf(launch.y), absf(launch.y - gravity * landing))
	var dt := STEP / maxf(fastest, 1.0)
	var side := Vector3(-launch.z, 0.0, launch.x).normalized() * SIDE
	var offsets: Array[Vector3] = [Vector3.UP * FEET, Vector3.UP * CHEST, Vector3.UP * HEAD, Vector3.UP * FEET + side, Vector3.UP * FEET - side,
		Vector3.UP * CHEST + side, Vector3.UP * CHEST - side]
	var prev := from
	var t := 0.0
	while t < stop:
		t = minf(t + dt, stop)
		var next := from + launch * t + Vector3.DOWN * 0.5 * gravity * t * t
		for offset in offsets:
			if ctx != null and not ctx.work():
				return false
			if not geometry.segment_hit(prev + offset, next + offset).is_empty():
				return false
		prev = next
	return true


## Regions a pad may send players to besides the main region: at least TARGET_CELLS usable
## cells, the main region reached again without upgrades (GenReach return mode SKILLED or
## easier), in region order (deterministic).
static func landing_regions(reach: GenReach) -> PackedInt32Array:
	var out := PackedInt32Array()
	for region in reach.region_size.size():
		if region != reach.main_region and reach.region_size[region] >= TARGET_CELLS and reach.return_mode[region] <= GenReach.SKILLED:
			out.append(region)
	return out


## The usable open-sky top layer at `p` if it belongs to `region`, otherwise -1.
static func landing_layer(grid: GenWalkGrid, reach: GenReach, p: Vector2, region: int) -> int:
	var cell := grid.cell_at(p)
	var layer := grid.top_layer(cell) if cell >= 0 else -1
	if layer < 0 or grid.usable[layer] == 0 or not grid.open_sky(layer) or reach.region_of_layer(layer) != region:
		return -1
	return layer


## True when every cell within LANDING_RADIUS of `layer` has a usable open-sky top layer of its
## component within LANDING_STEP of its height.
static func landing_area_ok(grid: GenWalkGrid, layer: int) -> bool:
	var height := grid.layer_height[layer]
	var component := grid.component[layer]
	for i in grid.cells_within(grid.center(grid.layer_cell[layer]), LANDING_RADIUS):
		var top := grid.top_layer(i)
		if top < 0 or grid.usable[top] == 0 or grid.component[top] != component or not grid.open_sky(top) or absf(grid.layer_height[top] - height) > LANDING_STEP:
			return false
	return true


## The pad's ground at `c` (`level`) is a usable top layer of the main region.
static func _on_main(grid: GenWalkGrid, reach: GenReach, c: Vector2, level: float) -> bool:
	var cell := grid.cell_at(c)
	var layer := grid.top_layer(cell) if cell >= 0 else -1
	return layer >= 0 and grid.usable[layer] == 1 and absf(grid.layer_height[layer] - level) < 0.05 and reach.region_of_layer(layer) == reach.main_region


## A pad at `c` keeps clear of the landing areas of the pads placed before it.
static func _clear_of_landings(features: Array, c: Vector2) -> bool:
	for record: Dictionary in FeatureKit.of_kind(features, "pad"):
		var target: Vector3 = record["target"]
		if c.distance_to(Vector2(target.x, target.z)) < pad_reach() + LANDING_RADIUS + FEATURE_GAP:
			return false
	return true


static func _clear_of_spawns(spawns: Array, c: Vector2, gap: float) -> bool:
	for spawn: Dictionary in spawns:
		var at: Vector3 = spawn["position"]
		if c.distance_to(Vector2(at.x, at.z)) < gap:
			return false
	return true


## The landing point keeps clear of lava, every feature (pads included) and every spawn.
static func _landing_clear(site: Dictionary, features: Array, spawns: Array, land: Vector3) -> bool:
	var p := Vector2(land.x, land.z)
	for pool: Dictionary in site["hazards"]:
		if HazardKit.horizontal_distance(pool, p) < LAVA_GAP + LANDING_RADIUS:
			return false
	for feature: Dictionary in features:
		var c: Vector3 = feature["center"]
		if p.distance_to(Vector2(c.x, c.z)) < GenFeatureStage.feature_reach(feature) + FEATURE_GAP + LANDING_RADIUS:
			return false
	return _clear_of_spawns(spawns, p, SPAWN_GAP)
