class_name TerrainBuilder
extends RefCounted
## PBZ-078 (PROCEDURAL_GENERATION.md §4.2 and §15, GEN-06; generation.md "Modular terrain
## pieces"): builds the nodes of an arena definition's terrain pieces (TerrainKit). Render meshes
## and collision come from the same geometry: each piece's triangles (TerrainKit.local_triangles)
## are merged into one ArrayMesh per material and 64 m chunk of the piece's bounds centre (shared materials, few draw calls,
## frustum culling per chunk), and each piece gets one collision shape with exactly that surface:
## BoxShape3D for boxes, ConvexPolygonShape3D for wedges and convex prisms, otherwise a
## ConcavePolygonShape3D of the very same triangles. Shapes are grouped in one StaticBody3D per
## (surface, acoustic) pair carrying the `surface` meta read by SurfaceLibrary (footsteps, ice) and
## `acoustic_material`. Building is deterministic and identical on every peer; nothing is networked.
## Materials: `materials` maps a piece's material key to a Material (the biome profile, PBZ-083);
## missing keys use a plain development colour per key.

const CHUNK_SIZE := 64.0
## PBZ-088: terrain meshes also render on this layer, which ground decals (refill station pads,
## GeneratedArena) target so they never project onto characters standing on the ground.
const RENDER_LAYER := 1 << 18
## Development colours per material key until the biome profiles supply materials (PBZ-083).
const DEVELOPMENT_COLOURS := {
	"ground": Color(0.47, 0.64, 0.36), "rock": Color(0.52, 0.5, 0.48), "path": Color(0.74, 0.66, 0.5),
	"structure": Color(0.8, 0.78, 0.72), "accent": Color(0.86, 0.47, 0.3), "ice": Color(0.76, 0.9, 1.0),
	"snow": Color(0.95, 0.96, 1.0), "sand": Color(0.9, 0.82, 0.6),
}

static var _development_materials := {}


## The terrain node ("Terrain") of `pieces` (validated with TerrainKit.terrain_error first; an
## invalid terrain builds nothing and returns null). Meta "terrain_stats": pieces, triangles,
## meshes, bodies, shapes.
static func build(pieces: Array, materials: Dictionary = {}) -> Node3D:
	var problem := TerrainKit.terrain_error(pieces)
	if problem != "":
		push_error("TerrainBuilder: %s" % problem)
		return null
	var root := Node3D.new()
	root.name = "Terrain"
	var meshes := Node3D.new()
	meshes.name = "Meshes"
	root.add_child(meshes)
	var bodies := Node3D.new()
	bodies.name = "Bodies"
	root.add_child(bodies)
	var surfaces := {}  # chunk key -> [material key, Array of vertex arrays, Array of normal arrays]
	var body_of := {}  # "surface|acoustic" -> StaticBody3D
	var triangles := 0
	for index in pieces.size():
		var piece: Dictionary = pieces[index]
		var xf := TerrainKit.transform_of(piece)
		var local := TerrainKit.local_triangles(piece)
		triangles += TerrainKit.triangle_count(piece)
		var bounds := AABB(xf * local[0], Vector3.ZERO)
		for v in local:
			bounds = bounds.expand(xf * v)
		var centre := bounds.get_center()
		var key := "%s|%d|%d" % [piece.material, floori(centre.x / CHUNK_SIZE), floori(centre.z / CHUNK_SIZE)]
		if not surfaces.has(key):
			surfaces[key] = [str(piece.material), [], []]
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		vertices.resize(local.size())
		normals.resize(local.size())
		for t in range(0, local.size(), 3):
			var a := xf * local[t]
			var b := xf * local[t + 1]
			var c := xf * local[t + 2]
			var n := (c - a).cross(b - a).normalized()
			vertices[t] = a
			vertices[t + 1] = b
			vertices[t + 2] = c
			normals[t] = n
			normals[t + 1] = n
			normals[t + 2] = n
		(surfaces[key][1] as Array).append(vertices)
		(surfaces[key][2] as Array).append(normals)
		var acoustic := str(piece.get("acoustic", "none"))
		var body_key := "%s|%s" % [piece.surface, acoustic]
		if not body_of.has(body_key):
			var body := StaticBody3D.new()
			body.name = "Body_%s_%s" % [piece.surface, acoustic]
			body.set_meta(&"surface", StringName(str(piece.surface)))
			body.set_meta(&"acoustic_material", StringName(acoustic))
			bodies.add_child(body)
			body_of[body_key] = body
		var shape := CollisionShape3D.new()
		shape.name = "Piece%d" % index
		shape.transform = xf
		shape.shape = collision_shape(piece, local)
		(body_of[body_key] as StaticBody3D).add_child(shape)
	var keys := surfaces.keys()
	keys.sort()
	for key: String in keys:
		var entry: Array = surfaces[key]
		var all_vertices := PackedVector3Array()
		var all_normals := PackedVector3Array()
		for part: PackedVector3Array in entry[1]:
			all_vertices.append_array(part)
		for part: PackedVector3Array in entry[2]:
			all_normals.append_array(part)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = all_vertices
		arrays[Mesh.ARRAY_NORMAL] = all_normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var instance := MeshInstance3D.new()
		instance.name = "Mesh_%s" % key.replace("|", "_").replace("-", "m")
		instance.mesh = mesh
		instance.layers = 1 | RENDER_LAYER
		var material_key: String = entry[0]
		instance.material_override = materials[material_key] if materials.has(material_key) else development_material(material_key)
		meshes.add_child(instance)
	root.set_meta(&"terrain_stats", {"pieces": pieces.size(), "triangles": triangles, "meshes": keys.size(),
		"bodies": body_of.size(), "shapes": pieces.size()})
	return root


## The collision shape of `piece` in its local frame (`local` = its local triangles).
static func collision_shape(piece: Dictionary, local: PackedVector3Array) -> Shape3D:
	if str(piece.kind) == "box":
		var box_shape := BoxShape3D.new()
		box_shape.size = piece["size"]
		return box_shape
	var hull := TerrainKit.convex_points(piece)
	if not hull.is_empty():
		var convex := ConvexPolygonShape3D.new()
		convex.points = hull
		return convex
	var concave := ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(local)
	return concave


static func development_material(key: String) -> Material:
	if not _development_materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = DEVELOPMENT_COLOURS.get(key, Color(0.6, 0.6, 0.6))
		material.roughness = 0.9
		_development_materials[key] = material
	return _development_materials[key]
