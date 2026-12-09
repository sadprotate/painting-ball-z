class_name GeneratedArena
extends MatchWorld
## PBZ-088 (PROCEDURAL_GENERATION.md §2.2, §3 step 9 and §15, GEN-15; generation.md "Arena
## instantiation and teardown"): the match world of a generated arena, built from its descriptor
## and definition. setup() creates every node before the arena enters the tree, so MatchWorld's
## _ready finds its spawn points and refill zones like in a hand-made map:
##   - "Look": the biome's environment, sun and outline (ArenaLook, PBZ-083);
##   - "Terrain": render meshes and collision of the terrain pieces (TerrainBuilder, PBZ-078);
##   - "Hazards": one lava surface per lethal record (HazardKit, PBZ-084; no collision: the ground
##     below carries players; contact eliminates through lethal_hazard, PBZ-099; the final lava look
##     PBZ-180);
##   - "Features" (PBZ-094): one WaterVolume per water basin (FeatureKit; its box on the environment
##     layer, sampled by MovementEnvironment like every water area) with its water surface; ice
##     sheets and basin rims are terrain pieces (slippery surface "ice", stone rims);
##   - "Platforms" (PBZ-097): one MovingPlatform per platform record, in record order (its index is
##     the rider reference of player states), following the arena clock;
##   - "Portals" (PBZ-100, PBZ-103): the portal network (PortalNetwork: frames and link transforms)
##     and its PortalViews: each pocket lined with a surface showing the view through the portal or
##     its group's colour (portal_surface.gdshader; final look PBZ-180); the frames are terrain pieces;
##   - "Objectives" (PBZ-105): one node "Zone_<id>" per scoring zone (ObjectiveKit), in record
##     order: a ring projected on the ground over the zone's disc and a faint upright wall around
##     its cylinder (development look until PBZ-180), shown while the zone is active
##     (set_zone_active; at build time its activation at the combat phase's start);
##   - "Loot" (PBZ-109): one node "Loot_<id>" per loot item (LootKit), in record order, standing on its
##     point: a gold coin (loose pickup), a chest, a locker, a small glowing pouch (hidden stash: a
##     faint light, its subtle clue) or a large glowing chest (parkour treasure), without collision
##     (walking over the item collects it, LootPickups; development look until PBZ-180); shown until
##     collected (show_loot);
##   - "SpawnPoints": one Marker3D per spawn slot in slot order, facing the main area (PBZ-085);
##   - "RefillZones": the gas refill station of every slot (Area3D, group "refill_zone", meta
##     `spawn_slot`, its box; geometric checks only, so monitoring is off);
##   - "SpawnPads": a projected ring marking each station on the ground (development look until
##     PBZ-139/PBZ-180);
## and the elimination boundary (`playable_bounds` = the definition's bounds) and gravity
## multiplier. Everything is seed-derived and identical on every peer; nothing here is networked.
## Teardown is freeing the node: meshes, shapes and bodies belong to it (only the biome materials
## and the hazard, pad and zone materials are shared and kept, bounded by the number of biomes).

const SCENE := "res://world/generated/generated_arena.tscn"
## Lava surfaces sit this far above their ground (no z-fighting with the floor below).
const LAVA_LIFT := 0.02
const LAVA_COLOUR := Color(1.0, 0.36, 0.06)
const LAVA_GLOW := Color(1.0, 0.28, 0.02)
const PAD_COLOUR := Color(0.2, 0.85, 0.9, 0.75)
## PBZ-136: the pad's colour at full glow (over 1: a bright HDR glow under the bloom setting).
const PAD_GLOW := Color(0.7, 1.6, 1.7, 1.0)
## Pad decal: projected down from this height above the spawn over this depth.
const PAD_HEIGHT := 0.6
const PAD_DEPTH := 1.2

## PBZ-105 objective zones (development look until PBZ-180): the ground ring and the faint wall.
const ZONE_RING_COLOUR := Color(1.0, 0.82, 0.12, 0.9)
const ZONE_WALL_COLOUR := Color(1.0, 0.86, 0.2, 0.14)
## PBZ-107: a moving hill's next location (preview) at this share of the markers' transparency.
const ZONE_PREVIEW_ALPHA := 0.4

## PBZ-109 loot (development look until PBZ-180): gold, chest wood, locker metal, stash cloth; the
## lights of stashes (a faint clue) and treasures.
const LOOT_GOLD := Color(1.0, 0.78, 0.18)
const LOOT_WOOD := Color(0.52, 0.31, 0.14)
const LOOT_METAL := Color(0.36, 0.45, 0.58)
const LOOT_CLOTH := Color(0.42, 0.3, 0.5)
const STASH_LIGHT := 0.25
const TREASURE_LIGHT := 1.2

## PBZ-100 portal group colours: hue of the first group, hue step between groups (PBZ-103 surfaces).
const PORTAL_HUE := 0.78
const PORTAL_HUE_STEP := 0.29

## Water surface (development look until PBZ-180).
const WATER_COLOUR := Color(0.22, 0.6, 0.95, 0.6)
const WATER_GLOW := Color(0.05, 0.2, 0.35)
## Airflow of wind zones and fans (development look until PBZ-180): a faint unshaded box and, for
## wind, flat arrows on the ground pointing downwind.
const AIRFLOW_COLOUR := Color(0.9, 0.96, 1.0, 0.1)
const ARROW_COLOUR := Color(0.95, 0.98, 1.0, 0.55)
const ARROW_SIZE := Vector3(1.2, 1.6, 0.03)
const ARROW_LIFT := 0.08
## PBZ-096 pads: an arrow on the pad pointing at the target and a ring around the landing point.
const PAD_ARROW_LIFT := 0.02
const LANDING_RING := Vector2(1.1, 1.4)
const LANDING_LIFT := 0.04

static var _lava_material: StandardMaterial3D
static var _water_material: StandardMaterial3D
static var _airflow_material: StandardMaterial3D
static var _arrow_material: StandardMaterial3D
static var _pad_texture: GradientTexture2D
static var _zone_material: StandardMaterial3D
static var _loot_materials: Dictionary = {}

## The resolved descriptor and definition this arena was built from.
var descriptor: GenDescriptor
var definition: Dictionary = {}
## The lethal records (HazardKit) for the runtime (PBZ-099: lethal_hazard).
var hazards: Array = []
## The environmental feature records (FeatureKit, PBZ-094/095/096/097): ice sheets, water basins,
## wind zones, fans, launch pads and moving platforms.
var features: Array = []
## PBZ-097: the moving platform bodies in record order (index = MovingPlatform.index).
var platforms: Array[MovingPlatform] = []
## PBZ-098: the collapse bridges in record order (index = CollapseBridge.index, the Collapses key).
var bridges: Array[CollapseBridge] = []
## PBZ-105: the scoring zones (ObjectiveKit; mode "none" on a combat-only arena).
var objectives: Dictionary = ObjectiveKit.none()
## PBZ-109: the loot (LootKit; no items on an arena without loot).
var loot: Dictionary = LootKit.none()
## PBZ-100: the portals with their frames and link transforms (empty without portals).
var portals := PortalNetwork.new()
## Respawn countdown camera positions by slot (PBZ-085 `view`; the countdown view, PBZ-139).
var spawn_views := PackedVector3Array()
## The generation summary (GenResult.summary()) and the time the nodes took to build (µs).
var generation_summary := ""
var build_usec := 0
## PBZ-089: built from the host's transferred layout instead of this PC's own generation.
var from_layout := false


## Builds the arena's nodes from `arena_definition`; call before adding the arena to the tree.
## Returns "" or why the definition cannot be built (nothing is built then).
func setup(arena_descriptor: GenDescriptor, arena_definition: Dictionary, summary := "") -> String:
	var started := Time.get_ticks_usec()
	var problem := definition_error(arena_definition)
	if problem != "":
		return problem
	descriptor = arena_descriptor
	definition = arena_definition
	generation_summary = summary
	var biome := str(definition["biome"])
	var pieces: Array = definition["terrain"]
	playable_bounds = GenGeometry.bounds_aabb(definition["bounds"])
	gravity_multiplier = float(definition.get("gravity", 1.0))
	var span := GenGeometry.terrain_aabb(pieces).size
	add_child(ArenaLook.build(biome, maxf(span.x, span.z)))
	var terrain := TerrainBuilder.build(pieces, ArenaLook.materials(biome))
	if terrain == null:
		return "terrain could not be built"
	add_child(terrain)
	hazards = definition["hazards"]
	add_child(_hazard_nodes(hazards))
	features = definition.get("features", [])
	add_child(_feature_nodes(features))
	add_child(_platform_nodes(features, ArenaLook.materials(biome)))
	add_child(_bridge_nodes(features, ArenaLook.materials(biome)))
	portals = PortalNetwork.of(features)
	add_child(_portal_nodes(portals))
	objectives = definition.get("objectives", ObjectiveKit.none())
	add_child(_objective_nodes(objectives))
	loot = definition.get("loot", LootKit.none())
	add_child(_loot_nodes(loot))
	_spawn_nodes(definition["spawns"])
	set_meta(&"arena_stats", {pieces = pieces.size(), hazards = hazards.size(), features = features.size(), spawns = spawn_points_count(),
		zones = (objectives["zones"] as Array).size(), loot = (loot["items"] as Array).size()})
	build_usec = Time.get_ticks_usec() - started
	return ""


## Why `d` cannot be built as an arena ("" when it can): the records this node reads.
static func definition_error(d: Dictionary) -> String:
	if not d.get("biome") is String or not d.get("terrain") is Array or not d.get("hazards") is Array \
			or not d.get("spawns") is Array or not d.get("bounds") is Dictionary:
		return "arena definition incomplete"
	var problem := TerrainKit.terrain_error(d["terrain"])
	if problem != "":
		return "terrain: " + problem
	problem = HazardKit.hazards_error(d["hazards"])
	if problem != "":
		return "hazards: " + problem
	var listed: Variant = d.get("features", [])  # PBZ-094; absent in definitions made before it
	if not listed is Array:
		return "features malformed"
	problem = FeatureKit.features_error(listed)
	if problem != "":
		return "features: " + problem
	problem = ObjectiveKit.objectives_error(d.get("objectives", ObjectiveKit.none()))  # PBZ-105; absent before it: none
	if problem != "":
		return problem
	problem = LootKit.loot_error(d.get("loot", LootKit.none()))  # PBZ-109; absent before it: none
	if problem != "":
		return problem
	var bounds: Dictionary = d["bounds"]
	if not bounds.get("center") is Vector3 or not bounds.get("size") is Vector3 or not (bounds["center"] as Vector3).is_finite() \
			or not (bounds["size"] as Vector3).is_finite() or (bounds["size"] as Vector3).x <= 0.0 or (bounds["size"] as Vector3).y <= 0.0 \
			or (bounds["size"] as Vector3).z <= 0.0:
		return "bounds malformed"
	var gravity: Variant = d.get("gravity", 1.0)
	if not (gravity is float or gravity is int) or not is_finite(float(gravity)) or float(gravity) <= 0.0:
		return "gravity malformed"
	var spawns: Array = d["spawns"]
	if spawns.is_empty() or spawns.size() > Session.SPAWN_COUNT:
		return "spawn count %d" % spawns.size()
	for k in spawns.size():
		var s: Variant = spawns[k]
		if not s is Dictionary or int((s as Dictionary).get("slot", -1)) != k or not (s as Dictionary).get("position") is Vector3 \
				or not ((s as Dictionary)["position"] as Vector3).is_finite() or not ((s as Dictionary).get("yaw") is float or (s as Dictionary).get("yaw") is int) \
				or not (s as Dictionary).get("view") is Vector3 or not (s as Dictionary).get("refill") is Dictionary \
				or not ((s as Dictionary)["refill"] as Dictionary).get("center") is Vector3 or not ((s as Dictionary)["refill"] as Dictionary).get("size") is Vector3:
			return "spawn %d malformed" % k
	return ""


func spawn_points_count() -> int:
	var holder := get_node_or_null("SpawnPoints")
	return holder.get_child_count() if holder else 0


## PBZ-088: the countdown camera of spawn `index`: the generated view position, looking at the
## character's chest.
func respawn_view(index: int) -> Transform3D:
	if spawn_views.is_empty():
		return super.respawn_view(index)
	var slot := posmod(index, spawn_views.size())
	var target := spawn_transform(slot).origin + Vector3.UP * (GenSpawnStage.VIEW_TARGET - GenSpawnStage.LIFT)
	return _looking_at(spawn_views[slot], target)


## "rocky temple · 96 m · gravity ×0.5 · 2 hills · seed 0000-0007-BF6HA" (diagnostics; gravity shown
## when not 1, objectives when the arena has any: ObjectiveKit.summary).
func describe() -> String:
	if definition.is_empty():
		return "not built"
	var gravity := float(definition.get("gravity", 1.0))
	var hills := ObjectiveKit.summary(objectives)
	return "%s %s · %s m%s%s · seed %s%s" % [str(definition["biome"]), str((definition["topology"] as Dictionary).get("family", "?")) if definition.get("topology") is Dictionary else "?",
		str((definition["size"] as Dictionary).get("diameter", "?")) if definition.get("size") is Dictionary else "?",
		(" · gravity ×%s" % GenSelectionStage.gravity_text(gravity)) if gravity != 1.0 else "", (" · " + hills) if hills != "" else "",
		GenDescriptor.seed_text(descriptor.seed_value) if descriptor != null else "?", " · fallback" if descriptor != null and descriptor.fallback else ""]


func _hazard_nodes(records: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Hazards"
	for record: Dictionary in records:
		var ring := PackedVector2Array()
		for p: Vector2 in record["points"]:
			ring.append(p)
		var indices := Geometry2D.triangulate_polygon(ring)
		if indices.is_empty():
			continue  # validated records always triangulate; never block an arena on a look
		var y := (record["center"] as Vector3).y + LAVA_LIFT
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		for i in indices:
			vertices.append(Vector3(ring[i].x, y, ring[i].y))
			normals.append(Vector3.UP)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var surface := MeshInstance3D.new()
		surface.name = "Lava_%s" % str(record["id"])
		surface.mesh = mesh
		surface.material_override = lava_material()
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		surface.set_meta(&"hazard_id", str(record["id"]))
		root.add_child(surface)
	return root


func _feature_nodes(records: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Features"
	for record: Dictionary in FeatureKit.of_kind(records, "water"):
		var size: Vector3 = record["size"]
		var volume := WaterVolume.new()
		volume.name = "Water_%s" % str(record["id"])
		volume.transform = FeatureKit.water_transform(record)
		volume.set_meta(&"feature_id", str(record["id"]))
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		volume.add_child(shape)
		var surface := MeshInstance3D.new()
		surface.name = "Surface"
		var plane := PlaneMesh.new()
		plane.size = Vector2(size.x, size.z)
		surface.mesh = plane
		surface.position = Vector3.UP * size.y * 0.5
		surface.material_override = water_material()
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		volume.add_child(surface)
		root.add_child(volume)
	for record: Dictionary in arena_airflow(records):
		root.add_child(_airflow_node(record))
	for record: Dictionary in FeatureKit.of_kind(records, "pad"):
		root.add_child(_pad_node(record))
	return root


## PBZ-097: the moving platform bodies of the platform records, in record order.
func _platform_nodes(records: Array, materials: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Platforms"
	platforms.clear()
	for record: Dictionary in FeatureKit.of_kind(records, "platform"):
		var body := MovingPlatform.build(record, platforms.size(), materials.get(GenPlatformStage.MATERIAL))
		platforms.append(body)
		root.add_child(body)
	return root


## PBZ-097: the platform with rider reference `index`, or null.
func moving_platform(index: int) -> MovingPlatform:
	return platforms[index] if index >= 0 and index < platforms.size() else null


## PBZ-097: every moving platform of the arena, in record order.
func moving_platforms() -> Array[MovingPlatform]:
	return platforms


## PBZ-098: the collapse bridges of the collapse records ("Bridge_<id>" under "Bridges"), in record
## order.
func _bridge_nodes(records: Array, materials: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Bridges"
	bridges.clear()
	for record: Dictionary in FeatureKit.of_kind(records, "collapse"):
		var bridge := CollapseBridge.build(record, bridges.size(), materials.get(GenCollapseStage.MATERIAL))
		bridges.append(bridge)
		root.add_child(bridge)
	return root


## PBZ-098: every collapse bridge of the arena, in record order.
func collapse_bridges() -> Array[CollapseBridge]:
	return bridges


## PBZ-100/PBZ-103: the portals' PortalViews ("Portals"): one surface per portal ("Portal_<id>")
## lining its pocket, in the colour of its group.
func _portal_nodes(net: PortalNetwork) -> PortalViews:
	var colours: Array[Color] = []
	colours.resize(net.size())
	var groups := PortalKit.groups(net.records)
	for g in groups.size():
		for i: int in groups[g]:
			colours[i] = Color.from_hsv(fposmod(PORTAL_HUE + g * PORTAL_HUE_STEP, 1.0), 0.7, 1.0)
	return PortalViews.build(net, colours)


## PBZ-100: the arena's portal network.
func portal_network() -> PortalNetwork:
	return portals


## PBZ-096: the LaunchPad trigger of a pad record ("Pad_<id>": its box, the record's launch as
## local direction and speed) with an arrow on the pad and a ring at the landing point
## (development look until PBZ-180).
func _pad_node(record: Dictionary) -> LaunchPad:
	var size: Vector3 = record["size"]
	var launch: Vector3 = record["launch"]
	var pad := LaunchPad.new()
	pad.name = "Pad_%s" % str(record["id"])
	pad.transform = FeatureKit.pad_transform(record)
	pad.direction = pad.transform.basis.inverse() * launch.normalized()
	pad.speed = launch.length()
	pad.set_meta(&"feature_id", str(record["id"]))
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	pad.add_child(shape)
	var arrow_mesh := PrismMesh.new()
	arrow_mesh.size = ARROW_SIZE
	var arrow := MeshInstance3D.new()
	arrow.name = "Arrow"
	arrow.mesh = arrow_mesh
	arrow.material_override = arrow_material()
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arrow.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, -size.y * 0.5 + PAD_ARROW_LIFT, 0.0))
	pad.add_child(arrow)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = LANDING_RING.x
	ring_mesh.outer_radius = LANDING_RING.y
	var ring := MeshInstance3D.new()
	ring.name = "Landing"
	ring.mesh = ring_mesh
	ring.material_override = arrow_material()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(1.0, 0.05, 1.0)
	ring.top_level = true
	ring.position = (record["target"] as Vector3) + Vector3.UP * LANDING_LIFT
	pad.add_child(ring)
	return pad


## The wind zone and fan records of `records`, in list order.
static func arena_airflow(records: Array) -> Array:
	return records.filter(func(f: Dictionary) -> bool: return str(f.get("kind", "")) in FeatureKit.AIRFLOW)


## PBZ-095: the ForceVolume of a wind zone or fan record ("Wind_<id>", "Fan_<id>") with its box,
## direction and strength, and its development look.
func _airflow_node(record: Dictionary) -> ForceVolume:
	var size: Vector3 = record["size"]
	var fan := str(record["kind"]) == "fan"
	var volume := ForceVolume.new()
	volume.name = "%s_%s" % ["Fan" if fan else "Wind", str(record["id"])]
	volume.kind = ForceVolume.Kind.FAN if fan else ForceVolume.Kind.WIND
	volume.direction = FeatureKit.airflow_local_direction(record)
	volume.strength = float(record["strength"])
	volume.transform = FeatureKit.airflow_transform(record)
	volume.set_meta(&"feature_id", str(record["id"]))
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	volume.add_child(shape)
	var look := MeshInstance3D.new()
	look.name = "Airflow"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	look.mesh = box_mesh
	look.material_override = airflow_material()
	look.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	volume.add_child(look)
	if not fan:
		# Arrows lying on the ground along the zone's axis, pointing downwind (local -z).
		var arrow_mesh := PrismMesh.new()
		arrow_mesh.size = ARROW_SIZE
		for k in 3:
			var arrow := MeshInstance3D.new()
			arrow.name = "Arrow%d" % k
			arrow.mesh = arrow_mesh
			arrow.material_override = arrow_material()
			arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			arrow.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, -size.y * 0.5 + ARROW_LIFT, size.z * (k - 1) * 0.3))
			volume.add_child(arrow)
	return volume


## PBZ-105: the zone markers of `record` (ObjectiveKit), each shown while its zone is active.
func _objective_nodes(record: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Objectives"
	for zone: Dictionary in record["zones"]:
		var node := Node3D.new()
		node.name = "Zone_%s" % zone["id"]
		var c: Vector3 = zone["center"]
		var radius := float(zone["radius"])
		var bottom := float(zone["bottom"])
		var top := float(zone["top"])
		node.position = Vector3(c.x, (bottom + top) * 0.5, c.z)
		var ring := Decal.new()
		ring.name = "Ring"
		ring.size = Vector3(radius * 2.0, top - bottom, radius * 2.0)
		ring.texture_albedo = pad_texture()
		ring.modulate = ZONE_RING_COLOUR
		ring.cull_mask = TerrainBuilder.RENDER_LAYER  # the ground only, never characters standing in it
		node.add_child(ring)
		var wall := MeshInstance3D.new()
		wall.name = "Wall"
		var mesh := CylinderMesh.new()
		mesh.top_radius = radius
		mesh.bottom_radius = radius
		mesh.height = top - bottom
		mesh.cap_top = false
		mesh.cap_bottom = false
		mesh.radial_segments = 48
		mesh.rings = 1
		wall.mesh = mesh
		wall.material_override = zone_material().duplicate()  # PBZ-106: tinted per zone (Objectives)
		wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(wall)
		node.visible = ObjectiveKit.active(record, zone, 0.0)
		holder.add_child(node)
	return holder


## PBZ-105: shows or hides the marker of zone `id` (the objective runtime follows its activation).
func set_zone_active(id: String, on: bool) -> void:
	var node := get_node_or_null("Objectives/Zone_%s" % id) as Node3D
	if node != null:
		node.visible = on


## PBZ-106: the arena's objective record (ObjectiveKit).
func objective_record() -> Dictionary:
	return objectives


## PBZ-106 (Objectives): zone `index` (record order) shown while `on`, its ring and wall tinted
## `tint` (their own transparency kept). PBZ-107: `preview` (a moving hill's next location) shows
## them faint (ZONE_PREVIEW_ALPHA of their transparency).
func show_zone(index: int, on: bool, tint: Color, preview := false) -> void:
	var holder := get_node_or_null("Objectives")
	if holder == null or index < 0 or index >= holder.get_child_count():
		return
	var node := holder.get_child(index) as Node3D
	node.visible = on
	var faint := ZONE_PREVIEW_ALPHA if preview else 1.0
	var ring := node.get_node_or_null("Ring") as Decal
	if ring != null:
		ring.modulate = Color(tint, ZONE_RING_COLOUR.a * faint)
	var wall := node.get_node_or_null("Wall") as MeshInstance3D
	if wall != null and wall.material_override is StandardMaterial3D:
		(wall.material_override as StandardMaterial3D).albedo_color = Color(tint, ZONE_WALL_COLOUR.a * faint)


## PBZ-109: the arena's loot record (LootKit).
func loot_record() -> Dictionary:
	return loot


## PBZ-109 (LootPickups): loot item `index` (record order) shown while `on`.
func show_loot(index: int, on: bool) -> void:
	var holder := get_node_or_null("Loot")
	if holder != null and index >= 0 and index < holder.get_child_count():
		(holder.get_child(index) as Node3D).visible = on


func _loot_nodes(record: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Loot"
	for entry: Dictionary in record["items"]:
		var node := Node3D.new()
		node.name = "Loot_%s" % entry["id"]
		node.position = entry["point"]
		var kind := str(entry["kind"])
		match kind:
			"loose":
				var coin := CylinderMesh.new()
				coin.top_radius = 0.2
				coin.bottom_radius = 0.2
				coin.height = 0.06
				coin.radial_segments = 20
				coin.rings = 1
				for k in 2:
					var piece := _loot_mesh(coin, "gold", Vector3(0.0, 0.42 + 0.1 * k, 0.0))
					piece.rotation = Vector3(PI / 2.0, 0.6 * k, 0.0)
					node.add_child(piece)
			"chest", "treasure":
				var scale := 1.3 if kind == "treasure" else 1.0
				var box := BoxMesh.new()
				box.size = Vector3(0.9, 0.55, 0.6) * scale
				node.add_child(_loot_mesh(box, "gold" if kind == "treasure" else "wood", Vector3(0.0, 0.275 * scale, 0.0)))
				var band := BoxMesh.new()
				band.size = Vector3(0.94, 0.08, 0.64) * scale
				node.add_child(_loot_mesh(band, "wood" if kind == "treasure" else "gold", Vector3(0.0, 0.5 * scale, 0.0)))
				if kind == "treasure":
					node.add_child(_loot_light(TREASURE_LIGHT, 4.0, 0.9))
			"locker":
				var body := BoxMesh.new()
				body.size = Vector3(0.6, 1.5, 0.5)
				node.add_child(_loot_mesh(body, "metal", Vector3(0.0, 0.75, 0.0)))
				var handle := BoxMesh.new()
				handle.size = Vector3(0.06, 0.3, 0.06)
				node.add_child(_loot_mesh(handle, "gold", Vector3(0.18, 0.85, 0.28)))
			"stash":
				var pouch := SphereMesh.new()
				pouch.radius = 0.25
				pouch.height = 0.38
				pouch.radial_segments = 12
				pouch.rings = 6
				node.add_child(_loot_mesh(pouch, "cloth", Vector3(0.0, 0.19, 0.0)))
				node.add_child(_loot_light(STASH_LIGHT, 2.0, 0.4))
		holder.add_child(node)
	return holder


static func _loot_mesh(mesh: Mesh, look: String, at: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = at
	part.material_override = loot_material(look)
	return part


static func _loot_light(energy: float, reach: float, height: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = LOOT_GOLD
	light.light_energy = energy
	light.omni_range = reach
	light.position = Vector3(0.0, height, 0.0)
	light.shadow_enabled = false
	return light


## PBZ-109: the shared loot materials ("gold", "wood", "metal", "cloth").
static func loot_material(look: String) -> StandardMaterial3D:
	if not _loot_materials.has(look):
		var m := StandardMaterial3D.new()
		m.albedo_color = {"gold": LOOT_GOLD, "wood": LOOT_WOOD, "metal": LOOT_METAL, "cloth": LOOT_CLOTH}.get(look, LOOT_GOLD)
		if look == "gold":
			m.metallic = 0.8
			m.roughness = 0.3
			m.emission_enabled = true
			m.emission = LOOT_GOLD
			m.emission_energy_multiplier = 0.35
		_loot_materials[look] = m
	return _loot_materials[look]


## PBZ-136 (MatchWorld.set_refill_glow): the spawn pad between its resting colour and PAD_GLOW.
func set_refill_glow(index: int, strength: float) -> void:
	var pad := get_node_or_null("SpawnPads/Pad%d" % (_spawn_key(index) + 1)) as Decal
	if pad != null:
		pad.modulate = PAD_COLOUR.lerp(PAD_GLOW, clampf(strength, 0.0, 1.0))


func _spawn_nodes(records: Array) -> void:
	var points := Node3D.new()
	points.name = "SpawnPoints"
	var zones := Node3D.new()
	zones.name = "RefillZones"
	var pads := Node3D.new()
	pads.name = "SpawnPads"
	spawn_views.clear()
	for record: Dictionary in records:
		var k := int(record["slot"])
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % (k + 1)
		marker.transform = Transform3D(Basis(Vector3.UP, float(record["yaw"])), record["position"])
		points.add_child(marker)
		var refill: Dictionary = record["refill"]
		var zone := Area3D.new()
		zone.name = "RefillZone%d" % (k + 1)
		zone.position = refill["center"]
		zone.collision_layer = 0
		zone.collision_mask = 2  # player
		zone.monitoring = false
		zone.monitorable = false
		zone.set_meta(&"spawn_slot", k)
		zone.add_to_group(&"refill_zone", true)
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		var box := BoxShape3D.new()
		box.size = refill["size"]
		shape.shape = box
		zone.add_child(shape)
		zones.add_child(zone)
		var pad := Decal.new()
		pad.name = "Pad%d" % (k + 1)
		var size: Vector3 = refill["size"]
		pad.size = Vector3(size.x, PAD_DEPTH, size.z)
		pad.position = (record["position"] as Vector3) + Vector3.UP * (PAD_HEIGHT - PAD_DEPTH * 0.5)
		pad.texture_albedo = pad_texture()
		pad.modulate = PAD_COLOUR
		pad.cull_mask = TerrainBuilder.RENDER_LAYER  # the ground only, never characters standing on it
		pads.add_child(pad)
		spawn_views.append(record["view"])
	add_child(points)
	add_child(zones)
	add_child(pads)


## PBZ-099: the lethal record whose volume holds the feet at `pos` (HazardKit.lethal_at: from the
## lava's floor to HazardKit.LETHAL_HEIGHT over its surface, inside its footprint), or {}.
func lethal_hazard(pos: Vector3) -> Dictionary:
	return HazardKit.lethal_at(hazards, pos)


## The shared lava look (development look until PBZ-180): bright paint-lava that glows.
static func lava_material() -> StandardMaterial3D:
	if _lava_material == null:
		_lava_material = StandardMaterial3D.new()
		_lava_material.albedo_color = LAVA_COLOUR
		_lava_material.emission_enabled = true
		_lava_material.emission = LAVA_GLOW
		_lava_material.emission_energy_multiplier = 1.6
		_lava_material.roughness = 0.35
		_lava_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _lava_material


static func water_material() -> StandardMaterial3D:
	if _water_material == null:
		_water_material = StandardMaterial3D.new()
		_water_material.albedo_color = WATER_COLOUR
		_water_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_water_material.emission_enabled = true
		_water_material.emission = WATER_GLOW
		_water_material.roughness = 0.08
		_water_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _water_material


## Shared airflow box material (wind zones and fans).
static func airflow_material() -> StandardMaterial3D:
	if _airflow_material == null:
		_airflow_material = StandardMaterial3D.new()
		_airflow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_airflow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_airflow_material.albedo_color = AIRFLOW_COLOUR
		_airflow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _airflow_material


## Shared wind arrow material.
static func arrow_material() -> StandardMaterial3D:
	if _arrow_material == null:
		_arrow_material = StandardMaterial3D.new()
		_arrow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_arrow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_arrow_material.albedo_color = ARROW_COLOUR
	return _arrow_material


## PBZ-105: the shared faint wall of the objective zones.
static func zone_material() -> StandardMaterial3D:
	if _zone_material == null:
		_zone_material = StandardMaterial3D.new()
		_zone_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_zone_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_zone_material.albedo_color = ZONE_WALL_COLOUR
		_zone_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _zone_material


## A soft ring (transparent centre and outside) for the refill station decals.
static func pad_texture() -> GradientTexture2D:
	if _pad_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.62, 0.72, 0.86, 0.94, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.9),
			Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0)])
		_pad_texture = GradientTexture2D.new()
		_pad_texture.gradient = gradient
		_pad_texture.fill = GradientTexture2D.FILL_RADIAL
		_pad_texture.fill_from = Vector2(0.5, 0.5)
		_pad_texture.fill_to = Vector2(1.0, 0.5)
		_pad_texture.width = 128
		_pad_texture.height = 128
	return _pad_texture
