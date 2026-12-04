class_name BindingsPage
extends VBoxContainer
## Binding list of the Keybinds page (keyboard/mouse: primary and secondary) or the Controller page
## (one controller input per action), built from InputActions.listed() and grouped by the actions'
## groups (docs/features/controls.md "Rebinding").
## Select a binding, then press the new input. Escape cancels; Delete clears an optional binding;
## a controller capture also ends after CONTROLLER_TIMEOUT_SEC without input (so a player without a
## keyboard is never stuck). An input used by another action in an overlapping context asks
## Replace/Cancel; Replace moves it (refused, with a short reason, when the other action would lose
## a required or locked binding). Changes apply at once and are saved with the other settings.

const KEYBOARD_PROMPT := "Press a key or mouse button..."
const CONTROLLER_PROMPT := "Press a controller button..."
const CONTROLLER_TIMEOUT_SEC := 5.0
## A stick or trigger must pass this to be captured (resting sticks and drift never bind).
const AXIS_CAPTURE := 0.6
const BINDING_WIDTH := 190

var controller := false
var _panel: SettingsPanel
var _buttons: Dictionary = {}  # "<action>:<slot>" -> Button
var _capture_id: StringName = &""
var _capture_slot := 0
var _capture_left := 0.0
var _capture_ready := false
var _hint: Label


func _init(panel: SettingsPanel, for_controller: bool) -> void:
	_panel = panel
	controller = for_controller
	add_theme_constant_override("separation", UIKit.PAGE_SPACING)


func _ready() -> void:
	if controller and not bool(ProjectSettings.get_setting("game/controller_enabled", true)):
		return
	_hint = UIKit.label("", &"DimLabel", true)
	add_child(_hint)
	var group := ""
	for def in InputActions.listed(controller):
		var def_group := str(def.get("group", ""))
		if def_group != group:
			group = def_group
			add_child(UIKit.section_header(group))
		var row := UIKit.setting_row(str(def.label))
		add_child(row)
		for slot in (1 if controller else 2):
			var button := UIKit.button("", _start_capture.bind(def.id, slot), &"click")
			button.custom_minimum_size.x = BINDING_WIDTH
			button.clip_text = true
			UIKit.expand(button)
			row.add_child(button)
			_buttons["%s:%d" % [def.id, slot]] = button
			if slot == 0:
				UIKit.mark_focus(row, button)
	_set_hint("")
	refresh()
	InputDevices.controllers_changed.connect(refresh)


func _exit_tree() -> void:
	if _panel and _capture_id != &"":
		_panel.capturing = false


## Updates every button from the current bindings (Replace can change other rows).
func refresh() -> void:
	var style := InputDevices.controller_style()
	for def in InputActions.listed(controller):
		if controller:
			_set_text(def.id, 0, InputActions.code_label(InputActions.controller_binding(def.id), style), false)
		else:
			var codes := InputActions.keyboard_bindings(def.id)
			for slot in 2:
				var locked := def.has("locked") and slot == 0
				_set_text(def.id, slot, InputActions.code_label(codes[slot]), locked)


func _set_text(id: StringName, slot: int, text: String, locked: bool) -> void:
	var button: Button = _buttons.get("%s:%d" % [id, slot])
	if button == null:
		return
	var capturing := _capture_id == id and _capture_slot == slot
	button.text = (CONTROLLER_PROMPT if controller else KEYBOARD_PROMPT) if capturing else text
	button.disabled = locked
	button.tooltip_text = "Always %s (opens the menu)." % text if locked else ""


func _set_hint(text: String) -> void:
	if text == "":
		text = "Select a binding, then press a controller button, stick direction or trigger. Escape cancels; Delete removes an optional binding." if controller \
			else "Select a binding, then press a key or mouse button. Escape cancels; Delete removes an optional binding."
	_hint.text = text


func is_capturing() -> bool:
	return _capture_id != &""


# --- Capture ------------------------------------------------------------------------------------

func _start_capture(id: StringName, slot: int) -> void:
	if _panel.capturing:
		return
	_capture_id = id
	_capture_slot = slot
	_capture_left = CONTROLLER_TIMEOUT_SEC
	_capture_ready = false
	_panel.capturing = true
	refresh()
	# Ignore the rest of the input that pressed the button (release, a repeated accept).
	(func() -> void: _capture_ready = true).call_deferred()


func _end_capture() -> void:
	_capture_id = &""
	_panel.capturing = false
	refresh()


func _process(delta: float) -> void:
	if controller and _capture_id != &"":
		_capture_left -= delta
		if _capture_left <= 0.0:
			_end_capture()
			_panel.show_feedback("No controller input: binding unchanged.", false)


func _input(event: InputEvent) -> void:
	if _capture_id == &"":
		return
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		return
	get_viewport().set_input_as_handled()  # nothing else (menus, shortcuts) sees captured input
	if not _capture_ready:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		match key.physical_keycode:
			KEY_ESCAPE:
				_end_capture()
				Audio.play_ui(&"back")
				return
			KEY_DELETE, KEY_BACKSPACE:
				_clear()
				return
		if not controller:
			_captured(InputActions.event_code(key))
		return
	if event is InputEventMouseButton:
		if not event.pressed:
			return
		if controller:
			_end_capture()  # a click cancels a controller capture
		else:
			_captured(InputActions.event_code(event))
		return
	if not controller:
		if event is InputEventJoypadButton and event.pressed:
			_end_capture()  # B06-U04: a controller button cancels a keyboard capture (like a click)
			Audio.play_ui(&"back")
		return
	if event is InputEventJoypadButton and event.pressed:
		_captured(InputActions.event_code(event))
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) >= AXIS_CAPTURE:
		_captured(InputActions.event_code(event))


func _clear() -> void:
	var id := _capture_id
	var slot := _capture_slot
	_end_capture()
	if not InputActions.can_clear(id, controller, slot):
		_panel.show_feedback("%s needs a binding." % InputActions.find(id).label, true)
		Audio.play_ui(&"error")
		return
	_assign(id, slot, "")
	Audio.play_ui(&"click")


func _captured(code: String) -> void:
	var id := _capture_id
	var slot := _capture_slot
	_end_capture()
	if code == "":
		return
	var refusal := InputActions.bind_refusal(id, code)
	if refusal != "":
		_panel.show_feedback(refusal, true)
		Audio.play_ui(&"error")
		return
	var others := InputActions.conflicts(id, code)
	if others.is_empty():
		_assign(id, slot, code)
		Audio.play_ui(&"confirm")
		return
	var names := PackedStringArray()
	for other in others:
		var reason := InputActions.release_refusal(other, code)
		if reason != "":
			_panel.show_feedback("%s Binding unchanged." % reason, true)
			Audio.play_ui(&"error")
			return
		names.append(str(InputActions.find(other).label))
	var input_name := InputActions.code_label(code, InputDevices.controller_style())
	_panel.capturing = true  # the dialog owns Escape/B until it closes
	var choice := await ModalDialog.ask(App.instance.dialog_layer() if App.instance else self, "Binding in use",
		"%s is already used by %s.\nReplace it? %s will lose this binding." % [input_name, ", ".join(names), ", ".join(names)],
		["Replace", "Cancel"], "Cancel", self, "Cancel")
	if not is_inside_tree():
		return
	_panel.capturing = false
	if choice != "Replace":
		return
	for other in others:
		var reason := InputActions.release_code(other, code)
		if reason != "":  # changed meanwhile
			_panel.show_feedback("%s Binding unchanged." % reason, true)
			refresh()
			return
	_assign(id, slot, code)


func _assign(id: StringName, slot: int, code: String) -> void:
	if controller:
		InputActions.set_controller_binding(id, code)
	else:
		var codes := InputActions.keyboard_bindings(id)
		if code != "" and codes[1 - slot] == code:
			InputActions.set_keyboard_binding(id, 1 - slot, "")  # moved between this action's slots
		InputActions.set_keyboard_binding(id, slot, code)
	InputDevices.prompts_changed.emit()
	refresh()
