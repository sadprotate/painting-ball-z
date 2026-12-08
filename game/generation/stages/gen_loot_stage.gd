class_name GenLootStage
extends GenStage
## PBZ-109 (PROCEDURAL_GENERATION.md §3 step 7 and §11, GAME.md §10, BALANCE.md §10.1, GEN-11,
## ECO-02; generation.md "Loot"): the arena's loot (stream "loot"), after the objectives, on the
## finished arena. Writes `loot` (LootKit).
##   - Budget: (`loot_budget` base + per player × generation players) × (1 ± variation), drawn first
##     (BalanceConfig.loot_budget_for, the formula's one definition).
##   - Plan, drawn before anything is placed (the stream's use does not depend on the terrain): a
##     parkour treasure with `loot_treasure_chance`, 0 to `loot_max_stashes` hidden stashes, 1 to
##     `loot_max_chests` chests (each a locker with LOCKER_CHANCE: the same reward, another look),
##     trimmed from the end (chests, then stashes, then the treasure) until it fits the budget; the
##     rest of the budget becomes loose money pickups (`loot_values`: loose, chest, stash, treasure).
##   - Sites: a lattice (SITE_STRIDE cells, wider on huge arenas: at most about MAX_SITES) of usable
##     layers of the reach model of the finished arena (the routes model with portals) whose region
##     has a route there and back (tag below NONE) and is escapable, clear of lava (LAVA_GAP), of
##     every feature's reach (FEATURE_GAP; moving platforms and bridges along their whole path), of
##     the spawn slots (SPAWN_GAP) and of the objective zones (ZONE_GAP beyond their radius). So no
##     item lies inside geometry, outside the arena or on an unreachable surface. Site classes: EASY
##     (a walk or baseline route), HARD (a skilled or upgrade route, or raised above its
##     surroundings: a roof, a plateau, a peak), COVERED (under a ceiling: a roof, an arch, an
##     overhang), MAIN or OUTSKIRT (inside or outside the main area).
##   - Placement, in plan order: the treasure on a HARD site; a stash on a COVERED site, else on the
##     outskirts; chests on EASY ground, else anywhere; loose pickups on EASY ground (every third one
##     anywhere, so some lie on parkour routes), else anywhere. Each item at least ITEM_GAP from the
##     others; among the sites of a class the one farthest from the items so far (up to SPREAD) plus
##     a random jitter wins: loot spreads over the arena. A planned item with no fitting site pays
##     its value into the loose pickups; when sites run out, the arena has less loot (never
##     placed in invalid geometry to meet the budget). At most LootKit.MAX_ITEMS items.

## Site lattice (cells) and the most sites one arena considers.
const SITE_STRIDE := 2
const MAX_SITES := 6000
## Clearances (m).
const LAVA_GAP := 1.5
const FEATURE_GAP := 1.0
const SPAWN_GAP := 3.0
const ZONE_GAP := 1.0
const ITEM_GAP := 3.0
## Elevated sites (GenObjectiveStage's test) at this distance (m).
const ELEVATED_SPAN := 3.0
## A chest's chance to look like a locker (presentation only).
const LOCKER_CHANCE := 0.4
## Placement score: distance to the nearest item up to SPREAD, plus a jitter below JITTER (m).
const SPREAD := 12.0
const JITTER := 4.0

## Site flags.
const EASY := 1
const HARD := 2
const COVERED := 4
const MAIN := 8
const OUTSKIRT := 16

## Preference tiers per kind (flag masks a site must all have), best first.
const TIERS := {"treasure": [HARD], "stash": [COVERED, OUTSKIRT], "chest": [EASY, 0], "locker": [EASY, 0], "loose": [EASY, 0],
	"loose_any": [0]}


func _init() -> void:
	stage_name = "loot"


func run(ctx: GenContext) -> String:
	var values: Variant = ctx.values.get("loot_values")  # [loose, chest, stash, treasure]
	var rule: Variant = ctx.values.get("loot_budget")  # [base, per player, variation]
	var treasure_chance := float(ctx.values.get("loot_treasure_chance", -1.0))
	var max_stashes := int(ctx.values.get("loot_max_stashes", -1))
	var max_chests := int(ctx.values.get("loot_max_chests", -1))
	if not values is Array or (values as Array).size() != 4 or not rule is Array or (rule as Array).size() != 3 or treasure_chance < 0.0 \
			or max_stashes < 0 or max_chests < 0:
		return "loot configuration incomplete"
	var reach: GenReach = ctx.cache.get("routes", ctx.cache.get("reach"))
	if reach == null or not ctx.definition.get("spawns") is Array:
		return "reach model or spawns missing"
	var r := ctx.rng("loot")
	var budget := BalanceConfig.loot_budget_for(int(rule[0]), int(rule[1]), float(rule[2]), ctx.descriptor.players, r.next_float())
	var value_of := {"loose": int(values[0]), "chest": int(values[1]), "locker": int(values[1]), "stash": int(values[2]),
		"treasure": int(values[3])}
	var plan: Array[String] = []
	if r.chance(treasure_chance):
		plan.append("treasure")
	for k in r.range_int(0, max_stashes):
		plan.append("stash")
	for k in r.range_int(mini(1, max_chests), max_chests):
		plan.append("locker" if r.chance(LOCKER_CHANCE) else "chest")
	var salt := r.next_u32()
	var planned := 0
	for kind in plan:
		planned += int(value_of[kind])
	while planned > budget and not plan.is_empty():
		planned -= int(value_of[plan.pop_back()])
	var sites: Variant = _sites(ctx, reach)
	if sites == null:
		return "work budget exhausted"
	var points: PackedVector3Array = sites["point"]
	var nearest := PackedFloat32Array()
	nearest.resize(points.size())
	nearest.fill(INF)
	var items: Array = []
	var placed := 0
	var missed: PackedStringArray = []
	for kind in plan:
		var pick := _pick(ctx, sites, nearest, TIERS[kind], salt, items.size())
		if pick == -2:
			return "work budget exhausted"
		if pick < 0:
			missed.append(kind)
			continue
		_add(items, kind, pick, int(value_of[kind]), sites, nearest)
		placed += int(value_of[kind])
	var loose_value := int(value_of["loose"])
	var loose := (budget - placed) / loose_value if loose_value > 0 else 0
	for k in loose:
		if items.size() >= LootKit.MAX_ITEMS:
			break
		var pick := _pick(ctx, sites, nearest, TIERS["loose_any" if k % 3 == 2 else "loose"], salt, items.size())
		if pick == -2:
			return "work budget exhausted"
		if pick < 0:
			break
		_add(items, "loose", pick, loose_value, sites, nearest)
		placed += loose_value
	var record := LootKit.none()
	record["budget"] = budget
	record["items"] = items
	ctx.definition["loot"] = record
	var n := LootKit.counts(record)
	var flags: PackedByteArray = sites["flags"]
	var hard := 0
	var covered := 0
	for f in flags:
		hard += 1 if f & HARD else 0
		covered += 1 if f & COVERED else 0
	ctx.note("loot: %d items worth %d of %d (%d treasure, %d stash, %d chest, %d locker, %d loose; %d sites, %d hard, %d covered)%s" % [
		items.size(), placed, budget, n[4], n[3], n[1], n[2], n[0], points.size(), hard, covered,
		(" (no site for %s)" % ", ".join(missed)) if not missed.is_empty() else ""])
	return ""


## The candidate sites {layer, point, flags, tag} (packed, lattice order), or null when the work
## budget ran out.
static func _sites(ctx: GenContext, reach: GenReach) -> Variant:
	var grid := reach.grid
	var hazards: Array = ctx.definition.get("hazards", [])
	var features: Array = ctx.definition.get("features", [])
	var spawns: Array = ctx.definition["spawns"]
	var zones: Array = (ctx.definition.get("objectives", ObjectiveKit.none()) as Dictionary).get("zones", [])
	var main: Dictionary = ctx.definition.get("main_area", {})
	var main_radius := float(main.get("radius", 0.0))
	var stride := maxi(SITE_STRIDE, ceili(sqrt(float(grid.nx * grid.nz) / MAX_SITES)))
	var layers := PackedInt32Array()
	var points := PackedVector3Array()
	var flags := PackedByteArray()
	var tags := PackedByteArray()
	for iz in range(stride / 2, grid.nz, stride):
		if not ctx.work(grid.nx / stride + 1):
			return null
		for ix in range(stride / 2, grid.nx, stride):
			var i := iz * grid.nx + ix
			var c := grid.center(i)
			for layer in range(grid.cell_start[i], grid.cell_start[i + 1]):
				if grid.usable[layer] == 0:
					continue
				var region := reach.region_of_layer(layer)
				if region < 0:
					continue
				var tag := reach.tag(region)
				if tag == GenReach.NONE or not reach.escapable(region) or not _clear(c, hazards, features, spawns, zones):
					continue
				var flag := EASY if tag <= GenReach.BASELINE else 0
				if tag >= GenReach.SKILLED or GenObjectiveStage._elevated(grid, layer, ELEVATED_SPAN):
					flag |= HARD
				if not grid.open_sky(layer):
					flag |= COVERED
				flag |= MAIN if GenObjectiveStage._main_distance(c, main) <= main_radius else OUTSKIRT
				layers.append(layer)
				points.append(grid.point(layer))
				flags.append(flag)
				tags.append(tag)
	return {"layer": layers, "point": points, "flags": flags, "tag": tags}


## True when an item at x/z `c` keeps clear of lava, features, spawn slots and objective zones.
static func _clear(c: Vector2, hazards: Array, features: Array, spawns: Array, zones: Array) -> bool:
	for hazard: Dictionary in hazards:
		if HazardKit.horizontal_distance(hazard, c) < LAVA_GAP:
			return false
	for feature: Dictionary in features:
		if GenObjectiveStage.feature_distance(feature, c) < FEATURE_GAP:
			return false
	for spawn: Dictionary in spawns:
		var p: Vector3 = spawn["position"]
		if c.distance_to(Vector2(p.x, p.z)) < SPAWN_GAP:
			return false
	for zone: Dictionary in zones:
		var z: Vector3 = zone["center"]
		if c.distance_to(Vector2(z.x, z.z)) < float(zone["radius"]) + ZONE_GAP:
			return false
	return true


## The best site for item `k` by the first tier with a fitting site: -1 none, -2 the work budget ran
## out.
static func _pick(ctx: GenContext, sites: Dictionary, nearest: PackedFloat32Array, tiers: Array, salt: int, k: int) -> int:
	var flags: PackedByteArray = sites["flags"]
	var n := flags.size()
	for mask: int in tiers:
		if not ctx.work(n):
			return -2
		var best := -1
		var best_score := -INF
		for s in n:
			if (flags[s] & mask) != mask or nearest[s] < ITEM_GAP:
				continue
			var score := minf(nearest[s], SPREAD) + _jitter(salt, s, k)
			if score > best_score:
				best = s
				best_score = score
		if best >= 0:
			return best
	return -1


static func _add(items: Array, kind: String, pick: int, value: int, sites: Dictionary, nearest: PackedFloat32Array) -> void:
	var points: PackedVector3Array = sites["point"]
	var at := points[pick]
	items.append(LootKit.item(items.size(), kind, at, value, GenReach.MODE_NAMES[(sites["tag"] as PackedByteArray)[pick]]))
	for s in points.size():
		nearest[s] = minf(nearest[s], at.distance_to(points[s]))


## Deterministic jitter in [0, JITTER) for site `s` and item `k` (integer mixing of the salt).
static func _jitter(salt: int, s: int, k: int) -> float:
	var x := (salt ^ ((s + 1) * 0x9E3779B1) ^ ((k + 1) * 0x85EBCA6B)) & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	x = x ^ (x >> 16)
	return float(x) / 4294967296.0 * JITTER
