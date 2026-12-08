class_name GenPortalStage
extends GenStage
## PBZ-100 (PROCEDURAL_GENERATION.md §7 "Portals are arena features, not player abilities.
## Generate stable link pairs or a clearly specified deterministic network", §6 "Portals",
## GAME.md §9.2, GEN-10; generation.md "Portals"): places portal groups after the collapse bridges
## (stage "portals", stream "portals") as FeatureKit records (kind "portal", appended to
## `features`) plus their frames (appended to `terrain`). The generator may select none; the
## fallback places none.
##   - Topology: with `portal_chance`, 1 to min(1 + diameter / DIAMETER_PER_GROUP,
##     `portal_max_groups`) groups. PBZ-104: with `portal_heavy_chance` such an arena is
##     portal-heavy instead: half to all of min(1 + diameter / HEAVY_DIAMETER_PER_GROUP,
##     `portal_heavy_groups`) groups (dense networks over the whole arena, fewer where sites
##     lack). Each group a pair (two portals leading to each other) or, with
##     `portal_ring_share`, a ring of RING_SIZE (A → B → C → A). Ids "portal<k>" in placement
##     order, a group's members consecutive, each linking to the next and the last to the first.
##   - Sites: a random interior cell of the walk grid (usable, open sky, not at a ground edge) of
##     the chosen region (candidate_layers), any yaw. Like a fan's site (GenFeatureStage.rect_level)
##     but on any level surface, natural ground, floors and roofs alike: level ground under the
##     frame and the PortalKit.FRONT area in front of the opening plus MARGIN
##     (PortalKit.footprint), clear of lava, other features (platform and bridge paths included),
##     access points and raised pieces; SPAWN_GAP beyond its reach from every spawn and FLIGHT_GAP
##     beyond every launch pad's flight line.
##   - Regions: the ground at the sill and in front of the opening is usable ground of one reach
##     region. The first member of a group stands on the main region (everyone walks to it); the
##     others on the main region or, preferably, on a region with a way back without dying
##     (GenPadStage.landing_regions: roofs, ledges, islands). Members of a group stand SEPARATION
##     apart.
##   - A group whose members do not all find a site is tried again from its first member, at most
##     GROUP_TRIES times, then dropped whole: no portal without an exit.
## The frames (PortalKit.frame_boxes: two posts, a lintel and a back slab; SURFACE, MATERIAL) come
## after the reach analysis, on level ground clear of access points; GenRouteStage (PBZ-104)
## validates the finished arena's routes, portals included. Reads ctx.cache["walk_grid"] and
## ["reach"].

const SURFACE := "metal"
const MATERIAL := "accent"
## Level ground around the footprint (m).
const MARGIN := 1.0
## Gaps beyond the portal's reach (m): to spawns and to launch pad flight lines (beyond their half
## trigger side).
const SPAWN_GAP := 4.0
const FLIGHT_GAP := 1.5
## Least distance between the members of one group (m).
const SEPARATION := 12.0
const RING_SIZE := 3
## At most one group per this many metres of diameter (plus one), capped by portal_max_groups.
const DIAMETER_PER_GROUP := 45.0
## PBZ-104: the same for portal-heavy arenas.
const HEAVY_DIAMETER_PER_GROUP := 20.0
## Sites tried per member: the first half off the main region (members after the first).
const TRIES := 40
## Rounds of a group (each from a new first site) before it is dropped.
const GROUP_TRIES := 3
## The walk grid's ground at a site matches the site's level within this (m).
const GROUND_MATCH := 0.05


func _init() -> void:
	stage_name = "portals"


func run(ctx: GenContext) -> String:
	var features: Variant = ctx.definition.get("features")
	var spawns: Array = ctx.definition.get("spawns", [])
	var bounds: Dictionary = ctx.definition.get("bounds", {})
	var size: Dictionary = ctx.definition.get("size", {})
	if not features is Array or spawns.is_empty() or not bounds.has("size") or not size.has("diameter"):
		return "features or spawns missing"
	if ctx.fallback:
		ctx.note("portals: none (fallback)")
		return ""
	var chance := float(ctx.values.get("portal_chance", -1.0))
	var max_groups := int(ctx.values.get("portal_max_groups", -1))
	var ring_share := float(ctx.values.get("portal_ring_share", -1.0))
	var heavy_chance := float(ctx.values.get("portal_heavy_chance", -1.0))
	var heavy_groups := int(ctx.values.get("portal_heavy_groups", -1))
	if chance < 0.0 or max_groups < 0 or ring_share < 0.0 or heavy_chance < 0.0 or heavy_groups < 0:
		return "portal configuration incomplete"
	var grid: GenWalkGrid = ctx.cache.get("walk_grid")
	var reach: GenReach = ctx.cache.get("reach")
	if grid == null or reach == null:
		return "reach analysis missing"
	var r := ctx.rng("portals")
	var want := r.chance(chance) and max_groups > 0
	var heavy := want and heavy_groups > 0 and r.chance(heavy_chance)
	var target_count := 0
	if heavy:
		var cap := clampi(1 + int(float(size["diameter"]) / HEAVY_DIAMETER_PER_GROUP), 1, heavy_groups)
		target_count = r.range_int(maxi(1, ceili(cap * 0.5)), cap)
	elif want:
		target_count = r.range_int(1, clampi(1 + int(float(size["diameter"]) / DIAMETER_PER_GROUP), 1, maxi(max_groups, 1)))
	if target_count == 0:
		ctx.note("portals: none")
		return ""
	var listed: Array = features
	var site := GenFeatureStage.site_of(ctx, grid.geometry)
	var away := GenPadStage.landing_regions(reach)
	var candidates := candidate_layers(grid, reach, away)
	if not candidates.has(reach.main_region):
		ctx.note("portals: no ground for them")
		return ""
	var placed := 0
	var groups := 0
	var rings := 0
	var off_main := 0
	for n in target_count:
		var rng := r.fork("group %d" % n)
		var members := RING_SIZE if rng.chance(ring_share) else 2
		if placed + members > FeatureKit.MAX_PORTALS:
			break
		var group: Array = []
		for round_index in GROUP_TRIES:
			for k in members:
				var record := _site(ctx, site, grid, reach, candidates, listed, spawns, group, rng, "portal%d" % (placed + k), k == 0)
				if ctx.exhausted():
					return "work budget exhausted"
				if record.is_empty():
					break
				group.append(record)
				listed.append(record)
			if group.size() == members:
				break
			listed.resize(listed.size() - group.size())
			group.clear()
		if group.size() < members:
			continue
		for k in members:
			(group[k] as Dictionary)["link"] = str(group[(k + 1) % members]["id"])
			if str(group[k]["region"]) != "r%d" % reach.main_region:
				off_main += 1
		placed += members
		groups += 1
		if members == RING_SIZE:
			rings += 1
	var terrain: Array = ctx.definition["terrain"]
	for record: Dictionary in FeatureKit.of_kind(listed, "portal"):
		terrain.append_array(frame_pieces(record))
	var problem := FeatureKit.features_error(listed)
	if problem == "":
		problem = TerrainKit.terrain_error(terrain)
	if problem == "":
		problem = GenHazardStage.boundary_error(terrain, bounds)
	if problem != "":
		return problem
	ctx.note("portals: %d of %d groups (%d rings)%s, %d portals, %d off the main region" % [groups, target_count, rings, " portal-heavy" if heavy else "",
		placed, off_main])
	return ""


## A site for the next member of `group`, or {}: the record with its level, region tag and an
## empty link.
func _site(ctx: GenContext, site: Dictionary, grid: GenWalkGrid, reach: GenReach, candidates: Dictionary, listed: Array, spawns: Array,
		group: Array, rng: GenRandom, id: String, first: bool) -> Dictionary:
	var opening := Vector3(PortalKit.WIDTH, PortalKit.HEIGHT, PortalKit.POCKET)
	var regions: Array = candidates.keys()
	regions.sort()
	regions.erase(reach.main_region)
	for attempt in TRIES:
		if not ctx.work():
			return {}
		var region := reach.main_region
		if not first and attempt * 2 < TRIES and not regions.is_empty():
			region = int(regions[rng.range_int(0, regions.size() - 1)])
		var layers: Array = candidates[region]
		var c := grid.center(grid.layer_cell[int(layers[rng.range_int(0, layers.size() - 1)])])
		var yaw := rng.range_float(-PI, PI)
		var probe := FeatureKit.portal(id, Vector3(c.x, 0.0, c.y), opening, yaw, "", "")
		var foot := PortalKit.footprint(probe)
		var level := GenFeatureStage.rect_level(site, probe, foot.size * 0.5 + Vector2.ONE * MARGIN, listed, false, foot.get_center(), false)
		if is_nan(level):
			continue
		var record := FeatureKit.portal(id, Vector3(c.x, level, c.y), opening, yaw, "", "")
		var front := PortalKit.frame(record) * Vector3(0.0, 0.0, PortalKit.FRONT * 0.5)
		if region_at(grid, reach, c, level) != region or region_at(grid, reach, Vector2(front.x, front.z), level) != region:
			continue
		var own := GenFeatureStage.site_reach(record)
		if not GenPadStage._clear_of_spawns(spawns, c, own + SPAWN_GAP) or not clear_of_flights(listed, c, own):
			continue
		var apart := true
		for member: Dictionary in group:
			apart = apart and (member["center"] as Vector3).distance_to(record["center"]) >= SEPARATION
		if not apart:
			continue
		record["region"] = "r%d" % region
		return record
	return {}


## The candidate sites by reach region (an Array of layers each): the usable open-sky top layers
## away from ground edges of the main region and of the regions in `away`, in layer order (empty
## regions left out).
static func candidate_layers(grid: GenWalkGrid, reach: GenReach, away: PackedInt32Array) -> Dictionary:
	var out := {}
	for layer in grid.layer_height.size():
		if grid.usable[layer] != 1 or grid.layer_edge[layer] != 0 or not grid.open_sky(layer) or grid.top_layer(grid.layer_cell[layer]) != layer:
			continue
		var region := reach.region_of_layer(layer)
		if region != reach.main_region and region not in away:
			continue
		if not out.has(region):
			out[region] = []
		(out[region] as Array).append(layer)
	return out


## The reach region of the usable top layer at `p` if its ground is at `level`, otherwise -1.
static func region_at(grid: GenWalkGrid, reach: GenReach, p: Vector2, level: float) -> int:
	var cell := grid.cell_at(p)
	var layer := grid.top_layer(cell) if cell >= 0 else -1
	if layer < 0 or grid.usable[layer] != 1 or absf(grid.layer_height[layer] - level) > GROUND_MATCH:
		return -1
	return reach.region_of_layer(layer)


## A portal at `c` reaching `reach` keeps FLIGHT_GAP clear of every launch pad's flight line (the
## pad's flight stays over the line from the pad to its target, within half a trigger side).
static func clear_of_flights(features: Array, c: Vector2, reach: float) -> bool:
	for pad: Dictionary in FeatureKit.of_kind(features, "pad"):
		var from: Vector3 = pad["center"]
		var to: Vector3 = pad["target"]
		if GenPlatformStage.segment_distance(c, Vector2(from.x, from.z), Vector2(to.x, to.z)) < reach + GenPadStage.SIDE + FLIGHT_GAP:
			return false
	return true


## The terrain pieces of a portal's frame (PortalKit.frame_boxes), turned with it.
static func frame_pieces(record: Dictionary) -> Array:
	var f := PortalKit.frame(record)
	var yaw := float(record["yaw"])
	var pieces: Array = []
	for part: Array in PortalKit.frame_boxes(record):
		pieces.append(TerrainKit.box(f * (part[0] as Vector3), part[1], yaw, SURFACE, MATERIAL))
	return pieces
