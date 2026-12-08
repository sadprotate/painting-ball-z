class_name FeatureKit
extends RefCounted
## PBZ-094/PBZ-095 (PROCEDURAL_GENERATION.md §6 "Ice", "Water", "Wind" and "Fans", GAME.md §9.2,
## GEN-08, MOV-10; generation.md "Ice and water", "Wind and fans"): the environmental feature records of arena definitions
## (`features`), placed by GenFeatureStage after the hazards and read by the spawn stage (clearance),
## the arena (water volumes and their look) and later placement stages (objectives, loot). A
## feature is plain data (signable, replicable, seed-derived, no mutable state):
##   - `id`: stable and unique in the arena ("ice0", "water0", … per kind in placement order);
##   - `kind`: KINDS;
##   - ice: `center` (x, z of the sheet's middle; y = its top surface), `points` (the sheet's world
##     x/z polygon). The sheet itself is a terrain piece (prism, surface "ice", material "ice"), so
##     its collision, its slippery floor (SurfaceDefinition.slippery, PBZ-022) and its look come
##     from the terrain like every other surface;
##   - water: `center` (x, z of the basin's middle; y = its floor), `size` (inner width along local
##     x, water depth, inner length along local z), `yaw` (radians about +Y). The stone rim and its
##     steps are terrain pieces; the water itself is a WaterVolume over the inner rectangle from the
##     floor to the water surface (gait and accelerations × water_movement_factor, drag, sink limit
##     and swim jumps, PBZ-022). No drowning and no damage.
##   - wind (PBZ-095): `center` (x, z of the zone's middle; y = the ground under it), `size` (width
##     along local x, height, length along local z), `yaw`, `strength` (m/s²). A ForceVolume over
##     the box pushes characters along the zone's local -z (FORWARD) axis; it has no pieces.
##   - fan (PBZ-095): `center` (x, z of the fan's middle; y = the top of its housing, where the
##     updraft starts), `size` (side along local x, updraft height, side along local z), `yaw`,
##     `strength` (m/s², upward). The housing is a terrain piece; the updraft a ForceVolume.
## Wind and fans act on players only, never on paintballs (GAME.md §9.2); strengths are clamped
## to BalanceConfig.fan_acceleration_range by ForceVolume at runtime.
##   - pad (PBZ-096, GenPadStage): `center` (x, z of the pad's middle; y = its top surface),
##     `size` (trigger side along local x, trigger height, side along local z), `yaw` (local -z
##     points at the target horizontally), `launch` (world launch velocity, m/s), `target` (the
##     landing point at the feet), `region` (the reach region "r<k>" of the landing area). The pad
##     itself is a terrain piece; the trigger a LaunchPad that replaces the velocity with `launch`.
##   - platform (PBZ-097, GenPlatformStage): a moving platform shuttling on a straight path between
##     two docks. `from` and `to` (the top centre at each end), `center` (the path's middle),
##     `size` (side along local x, thickness, side along local z), `yaw` (local -z along the path
##     horizontally), `move` (s from one end to the other), `dwell` (s resting at each end),
##     `offset` (s added to the arena clock: where in its cycle it starts), `region` (the reach
##     region "r<k>" of the far dock). Its motion is a pure function of the arena clock
##     (MatchPhases.arena_ms, platform_top): seed-derived, no mutable state; the platform itself is
##     a MovingPlatform body, not a terrain piece.
##   - collapse (PBZ-098, GenCollapseStage): a bridge of `tiles` equal tiles on a straight line
##     across a gap between two docks. `from` and `to` (the top centre of its two ends, at the dock
##     edges), `center` (its middle), `size` (width along local x, thickness, one tile's length
##     along the line), `yaw` (local -z along it horizontally; tiles also pitch with its slope),
##     `trigger` (COLLAPSE_TRIGGERS: "step", a breaking bridge: each tile gives way `warning` s
##     after a player first stands on it; "timer", a collapsing bridge: the whole bridge on a fixed
##     schedule, its first warning `first` s into the arena clock, standing `up` s between
##     collapses), `warning` (s it shakes before giving way), `reset` (s it stays down before it
##     reappears; 0: never), `first` and `up` (0 for "step"), `region` (the reach region of the far
##     dock). Its state is collapse_state: a pure function of the arena clock, and for "step" of each
##     tile's trigger time, the only mutable state, which the host decides and replicates
##     (Collapses). The tiles are CollapseBridge bodies, not terrain pieces; paintballs never break them.
##   - portal (PBZ-100, GenPortalStage): an upright opening in a frame on the ground, linked to
##     another portal. `center` (the middle of the sill, on the ground), `size` (opening width,
##     height, pocket depth), `yaw` (local -z is the way in; the opening faces local +z), `link`
##     (the id of the portal it leads to), `region` (the reach region "r<k>" of its ground). Its
##     geometry and transforms: PortalKit; the frame is terrain pieces. Every portal leads to
##     another and is the exit of exactly one (features_error): pairs and rings, seed-derived, no
##     mutable state (PortalNetwork).

const KINDS: Array[String] = ["ice", "water", "wind", "fan", "pad", "platform", "collapse", "portal"]
## Airflow kinds: a ForceVolume box over `center` (FeatureKit.airflow_transform).
const AIRFLOW: Array[String] = ["wind", "fan"]
const MAX_FEATURES := 64
## PBZ-100: portals in one arena at most (bounded traversal tests and portal views).
const MAX_PORTALS := 24
const MAX_POINTS := 24
const MIN_POINTS := 3
const MAX_ID_LENGTH := 32
## Water depth and basin size limits (m).
const MAX_DEPTH := 3.0
const MAX_SIDE := 40.0
## Airflow height and strength limits (m, m/s²).
const MAX_AIR_HEIGHT := 20.0
const MAX_STRENGTH := 100.0
## Launch speed limit of pad records (m/s).
const MAX_LAUNCH := 100.0
## PBZ-097 platform limits: side and thickness (m), path length (m), seconds per move and dwell,
## peak speed (m/s).
const MAX_PLATFORM_SIDE := 8.0
const MAX_PLATFORM_THICKNESS := 2.0
const PLATFORM_PATH := Vector2(0.5, 60.0)
const PLATFORM_MOVE := Vector2(0.5, 120.0)
const MAX_PLATFORM_DWELL := 60.0
const MAX_PLATFORM_SPEED := 20.0
## PBZ-098 collapse limits: triggers, tiles per bridge, bridge length (m), slope (rise per
## horizontal metre), warning and reset (s), schedule times (s), a timer bridge's shortest stand (s).
const COLLAPSE_TRIGGERS: Array[String] = ["step", "timer"]
const MAX_COLLAPSE_TILES := 32
const COLLAPSE_LENGTH := Vector2(1.0, 60.0)
const MAX_COLLAPSE_SLOPE := 0.5
const MAX_COLLAPSE_WARNING := 10.0
const MAX_COLLAPSE_RESET := 120.0
const MAX_COLLAPSE_TIME := 600.0
const MIN_COLLAPSE_UP := 0.5
## PBZ-098: collapse_state values: standing, shaking before it gives way, down (no collision).
enum Collapse { INTACT, WARNING, DOWN }


## An ice sheet record (quantized like terrain pieces).
static func ice(id: String, center: Vector3, points: Array) -> Dictionary:
	var quantized: Array = []
	for p: Vector2 in points:
		quantized.append(Vector2(TerrainKit.q(p.x), TerrainKit.q(p.y)))
	return {"id": id, "kind": "ice", "center": TerrainKit.qv(center), "points": quantized}


## A water basin record (quantized like terrain pieces).
static func water(id: String, floor_center: Vector3, size: Vector3, yaw: float) -> Dictionary:
	return {"id": id, "kind": "water", "center": TerrainKit.qv(floor_center), "size": TerrainKit.qv(size), "yaw": TerrainKit.q(yaw)}


## A wind zone record (quantized like terrain pieces): `ground_center` y is the ground under it.
static func wind(id: String, ground_center: Vector3, size: Vector3, yaw: float, strength: float) -> Dictionary:
	return {"id": id, "kind": "wind", "center": TerrainKit.qv(ground_center), "size": TerrainKit.qv(size), "yaw": TerrainKit.q(yaw),
		"strength": TerrainKit.q(strength)}


## A fan record (quantized like terrain pieces): `base_center` y is the top of the housing.
static func fan(id: String, base_center: Vector3, size: Vector3, yaw: float, strength: float) -> Dictionary:
	return {"id": id, "kind": "fan", "center": TerrainKit.qv(base_center), "size": TerrainKit.qv(size), "yaw": TerrainKit.q(yaw),
		"strength": TerrainKit.q(strength)}


## A launch pad record (quantized like terrain pieces): `top_center` y is the pad's top surface.
static func pad(id: String, top_center: Vector3, size: Vector3, yaw: float, launch: Vector3, target: Vector3, region: String) -> Dictionary:
	return {"id": id, "kind": "pad", "center": TerrainKit.qv(top_center), "size": TerrainKit.qv(size), "yaw": TerrainKit.q(yaw),
		"launch": TerrainKit.qv(launch), "target": TerrainKit.qv(target), "region": region}


## A moving platform record (quantized like terrain pieces): `from` and `to` are the top centre at
## either end of its path; the record's centre is the middle of the quantized ends.
static func platform(id: String, from: Vector3, to: Vector3, size: Vector3, yaw: float, move: float, dwell: float, offset: float,
		region: String) -> Dictionary:
	var a := TerrainKit.qv(from)
	var b := TerrainKit.qv(to)
	return {"id": id, "kind": "platform", "center": TerrainKit.qv((a + b) * 0.5), "size": TerrainKit.qv(size), "yaw": TerrainKit.q(yaw),
		"from": a, "to": b, "move": TerrainKit.q(move), "dwell": TerrainKit.q(dwell), "offset": TerrainKit.q(offset), "region": region}


## PBZ-098: a collapse bridge record (quantized like terrain pieces): `from` and `to` are the top
## centre of its two ends; its tiles share the length equally.
static func collapse(id: String, trigger: String, from: Vector3, to: Vector3, width: float, thickness: float, tiles: int, warning: float,
		reset: float, first: float, up: float, region: String) -> Dictionary:
	var a := TerrainKit.qv(from)
	var b := TerrainKit.qv(to)
	return {"id": id, "kind": "collapse", "center": TerrainKit.qv((a + b) * 0.5),
		"size": TerrainKit.qv(Vector3(width, thickness, a.distance_to(b) / float(maxi(tiles, 1)))),
		"yaw": TerrainKit.q(atan2(a.x - b.x, a.z - b.z)), "from": a, "to": b, "tiles": tiles, "trigger": trigger,
		"warning": TerrainKit.q(warning), "reset": TerrainKit.q(reset), "first": TerrainKit.q(first), "up": TerrainKit.q(up), "region": region}


## PBZ-100: a portal record (quantized like terrain pieces): `sill_center` is the middle of the
## opening's bottom edge, on the ground.
static func portal(id: String, sill_center: Vector3, size: Vector3, yaw: float, link: String, region: String) -> Dictionary:
	return {"id": id, "kind": "portal", "center": TerrainKit.qv(sill_center), "size": TerrainKit.qv(size), "yaw": TerrainKit.q(yaw),
		"link": link, "region": region}


## "" for a valid feature record, otherwise the reason.
static func feature_error(feature: Variant) -> String:
	if not feature is Dictionary:
		return "feature is not a dictionary"
	var f: Dictionary = feature
	var id: Variant = f.get("id")
	if not id is String or (id as String).is_empty() or (id as String).length() > MAX_ID_LENGTH:
		return "feature id invalid"
	var kind := str(f.get("kind", ""))
	if kind not in KINDS:
		return "feature %s: unknown kind" % id
	var center: Variant = f.get("center")
	if not center is Vector3 or not (center as Vector3).is_finite():
		return "feature %s: center invalid" % id
	var c: Vector3 = center
	if maxf(absf(c.x), maxf(absf(c.y), absf(c.z))) > TerrainKit.MAX_EXTENT:
		return "feature %s: center out of range" % id
	if kind == "ice":
		var points: Variant = f.get("points")
		if not points is Array or (points as Array).size() < MIN_POINTS or (points as Array).size() > MAX_POINTS:
			return "feature %s: needs %d to %d points" % [id, MIN_POINTS, MAX_POINTS]
		var ring := PackedVector2Array()
		for p: Variant in points:
			if not p is Vector2 or not (p as Vector2).is_finite():
				return "feature %s: point invalid" % id
			ring.append(p)
		if Geometry2D.triangulate_polygon(ring).size() < 3:
			return "feature %s: polygon is not simple" % id
		return ""
	var size: Variant = f.get("size")
	if not size is Vector3 or not (size as Vector3).is_finite():
		return "feature %s: size invalid" % id
	var s: Vector3 = size
	if kind == "portal":
		return _portal_error(f, str(id))
	var height_limit := MAX_AIR_HEIGHT if kind in AIRFLOW or kind == "pad" else MAX_DEPTH
	var side_limit := MAX_SIDE
	if kind == "platform" or kind == "collapse":
		height_limit = MAX_PLATFORM_THICKNESS
		side_limit = MAX_PLATFORM_SIDE
	if s.x <= 0.0 or s.z <= 0.0 or s.x > side_limit or s.z > side_limit or s.y <= 0.0 or s.y > height_limit:
		return "feature %s: size out of range" % id
	var yaw: Variant = f.get("yaw")
	if not (yaw is float or yaw is int) or not is_finite(float(yaw)):
		return "feature %s: yaw invalid" % id
	if kind == "platform":
		return _platform_error(f, str(id))
	if kind == "collapse":
		return _collapse_error(f, str(id))
	if kind == "pad":
		var launch: Variant = f.get("launch")
		var target: Variant = f.get("target")
		var region: Variant = f.get("region")
		if not launch is Vector3 or not (launch as Vector3).is_finite() or (launch as Vector3).length() > MAX_LAUNCH or (launch as Vector3).y <= 0.0:
			return "feature %s: launch invalid" % id
		if not target is Vector3 or not (target as Vector3).is_finite():
			return "feature %s: target invalid" % id
		var tv: Vector3 = target
		if maxf(absf(tv.x), maxf(absf(tv.y), absf(tv.z))) > TerrainKit.MAX_EXTENT:
			return "feature %s: target out of range" % id
		if not region is String or (region as String).length() > MAX_ID_LENGTH:
			return "feature %s: region invalid" % id
		return ""
	if kind in AIRFLOW:
		var strength: Variant = f.get("strength")
		if not (strength is float or strength is int) or not is_finite(float(strength)) or float(strength) <= 0.0 or float(strength) > MAX_STRENGTH:
			return "feature %s: strength invalid" % id
	return ""


## The platform-specific fields of a platform record (PBZ-097): ends finite and in range, the path
## and its timing within the limits, the offset within one cycle, a region tag.
static func _platform_error(f: Dictionary, id: String) -> String:
	for key: String in ["from", "to"]:
		var end: Variant = f.get(key)
		if not end is Vector3 or not (end as Vector3).is_finite():
			return "feature %s: %s invalid" % [id, key]
		var e: Vector3 = end
		if maxf(absf(e.x), maxf(absf(e.y), absf(e.z))) > TerrainKit.MAX_EXTENT:
			return "feature %s: %s out of range" % [id, key]
	for key: String in ["move", "dwell", "offset"]:
		var value: Variant = f.get(key)
		if not (value is float or value is int) or not is_finite(float(value)):
			return "feature %s: %s invalid" % [id, key]
	var length := (f["from"] as Vector3).distance_to(f["to"])
	var move := float(f["move"])
	var dwell := float(f["dwell"])
	if length < PLATFORM_PATH.x or length > PLATFORM_PATH.y:
		return "feature %s: path length out of range" % id
	if move < PLATFORM_MOVE.x or move > PLATFORM_MOVE.y or dwell < 0.0 or dwell > MAX_PLATFORM_DWELL:
		return "feature %s: timing out of range" % id
	if float(f["offset"]) < 0.0 or float(f["offset"]) >= platform_period(f):
		return "feature %s: offset out of range" % id
	if platform_peak_speed(f) > MAX_PLATFORM_SPEED:
		return "feature %s: too fast" % id
	var region: Variant = f.get("region")
	if not region is String or (region as String).length() > MAX_ID_LENGTH:
		return "feature %s: region invalid" % id
	return ""


## The collapse-specific fields of a collapse record (PBZ-098): ends finite and in range, a known
## trigger, the tile count and length matching the ends, the slope, timing within the limits (a
## timer bridge stands at least MIN_COLLAPSE_UP between collapses; a step bridge has no schedule),
## a region tag.
static func _collapse_error(f: Dictionary, id: String) -> String:
	for key: String in ["from", "to"]:
		var end: Variant = f.get(key)
		if not end is Vector3 or not (end as Vector3).is_finite():
			return "feature %s: %s invalid" % [id, key]
		var e: Vector3 = end
		if maxf(absf(e.x), maxf(absf(e.y), absf(e.z))) > TerrainKit.MAX_EXTENT:
			return "feature %s: %s out of range" % [id, key]
	var trigger: Variant = f.get("trigger")
	if not trigger is String or trigger not in COLLAPSE_TRIGGERS:
		return "feature %s: trigger invalid" % id
	var tiles: Variant = f.get("tiles")
	if not tiles is int or int(tiles) < 1 or int(tiles) > MAX_COLLAPSE_TILES:
		return "feature %s: tiles out of range" % id
	for key: String in ["warning", "reset", "first", "up"]:
		var value: Variant = f.get(key)
		if not (value is float or value is int) or not is_finite(float(value)) or float(value) < 0.0:
			return "feature %s: %s invalid" % [id, key]
	var a: Vector3 = f["from"]
	var b: Vector3 = f["to"]
	var length := a.distance_to(b)
	var flat := Vector2(b.x - a.x, b.z - a.z).length()
	if length < COLLAPSE_LENGTH.x or length > COLLAPSE_LENGTH.y or flat < COLLAPSE_LENGTH.x * 0.5:
		return "feature %s: length out of range" % id
	if absf(b.y - a.y) > flat * MAX_COLLAPSE_SLOPE:
		return "feature %s: too steep" % id
	if absf((f["size"] as Vector3).z * float(tiles) - length) > 0.01 * float(tiles):
		return "feature %s: tiles do not span it" % id
	if float(f["warning"]) > MAX_COLLAPSE_WARNING or float(f["reset"]) > MAX_COLLAPSE_RESET:
		return "feature %s: timing out of range" % id
	if trigger == "timer":
		if float(f["first"]) > MAX_COLLAPSE_TIME or float(f["up"]) < MIN_COLLAPSE_UP or float(f["up"]) > MAX_COLLAPSE_TIME:
			return "feature %s: schedule out of range" % id
	elif float(f["first"]) != 0.0 or float(f["up"]) != 0.0:
		return "feature %s: a step bridge has no schedule" % id
	var region: Variant = f.get("region")
	if not region is String or (region as String).length() > MAX_ID_LENGTH:
		return "feature %s: region invalid" % id
	return ""


## PBZ-100: the portal-specific fields of a portal record: the opening within the limits, a yaw,
## a link and a region tag (whether the link leads anywhere: features_error).
static func _portal_error(f: Dictionary, id: String) -> String:
	var s: Vector3 = f["size"]
	if (s.x < PortalKit.WIDTH_RANGE.x or s.x > PortalKit.WIDTH_RANGE.y or s.y < PortalKit.HEIGHT_RANGE.x or s.y > PortalKit.HEIGHT_RANGE.y
			or s.z < PortalKit.POCKET_RANGE.x or s.z > PortalKit.POCKET_RANGE.y):
		return "feature %s: size out of range" % id
	var yaw: Variant = f.get("yaw")
	if not (yaw is float or yaw is int) or not is_finite(float(yaw)):
		return "feature %s: yaw invalid" % id
	var link: Variant = f.get("link")
	if not link is String or (link as String).is_empty() or (link as String).length() > MAX_ID_LENGTH:
		return "feature %s: link invalid" % id
	var region: Variant = f.get("region")
	if not region is String or (region as String).length() > MAX_ID_LENGTH:
		return "feature %s: region invalid" % id
	return ""


## "" for a valid feature list (each record valid, ids unique, at most MAX_FEATURES; PBZ-100: at
## most MAX_PORTALS portals, each leading to another portal of the list and the exit of exactly
## one, so the links form disjoint cycles).
static func features_error(features: Array) -> String:
	if features.size() > MAX_FEATURES:
		return "too many features"
	var seen := {}
	for feature: Variant in features:
		var problem := feature_error(feature)
		if problem != "":
			return problem
		var id := str((feature as Dictionary)["id"])
		if seen.has(id):
			return "feature id %s repeated" % id
		seen[id] = true
	var portals := of_kind(features, "portal")
	if portals.size() > MAX_PORTALS:
		return "too many portals"
	var ids := {}
	for record: Dictionary in portals:
		ids[str(record["id"])] = true
	var entered := {}
	for record: Dictionary in portals:
		var link := str(record["link"])
		if link == str(record["id"]):
			return "portal %s leads to itself" % record["id"]
		if not ids.has(link):
			return "portal %s leads to no portal (%s)" % [record["id"], link]
		if entered.has(link):
			return "portal %s is the exit of two portals" % link
		entered[link] = true
	return ""


## The features of `kind`, in list order.
static func of_kind(features: Array, kind: String) -> Array:
	return features.filter(func(f: Dictionary) -> bool: return str(f.get("kind", "")) == kind)


## Largest horizontal distance from a feature's centre to its footprint: the ice polygon, or the
## rectangle of a water basin (inner, widened by `rim` on every side: its rim and steps), a wind
## zone, a fan or a launch pad's trigger.
static func reach(feature: Dictionary, rim := 0.0) -> float:
	var c: Vector3 = feature["center"]
	if str(feature["kind"]) == "ice":
		var r := 0.0
		for p: Vector2 in feature["points"]:
			r = maxf(r, Vector2(c.x, c.z).distance_to(p))
		return r
	if str(feature["kind"]) == "portal":
		return PortalKit.reach(feature) + rim  # PBZ-100: the frame and the area in front of it
	var s: Vector3 = feature["size"]
	var footprint := Vector2(s.x * 0.5 + rim, s.z * 0.5 + rim).length()
	if str(feature["kind"]) == "platform" or str(feature["kind"]) == "collapse":
		# PBZ-097: the whole path from its middle (PBZ-098: the whole bridge).
		var a: Vector3 = feature["from"]
		var b: Vector3 = feature["to"]
		return Vector2(b.x - a.x, b.z - a.z).length() * 0.5 + footprint
	return footprint


## PBZ-097: seconds of one platform cycle: rest at `from`, move to `to`, rest, move back.
static func platform_period(feature: Dictionary) -> float:
	return 2.0 * (float(feature["move"]) + float(feature["dwell"]))


## PBZ-097: where a platform is along its path at arena time `t` (s): 0 at `from`, 1 at `to`. It
## rests `dwell` seconds at each end and moves in `move` seconds with a cosine ease (gentle starts
## and stops, the peak speed in the middle).
static func platform_progress(feature: Dictionary, t: float) -> float:
	var move := float(feature["move"])
	var dwell := float(feature["dwell"])
	var u := fposmod(t + float(feature["offset"]), 2.0 * (move + dwell))
	if u < dwell:
		return 0.0
	u -= dwell
	if u < move:
		return 0.5 - 0.5 * cos(PI * u / move)
	u -= move
	if u < dwell:
		return 1.0
	u -= dwell
	return 0.5 + 0.5 * cos(PI * u / move)


## PBZ-097: a platform's top centre at arena time `t` (s).
static func platform_top(feature: Dictionary, t: float) -> Vector3:
	return (feature["from"] as Vector3).lerp(feature["to"], platform_progress(feature, t))


## PBZ-097: a platform's velocity (m/s) at arena time `t` (s).
static func platform_velocity(feature: Dictionary, t: float) -> Vector3:
	var move := float(feature["move"])
	var dwell := float(feature["dwell"])
	var span: Vector3 = (feature["to"] as Vector3) - (feature["from"] as Vector3)
	var u := fposmod(t + float(feature["offset"]), 2.0 * (move + dwell))
	if u < dwell or (u >= dwell + move and u < 2.0 * dwell + move):
		return Vector3.ZERO
	var outward := u < dwell + move
	var x := (u - dwell) / move if outward else (u - 2.0 * dwell - move) / move
	var rate := PI / (2.0 * move) * sin(PI * x)
	return span * rate if outward else -span * rate


## PBZ-097: a platform's highest speed (m/s), in the middle of each move.
static func platform_peak_speed(feature: Dictionary) -> float:
	return (feature["from"] as Vector3).distance_to(feature["to"]) * PI / (2.0 * float(feature["move"]))


## PBZ-097/PBZ-098: the segment a platform-sized slab sweeps to cover a platform's path (its ends)
## or a collapse bridge (the slab centres half its width inside both ends): the clearance rules of
## GenPlatformStage measure both kinds by it.
static func sweep_ends(feature: Dictionary) -> Array[Vector3]:
	var a: Vector3 = feature["from"]
	var b: Vector3 = feature["to"]
	if str(feature["kind"]) == "collapse":
		return inset_ends(a, b, (feature["size"] as Vector3).x * 0.5)
	return [a, b]


## PBZ-098: the points `inset` metres (horizontally) inside both ends of the line `a`–`b`, on it.
static func inset_ends(a: Vector3, b: Vector3, inset: float) -> Array[Vector3]:
	var span := Vector2(b.x - a.x, b.z - a.z).length()
	var share := clampf(inset / span, 0.0, 0.5) if span > 0.0 else 0.5
	return [a.lerp(b, share), b.lerp(a, share)]


## PBZ-098: the top centre of tile `i` of a collapse bridge, its basis along the bridge (local -z
## toward `to`, pitched with the slope; +y its top's normal).
static func collapse_tile(feature: Dictionary, i: int) -> Transform3D:
	var a: Vector3 = feature["from"]
	var b: Vector3 = feature["to"]
	return Transform3D(Basis.looking_at(b - a, Vector3.UP), a.lerp(b, (float(i) + 0.5) / float(feature["tiles"])))


## PBZ-098: whether feet at `feet` stand on tile `i` of a collapse bridge: within the tile's length,
## its width plus `margin` (a body's radius over the side), from 0.15 m below its top to `rise` over it.
static func collapse_tile_holds(feature: Dictionary, i: int, feet: Vector3, margin: float, rise: float) -> bool:
	var local := collapse_tile(feature, i).affine_inverse() * feet
	var size: Vector3 = feature["size"]
	return absf(local.x) <= size.x * 0.5 + margin and absf(local.z) <= size.z * 0.5 and local.y >= -0.15 and local.y <= rise


## PBZ-098: the state (Collapse) of a collapse bridge's tile at arena time `t` (s). A "timer" bridge
## follows its schedule: intact until `first`, then warning, down for `reset` and standing for `up`,
## again and again (with reset 0 it stays down after its first collapse). A "step" tile follows its
## `trigger` time (s; NAN: never triggered): warning from it, then down, then intact again after
## `reset` (never with reset 0). A trigger in the future (a peer's clock behind the host's) leaves
## it intact until then.
static func collapse_state(feature: Dictionary, t: float, trigger := NAN) -> Collapse:
	var warning := float(feature["warning"])
	var reset := float(feature["reset"])
	var since := 0.0
	if str(feature["trigger"]) == "timer":
		since = t - float(feature["first"])
		if since < 0.0:
			return Collapse.INTACT
		if reset > 0.0:
			since = fposmod(since, warning + reset + float(feature["up"]))
	else:
		if is_nan(trigger):
			return Collapse.INTACT
		since = t - trigger
		if since < 0.0:
			return Collapse.INTACT
	if since < warning:
		return Collapse.WARNING
	if reset <= 0.0 or since < warning + reset:
		return Collapse.DOWN
	return Collapse.INTACT


## PBZ-098: whether a step tile triggered at `trigger` (s) has run its course by arena time `t`:
## it gave way and stood up again (never with reset 0), so its trigger can be forgotten.
static func collapse_over(feature: Dictionary, t: float, trigger: float) -> bool:
	var reset := float(feature["reset"])
	return reset > 0.0 and t - trigger >= float(feature["warning"]) + reset


## The water volume of a basin record: transform of the box's centre and the box's size.
static func water_transform(feature: Dictionary) -> Transform3D:
	var c: Vector3 = feature["center"]
	var s: Vector3 = feature["size"]
	return Transform3D(Basis(Vector3.UP, float(feature["yaw"])), c + Vector3.UP * s.y * 0.5)


## The airflow box of a wind zone or fan record: transform of the box's centre (its size is the
## record's `size`).
static func airflow_transform(feature: Dictionary) -> Transform3D:
	var c: Vector3 = feature["center"]
	var s: Vector3 = feature["size"]
	return Transform3D(Basis(Vector3.UP, float(feature["yaw"])), c + Vector3.UP * s.y * 0.5)


## Direction of a wind zone's or fan's airflow in the box's local frame (ForceVolume.direction).
static func airflow_local_direction(feature: Dictionary) -> Vector3:
	return Vector3.UP if str(feature.get("kind", "")) == "fan" else Vector3.FORWARD


## World-space unit direction of a wind zone's or fan's airflow.
static func airflow_direction(feature: Dictionary) -> Vector3:
	return Basis(Vector3.UP, float(feature["yaw"])) * airflow_local_direction(feature)


## The trigger box of a launch pad record: transform of the box's centre (its size is `size`).
static func pad_transform(feature: Dictionary) -> Transform3D:
	var c: Vector3 = feature["center"]
	var s: Vector3 = feature["size"]
	return Transform3D(Basis(Vector3.UP, float(feature["yaw"])), c + Vector3.UP * s.y * 0.5)


## Where a pad record's flight is `t` seconds after leaving its centre under `gravity` (m/s²).
static func flight_point(feature: Dictionary, gravity: float, t: float) -> Vector3:
	var v: Vector3 = feature["launch"]
	return (feature["center"] as Vector3) + v * t + Vector3.DOWN * 0.5 * gravity * t * t


## True when `pos` lies in the water of a basin record (inside the box, faces included).
static func in_water(feature: Dictionary, pos: Vector3) -> bool:
	if str(feature.get("kind", "")) != "water":
		return false
	return _in_box(water_transform(feature), feature["size"], pos)


## True when `pos` lies in the airflow of a wind zone or fan record (inside the box, faces included).
static func in_airflow(feature: Dictionary, pos: Vector3) -> bool:
	if str(feature.get("kind", "")) not in AIRFLOW:
		return false
	return _in_box(airflow_transform(feature), feature["size"], pos)


static func _in_box(box: Transform3D, size: Vector3, pos: Vector3) -> bool:
	var local := box.affine_inverse() * pos
	var half := size * 0.5
	return absf(local.x) <= half.x + 0.001 and absf(local.y) <= half.y + 0.001 and absf(local.z) <= half.z + 0.001


## True when the horizontal point `p` lies on an ice sheet's footprint.
static func on_ice(feature: Dictionary, p: Vector2) -> bool:
	if str(feature.get("kind", "")) != "ice":
		return false
	var ring := PackedVector2Array()
	for q: Vector2 in feature["points"]:
		ring.append(q)
	return Geometry2D.is_point_in_polygon(p, ring)
