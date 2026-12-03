class_name GraphicsSettings
extends RefCounted
## Shadow quality infrastructure (docs/features/settings_ui.md "Graphics"). Batch 05 adds the menu
## and the low-spec preset; until then the level comes from the profile settings file:
##   [graphics] shadow_quality = "low" | "medium" | "high"   (default "medium")
## apply() sets the directional and positional shadow atlas sizes and soft-shadow filter quality
## for the given viewport. Per-light shadows stay on the lights themselves (sun, lamps, spot,
## flashlights); the renderer is unchanged (Forward+).

const LEVELS := {
	low = {directional = 1024, positional = 1024, filter = RenderingServer.SHADOW_QUALITY_HARD},
	medium = {directional = 2048, positional = 2048, filter = RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	high = {directional = 4096, positional = 4096, filter = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM},
}


static func shadow_quality() -> String:
	var value := str(Settings.get_value("graphics", "shadow_quality", "medium"))
	return value if LEVELS.has(value) else "medium"


static func apply(viewport: Viewport) -> void:
	var level: Dictionary = LEVELS[shadow_quality()]
	RenderingServer.directional_shadow_atlas_set_size(level.directional, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(level.filter)
	RenderingServer.positional_soft_shadow_filter_set_quality(level.filter)
	viewport.positional_shadow_atlas_size = level.positional
	AppLog.info("graphics", "Shadow quality %s." % shadow_quality())
