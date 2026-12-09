class_name SeedLibraryPanel
extends Control
## PBZ-141 (GAME.md §9.4, PROCEDURAL_GENERATION.md §12, GEN-03, UI-11; ART_DIRECTION.md §7): this
## profile's seed library (SeedLibrary; generation.md "Seed library"), opened from the main menu, the
## lobby and the in-game menu (App.open_seed_library):
##   - in a match, the arena being played with Copy Seed and Save Seed (ArenaSeedStrip);
##   - the saved arenas, favorites first and then the newest, each with its name and seed;
##   - Arena page: the selected entry's seed, arena facts (biome, layout, size, gravity, spawns),
##     generator version, original player count, saving date and how it reproduces for the
##     players here (exactly, or a new generation from the same seed: never claimed as a
##     reproduction); Rename, Favorite, Copy Seed and Delete (confirmed);
##   - Import page: pasted tokens (one per line, a name after each) or one typed seed, with the
##     player count a typed seed is generated for; what was added, the duplicates, the errors and
##     the notes are reported; PBZ-142: Paste from Clipboard imports the clipboard directly (a
##     controller cannot type), and the text box takes focus by click only, so the D-pad never
##     gets caught in it;
##   - Rotation page (the host, in the lobby): the match's map rotation (PBZ-092) built from
##     library entries and random maps (at most MatchOptions.MAX_SLOTS), reordered and applied at
##     once through MatchSetup, with a warning for each map that would not reproduce exactly;
##   - Copy All puts the whole library on the clipboard as text (SeedLibrary.export_text).
## Every operation saves at once and answers in the feedback line. The library is local and never
## replicated; the rotation is the host's match option (validated by MatchSetup like the lobby's
## other options). LB/RB switch pages; Escape/B or Back closes. The cursor is free while it is
## open (App.push_modal_panel); the match never pauses.

signal closed

enum Page { ARENA, IMPORT, ROTATION }

const PAGE_NAMES: PackedStringArray = ["Arena", "Import", "Rotation"]
const WINDOW_SIZE := Vector2(1040, 640)
const SCREEN_MARGIN := 24.0
const LIST_WIDTH := 360.0
const FEEDBACK_SECONDS := 5.0
## Player count a typed seed is generated for outside a match: the largest lobby, so a seed saved
## from the main menu fits every later roster without a new generation.
const DEFAULT_PLAYERS := GenDescriptor.MAX_PLAYERS

static var _current: SeedLibraryPanel

## The library shown (tests set their own before adding the panel; default: this profile's).
var library: SeedLibrary
var page := Page.ARENA
var strip: ArenaSeedStrip
var _window: Control
var _subtitle: Label
var _notice: Label
var _list: ItemList
var _empty: Label
var _tabs: Array[Button] = []
var _pages: Array[Control] = []
var _scroll: ScrollContainer
var _ids := PackedStringArray()
var _selected := ""
# Arena page
var _detail: VBoxContainer
var _name_edit: LineEdit
var _rename: Button
var _seed: Label
var _facts: Label
var _origin: Label
var _compat: Label
var _favorite: Button
var _copy: Button
var _delete: Button
var _nothing: Label
# Import page
var _import_text: TextEdit
var _players: OptionButton
var _import_button: Button
var _paste_button: Button
var _import_result: Label
# Rotation page
var _slots: Array[PackedByteArray] = []
var _rotation_title: Label
var _slot_list: ItemList
var _add_arena: Button
var _add_random: Button
var _up: Button
var _down: Button
var _remove: Button
var _clear: Button
var _warnings: Label
# Footer
var _copy_all: Button
var _feedback: Label
var _feedback_left := 0.0
var _holds_input := false


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


static func current() -> SeedLibraryPanel:
	return _current if is_open() else null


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
	var title := UIKit.title_block("Seed Library", " ")
	_subtitle = title.get_child(2) as Label
	box.add_child(title)
	strip = ArenaSeedStrip.new()
	strip.library = library
	strip.feedback.connect(show_feedback)  # answers in the footer's feedback line
	box.add_child(strip)
	_notice = UIKit.label("", &"DimLabel", true)
	_notice.add_theme_color_override(&"font_color", UIPalette.AWAY)
	box.add_child(_notice)
	var body := UIKit.hbox(UIKit.SPACING * 2)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(body)
	var left := UIKit.vbox(6)
	left.custom_minimum_size.x = LIST_WIDTH
	body.add_child(left)
	left.add_child(UIKit.label("SAVED ARENAS", &"SectionLabel"))
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.custom_minimum_size.y = 120
	_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.item_selected.connect(func(i: int) -> void: select(_ids[i]))
	left.add_child(_list)
	_empty = UIKit.label("No saved arenas yet. Save one from a round's overview or results, or import a seed.", &"DimLabel", true)
	left.add_child(_empty)
	var right := UIKit.vbox(UIKit.SPACING)
	UIKit.expand(right, true)
	body.add_child(right)
	var tab_row := UIKit.hbox(6)
	right.add_child(tab_row)
	var group := ButtonGroup.new()
	for p in PAGE_NAMES.size():
		var tab := UIKit.button(PAGE_NAMES[p], show_page.bind(p), &"select")
		tab.theme_type_variation = &"SideTab"
		tab.toggle_mode = true
		tab.button_group = group
		tab.custom_minimum_size.x = 120
		tab_row.add_child(tab)
		_tabs.append(tab)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_scroll)
	var pages := UIKit.vbox(0)
	UIKit.expand(pages)
	_scroll.add_child(pages)
	for builder: Callable in [_build_arena_page, _build_import_page, _build_rotation_page]:
		var p: Control = builder.call()
		pages.add_child(p)
		_pages.append(p)
	var footer := UIKit.hbox(UIKit.SPACING)
	_copy_all = UIKit.button("Copy All", copy_all)
	_copy_all.tooltip_text = "Copy every saved arena as text: one line per arena, its seed token and its name."
	footer.add_child(_copy_all)
	_feedback = UIKit.label("", &"FeedbackLabel")
	_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_feedback.clip_text = true
	_feedback.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UIKit.expand(_feedback)
	footer.add_child(_feedback)
	footer.add_child(UIKit.nav_hint("pages"))  # PBZ-142: controller only
	footer.add_child(UIKit.button("Back", close, &"back"))
	box.add_child(footer)
	library.changed.connect(refresh)
	Session.state_changed.connect(_on_session_state)
	Session.host_changed.connect(func(_u: String) -> void: show_page(page))  # Rotation follows the host role
	_load_slots()
	refresh()
	show_page(Page.ARENA)
	(_list if not _ids.is_empty() else _tabs[Page.IMPORT]).grab_focus.call_deferred()
	UIKit.reveal(self, box.get_children(), 0.04)


func _fit_window() -> void:
	var screen := get_viewport_rect().size
	_window.custom_minimum_size = Vector2(minf(WINDOW_SIZE.x, screen.x - 2.0 * SCREEN_MARGIN),
			minf(WINDOW_SIZE.y, screen.y - 2.0 * SCREEN_MARGIN))


func _build_arena_page() -> Control:
	var page_box := UIKit.vbox(10)
	_detail = UIKit.vbox(8)
	page_box.add_child(_detail)
	var name_row := UIKit.hbox(8)
	_name_edit = UIKit.line_edit("Name", SeedLibrary.MAX_LABEL)
	_name_edit.text_submitted.connect(func(_t: String) -> void: rename_selected())
	name_row.add_child(UIKit.expand(_name_edit))
	_rename = UIKit.button("Rename", rename_selected)
	name_row.add_child(_rename)
	_detail.add_child(name_row)
	_seed = UIKit.label("", &"HudValue")
	_detail.add_child(_seed)
	_facts = UIKit.label("", &"", true)
	_detail.add_child(_facts)
	_origin = UIKit.label("", &"DimLabel", true)
	_detail.add_child(_origin)
	_compat = UIKit.label("", &"", true)
	_detail.add_child(_compat)
	var actions := UIKit.hbox(8)
	_favorite = UIKit.button("Favorite", toggle_favorite, &"select")
	_favorite.toggle_mode = true
	_favorite.tooltip_text = "Favorites are listed first."
	actions.add_child(_favorite)
	_copy = UIKit.button("Copy Seed", copy_selected)
	_copy.tooltip_text = "Copy this arena's seed token: pasted into a seed library it reproduces this arena."
	actions.add_child(_copy)
	_delete = UIKit.button("Delete", delete_selected, &"back")
	actions.add_child(_delete)
	_detail.add_child(actions)
	_nothing = UIKit.label("Choose a saved arena on the left.", &"DimLabel", true)
	page_box.add_child(_nothing)
	return page_box


func _build_import_page() -> Control:
	var page_box := UIKit.vbox(10)
	page_box.add_child(UIKit.label("Paste seed tokens, one per line (a name may follow each token), or type a single seed: a seed code, a number or a phrase.", &"DimLabel", true))
	_import_text = TextEdit.new()
	_import_text.custom_minimum_size.y = 120
	_import_text.placeholder_text = "PBZ-… Sky bridge"
	_import_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_import_text.focus_mode = Control.FOCUS_CLICK  # PBZ-142: its arrows move the caret; never a D-pad trap
	page_box.add_child(_import_text)
	var row := UIKit.hbox(8)
	page_box.add_child(row)
	row.add_child(UIKit.label("A typed seed is generated for"))
	_players = OptionButton.new()
	for n in range(GenDescriptor.MIN_PLAYERS, GenDescriptor.MAX_PLAYERS + 1):
		_players.add_item("%d players" % n, n)
	var count := clampi(Session.roster.size(), GenDescriptor.MIN_PLAYERS, GenDescriptor.MAX_PLAYERS) if Session.is_in_session() else DEFAULT_PLAYERS
	_players.select(_players.get_item_index(count))
	_players.tooltip_text = "Tokens carry their own player count; only a typed seed needs one."
	row.add_child(_players)
	var actions := UIKit.hbox(8)
	actions.alignment = BoxContainer.ALIGNMENT_END
	page_box.add_child(actions)
	_paste_button = UIKit.button("Paste from Clipboard", paste_clipboard)
	_paste_button.tooltip_text = "Add the seeds on the clipboard to your library."
	actions.add_child(_paste_button)
	_import_button = UIKit.accent(UIKit.button("Add to Library", import_pasted, &"confirm"))
	actions.add_child(_import_button)
	_import_result = UIKit.label("", &"", true)
	page_box.add_child(_import_result)
	return page_box


func _build_rotation_page() -> Control:
	var page_box := UIKit.vbox(8)
	_rotation_title = UIKit.label("", &"SectionLabel")
	page_box.add_child(_rotation_title)
	page_box.add_child(UIKit.label("Every cycle plays these maps in order and starts again from the first. Random maps fill the gaps; without saved arenas the match plays random seeds.", &"DimLabel", true))
	_slot_list = ItemList.new()
	_slot_list.custom_minimum_size.y = 150
	_slot_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_slot_list.item_selected.connect(func(_i: int) -> void: _refresh_rotation())
	page_box.add_child(_slot_list)
	var add_row := UIKit.hbox(8)
	_add_arena = UIKit.button("Add Selected Arena", add_selected_to_rotation)
	add_row.add_child(_add_arena)
	_add_random = UIKit.button("Add Random Map", add_random_to_rotation)
	add_row.add_child(_add_random)
	page_box.add_child(add_row)
	var edit_row := UIKit.hbox(8)
	_up = UIKit.button("Move Up", move_slot.bind(-1))
	_down = UIKit.button("Move Down", move_slot.bind(1))
	_remove = UIKit.button("Remove", remove_slot)
	_clear = UIKit.button("Clear", clear_rotation, &"back")
	for b: Button in [_up, _down, _remove, _clear]:
		edit_row.add_child(b)
	page_box.add_child(edit_row)
	_warnings = UIKit.label("", &"", true)
	_warnings.add_theme_color_override(&"font_color", UIPalette.AWAY)
	page_box.add_child(_warnings)
	return page_box


func _process(delta: float) -> void:
	if _feedback_left > 0.0:
		_feedback_left -= delta
		if _feedback_left <= 0.0:
			_feedback.text = ""


func _input(event: InputEvent) -> void:
	if App.instance != null and App.instance.dialog_layer().get_child_count() > 0:
		return
	if event.is_action_pressed("ui_category_next") or event.is_action_pressed("ui_category_prev"):
		get_viewport().set_input_as_handled()
		var step := 1 if event.is_action_pressed("ui_category_next") else -1
		var shown := _shown_pages()
		show_page(shown[posmod(shown.find(page) + step, shown.size())])
	elif UIKit.menu_key(event, &"pause_menu") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		close()
	elif UIKit.scroll_at_edge(event, _scroll):  # PBZ-142: warnings and results below the last button
		get_viewport().set_input_as_handled()


func close() -> void:
	if is_queued_for_deletion():
		return
	closed.emit()
	queue_free()


## A new session state ends the context the panel was opened in (a match, a lobby): it closes.
func _on_session_state(_state: Session.State) -> void:
	close()


# --- Pages -------------------------------------------------------------------------------------

## The pages offered: Rotation only to the host in the lobby.
func _shown_pages() -> Array[int]:
	var out: Array[int] = [Page.ARENA, Page.IMPORT]
	if rotation_editable():
		out.append(Page.ROTATION)
	return out


func show_page(which: int) -> void:
	if not _shown_pages().has(which):
		which = Page.ARENA
	page = which as Page
	for p in _pages.size():
		_pages[p].visible = p == which
		_tabs[p].set_pressed_no_signal(p == which)
		_tabs[p].visible = _shown_pages().has(p)
	if which == Page.ROTATION:
		_refresh_rotation()
	UIKit.link_tabs(_tabs, _tabs[which], _pages[which])  # PBZ-142: the D-pad goes from the tab into its page


static func rotation_editable() -> bool:
	return Session.is_host and Session.state == Session.State.LOBBY


# --- Entries -------------------------------------------------------------------------------------

## Rebuilds the list (favorites first, then the newest) and the selected entry's page.
func refresh() -> void:
	_ids = library.ordered_ids()
	_list.clear()
	for id in _ids:
		var entry := library.find(id)
		var i := _list.add_item(entry_text(entry))
		_list.set_item_tooltip(i, "%s\n%s" % [str(entry.label), facts_text(entry)])
	if not _ids.has(_selected):
		_selected = _ids[0] if not _ids.is_empty() else ""
	if _selected != "":
		_list.select(_ids.find(_selected))
	_list.visible = not _ids.is_empty()
	_empty.visible = _ids.is_empty()
	_subtitle.text = "%d saved arena%s · favorites first · local to this profile" % [_ids.size(), "" if _ids.size() == 1 else "s"]
	var notes := PackedStringArray()
	if library.read_only:
		notes.append(library.read_only_text() if library.problem == "" else library.problem)
	elif library.problem != "":
		notes.append(library.problem)
	_notice.text = " ".join(notes)
	_notice.visible = not notes.is_empty()
	_copy_all.disabled = _ids.is_empty()
	_import_button.disabled = library.read_only
	_paste_button.disabled = library.read_only
	_refresh_detail()
	if page == Page.ROTATION:
		_refresh_rotation()


func select(id: String) -> void:
	_selected = id
	_refresh_detail()
	if page == Page.ROTATION:
		_refresh_rotation()


func selected_id() -> String:
	return _selected


func _refresh_detail() -> void:
	var entry := library.find(_selected)
	_detail.visible = not entry.is_empty()
	_nothing.visible = entry.is_empty()
	if entry.is_empty():
		return
	var d := SeedLibrary.descriptor_of(entry)
	if not _name_edit.has_focus():
		_name_edit.text = str(entry.label)
	_seed.text = "SEED %s" % (GenDescriptor.seed_text(d.seed_value) if d != null else "?")
	_facts.text = facts_text(entry)
	_origin.text = origin_text(entry)
	var info := compat_info(entry, roster_count())
	_compat.text = str(info[0])
	_compat.add_theme_color_override(&"font_color", UIPalette.READY if info[1] else UIPalette.AWAY)
	_favorite.set_pressed_no_signal(bool(entry.favorite))
	_favorite.text = "Favorite ★" if entry.favorite else "Favorite"
	for b: Button in [_rename, _favorite, _delete]:
		b.disabled = library.read_only
	_name_edit.editable = not library.read_only


## The players a saved arena is judged for: the session's roster, or none outside one.
static func roster_count() -> int:
	return Session.roster.size() if Session.is_in_session() else 0


## "★ Sky bridge · 5PEM-Z2NQ-1WS78" (list line).
static func entry_text(entry: Dictionary) -> String:
	var d := SeedLibrary.descriptor_of(entry)
	return "%s%s  ·  %s" % ["★ " if entry.get("favorite", false) else "", str(entry.get("label", "")),
		GenDescriptor.seed_text(d.seed_value) if d != null else "?"]


## "Saved arena · Grassland · Islands · 142 m · Low gravity · ×0.5 · 6 spawns".
static func facts_text(entry: Dictionary) -> String:
	var d := SeedLibrary.descriptor_of(entry)
	var meta: Dictionary = entry.get("meta", {})
	var parts := PackedStringArray(["Saved arena" if d != null and d.is_resolved() else "Seed (arena not built yet)"])
	if meta.has("biome"):
		parts.append(str(ArenaFacts.BIOME_NAMES.get(str(meta.biome), str(meta.biome).capitalize())))
	if meta.has("family"):
		parts.append(str(ArenaFacts.FAMILY_NAMES.get(str(meta.family), str(meta.family).capitalize())))
	if meta.has("size"):
		parts.append("%d m" % roundi(float(meta.size)))
	if meta.has("gravity"):
		var gravity := ArenaFacts.gravity_text(float(meta.gravity))
		parts.append("Normal gravity" if gravity == "Normal" else gravity.replace("Low", "Low gravity").replace("High", "High gravity"))
	if meta.has("spawns"):
		parts.append("%d spawns" % int(meta.spawns))
	return " · ".join(parts)


## "Generator version 1 (this version) · made for 4 players · saved 2026-12-09".
static func origin_text(entry: Dictionary) -> String:
	var d := SeedLibrary.descriptor_of(entry)
	if d == null:
		return "Unreadable seed."
	var version := "this version" if d.version == GenDescriptor.CURRENT_VERSION else "another version"
	var saved := int(entry.get("saved", 0))
	return "Generator version %d (%s) · made for %d players%s" % [d.version, version, d.players,
		" · saved %s" % Time.get_date_string_from_unix_time(saved) if saved > 0 else ""]


## [text, exact]: how the entry reproduces for `roster` players (0: outside a session, judged on
## the generator version and settings, and the saved layout's spawns).
static func compat_info(entry: Dictionary, roster: int) -> Array:
	var c := SeedLibrary.compat(entry, roster)
	var meta: Dictionary = entry.get("meta", {})
	if c == GenDescriptor.Compat.EXACT:
		if roster > 0:
			return ["Reproduces exactly for the %d players here." % roster, true]
		if meta.has("spawns"):
			return ["Reproduces exactly with up to %d players." % int(meta.spawns), true]
		return ["Reproduces exactly with this version of Painting Ball Z.", true]
	var who := "For the %d players here" % roster if roster > 0 else "Here"
	return ["%s: %s." % [who, GenDescriptor.COMPAT_TEXT[c]], false]


func rename_selected() -> void:
	if _selected == "":
		return
	var why := library.rename(_selected, _name_edit.text)
	show_feedback(why if why != "" else "Renamed to “%s”." % str(library.find(_selected).get("label", "")), why != "")
	_name_edit.text = str(library.find(_selected).get("label", _name_edit.text))


func toggle_favorite() -> void:
	var entry := library.find(_selected)
	if entry.is_empty():
		return
	var on := not bool(entry.favorite)
	var why := library.set_favorite(_selected, on)
	show_feedback(why if why != "" else ("Added to favorites." if on else "Removed from favorites."), why != "")
	refresh()


func copy_selected() -> void:
	var why := SeedLibrary.copy_to_clipboard(SeedLibrary.descriptor_of(library.find(_selected)))
	show_feedback(why if why != "" else "Seed copied. Paste it in a seed library to play this arena.", why != "")


func delete_selected() -> void:
	var entry := library.find(_selected)
	if entry.is_empty():
		return
	var id := _selected
	if App.instance != null:
		var choice := await ModalDialog.ask(App.instance.dialog_layer(), "Delete seed",
			"Delete “%s” from your seed library?\nThis cannot be undone." % str(entry.label), ["Delete", "Cancel"], "Cancel", self)
		if choice != "Delete" or not is_inside_tree():
			return
	var why := library.delete(id)
	show_feedback(why if why != "" else "Deleted “%s”." % str(entry.label), why != "")
	_list.grab_focus.call_deferred()


func copy_all() -> void:
	if _ids.is_empty():
		show_feedback("The seed library is empty.", true)
		return
	DisplayServer.clipboard_set(library.export_text(_ids))
	show_feedback("Copied %d saved arena%s as text." % [_ids.size(), "" if _ids.size() == 1 else "s"], false)


## PBZ-142: imports the clipboard's text as if pasted into the box.
func paste_clipboard() -> void:
	_import_text.text = DisplayServer.clipboard_get()
	import_pasted()


func import_pasted() -> void:
	var result := library.import_text(_import_text.text, _players.get_selected_id())
	var lines := PackedStringArray()
	var added: PackedStringArray = result.added
	if not added.is_empty():
		lines.append("Added %d arena%s." % [added.size(), "" if added.size() == 1 else "s"])
		_selected = added[0]
		_import_text.text = ""
	var duplicates: PackedStringArray = result.duplicates
	if not duplicates.is_empty():
		lines.append("Already saved: %s." % ", ".join(duplicates.slice(0, 5)) + (" and %d more" % (duplicates.size() - 5) if duplicates.size() > 5 else ""))
	lines.append_array(result.errors)
	lines.append_array(result.notes)
	_import_result.text = "\n".join(lines)
	var failed := added.is_empty()
	_import_result.add_theme_color_override(&"font_color", UIPalette.AWAY if failed else UIPalette.READY)
	show_feedback(lines[0] if not lines.is_empty() else "", failed)
	refresh()


func show_feedback(text: String, error: bool) -> void:
	_feedback.text = text
	_feedback.add_theme_color_override(&"font_color", UIPalette.AWAY if error else UIPalette.READY)
	_feedback_left = FEEDBACK_SECONDS if text != "" else 0.0
	if text != "":
		Audio.play_ui(&"error" if error else &"confirm")


func feedback_text() -> String:
	return _feedback.text


# --- Rotation (the host, in the lobby) -------------------------------------------------------------

func _load_slots() -> void:
	var o := MatchSetup.options
	_slots = o.slots.duplicate() if o.rotation == MatchOptions.Rotation.CUSTOM else ([] as Array[PackedByteArray])


func rotation_slots() -> Array[PackedByteArray]:
	return _slots


func _refresh_rotation() -> void:
	_rotation_title.text = "MAP ROTATION · %s" % MatchSetup.options.rotation_text().to_upper()
	var keep := _slot_list.get_selected_items()
	_slot_list.clear()
	for k in _slots.size():
		_slot_list.add_item("%d. %s" % [k + 1, slot_text(_slots[k])])
	if not keep.is_empty() and keep[0] < _slots.size():
		_slot_list.select(keep[0])
	var full := _slots.size() >= MatchOptions.MAX_SLOTS
	var at := _slot_at()
	_add_arena.disabled = full or _selected == ""
	_add_random.disabled = full
	_up.disabled = at <= 0
	_down.disabled = at < 0 or at >= _slots.size() - 1
	_remove.disabled = at < 0
	_clear.disabled = _slots.is_empty()
	var notes := rotation_warnings(_slots, Session.roster.size())
	if not _slots.is_empty() and MatchSetup.options.rotation == MatchOptions.Rotation.RANDOM:
		notes.insert(0, "Only random maps so far: the match plays random seeds until a saved arena is added.")
	_warnings.text = "\n".join(notes)
	_warnings.visible = not notes.is_empty()


func _slot_at() -> int:
	var items := _slot_list.get_selected_items()
	return items[0] if not items.is_empty() else -1


## "Random map", the library entry's name, or "Saved arena 5PEM-… (not in your library)".
func slot_text(slot: PackedByteArray) -> String:
	if slot.is_empty():
		return "Random map"
	var d := GenDescriptor.from_bytes(slot)
	if d == null:
		return "Unreadable seed"
	var k := library.index_of_token(d.to_token())
	if k >= 0:
		return str(library.entries[k].label)
	return "Saved arena %s (not in your library)" % GenDescriptor.seed_text(d.seed_value)


## One line per map that would not reproduce exactly for `roster` players.
func rotation_warnings(slots: Array[PackedByteArray], roster: int) -> PackedStringArray:
	var out := PackedStringArray()
	for k in slots.size():
		if slots[k].is_empty():
			continue
		var d := GenDescriptor.from_bytes(slots[k])
		if d == null:
			continue
		var at := library.index_of_token(d.to_token())
		var c := SeedLibrary.compat(library.entries[at], roster) if at >= 0 else d.compatibility(roster)
		if c != GenDescriptor.Compat.EXACT:
			out.append("Map %d, “%s”: %s." % [k + 1, slot_text(slots[k]), GenDescriptor.COMPAT_TEXT[c]])
	return out


func add_selected_to_rotation() -> void:
	var d := SeedLibrary.descriptor_of(library.find(_selected))
	if d == null:
		show_feedback("Choose a saved arena on the left first.", true)
		return
	var next := _slots.duplicate()
	next.append(d.to_bytes())
	_apply_rotation(next, next.size() - 1)


func add_random_to_rotation() -> void:
	var next := _slots.duplicate()
	next.append(PackedByteArray())
	_apply_rotation(next, next.size() - 1)


func move_slot(step: int) -> void:
	var at := _slot_at()
	var to := at + step
	if at < 0 or to < 0 or to >= _slots.size():
		return
	var next := _slots.duplicate()
	var moved: PackedByteArray = next[at]
	next[at] = next[to]
	next[to] = moved
	_apply_rotation(next, to)


func remove_slot() -> void:
	var at := _slot_at()
	if at < 0:
		return
	var next := _slots.duplicate()
	next.remove_at(at)
	_apply_rotation(next, mini(at, next.size() - 1))


func clear_rotation() -> void:
	_apply_rotation([] as Array[PackedByteArray], -1)


## Applies the edited list as the match's rotation through MatchSetup (the host's validation).
## The list is kept as edited, random maps included, even while it holds no saved arena yet.
func _apply_rotation(next: Array[PackedByteArray], select_at: int) -> void:
	if not rotation_editable():
		show_feedback("Only the host can change the map rotation, in the lobby.", true)
		return
	var o := MatchSetup.options.duplicate_options()
	var why := o.set_rotation(next)
	if why == "":
		why = MatchSetup.host_set_options(o)
	if why != "":
		show_feedback(why, true)
		return
	_slots = next
	_refresh_rotation()
	if select_at >= 0 and select_at < _slots.size():
		_slot_list.select(select_at)
		_refresh_rotation()
	show_feedback("Map rotation: %s." % MatchSetup.options.rotation_text(), false)
