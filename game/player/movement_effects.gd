class_name MovementEffects
extends Node3D
## PBZ-134 (GAME.md §13 "fast speed lines", ART_DIRECTION.md §4/§10, UI-06): the movement and combat
## effects of one character, on every peer: dust when jumping off and landing (stronger with the
## landing), an air ring for jumps in the air, a dust trail while sliding, streaks trailing a dodge
## and very fast flight (knockback, launch pads; not on the local character, whose first-person
## view has screen speed lines instead, HitFeedbackView), and the paint burst with the stickman popping
## away at an elimination (elimination()). PBZ-136: the CO2 vapour cloud at another player's drawn
## muzzle while its shots puff (PlayerCharacter.vapor_intensity; the local player's own cloud is the
## first-person VaporOverlay), faint air rings for its compressed-air shots instead, and the gas
## refill zone: the player's spawn pad glows while it stands in it (every character, MatchWorld
## set_refill_glow) and a frost puff rises around another player entering it. Static bursts are one-shot particles in the world,
## counted against MAX_BURSTS on this peer and freed after their lifetime. Amounts follow the
## Effects graphics setting (GraphicsSettings.effects()). Presentation only.

## One-shot bursts alive at once on this peer (every character together).
const MAX_BURSTS := 48
## Speed (m/s) above which an airborne character trails speed streaks.
const FAST_SPEED := 13.0
## Dodge streaks last this long (s).
const DODGE_STREAK_SEC := 0.3
const DUST_COLOR := Color(0.95, 0.92, 0.86, 0.9)
const AIR_COLOR := Color(0.85, 0.95, 1.0, 0.85)
const STREAK_COLOR := Color(1.0, 1.0, 1.0, 0.7)
## The paint burst of a character without a skin colour.
const NEUTRAL_PAINT := Color(0.92, 0.92, 0.95)
## Lifetime of each burst kind (s) and its particle count at full budget.
const KINDS := {
	"dust": {life = 0.55, amount = 14},
	"air": {life = 0.4, amount = 12},
	"paint": {life = 0.9, amount = 36},
	"sparkle": {life = 0.7, amount = 14},
	"frost": {life = 0.8, amount = 18},
	# PBZ-148 (ImpactEffects): lava deaths, void ring-outs, objective removals and loot.
	"steam": {life = 1.4, amount = 20},
	"ember": {life = 0.9, amount = 18},
	"star": {life = 0.8, amount = 24},
	"ring": {life = 0.6, amount = 28},
	"coins": {life = 1.0, amount = 22},
}
## PBZ-148: the particle quad of each kind: [size (m), mode] (mode 0 a soft puff, 2 a sparkle). The
## last three are ImpactEffects' pooled kinds (pooled_emitter).
const MESHES := {
	"dust": [0.26, 0], "air": [0.2, 0], "paint": [0.16, 0], "sparkle": [0.06, 2], "frost": [0.2, 0],
	"steam": [0.55, 0], "ember": [0.07, 2], "star": [0.2, 2], "ring": [0.12, 2], "coins": [0.1, 2],
	"splash": [0.09, 0], "hit_spray": [0.13, 0], "head_star": [0.14, 2],
}
## PBZ-136: vapour (CO2) and air-ring (compressed air) colours, the pad's pulse rate (Hz) and how long
## an air ring emits after a shot (s).
const VAPOR_COLOR := Color(0.93, 0.96, 1.0, 0.8)
const AIR_RING_COLOR := Color(0.85, 0.95, 1.0, 0.3)
const FROST_COLOR := Color(0.7, 0.92, 1.0, 0.85)
const PAD_PULSE_HZ := 1.5
const AIR_RING_SEC := 0.06

static var _alive := 0
static var _shared := {}

var player: PlayerCharacter
var slide_dust: GPUParticles3D
var streaks: GPUParticles3D
var _dodge_left := 0.0
var vapor_cloud: GPUParticles3D  # PBZ-136, other players only
var air_rings: GPUParticles3D
var in_refill := false
var _air_left := 0.0
var _refill_index := -1


## Bursts alive on this peer (tests, diagnostics).
static func alive() -> int:
	return _alive


func _ready() -> void:
	var share := float(GraphicsSettings.effects().get("particles", 1.0))
	slide_dust = _emitter("SlideDust", _process_material("dust_trail"), _quad(0.22, 0), maxi(2, roundi(18 * share)), 0.5)
	slide_dust.position = Vector3(0.0, 0.05, 0.0)
	add_child(slide_dust)
	if not player.is_local and share >= 0.5:
		streaks = _emitter("Streaks", _process_material("streak"), _quad(0.05, 1, 0.9), maxi(2, roundi(16 * share)), 0.25)
		streaks.position = Vector3(0.0, 0.9, 0.0)
		add_child(streaks)
	if not player.is_local:
		vapor_cloud = _emitter("VaporCloud", _process_material("vapor"), _quad(0.34, 0), maxi(4, roundi(28 * share)), 0.8)
		add_child(vapor_cloud)
		air_rings = _emitter("AirRings", _process_material("air_ring"), _quad(0.05, 0), maxi(4, roundi(16 * share)), 0.22)
		add_child(air_rings)
	player.jumped.connect(_on_jumped)
	player.landed.connect(_on_landed)
	player.dodged.connect(_on_dodged)
	player.shot_drawn.connect(_on_shot_drawn)
	Combat.eliminated.connect(_on_eliminated)
	Respawns.respawned.connect(_on_respawned)


func _process(delta: float) -> void:
	var shown := player.visible and (player.rig == null or player.rig.visible)
	var speed := player.velocity.length()
	slide_dust.emitting = shown and player.sliding and player.grounded and player.horizontal_speed() > 2.0
	_dodge_left = maxf(0.0, _dodge_left - delta)
	if streaks != null:
		var fast := not player.grounded and speed > FAST_SPEED
		streaks.emitting = shown and (_dodge_left > 0.0 or fast)
		if streaks.emitting and speed > 0.5:
			# The emitter's +Y points backwards along the motion: streaks trail the body.
			var back := -player.velocity.normalized()
			var side := back.cross(Vector3.UP if absf(back.y) < 0.95 else Vector3.RIGHT).normalized()
			streaks.global_basis = Basis(side, back, side.cross(back))
	_air_left = maxf(0.0, _air_left - delta)
	if vapor_cloud != null:
		var muzzle: Variant = player.rig.muzzle_position() if player.rig != null else null
		var intensity := player.vapor_intensity()
		vapor_cloud.emitting = shown and muzzle is Vector3 and intensity > 0.01
		air_rings.emitting = shown and muzzle is Vector3 and _air_left > 0.0
		if muzzle is Vector3:
			# Both emitters' -Z along the aim: vapour rolls forward out of the barrel, rings around it.
			var aim := Basis.looking_at(player.aim_forward(), Vector3.UP if absf(player.aim_forward().y) < 0.98 else Vector3.BACK)
			vapor_cloud.global_transform = Transform3D(aim, muzzle)
			air_rings.global_transform = Transform3D(aim, muzzle)
			vapor_cloud.amount_ratio = clampf(0.25 + intensity, 0.0, 1.0)
	_update_refill()


## PBZ-136: the player's spawn pad glows (pulsing) while the player stands in its gas refill zone;
## another player entering it also gets a frost puff (the owner sees its refill on the HUD).
func _update_refill() -> void:
	var world := WorldSync.world
	var inside := false
	var index := -1
	if world != null and player.visible and player.user_id != "" and player.is_inside_tree():
		index = world.assigned_spawn(player.user_id)
		inside = index >= 0 and world.has_refill_zone(index) and world.in_refill_zone(index, MatchWorld.refill_point(player))
	if inside and not in_refill and not player.is_local:
		burst(player.get_parent(), player.global_position + Vector3.UP * 0.9, &"frost", FROST_COLOR, 1.0)
	if _refill_index >= 0 and (not inside or index != _refill_index) and world != null:
		world.set_refill_glow(_refill_index, 0.0)
	in_refill = inside
	_refill_index = index if inside else -1
	if inside:
		world.set_refill_glow(index, 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.001 * TAU * PAD_PULSE_HZ))


func _exit_tree() -> void:
	if _refill_index >= 0 and WorldSync.world != null:
		WorldSync.world.set_refill_glow(_refill_index, 0.0)
	_refill_index = -1


## PBZ-136: a shot of this character was drawn here: compressed air shows a faint ring (CO2's cloud
## follows the vapour intensity).
func _on_shot_drawn() -> void:
	if player.loadout != null and not player.loadout.makes_vapor():
		_air_left = AIR_RING_SEC


func _on_jumped() -> void:
	var feet := player.global_position
	var ground := _near_ground(feet)
	burst(player.get_parent(), feet, &"dust" if ground else &"air", DUST_COLOR if ground else AIR_COLOR, 0.6)


func _on_landed(strength: float) -> void:
	if strength > 0.15:
		burst(player.get_parent(), player.global_position, &"dust", DUST_COLOR, clampf(strength, 0.3, 1.0))


func _on_dodged(_direction: Vector3) -> void:
	_dodge_left = DODGE_STREAK_SEC
	if player.grounded:
		burst(player.get_parent(), player.global_position, &"dust", DUST_COLOR, 0.5)


## Another player's character died (every peer): the paint burst and the popping stickman where it
## stood (PlayerCharacter.death_position), not for a fall into the void (out of sight below the
## arena) and not for the local player (its first-person view lowers the marker until the respawn).
func _on_eliminated(victim: String, _attacker: String, cause: StringName, _event: int) -> void:
	if victim == player.user_id:
		player.end_reload_view()  # PBZ-135: the death refilled the hopper
	if victim != player.user_id or player.is_local or cause == &"void" or not player.is_inside_tree():
		return
	elimination(player.get_parent(), Transform3D(player.global_basis, player.death_position()), Groups.skin_color(victim), player.loadout, player.config)


func _on_respawned(user: String) -> void:
	if user == player.user_id and player.rig != null:
		player.rig.play_action(&"raise")


func _near_ground(feet: Vector3) -> bool:
	if not is_inside_tree():
		return true
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.1, feet + Vector3.DOWN * 0.35, PlayerCharacter.WORLD_LAYER, [player.get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## A one-shot burst of `kind` (KINDS) at `at` under `parent` (the world), in `color`, `strength`
## 0..1 scaling its count and size. Returns null when the budget or MAX_BURSTS refuses it.
static func burst(parent: Node, at: Vector3, kind: StringName, color: Color, strength: float = 1.0) -> GPUParticles3D:
	var spec: Dictionary = KINDS.get(String(kind), {})
	if spec.is_empty() or parent == null or not parent.is_inside_tree() or _alive >= MAX_BURSTS or not at.is_finite():
		return null
	var share := float(GraphicsSettings.effects().get("particles", 1.0))
	var amount := roundi(float(spec.amount) * share * lerpf(0.5, 1.0, clampf(strength, 0.0, 1.0)))
	if amount < 1:
		return null
	var process := (_process_material(String(kind)) as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
	process.color = color
	process.scale_min *= lerpf(0.7, 1.15, strength)
	process.scale_max *= lerpf(0.7, 1.15, strength)
	var look: Array = MESHES.get(String(kind), [0.2, 0])
	var mesh := _quad(float(look[0]), int(look[1]))
	var particles := _emitter("Burst_%s" % String(kind), process, mesh, amount, float(spec.life))
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.top_level = true
	parent.add_child(particles)
	particles.global_position = at
	particles.emitting = true
	_alive += 1
	particles.get_tree().create_timer(float(spec.life) + 0.25).timeout.connect(func() -> void:
		_alive -= 1
		if is_instance_valid(particles):
			particles.queue_free())
	return particles


## The elimination of another player's character at `xform` (its feet, facing): a paint burst in
## its colour (`color`: its skin colour or null for the neutral look) and the stickman (with its
## marker) popping up, spinning and shrinking away (EliminationPop).
static func elimination(parent: Node, xform: Transform3D, color: Variant, loadout: Loadout, config: PlayerConfig) -> Node3D:
	if parent == null or not parent.is_inside_tree() or not xform.origin.is_finite():
		return null
	burst(parent, xform.origin + Vector3.UP * 1.1, &"paint", color if color is Color else NEUTRAL_PAINT, 1.0)
	var pop := EliminationPop.new()
	pop.name = "EliminationPop"
	parent.add_child(pop)
	pop.setup(xform, color, loadout, config)
	return pop


## PBZ-148: a reusable one-shot emitter of `kind` (MESHES, its own copy of the kind's process
## material so its colour can change between uses) with `amount` particles living `life` seconds:
## ImpactEffects keeps pools of them and fires them again with restart(), so rapid impacts make
## no new nodes. Top level: placed in world space.
static func pooled_emitter(kind: String, amount: int, life: float) -> GPUParticles3D:
	var look: Array = MESHES.get(kind, [0.2, 0])
	var process := (_process_material(kind) as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
	var particles := _emitter("Pool_%s" % kind, process, _quad(float(look[0]), int(look[1])), maxi(1, amount), life)
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.top_level = true
	return particles


static func _emitter(node_name: String, process: ParticleProcessMaterial, mesh: Mesh, amount: int, life: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = node_name
	particles.amount = amount
	particles.lifetime = life
	particles.local_coords = false
	particles.emitting = false
	particles.process_material = process
	particles.draw_pass_1 = mesh
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 4, 6))
	return particles


## Shared particle quads: mode 0 puff, 1 streak (motion_fx.gdshader), 2 sparkle (aura_spark).
static func _quad(size: float, mode: int, length: float = 0.0) -> QuadMesh:
	var key := "quad:%.3f:%d:%.3f" % [size, mode, length]
	if not _shared.has(key):
		var quad := QuadMesh.new()
		quad.size = Vector2(size, length if length > 0.0 else size)
		var material := ShaderMaterial.new()
		if mode == 2:
			material.shader = load("res://game/player/aura_spark.gdshader") as Shader
		else:
			material.shader = load("res://game/player/motion_fx.gdshader") as Shader
			material.set_shader_parameter(&"mode", mode)
		quad.material = material
		_shared[key] = quad
	return _shared[key]


static func _process_material(kind: String) -> ParticleProcessMaterial:
	var key := "process:" + kind
	if _shared.has(key):
		return _shared[key]
	var p := ParticleProcessMaterial.new()
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(1, 1, 1, 1))
	fade.gradient.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = fade
	var grow := CurveTexture.new()
	grow.curve = Curve.new()
	grow.curve.add_point(Vector2(0.0, 0.5))
	grow.curve.add_point(Vector2(1.0, 1.3))
	match kind:
		"dust":  # a ring of puffs rolling outward along the ground
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			p.emission_ring_axis = Vector3.UP
			p.emission_ring_radius = 0.25
			p.emission_ring_inner_radius = 0.1
			p.emission_ring_height = 0.02
			p.direction = Vector3(1, 0.25, 0)
			p.spread = 180.0
			p.flatness = 0.8
			p.initial_velocity_min = 1.2
			p.initial_velocity_max = 2.4
			p.damping_min = 3.0
			p.damping_max = 4.0
			p.gravity = Vector3(0, 0.3, 0)
			p.scale_curve = grow
		"air":  # a flat ring of light puffs bursting outward under the feet
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			p.emission_ring_axis = Vector3.UP
			p.emission_ring_radius = 0.2
			p.emission_ring_inner_radius = 0.18
			p.emission_ring_height = 0.0
			p.direction = Vector3(1, 0, 0)
			p.spread = 180.0
			p.flatness = 1.0
			p.initial_velocity_min = 2.5
			p.initial_velocity_max = 3.0
			p.damping_min = 5.0
			p.damping_max = 6.0
			p.gravity = Vector3.ZERO
			p.scale_curve = grow
		"paint":  # blobs of paint flung in every direction, falling
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.35
			p.direction = Vector3.UP
			p.spread = 180.0
			p.initial_velocity_min = 2.5
			p.initial_velocity_max = 6.0
			p.gravity = Vector3(0, -9.0, 0)
			p.scale_min = 0.6
			p.scale_max = 1.6
		"sparkle":  # gold stars around the marker after an upgrade
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.25
			p.direction = Vector3.UP
			p.spread = 180.0
			p.initial_velocity_min = 0.6
			p.initial_velocity_max = 1.6
			p.gravity = Vector3(0, 0.5, 0)
		"frost":  # cold puffs rising around a character topping up its gas
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.45
			p.direction = Vector3.UP
			p.spread = 40.0
			p.initial_velocity_min = 0.6
			p.initial_velocity_max = 1.4
			p.damping_min = 1.0
			p.damping_max = 2.0
			p.gravity = Vector3(0, 0.4, 0)
			p.scale_curve = grow
		"vapor":  # CO2 vapour rolling out of the barrel (emitter -Z along the aim), spreading and rising
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.04
			p.direction = Vector3(0, 0, -1)
			p.spread = 28.0
			p.initial_velocity_min = 1.0
			p.initial_velocity_max = 2.4
			p.damping_min = 3.0
			p.damping_max = 4.5
			p.gravity = Vector3(0, 0.3, 0)
			p.color = VAPOR_COLOR
			var swell := CurveTexture.new()
			swell.curve = Curve.new()
			swell.curve.add_point(Vector2(0.0, 0.35))
			swell.curve.add_point(Vector2(1.0, 1.6))
			p.scale_curve = swell
		"air_ring":  # a faint pop of air around the barrel's mouth (compressed air)
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			p.emission_ring_axis = Vector3(0, 0, 1)
			p.emission_ring_radius = 0.03
			p.emission_ring_inner_radius = 0.025
			p.emission_ring_height = 0.0
			p.direction = Vector3(0, 0, -1)
			p.spread = 180.0
			p.initial_velocity_min = 1.2
			p.initial_velocity_max = 1.6
			p.damping_min = 6.0
			p.damping_max = 7.0
			p.gravity = Vector3.ZERO
			p.color = AIR_RING_COLOR
		"dust_trail":  # puffs left behind a slide
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			p.emission_box_extents = Vector3(0.15, 0.02, 0.15)
			p.direction = Vector3.UP
			p.spread = 60.0
			p.initial_velocity_min = 0.3
			p.initial_velocity_max = 0.9
			p.gravity = Vector3(0, 0.2, 0)
			p.color = DUST_COLOR
			p.scale_curve = grow
		"steam":  # PBZ-148: white steam billowing up out of lava
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.5
			p.direction = Vector3.UP
			p.spread = 25.0
			p.initial_velocity_min = 1.5
			p.initial_velocity_max = 3.2
			p.damping_min = 0.6
			p.damping_max = 1.2
			p.gravity = Vector3(0, 1.0, 0)
			p.scale_curve = grow
		"ember":  # PBZ-148: glowing sparks thrown up out of lava, falling back
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.4
			p.direction = Vector3.UP
			p.spread = 45.0
			p.initial_velocity_min = 3.0
			p.initial_velocity_max = 6.5
			p.gravity = Vector3(0, -7.0, 0)
		"star":  # PBZ-148: a void ring-out's star flash: sparks flung out in every direction, slowing
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.15
			p.direction = Vector3.UP
			p.spread = 180.0
			p.initial_velocity_min = 4.0
			p.initial_velocity_max = 8.0
			p.damping_min = 5.0
			p.damping_max = 7.0
			p.gravity = Vector3.ZERO
			p.scale_min = 1.0
			p.scale_max = 2.2
		"ring":  # PBZ-148: an objective removal's flat ring of sparks racing outward around the feet
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			p.emission_ring_axis = Vector3.UP
			p.emission_ring_radius = 0.45
			p.emission_ring_inner_radius = 0.4
			p.emission_ring_height = 0.0
			p.direction = Vector3(1, 0, 0)
			p.spread = 180.0
			p.flatness = 1.0
			p.initial_velocity_min = 5.0
			p.initial_velocity_max = 6.5
			p.damping_min = 6.0
			p.damping_max = 8.0
			p.gravity = Vector3.ZERO
		"coins":  # PBZ-148: gold glints tossed up from collected loot, falling back
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.25
			p.direction = Vector3.UP
			p.spread = 35.0
			p.initial_velocity_min = 3.0
			p.initial_velocity_max = 5.5
			p.gravity = Vector3(0, -9.0, 0)
			p.scale_min = 0.8
			p.scale_max = 1.4
		"splash":  # PBZ-148 (pooled): paint droplets springing off a surface (+Y along its normal)
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.05
			p.direction = Vector3.UP
			p.spread = 55.0
			p.initial_velocity_min = 1.5
			p.initial_velocity_max = 3.5
			p.gravity = Vector3(0, -9.0, 0)
			p.scale_min = 0.6
			p.scale_max = 1.3
		"hit_spray":  # PBZ-148 (pooled): paint spraying off a hit character (+Y away from the body)
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.08
			p.direction = Vector3.UP
			p.spread = 50.0
			p.initial_velocity_min = 2.0
			p.initial_velocity_max = 4.5
			p.gravity = Vector3(0, -9.0, 0)
			p.scale_min = 0.7
			p.scale_max = 1.5
		"head_star":  # PBZ-148 (pooled): little gold stars bursting out of a headshot
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			p.emission_sphere_radius = 0.12
			p.direction = Vector3.UP
			p.spread = 180.0
			p.initial_velocity_min = 1.2
			p.initial_velocity_max = 2.4
			p.damping_min = 2.0
			p.damping_max = 3.0
			p.gravity = Vector3(0, 0.6, 0)
		"streak":  # lines left behind along the motion (the emitter's +Y points backwards)
			p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			p.emission_box_extents = Vector3(0.45, 0.1, 0.45)
			p.direction = Vector3.UP
			p.spread = 4.0
			p.initial_velocity_min = 1.0
			p.initial_velocity_max = 2.0
			p.gravity = Vector3.ZERO
			p.particle_flag_align_y = true
			p.color = STREAK_COLOR
	_shared[key] = p
	return p
