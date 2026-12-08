class_name GenCollapseStage
extends GenStage
## PBZ-098 (PROCEDURAL_GENERATION.md §6 "Breaking platforms: predetermined environmental trigger;
## not damaged by paintballs" and "Collapsing platforms: defined collapse behavior;
## recovery/reappearance only if configured", GAME.md §9.2, GEN-09; generation.md "Breaking and
## collapsing bridges"): places collapse bridges after the moving platforms (stage "collapses",
## stream "collapses") as FeatureKit records (kind "collapse", appended to `features`). A bridge is
## a straight row of tiles WIDTH wide across a gap between two docks, where a moving platform could
## shuttle (GenPlatformStage's docks, end gaps, swept path checks and clearances), so it occupies the
## volume a platform would sweep between the same ends. The generator may select none; the fallback
## places none.
##   - Docks: as a platform's (GenPlatformStage), but the bridge rises at most MAX_SLOPE per
##     horizontal metre (a walkable ramp; its tiles pitch with it).
##   - Tiles: the bridge from edge to edge in equal tiles of at most TILE_LENGTH, counted on the
##     record's own quantized ends (PBZ-105: a length of exactly n × TILE_LENGTH is n tiles).
##   - Trigger: a share of the bridges (collapse_timer_share) collapse whole on a fixed schedule
##     ("timer": first warning and the stand between collapses drawn from collapse_up_range), the
##     others break tile by tile under a player ("step"). Every bridge shakes
##     collapse_warning_seconds before giving way and stands up again after collapse_reset_seconds
##     (never with 0).
##   - Step tiles in one arena stay within MAX_STEP_TILES (Collapses.MAX_TRIGGERS: the host's
##     replicated triggers fit one packet).
## Bridges add no terrain pieces (CollapseBridge bodies at runtime) and leave region tags unchanged:
## optional routes, so mandatory routes never depend on a tile that can give way. Reads
## ctx.cache["walk_grid"] and ["reach"].

## Bridge width and tile thickness: a platform's slab, so GenPlatformStage's swept checks apply.
const WIDTH := GenPlatformStage.SIDE
const THICKNESS := GenPlatformStage.THICKNESS
## Surface (not stable ground for fall attribution, BALANCE.md §7.1) and material.
const SURFACE := "crumble"
const MATERIAL := "rock"
## Longest tile along the bridge (m).
const TILE_LENGTH := 2.0
## Tile count tolerance: a quantized length within this share of a tile above a multiple of
## TILE_LENGTH does not add a tile.
const TILE_EPSILON := 0.0001
## Largest rise per horizontal metre of the bridge.
const MAX_SLOPE := 0.25
## Step-triggered tiles in one arena at most (Collapses.MAX_TRIGGERS).
const MAX_STEP_TILES := 64
## At most one bridge per this many metres of diameter (plus one), capped by collapse_max_units.
const DIAMETER_PER_BRIDGE := 40.0
## Near docks tried per bridge; far docks checked per direction.
const TRIES := 40
const PATH_CHECKS := 3


func _init() -> void:
	stage_name = "collapses"


func run(ctx: GenContext) -> String:
	var features: Variant = ctx.definition.get("features")
	var spawns: Array = ctx.definition.get("spawns", [])
	var size: Dictionary = ctx.definition.get("size", {})
	if not features is Array or spawns.is_empty() or not size.has("diameter"):
		return "features or spawns missing"
	if ctx.fallback:
		ctx.note("collapses: none (fallback)")
		return ""
	var chance := float(ctx.values.get("collapse_chance", -1.0))
	var max_units := int(ctx.values.get("collapse_max_units", -1))
	var timer_share := float(ctx.values.get("collapse_timer_share", -1.0))
	var up_value: Variant = ctx.values.get("collapse_up_range")
	var warning := float(ctx.values.get("collapse_warning", -1.0))
	var reset := float(ctx.values.get("collapse_reset", -1.0))
	if chance < 0.0 or max_units < 0 or timer_share < 0.0 or not up_value is Vector2 or warning < 0.0 or reset < 0.0:
		return "collapse configuration incomplete"
	var grid: GenWalkGrid = ctx.cache.get("walk_grid")
	var reach: GenReach = ctx.cache.get("reach")
	if grid == null or reach == null:
		return "reach analysis missing"
	var up_range: Vector2 = up_value
	var r := ctx.rng("collapses")
	var want := r.chance(chance) and max_units > 0
	var target_count := r.range_int(1, clampi(1 + int(float(size["diameter"]) / DIAMETER_PER_BRIDGE), 1, maxi(max_units, 1))) if want else 0
	if target_count == 0:
		ctx.note("collapses: none")
		return ""
	var listed: Array = features
	var site := GenFeatureStage.site_of(ctx, grid.geometry)
	var docks := GenPlatformStage.dock_layers(grid, reach)
	var regions := {reach.main_region: true}
	for region in GenPadStage.landing_regions(reach):
		regions[region] = true
	var placed := 0
	var step_tiles := 0
	for n in target_count:
		var rng := r.fork("bridge %d" % n)
		var timer := rng.chance(timer_share)
		var first := rng.range_float(up_range.x, up_range.y) if timer else 0.0
		var up := rng.range_float(up_range.x, up_range.y) if timer else 0.0
		var tile_room := MAX_STEP_TILES - step_tiles if not timer else FeatureKit.MAX_COLLAPSE_TILES
		var done := false
		for attempt in TRIES:
			if done or docks.is_empty():
				break
			if not ctx.work():
				return "work budget exhausted"
			var layer := docks[rng.range_int(0, docks.size() - 1)]
			var start_direction := rng.range_int(0, GenPlatformStage.DIRECTIONS.size() - 1)
			for k in GenPlatformStage.DIRECTIONS.size():
				var d := GenPlatformStage.DIRECTIONS[(start_direction + k) % GenPlatformStage.DIRECTIONS.size()]
				var record := _bridge(ctx, site, grid, reach, regions, layer, d, listed, spawns, "timer" if timer else "step", tile_room,
					warning, reset, first, up, "bridge%d" % placed)
				if ctx.exhausted():
					return "work budget exhausted"
				if not record.is_empty():
					listed.append(record)
					placed += 1
					if not timer:
						step_tiles += int(record["tiles"])
					done = true
					break
	var problem := FeatureKit.features_error(listed)
	if problem != "":
		return problem
	ctx.note("collapses: %d of %d (%d step tiles)" % [placed, target_count, step_tiles])
	return ""


## One bridge from the dock `layer` in direction `d`, or {} when none fits: the nearest far dock
## along the line (at most PATH_CHECKS checked) within MAX_SLOPE and `tile_room` tiles, whose swept
## volume is clear.
func _bridge(ctx: GenContext, site: Dictionary, grid: GenWalkGrid, reach: GenReach, regions: Dictionary, layer: int, d: Vector2,
		listed: Array, spawns: Array, trigger: String, tile_room: int, warning: float, reset: float, first: float, up: float, id: String) -> Dictionary:
	var c := grid.center(grid.layer_cell[layer])
	var h := grid.layer_height[layer]
	var near_area := c - d * GenPlatformStage.DOCK_BACK
	if (not GenPlatformStage.edge_toward(grid, layer, d) or not GenPlatformStage.dock_area_ok(grid, layer, near_area)
			or not GenPlatformStage.dock_clear(site, listed, spawns, near_area)):
		return {}
	var half := WIDTH * 0.5
	var near_gap := GenPlatformStage.end_gap(grid, c, h, d)
	if is_nan(near_gap):
		return {}
	var near_edge := c + d * near_gap
	var checks := 0
	var s := GenPlatformStage.LENGTH.x
	while s <= GenPlatformStage.LENGTH.y + 0.001 and checks < PATH_CHECKS:
		if not ctx.work():
			return {}
		var dock := near_edge + d * (s + WIDTH + GenPlatformStage.DOCK_GAP)
		s += GenWalkGrid.CELL
		var far := GenPlatformStage.far_dock(grid, reach, regions, dock, h, -d)
		if far < 0:
			continue
		var far_c := grid.center(grid.layer_cell[far])
		var far_area := far_c + d * GenPlatformStage.DOCK_BACK
		if not GenPlatformStage.dock_area_ok(grid, far, far_area) or not GenPlatformStage.dock_clear(site, listed, spawns, far_area):
			continue
		checks += 1
		var far_h := grid.layer_height[far]
		var far_gap := GenPlatformStage.end_gap(grid, far_c, far_h, -d)
		if is_nan(far_gap):
			continue
		var far_edge := far_c - d * far_gap
		var span := near_edge.distance_to(far_edge)
		if span < GenPlatformStage.LENGTH.x + WIDTH or absf(far_h - h) > span * MAX_SLOPE:
			continue
		var from := Vector3(near_edge.x, h, near_edge.y)
		var to := Vector3(far_edge.x, far_h, far_edge.y)
		var tiles := ceili(TerrainKit.qv(from).distance_to(TerrainKit.qv(to)) / TILE_LENGTH - TILE_EPSILON)
		if tiles > mini(tile_room, FeatureKit.MAX_COLLAPSE_TILES):
			continue
		# The volume a platform sweeps between slab centres half a width inside both edges, on the
		# bridge's own line (FeatureKit.sweep_ends).
		var inner := FeatureKit.inset_ends(from, to, half)
		var inner_near := inner[0]
		var inner_far := inner[1]
		if (not GenPlatformStage.path_away(listed, spawns, inner_near, inner_far)
				or not GenPlatformStage.path_clear(grid, site["geo"], inner_near, inner_far, ctx)):
			continue
		var record := FeatureKit.collapse(id, trigger, from, to, WIDTH, THICKNESS, tiles, warning, reset, first, up,
			"r%d" % reach.region_of_layer(far))
		if FeatureKit.feature_error(record) == "":
			return record
	return {}
