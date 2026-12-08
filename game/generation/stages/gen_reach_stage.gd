class_name GenReachStage
extends GenStage
## PBZ-086 (PROCEDURAL_GENERATION.md §5 "Validate routes with actual baseline movement under the
## selected gravity", §8 and §9, GEN-05, GEN-11; generation.md "Reachability and route tags"):
## validates the arena's reachability on its movement graph (GenReach over the walk grid of the
## spawn stage) and tags its regions with the easiest movement that reaches them (stage "reach",
## no random stream).
##   - Spawns: every slot stands on a usable top layer of the main region (its walking exit to the
##     main area and back to its refill station), inside its refill station: an independent check
##     of the spawn contract on the same model.
##   - Main region: holds at least MIN_MAIN_SHARE of the arena's usable surface (the common
##     fighting area is the arena, not a corner of it).
##   - Fragments: at most GenReach.MAX_REGIONS walkable regions.
##   - Traps: no region of TRAP_CELLS or more without an escape (a route back to the main region
##     at SKILLED or easier, or a void edge): a player dropped or knocked there must be able to
##     get back into the fight without an upgrade.
## The arena's gravity multiplier is the definition's `gravity` (1.0 until the gravity selection,
## PBZ-093). Writes `reach`: {gravity, regions: [{id "r<k>", tag, point, cells}] (regions of at
## least TAG_CELLS, in region order), shares {main, baseline, skilled, upgrade}} and leaves the
## graph in ctx.cache["reach"] for the placement stages (objectives, loot).
## PBZ-104: `evaluate` holds the analysis and checks; GenRouteStage runs them again on the final
## terrain with the portals' routes. The share "main" counts every region tagged walk (the main
## region and regions joined to it through portals both ways).

## Smallest main share of the usable surface, smallest trap that rejects and smallest region listed.
const MIN_MAIN_SHARE := 0.5
const TRAP_CELLS := 8
const TAG_CELLS := 16
## Listed regions at most (largest first would need a sort: the first in region order are kept).
const MAX_LISTED := 128


func _init() -> void:
	stage_name = "reach"


func run(ctx: GenContext) -> String:
	var main: Dictionary = ctx.definition.get("main_area", {})
	var spawns: Array = ctx.definition.get("spawns", [])
	var movement: Dictionary = ctx.values.get("movement", {})
	if spawns.is_empty() or not main.has("points"):
		return "spawns missing"
	if movement.is_empty():
		return "movement configuration missing"
	var grid: GenWalkGrid = ctx.cache.get("walk_grid")
	if grid == null:
		grid = GenWalkGrid.build(ctx.definition["terrain"], ctx.definition.get("hazards", []), ctx)
		if grid == null:
			return "work budget exhausted"
		ctx.cache["walk_grid"] = grid
	return evaluate(ctx, grid, [], "reach")


## The reachability analysis of `grid` with the transitions through `portals` and its checks
## (spawns, fragments, traps, main share): writes the record to the definition's `key` and the
## graph to ctx.cache[key] ("reach" here, "routes" for GenRouteStage). "" when every check holds,
## otherwise the rejection.
static func evaluate(ctx: GenContext, grid: GenWalkGrid, portals: Array, key: String) -> String:
	var main: Dictionary = ctx.definition.get("main_area", {})
	var spawns: Array = ctx.definition.get("spawns", [])
	var movement: Dictionary = ctx.values.get("movement", {})
	var main_component := grid.main_component(main)
	if main_component < 0:
		return "main area not walkable"
	var gravity := float(ctx.definition.get("gravity", 1.0))
	var reach := GenReach.analyze(grid, main_component, movement, gravity, ctx, portals)
	if reach == null:
		return "work budget exhausted"
	if reach.overflow:
		return "too fragmented (%d walkable regions)" % reach.region_size.size()
	ctx.cache[key] = reach
	for spawn: Dictionary in spawns:
		var problem := spawn_error(grid, reach, spawn)
		if problem != "":
			return problem
	var total := 0
	var by_tag := PackedInt32Array([0, 0, 0, 0, 0])
	for r in reach.region_size.size():
		total += reach.region_size[r]
		by_tag[reach.tag(r)] += reach.region_size[r]
		if not reach.escapable(r) and reach.region_size[r] >= TRAP_CELLS:
			return "trap region %d (%d m², %s) without an escape" % [r, roundi(reach.region_size[r] * GenWalkGrid.CELL * GenWalkGrid.CELL), reach.region_point[r]]
	var main_share := float(by_tag[GenReach.WALK]) / maxf(total, 1.0)
	if main_share < MIN_MAIN_SHARE:
		return "main region only %d %% of the usable surface" % roundi(main_share * 100.0)
	var listed: Array = []
	for r in reach.region_size.size():
		if reach.region_size[r] >= TAG_CELLS and listed.size() < MAX_LISTED:
			listed.append({"id": "r%d" % r, "tag": GenReach.MODE_NAMES[reach.tag(r)], "point": TerrainKit.qv(reach.region_point[r]), "cells": reach.region_size[r]})
	var shares := {}
	var running := 0
	for mode in range(GenReach.WALK, GenReach.UPGRADE + 1):
		running += by_tag[mode]
		shares[GenReach.MODE_NAMES[mode] if mode > GenReach.WALK else "main"] = TerrainKit.q(float(running) / maxf(total, 1.0))
	ctx.definition[key] = {"gravity": TerrainKit.q(gravity), "regions": listed, "shares": shares}
	ctx.note("%s: %d regions, %d transitions (%d through portals), main %.2f, baseline %.2f" % [key, reach.region_size.size(), reach.edge_from.size(),
		reach.portal_edges, main_share, float(shares["baseline"])])
	return ""


## Why spawn `spawn` breaks the contract on this model ("" when it holds): a usable open-sky top
## layer of the main region under it, inside its refill station.
static func spawn_error(grid: GenWalkGrid, reach: GenReach, spawn: Dictionary) -> String:
	var pos: Vector3 = spawn["position"]
	var cell := grid.cell_at(Vector2(pos.x, pos.z))
	var layer := grid.top_layer(cell) if cell >= 0 else -1
	if layer < 0 or grid.usable[layer] == 0 or not grid.open_sky(layer) or absf(grid.layer_height[layer] - (pos.y - GenSpawnStage.LIFT)) > 0.01:
		return "%s not on a usable open surface" % spawn["id"]
	if reach.region_of_layer(layer) != reach.main_region:
		return "%s has no walking exit to the main area" % spawn["id"]
	var refill: Dictionary = spawn["refill"]
	var box := AABB((refill["center"] as Vector3) - (refill["size"] as Vector3) * 0.5, refill["size"])
	if not box.has_point(pos + Vector3.UP * 0.1):
		return "%s outside its refill station" % spawn["id"]
	return ""
