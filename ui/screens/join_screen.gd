extends Control
## Join Game: join by lobby code, or pick a public lobby from the browser.
## Shown while Session.state == DISCOVERY. Ping is not measurable before joining (shown "n/a").
##
## Searching: one search starts automatically on entry, then the list refreshes itself every
## online/browser_refresh_sec (default 5 s) counted from the END of the previous search, so
## searches never overlap and stay well under EOS rate limits (at most ~12 per minute). Failures
## double the interval up to BROWSER_MAX_REFRESH_SEC. Refresh searches now; Cancel Search stops
## the current search and pauses automatic refresh until Refresh is pressed.
## PBZ-126: Painting Ball Z panel with a painted title; the two join actions are accented.

const BROWSER_MAX_REFRESH_SEC := 30.0

## Counters for tests and diagnostics.
var searches_started := 0
var searches_completed := 0
var max_in_flight := 0

var _code: LineEdit
var _code_message: Label
var _tree: Tree
var _status: Label
var _refresh: Button
var _cancel_search: Button
var _join_selected: Button
var _lobbies: Array[Dictionary] = []
var _searching := false
var _auto_paused := false
var _interval := 5.0
var _auto_timer: Timer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_interval = float(Product.online("browser_refresh_sec", 5.0))
	var box := UIKit.centered_panel(self, Vector2(900, 560), 10)
	box.add_child(UIKit.title_block("Join Game", "Enter a lobby code from a friend, or pick a public lobby."))
	var code_row := UIKit.hbox()
	code_row.add_child(UIKit.label("Lobby code"))
	_code = UIKit.line_edit("e.g. 7K2QP9", 12)
	_code.secret = true  # streamer safety: typed or pasted codes stay masked until shown
	_code.secret_character = LobbyCodeField.MASK_CHAR
	_code.text_submitted.connect(func(_t: String) -> void: _join_code())
	code_row.add_child(_code)
	var show_code := UIKit.button("Show Code")
	show_code.pressed.connect(func() -> void:
		_code.secret = not _code.secret
		show_code.text = "Show Code" if _code.secret else "Hide Code")
	code_row.add_child(show_code)
	code_row.add_child(UIKit.accent(UIKit.button("Join by Code", _join_code, &"confirm")))
	box.add_child(code_row)
	_code_message = UIKit.label("Works for public and private lobbies.", &"DimLabel", true)
	box.add_child(_code_message)
	box.add_child(UIKit.spacer(4))
	var list_row := UIKit.hbox()
	list_row.add_child(UIKit.expand(UIKit.label("Public lobbies", &"SectionLabel")))
	_refresh = UIKit.button("Refresh", _manual_refresh)
	_cancel_search = UIKit.button("Cancel Search", _cancel, &"back")
	list_row.add_child(_refresh)
	list_row.add_child(_cancel_search)
	box.add_child(list_row)
	_tree = Tree.new()
	_tree.columns = 6
	_tree.column_titles_visible = true
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	for i in 6:
		_tree.set_column_title(i, ["Lobby", "Host", "Players", "Status", "Version", "Ping"][i])
		_tree.set_column_expand(i, i < 2)
		_tree.set_column_custom_minimum_width(i, [220, 160, 90, 170, 200, 60][i])
	_tree.item_selected.connect(_update_join_button)
	_tree.item_activated.connect(_join_selected_lobby)
	box.add_child(UIKit.expand(_tree, true))
	_status = UIKit.label("", &"DimLabel", true)
	box.add_child(_status)
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Back", func() -> void: Session.close_browser(), &"back"))
	_join_selected = UIKit.accent(UIKit.button("Join Selected", _join_selected_lobby, &"confirm"))
	row.add_child(_join_selected)
	box.add_child(row)
	UIKit.reveal(self, box.get_children())
	_auto_timer = Timer.new()
	_auto_timer.one_shot = true
	_auto_timer.timeout.connect(func() -> void: _search(false))
	add_child(_auto_timer)
	_update_join_button()
	_set_search_ui()
	_code.grab_focus.call_deferred()
	_search(true)


func _join_code() -> void:
	var error := Session.join_by_code(_code.text)
	if error != "":
		_code_message.text = error
		Audio.play_ui(&"error")


func _manual_refresh() -> void:
	_auto_paused = false
	_auto_timer.stop()
	_search(true)


func _cancel() -> void:
	_auto_paused = true
	_auto_timer.stop()
	Session.cancel_search()


func _search(manual: bool) -> void:
	if _searching or Session.state != Session.State.DISCOVERY:
		return
	_searching = true
	searches_started += 1
	max_in_flight = maxi(max_in_flight, searches_started - searches_completed)
	_set_search_ui()
	if manual or _lobbies.is_empty():
		_status.text = "Searching for public lobbies..."
	var result := await Session.search_lobbies()
	if not is_inside_tree():
		return
	_searching = false
	searches_completed += 1
	_set_search_ui()
	if result.get("cancelled", false):
		_status.text = "Search cancelled. Press Refresh to search again."
		return
	if not result.ok:
		_interval = minf(_interval * 2.0, BROWSER_MAX_REFRESH_SEC)
		_status.text = "Search failed: %s Retrying in %d s." % [result.error, int(_interval)]
		if manual:
			Audio.play_ui(&"error")
	else:
		_interval = float(Product.online("browser_refresh_sec", 5.0))
		var selected_id := str(_selected_lobby().get("id", ""))
		_lobbies = result.lobbies
		_fill_tree(selected_id)
		# EOS lists a new lobby about 5-15 s after creation (measured), so say that the list keeps looking.
		var summary := "No public lobbies found yet. A new lobby can take up to 15 s to appear; this list " \
				+ "refreshes itself. Private lobbies are joined by code." if _lobbies.is_empty() \
				else "%d public lobbies. Ping is measured after joining." % _lobbies.size()
		_status.text = "%s Updated %s; refreshes every %d s." % [summary, Time.get_time_string_from_system(), int(_interval)]
	if not _auto_paused:
		_auto_timer.start(_interval)


func _set_search_ui() -> void:
	_refresh.disabled = _searching
	_cancel_search.visible = _searching


## Rebuilds the list, keeping the previously selected lobby selected when it still exists.
func _fill_tree(selected_id: String) -> void:
	_tree.clear()
	var root := _tree.create_item()
	for i in _lobbies.size():
		var lobby := _lobbies[i]
		var item := _tree.create_item(root)
		# Reserved places (players reconnecting) count as taken (recovery.md "Late joining").
		var taken := maxi(int(lobby.members), int(lobby.get("players", 0)) + int(lobby.get("reserved", 0)))
		var full := taken >= int(lobby.capacity)
		var problem := Session.compatibility_problem(lobby)
		item.set_text(0, str(lobby.name))
		item.set_text(1, str(lobby.host_name))
		item.set_text(2, "%d/%d%s" % [taken, lobby.capacity, " full" if full else ""])
		item.set_text(3, "Waiting" if lobby.status == "waiting" else
			("In progress (joinable)" if lobby.get("late_join", false) else "In progress"))
		item.set_text(4, "Compatible" if problem == "" else "Incompatible (%s)" % lobby.app_version)
		item.set_text(5, "n/a")
		item.set_metadata(0, i)
		if str(lobby.id) == selected_id:
			item.select(0)
	_update_join_button()


func _selected_lobby() -> Dictionary:
	var item := _tree.get_selected() if _tree else null
	if item == null or int(item.get_metadata(0)) >= _lobbies.size():
		return {}
	return _lobbies[int(item.get_metadata(0))]


func _update_join_button() -> void:
	_join_selected.disabled = _selected_lobby().is_empty()


func _join_selected_lobby() -> void:
	var lobby := _selected_lobby()
	if lobby.is_empty():
		return
	_auto_timer.stop()
	Session.join_lobby(lobby)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu") or event.is_action_pressed("ui_cancel"):  # Escape or B
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		Session.close_browser()
