class_name HazardKit
extends RefCounted
## PBZ-084 (PROCEDURAL_GENERATION.md §2.2 "hazard definitions" and §6 "Lava / lethal surfaces",
## GAME.md §5.6 and §9.2; generation.md "Hazards and the void boundary"): the lethal hazard records
## of arena definitions and their exact trigger semantics, shared by the generator, its later
## placement stages (spawns, objectives and loot keep clear of them) and the runtime resolution
## (PBZ-099). A lethal surface is plain data (signable, replicable, seed-derived, no mutable state):
##   - `id`: stable and unique in the arena ("lava0", "lava1", … in placement order);
##   - `kind`: KINDS ("lava": a pool of molten paint-lava on flat ground; its look per biome is
##     presentation);
##   - `center`: x and z of the pool's middle, y = the surface level;
##   - `points`: a simple polygon of world x/z points (star-shaped around the centre);
##   - `depth`: the lethal volume reaches this far below the surface.
## Lethal volume: the polygon prism from y − depth to y + LETHAL_HEIGHT. A point inside it (a
## player's feet) is in the hazard: an environmental elimination with the usual attribution
## (Combat, PBZ-049/PBZ-099), with no extra damage system. The surface has no collision: the
## ground below it carries the player, and paintballs pass through to that ground.

const KINDS: Array[String] = ["lava"]
## Lethal reach above the surface (m): feet at most this high above it touch the hazard.
const LETHAL_HEIGHT := 0.3
const MAX_HAZARDS := 64
const MAX_POINTS := 24
const MIN_POINTS := 3
const MAX_DEPTH := 10.0
const MAX_ID_LENGTH := 32


## A lethal surface record (quantized like terrain pieces).
static func lava(id: String, center: Vector3, points: Array, depth: float) -> Dictionary:
	var quantized: Array = []
	for p: Vector2 in points:
		quantized.append(Vector2(TerrainKit.q(p.x), TerrainKit.q(p.y)))
	return {"id": id, "kind": "lava", "center": TerrainKit.qv(center), "points": quantized, "depth": TerrainKit.q(depth)}


## "" for a valid hazard record, otherwise the reason.
static func hazard_error(hazard: Variant) -> String:
	if not hazard is Dictionary:
		return "hazard is not a dictionary"
	var h: Dictionary = hazard
	var id: Variant = h.get("id")
	if not id is String or (id as String).is_empty() or (id as String).length() > MAX_ID_LENGTH:
		return "hazard id invalid"
	if str(h.get("kind", "")) not in KINDS:
		return "hazard %s: unknown kind" % id
	var center: Variant = h.get("center")
	if not center is Vector3 or not (center as Vector3).is_finite():
		return "hazard %s: center invalid" % id
	var c: Vector3 = center
	if maxf(absf(c.x), maxf(absf(c.y), absf(c.z))) > TerrainKit.MAX_EXTENT:
		return "hazard %s: center out of range" % id
	var depth: Variant = h.get("depth")
	if not (depth is float or depth is int) or not is_finite(float(depth)) or float(depth) <= 0.0 or float(depth) > MAX_DEPTH:
		return "hazard %s: depth invalid" % id
	var points: Variant = h.get("points")
	if not points is Array or (points as Array).size() < MIN_POINTS or (points as Array).size() > MAX_POINTS:
		return "hazard %s: needs %d to %d points" % [id, MIN_POINTS, MAX_POINTS]
	var ring := PackedVector2Array()
	for p: Variant in points:
		if not p is Vector2 or not (p as Vector2).is_finite():
			return "hazard %s: point invalid" % id
		ring.append(p)
	if absf(_area(ring)) < 0.01:
		return "hazard %s: polygon has no area" % id
	if Geometry2D.triangulate_polygon(ring).size() < 3:
		return "hazard %s: polygon is not simple" % id
	return ""


## "" for a valid hazard list (each record valid, ids unique, at most MAX_HAZARDS).
static func hazards_error(hazards: Array) -> String:
	if hazards.size() > MAX_HAZARDS:
		return "too many hazards"
	var seen := {}
	for hazard: Variant in hazards:
		var problem := hazard_error(hazard)
		if problem != "":
			return problem
		var id := str((hazard as Dictionary)["id"])
		if seen.has(id):
			return "hazard id %s repeated" % id
		seen[id] = true
	return ""


## The world x/z polygon of a hazard.
static func footprint(hazard: Dictionary) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for p: Vector2 in hazard["points"]:
		ring.append(p)
	return ring


## Footprint area (m²).
static func area(hazard: Dictionary) -> float:
	return absf(_area(footprint(hazard)))


## Largest horizontal distance from the centre to a footprint point.
static func radius(hazard: Dictionary) -> float:
	var c := _center2(hazard)
	var r := 0.0
	for p: Vector2 in hazard["points"]:
		r = maxf(r, c.distance_to(p))
	return r


## True when `pos` lies in the hazard's lethal volume.
static func contains(hazard: Dictionary, pos: Vector3) -> bool:
	var level: float = (hazard["center"] as Vector3).y
	if pos.y > level + LETHAL_HEIGHT or pos.y < level - float(hazard["depth"]):
		return false
	var flat := Vector2(pos.x, pos.z)
	if _center2(hazard).distance_to(flat) > radius(hazard) + 0.001:
		return false
	return Geometry2D.is_point_in_polygon(flat, footprint(hazard))


## The first hazard (in list order) whose lethal volume contains `pos`, or an empty dictionary.
static func lethal_at(hazards: Array, pos: Vector3) -> Dictionary:
	for hazard: Dictionary in hazards:
		if contains(hazard, pos):
			return hazard
	return {}


## Horizontal distance from `point` (x, z) to the hazard's footprint (0 inside it).
static func horizontal_distance(hazard: Dictionary, point: Vector2) -> float:
	var ring := footprint(hazard)
	if Geometry2D.is_point_in_polygon(point, ring):
		return 0.0
	var best := INF
	for i in ring.size():
		var closest := Geometry2D.get_closest_point_to_segment(point, ring[i], ring[(i + 1) % ring.size()])
		best = minf(best, point.distance_to(closest))
	return best


static func _center2(hazard: Dictionary) -> Vector2:
	var c: Vector3 = hazard["center"]
	return Vector2(c.x, c.z)


static func _area(ring: PackedVector2Array) -> float:
	var sum := 0.0
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		sum += a.x * b.y - b.x * a.y
	return sum * 0.5
