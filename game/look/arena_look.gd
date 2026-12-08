class_name ArenaLook
extends RefCounted
## PBZ-083 (ART_DIRECTION.md §3 "one shared rendering foundation", GEN-06; presentation.md
## "Rendering foundation"): builds an arena's presentation from its biome profile (BiomeLooks):
##   - materials(biome): one toon ShaderMaterial per terrain material key (for TerrainBuilder.build),
##     shared by every arena of that biome;
##   - environment(biome, extent): stylized sky (sky.gdshader) as background, ambient colour as the
##     shadow tint, no reflections (toon materials need none), linear tone mapping, colour grading
##     (saturation, contrast; GraphicsSettings multiplies the brightness), light aerial fog scaled
##     to the arena, and the glow and ambient-occlusion parameters the graphics settings switch on;
##   - sun(biome, extent): the directional sun with shadows covering the arena;
##   - build(biome, extent): a "Look" node holding a WorldEnvironment, the sun and the OutlinePass.
## Everything is presentation only and deterministic; nothing here enters the arena signature.

const TOON_SHADER := preload("res://game/look/toon.gdshader")
const SKY_SHADER := preload("res://game/look/sky.gdshader")
## Fog density × arena extent: about 15 % haze at twice the extent.
const AERIAL_FOG := 0.08
const SHADOW_DISTANCE := Vector2(60.0, 320.0)
const SHADOW_DISTANCE_PER_EXTENT := 1.6

static var _materials := {}


## Toon materials per material key for `biome` (cached: every arena of a biome shares them).
static func materials(biome: String) -> Dictionary:
	if not _materials.has(biome):
		var bundle := {}
		for key in BiomeLooks.MATERIAL_KEYS:
			var material := ShaderMaterial.new()
			material.shader = TOON_SHADER
			var parameters := BiomeLooks.material_parameters(biome, key)
			for name: String in parameters:
				material.set_shader_parameter(name, parameters[name])
			material.resource_name = "%s_%s" % [biome, key]
			bundle[key] = material
		_materials[biome] = bundle
	return _materials[biome]


## The Environment of an arena of `biome` whose horizontal extent is `extent` metres.
static func environment(biome: String, extent: float) -> Environment:
	var look := BiomeLooks.profile(biome)
	var sky_values: Dictionary = look["sky"]
	var sky_material := ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	sky_material.set_shader_parameter("zenith_color", sky_values["zenith"])
	sky_material.set_shader_parameter("horizon_color", sky_values["horizon"])
	sky_material.set_shader_parameter("abyss_color", sky_values["abyss"])
	sky_material.set_shader_parameter("cloud_light", sky_values["cloud_light"])
	sky_material.set_shader_parameter("cloud_shade", sky_values["cloud_shade"])
	sky_material.set_shader_parameter("cloud_coverage", sky_values["coverage"])
	sky_material.set_shader_parameter("cloud_sea", sky_values["cloud_sea"])
	sky_material.set_shader_parameter("sun_color", (look["sun"] as Dictionary)["color"])
	for name: String in ["planet_size", "planet_direction", "planet_color", "ring_color", "ring_strength"]:
		if sky_values.has(name):
			sky_material.set_shader_parameter(name, sky_values[name])
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	var ambient: Dictionary = look["ambient"]
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient["color"]
	env.ambient_light_energy = ambient["energy"]
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	var grade: Dictionary = look["grade"]
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_saturation = grade["saturation"]
	env.adjustment_contrast = grade["contrast"]
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = sky_values["horizon"]
	env.fog_light_energy = 1.0
	env.fog_density = AERIAL_FOG / maxf(extent, 20.0)
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.0
	env.fog_sun_scatter = 0.0
	# Parameters of the effects the graphics settings switch on (GraphicsSettings.apply_environment).
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.2
	env.ssao_power = 1.4
	return env


## The sun of an arena of `biome`: a directional light from the profile's elevation and azimuth,
## shadows reaching SHADOW_DISTANCE_PER_EXTENT × `extent` (within SHADOW_DISTANCE).
static func sun(biome: String, extent: float) -> DirectionalLight3D:
	var values: Dictionary = BiomeLooks.profile(biome)["sun"]
	var light := DirectionalLight3D.new()
	light.name = "Sun"
	light.light_color = values["color"]
	light.light_energy = values["energy"]
	light.rotation_degrees = Vector3(-float(values["elevation"]), float(values["azimuth"]), 0.0)
	light.shadow_enabled = true
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_max_distance = clampf(extent * SHADOW_DISTANCE_PER_EXTENT, SHADOW_DISTANCE.x, SHADOW_DISTANCE.y)
	light.shadow_blur = 0.6
	light.light_angular_distance = 0.0
	return light


## The look of an arena: "Look" holding WorldEnvironment "Environment", the sun and "Outline".
static func build(biome: String, extent: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Look"
	root.set_meta(&"biome", biome)
	var world := WorldEnvironment.new()
	world.name = "Environment"
	world.environment = environment(biome, extent)
	root.add_child(world)
	root.add_child(sun(biome, extent))
	var outline := OutlinePass.new()
	outline.name = "Outline"
	outline.outline_color = BiomeLooks.profile(biome)["outline"]
	root.add_child(outline)
	return root
