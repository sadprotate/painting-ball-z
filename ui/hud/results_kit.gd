class_name ResultsKit
extends RefCounted
## PBZ-140: the tables shared by the round results (RoundResultsPanel) and the final results
## (FinalResultsPanel): a grid with a placement column, a name column with its colour chip, then
## right-aligned figures. Winners' placement and name are gold; colour is never the only cue (the
## placement and the banner say who won).

const RANK_WIDTH := 34.0
const NAME_WIDTH := 200.0
const NUMBER_WIDTH := 64.0
const CHIP := 16.0


## An empty table with its header row: "#", `first` (PLAYER, TEAM), then `columns`.
static func table(first: String, columns: PackedStringArray) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns.size() + 2
	grid.add_theme_constant_override(&"h_separation", 10)
	grid.add_theme_constant_override(&"v_separation", 5)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cell(grid, "#", &"HudCaption", RANK_WIDTH, HORIZONTAL_ALIGNMENT_RIGHT)
	_cell(grid, first, &"HudCaption", NAME_WIDTH + CHIP + 8.0, HORIZONTAL_ALIGNMENT_LEFT)
	for column: String in columns:
		_cell(grid, column, &"HudCaption", NUMBER_WIDTH, HORIZONTAL_ALIGNMENT_RIGHT)
	return grid


## Removes every row under the header.
static func clear(grid: GridContainer) -> void:
	for i in range(grid.get_child_count() - 1, grid.columns - 1, -1):
		var child := grid.get_child(i)
		grid.remove_child(child)
		child.queue_free()


## Adds a row: placement (0: none shown), a chip (`chip` a Texture2D or null), the name and the
## figures; `winner` paints placement and name gold.
static func add_row(grid: GridContainer, placement: int, chip: Texture2D, name: String, figures: PackedStringArray, winner: bool) -> void:
	var rank := _cell(grid, str(placement) if placement > 0 else "", &"HudValue", RANK_WIDTH, HORIZONTAL_ALIGNMENT_RIGHT)
	var who := UIKit.hbox(8)
	who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var swatch := TextureRect.new()
	swatch.custom_minimum_size = Vector2(CHIP, CHIP)
	swatch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	swatch.stretch_mode = TextureRect.STRETCH_SCALE
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.texture = chip
	who.add_child(swatch)
	var label := UIKit.label(name, &"")
	label.custom_minimum_size.x = NAME_WIDTH
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who.add_child(label)
	grid.add_child(who)
	for figure: String in figures:
		_cell(grid, figure, &"", NUMBER_WIDTH, HORIZONTAL_ALIGNMENT_RIGHT)
	if winner:
		rank.add_theme_color_override(&"font_color", UIPalette.GOLD)
		label.add_theme_color_override(&"font_color", UIPalette.GOLD)


## A player's chip (its team or player colour), or null.
static func player_chip(user: String) -> Texture2D:
	var color: Variant = Groups.skin_color(user)
	return UIKit.swatch(color) if color is Color else null


## A team's colour when team colours apply (Groups configuration), else null.
static func team_color(team: int) -> Variant:
	var cfg := Groups.config
	if not cfg.team_colors_apply() or team < 0 or team >= cfg.team_colors.size() or not Groups.palette().is_valid_index(cfg.team_colors[team]):
		return null
	return Groups.palette().color_at(cfg.team_colors[team])


## 1-based placements of `scores` (key -> score, higher first): equal scores share a placement.
static func placements(scores: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in scores:
		var better := 0
		for other: Variant in scores:
			if int(scores[other]) > int(scores[key]):
				better += 1
		out[key] = better + 1
	return out


static func _cell(grid: GridContainer, text: String, variation: StringName, width: float, align: HorizontalAlignment) -> Label:
	var label := UIKit.label(text, variation)
	label.custom_minimum_size.x = width
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	grid.add_child(label)
	return label
