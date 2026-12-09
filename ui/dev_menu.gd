class_name DevMenu
extends Control
## F5 developer menu (PBZ-153; TESTING.md DEV-02; testing_diagnostics.md "Developer menu (F5) and
## inspection (F4)"): every development action in one window, by section (DevTools.entries()).
## Opened and closed by F5 (Escape and the controller's back button close it too) only while
## developer tools are enabled. Each entry is a button with what it does, greyed with the reason
## while unavailable (re-checked REFRESH_SEC); disruptive entries ask first. Shared actions are sent
## to the host (DevControl), which checks, runs and announces them; their answer shows in the status
## line. The cursor is free and gameplay input paused for this PC while it is open (an overlay panel
## like the shop); the match itself never pauses.

const WINDOW_SIZE := Vector2(820, 620)
const SCREEN_MARGIN := 24.0
const REFRESH_SEC := 0.25

static var _current: DevMenu

var tools: DevTools
## The last result shown in the status line (tests).
var status := ""
var _window: Control
var _list: VBoxContainer
var _status: Label
var _host_line: Label
var _buttons: Dictionary = {}  # entry id -> Button
var _reasons: Dictionary = {}  # entry id -> Label (help or the reason it is unavailable)
var _entries: Array[Dictionary] = []
var _timer := 0.0
var _holds_input := false


func _init(dev_tools: DevTools = null) -> void:
	tools = dev_tools


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


static func current() -> DevMenu:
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
	UIKit.scrim(self, UIKit.SCRIM_MENU)
	var box := UIKit.centered_panel(self, Vector2.ZERO, UIKit.SPACING)
	_window = box.get_parent()
	_fit_window()
	get_viewport().size_changed.connect(_fit_window)
	box.add_child(UIKit.title_block("Developer Menu", "Development build only · %s or Escape closes · shared actions are checked by the host and announced to everyone" % OS.get_keycode_string(DevTools.MENU_KEY)))
	_host_line = UIKit.label("", &"DimLabel", true)
	box.add_child(_host_line)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list = UIKit.vbox(6)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_status = UIKit.label("", &"", true)
	box.add_child(_status)
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Close", close, &"back"))
	box.add_child(row)
	DevControl.answered.connect(_on_answered)
	_build()
	_refresh()
	var first := UIKit.first_focus(_list)
	if first != null:
		first.grab_focus.call_deferred()


func _build() -> void:
	_entries = tools.entries() if tools != null else []
	var section := ""
	for entry in _entries:
		if entry.section != section:
			section = entry.section
			var heading := UIKit.label(section, &"DimLabel")
			heading.add_theme_font_size_override("font_size", 15)
			_list.add_child(heading)
		var line := UIKit.hbox(UIKit.SPACING)
		var button := UIKit.button(entry.label, activate.bind(entry.id))
		button.custom_minimum_size.x = 300
		line.add_child(button)
		var note := UIKit.label(entry.help, &"DimLabel", true)
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(note)
		_list.add_child(line)
		_buttons[entry.id] = button
		_reasons[entry.id] = note
	if not _entries.any(func(e: Dictionary) -> bool: return e.section == DevTools.SHARED_SECTION):
		_list.add_child(UIKit.label("No shared actions are registered in this build yet.", &"DimLabel", true))


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = REFRESH_SEC
	_refresh()


func _refresh() -> void:
	_host_line.text = "Shared actions: %s" % DevControl.describe()
	for entry in _entries:
		var reason := str((entry.reason as Callable).call())
		var button: Button = _buttons[entry.id]
		button.disabled = reason != ""
		(_reasons[entry.id] as Label).text = entry.help if reason == "" else "Unavailable: %s" % reason


## Runs entry `id` as its button does (asking first when it is disruptive, unless `confirmed`).
## Returns what the status line shows, or why it did not run. An entry returning "" leaves the
## status to what it already showed (a host answering its own shared request at once).
func activate(id: String, confirmed := false) -> String:
	var found: Array = _entries.filter(func(e: Dictionary) -> bool: return e.id == id)
	if found.is_empty():
		return _show("Unknown entry.")
	var entry: Dictionary = found[0]
	var reason := str((entry.reason as Callable).call())
	if reason != "":
		return _show("Unavailable: %s" % reason)
	if entry.confirm != "" and not confirmed:
		_ask(entry)
		return _show("Waiting for confirmation…")
	AppLog.info("dev", "DEV menu: %s." % id)
	var result := str((entry.run as Callable).call())
	return _show(result) if result != "" else status


func _ask(entry: Dictionary) -> void:
	var parent: Node = App.instance.dialog_layer() if App.instance != null else self
	var choice: String = await ModalDialog.ask(parent, entry.label, str(entry.confirm), [entry.label, "Cancel"], "Cancel", self, "Cancel")
	if choice == entry.label and is_inside_tree():
		activate(entry.id, true)
	elif is_inside_tree():
		_show("Cancelled.")


func _show(text: String) -> String:
	status = text
	if _status != null:
		_status.text = text
	return text


func _on_answered(id: String, result: String) -> void:
	_show("%s: %s" % [DevControl.label_of(id), "done (announced to everyone)." if result == "" else result])


func _fit_window() -> void:
	var screen := get_viewport_rect().size
	_window.custom_minimum_size = Vector2(minf(WINDOW_SIZE.x, screen.x - 2.0 * SCREEN_MARGIN),
			minf(WINDOW_SIZE.y, screen.y - 2.0 * SCREEN_MARGIN))


func _input(event: InputEvent) -> void:
	if App.instance != null and App.instance.dialog_layer().get_child_count() > 0:
		return
	var key := event as InputEventKey
	if (key != null and key.pressed and not key.echo and key.keycode == DevTools.MENU_KEY) or UIKit.menu_key(event, &"pause_menu") \
			or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		close()


func close() -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	if App.instance != null:
		App.instance.refresh_input.call_deferred()
