class_name GenSpawnStage
extends GenStage
## PBZ-085 (PROCEDURAL_GENERATION.md §3 step 5 and §8 "Spawn and refill contract", GAME.md §9.3,
## GEN-05, EQ-07; generation.md "Spawn slots and refill stations"): places the arena's fixed spawn
## slots with their gas refill stations and respawn views (stream "spawns").
##   - Access: the arena's top surfaces on a walk grid (GenWalkGrid: walkable, outside lava, joined
##     by rises base movement manages both ways at every gravity); every spawn lies in the
##     component holding the main area, so its exit to the common fighting area and its way back to
##     the refill station need no upgrade, teammate or jump route (gravity-independent).
##   - Site: a gentle ground point whose pad (SPAWN_PAD around it) is usable, joined and within
##     PAD_RISE of it (standing capsule clear of walls, cover and edges: only open sky lies above
##     a top surface), at least LAVA_CLEARANCE from every lava footprint and (PBZ-094) at least
##     FEATURE_CLEARANCE beyond the reach of every ice sheet and water basin (rim and steps
##     included), so nobody respawns on ice, in water or on a rim.
##   - Slots: SLOTS (Session.SPAWN_COUNT) chosen by farthest-point order from a random first site
##     outside the main area (sites outside main radius + MAIN_GAP first, then any), at least
##     SPACING apart (MIN_SPACING when the arena is short of room); slot k is the k-th choice, so
##     any first n players get the n most spread slots. A candidate with fewer sites than the
##     generation player count is rejected.
##   - Each slot: `position` (ground + LIFT), `yaw` facing the nearest main-area point (Godot
##     forward −Z), `refill` box (REFILL_SIZE around the pad), `view` (respawn countdown camera
##     with a clear line of sight to the character).
## Writes `spawns`: [{id "spawn<k>", slot k, position, yaw, refill {center, size}, view}].

## Spawn slots per arena: the session's spawn indices (roster order modulo this).
const SLOTS := 8
## Site lattice (grid cells between candidate sites).
const SITE_STRIDE := 4
## Pad: radius that must be usable, joined and level within PAD_RISE; centre normal at least
## SITE_NORMAL_Y (about 20°).
const SPAWN_PAD := 1.5
const PAD_RISE := 0.3
const SITE_NORMAL_Y := 0.94
const LAVA_CLEARANCE := 4.0
const FEATURE_CLEARANCE := 2.0
## Preferred sites lie this far beyond the main area's radius.
const MAIN_GAP := 2.0
## Distance between slots (m); MIN_SPACING keeps refill stations apart when room is short.
const SPACING := 6.0
const MIN_SPACING := 4.5
## Random score jitter per site (m): varies layouts between seeds without spoiling the spread.
const JITTER := 1.5
## Marker height above the ground and refill station box (centred PAD_RISE below the pad's top
## so the whole pad lies inside it).
const LIFT := 0.05
const REFILL_SIZE := Vector3(4.0, 3.0, 4.0)
## Respawn view: behind and above the character, turned around it until the line of sight is
## clear; straight above as the last resort (only open sky lies above a top surface).
const VIEW_BACK := 4.5
const VIEW_UP := 2.5
const VIEW_TURNS: Array[float] = [0.0, 0.7854, -0.7854, 1.5708, -1.5708, 2.3562, -2.3562, 3.1416]
const VIEW_ABOVE := 6.0
## The respawn view looks at this point above the ground under the slot (the character's chest).
const VIEW_TARGET := 1.2


func _init() -> void:
	stage_name = "spawns"


func run(ctx: GenContext) -> String:
	var terrain: Array = ctx.definition.get("terrain", [])
	var main: Dictionary = ctx.definition.get("main_area", {})
	if terrain.is_empty() or not ctx.definition.has("hazards") or not main.has("points"):
		return "topology or hazards missing"
	var hazards: Array = ctx.definition["hazards"]
	var features: Array = ctx.definition.get("features", [])
	var grid := GenWalkGrid.build(terrain, hazards, ctx)
	if grid == null:
		return "work budget exhausted"
	ctx.cache["walk_grid"] = grid
	var main_component := grid.main_component(main)
	if main_component < 0:
		return "main area not walkable"
	var r := ctx.rng("spawns")
	# Sites: open-sky top layers of the main component on a lattice, preferred outside the main area.
	var sites := PackedInt32Array()
	var points := PackedVector3Array()
	var preferred := PackedByteArray()
	var main_radius := float(main.get("radius", 0.0))
	for iz in range(0, grid.nz, SITE_STRIDE):
		if not ctx.work(grid.nx):
			return "work budget exhausted"
		for ix in range(0, grid.nx, SITE_STRIDE):
			var layer := grid.top_layer(iz * grid.nx + ix)
			if layer < 0 or grid.component[layer] != main_component or not _site_ok(grid, layer, hazards, features):
				continue
			sites.append(layer)
			points.append(grid.point(layer))
			preferred.append(1 if _main_distance(grid.center(grid.layer_cell[layer]), main) >= main_radius + MAIN_GAP else 0)
	var players := ctx.descriptor.players
	if sites.is_empty():
		return "no spawn site for %d players" % players
	# Farthest-point order from a random first site (preferred if any), with a per-site jitter.
	var salt := r.next_u32()
	var preferred_count := preferred.count(1)
	var first := r.range_int(0, (preferred_count if preferred_count > 0 else sites.size()) - 1)
	for s in sites.size():
		if preferred_count == 0 or preferred[s] == 1:
			if first == 0:
				first = s
				break
			first -= 1
	var chosen := PackedInt32Array([first])
	var nearest := PackedFloat32Array()
	nearest.resize(sites.size())
	nearest.fill(INF)
	_update_nearest(nearest, points, points[first])
	for spacing: float in [SPACING, MIN_SPACING]:
		for only_preferred: bool in [true, false]:
			while chosen.size() < SLOTS:
				if not ctx.work(sites.size()):
					return "work budget exhausted"
				var best := -1
				var best_score := -INF
				for s in sites.size():
					if nearest[s] < spacing or (only_preferred and preferred[s] == 0):
						continue
					var score := nearest[s] + _jitter(salt, s)
					if score > best_score:
						best_score = score
						best = s
				if best < 0:
					break
				chosen.append(best)
				_update_nearest(nearest, points, points[best])
	if chosen.size() < maxi(players, 2):
		return "only %d spawn sites for %d players" % [chosen.size(), players]
	var spawns: Array = []
	for k in chosen.size():
		spawns.append(_slot(grid, sites[chosen[k]], k, main))
	ctx.definition["spawns"] = spawns
	ctx.note("spawns: %d slots (%d sites, %d preferred)" % [spawns.size(), sites.size(), preferred_count])
	return ""


## A usable site at open-sky layer `layer`: gentle ground, a level pad of open-sky layers of the
## same component around it, clear of lava.
static func _site_ok(grid: GenWalkGrid, layer: int, hazards: Array, features: Array) -> bool:
	if grid.usable[layer] == 0 or not grid.open_sky(layer) or grid.layer_normal[layer] < SITE_NORMAL_Y:
		return false
	var c := grid.center(grid.layer_cell[layer])
	var h := grid.layer_height[layer]
	for j in grid.cells_within(c, SPAWN_PAD):
		var b := grid.top_layer(j)
		if b < 0 or not grid.open_sky(b) or grid.component[b] != grid.component[layer] or absf(grid.layer_height[b] - h) > PAD_RISE:
			return false
	for hazard: Dictionary in hazards:
		if HazardKit.horizontal_distance(hazard, c) < LAVA_CLEARANCE:
			return false
	for feature: Dictionary in features:
		var at: Vector3 = feature["center"]
		if c.distance_to(Vector2(at.x, at.z)) < GenFeatureStage.feature_reach(feature) + FEATURE_CLEARANCE:
			return false
	return true


static func _main_distance(c: Vector2, main: Dictionary) -> float:
	var best := INF
	for p: Vector3 in main["points"]:
		best = minf(best, c.distance_to(Vector2(p.x, p.z)))
	return best


static func _update_nearest(nearest: PackedFloat32Array, points: PackedVector3Array, chosen: Vector3) -> void:
	for s in points.size():
		nearest[s] = minf(nearest[s], points[s].distance_to(chosen))


## Deterministic jitter in [0, JITTER) for site `s` (integer mixing of the stream's salt).
static func _jitter(salt: int, s: int) -> float:
	var x := (salt ^ ((s + 1) * 0x9E3779B1)) & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	x = x ^ (x >> 16)
	return float(x) / 4294967296.0 * JITTER


## The record of slot `k` at layer `layer`.
static func _slot(grid: GenWalkGrid, layer: int, k: int, main: Dictionary) -> Dictionary:
	var ground := grid.point(layer)
	var c := Vector2(ground.x, ground.z)
	var target := c
	var best := INF
	for p: Vector3 in main["points"]:
		var d := c.distance_to(Vector2(p.x, p.z))
		if d < best:
			best = d
			target = Vector2(p.x, p.z)
	var facing := (target - c).normalized() if best > 1.0 else Vector2(0.0, -1.0)
	var yaw := atan2(-facing.x, -facing.y)
	var refill_center := ground + Vector3(0.0, REFILL_SIZE.y * 0.5 - PAD_RISE, 0.0)
	return {"id": "spawn%d" % k, "slot": k, "position": TerrainKit.qv(ground + Vector3(0.0, LIFT, 0.0)), "yaw": TerrainKit.q(yaw),
		"refill": {"center": TerrainKit.qv(refill_center), "size": REFILL_SIZE},
		"view": TerrainKit.qv(_view(grid, ground, facing))}


## A respawn camera position with a clear line of sight to the character's chest.
static func _view(grid: GenWalkGrid, ground: Vector3, facing: Vector2) -> Vector3:
	var chest := ground + Vector3(0.0, VIEW_TARGET, 0.0)
	for turn: float in VIEW_TURNS:
		var back := (-facing).rotated(turn) * VIEW_BACK
		var eye := ground + Vector3(back.x, VIEW_UP, back.y)
		var below: Variant = grid.geometry.ground_at(eye.x, eye.z, eye.y + 40.0, eye.y - 0.3)
		if below != null and (below as Vector3).y > eye.y - 1.0:
			continue
		if grid.geometry.segment_hit(eye, chest).is_empty() and grid.geometry.segment_hit(chest, eye).is_empty():
			return eye
	return ground + Vector3(0.05, VIEW_ABOVE, 0.05)
