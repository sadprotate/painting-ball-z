extends SceneTree
## Generates the MFT test map scenes (world/test_map/). Run after changing this file:
##   godot --headless --path . -s res://tools/build_test_map.gd -- --provider=none
## Output: world/test_map/test_map.tscn (root uses MatchWorld), one scene per area under
## world/test_map/areas/, and shared materials under world/test_map/materials/.
## The generated scenes are ordinary editable scenes, but regenerating overwrites them: change
## the map here, not in the editor. Layout: docs/features/testing_diagnostics.md "Test map".

const OUT := "res://world/test_map/"
const CONCRETE := &"concrete"
const METAL := &"metal"

var _mats := {}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "areas"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "materials"))
	_make_materials()
	var root := Node3D.new()
	root.name = "TestMap"
	root.set_script(load("res://game/match_world.gd"))
	root.set("playable_bounds", AABB(Vector3(-70, -12, -70), Vector3(140, 50, 140)))
	_add(root, _environment())
	_add_area(root, "arena", _arena())
	_spawn_points(root)
	_save(root, OUT + "test_map.tscn")
	print("Test map generated.")
	quit()


# --- Areas ----------------------------------------------------------------------------------

## Central arena: concrete floor with a metal plate, low walls with an opening to each area.
func _arena() -> Node3D:
	var a := Node3D.new()
	_box(a, "Floor", Vector3(28, 0.5, 28), Vector3(0, -0.25, 0), "concrete", CONCRETE)
	_box(a, "MetalPlate", Vector3(6, 0.04, 6), Vector3(-8, 0.02, 8), "metal", METAL)
	for side in 4:
		var rot := Basis(Vector3.UP, side * PI * 0.5)
		for half in [-1, 1]:
			var center := rot * Vector3(half * 8.0, 0.6, -14.0)
			var size := rot * Vector3(12.0, 1.2, 0.4)
			_box(a, "Wall%d%s" % [side, "L" if half < 0 else "R"], size.abs(), center, "wall", CONCRETE)
	return a


func _spawn_points(root: Node3D) -> void:
	var holder := Node3D.new()
	holder.name = "SpawnPoints"
	_add(root, holder)
	for i in 8:
		var angle := TAU * i / 8.0
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % (i + 1)
		var pos := Vector3(sin(angle), 0.0, cos(angle)) * 5.0 + Vector3(0, 0.05, 0)
		marker.transform = Transform3D(Basis(Vector3.UP, angle), pos)  # facing the centre
		_add(holder, marker)


func _environment() -> Node3D:
	var env_root := Node3D.new()
	env_root.name = "Environment"
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.55, 0.57, 0.6)
	sky_mat.sky_horizon_color = Color(0.75, 0.75, 0.76)
	sky_mat.ground_horizon_color = Color(0.6, 0.6, 0.6)
	sky_mat.ground_bottom_color = Color(0.3, 0.3, 0.3)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	env_root.add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	env_root.add_child(sun)
	return env_root


# --- Helpers --------------------------------------------------------------------------------

func _make_materials() -> void:
	_material("concrete", Color(0.55, 0.55, 0.55), 0.0, 0.95)
	_material("wall", Color(0.68, 0.68, 0.68), 0.0, 0.9)
	_material("metal", Color(0.62, 0.63, 0.65), 0.85, 0.35)
	_material("dark", Color(0.3, 0.3, 0.3), 0.0, 0.9)
	_material("trim", Color(0.85, 0.85, 0.85), 0.0, 0.8)


func _material(key: String, color: Color, metallic: float, roughness: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	var path := OUT + "materials/%s.tres" % key
	ResourceSaver.save(mat, path)
	_mats[key] = load(path)


## Static box with collision and a surface tag (meta "surface", see SurfaceLibrary).
func _box(parent: Node, box_name: String, size: Vector3, center: Vector3, mat: String,
		surface: StringName, rotation_y: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = box_name
	body.transform = Transform3D(Basis(Vector3.UP, rotation_y), center)
	body.set_meta(&"surface", surface)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh.mesh = box_mesh
	mesh.material_override = _mats[mat]
	body.add_child(mesh)
	parent.add_child(body)
	return body


func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)


## Saves an area as its own scene and instances it under the map root.
func _add_area(root: Node3D, area_name: String, area: Node3D, at: Vector3 = Vector3.ZERO) -> void:
	area.name = area_name.to_pascal_case()
	var path := OUT + "areas/%s.tscn" % area_name
	_save(area, path)
	var instance := (load(path) as PackedScene).instantiate() as Node3D
	instance.position = at
	root.add_child(instance)


func _save(root: Node, path: String) -> void:
	_set_owner(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("Could not save %s (%d)." % [path, err])
	root.free()


func _set_owner(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		if child.scene_file_path == "":
			_set_owner(child, owner)
