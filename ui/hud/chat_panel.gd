class_name ChatPanel
extends Control
## Global in-match text chat (docs/features/communication.md "Text chat"). Reusable HUD widget:
## recent messages fade when chat is inactive; Enter (chat_open) opens the input and reveals the
## scrollable history; Enter sends; Escape closes without sending (and never opens the escape
## menu). Messages are plain text (no BBCode); the host sanitizes and rate-limits them (Session).
## While the input has focus App.gameplay_input_allowed() is false, so the character, camera,
## interactions and push-to-talk ignore the keyboard. Disabled by communication/text_chat_enabled.

signal opened_changed(is_open: bool)

const VISIBLE_SECONDS := 10.0
const FADE_SECONDS := 2.0
const PANEL_SIZE := Vector2(520, 240)
## Distance from the bottom-left corner (x) and from the bottom edge (y).
const MARGIN := Vector2(16, 80)

var is_open := false
var _log: RichTextLabel
var _field: LineEdit
var _background: Panel
var _idle := 0.0


func _ready() -> void:
	# Anchored to the bottom-left corner with explicit offsets. (Playtest fix: assigning `position`
	# after the preset placed the panel 320 px above the top of an already sized HUD, so the
	# chat worked but was invisible.)
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = MARGIN.x
	offset_right = MARGIN.x + PANEL_SIZE.x
	offset_bottom = -MARGIN.y
	offset_top = -MARGIN.y - PANEL_SIZE.y
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background = Panel.new()
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background.visible = false
	add_child(_background)
	var box := UIKit.vbox(4)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = false
	_log.scroll_following = true
	_log.fit_content = false
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.focus_mode = Control.FOCUS_NONE
	_log.add_theme_constant_override("outline_size", 4)
	_log.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	box.add_child(UIKit.expand(_log, true))
	_field = UIKit.line_edit("Message everyone (Enter to send, Escape to cancel)", int(Product.online("chat_max_length", 200)))
	_field.visible = false
	_field.text_submitted.connect(_submit)
	_field.focus_exited.connect(func() -> void:
		if is_open:
			close())
	box.add_child(_field)
	Session.chat_received.connect(_on_chat)
	for entry in Session.chat_history:
		_append(entry)
	_idle = VISIBLE_SECONDS  # existing lobby history starts faded


func _process(delta: float) -> void:
	if is_open:
		modulate.a = 1.0
		return
	_idle += delta
	modulate.a = clampf(1.0 - (_idle - VISIBLE_SECONDS) / FADE_SECONDS, 0.0, 1.0)


func _input(event: InputEvent) -> void:
	# Escape closes the chat before the escape menu sees it.
	if is_open and (event.is_action_pressed("pause_menu") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		close()


func _unhandled_input(event: InputEvent) -> void:
	if is_open or event.is_echo() or not event.is_action_pressed("chat_open"):
		return
	if App.instance and App.instance.gameplay_input_allowed():
		get_viewport().set_input_as_handled()
		open()


func open() -> void:
	if is_open:
		return
	is_open = true
	_background.visible = true
	_field.visible = true
	_log.mouse_filter = Control.MOUSE_FILTER_STOP  # wheel scrolls the history
	_field.clear()
	_field.grab_focus()
	opened_changed.emit(true)
	if App.instance:
		App.instance.refresh_input()


func close() -> void:
	if not is_open:
		return
	is_open = false
	_background.visible = false
	_field.clear()
	_field.visible = false
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.scroll_to_line(maxi(0, _log.get_line_count() - 1))
	_idle = 0.0
	if _field.has_focus():
		_field.release_focus()
	opened_changed.emit(false)
	if App.instance:
		App.instance.refresh_input()


func _submit(text: String) -> void:
	text = text.strip_edges()
	if text != "":
		Session.send_chat(text)
	close()


func _on_chat(entry: Dictionary) -> void:
	_append(entry)
	_idle = 0.0
	if entry.kind == "player" and entry.user_id != Session.local_user_id():
		Audio.play_ui(&"notify")
	elif entry.kind == "notice":
		Audio.play_ui(&"error")


func _append(entry: Dictionary) -> void:
	match entry.kind:
		"player":
			_log.add_text("%s: %s\n" % [entry.name, entry.text])
		"notice":
			_log.add_text("! %s\n" % entry.text)
		_:
			_log.add_text("* %s\n" % entry.text)
