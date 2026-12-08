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

const KINDS: Array[String] = ["ice", "water", "wind", "fan", "pad"]
## Airflow kinds: a ForceVolume box over `center` (FeatureKit.airflow_transform).
const AIRFLOW: Array[String] = ["wind", "fan"]
const MAX_FEATURES := 64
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
	var height_limit := MAX_AIR_HEIGHT if kind in AIRFLOW or kind == "pad" else MAX_DEPTH
	if s.x <= 0.0 or s.z <= 0.0 or s.x > MAX_SIDE or s.z > MAX_SIDE or s.y <= 0.0 or s.y > height_limit:
		return "feature %s: size out of range" % id
	var yaw: Variant = f.get("yaw")
	if not (yaw is float or yaw is int) or not is_finite(float(yaw)):
		return "feature %s: yaw invalid" % id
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


## "" for a valid feature list (each record valid, ids unique, at most MAX_FEATURES).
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
	var s: Vector3 = feature["size"]
	return Vector2(s.x * 0.5 + rim, s.z * 0.5 + rim).length()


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
