class_name KillFeed
extends VBoxContainer
## PBZ-148 (GAME.md §14, UI-05; presentation.md "Kill feed"): the match's eliminations in the HUD's
## top left corner, on every peer, from Combat.eliminated: "Ann KILL Bob", "Ann HEADSHOTS Bob",
## "Ann RING OUT · LAVA Bob", or "Bob FELL INTO THE VOID" when nobody is credited. The cause is a
## word in its feedback colour (kill red, headshots gold, ring-outs orange: never colour alone) and
## the local player is "YOU" in gold. At most MAX_LINES, newest at the bottom, each fading out after
## LIFE_MSEC. The feed keeps left of the clock plate (`clock_plate`): long names are cut with an
## ellipsis to the room there and the feed hides when less than MIN_WIDTH is left (a very narrow
## window). Presentation only: it reads the same announcement every peer already receives.

const MAX_LINES := 4
const LIFE_MSEC := 6000
const FADE_MSEC := 600
## Distance from the window's left and top edges, and kept clear before the clock plate (px).
const EDGE := 16
const TOP := 12
const GAP := 16
const MIN_WIDTH := 140
const SEPARATION := 6
const TAGS := {
	&"hits": ["KILL", &"FeedKill"],
	&"headshots": ["HEADSHOTS", &"FeedHead"],
	&"void": ["RING OUT · VOID", &"FeedRingOut"],
	&"lava": ["RING OUT · LAVA", &"FeedRingOut"],
}
const FELL := {&"void": "FELL INTO THE VOID", &"lava": "FELL INTO THE LAVA"}

## The HUD's clock plate: the feed stays left of it (null: the whole width).
var clock_plate: Control
## Hidden while the F3 diagnostics cover the corner (MatchHud).
var covered := false
## The lines shown, oldest first: {row, born (msec), names: Array[Label], tag: Label}.
var lines: Array[Dictionary] = []
var _width := -1.0


func _init() -> void:
	name = "KillFeed"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 2)
	position = Vector2(EDGE, TOP)


## [tag text, label variation] for an elimination by `cause` with or without a credited attacker.
static func tag_of(cause: StringName, credited: bool) -> Array:
	if not credited and FELL.has(cause):
		return [FELL[cause], &"FeedRingOut"]
	return TAGS.get(cause, ["OUT", &"FeedKill"])


## One line for `victim` eliminated by `attacker` ("" uncredited) through `cause`.
func add(victim: String, attacker: String, cause: StringName) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", SEPARATION)
	var tag_spec := tag_of(cause, attacker != "")
	var tag := UIKit.label(str(tag_spec[0]), tag_spec[1])
	var names: Array[Label] = []
	if attacker != "":
		names.append(_name_label(attacker))
		row.add_child(names[0])
		row.add_child(tag)
		names.append(_name_label(victim))
		row.add_child(names[1])
	else:
		names.append(_name_label(victim))
		row.add_child(names[0])
		row.add_child(tag)
	add_child(row)
	lines.append({row = row, born = Time.get_ticks_msec(), names = names, tag = tag})
	while lines.size() > MAX_LINES:
		(lines.pop_front().row as Control).queue_free()
	_width = -1.0
	_fit()


func clear() -> void:
	for line in lines:
		(line.row as Control).queue_free()
	lines.clear()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	while not lines.is_empty() and now - int(lines[0].born) >= LIFE_MSEC:
		(lines.pop_front().row as Control).queue_free()
	for line in lines:
		var left := LIFE_MSEC - (now - int(line.born))
		(line.row as Control).modulate.a = clampf(float(left) / FADE_MSEC, 0.0, 1.0)
	_fit()
	visible = _width >= MIN_WIDTH and not covered and not lines.is_empty()


## The room left of the clock plate (px).
func room() -> float:
	var right := get_viewport_rect().size.x if is_inside_tree() else 1152.0
	if clock_plate != null and clock_plate.is_visible_in_tree():
		right = clock_plate.get_global_rect().position.x
	return right - GAP - EDGE


## Cuts names to the room (each name its share after the tag) and hides the feed when too narrow.
func _fit() -> void:
	var width := room()
	if is_equal_approx(width, _width):
		return
	_width = width
	visible = width >= MIN_WIDTH and not covered and not lines.is_empty()
	for line in lines:
		var names: Array = line.names
		var tag := line.tag as Label
		var spare := width - tag.get_minimum_size().x - SEPARATION * names.size()
		var share := maxf(24.0, spare / maxf(1.0, names.size()))
		for label: Label in names:
			# The text's own width (a Label set to trim reports almost none as its minimum).
			var font := label.get_theme_font(&"font")
			var natural := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x + 2.0
			var cut := natural > share
			label.clip_text = cut
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if cut else TextServer.OVERRUN_NO_TRIMMING
			label.custom_minimum_size.x = share if cut else 0.0
	size = Vector2(width, 0.0)


func _name_label(user: String) -> Label:
	var me := user == Session.local_user_id()
	var label := UIKit.label("YOU" if me else str(Session.roster.get(user, {}).get("name", "a player")), &"FeedYou" if me else &"FeedName")
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
