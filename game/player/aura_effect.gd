class_name AuraEffect
extends Node3D
## PBZ-132 (GAME.md §5, UI-07, ART_DIRECTION.md §10; presentation.md "Power auras"): the power aura
## around another player's character, on every peer, built from its tier's AuraLook stage:
##   - flames: a camera-facing quad through the character's centre (aura_flame.gdshader), so they
##     burn around and behind the silhouette and never over the character;
##   - a glow disc at the feet and energy swirls round the body (aura_ring.gdshader);
##   - sparkles rising from the feet (GPU particles, aura_spark.gdshader) and, from Super Strong
##     Man!, rocks lifted from the ground around the feet (particles only: nothing in the arena
##     moves or breaks);
##   - from Super Strong Man 3!, lightning bolts flashing round the body; at Super God Man!, a halo.
## A tier increase flares the flames and sends a ring out from the feet (BURST_SEC). Particle, rock
## and lightning counts follow the Effects graphics level (GraphicsSettings.effects(), read when a
## tier is set). Additive and unshaded, no shadow, no collision; the owner's own aura is the HUD's
## edge glow (HitFeedbackView). Purely cosmetic: nothing gameplay reads it.

const BURST_SEC := 0.6
const BOLT_SEC := 0.12
const BOLT_SEGMENTS := 6
const BOLT_WIDTH := 0.035
const HALO_ABOVE := 0.22

var tier := 0
var height := 1.8
var budget: Dictionary = {}
var flame: MeshInstance3D
var ground: MeshInstance3D
var swirls: Array[MeshInstance3D] = []
var sparks: GPUParticles3D
var rocks: GPUParticles3D
var bolts: MeshInstance3D
var halo: MeshInstance3D
var _burst := 0.0
var _bolt_left := 0.0
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _bolt_mesh: ImmediateMesh


func _init() -> void:
	_rng.randomize()  # presentation only: never affects the game


## Builds the stage of `new_tier` for a character `character_height` tall. A higher tier than the
## current one flares (the power-up); the same tier again only rebuilds.
func setup(new_tier: int, character_height: float, effects: Dictionary = {}) -> void:
	var rising := new_tier > tier
	tier = clampi(new_tier, 0, AuraLook.STAGES.size() - 1)
	height = maxf(0.5, character_height)
	budget = effects if not effects.is_empty() else GraphicsSettings.effects()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	flame = null
	ground = null
	swirls.clear()
	sparks = null
	rocks = null
	bolts = null
	halo = null
	var s := AuraLook.stage(tier)
	if s.is_empty():
		return
	var counts := AuraLook.budget_for(tier, budget)
	var width := float(s.width)
	ground = _plane("AuraGround", AuraLook.ring_material(tier, 0), float(s.glow) * 2.0)
	ground.position.y = 0.03
	if float(s.flame) > 0.0:
		var quad := QuadMesh.new()
		quad.size = Vector2(width * 1.6, height * float(s.flame))
		flame = _instance("AuraFlame", quad, AuraLook.flame_material(tier))
		flame.position.y = quad.size.y * 0.5 - 0.05
		flame.set_instance_shader_parameter("seed", _rng.randf() * 10.0)
	for i in int(s.swirls):
		var swirl := _plane("AuraSwirl%d" % i, AuraLook.ring_material(tier, 1), width * (1.15 - 0.12 * i))
		swirl.position.y = height * (0.3 + 0.32 * i)
		swirl.rotation = Vector3(deg_to_rad(10.0 - 14.0 * (i % 2)), 0.0, deg_to_rad(8.0 * (1 - 2 * (i % 2))))
		swirls.append(swirl)
	if int(counts.sparks) > 0:
		sparks = _sparks(int(counts.sparks), s)
	if int(counts.rocks) > 0:
		rocks = _rocks(int(counts.rocks), width)
	if float(counts.lightning) > 0.0:
		_bolt_mesh = ImmediateMesh.new()
		var bolt_material := StandardMaterial3D.new()
		bolt_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bolt_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		bolt_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bolt_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		bolt_material.vertex_color_use_as_albedo = true
		bolts = _instance("AuraBolts", _bolt_mesh, bolt_material)
	if bool(s.halo):
		var torus := TorusMesh.new()
		torus.inner_radius = 0.15
		torus.outer_radius = 0.2
		torus.rings = 24
		torus.ring_segments = 8
		var halo_material := StandardMaterial3D.new()
		halo_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		halo_material.albedo_color = AuraLook.HALO_COLOR
		halo = _instance("AuraHalo", torus, halo_material)
		halo.position.y = height + HALO_ABOVE
	_burst = 1.0 if rising else 0.0
	_process(0.0)


func _process(delta: float) -> void:
	_time += delta
	_burst = maxf(0.0, _burst - delta / BURST_SEC)
	if flame != null:
		flame.set_instance_shader_parameter("burst", _burst)
	if ground != null:
		var grow := 1.0 + 0.8 * _burst * (1.0 - _burst) * 4.0  # a ring out and back as the flare fades
		ground.scale = Vector3(grow, 1.0, grow)
	if halo != null:
		halo.position.y = height + HALO_ABOVE + 0.03 * sin(_time * 2.0)
		halo.rotation.y = _time * 0.6
	if bolts != null:
		_update_bolts(delta)


## Bolts flash at the stage's rate (with the effects level's share) and last BOLT_SEC.
func _update_bolts(delta: float) -> void:
	_bolt_left -= delta
	var rate := float(AuraLook.budget_for(tier, budget).lightning)
	if _bolt_left <= -BOLT_SEC * 0.5 and _rng.randf() < delta * rate:
		_build_bolts()
		_bolt_left = BOLT_SEC
	elif _bolt_left <= 0.0 and _bolt_mesh.get_surface_count() > 0:
		_bolt_mesh.clear_surfaces()


func _build_bolts() -> void:
	_bolt_mesh.clear_surfaces()
	var s := AuraLook.stage(tier)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var toward := Vector3.BACK
	if camera != null:
		toward = (camera.global_position - global_position).normalized()
		toward = global_basis.inverse() * toward
	var width := float(s.width)
	_bolt_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in 1 + _rng.randi_range(0, 1):
		var angle := _rng.randf() * TAU
		var from := Vector3(cos(angle) * width * 0.35, height * _rng.randf_range(0.2, 0.9), sin(angle) * width * 0.35)
		var to := Vector3(cos(angle) * width * 0.7, from.y + height * _rng.randf_range(0.3, 0.6), sin(angle) * width * 0.7)
		var points: Array[Vector3] = [from]
		for i in range(1, BOLT_SEGMENTS):
			var along := from.lerp(to, float(i) / BOLT_SEGMENTS)
			points.append(along + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 0.09)
		points.append(to)
		for i in points.size() - 1:
			var a := points[i]
			var c := points[i + 1]
			var side := (c - a).cross(toward).normalized() * BOLT_WIDTH
			var colour: Color = s.inner if i % 2 == 0 else Color.WHITE
			for v: Vector3 in [a - side, a + side, c + side, a - side, c + side, c - side]:
				_bolt_mesh.surface_set_color(colour)
				_bolt_mesh.surface_add_vertex(v)
	_bolt_mesh.surface_end()


func _instance(node_name: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(instance)
	return instance


func _plane(node_name: String, material: Material, size: float) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	return _instance(node_name, plane, material)


func _sparks(amount: int, s: Dictionary) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	process.emission_ring_axis = Vector3.UP
	process.emission_ring_radius = float(s.width) * 0.5
	process.emission_ring_inner_radius = 0.15
	process.emission_ring_height = 0.1
	process.direction = Vector3.UP
	process.spread = 12.0
	process.initial_velocity_min = 0.9 * float(s.speed)
	process.initial_velocity_max = 2.2 * float(s.speed)
	process.gravity = Vector3(0, 0.4, 0)
	process.scale_min = 0.6
	process.scale_max = 1.2
	var ramp := Gradient.new()
	ramp.set_color(0, Color(s.inner, 1.0))
	ramp.set_color(1, Color(s.outer, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	var material := ShaderMaterial.new()
	material.shader = preload("res://game/player/aura_spark.gdshader")
	quad.material = material
	var particles := GPUParticles3D.new()
	particles.name = "AuraSparks"
	particles.amount = amount
	particles.lifetime = 1.0
	particles.process_material = process
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-2, -0.2, -2), Vector3(4, height * 2.6, 4))
	add_child(particles)
	return particles


func _rocks(amount: int, width: float) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	process.emission_ring_axis = Vector3.UP
	process.emission_ring_radius = width * 0.8
	process.emission_ring_inner_radius = width * 0.45
	process.emission_ring_height = 0.05
	process.direction = Vector3.UP
	process.spread = 8.0
	process.initial_velocity_min = 0.3
	process.initial_velocity_max = 0.7
	process.gravity = Vector3.ZERO
	process.angular_velocity_min = -120.0
	process.angular_velocity_max = 120.0
	process.scale_min = 0.6
	process.scale_max = 1.4
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.0))
	grow.add_point(Vector2(0.15, 1.0))
	grow.add_point(Vector2(0.8, 1.0))
	grow.add_point(Vector2(1.0, 0.0))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	var stone := PrismMesh.new()
	stone.size = Vector3(0.12, 0.1, 0.1)
	var material := StandardMaterial3D.new()
	material.albedo_color = AuraLook.ROCK_COLOR
	material.roughness = 1.0
	stone.material = material
	var particles := GPUParticles3D.new()
	particles.name = "AuraRocks"
	particles.amount = amount
	particles.lifetime = 2.2
	particles.process_material = process
	particles.draw_pass_1 = stone
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-2, -0.2, -2), Vector3(4, 2.5, 4))
	add_child(particles)
	return particles
