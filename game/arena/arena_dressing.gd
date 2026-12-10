class_name ArenaDressing
extends RefCounted
## PBZ-180 (ART_DIRECTION.md §6, PROCEDURAL_GENERATION.md §3 "a post-validation decorative pass may add
## noncolliding visual detail", GEN-06, PERF-03; presentation.md "Environment art"): the set dressing
## of a generated arena, built with its nodes (GeneratedArena "Dressing"):
##   - "Scatter": small props of the biome's kit (PropKit) on walkable ground: up-facing faces of the
##     ground, snow, sand, rock and path pieces, sampled by area. None stands taller than
##     PropKit.SCATTER_MAX_HEIGHT, none is left where something else sits on the surface (another
##     piece's box just above), and none near the places play needs clear: spawns and their refill
##     stations, objective zones, loot, every feature's footprint (pads and their landing points,
##     water, ice, airflow, platform and bridge paths, portals and the area in front of them) and
##     lava. Drawn as one MultiMesh per prop kind and chunk (CHUNK metres), each chunk fading out
##     beyond SCATTER_RANGE.
##   - "Backdrop": large scenery of the kit (hills, peaks, mesas, spires, floating islands, cloud
##     banks) in a ring outside the playable bounds, where no player can reach it.
##   - "Void": a mist layer just above the elimination floor, so a drop off the arena reads as deadly.
## Placement is seeded from the arena's request (descriptor), with stable ordering, so every peer
## dresses the same arena the same way; the amount is a prefix of that list by the `graphics/effects`
## level (EFFECTS `decor`). Nothing here has collision, enters the arena signature or is networked;
## the arena's own validation (paths, spawns, reachability) is never affected.

const SCATTER_PER_M2 := 0.1
const MAX_SCATTER := 2000
const CHUNK := 24.0
const SCATTER_RANGE := 90.0
## Surface weights: share of the scatter density on each terrain material.
const SURFACE_WEIGHTS := {"ground": 1.0, "snow": 1.0, "sand": 0.6, "rock": 0.45, "path": 0.12}
## Faces count as walkable ground above this normal.y.
const UP := 0.8
## Clear radius around spawns (with their refill stations), loot and pad landings (m), and the margin
## added to every other footprint.
const SPAWN_CLEAR := 6.0
const LOOT_CLEAR := 1.5
const LANDING_CLEAR := 2.5
const MARGIN := 1.0
## An exclusion applies within this vertical distance of its centre (m).
const EXCLUSION_HEIGHT := 8.0
## Something sitting on a surface: another piece's box covering the point this far above it.
const COVER_CHECK := 0.3
## Backdrop: props in a ring from the bounds' edge outward (m), at most this many.
const BACKDROP_GAP := Vector2(14.0, 70.0)
const BACKDROP_COUNT := 26
## The void mist: this far above the elimination floor, this many times the bounds' size.
const VOID_LIFT := 1.5
const VOID_SPREAD := 4.0


## The dressing of `definition` built from the arena request `request` (descriptor bytes) at the
## share `amount` (0..1) of the full scatter; null when there is nothing to dress.
static func build(definition: Dictionary, request: PackedByteArray, amount: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Dressing"
	var biome := str(definition.get("biome", "grassland"))
	var kit := PropKit.kit(biome)
	var random := GenRandom.from_material(("pbz-dressing:").to_utf8_buffer() + request)
	var placements := scatter_points(definition, random.fork("scatter"))
	var take := clampi(roundi(placements.size() * clampf(amount, 0.0, 1.0)), 0, placements.size())
	root.add_child(_scatter_node(placements.slice(0, take), kit["scatter"], biome, random.fork("props")))
	root.add_child(_backdrop_node(definition, kit["backdrop"], biome, random.fork("backdrop")))
	root.add_child(_void_node(definition))
	root.set_meta(&"dressing_stats", {candidates = placements.size(), scatter = take})
	return root


## The scatter points of `definition` (global, on walkable ground, every exclusion respected), in
## stable order: [position, normal] pairs.
static func scatter_points(definition: Dictionary, random: GenRandom) -> Array:
	var pieces: Array = definition.get("terrain", [])
	var faces := []  # [a, b, c, area, piece index]
	var total := 0.0
	for index in pieces.size():
		var piece: Dictionary = pieces[index]
		var weight := float(SURFACE_WEIGHTS.get(str(piece.get("material", "")), 0.0))
		if weight <= 0.0 or str(piece.get("surface", "")) == "ice":
			continue
		var tris := TerrainKit.triangles(piece)
		for t in range(0, tris.size(), 3):
			var a := tris[t]
			var b := tris[t + 1]
			var c := tris[t + 2]
			var cross := (c - a).cross(b - a)
			var area := cross.length() * 0.5
			if area < 0.05 or cross.normalized().y < UP:
				continue
			faces.append([a, b, c, area * weight, index])
			total += area * weight
	var out := []
	if faces.is_empty():
		return out
	var count := mini(MAX_SCATTER, roundi(total * SCATTER_PER_M2))
	var cumulative := PackedFloat64Array()
	var running := 0.0
	for f: Array in faces:
		running += float(f[3])
		cumulative.append(running)
	var exclusions := _exclusions(definition)
	var covers := _CoverIndex.new(pieces)
	var tries := count * 2
	while out.size() < count and tries > 0:
		tries -= 1
		var pick := random.next_float() * running
		var i := cumulative.bsearch(pick)
		var f: Array = faces[mini(i, faces.size() - 1)]
		var u := random.next_float()
		var v := random.next_float()
		if u + v > 1.0:
			u = 1.0 - u
			v = 1.0 - v
		var a: Vector3 = f[0]
		var p := a + ((f[1] as Vector3) - a) * u + ((f[2] as Vector3) - a) * v
		if _excluded(exclusions, p) or covers.covered(p + Vector3.UP * COVER_CHECK, int(f[4])):
			continue
		var n := ((f[2] as Vector3) - a).cross((f[1] as Vector3) - a).normalized()
		out.append([p, n])
	return out


## Exclusion circles [centre (global), radius] of everything play needs clear.
static func _exclusions(definition: Dictionary) -> Array:
	var out := []
	for s: Dictionary in definition.get("spawns", []):
		out.append([s["position"], SPAWN_CLEAR])
	var objectives: Dictionary = definition.get("objectives", ObjectiveKit.none())
	for zone: Dictionary in objectives.get("zones", []):
		out.append([zone["center"], float(zone["radius"]) + MARGIN])
	var loot: Dictionary = definition.get("loot", LootKit.none())
	for item: Dictionary in loot.get("items", []):
		out.append([item["point"], LOOT_CLEAR])
	for feature: Dictionary in definition.get("features", []):
		out.append([feature["center"], FeatureKit.reach(feature, MARGIN)])
		if feature.has("target"):
			out.append([feature["target"], LANDING_CLEAR])
	for hazard: Dictionary in definition.get("hazards", []):
		var c: Vector3 = hazard["center"]
		var r := 0.0
		for p: Vector2 in hazard.get("points", []):
			r = maxf(r, Vector2(c.x, c.z).distance_to(p))
		out.append([c, r + MARGIN])
	return out


static func _excluded(exclusions: Array, p: Vector3) -> bool:
	for e: Array in exclusions:
		var c: Vector3 = e[0]
		if absf(p.y - c.y) < EXCLUSION_HEIGHT and Vector2(p.x - c.x, p.z - c.z).length() < float(e[1]):
			return true
	return false


static func _scatter_node(points: Array, entries: Array, biome: String, random: GenRandom) -> Node3D:
	var root := Node3D.new()
	root.name = "Scatter"
	var weights := entries.map(func(e: Dictionary) -> float: return float(e["weight"]))
	var buckets := {}  # "kind|cx|cz" -> [entry, transforms, tints]
	var order: Array[String] = []
	for point: Array in points:
		var entry: Dictionary = entries[random.weighted_index(weights)]
		var p: Vector3 = point[0]
		var n: Vector3 = point[1]
		var scale_range: Array = entry["scale"]
		var size := random.range_float(float(scale_range[0]), float(scale_range[1]))
		var yaw := random.next_float() * TAU
		var shade := random.range_float(0.9, 1.08)
		# Stand upright, leaning a little with the slope.
		var up := Vector3.UP.lerp(n, 0.35).normalized()
		var basis := _upright(up).rotated(up, yaw).scaled(Vector3.ONE * size)
		var key := "%s|%d|%d" % [str(entry["kind"]), floori(p.x / CHUNK), floori(p.z / CHUNK)]
		if not buckets.has(key):
			buckets[key] = [entry, [], []]
			order.append(key)
		(buckets[key][1] as Array).append(Transform3D(basis, p - n * 0.02))
		(buckets[key][2] as Array).append(Color(shade, shade, shade))
	for key in order:
		var entry: Dictionary = buckets[key][0]
		var node := _multimesh(PropKit.mesh(str(entry["kind"]), biome), buckets[key][1], buckets[key][2],
			PropKit.material(float(entry["glow"]), float(entry["sway"])))
		node.name = "Scatter_%s" % key.replace("|", "_").replace("-", "m")
		node.visibility_range_end = SCATTER_RANGE
		node.visibility_range_end_margin = 10.0
		node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(node)
	return root


static func _backdrop_node(definition: Dictionary, entries: Array, biome: String, random: GenRandom) -> Node3D:
	var root := Node3D.new()
	root.name = "Backdrop"
	var bounds := GenGeometry.bounds_aabb(definition["bounds"])
	var centre := bounds.get_center()
	var half := Vector2(bounds.size.x, bounds.size.z).length() * 0.5
	var floor_y := GenGeometry.lowest_walkable(definition.get("terrain", []))
	var weights := entries.map(func(e: Dictionary) -> float: return float(e["weight"]))
	var buckets := {}
	var order: Array[String] = []
	for k in BACKDROP_COUNT:
		var entry: Dictionary = entries[random.weighted_index(weights)]
		var scale_range: Array = entry["scale"]
		var size := random.range_float(float(scale_range[0]), float(scale_range[1]))
		var angle := (float(k) + random.range_float(-0.35, 0.35)) / BACKDROP_COUNT * TAU
		# Beyond the bounds' circle by its gap plus the prop's own radius: never inside the bounds.
		var distance := half + random.range_float(BACKDROP_GAP.x, BACKDROP_GAP.y) + size
		var kind := str(entry["kind"])
		var height := floor_y - size * 0.2
		if kind in ["float_isle", "cloud_bank"]:
			height = centre.y + random.range_float(-0.2, 0.6) * bounds.size.y + size * 0.3
		var at := Vector3(centre.x + cos(angle) * distance, height, centre.z + sin(angle) * distance)
		if not buckets.has(kind):
			buckets[kind] = [entry, [], []]
			order.append(kind)
		(buckets[kind][1] as Array).append(Transform3D(Basis(Vector3.UP, random.next_float() * TAU).scaled(Vector3.ONE * size), at))
		var shade := random.range_float(0.92, 1.05)
		(buckets[kind][2] as Array).append(Color(shade, shade, shade))
	for kind in order:
		var entry: Dictionary = buckets[kind][0]
		var node := _multimesh(PropKit.mesh(kind, biome), buckets[kind][1], buckets[kind][2],
			PropKit.material(float(entry["glow"]), float(entry["sway"])))
		node.name = "Backdrop_%s" % kind
		root.add_child(node)
	return root


static func _void_node(definition: Dictionary) -> MeshInstance3D:
	var bounds := GenGeometry.bounds_aabb(definition["bounds"])
	var mist := MeshInstance3D.new()
	mist.name = "Void"
	var plane := PlaneMesh.new()
	plane.size = Vector2(bounds.size.x, bounds.size.z) * VOID_SPREAD
	mist.mesh = plane
	mist.position = Vector3(bounds.get_center().x, bounds.position.y + VOID_LIFT, bounds.get_center().z)
	var material := ShaderMaterial.new()
	material.shader = preload("res://game/look/void_mist.gdshader")
	var look := BiomeLooks.profile(str(definition.get("biome", "grassland")))
	var sky: Dictionary = look["sky"]
	material.set_shader_parameter("deep_color", sky["abyss"])
	material.set_shader_parameter("mist_color", sky["horizon"])
	mist.material_override = material
	mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mist


static func _multimesh(mesh: Mesh, transforms: Array, tints: Array, material: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, tints[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.set_meta(&"transforms", transforms)  # tests: the dummy renderer cannot read instances back
	return node


## A basis whose Y is `up` (unit).
static func _upright(up: Vector3) -> Basis:
	var x := up.cross(Vector3.BACK)
	if x.length_squared() < 1e-6:
		x = up.cross(Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, up, x.cross(up).normalized())


## The pieces' boxes bucketed on a horizontal grid, to ask whether a point is inside another piece.
class _CoverIndex:
	const CELL := 8.0
	var boxes: Array[AABB] = []
	var cells := {}

	func _init(pieces: Array) -> void:
		for index in pieces.size():
			var box := TerrainKit.aabb(pieces[index])
			boxes.append(box)
			if str((pieces[index] as Dictionary).get("kind", "")) == "heightfield":
				continue  # a hill's box is no cover: it spans the air above its valleys
			for cx in range(floori(box.position.x / CELL), floori(box.end.x / CELL) + 1):
				for cz in range(floori(box.position.z / CELL), floori(box.end.z / CELL) + 1):
					var key := Vector2i(cx, cz)
					if not cells.has(key):
						cells[key] = PackedInt32Array()
					(cells[key] as PackedInt32Array).append(index)

	## Whether `p` lies inside the box of a piece other than `own`.
	func covered(p: Vector3, own: int) -> bool:
		var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if not cells.has(key):
			return false
		for index: int in cells[key]:
			if index != own and boxes[index].has_point(p):
				return true
		return false
