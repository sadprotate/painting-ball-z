class_name GraphicsSettings
extends RefCounted
## Graphics settings (docs/features/settings_ui.md "Graphics"): quality preset, shadow quality,
## anti-aliasing, ambient occlusion and bloom, plus the hidden extension points texture quality
## (mipmap bias) and anisotropic filtering. The renderer is unchanged (Forward+).
##
## Presets (PRESETS, the one place that defines them) set every option they list; changing one of
## those options afterwards selects the preset that matches all of them, else Custom. Presets never
## touch video, gameplay, audio, voice or input settings. Medium is the default and matches the
## look of Batches 01–04 (medium shadows, no AA, no AO, no bloom).
## Environment effects (ambient occlusion, bloom, and the Video brightness) apply to the current
## world's Environment (WorldEnvironment of the match map), when a match loads and on change; the
## settings decide whether AO and glow are on, the map keeps its own parameters for them.
## Brightness multiplies the map's authored colour adjustment (black stays black).
## Outlines (PBZ-083): the stylized outline pass (OutlinePass) follows `graphics/outlines` itself:
## Low uses depth edges only, Medium and above add normal creases.
## Portal views (PBZ-103): PortalViews reads `graphics/portal_views` every frame (portal_views()).
## Effects (PBZ-132, ART_DIRECTION.md §12 "bounded particle, decal and aura budgets per quality
## level"): `graphics/effects` scales the auras' particles, lifted rocks and lightning (effects());
## an aura applies the level at its next tier change.

const DEFAULT_PRESET := "medium"
const PRESETS := {
	low = {"graphics/shadow_quality": "low", "graphics/anti_aliasing": "off", "graphics/ambient_occlusion": "off", "graphics/bloom": false,
		"graphics/outlines": "low", "graphics/portal_views": "low", "graphics/effects": "low"},
	medium = {"graphics/shadow_quality": "medium", "graphics/anti_aliasing": "off", "graphics/ambient_occlusion": "off", "graphics/bloom": false,
		"graphics/outlines": "high", "graphics/portal_views": "medium", "graphics/effects": "medium"},
	high = {"graphics/shadow_quality": "high", "graphics/anti_aliasing": "msaa2", "graphics/ambient_occlusion": "medium", "graphics/bloom": true,
		"graphics/outlines": "high", "graphics/portal_views": "high", "graphics/effects": "high"},
	ultra = {"graphics/shadow_quality": "ultra", "graphics/anti_aliasing": "msaa4", "graphics/ambient_occlusion": "high", "graphics/bloom": true,
		"graphics/outlines": "high", "graphics/portal_views": "high", "graphics/effects": "high"},
}
## PBZ-132: effect budgets per `graphics/effects` level: the share of each aura stage's particles
## (AuraLook), of its lifted rocks, the lightning's rate, and the first-person sparkles at the
## screen's edges. PBZ-134: `particles` also scales the movement effects (MovementEffects);
## `speed_lines`: the first-person speed lines at the screen's edges (HitFeedbackView). PBZ-180:
## `decor`: the share of a generated arena's scatter props drawn (ArenaDressing; also the airflow
## streaks, FeatureLooks).
const EFFECTS := {
	low = {particles = 0.35, rocks = 0.0, lightning = 0.5, screen_sparkles = 0, speed_lines = 8, decor = 0.35},
	medium = {particles = 0.65, rocks = 0.5, lightning = 1.0, screen_sparkles = 6, speed_lines = 14, decor = 0.7},
	high = {particles = 1.0, rocks = 1.0, lightning = 1.0, screen_sparkles = 12, speed_lines = 22, decor = 1.0},
}
## PBZ-103 (PROCEDURAL_GENERATION.md §7 "Cap recursive render depth, visible portal camera count and
## render resolution through graphics settings", PERF-02; generation.md "Portal views"): live views
## through portals per level: views rendered at once (0: the portals' coloured surfaces only), the
## render height cap (px) and the share of the opening's height on screen rendered. Views never
## recurse at any level (a portal seen in a view shows its surface).
const PORTAL_VIEWS := {
	off = {views = 0, height = 0, scale = 0.0},
	low = {views = 1, height = 384, scale = 0.5},
	medium = {views = 2, height = 768, scale = 0.75},
	high = {views = 4, height = 1080, scale = 1.0},
}
const SHADOWS := {
	low = {directional = 1024, positional = 1024, filter = RenderingServer.SHADOW_QUALITY_HARD},
	medium = {directional = 2048, positional = 2048, filter = RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	high = {directional = 4096, positional = 4096, filter = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM},
	ultra = {directional = 8192, positional = 4096, filter = RenderingServer.SHADOW_QUALITY_SOFT_HIGH},
}
const AO_QUALITY := {low = RenderingServer.ENV_SSAO_QUALITY_LOW, medium = RenderingServer.ENV_SSAO_QUALITY_MEDIUM, high = RenderingServer.ENV_SSAO_QUALITY_HIGH}
const TEXTURE_MIPMAP_BIAS := {low = 1.0, medium = 0.5, high = 0.0}
const ANISOTROPY := {0: Viewport.ANISOTROPY_DISABLED, 2: Viewport.ANISOTROPY_2X, 4: Viewport.ANISOTROPY_4X, 8: Viewport.ANISOTROPY_8X, 16: Viewport.ANISOTROPY_16X}

static var _selecting := false


static func preset_value(preset: String, id: String) -> Variant:
	return (PRESETS.get(preset, PRESETS[DEFAULT_PRESET]) as Dictionary).get(id)


## The preset whose options all match the current values, else "custom".
static func matching_preset() -> String:
	for preset: String in PRESETS:
		var all := true
		for id: String in PRESETS[preset]:
			if Settings.get_setting(id) != PRESETS[preset][id]:
				all = false
				break
		if all:
			return preset
	return "custom"


## Quality Preset chosen: sets every option of that preset (Custom keeps the current options).
static func select_preset(preset: String) -> void:
	if not PRESETS.has(preset) or _selecting:
		return
	_selecting = true
	for id: String in PRESETS[preset]:
		Settings.set_setting(id, PRESETS[preset][id])
	_selecting = false
	apply_all()


## An individual option changed: apply it, then let the preset follow.
static func on_option_changed() -> void:
	if _selecting:
		return
	apply_all()
	sync_preset()


## After an individual option changed: the preset follows (matching preset or Custom).
static func sync_preset() -> void:
	if _selecting:
		return
	var preset := matching_preset()
	if Settings.get_setting("graphics/preset") != preset:
		_selecting = true
		Settings.set_setting("graphics/preset", preset)
		_selecting = false


## PBZ-103: the portal view values of the current `graphics/portal_views` level, with `level`.
## PBZ-132: the budgets of the current `graphics/effects` level (EFFECTS) with its name as `level`.
static func effects() -> Dictionary:
	var key := str(Settings.get_setting("graphics/effects"))
	if not EFFECTS.has(key):
		key = "medium"
	var values: Dictionary = (EFFECTS[key] as Dictionary).duplicate()
	values.level = key
	return values


static func portal_views() -> Dictionary:
	var key := str(Settings.get_setting("graphics/portal_views"))
	if not PORTAL_VIEWS.has(key):
		key = "medium"
	var values: Dictionary = (PORTAL_VIEWS[key] as Dictionary).duplicate()
	values.level = key
	return values


static func shadow_quality() -> String:
	var value := str(Settings.get_setting("graphics/shadow_quality"))
	return value if SHADOWS.has(value) else "medium"


## Startup and after any change: viewport options and the current environment.
static func apply(viewport: Viewport = null) -> void:
	if viewport == null:
		viewport = (Engine.get_main_loop() as SceneTree).root
	var level: Dictionary = SHADOWS[shadow_quality()]
	RenderingServer.directional_shadow_atlas_set_size(level.directional, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(level.filter)
	RenderingServer.positional_soft_shadow_filter_set_quality(level.filter)
	viewport.positional_shadow_atlas_size = level.positional
	var aa := str(Settings.get_setting("graphics/anti_aliasing"))
	viewport.msaa_3d = Viewport.MSAA_4X if aa == "msaa4" else (Viewport.MSAA_2X if aa == "msaa2" else Viewport.MSAA_DISABLED)
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == "fxaa" else (Viewport.SCREEN_SPACE_AA_SMAA if aa == "smaa" else Viewport.SCREEN_SPACE_AA_DISABLED)
	viewport.use_taa = aa == "taa"
	viewport.texture_mipmap_bias = float(TEXTURE_MIPMAP_BIAS.get(str(Settings.get_setting("graphics/texture_quality")), 0.0))
	viewport.anisotropic_filtering_level = ANISOTROPY.get(int(Settings.get_setting("graphics/anisotropic_filtering")), Viewport.ANISOTROPY_4X)
	apply_environment()


## PBZ-163 (PERF-06, F3 Systems page): the graphics adapter, renderer and settings frames are
## measured with, so a playtest report says on what and how: "Graphics: NVIDIA GeForce GTX 1070 ·
## forward_plus (d3d12) · V-Sync on · FPS limit 60 · preset low: shadows low, AA off, AO off, bloom
## off, outlines low, portal views low, effects low, textures high, anisotropy 4×".
static func diagnostics_text() -> String:
	var headless := DisplayServer.get_name() == "headless"
	var adapter := "" if headless else RenderingServer.get_video_adapter_name()
	var renderer := "%s (%s)" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()]
	var vsync := "headless" if headless else ("on" if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else "off")
	return "Graphics: %s · %s · V-Sync %s · FPS limit %s · preset %s: shadows %s, AA %s, AO %s, bloom %s, outlines %s, portal views %s, effects %s, textures %s, anisotropy %s×" % [
		adapter if adapter != "" else "no adapter (headless)", renderer, vsync, str(Engine.max_fps) if Engine.max_fps > 0 else "unlimited",
		Settings.get_setting("graphics/preset"), shadow_quality(), Settings.get_setting("graphics/anti_aliasing"),
		Settings.get_setting("graphics/ambient_occlusion"), "on" if Settings.get_setting("graphics/bloom") else "off",
		Settings.get_setting("graphics/outlines"), portal_views().level, effects().get("level", Settings.get_setting("graphics/effects")),
		Settings.get_setting("graphics/texture_quality"), Settings.get_setting("graphics/anisotropic_filtering")]


static func apply_all() -> void:
	apply()
	AppLog.info("graphics", "Graphics: preset %s, shadows %s, AA %s, AO %s, bloom %s, portal views %s." % [Settings.get_setting("graphics/preset"),
		shadow_quality(), Settings.get_setting("graphics/anti_aliasing"), Settings.get_setting("graphics/ambient_occlusion"),
		"on" if Settings.get_setting("graphics/bloom") else "off", portal_views().level])


## The environment of the 3D world being shown (the match map's WorldEnvironment), or null.
static func current_environment() -> Environment:
	var tree := Engine.get_main_loop() as SceneTree
	var world := tree.root.find_world_3d() if tree else null
	return world.environment if world else null


static func apply_environment(env: Environment = null) -> void:
	if env == null:
		env = current_environment()
	if env == null:
		return
	if not env.has_meta(&"mft_authored"):
		env.set_meta(&"mft_authored", {adjustment = env.adjustment_enabled, brightness = env.adjustment_brightness})
	var authored: Dictionary = env.get_meta(&"mft_authored")
	var ao := str(Settings.get_setting("graphics/ambient_occlusion"))
	env.ssao_enabled = AO_QUALITY.has(ao)
	if env.ssao_enabled:
		RenderingServer.environment_set_ssao_quality(AO_QUALITY[ao], ao != "high", 0.5, 2, 50.0, 300.0)
	env.glow_enabled = bool(Settings.get_setting("graphics/bloom"))
	var brightness := float(Settings.get_setting("video/brightness"))
	env.adjustment_enabled = bool(authored.adjustment) or not is_equal_approx(brightness, 1.0)
	env.adjustment_brightness = (float(authored.brightness) if authored.adjustment else 1.0) * brightness
