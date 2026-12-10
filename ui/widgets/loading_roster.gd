class_name LoadingRoster
extends VBoxContainer
## PBZ-138 (GEN-17: visible per-player status while an arena loads): one row per player with their
## colour, name and loading state ("READY", "GENERATING", "RECEIVING THE LAYOUT", "AWAY · PLACE
## KEPT", "LATE · JOINS WHEN LOADED", …), the state also in words, never by colour alone. Used by
## the match load's progress screen and the loading panel between rounds. Rows are reused, so a
## refresh every few frames costs nothing new.

const ROW_HEIGHT := 30.0
const NAME_WIDTH := 220.0

var _rows: Array[HBoxContainer] = []


func _init() -> void:
	add_theme_constant_override(&"separation", 4)


## Every player's row: {user, name, color (Color or null), state ("ready", "loading", "failed",
## "away", "late"), text}. Before the first arena of a match is known, or for its match load, the
## session's loaded flags; for a round's arena, MatchArena's view (loaded, late, each loader's stage).
static func rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var round_load := MatchArena.serial > 0 and not MatchArena.initial
	for entry: Dictionary in Session.roster_list():
		var user := str(entry.user_id)
		var row := {user = user, name = str(entry.get("name", "A player")), color = Groups.skin_color(user), state = "loading", text = "LOADING"}
		var stage := int(MatchArena.progress.get(user, 0))
		var loaded := MatchArena.loaded.has(user) if round_load else bool(entry.get("loaded", false))
		if bool(entry.get("away", false)):
			row.state = "away"
			row.text = "AWAY · PLACE KEPT"
		elif loaded:
			row.state = "ready"
			row.text = "READY"
		elif round_load and MatchArena.released and MatchArena.late.has(user):
			row.state = "late"
			row.text = "LATE · JOINS WHEN LOADED"
		elif stage == ArenaLoader.Stage.FAILED:
			row.state = "failed"
			row.text = "FAILED"
		elif stage > 0:
			row.text = ArenaLoader.stage_text(stage).to_upper()
		out.append(row)
	return out


## "2/3": loaded players of those not away.
static func count_text(list: Array[Dictionary]) -> String:
	var ready := 0
	var total := 0
	for row: Dictionary in list:
		if row.state == "away":
			continue
		total += 1
		if row.state == "ready":
			ready += 1
	return "%d/%d" % [ready, total]


func show_rows(list: Array[Dictionary]) -> void:
	while _rows.size() < list.size():
		_rows.append(_new_row())
	for i in _rows.size():
		var row := _rows[i]
		row.visible = i < list.size()
		if not row.visible:
			continue
		var data: Dictionary = list[i]
		var chip := row.get_child(0) as TextureRect
		chip.texture = UIKit.swatch(data.color) if data.color is Color else null
		(row.get_child(1) as Label).text = str(data.name)
		var status := row.get_child(2) as Label
		status.text = str(data.text)
		status.add_theme_color_override(&"font_color", state_color(str(data.state)))


static func state_color(state: String) -> Color:
	match state:
		"ready":
			return UIPalette.READY
		"away", "late":
			return UIPalette.AWAY
		"failed":
			return UIPalette.HIT_KILL
	return UIPalette.TEXT_DIM


func _new_row() -> HBoxContainer:
	var row := UIKit.hbox(10)
	row.custom_minimum_size.y = ROW_HEIGHT
	var chip := TextureRect.new()
	chip.custom_minimum_size = Vector2(18, 18)
	chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chip.stretch_mode = TextureRect.STRETCH_SCALE
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chip)
	var player := UIKit.label("", &"")
	player.custom_minimum_size.x = NAME_WIDTH
	player.clip_text = true
	player.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(player)
	var status := UIKit.label("", &"HudCaption")
	row.add_child(status)
	add_child(row)
	return row
