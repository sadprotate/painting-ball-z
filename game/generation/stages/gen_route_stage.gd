class_name GenRouteStage
extends GenStage
## PBZ-104 (PROCEDURAL_GENERATION.md §7 "Validate unique IDs, valid destination transforms,
## sufficient clearance, readable entries and exits, and a safe route from each spawn", §9 "Account
## for ... portals where needed ... prove basic spawn exit and usable arena connectivity", §6
## "portal-heavy maps", GEN-05, GEN-10; generation.md "Routes through portals"): validates the
## routes of the finished arena when it has portals (stage "routes", the last; no random stream).
##   - Model: the walk grid of the final terrain (pads and portal frames included) with the floor
##     inside every portal's pocket closed (walking into an opening leads through the portal,
##     GenWalkGrid.build), and its movement graph with a walking transition through every portal
##     from the ground in front of it onto the ground in front of its exit (GenReach.analyze).
##   - Checks: those of the reach stage on this model (GenReachStage.evaluate: every spawn on the
##     main region, so its walking exit is not cut by a frame; fragments; no trap, a frame top or a
##     region opened by a portal included; main share), and per portal its entry and exit: usable
##     ground in front of it (front_region) on a region with a route there and back (tag not none).
## Writes `routes`: the reach record's form on the final model ({gravity, regions, shares}, its own
## region numbering; the share "main" counts the regions joined to the main region through portals
## both ways) plus `portals`: [{id, region, tag}] in portal order; the graph stays in
## ctx.cache["routes"] and its grid in ctx.cache["route_grid"] for later stages. The `reach`
## record (the terrain before pads and frames, which features' `region` refer to) is kept. Without
## portals nothing changes routes the reach stage validated: no record.


func _init() -> void:
	stage_name = "routes"


func run(ctx: GenContext) -> String:
	var features: Variant = ctx.definition.get("features")
	if not features is Array or not ctx.definition.has("terrain"):
		return "features missing"
	var portals := FeatureKit.of_kind(features, "portal")
	if portals.is_empty():
		ctx.note("routes: no portals")
		return ""
	if (ctx.values.get("movement", {}) as Dictionary).is_empty():
		return "movement configuration missing"
	var grid := GenWalkGrid.build(ctx.definition["terrain"], ctx.definition.get("hazards", []), ctx, portals)
	if grid == null:
		return "work budget exhausted"
	ctx.cache["route_grid"] = grid
	var problem := GenReachStage.evaluate(ctx, grid, portals, "routes")
	if problem != "":
		return problem
	var routes: GenReach = ctx.cache["routes"]
	var listed: Array = []
	for record: Dictionary in portals:
		var region := routes.front_region(record)
		if region < 0:
			return "%s has no usable ground in front" % record["id"]
		var tag := routes.tag(region)
		if tag == GenReach.NONE:
			return "%s stands off every route" % record["id"]
		listed.append({"id": record["id"], "region": "r%d" % region, "tag": GenReach.MODE_NAMES[tag]})
	(ctx.definition["routes"] as Dictionary)["portals"] = listed
	return ""
