class_name MenuWorld
extends Node3D
## PBZ-125 (ART_DIRECTION.md §8 after Main Menu.png, GAME.md §15 "main menu must have a moving
## background", UI-01; presentation.md "Main-menu scene"): the live scene behind the main menu, built
## from the game's own kits: floating islands (PropKit shapes and biome props) bobbing in the sky with
## waterfalls pouring off their rims, clouds drifting below and far away, and four stickmen (the
## character rig of PBZ-133 holding the stock marker) in two team colours trading paint arcs between
## the islands. Shots fly on real gravity arcs, splash in paint bursts (MovementEffects) and leave
## fading splats on the islands; a ball aimed at a stickman makes it flinch; now and then a stickman
## hops. The camera drifts slowly. Everything sits on the right of the view, where the menu leaves
## room (the button column fills the left).
## Its own world in the menu's SubViewport (MenuScene): no collision, nothing networked, nothing from
## a match. A fixed seed, so it plays the same way every launch; `step()` advances it (tests drive it
## directly), `running` pauses it while the menu is hidden.

const SEED := 20261207
const GRAVITY := 9.8
## Balls in flight and splats at once; a splat's life (s).
const MAX_BALLS := 12
const MAX_SPLATS := 16
const SPLAT_LIFE := 8.0
const SPLAT_SIZE := Vector2(0.9, 1.4)
## Stickmen are drawn this much larger than in a match, so they read at this distance.
const FIGHTER_SCALE := 1.5
## Seconds between one stickman's shots, a paint arc's flight time, the share aimed at a stickman.
const SHOT_GAP := Vector2(1.2, 2.8)
const FLIGHT := Vector2(0.9, 1.5)
const HIT_CHANCE := 0.35
const BALL_RADIUS := 0.17
const BALL_STRETCH := 2.4
## Hops: seconds between them, their length and height (m).
const HOP_GAP := Vector2(5.0, 10.0)
const HOP_SEC := 0.7
const HOP_HEIGHT := 1.1
## Clouds drift along +x through this range and wrap around.
const CLOUD_SPAN := Vector2(-50.0, 75.0)
const CLOUD_COUNT := 14
## The camera: its eye, the point it looks at and its drift (m).
const CAMERA_EYE := Vector3(0.0, 3.0, 8.0)
const CAMERA_FOCUS := Vector3(10.0, 0.0, -34.0)
const CAMERA_DRIFT := Vector3(1.6, 0.7, 0.8)
const CAMERA_FOV := 52.0
## Light.
const SUN_COLOR := Color(1.0, 0.96, 0.88)
const AMBIENT := Color(0.62, 0.74, 0.95)
const FOG := Color(0.72, 0.84, 1.0)

const SOIL := Color(0.52, 0.36, 0.22)
const ROCK := Color(0.5, 0.46, 0.5)
const TOPS := {"grassland": Color(0.4, 0.74, 0.28), "snow": Color(0.95, 0.97, 1.0), "alien": Color(0.55, 0.42, 0.78)}

## The islands: centre, top radius, top biome, bob amplitude (m) and period (s), a waterfall's side
## (angle about y from +x, toward the camera at about PI/2; `fall` false: none) and a tree.
const ISLANDS := [
	{"at": Vector3(9.0, -3.0, -30.0), "radius": 6.5, "top": "grassland", "bob": 0.45, "period": 7.0, "fall": true, "angle": 2.3, "tree": true},
	{"at": Vector3(-3.0, 1.5, -46.0), "radius": 4.2, "top": "grassland", "bob": 0.6, "period": 6.1, "fall": false, "angle": 0.0, "tree": true},
	{"at": Vector3(21.0, 2.0, -42.0), "radius": 4.6, "top": "snow", "bob": 0.5, "period": 8.3, "fall": true, "angle": 1.9, "tree": false},
	{"at": Vector3(6.0, 9.0, -66.0), "radius": 3.4, "top": "alien", "bob": 0.7, "period": 9.0, "fall": false, "angle": 0.0, "tree": false},
	{"at": Vector3(26.0, -7.5, -25.0), "radius": 2.6, "top": "grassland", "bob": 0.35, "period": 5.4, "fall": true, "angle": 2.0, "tree": false},
	{"at": Vector3(42.0, 6.0, -95.0), "radius": 7.0, "top": "grassland", "bob": 0.9, "period": 11.0, "fall": true, "angle": 2.2, "tree": true},
	{"at": Vector3(-25.0, 10.0, -100.0), "radius": 6.0, "top": "snow", "bob": 0.8, "period": 12.0, "fall": false, "angle": 0.0, "tree": false},
]
## The stickmen: their island, spot on its top (x, z from its centre) and team.
const FIGHTERS := [
	{"island": 0, "spot": Vector2(-2.2, 1.6), "team": 0},
	{"island": 0, "spot": Vector2(2.6, -1.2), "team": 0},
	{"island": 1, "spot": Vector2(0.6, 0.6), "team": 1},
	{"island": 2, "spot": Vector2(-0.8, 1.0), "team": 1},
]

## Advances while true (MenuScene: while the menu shows).
var running := true
## Seconds played.
var time := 0.0
var islands: Array[Node3D] = []
var waterfalls: Array[MeshInstance3D] = []
var clouds: Array[Node3D] = []
## Per stickman: node, rig, team, island, spot, next_shot, next_hop, hop_t.
var fighters: Array[Dictionary] = []
## Balls in flight: node, from, velocity, t, flight, color, target (stickman index or -1), island.
var balls: Array[Dictionary] = []
var camera: Camera3D
## Counters (tests and diagnostics).
var shots := 0
var hits := 0
var splats_made := 0
var hops := 0

var _random := RandomNumberGenerator.new()
var _bases: Array[Vector3] = []
var _phases := PackedFloat32Array()
var _cloud_speeds := PackedFloat32Array()
var _ball_pool: Array[MeshInstance3D] = []
var _ball_materials: Array[StandardMaterial3D] = []
var _splats: Array[MeshInstance3D] = []
var _splat_born := PackedFloat32Array()
var _splat_colors: Array[Color] = []
var _next_splat := 0


func _init() -> void:
	name = "MenuWorld"
	_random.seed = SEED
	_build_light()
	for i in ISLANDS.size():
		_build_island(i)
	_build_clouds()
	for spec: Dictionary in FIGHTERS:
		_build_fighter(spec)
	for team_color: Color in team_colors():
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = team_color
		_ball_materials.append(m)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = CAMERA_FOV
	camera.far = 400.0
	camera.current = true
	add_child(camera)
	_place_camera()


## The two team colours (the interface's paint orange and cyan).
static func team_colors() -> Array[Color]:
	return [UIPalette.ORANGE, UIPalette.CYAN]


func _process(delta: float) -> void:
	if running:
		step(minf(delta, 0.1))


## Advances the scene by `delta` seconds.
func step(delta: float) -> void:
	time += delta
	for i in islands.size():
		var spec: Dictionary = ISLANDS[i]
		var wave := TAU * time / float(spec["period"]) + _phases[i]
		islands[i].position = _bases[i] + Vector3(0.0, sin(wave) * float(spec["bob"]), 0.0)
		islands[i].rotation = Vector3(cos(wave * 0.7) * 0.012, 0.0, sin(wave * 0.9) * 0.015)
	for i in clouds.size():
		var p := clouds[i].position
		p.x += _cloud_speeds[i] * delta
		if p.x > CLOUD_SPAN.y:
			p.x = CLOUD_SPAN.x
		clouds[i].position = p
	for i in fighters.size():
		_update_fighter(i, delta)
	_update_balls(delta)
	_update_splats()
	_place_camera()


func _place_camera() -> void:
	var drift := Vector3(sin(time * 0.071), sin(time * 0.053 + 1.0), sin(time * 0.037 + 2.0)) * CAMERA_DRIFT
	var eye := CAMERA_EYE + drift
	camera.transform = Transform3D(Basis.looking_at(CAMERA_FOCUS - eye, Vector3.UP), eye)


func _build_light() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_light_color = FOG
	env.fog_density = 0.004
	env.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.name = "Environment"
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = SUN_COLOR
	sun.light_energy = 1.1
	sun.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(-30.0), 0.0)
	add_child(sun)


func _build_island(i: int) -> void:
	var spec: Dictionary = ISLANDS[i]
	var radius := float(spec["radius"])
	var top := str(spec["top"])
	var island := Node3D.new()
	island.name = "Island%d" % i
	island.position = spec["at"]
	add_child(island)
	islands.append(island)
	_bases.append(spec["at"])
	_phases.append(_random.randf() * TAU)
	var rock := MeshInstance3D.new()
	rock.name = "Rock"
	rock.mesh = island_mesh(radius, top, i)
	rock.material_override = PropKit.material(0.0, 0.0)
	island.add_child(rock)
	# Props on the top, kept off the stickmen's spots and the pool.
	var keep_clear: Array[Vector2] = []
	for f: Dictionary in FIGHTERS:
		if int(f["island"]) == i:
			keep_clear.append(f["spot"])
	var angle := float(spec["angle"])
	var pool := Vector2(cos(angle), sin(angle)) * radius * 0.78
	if spec["fall"]:
		keep_clear.append(pool)
	if spec["tree"]:
		var tree := _prop("tree", top, 2.8 + radius * 0.25, 0.06)
		var at := Vector2(-radius * 0.35, -radius * 0.45)
		tree.position = Vector3(at.x, 0.0, at.y)
		island.add_child(tree)
		keep_clear.append(at)
	var entries: Array = PropKit.kit(top)["scatter"]
	var weights := entries.map(func(e: Dictionary) -> float: return float(e["weight"]))
	var placed := 0
	for attempt in roundi(radius * 8.0):
		if placed >= roundi(radius * 4.0):
			break
		var a := _random.randf() * TAU
		var d := sqrt(_random.randf()) * radius * 0.85
		var at := Vector2(cos(a), sin(a)) * d
		if keep_clear.any(func(c: Vector2) -> bool: return c.distance_to(at) < 1.4):
			continue
		var entry: Dictionary = entries[_weighted(weights)]
		var scale_range: Array = entry["scale"]
		var prop := _prop(str(entry["kind"]), top, _random.randf_range(float(scale_range[0]), float(scale_range[1])) * 1.3,
			float(entry["sway"]), float(entry["glow"]))
		prop.position = Vector3(at.x, 0.0, at.y)
		prop.rotation.y = _random.randf() * TAU
		island.add_child(prop)
		placed += 1
	if spec["fall"]:
		_build_waterfall(island, radius, angle, pool)


## A floating island's mesh: a grass (snow, alien) slab on a soil band over a cluster of downward rock
## spikes, a few boulders on the rim. Its top is at y 0.
static func island_mesh(radius: float, top: String, variant: int) -> ArrayMesh:
	var b := PropKit.Builder.new()
	var top_color: Color = TOPS.get(top, TOPS["grassland"])
	b.cylinder(Vector3(0.0, -0.22, 0.0), radius, radius * 0.97, 0.44, 24, top_color, false)
	b.cylinder(Vector3(0.0, -0.7, 0.0), radius * 0.97, radius * 0.86, 0.52, 24, SOIL, false)
	b.cone(Vector3(0.0, -0.96 - radius * 1.5, 0.0), radius * 0.86, radius * 1.5, 14, ROCK.darkened(0.1), 1.0, true)
	for k in 5:
		var a := TAU * float(k) / 5.0 + 0.6 * float(variant)
		var depth := radius * (0.7 + 0.12 * float((k + variant) % 4))
		var off := Vector3(cos(a), 0.0, sin(a)) * radius * 0.5
		b.cone(off + Vector3(0.0, -0.96 - depth, 0.0), radius * 0.42, depth, 9, ROCK.lightened(0.04 * float(k % 3)), 1.0, true)
	for k in 4:
		var a := TAU * float(k) / 4.0 + 1.1 + 0.4 * float(variant)
		b.sphere(Vector3(cos(a), 0.0, sin(a)) * radius * 0.92 + Vector3(0.0, 0.05, 0.0), Vector3(0.45, 0.3, 0.4), ROCK, 7, 4, 1.0)
	return b.commit()


func _prop(kind: String, biome: String, size: float, sway: float, glow := 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = kind
	node.mesh = PropKit.mesh(kind, biome)
	node.material_override = PropKit.material(glow, sway)
	node.scale = Vector3.ONE * size
	return node


func _build_waterfall(island: Node3D, radius: float, angle: float, pool: Vector2) -> void:
	var water := MeshInstance3D.new()
	water.name = "Pool"
	var disc := CylinderMesh.new()
	disc.top_radius = 1.1
	disc.bottom_radius = 1.1
	disc.height = 0.04
	disc.radial_segments = 20
	disc.rings = 1
	water.mesh = disc
	water.material_override = FeatureLooks.water_material(Vector2(2.2, 2.2))
	water.position = Vector3(pool.x, 0.03, pool.y)
	island.add_child(water)
	var fall := MeshInstance3D.new()
	fall.name = "Waterfall"
	var quad := QuadMesh.new()
	var length := radius * 2.6 + 6.0
	quad.size = Vector2(1.5, length)
	fall.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = preload("res://game/look/waterfall.gdshader")
	fall.material_override = material
	fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var outward := Vector3(cos(angle), 0.0, sin(angle))
	fall.transform = Transform3D(Basis(Vector3.UP, atan2(outward.x, outward.z)), outward * (radius + 0.05) + Vector3(0.0, 0.02 - length * 0.5, 0.0))
	island.add_child(fall)
	waterfalls.append(fall)


func _build_clouds() -> void:
	for k in CLOUD_COUNT:
		var low := k < 9  # a cloud sea under the islands; the rest far away and high
		var kind := "cloud_bank" if k % 3 != 2 else "cloud_puff"
		var cloud := _prop(kind, "cloud", _random.randf_range(4.0, 9.0) if kind == "cloud_bank" else _random.randf_range(5.0, 10.0), 0.0, 0.12)
		cloud.name = "Cloud%d" % k
		cloud.position = Vector3(_random.randf_range(CLOUD_SPAN.x, CLOUD_SPAN.y),
			_random.randf_range(-20.0, -11.0) if low else _random.randf_range(8.0, 22.0),
			_random.randf_range(-70.0, -18.0) if low else _random.randf_range(-130.0, -80.0))
		cloud.rotation.y = _random.randf() * TAU
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cloud)
		clouds.append(cloud)
		_cloud_speeds.append(_random.randf_range(0.5, 1.4))


func _build_fighter(spec: Dictionary) -> void:
	var island := islands[int(spec["island"])]
	var node := Node3D.new()
	node.name = "Fighter%d" % fighters.size()
	var spot: Vector2 = spec["spot"]
	node.position = Vector3(spot.x, 0.0, spot.y)
	node.scale = Vector3.ONE * FIGHTER_SCALE
	island.add_child(node)
	var config := PlayerConfig.load_default()
	var rig := (load("res://game/player/rig/procedural_humanoid_rig.tscn") as PackedScene).instantiate() as CharacterRig
	rig.name = "Rig"
	rig.proportions = config.stickman()
	rig.standing_height = config.standing_height
	rig.crouch_height = config.crouch_height
	node.add_child(rig)
	var team := int(spec["team"])
	fighters.append({"node": node, "rig": rig, "team": team, "island": int(spec["island"]), "spot": node.position,
		"next_shot": _random.randf_range(0.4, SHOT_GAP.y), "next_hop": _random.randf_range(HOP_GAP.x, HOP_GAP.y), "hop_t": -1.0,
		"color": team_colors()[team], "dressed": false})


func _update_fighter(i: int, delta: float) -> void:
	var f := fighters[i]
	var node: Node3D = f["node"]
	var rig: CharacterRig = f["rig"]
	if not node.is_inside_tree():
		return
	if not f["dressed"]:
		# The rig builds its body when it enters the tree; equipment and colour follow.
		rig.set_equipment(Loadout.from_levels({}))
		rig.set_skin_color(f["color"])
		f["dressed"] = true
	var target := _target_of(i)
	if target >= 0:
		var to := (fighters[target]["node"] as Node3D).global_position - node.global_position
		to.y = 0.0
		if to.length() > 0.01:
			node.global_basis = Basis.looking_at(to.normalized(), Vector3.UP).scaled(Vector3.ONE * FIGHTER_SCALE)
	# Hop now and then.
	var hop_t := float(f["hop_t"])
	if hop_t < 0.0 and time >= float(f["next_hop"]):
		hop_t = 0.0
		rig.play_action(&"jump")
		hops += 1
	if hop_t >= 0.0:
		hop_t += delta
		var k := clampf(hop_t / HOP_SEC, 0.0, 1.0)
		node.position = (f["spot"] as Vector3) + Vector3.UP * HOP_HEIGHT * 4.0 * k * (1.0 - k)
		rig.grounded = k >= 1.0
		rig.vertical_speed = HOP_HEIGHT * 4.0 * (1.0 - 2.0 * k) / HOP_SEC
		if k >= 1.0:
			hop_t = -1.0
			node.position = f["spot"]
			rig.play_action(&"land", Vector3.ZERO, 0.5)
			f["next_hop"] = time + _random.randf_range(HOP_GAP.x, HOP_GAP.y)
	f["hop_t"] = hop_t
	if time >= float(f["next_shot"]) and target >= 0:
		f["next_shot"] = time + _random.randf_range(SHOT_GAP.x, SHOT_GAP.y)
		_fire(i, target)
	rig.update_pose(delta)


## The stickman `i` aims at: the enemies in turn, changing every few seconds.
func _target_of(i: int) -> int:
	var enemies: Array[int] = []
	for j in fighters.size():
		if int(fighters[j]["team"]) != int(fighters[i]["team"]):
			enemies.append(j)
	if enemies.is_empty():
		return -1
	return enemies[(i + floori(time / 6.0)) % enemies.size()]


func _fire(i: int, target: int) -> void:
	if balls.size() >= MAX_BALLS or not is_inside_tree():
		return
	var f := fighters[i]
	var rig: CharacterRig = f["rig"]
	var muzzle: Variant = rig.muzzle_position()
	var from: Vector3 = muzzle if muzzle is Vector3 else (f["node"] as Node3D).global_position + Vector3.UP * 1.3 * FIGHTER_SCALE
	var enemy := fighters[target]
	var island_index := int(enemy["island"])
	var aimed := -1
	var point: Vector3
	if _random.randf() < HIT_CHANCE:
		aimed = target
		point = (enemy["node"] as Node3D).global_position + Vector3.UP * 1.0 * FIGHTER_SCALE
	else:
		var radius := float(ISLANDS[island_index]["radius"]) * 0.75
		var a := _random.randf() * TAU
		var d := sqrt(_random.randf()) * radius
		point = islands[island_index].global_transform * Vector3(cos(a) * d, 0.02, sin(a) * d)
	var flight := _random.randf_range(FLIGHT.x, FLIGHT.y)
	var velocity := (point - from) / flight + Vector3.UP * 0.5 * GRAVITY * flight
	var node: MeshInstance3D = _ball_pool.pop_back() if not _ball_pool.is_empty() else _new_ball()
	node.material_override = _ball_materials[int(f["team"])]
	node.visible = true
	balls.append({"node": node, "from": from, "velocity": velocity, "t": 0.0, "flight": flight, "color": f["color"], "target": aimed,
		"island": island_index})
	rig.look_pitch = clampf(atan2(velocity.y, Vector2(velocity.x, velocity.z).length()), -0.6, 0.8)
	rig.play_action(&"fire")
	shots += 1
	_place_ball(balls.back())


## Where ball `ball` is at its time: its launch on the gravity arc.
static func ball_position(ball: Dictionary) -> Vector3:
	var t := float(ball["t"])
	return (ball["from"] as Vector3) + (ball["velocity"] as Vector3) * t + Vector3.DOWN * 0.5 * GRAVITY * t * t


func _new_ball() -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "Ball%d" % (balls.size() + _ball_pool.size())
	var sphere := SphereMesh.new()
	sphere.radius = BALL_RADIUS
	sphere.height = BALL_RADIUS * 2.0
	sphere.radial_segments = 10
	sphere.rings = 5
	node.mesh = sphere
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _place_ball(ball: Dictionary) -> void:
	var t := float(ball["t"])
	var heading := (ball["velocity"] as Vector3) + Vector3.DOWN * GRAVITY * t
	var basis := Basis.IDENTITY
	if heading.length() > 0.01 and absf(heading.normalized().y) < 0.999:
		basis = Basis.looking_at(heading.normalized(), Vector3.UP) * Basis.from_scale(Vector3(1.0, 1.0, BALL_STRETCH))
	(ball["node"] as MeshInstance3D).transform = Transform3D(basis, ball_position(ball))


func _update_balls(delta: float) -> void:
	var landed: Array[Dictionary] = []
	for ball in balls:
		ball["t"] = minf(float(ball["t"]) + delta, float(ball["flight"]))
		_place_ball(ball)
		if float(ball["t"]) >= float(ball["flight"]):
			landed.append(ball)
	for ball in landed:
		balls.erase(ball)
		var node: MeshInstance3D = ball["node"]
		node.visible = false
		_ball_pool.append(node)
		var point := ball_position(ball)
		if is_inside_tree():
			MovementEffects.burst(self, point, &"paint", ball["color"], 0.8)
		var aimed := int(ball["target"])
		if aimed >= 0:
			(fighters[aimed]["rig"] as CharacterRig).play_action(&"hit", ball["from"])
			hits += 1
		else:
			_splat(islands[int(ball["island"])], point, ball["color"])


func _splat(island: Node3D, point: Vector3, color: Color) -> void:
	var node: MeshInstance3D
	if _splats.size() < MAX_SPLATS:
		node = MeshInstance3D.new()
		node.name = "Splat%d" % _splats.size()
		node.mesh = _splat_quad()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		island.add_child(node)
		_splats.append(node)
		_splat_born.append(time)
		_splat_colors.append(color)
	else:
		node = _splats[_next_splat]
		_splat_born[_next_splat] = time
		_splat_colors[_next_splat] = color
		node.reparent(island, false)
		_next_splat = (_next_splat + 1) % MAX_SPLATS
	var local := island.to_local(point) if island.is_inside_tree() else point - island.position
	var size := _random.randf_range(SPLAT_SIZE.x, SPLAT_SIZE.y)
	node.transform = Transform3D(Basis(Vector3.UP, _random.randf() * TAU) * Basis(Vector3.RIGHT, -PI * 0.5) * Basis.from_scale(Vector3.ONE * size),
		Vector3(local.x, 0.015 + 0.001 * float(splats_made % 8), local.z))
	node.set_instance_shader_parameter(&"seed", float(splats_made % 97) * 0.37)
	node.set_instance_shader_parameter(&"tint", color)
	node.visible = true
	splats_made += 1


## The splats' fade: full for 60 % of their life, then out.
func _update_splats() -> void:
	for i in _splats.size():
		var age := time - _splat_born[i]
		var alpha := 1.0 - smoothstep(SPLAT_LIFE * 0.6, SPLAT_LIFE, age)
		_splats[i].visible = alpha > 0.0
		_splats[i].set_instance_shader_parameter(&"tint", Color(_splat_colors[i], alpha))


## Splats currently drawn (tests).
func splat_count() -> int:
	return _splats.filter(func(s: MeshInstance3D) -> bool: return s.visible).size()


static var _quad: QuadMesh


static func _splat_quad() -> QuadMesh:
	if _quad == null:
		var material := ShaderMaterial.new()
		material.shader = preload("res://game/combat/paint_splat.gdshader")
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
		_quad.material = material
	return _quad


func _weighted(weights: Array) -> int:
	var total := 0.0
	for w: float in weights:
		total += w
	var pick := _random.randf() * total
	for i in weights.size():
		pick -= float(weights[i])
		if pick <= 0.0:
			return i
	return weights.size() - 1
