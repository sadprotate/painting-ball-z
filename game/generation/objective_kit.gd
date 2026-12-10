class_name ObjectiveKit
extends RefCounted
## PBZ-105 (PROCEDURAL_GENERATION.md §10, GAME.md §10, BALANCE.md §9, GEN-12, OBJ-01; generation.md
## "Objective zones"): the scoring zones of an arena definition (`objectives`), placed by
## GenObjectiveStage and read by the arena (zone markers), the objective runtime (occupancy and
## contest, PBZ-106; activation, PBZ-107) and the HUD. Plain data, seed-derived, no mutable state:
##   - `mode`: MODES, indexed like BalanceIds.ObjectiveMode: "none" (a combat-only arena),
##     "single" (one stationary hill), "sequential" (one hill relocating through its locations on
##     a fixed schedule) or "multiple" (simultaneous hills);
##   - `period`: seconds each location of a sequential hill stays active (0 for the other modes);
##   - `zones`: [{`id` "zone<k>", `center` (the ground point at the zone's middle), `radius` (m),
##     `bottom` and `top` (world heights of its scoring cylinder), `order` (k: the activation order
##     of a sequential hill's locations, the placement order otherwise), `elevated` (on ground
##     raised above its surroundings: a roof, a plateau, a peak), `tag` (the route difficulty of
##     its ground from the main region: GenReach.MODE_NAMES, never "none")}].
## A zone is an upright cylinder: a position is inside when its horizontal distance to the centre
## is at most `radius` and its height lies within [`bottom`, `top`] (contains()). Activation is a
## pure function of the combat clock (active()): every zone of the other modes is active all
## round; the locations of a sequential hill take turns, location `order` active during
## [order × period, (order + 1) × period) of each cycle through all of them (PBZ-107: in whole
## milliseconds of the arena clock, turn_at() and next_move_ms()).

const MODES: Array[String] = ["none", "single", "sequential", "multiple"]
## Bounds a definition from the wire must respect (objectives_error).
const MAX_ZONES := 8
const MAX_RADIUS := 20.0
const MAX_HEIGHT := 40.0
const MAX_PERIOD := 600.0


## The record of a combat-only arena.
static func none() -> Dictionary:
	return {"mode": "none", "period": 0.0, "zones": []}


## A zone record (quantized like terrain pieces).
static func zone(id: String, center: Vector3, radius: float, bottom: float, top: float, order: int, elevated: bool, tag: String) -> Dictionary:
	return {"id": id, "center": TerrainKit.qv(center), "radius": TerrainKit.q(radius), "bottom": TerrainKit.q(bottom),
		"top": TerrainKit.q(top), "order": order, "elevated": elevated, "tag": tag}


## True when `pos` lies inside `zone`'s cylinder.
static func contains(zone_record: Dictionary, pos: Vector3) -> bool:
	var c: Vector3 = zone_record["center"]
	return (Vector2(pos.x - c.x, pos.z - c.z).length() <= float(zone_record["radius"])
		and pos.y >= float(zone_record["bottom"]) and pos.y <= float(zone_record["top"]))


## True when `zone_record` of `objectives` is active `seconds` into the combat phase.
static func active(objectives: Dictionary, zone_record: Dictionary, seconds: float) -> bool:
	var turn := turn_at(objectives, seconds * 1000.0)
	return turn < 0 or int(zone_record["order"]) == turn


## PBZ-107: a sequential hill's period in whole milliseconds (0 for the other modes and none).
static func period_ms(objectives: Dictionary) -> int:
	var count := (objectives.get("zones", []) as Array).size()
	var period := float(objectives.get("period", 0.0))
	if str(objectives.get("mode", "")) != "sequential" or not is_finite(period) or period <= 0.0 or count <= 0:
		return 0
	return roundi(period * 1000.0)


## PBZ-107: the `order` of a sequential hill's active location at arena clock `ms` (before 0: the
## first), or -1 for the other modes (every zone always active).
static func turn_at(objectives: Dictionary, ms: float) -> int:
	var step := period_ms(objectives)
	if step <= 0:
		return -1
	var at := maxf(ms, 0.0) if is_finite(ms) else 0.0
	return posmod(floori(at / float(step)), (objectives.get("zones", []) as Array).size())


## PBZ-107: the arena clock (ms) of a sequential hill's next relocation after `ms`; INF for the
## other modes.
static func next_move_ms(objectives: Dictionary, ms: float) -> float:
	var step := period_ms(objectives)
	if step <= 0:
		return INF
	var at := maxf(ms, 0.0) if is_finite(ms) else 0.0
	return float((floori(at / float(step)) + 1) * step)


## PBZ-107: the index (record order) of the zone with activation order `order`, or -1.
static func index_of_order(objectives: Dictionary, order: int) -> int:
	var zones: Array = objectives.get("zones", [])
	for i in zones.size():
		if int(zones[i]["order"]) == order:
			return i
	return -1


## "hill", "moving hill (3 spots)", "2 hills", or "" for a combat-only arena (diagnostics and
## the overview).
static func summary(objectives: Dictionary) -> String:
	var n := (objectives.get("zones", []) as Array).size()
	match str(objectives.get("mode", "none")):
		"single":
			return "hill"
		"sequential":
			return "moving hill (%d spots)" % n
		"multiple":
			return "%d hills" % n
	return ""


## "" for a valid objectives record, otherwise the reason (definitions from the wire: GeneratedArena.definition_error).
static func objectives_error(objectives: Variant) -> String:
	if not objectives is Dictionary:
		return "objectives malformed"
	var o: Dictionary = objectives
	var mode := str(o.get("mode", ""))
	var period: Variant = o.get("period")
	var zones: Variant = o.get("zones")
	if mode not in MODES or not (period is float or period is int) or not zones is Array:
		return "objectives malformed"
	var p := float(period)
	var listed: Array = zones
	if not is_finite(p) or p < 0.0 or p > MAX_PERIOD or listed.size() > MAX_ZONES:
		return "objectives out of range"
	var wanted: Vector2i = [Vector2i(0, 0), Vector2i(1, 1), Vector2i(2, MAX_ZONES), Vector2i(2, MAX_ZONES)][MODES.find(mode)]
	if listed.size() < wanted.x or listed.size() > wanted.y or (mode == "sequential") != (p > 0.0):
		return "objectives: %d zones and period %s do not fit mode %s" % [listed.size(), str(p), mode]
	var ids := {}
	var orders := {}
	for z: Variant in listed:
		var problem := _zone_error(z, listed.size())
		if problem != "":
			return problem
		var record: Dictionary = z
		if ids.has(record["id"]) or orders.has(int(record["order"])):
			return "objectives: zone id or order repeated"
		ids[record["id"]] = true
		orders[int(record["order"])] = true
	return ""


static func _zone_error(z: Variant, count: int) -> String:
	if not z is Dictionary:
		return "objectives: zone malformed"
	var record: Dictionary = z
	var id: Variant = record.get("id")
	if not id is String or (id as String).is_empty() or (id as String).length() > FeatureKit.MAX_ID_LENGTH:
		return "objectives: zone id invalid"
	var center: Variant = record.get("center")
	if not center is Vector3 or not (center as Vector3).is_finite():
		return "objectives: zone %s center invalid" % id
	var c: Vector3 = center
	if maxf(absf(c.x), maxf(absf(c.y), absf(c.z))) > TerrainKit.MAX_EXTENT:
		return "objectives: zone %s center out of range" % id
	for key: String in ["radius", "bottom", "top"]:
		var v: Variant = record.get(key)
		if not (v is float or v is int) or not is_finite(float(v)):
			return "objectives: zone %s %s invalid" % [id, key]
	var radius := float(record["radius"])
	var bottom := float(record["bottom"])
	var top := float(record["top"])
	if radius <= 0.0 or radius > MAX_RADIUS or bottom > c.y or top < c.y or top - bottom > MAX_HEIGHT:
		return "objectives: zone %s volume out of range" % id
	var order: Variant = record.get("order")
	if not order is int or int(order) < 0 or int(order) >= count:
		return "objectives: zone %s order invalid" % id
	if not record.get("elevated") is bool:
		return "objectives: zone %s elevated flag invalid" % id
	var tag := str(record.get("tag", ""))
	if tag not in GenReach.MODE_NAMES or tag == GenReach.MODE_NAMES[GenReach.NONE]:
		return "objectives: zone %s tag invalid" % id
	return ""
