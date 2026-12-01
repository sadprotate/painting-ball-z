extends Control
## Join Game: join by lobby code, or pick a public lobby from the browser.
## Shown while Session.state == DISCOVERY. Ping is not measurable before joining (shown "n/a").

var _code: LineEdit
var _code_message: Label
var _tree: Tree
var _status: Label
var _refresh: Button
var _cancel_search: Button
var _join_selected: Button
var _lobbies: Array[Dictionary] = []
var _searching := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := UIKit.centered_panel(self, Vector2(900, 560), 10)
	box.add_child(UIKit.label("Join Game", &"HeaderLabel"))
	var code_row := UIKit.hbox()
	code_row.add_child(UIKit.label("Lobby code"))
	_code = UIKit.line_edit("e.g. 7K2QP9", 12)
	_code.text_submitted.connect(func(_t: String) -> void: _join_code())
	code_row.add_child(_code)
	code_row.add_child(UIKit.button("Join by Code", _join_code, &"confirm"))
	box.add_child(code_row)
	_code_message = UIKit.label("Works for public and private lobbies.", &"DimLabel", true)
	box.add_child(_code_message)
	box.add_child(UIKit.spacer(4))
	var list_row := UIKit.hbox()
	list_row.add_child(UIKit.expand(UIKit.label("Public lobbies")))
	_refresh = UIKit.button("Refresh", _search)
	_cancel_search = UIKit.button("Cancel Search", func() -> void: Session.cancel_search(), &"back")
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
		_tree.set_column_custom_minimum_width(i, [220, 160, 90, 110, 200, 60][i])
	_tree.item_selected.connect(_update_join_button)
	_tree.item_activated.connect(_join_selected_lobby)
	box.add_child(UIKit.expand(_tree, true))
	_status = UIKit.label("", &"DimLabel", true)
	box.add_child(_status)
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Back", func() -> void: Session.close_browser(), &"back"))
	_join_selected = UIKit.button("Join Selected", _join_selected_lobby, &"confirm")
	row.add_child(_join_selected)
	box.add_child(row)
	_update_join_button()
	_code.grab_focus.call_deferred()
	_search()


func _join_code() -> void:
	var error := Session.join_by_code(_code.text)
	if error != "":
		_code_message.text = error
		Audio.play_ui(&"error")


func _search() -> void:
	if _searching:
		return
	_searching = true
	_set_search_ui()
	_status.text = "Searching for public lobbies..."
	var result := await Session.search_lobbies()
	if not is_inside_tree():
		return
	_searching = false
	_set_search_ui()
	if result.get("cancelled", false):
		_status.text = "Search cancelled."
		return
	if not result.ok:
		_status.text = "Search failed: %s" % result.error
		Audio.play_ui(&"error")
		return
	_lobbies = result.lobbies
	_fill_tree()
	_status.text = "No public lobbies found. Refresh, or join a private lobby by code." if _lobbies.is_empty() \
			else "%d public lobbies. Ping is measured after joining." % _lobbies.size()


func _set_search_ui() -> void:
	_refresh.disabled = _searching
	_cancel_search.visible = _searching


func _fill_tree() -> void:
	_tree.clear()
	var root := _tree.create_item()
	for i in _lobbies.size():
		var lobby := _lobbies[i]
		var item := _tree.create_item(root)
		var full := int(lobby.members) >= int(lobby.capacity)
		var problem := Session.compatibility_problem(lobby)
		item.set_text(0, str(lobby.name))
		item.set_text(1, str(lobby.host_name))
		item.set_text(2, "%d/%d%s" % [lobby.members, lobby.capacity, " full" if full else ""])
		item.set_text(3, "Waiting" if lobby.status == "waiting" else "In match")
		item.set_text(4, "Compatible" if problem == "" else "Incompatible (%s)" % lobby.app_version)
		item.set_text(5, "n/a")
		item.set_metadata(0, i)
	_update_join_button()


func _selected_lobby() -> Dictionary:
	var item := _tree.get_selected()
	return _lobbies[int(item.get_metadata(0))] if item else {}


func _update_join_button() -> void:
	var lobby := _selected_lobby()
	_join_selected.disabled = lobby.is_empty()


func _join_selected_lobby() -> void:
	var lobby := _selected_lobby()
	if lobby.is_empty():
		return
	Session.join_lobby(lobby)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_menu"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		Session.close_browser()
