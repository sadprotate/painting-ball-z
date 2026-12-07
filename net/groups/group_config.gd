class_name GroupConfig
extends RefCounted
## Party, team and skin colour configuration (docs/features/groups.md "Configuration"). Read from
## project settings [teams], [parties] and [appearance] (Project Settings > Teams/Parties/Appearance,
## "Advanced Settings"). The host's configuration is sent to every client (to_wire/from_wire), so
## all peers show and pre-check the same rules; the host enforces them.

const MAX_TEAMS := 10
const COLOR_MODES := ["selectable", "automatic", "shades", "uniform"]
const NAME_MAX := 24

## Per-session override of teams/enabled chosen by the lobby host (PBZ-177, MatchSetup Team/FFA):
## -1 = the project setting, 0 = off (free-for-all), 1 = on. Reset when the session ends.
static var session_teams_enabled := -1

var teams_enabled := true
var team_count := 2
var team_names: PackedStringArray = []
## Per team; 0 = no limit other than the lobby capacity.
var team_capacities: PackedInt32Array = []
## Per team: palette index used when color_override is on.
var team_colors: PackedInt32Array = []
var manual_selection := true
var auto_assign := true
var auto_balance := false
var host_assignment := true
var color_override := false
var team_chat := true
var parties_enabled := true
var party_max_size := 4
var party_chat := true
var invite_timeout_sec := 60.0
## selectable: players choose; automatic: the host assigns distinct colours; shades: the original
## MFT neutral grays by join order; uniform: everyone the same neutral gray (anonymous look).
var color_mode := "selectable"
var allow_duplicate_colors := false


## The local build's configuration.
static func from_project() -> GroupConfig:
	var c := GroupConfig.new()
	var palette := SkinPalette.configured()
	c.teams_enabled = bool(ProjectSettings.get_setting("teams/enabled", true)) if session_teams_enabled < 0 else session_teams_enabled == 1
	c.team_count = clampi(int(ProjectSettings.get_setting("teams/count", 2)), 1, MAX_TEAMS)
	var names := PackedStringArray(ProjectSettings.get_setting("teams/names", PackedStringArray()))
	var caps := PackedInt32Array(ProjectSettings.get_setting("teams/capacities", PackedInt32Array()))
	var colors := PackedStringArray(ProjectSettings.get_setting("teams/colors", PackedStringArray()))
	for i in c.team_count:
		c.team_names.append(clean_name(names[i] if i < names.size() else "", "Team %d" % (i + 1)))
		c.team_capacities.append(clampi(caps[i] if i < caps.size() else 0, 0, Product.HARD_MAX_PLAYERS))
		var index := palette.index_of(colors[i]) if i < colors.size() else -1
		c.team_colors.append(index if index >= 0 else posmod(i, maxi(1, palette.size())))
	c.manual_selection = bool(ProjectSettings.get_setting("teams/manual_selection", true))
	c.auto_assign = bool(ProjectSettings.get_setting("teams/auto_assign", true))
	c.auto_balance = bool(ProjectSettings.get_setting("teams/auto_balance", false))
	c.host_assignment = bool(ProjectSettings.get_setting("teams/host_assignment", true))
	c.color_override = bool(ProjectSettings.get_setting("teams/color_override", false))
	c.team_chat = bool(ProjectSettings.get_setting("teams/text_chat", true))
	c.parties_enabled = bool(ProjectSettings.get_setting("parties/enabled", true))
	c.party_max_size = clampi(int(ProjectSettings.get_setting("parties/max_size", 4)), 2, Product.HARD_MAX_PLAYERS)
	c.party_chat = bool(ProjectSettings.get_setting("parties/text_chat", true))
	c.invite_timeout_sec = clampf(float(ProjectSettings.get_setting("parties/invite_timeout_sec", 60.0)), 10.0, 255.0)
	var mode := str(ProjectSettings.get_setting("appearance/color_mode", "selectable"))
	c.color_mode = mode if COLOR_MODES.has(mode) else "selectable"
	c.allow_duplicate_colors = bool(ProjectSettings.get_setting("appearance/allow_duplicate_colors", false))
	return c


## Printable, length-limited team name (no control characters); fallback when empty.
static func clean_name(text: String, fallback: String) -> String:
	var out := ""
	for ch in text.strip_edges():
		if ch.unicode_at(0) >= 32 and ch.unicode_at(0) != 127:
			out += ch
	out = out.left(NAME_MAX).strip_edges()
	return out if out != "" else fallback


## Players choose their own colour in the lobby.
func colors_selectable() -> bool:
	return color_mode == "selectable"


## Individual colours exist (chosen or assigned); shades/uniform keep the neutral look.
func individual_colors() -> bool:
	return color_mode == "selectable" or color_mode == "automatic"


## Team colours replace individual colours.
func team_colors_apply() -> bool:
	return teams_enabled and color_override


func to_wire() -> Dictionary:
	return {
		te = teams_enabled, tc = team_count, tn = team_names, tcap = team_capacities, tcol = team_colors,
		ms = manual_selection, aa = auto_assign, ab = auto_balance, ha = host_assignment, co = color_override,
		tch = team_chat, pe = parties_enabled, pm = party_max_size, pch = party_chat, it = invite_timeout_sec,
		cm = color_mode, dup = allow_duplicate_colors,
	}


## A configuration received from the host, validated; null when malformed.
static func from_wire(d: Variant) -> GroupConfig:
	if not d is Dictionary:
		return null
	var w := d as Dictionary
	var c := GroupConfig.new()
	c.teams_enabled = bool(w.get("te", false))
	c.team_count = clampi(int(w.get("tc", 1)), 1, MAX_TEAMS)
	var names: Variant = w.get("tn", [])
	var caps: Variant = w.get("tcap", [])
	var colors: Variant = w.get("tcol", [])
	if not (names is PackedStringArray or names is Array) or not (caps is PackedInt32Array or caps is Array) or not (colors is PackedInt32Array or colors is Array):
		return null
	var palette_size := SkinPalette.configured().size()
	for i in c.team_count:
		c.team_names.append(clean_name(str(names[i]) if i < names.size() else "", "Team %d" % (i + 1)))
		c.team_capacities.append(clampi(int(caps[i]) if i < caps.size() else 0, 0, Product.HARD_MAX_PLAYERS))
		c.team_colors.append(clampi(int(colors[i]) if i < colors.size() else 0, 0, maxi(0, palette_size - 1)))
	c.manual_selection = bool(w.get("ms", true))
	c.auto_assign = bool(w.get("aa", true))
	c.auto_balance = bool(w.get("ab", false))
	c.host_assignment = bool(w.get("ha", true))
	c.color_override = bool(w.get("co", false))
	c.team_chat = bool(w.get("tch", true))
	c.parties_enabled = bool(w.get("pe", true))
	c.party_max_size = clampi(int(w.get("pm", 4)), 2, Product.HARD_MAX_PLAYERS)
	c.party_chat = bool(w.get("pch", true))
	c.invite_timeout_sec = clampf(float(w.get("it", 60.0)), 10.0, 255.0)
	var mode := str(w.get("cm", "selectable"))
	c.color_mode = mode if COLOR_MODES.has(mode) else "selectable"
	c.allow_duplicate_colors = bool(w.get("dup", false))
	return c
