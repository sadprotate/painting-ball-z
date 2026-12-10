class_name ReadablePanel
extends Control
## Full text of a readable sign, over the match (bland theme panel). Releases the cursor and
## blocks gameplay input while open (App.push_modal_panel); the world keeps running. Closes with
## the Close button, Escape or the interact key.

static var _current: ReadablePanel


static func open(title: String, body: String) -> void:
	if is_instance_valid(_current):
		_current.queue_free()
	var panel := ReadablePanel.new()
	panel._build(title, body)
	App.instance.overlay_layer().add_child(panel)
	_current = panel


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


func _build(title: String, body: String) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := UIKit.centered_panel(self, Vector2(560, 0), 10)
	box.add_child(UIKit.label(title, &"HeaderLabel"))
	var text := UIKit.label(body, &"", true)
	text.custom_minimum_size.x = 520
	box.add_child(text)
	var close_hint := UIKit.label("", &"DimLabel")
	UIKit.live_text(close_hint, func() -> String:  # PBZ-142: the keys follow the active device
		return "Close: %s, %s or the button" % [PlayerInput.action_label(&"interact"), PlayerInput.action_label(&"pause_menu")])
	box.add_child(close_hint)
	var close_button := UIKit.button("Close", close, &"back")
	box.add_child(close_button)
	close_button.grab_focus.call_deferred()


func _enter_tree() -> void:
	App.instance.push_modal_panel()


func _exit_tree() -> void:
	App.instance.pop_modal_panel()


func _process(_delta: float) -> void:
	if Session.state != Session.State.ACTIVE:
		close()  # the match ended or the player left


func _input(event: InputEvent) -> void:
	if UIKit.menu_key(event, &"pause_menu") or UIKit.menu_key(event, &"interact") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if not is_queued_for_deletion():
		queue_free()
