extends SceneTree
## Generates the static graybox development arena (PBZ-176): the match scene until generated arenas
## exist (M05), then kept as a movement/equipment test fixture. Run after changing this file:
##   godot --headless --path . -s res://tools/build_graybox_arena.gd -- --provider=none
## Output: world/graybox/graybox_arena.tscn (root MatchWorld) and world/graybox/materials/*.tres.
## Regenerating overwrites the scene: change the layout here, not in the editor. Layout and
## metadata: docs/features/generation.md "Graybox development arena".
##
## Coordinates: +X east, -Z north, floor top at y = 0. Feature metadata read by tests:
## `slope_deg` (ramps), `height_m` (height blocks), `gap_before_m` (gap platforms),
## `spawn_slot` (refill zones), group "refill_zone", `feature` (PBZ-022 environment features:
## ice, water, wind, fan, launch_pad).

const OUT := "res://world/graybox/"
const SHADER := "res://world/graybox/graybox_grid.gdshader"
const HALF := 48.0  # floor half-size (96 x 96 m)
const WALL_HEIGHT := 8.0
const CONCRETE := &"concrete"
const SPAWN_X := 40.0
const SPAWN_ZS: Array[float] = [-9.0, -3.0, 3.0, 9.0]
const REFILL_SIZE := Vector3(4.0, 3.0, 4.0)

var _mats := {}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "materials"))
	_make_materials()
	var root := Node3D.new()
	root.name = "GrayboxArena"
	root.set_script(load("res://game/match_world.gd"))
	root.set("playable_bounds", AABB(Vector3(-HALF - 2.0, -15.0, -HALF - 2.0), Vector3(HALF * 2.0 + 4.0, 75.0, HALF * 2.0 + 4.0)))
	root.add_child(_environment())
	root.add_child(_boundary())
	root.add_child(_center())
	root.add_child(_slopes())
	root.add_child(_heights())
	root.add_child(_gaps())
	root.add_child(_bhop_lane())
	root.add_child(_environment_features())
	_spawns(root)
	_save(root, OUT + "graybox_arena.tscn")
	print("GRAYBOX arena written to %sgraybox_arena.tscn" % OUT)
	quit(0)


# --- Layout ---------------------------------------------------------------------------------------

func _boundary() -> Node3D:
	var group := _group("Boundary")
	_box(group, "Floor", Vector3(HALF * 2.0, 1.0, HALF * 2.0), Vector3(0, -0.5, 0), "floor", false)
	var w := HALF * 2.0 + 2.0
	_box(group, "WallNorth", Vector3(w, WALL_HEIGHT, 1.0), Vector3(0, WALL_HEIGHT * 0.5, -HALF - 0.5), "wall", true)
	_box(group, "WallSouth", Vector3(w, WALL_HEIGHT, 1.0), Vector3(0, WALL_HEIGHT * 0.5, HALF + 0.5), "wall", true)
	_box(group, "WallWest", Vector3(1.0, WALL_HEIGHT, HALF * 2.0), Vector3(-HALF - 0.5, WALL_HEIGHT * 0.5, 0), "wall", true)
	_box(group, "WallEast", Vector3(1.0, WALL_HEIGHT, HALF * 2.0), Vector3(HALF + 0.5, WALL_HEIGHT * 0.5, 0), "wall", true)
	return group


## Main combat area: a 1 m deck with 15° ramps east and west, six low cover blocks on a 14 m ring.
func _center() -> Node3D:
	var group := _group("Center")
	_box(group, "Deck", Vector3(8, 1, 8), Vector3(0, 0.5, 0), "platform", false)
	var run := 1.0 / tan(deg_to_rad(15.0))
	_ramp(group, "RampWest", Vector3(-4.0 - run, 0, 0), 0.0, 1.0, 15.0, 4.0)
	_ramp(group, "RampEast", Vector3(4.0 + run, 0, 0), PI, 1.0, 15.0, 4.0)
	for i in 6:
		var a := deg_to_rad(30.0 + 60.0 * i)
		_box(group, "Cover%d" % (i + 1), Vector3(3.0, 1.2, 0.8), Vector3(sin(a) * 14.0, 0.6, cos(a) * 14.0), "cover", false, a)
	_label(group, "CenterLabel", Vector3(0, 3.2, 0), "CENTER")
	return group


## North-west: ramps of 10°, 20°, 30° and 40° rising 3 m to the north, each with a top platform.
## North: the 20° slide ramp up to a 6 m deck (crouch downhill onto the long flat run-out, MOV-07).
func _slopes() -> Node3D:
	var group := _group("Slopes")
	var xs := [-32.0, -24.0, -16.0, -8.0]
	var angles := [10.0, 20.0, 30.0, 40.0]
	for i in 4:
		var angle: float = angles[i]
		var run := 3.0 / tan(deg_to_rad(angle))
		var ramp := _ramp(group, "Slope%d" % int(angle), Vector3(xs[i], 0, -16.0), PI * 0.5, 3.0, angle, 4.0)
		ramp.set_meta(&"slope_deg", angle)
		_box(group, "Slope%dTop" % int(angle), Vector3(4, 3, 4), Vector3(xs[i], 1.5, -16.0 - run - 2.0), "platform", false)
		_label(group, "Slope%dLabel" % int(angle), Vector3(xs[i], 1.6, -14.5), "%d°" % int(angle))
	var slide_run := 6.0 / tan(deg_to_rad(20.0))
	var slide := _ramp(group, "SlideRamp", Vector3(14.0, 0, -18.0), PI * 0.5, 6.0, 20.0, 4.0)
	slide.set_meta(&"slope_deg", 20.0)
	_box(group, "SlideDeck", Vector3(4, 6, 6), Vector3(14.0, 3.0, -18.0 - slide_run - 3.0), "platform", false)
	_label(group, "SlideLabel", Vector3(14.0, 1.6, -16.5), "SLIDE 20° · 6 m")
	return group


## North-east: blocks 0.5 to 4 m high for jump-height checks.
func _heights() -> Node3D:
	var group := _group("Heights")
	var heights := [0.5, 1.0, 1.5, 2.0, 3.0, 4.0]
	for i in heights.size():
		var h: float = heights[i]
		var x := 24.0 + 4.0 * i
		var block := _box(group, "Height%s" % str(h).replace(".", "_"), Vector3(3, h, 3), Vector3(x, h * 0.5, -24.0), "platform", false)
		block.set_meta(&"height_m", h)
		_label(group, "Height%sLabel" % str(h).replace(".", "_"), Vector3(x, h + 0.9, -24.0), "%s m" % str(h))
	return group


## South-west: a 20° access ramp to 2 m platforms separated by gaps of 2 to 6 m (falling is harmless).
func _gaps() -> Node3D:
	var group := _group("Gaps")
	var z := 24.0
	var run := 2.0 / tan(deg_to_rad(20.0))
	var x := -34.5
	var access := _ramp(group, "GapAccess", Vector3(x - run, 0, z), 0.0, 2.0, 20.0, 4.0)
	access.set_meta(&"slope_deg", 20.0)
	var gaps := [0.0, 2.0, 3.0, 4.0, 5.0, 6.0]
	for i in gaps.size():
		var gap: float = gaps[i]
		x += gap
		var platform := _box(group, "GapPlatform%d" % i, Vector3(4, 2, 4), Vector3(x + 2.0, 1.0, z), "gap", false)
		platform.set_meta(&"gap_before_m", gap)
		if gap > 0.0:
			_label(group, "Gap%dLabel" % i, Vector3(x - gap * 0.5, 2.8, z), "%d m" % int(gap))
		x += 4.0
	return group


## South: an obstacle-free 80 m strip for bunny-hop runs (markings only; no collision).
func _bhop_lane() -> Node3D:
	var group := _group("BhopLane")
	var strip := MeshInstance3D.new()
	strip.name = "Strip"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(80.0, 0.01, 0.3)
	strip.mesh = mesh
	strip.material_override = _mats["lane"]
	strip.position = Vector3(0, 0.006, 36.0)
	group.add_child(strip)
	_label(group, "LaneStart", Vector3(-40.0, 1.2, 36.0), "BUNNY HOP LANE")
	return group


## South-east (PBZ-022, MOV-10): one of each environmental movement feature, clear of the spawn
## exits and the bunny-hop lane: an ice rink (surface "ice"), a 1.4 m water pool, an eastward wind
## zone, an upward fan column and a launch pad that lifts toward the west.
func _environment_features() -> Node3D:
	var group := _group("EnvironmentFeatures")
	var ice := _box(group, "IceRink", Vector3(8, 0.2, 8), Vector3(16, -0.09, 18), "ice", false)
	ice.set_meta(&"surface", &"ice")
	ice.set_meta(&"feature", &"ice")
	_label(group, "IceLabel", Vector3(16, 1.6, 13.5), "ICE")
	var water := _volume(group, "WaterPool", "res://game/environment/water_volume.gd", Vector3(8, 1.4, 8), Vector3(28, 0.7, 18), "water")
	water.set_meta(&"feature", &"water")
	_label(group, "WaterLabel", Vector3(28, 2.0, 13.5), "WATER")
	var wind := _volume(group, "WindZone", "res://game/environment/force_volume.gd", Vector3(8, 6, 8), Vector3(16, 3, 29), "airflow")
	wind.set("kind", 0)
	wind.set("direction", Vector3.RIGHT)
	wind.set("strength", 8.0)
	wind.set_meta(&"feature", &"wind")
	_label(group, "WindLabel", Vector3(16, 6.6, 29), "WIND → 8 m/s²")
	var fan := _volume(group, "FanColumn", "res://game/environment/force_volume.gd", Vector3(4, 8, 4), Vector3(28, 4, 29), "airflow")
	fan.set("kind", 1)
	fan.set("direction", Vector3.UP)
	fan.set("strength", 10.0)
	fan.set_meta(&"feature", &"fan")
	_label(group, "FanLabel", Vector3(28, 8.6, 29), "FAN ↑ 10 m/s²")
	var pad := _volume(group, "LaunchPad", "res://game/environment/launch_pad.gd", Vector3(3, 1.2, 3), Vector3(40, 0.6, 29), "")
	pad.set("direction", Vector3(-0.3, 1.0, 0.0))
	pad.set("speed", 16.0)
	pad.set_meta(&"feature", &"launch_pad")
	var plate := MeshInstance3D.new()
	plate.name = "LaunchPadPlate"
	var plate_mesh := BoxMesh.new()
	plate_mesh.size = Vector3(3, 0.04, 3)
	plate.mesh = plate_mesh
	plate.material_override = _mats["launch"]
	plate.position = Vector3(40, 0.02, 29)
	group.add_child(plate)
	_label(group, "PadLabel", Vector3(40, 2.0, 29), "LAUNCH PAD")
	return group


## Environment area (PBZ-022) with `script`, a box trigger of `size` centred at `center` and, unless
## `mat` is empty, a matching translucent box mesh.
func _volume(parent: Node, volume_name: String, script_path: String, size: Vector3, center: Vector3, mat: String) -> Area3D:
	var area := Area3D.new()
	area.name = volume_name
	area.set_script(load(script_path))
	area.position = center
	area.collision_layer = 16  # environment (MovementEnvironment.LAYER)
	area.collision_mask = 0
	area.monitoring = false
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	area.add_child(shape)
	if mat != "":
		var mesh := MeshInstance3D.new()
		mesh.name = "Mesh"
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		mesh.mesh = box_mesh
		mesh.material_override = _mats[mat]
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		area.add_child(mesh)
	parent.add_child(area)
	return area


## Eight fixed spawn slots, alternating west (A) and east (B) so two players start apart; each faces
## the centre and has a refill zone (gas, EQ-07) and a pad marking its footprint.
func _spawns(root: Node3D) -> void:
	var points := _group("SpawnPoints")
	var zones := _group("RefillZones")
	var pads := _group("SpawnPads")
	root.add_child(points)
	root.add_child(zones)
	root.add_child(pads)
	for i in 8:
		var west := i % 2 == 0
		var pos := Vector3(-SPAWN_X if west else SPAWN_X, 0.05, SPAWN_ZS[i / 2])
		var yaw := -PI * 0.5 if west else PI * 0.5  # forward (-Z) turned to face the centre
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % (i + 1)
		marker.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
		points.add_child(marker)
		var zone := Area3D.new()
		zone.name = "RefillZone%d" % (i + 1)
		zone.position = Vector3(pos.x, REFILL_SIZE.y * 0.5, pos.z)
		zone.collision_layer = 0
		zone.collision_mask = 2  # player
		zone.monitorable = false
		zone.set_meta(&"spawn_slot", i)
		zone.add_to_group(&"refill_zone", true)
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		var box := BoxShape3D.new()
		box.size = REFILL_SIZE
		shape.shape = box
		zone.add_child(shape)
		zones.add_child(zone)
		var pad := MeshInstance3D.new()
		pad.name = "Pad%d" % (i + 1)
		var pad_mesh := BoxMesh.new()
		pad_mesh.size = Vector3(REFILL_SIZE.x, 0.02, REFILL_SIZE.z)
		pad.mesh = pad_mesh
		pad.material_override = _mats["refill"]
		pad.position = Vector3(pos.x, 0.012, pos.z)
		pads.add_child(pad)
		_label(pads, "PadLabel%d" % (i + 1), Vector3(pos.x, 2.6, pos.z), "SPAWN %d · REFILL" % (i + 1))


func _environment() -> Node3D:
	var group := _group("Environment")
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.24, 0.47, 0.86)
	sky_mat.sky_horizon_color = Color(0.66, 0.79, 0.93)
	sky_mat.ground_horizon_color = Color(0.62, 0.68, 0.74)
	sky_mat.ground_bottom_color = Color(0.32, 0.34, 0.36)
	sky_mat.sun_angle_max = 20.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	group.add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	group.add_child(sun)
	return group


# --- Helpers --------------------------------------------------------------------------------------

func _make_materials() -> void:
	var shader := load(SHADER) as Shader
	var grid := {
		floor = [Color(0.52, 0.54, 0.56), Color(0.36, 0.38, 0.40)],
		wall = [Color(0.36, 0.38, 0.42), Color(0.26, 0.27, 0.30)],
		ramp = [Color(0.32, 0.52, 0.78), Color(0.20, 0.34, 0.55)],
		platform = [Color(0.86, 0.55, 0.25), Color(0.60, 0.36, 0.14)],
		cover = [Color(0.76, 0.76, 0.72), Color(0.52, 0.52, 0.50)],
		gap = [Color(0.82, 0.36, 0.32), Color(0.56, 0.22, 0.20)],
		ice = [Color(0.78, 0.92, 0.98), Color(0.55, 0.76, 0.88)],
	}
	for key: String in grid:
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("base_color", grid[key][0])
		mat.set_shader_parameter("line_color", grid[key][1])
		_save_material(mat, key)
	var refill := StandardMaterial3D.new()
	refill.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	refill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	refill.albedo_color = Color(0.2, 0.85, 0.9, 0.45)
	_save_material(refill, "refill")
	var lane := StandardMaterial3D.new()
	lane.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lane.albedo_color = Color(1.0, 0.85, 0.2)
	_save_material(lane, "lane")
	var water := StandardMaterial3D.new()
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.albedo_color = Color(0.15, 0.45, 0.85, 0.45)
	water.roughness = 0.1
	_save_material(water, "water")
	var airflow := StandardMaterial3D.new()
	airflow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	airflow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	airflow.albedo_color = Color(0.9, 0.95, 1.0, 0.12)
	_save_material(airflow, "airflow")
	var launch := StandardMaterial3D.new()
	launch.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	launch.albedo_color = Color(1.0, 0.45, 0.1)
	_save_material(launch, "launch")


func _save_material(mat: Material, key: String) -> void:
	var path := OUT + "materials/%s.tres" % key
	ResourceSaver.save(mat, path)
	_mats[key] = load(path)


func _group(group_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = group_name
	return node


## Static box with collision, surface tag and acoustic material (walls block sound, the rest is open).
func _box(parent: Node, box_name: String, size: Vector3, center: Vector3, mat: String, is_wall: bool,
		rotation_y: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = box_name
	body.transform = Transform3D(Basis(Vector3.UP, rotation_y), center)
	body.set_meta(&"surface", CONCRETE)
	body.set_meta(&"acoustic_material", &"wall" if is_wall else &"none")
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


## Slab ramp rising from its bottom edge centre `start` along yaw (0 = +X, PI/2 = north) to `rise`
## metres at `angle_deg`; the slab top passes through `start`.
func _ramp(parent: Node, ramp_name: String, start: Vector3, yaw: float, rise: float, angle_deg: float,
		width: float) -> StaticBody3D:
	var angle := deg_to_rad(angle_deg)
	var run := rise / tan(angle)
	var thickness := 0.3
	var length := sqrt(run * run + rise * rise)
	var tilt := Basis(Vector3(0, 0, 1), angle)
	var normal := tilt * Vector3.UP
	var local_center := Vector3(run * 0.5, rise * 0.5, 0) - normal * thickness * 0.5
	var yaw_basis := Basis(Vector3.UP, yaw)
	var body := _box(parent, ramp_name, Vector3(length, thickness, width), Vector3.ZERO, "ramp", false)
	body.transform = Transform3D(yaw_basis * tilt, start + yaw_basis * local_center)
	return body


func _label(parent: Node, label_name: String, at: Vector3, text: String) -> void:
	var label := Label3D.new()
	label.name = label_name
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	label.font_size = 64
	label.pixel_size = 0.01
	label.outline_size = 10
	label.modulate = Color(1, 1, 1)
	label.position = at
	parent.add_child(label)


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
