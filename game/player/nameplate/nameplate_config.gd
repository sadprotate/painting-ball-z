class_name NameplateConfig
extends RefCounted
## Nameplate configuration (docs/features/player.md "Nameplates"), read from the project settings
## [nameplates] (Project Settings > Nameplates, "Advanced Settings"). Local to each build: every
## peer evaluates nameplates itself from state it already has (no network traffic).

const MODES := ["all", "teammates", "opponents", "disabled"]

## Master switch; false = no nameplate nodes are created at all.
var enabled := true
## all | teammates | opponents | disabled. Team modes need teams/enabled; without teams they act
## like "all".
var visibility := "all"
## Metres from the camera beyond which a nameplate is hidden.
var max_distance := 25.0
## Metres between the top of the head (CharacterRig.nameplate_anchor) and the text.
var vertical_offset := 0.1
## Text height in interface pixels at the base window height (the same scale as menu text).
var text_size := 16.0
## Nameplates shrink with distance down to min_scale at max_distance.
var distance_scaling := true
var min_scale := 0.65
## Nameplates fade out over the last fifth of max_distance.
var fade := true
## Hidden while a wall or closed door is between the camera and the player's head.
var occlusion := true

static var _current: NameplateConfig


static func current() -> NameplateConfig:
	if _current == null:
		_current = from_project()
	return _current


static func from_project() -> NameplateConfig:
	var c := NameplateConfig.new()
	c.enabled = bool(ProjectSettings.get_setting("nameplates/enabled", true))
	c.visibility = project_visibility()
	# PBZ-028: the player's own choice (gameplay/nameplates) replaces the project default.
	if Engine.get_main_loop() != null and Settings.has_setting("gameplay/nameplates"):
		var chosen := str(Settings.get_setting("gameplay/nameplates"))
		if MODES.has(chosen):
			c.visibility = chosen
	c.max_distance = clampf(float(ProjectSettings.get_setting("nameplates/max_distance", 25.0)), 1.0, 500.0)
	c.vertical_offset = clampf(float(ProjectSettings.get_setting("nameplates/vertical_offset", 0.1)), -1.0, 2.0)
	c.text_size = clampf(float(ProjectSettings.get_setting("nameplates/text_size", 16)), 6.0, 64.0)
	c.distance_scaling = bool(ProjectSettings.get_setting("nameplates/distance_scaling", true))
	c.min_scale = clampf(float(ProjectSettings.get_setting("nameplates/min_scale", 0.65)), 0.1, 1.0)
	c.fade = bool(ProjectSettings.get_setting("nameplates/fade", true))
	c.occlusion = bool(ProjectSettings.get_setting("nameplates/occlusion", true))
	return c


## The game's default visibility mode (project setting nameplates/visibility).
static func project_visibility() -> String:
	var mode := str(ProjectSettings.get_setting("nameplates/visibility", "all"))
	return mode if MODES.has(mode) else "all"


## Nameplates exist (enabled and not "disabled").
func active() -> bool:
	return enabled and visibility != "disabled"


## Whether the visibility mode shows a player: `teammates` = both on the same team.
static func mode_allows(mode: String, teams_enabled: bool, teammates: bool) -> bool:
	match mode:
		"disabled":
			return false
		"teammates":
			return teammates or not teams_enabled
		"opponents":
			return not teammates or not teams_enabled
	return true


## Opacity and size factor at a distance: {alpha, scale}; alpha 0 = hidden.
func distance_look(distance: float) -> Dictionary:
	if distance > max_distance:
		return {alpha = 0.0, scale = min_scale}
	var t := clampf(distance / max_distance, 0.0, 1.0)
	var alpha := clampf((max_distance - distance) / (max_distance * 0.2), 0.0, 1.0) if fade else 1.0
	return {alpha = alpha, scale = lerpf(1.0, min_scale, t) if distance_scaling else 1.0}
