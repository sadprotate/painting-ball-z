class_name FeatureLooks
extends RefCounted
## PBZ-180 (ART_DIRECTION.md §6 "finished visuals for every hazard and traversal element", GEN-06,
## GEN-08; presentation.md "Environment art"): the finished looks GeneratedArena gives its features,
## replacing the development looks of PBZ-084 to PBZ-109. Every part is presentation only: no
## collision (the colliders, triggers and areas stay exactly as built), nothing networked, shared
## materials bounded by the number of kinds. Models are original low-poly shapes with vertex colours
## (PropKit.Builder, prop_toon.gdshader); surfaces use small animated shaders:
##   - lava: molten bands under breaking crust (lava.gdshader);
##   - water: translucent toon water with ripples and edge foam (water.gdshader);
##   - wind: streaks flowing downwind and chevrons on the ground (chevrons.gdshader); fans: a turning
##     rotor in a housing with streaks rising;
##   - launch pads: a metal base with a glowing core and chevrons toward the target; the landing point
##     a pulsing target ring (target_ring.gdshader);
##   - moving platforms: a glowing edge trim and hover thrusters underneath;
##   - collapsing bridges: cracks on every tile (cracks.gdshader) and a dust burst when a tile drops;
##   - portals: a glowing border and runes in the portal group's colour around each opening;
##   - refill stations: a gas rack with two bottles and a lit nozzle post beside each spawn;
##   - loot: coins turning, chests, lockers, pouches and golden treasure chests;
##   - objective zones: a dashed ring on the ground, a wall fading upward and lamps on the rim, all in
##     the zone's tint.

const LAVA_SHADER := preload("res://game/look/lava.gdshader")
const WATER_SHADER := preload("res://game/look/water.gdshader")
const CHEVRON_SHADER := preload("res://game/look/chevrons.gdshader")
const TARGET_SHADER := preload("res://game/look/target_ring.gdshader")
const CRACK_SHADER := preload("res://game/look/cracks.gdshader")

const METAL := Color(0.34, 0.38, 0.46)
const METAL_LIGHT := Color(0.62, 0.66, 0.74)
const PAD_CORE := Color(0.35, 1.0, 0.75)
const WIND := Color(0.92, 0.97, 1.0, 0.55)
const GAS := Color(0.25, 0.9, 1.0)
const GOLD := Color(1.0, 0.78, 0.18)
const WOOD := Color(0.56, 0.34, 0.16)
const WOOD_DARK := Color(0.4, 0.23, 0.11)
const CLOTH := Color(0.48, 0.32, 0.58)
const GEM := Color(0.3, 0.85, 1.0)
## Objective lamps around the rim of a zone and their height (m).
const ZONE_LAMPS := 6
const LAMP_HEIGHT := 1.1
const LAMP_SINK := 1.5
## The refill station's plinth reaches this far below its base (m): the spawn pad is level only
## within GenSpawnStage.PAD_RISE, so the rack never floats.
const STATION_SINK := 0.4
## Airflow streaks: speed range (m/s) and count per cubic metre within bounds.
const AIRFLOW_SPEED := Vector2(5.0, 11.0)
const AIRFLOW_DENSITY := 0.12
const AIRFLOW_COUNT := Vector2i(8, 40)

static var _shared := {}


## The shared lava material.
static func lava_material() -> ShaderMaterial:
	return _cached("lava", func() -> Material:
		var m := ShaderMaterial.new()
		m.shader = LAVA_SHADER
		return m) as ShaderMaterial


## A basin's water material (`size`: its surface in metres, for the foam band).
static func water_material(size: Vector2) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WATER_SHADER
	m.set_shader_parameter("size", size)
	return m


## A flat quad of chevrons (`size`: width, length) lying on its local XZ plane, leading edge toward
## local -Z.
static func chevrons(node_name: String, size: Vector2, color: Color, count: float, speed: float) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var m := ShaderMaterial.new()
	m.shader = CHEVRON_SHADER
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("count", count)
	m.set_shader_parameter("speed", speed)
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = quad
	node.material_override = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO)
	return node


## A launch pad's landing target: a flat pulsing ring `radius` metres wide.
static func landing_target(radius: float) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * radius * 2.0
	var node := MeshInstance3D.new()
	node.name = "Landing"
	node.mesh = quad
	node.material_override = _cached("target", func() -> Material:
		var m := ShaderMaterial.new()
		m.shader = TARGET_SHADER
		m.set_shader_parameter("color", Color(PAD_CORE, 0.85))
		return m)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	return node


## The model of a launch pad whose trigger box is `size` (its local frame: the box centre; the pad's
## surface at -size.y / 2).
static func pad_model(size: Vector3) -> Node3D:
	var radius := maxf(size.x, size.z) * 0.55
	var b := PropKit.Builder.new()
	# A thin plate (players stand on the terrain pad below it: no collision here).
	b.cylinder(Vector3(0, 0.015, 0), radius, radius * 1.04, 0.03, 16, METAL, false)
	b.cylinder(Vector3(0, 0.035, 0), radius * 0.78, radius * 0.8, 0.012, 16, METAL_LIGHT, false)
	for k in 4:
		var a := TAU * float(k) / 4.0 + PI * 0.25
		b.sphere(Vector3(cos(a), 0, sin(a)) * radius * 0.9 + Vector3(0, 0.03, 0), Vector3(0.06, 0.025, 0.06), PAD_CORE, 6, 3, 1.0)
	var root := Node3D.new()
	root.name = "Base"
	root.position = Vector3(0, -size.y * 0.5, 0)
	root.add_child(_mesh_node("Plate", b.commit(), PropKit.material(0.25, 0.0)))
	var core := PropKit.Builder.new()
	core.cylinder(Vector3(0, 0.045, 0), radius * 0.7, radius * 0.7, 0.008, 16, PAD_CORE, false)
	root.add_child(_mesh_node("Core", core.commit(), PropKit.material(0.9, 0.0)))
	return root


## The streaks of a wind zone or fan (`size`: its box; `direction`: the local airflow direction).
static func airflow_streaks(size: Vector3, direction: Vector3, share: float) -> GPUParticles3D:
	var dir := direction.normalized() if direction.length() > 0.0 else Vector3.FORWARD
	var length := absf(size.dot(dir.abs()))
	var speed := clampf(length / 1.5, AIRFLOW_SPEED.x, AIRFLOW_SPEED.y)
	var volume := size.x * size.y * size.z
	var amount := clampi(roundi(volume * AIRFLOW_DENSITY * share), AIRFLOW_COUNT.x, AIRFLOW_COUNT.y)
	var p := ParticleProcessMaterial.new()
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	p.emission_box_extents = size * 0.45
	p.direction = dir
	p.spread = 3.0
	p.initial_velocity_min = speed * 0.85
	p.initial_velocity_max = speed * 1.15
	p.gravity = Vector3.ZERO
	p.particle_flag_align_y = true
	p.color = WIND
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	fade.gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	p.color_ramp = fade
	var particles := GPUParticles3D.new()
	particles.name = "Airflow"
	particles.amount = amount
	particles.lifetime = clampf(length * 0.9 / speed, 0.25, 3.0)
	particles.local_coords = true
	particles.process_material = p
	particles.draw_pass_1 = MovementEffects._quad(0.05, 1, 0.9)
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(-size * 0.5 - Vector3.ONE, size + Vector3.ONE * 2.0)
	# The fan's streaks start at its rotor (the box's base); a wind zone's fill its whole box.
	particles.position = -dir * length * 0.05
	return particles


## A fan's rotor in its housing at the base of a fan box `size` (local frame: the box centre).
static func fan_rotor(size: Vector3) -> Node3D:
	var radius := minf(size.x, size.z) * 0.42
	var root := Node3D.new()
	root.name = "Rotor"
	root.position = Vector3(0, -size.y * 0.5 + 0.15, 0)
	var housing := PropKit.Builder.new()
	housing.cylinder(Vector3(0, 0, 0), radius * 1.08, radius * 1.12, 0.3, 20, METAL, false)
	housing.cylinder(Vector3(0, 0.16, 0), radius * 1.14, radius * 1.14, 0.04, 20, METAL_LIGHT, false)
	root.add_child(_mesh_node("Housing", housing.commit(), PropKit.material(0.0, 0.0)))
	var spin := Spinner.new()
	spin.name = "Blades"
	spin.speed = 9.0
	var blades := PropKit.Builder.new()
	blades.cylinder(Vector3(0, 0.08, 0), radius * 0.16, radius * 0.18, 0.12, 10, METAL_LIGHT, false)
	for k in 4:
		var a := TAU * float(k) / 4.0
		# A pitched blade (scaled box, then pitched about its length, then turned to its slot).
		var blade := Basis(Vector3.UP, a) * Basis(Vector3.BACK, 0.35) * Basis.from_scale(Vector3(radius * 0.38, 0.02, radius * 0.9))
		blades.add(BoxMesh.new().get_mesh_arrays(), Transform3D(blade, Basis(Vector3.UP, a) * Vector3(0, 0.08, -radius * 0.55)), Color(0.85, 0.88, 0.94))
	spin.add_child(_mesh_node("Mesh", blades.commit(), PropKit.material(0.0, 0.0)))
	root.add_child(spin)
	return root


## A moving platform's trim: glowing edges around its top and hover thrusters under it (`size`: the
## slab; local frame: the slab's top centre).
static func platform_trim(size: Vector3) -> Node3D:
	var b := PropKit.Builder.new()
	var h := Vector2(size.x * 0.5, size.z * 0.5)
	for side in [Vector3(h.x, 0, 0), Vector3(-h.x, 0, 0)]:
		b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.08, 0.06, size.z + 0.08)), side + Vector3(0, -0.03, 0)), PAD_CORE)
	for side in [Vector3(0, 0, h.y), Vector3(0, 0, -h.y)]:
		b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(size.x + 0.08, 0.06, 0.08)), side + Vector3(0, -0.03, 0)), PAD_CORE)
	var root := Node3D.new()
	root.name = "Trim"
	root.add_child(_mesh_node("Edges", b.commit(), PropKit.material(0.7, 0.0)))
	var thrusters := PropKit.Builder.new()
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var at := Vector3(x * h.x * 0.6, -size.y - 0.02, z * h.y * 0.6)
			thrusters.cylinder(at, 0.22, 0.3, 0.08, 12, METAL, false)
			thrusters.cylinder(at + Vector3(0, -0.05, 0), 0.18, 0.18, 0.02, 12, GAS, false)
	root.add_child(_mesh_node("Thrusters", thrusters.commit(), PropKit.material(0.5, 0.0)))
	return root


## Cracks over the top of a collapsing tile's slab (`size`: the slab mesh), varied by `seed`.
static func tile_cracks(size: Vector3, seed: float) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(size.x, size.z)
	var m := ShaderMaterial.new()
	m.shader = CRACK_SHADER
	m.set_shader_parameter("seed", seed)
	var node := MeshInstance3D.new()
	node.name = "Cracks"
	node.mesh = quad
	node.material_override = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, size.y * 0.5 + 0.006, 0))
	return node


## A glowing border and runes around a portal opening of `size` (local frame: the sill centre, the
## opening from x -w/2 to w/2 and y 0 to h) in its group `colour`.
static func portal_trim(size: Vector3, colour: Color) -> MeshInstance3D:
	var b := PropKit.Builder.new()
	var w := size.x
	var h := size.y
	var depth := 0.06
	for x in [-w * 0.5 - 0.05, w * 0.5 + 0.05]:
		b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.07, h + 0.12, depth)), Vector3(x, h * 0.5, 0.04)), colour)
	b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(w + 0.17, 0.07, depth)), Vector3(0, h + 0.05, 0.04)), colour)
	for k in 5:
		var x := lerpf(-w * 0.35, w * 0.35, float(k) / 4.0)
		var rune := BoxMesh.new()
		b.add(rune.get_mesh_arrays(), Transform3D(Basis(Vector3.BACK, PI * 0.25) * Basis.from_scale(Vector3(0.1, 0.1, 0.03)), Vector3(x, h + 0.2, 0.05)), colour.lightened(0.3))
	var node := _mesh_node("Trim", b.commit(), PropKit.material(1.1, 0.0))
	return node


## The gas station beside a spawn: a rack with two gas bottles and a post with a lit nozzle.
static func refill_station() -> MeshInstance3D:
	return _mesh_node("Station", _cached("station_mesh", func() -> Resource:
		var b := PropKit.Builder.new()
		b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.9, 0.08 + STATION_SINK, 0.5)), Vector3(0, (0.08 - STATION_SINK) * 0.5, 0)), METAL)
		for x in [-0.2, 0.2]:
			b.cylinder(Vector3(x, 0.48, 0), 0.15, 0.15, 0.8, 12, Color(0.85, 0.9, 0.95), false)
			b.sphere(Vector3(x, 0.88, 0), Vector3(0.15, 0.1, 0.15), Color(0.85, 0.9, 0.95), 10, 4, 1.0)
			b.cylinder(Vector3(x, 0.62, 0), 0.155, 0.155, 0.1, 12, GAS, false)
			b.cylinder(Vector3(x, 1.0, 0), 0.04, 0.04, 0.08, 8, METAL, false)
		b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.9, 0.06, 0.06)), Vector3(0, 0.7, -0.17)), METAL)
		b.cylinder(Vector3(0.48, 0.6, 0.1), 0.05, 0.06, 1.2, 8, METAL, false)
		b.sphere(Vector3(0.48, 1.24, 0.1), Vector3(0.1, 0.1, 0.1), GAS, 10, 5, 1.0)
		b.stick(Vector3(0.48, 1.05, 0.1), Vector3(0.6, -0.2, 0.5).normalized(), 0.25, 0.03, METAL_LIGHT)
		return b.commit()) as Mesh, PropKit.material(0.35, 0.0))


## The model of a loot item of `kind` (LootKit: loose, chest, locker, stash, treasure), standing on
## its point.
static func loot_model(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Model"
	match kind:
		"loose":
			var spin := Spinner.new()
			spin.name = "Coins"
			spin.speed = 2.2
			spin.position = Vector3(0, 0.45, 0)
			spin.add_child(_mesh_node("Mesh", _loot_mesh("coins"), PropKit.material(0.45, 0.0)))
			root.add_child(spin)
		"chest", "treasure", "locker", "stash":
			root.add_child(_mesh_node("Mesh", _loot_mesh(kind), PropKit.material(0.5 if kind == "treasure" else 0.12, 0.0)))
	return root


static func _loot_mesh(kind: String) -> Mesh:
	return _cached("loot_" + kind, func() -> Resource:
		var b := PropKit.Builder.new()
		match kind:
			"coins":
				for k in 2:
					var xf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, 0.6 * k), Vector3(0.08 * k, 0.05 * k, 0))
					var rim := CylinderMesh.new()
					rim.top_radius = 0.2
					rim.bottom_radius = 0.2
					rim.height = 0.05
					rim.radial_segments = 20
					rim.rings = 1
					b.add(rim.get_mesh_arrays(), xf, GOLD.darkened(0.1))
					var face := CylinderMesh.new()
					face.top_radius = 0.15
					face.bottom_radius = 0.15
					face.height = 0.06
					face.radial_segments = 20
					face.rings = 1
					b.add(face.get_mesh_arrays(), xf, GOLD.lightened(0.15))
			"chest", "treasure":
				var s := 1.3 if kind == "treasure" else 1.0
				var body := GOLD if kind == "treasure" else WOOD
				var trim := WOOD_DARK if kind == "treasure" else GOLD
				b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.9, 0.45, 0.6) * s), Vector3(0, 0.225 * s, 0)), body)
				var lid := CylinderMesh.new()
				lid.top_radius = 0.3 * s
				lid.bottom_radius = 0.3 * s
				lid.height = 0.9 * s
				lid.radial_segments = 12
				lid.rings = 1
				# A rounded lid: a cylinder lying across the chest, its lower half inside the body, flattened.
				b.add(lid.get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(1.0, 0.6, 1.0)) * Basis(Vector3.BACK, PI * 0.5), Vector3(0, 0.45 * s, 0)), body.lightened(0.08))
				for x in [-0.3, 0.3]:
					b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.08, 0.72, 0.64) * s), Vector3(x * s, 0.36 * s, 0)), trim)
				b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.14, 0.16, 0.06) * s), Vector3(0, 0.42 * s, 0.31 * s)), trim.lightened(0.2))
				if kind == "treasure":
					for k in 3:
						b.sphere(Vector3(-0.25 + 0.25 * k, 0.72, 0.0) * s, Vector3(0.07, 0.07, 0.07) * s, GEM if k != 1 else Color(1.0, 0.35, 0.5), 8, 4, 1.0)
			"locker":
				b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.6, 1.5, 0.5)), Vector3(0, 0.75, 0)), METAL)
				b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.52, 1.4, 0.02)), Vector3(0, 0.75, 0.255)), METAL.lightened(0.12))
				for k in 4:
					b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.3, 0.025, 0.01)), Vector3(0, 1.25 - 0.06 * k, 0.268)), METAL.darkened(0.3))
				b.add(BoxMesh.new().get_mesh_arrays(), Transform3D(Basis.from_scale(Vector3(0.05, 0.25, 0.05)), Vector3(0.18, 0.85, 0.29)), GOLD)
			"stash":
				b.sphere(Vector3(0, 0.18, 0), Vector3(0.24, 0.2, 0.22), CLOTH, 10, 5, 1.0)
				b.cylinder(Vector3(0, 0.38, 0), 0.06, 0.1, 0.08, 8, CLOTH.darkened(0.15), false)
				b.sphere(Vector3(0, 0.44, 0), Vector3(0.07, 0.05, 0.07), CLOTH.lightened(0.1), 8, 4, 1.0)
				b.cylinder(Vector3(0, 0.355, 0), 0.105, 0.105, 0.025, 10, GOLD, false)
				b.sphere(Vector3(0.12, 0.08, 0.18), Vector3(0.05, 0.02, 0.05), GOLD, 8, 3, 1.0)
		return b.commit()) as Mesh


## The objective zone's lamps on its rim (`radius`) standing LAMP_HEIGHT over `ground` (the
## zone centre's ground, local height), their poles reaching LAMP_SINK below it so none floats where
## the rim's ground is lower; their lights in one material the zone's tint sets (Objectives,
## GeneratedArena.show_zone).
static func zone_lamps(radius: float, ground: float) -> MeshInstance3D:
	var b := PropKit.Builder.new()
	for k in ZONE_LAMPS:
		var a := TAU * float(k) / ZONE_LAMPS
		var at := Vector3(cos(a) * radius, ground, sin(a) * radius)
		b.cylinder(at + Vector3(0, (LAMP_HEIGHT - LAMP_SINK) * 0.5, 0), 0.05, 0.08, LAMP_HEIGHT + LAMP_SINK, 8, METAL, false)
	var node := _mesh_node("Lamps", b.commit(), PropKit.material(0.0, 0.0))
	var heads := PropKit.Builder.new()
	for k in ZONE_LAMPS:
		var a := TAU * float(k) / ZONE_LAMPS
		heads.sphere(Vector3(cos(a) * radius, ground + LAMP_HEIGHT + 0.08, sin(a) * radius), Vector3(0.13, 0.13, 0.13), Color.WHITE, 10, 5, 1.0)
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.albedo_color = GOLD
	var lit := MeshInstance3D.new()
	lit.name = "Lights"
	lit.mesh = heads.commit()
	lit.material_override = light
	lit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(lit)
	return node


## The objective ring texture: a solid outer band, a dashed inner band and a faint fill.
static func zone_ring_texture() -> Texture2D:
	return _cached("zone_ring", func() -> Resource:
		var size := 128
		var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var p := Vector2(x + 0.5, y + 0.5) / size * 2.0 - Vector2.ONE
				var r := p.length()
				var a := 0.0
				if r < 1.0:
					a = 0.1
					if r > 0.88 and r < 0.98:
						a = 0.95
					elif r > 0.74 and r < 0.82 and fmod((atan2(p.y, p.x) + PI) / TAU * 24.0, 1.0) < 0.55:
						a = 0.8
				image.set_pixel(x, y, Color(1, 1, 1, a))
		return ImageTexture.create_from_image(image)) as Texture2D


## The zone wall's fade: opaque at the ground, clear at the top (CylinderMesh UV: v 0 at the top).
static func zone_wall_fade() -> Texture2D:
	return _cached("zone_wall", func() -> Resource:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.45), Color(1, 1, 1, 1)])
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill_from = Vector2(0, 0)
		texture.fill_to = Vector2(0, 1)
		texture.width = 4
		texture.height = 64
		return texture) as Texture2D


static func _mesh_node(node_name: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.material_override = material
	return node


static func _cached(key: String, make: Callable) -> Resource:
	if not _shared.has(key):
		_shared[key] = make.call()
	return _shared[key]
