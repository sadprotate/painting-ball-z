class_name EndlessConfigPanel
extends Control
## PBZ-141 (GAME.md §3 "Endless", §9.4, §17; SES-09, SES-10; ART_DIRECTION.md §7): the host's endless
## arena configuration, opened by Endless Arena on the final results or in the player panel
## (App.open_endless_config) and by New Endless Arena during endless play:
##   - what endless play is: no timer, upgrades and money frozen, the finalized results kept, until
##     the host returns everyone to the lobby;
##   - during endless play, the arena being played with Copy Seed and Save Seed (ArenaSeedStrip);
##   - the arena's source: a random seed (the default), an arena from this profile's seed library
##     (favorites first, with how it reproduces for the players here), or a typed or pasted seed
##     (a token is that exact arena; a bare seed uses this version's settings for the roster);
##   - what will load, then Start Endless Arena (MatchPhases.host_endless, at the cycle results) or
##     Load New Arena (host_endless_arena, while ENDLESS is played).
## A saved or typed arena follows the saved-arena rules (generation.md "Rotations"): a new
## generation from the same seed is announced as not a reproduction. The host validates the choice;
## the panel closes as soon as it no longer applies (a phase change, a host change). The cursor is
## free while it is open; the match never pauses.

signal closed

enum Source { RANDOM, LIBRARY, ENTERED }

const SOURCE_NAMES: PackedStringArray = ["Random Seed", "From Seed Library", "Enter a Seed"]
const WINDOW_SIZE := Vector2(860, 600)
const SCREEN_MARGIN := 24.0

static var _current: EndlessConfigPanel

## The library offered (tests set their own before adding the panel; default: this profile's).
var library: SeedLibrary
var source := Source.RANDOM
var strip: ArenaSeedStrip
var _window: Control
var _intro: Label
var _tabs: Array[Button] = []
var _pages: Array[Control] = []
var _list: ItemList
var _empty: Label
var _ids := PackedStringArray()
var _entry_compat: Label
var _seed_edit: LineEdit
var _summary: Label
var _go: Button
var _status: Label
var _holds_input := false


## True while the host may choose an endless arena: at the current cycle's results (to start it) or
## while an endless arena is being played (to load a new one).
static func wanted() -> bool:
	if not Session.is_host or Session.state != Session.State.ACTIVE:
		return false
	if MatchPhases.machine.endless:
		return MatchPhases.phase() == PhaseMachine.Phase.ENDLESS
	return MatchPhases.phase() == PhaseMachine.Phase.CYCLE_RESULTS and CycleResults.is_current()


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


static func current() -> EndlessConfigPanel:
	return _current if is_open() else null


## True when the choice starts endless play (at the cycle results), false when it replaces the
## endless arena being played.
static func starting() -> bool:
	return not MatchPhases.machine.endless


func _enter_tree() -> void:
	_current = self
	if App.instance and not _holds_input:
		_holds_input = true
		App.instance.push_modal_panel()


func _exit_tree() -> void:
	if _holds_input and App.instance:
		App.instance.pop_modal_panel()
	_holds_input = false
	if _current == self:
		_current = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if library == null:
		library = SeedLibrary.shared()
	UIKit.scrim(self)
	var box := UIKit.centered_panel(self, Vector2.ZERO, UIKit.SPACING)
	_window = box.get_parent()
	_fit_window()
	get_viewport().size_changed.connect(_fit_window)
	var title := UIKit.title_block("Endless Arena" if starting() else "New Endless Arena",
		"No timer · upgrades and money stay frozen · the finalized results are kept · it lasts until the host returns everyone to the lobby.")
	box.add_child(title)
	strip = ArenaSeedStrip.new()
	strip.library = library
	strip.feedback.connect(func(text: String, error: bool) -> void: _report(text, error))
	box.add_child(strip)
	var tab_row := UIKit.hbox(6)
	box.add_child(tab_row)
	var group := ButtonGroup.new()
	for s in SOURCE_NAMES.size():
		var tab := UIKit.button(SOURCE_NAMES[s], choose.bind(s), &"select")
		tab.theme_type_variation = &"SideTab"
		tab.toggle_mode = true
		tab.button_group = group
		tab.custom_minimum_size.x = 190
		tab_row.add_child(tab)
		_tabs.append(tab)
	var pages := UIKit.vbox(0)
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(pages)
	# Random seed.
	var random_page := UIKit.vbox(8)
	random_page.add_child(UIKit.label("A new arena from a random seed, generated for the %d players here. Copy or save it from its overview if you like it." % Session.roster.size(), &"DimLabel", true))
	pages.add_child(random_page)
	_pages.append(random_page)
	# From the seed library.
	var library_page := UIKit.vbox(8)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.custom_minimum_size.y = 140
	_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.item_selected.connect(func(_i: int) -> void: _refresh())
	library_page.add_child(_list)
	_empty = UIKit.label("Your seed library is empty. Save arenas from their overview or results, or import seeds in the seed library.", &"DimLabel", true)
	library_page.add_child(_empty)
	_entry_compat = UIKit.label("", &"", true)
	library_page.add_child(_entry_compat)
	pages.add_child(library_page)
	_pages.append(library_page)
	# A typed or pasted seed.
	var seed_page := UIKit.vbox(8)
	seed_page.add_child(UIKit.label("Paste a seed token (that exact arena) or type a seed: a seed code, a number or a phrase.", &"DimLabel", true))
	_seed_edit = UIKit.line_edit("PBZ-… or a seed", GenDescriptor.MAX_TOKEN_LENGTH + SeedLibrary.MAX_LABEL + 1)
	_seed_edit.text_changed.connect(func(_t: String) -> void: _refresh())
	_seed_edit.text_submitted.connect(func(_t: String) -> void: go())
	seed_page.add_child(_seed_edit)
	pages.add_child(seed_page)
	_pages.append(seed_page)
	box.add_child(PaintStripe.new())
	_summary = UIKit.label("", &"HudValue", true)
	box.add_child(_summary)
	var footer := UIKit.hbox(UIKit.SPACING)
	_status = UIKit.label("", &"FeedbackLabel")
	_status.clip_text = true
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UIKit.expand(_status)
	footer.add_child(_status)
	footer.add_child(UIKit.nav_hint("source"))  # PBZ-142: controller only
	footer.add_child(UIKit.button("Cancel", close, &"back"))
	_go = UIKit.accent(UIKit.button("Start Endless Arena" if starting() else "Load New Arena", go, &"confirm"))
	_go.custom_minimum_size.x = 220
	footer.add_child(_go)
	box.add_child(footer)
	library.changed.connect(_fill_library)
	_fill_library()
	choose(Source.RANDOM)
	_go.grab_focus.call_deferred()
	UIKit.reveal(self, box.get_children(), 0.04)


func _fit_window() -> void:
	var screen := get_viewport_rect().size
	_window.custom_minimum_size = Vector2(minf(WINDOW_SIZE.x, screen.x - 2.0 * SCREEN_MARGIN),
			minf(WINDOW_SIZE.y, screen.y - 2.0 * SCREEN_MARGIN))


func _process(_delta: float) -> void:
	if not wanted():
		close()


func _input(event: InputEvent) -> void:
	if App.instance != null and App.instance.dialog_layer().get_child_count() > 0:
		return
	if event.is_action_pressed("ui_category_next") or event.is_action_pressed("ui_category_prev"):
		get_viewport().set_input_as_handled()
		choose(posmod(source + (1 if event.is_action_pressed("ui_category_next") else -1), SOURCE_NAMES.size()))
	elif UIKit.menu_key(event, &"pause_menu") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		close()


func close() -> void:
	if is_queued_for_deletion():
		return
	closed.emit()
	queue_free()


func choose(which: int) -> void:
	source = which as Source
	for s in _pages.size():
		_pages[s].visible = s == which
		_tabs[s].set_pressed_no_signal(s == which)
	_refresh()


func _fill_library() -> void:
	var keep := selected_id()
	_ids = library.ordered_ids()
	_list.clear()
	for id in _ids:
		var entry := library.find(id)
		var i := _list.add_item(SeedLibraryPanel.entry_text(entry))
		_list.set_item_tooltip(i, SeedLibraryPanel.facts_text(entry))
	if not _ids.is_empty():
		_list.select(maxi(_ids.find(keep), 0))
	_list.visible = not _ids.is_empty()
	_empty.visible = _ids.is_empty()
	_refresh()


func selected_id() -> String:
	if _list == null:
		return ""
	var items := _list.get_selected_items()
	return _ids[items[0]] if not items.is_empty() and items[0] < _ids.size() else ""


## The choice as {descriptor (null: a random seed), text (what will load), ok}.
func choice() -> Dictionary:
	var players := Session.roster.size()
	match source:
		Source.LIBRARY:
			var entry := library.find(selected_id())
			if entry.is_empty():
				return {descriptor = null, text = "Choose an arena from your seed library.", ok = false}
			var saved := SeedLibrary.descriptor_of(entry)
			var info := SeedLibraryPanel.compat_info(entry, players)
			return {descriptor = saved, ok = true,
				text = "“%s” (seed %s). %s" % [str(entry.label), GenDescriptor.seed_text(saved.seed_value), info[0]]}
		Source.ENTERED:
			var text := _seed_edit.text.strip_edges()
			if text == "":
				return {descriptor = null, text = "Type or paste a seed.", ok = false}
			var items := SeedLibrary.parse_import(text, players)
			if items.size() != 1:
				return {descriptor = null, text = "Enter a single seed.", ok = false}
			var item: Dictionary = items[0]
			if item.has("error"):
				return {descriptor = null, text = str(item.error).replace("Line 1: ", ""), ok = false}
			var d: GenDescriptor = item.descriptor
			if bool(item.exact):
				var c := d.compatibility(players)
				var how := "Reproduces exactly." if c == GenDescriptor.Compat.EXACT else _sentence(GenDescriptor.COMPAT_TEXT[c])
				return {descriptor = d, ok = true, text = "Seed %s from its token. %s" % [GenDescriptor.seed_text(d.seed_value), how]}
			return {descriptor = d, ok = true, text = "Seed %s. %s" % [GenDescriptor.seed_text(d.seed_value), str(item.note)]}
	return {descriptor = null, ok = true, text = "A random seed for the %d players here." % players}


func _refresh() -> void:
	if _summary == null:
		return
	var c := choice()
	_summary.text = str(c.text)
	_summary.add_theme_color_override(&"font_color", UIPalette.TEXT if c.ok else UIPalette.AWAY)
	_go.disabled = not c.ok
	var entry := library.find(selected_id())
	_entry_compat.visible = source == Source.LIBRARY and not entry.is_empty()
	if _entry_compat.visible:
		_entry_compat.text = "%s\n%s" % [SeedLibraryPanel.facts_text(entry), SeedLibraryPanel.origin_text(entry)]


## Starts the endless arena (or loads a new one) with the chosen arena; the host validates it.
func go() -> void:
	var c := choice()
	if not c.ok:
		_report(str(c.text), true)
		return
	var d: GenDescriptor = c.descriptor
	var why := MatchPhases.host_endless(d) if starting() else MatchPhases.host_endless_arena(d)
	if why != "":
		_report(why, true)
		return
	Audio.play_ui(&"confirm")
	close()


## "Made by another generator version: …." from a COMPAT_TEXT phrase.
static func _sentence(phrase: String) -> String:
	return phrase.left(1).to_upper() + phrase.substr(1) + "."


func _report(text: String, error: bool) -> void:
	if not is_inside_tree():
		return
	_status.text = text
	_status.add_theme_color_override(&"font_color", UIPalette.AWAY if error else UIPalette.READY)
	Audio.play_ui(&"error" if error else &"confirm")


func status_text() -> String:
	return _status.text
