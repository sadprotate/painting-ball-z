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
	_add_area(root, "ground", _ground())
	_add_area(root, "arena", _arena())
	_add_area(root, "interaction", _interaction_area())
	_add_area(root, "lighting", _lighting_area())
	var ball := (load("res://game/objects/beach_ball.tscn") as PackedScene).instantiate() as Node3D
	ball.name = "BeachBall"
	ball.position = Vector3(0, 0.3, 0)
	root.add_child(ball)
	_spawn_points(root)
	_save(root, OUT + "test_map.tscn")
	print("Test map generated.")
	quit()


# --- Areas ----------------------------------------------------------------------------------

## One concrete ground slab under every area (top at y = 0). Its east edge is the controlled
## out-of-bounds drop (movement area).
func _ground() -> Node3D:
	var g := Node3D.new()
	_box(g, "Ground", Vector3(100, 1, 100), Vector3(0, -0.5, 0), "concrete", CONCRETE)
	return g


## Central arena (28 x 28 m): metal plate, low walls with an opening to each area.
## North: interaction plaza; west: lighting building; east: movement course; south: sound area.
func _arena() -> Node3D:
	var a := Node3D.new()
	_box(a, "MetalPlate", Vector3(6, 0.04, 6), Vector3(-8, 0.02, 8), "metal", METAL)
	for side in 4:
		var rot := Basis(Vector3.UP, side * PI * 0.5)
		for half in [-1, 1]:
			var center := rot * Vector3(half * 8.0, 0.6, -14.0)
			var size := rot * Vector3(12.0, 1.2, 0.4)
			_box(a, "Wall%d%s" % [side, "L" if half < 0 else "R"], size.abs(), center, "wall", CONCRETE)
	return a


## North plaza: a free-standing wall with a door (usable from both sides), a lamp above the door
## and its switch beside it. The readable signs are added by _signs().
func _interaction_area() -> Node3D:
	var a := Node3D.new()
	_wall_x(a, "DoorWall", -6.0, 6.0, -24.0, 3.0, "wall", 0.0, 1.0)
	var lamp := _fixture(a, "DoorLamp", Vector3(0, 2.75, -23.55), false, 7.0, 1.2)
	_switch(a, "DoorLampSwitch", Vector3(1.0, 1.3, -23.83), 0.0, [lamp], false)
	return a


## West building (roof, lamp-lit): ceiling lamp + switch at the entrance, spotlight + switch on
## the north wall aimed at a pillar (shadow test), and a dark room behind a second door
## (interior ambient forced to black; flashlight test).
func _lighting_area() -> Node3D:
	var a := Node3D.new()
	var x0 := -36.0
	var x1 := -16.0
	_wall_x(a, "NorthWall", x0, x1, -8.0, 3.0, "wall")
	_wall_x(a, "SouthWall", x0, x1, 8.0, 3.0, "wall")
	_wall_z(a, "WestWall", -8.0, 8.0, x0, 3.0, "wall")
	_wall_z(a, "EntranceWall", -8.0, 8.0, x1, 3.0, "wall", 0.0, 1.2)
	_wall_z(a, "DarkRoomWall", -8.0, 8.0, -30.0, 3.0, "wall", 4.0, 1.0)
	_box(a, "Roof", Vector3(x1 - x0 + 0.3, 0.3, 16.3), Vector3((x0 + x1) * 0.5, 3.15, 0), "dark", CONCRETE)
	var ceiling := _fixture(a, "CeilingLamp", Vector3(-23.0, 2.85, 0.0), true, 11.0, 1.6)
	_switch(a, "CeilingLampSwitch", Vector3(-16.18, 1.3, 1.4), -PI * 0.5, [ceiling], true)
	var spot := _spot_fixture(a, "Spotlight", Vector3(-26.0, 2.6, -7.6))
	_switch(a, "SpotlightSwitch", Vector3(-24.0, 1.3, -7.83), 0.0, [spot], false)
	_box(a, "ShadowPillar", Vector3(0.5, 2.0, 0.5), Vector3(-26.0, 1.0, -4.0), "trim", CONCRETE)
	_interior_ambient(a, "HallAmbient", Vector3(-23.0, 1.5, 0.0), Vector3(14.0, 3.0, 16.0), Color(0.09, 0.09, 0.09))
	_interior_ambient(a, "DarkRoomAmbient", Vector3(-33.0, 1.5, 0.0), Vector3(6.0, 3.0, 16.0), Color(0, 0, 0))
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

## Wall along X at z (x0..x1), 0.3 m thick. door_x (not NAN) cuts a doorway with a Door.
func _wall_x(parent: Node, wall_name: String, x0: float, x1: float, z: float, height: float,
		mat: String, door_x: float = NAN, door_width: float = 1.0) -> void:
	if is_nan(door_x):
		_box(parent, wall_name, Vector3(x1 - x0, height, 0.3), Vector3((x0 + x1) * 0.5, height * 0.5, z), mat, CONCRETE)
		return
	var left := door_x - door_width * 0.5
	var right := door_x + door_width * 0.5
	_box(parent, wall_name + "A", Vector3(left - x0, height, 0.3), Vector3((x0 + left) * 0.5, height * 0.5, z), mat, CONCRETE)
	_box(parent, wall_name + "B", Vector3(x1 - right, height, 0.3), Vector3((right + x1) * 0.5, height * 0.5, z), mat, CONCRETE)
	_box(parent, wall_name + "Header", Vector3(door_width, height - 2.12, 0.3), Vector3(door_x, (height + 2.12) * 0.5, z), mat, CONCRETE)
	_door(parent, wall_name + "Door", Vector3(door_x, 0, z), 0.0, door_width)


## Wall along Z at x (z0..z1). door_z (not NAN) cuts a doorway with a Door.
func _wall_z(parent: Node, wall_name: String, z0: float, z1: float, x: float, height: float,
		mat: String, door_z: float = NAN, door_width: float = 1.0) -> void:
	if is_nan(door_z):
		_box(parent, wall_name, Vector3(0.3, height, z1 - z0), Vector3(x, height * 0.5, (z0 + z1) * 0.5), mat, CONCRETE)
		return
	var low := door_z - door_width * 0.5
	var high := door_z + door_width * 0.5
	_box(parent, wall_name + "A", Vector3(0.3, height, low - z0), Vector3(x, height * 0.5, (z0 + low) * 0.5), mat, CONCRETE)
	_box(parent, wall_name + "B", Vector3(0.3, height, z1 - high), Vector3(x, height * 0.5, (high + z1) * 0.5), mat, CONCRETE)
	_box(parent, wall_name + "Header", Vector3(0.3, height - 2.12, door_width), Vector3(x, (height + 2.12) * 0.5, door_z), mat, CONCRETE)
	_door(parent, wall_name + "Door", Vector3(x, 0, door_z), -PI * 0.5, door_width)


func _door(parent: Node, door_name: String, at: Vector3, rotation_y: float, width: float) -> void:
	var door := Node3D.new()
	door.set_script(load("res://game/objects/door.gd"))
	door.name = door_name
	door.transform = Transform3D(Basis(Vector3.UP, rotation_y), at)
	door.set("width", width)
	door.set("material", _mats["metal"])
	parent.add_child(door)


## Ceiling/wall lamp: LightFixture with an OmniLight3D (shadows on) and an emissive "Lamp" mesh.
func _fixture(parent: Node, fixture_name: String, at: Vector3, on: bool, light_range: float, energy: float) -> Node3D:
	var fixture := Node3D.new()
	fixture.set_script(load("res://game/objects/light_fixture.gd"))
	fixture.name = fixture_name
	fixture.position = at
	fixture.set("is_on", on)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.position = Vector3(0, -0.2, 0)
	light.omni_range = light_range
	light.light_energy = energy
	light.light_color = Color(1.0, 0.97, 0.9)
	light.shadow_enabled = true
	light.shadow_bias = 0.05
	fixture.add_child(light)
	_lamp_mesh(fixture, Vector3(0.35, 0.08, 0.35))
	parent.add_child(fixture)
	return fixture


## Wall spotlight aimed down and forward (+Z of the wall it hangs on), shadows on.
func _spot_fixture(parent: Node, fixture_name: String, at: Vector3) -> Node3D:
	var fixture := Node3D.new()
	fixture.set_script(load("res://game/objects/light_fixture.gd"))
	fixture.name = fixture_name
	fixture.position = at
	fixture.set("is_on", false)
	var light := SpotLight3D.new()
	light.name = "Light"
	light.rotation_degrees = Vector3(-38, 180, 0)
	light.spot_range = 12.0
	light.spot_angle = 28.0
	light.light_energy = 4.0
	light.light_color = Color(1.0, 0.98, 0.94)
	light.shadow_enabled = true
	light.shadow_bias = 0.04
	fixture.add_child(light)
	_lamp_mesh(fixture, Vector3(0.2, 0.2, 0.25))
	parent.add_child(fixture)
	return fixture


func _lamp_mesh(fixture: Node3D, size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Lamp"
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.95, 0.92)
	mesh.material_override = mat
	fixture.add_child(mesh)


## Wall switch; +Z of the switch faces out of the wall (rotation_y turns it).
func _switch(parent: Node, switch_name: String, at: Vector3, rotation_y: float, targets: Array, on: bool) -> void:
	var sw := Node3D.new()
	sw.set_script(load("res://game/objects/light_switch.gd"))
	sw.name = switch_name
	sw.transform = Transform3D(Basis(Vector3.UP, rotation_y), at)
	sw.set("is_on", on)
	parent.add_child(sw)
	var paths: Array[NodePath] = []
	for target: Node in targets:
		paths.append(sw.get_path_to(target))
	sw.set("targets", paths)


## Interior ambient override (ReflectionProbe, updated once): rooms under a roof get this ambient
## instead of the sky's, so switching lamps off makes them dark.
func _interior_ambient(parent: Node, probe_name: String, center: Vector3, size: Vector3, color: Color) -> void:
	var probe := ReflectionProbe.new()
	probe.name = probe_name
	probe.position = center
	probe.size = size
	probe.interior = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = color
	probe.ambient_color_energy = 1.0
	probe.intensity = 0.3
	parent.add_child(probe)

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
