class_name PlayerInput
extends RefCounted
## Gameplay input of the local character, read from Input Map actions only (project.godot
## [input]; Batch 05 adds rebinding). Nothing is read while gameplay input is blocked
## (PlayerInput.gameplay_allowed(): cursor captured, no menu, dialog or focused text field), so
## menus and chat never move the character and keys held when a menu opens stop acting at once.
## Tests replace it with a scripted instance (scripted = true) and set the fields directly.

## Look sensitivity / inversion overrides: Settings [controls] look_sensitivity_x/y, invert_x/y.
var move := Vector2.ZERO  ## x = right, y = forward, length <= 1
var sprint := false
var crouch := false
var scripted := false
var look_delta := Vector2.ZERO  ## pixels since the last consume_look()

var _pressed: Dictionary = {}  # action -> true until consumed
const EDGE_ACTIONS: PackedStringArray = ["jump", "interact", "throw", "drop", "flashlight", "toggle_view"]


## True when keyboard/mouse input should drive the character.
static func gameplay_allowed() -> bool:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return false
	var app := App.instance
	return app != null and app.gameplay_input_allowed()


func poll() -> void:
	if scripted:
		return
	if not gameplay_allowed():
		move = Vector2.ZERO
		sprint = false
		crouch = false
		_pressed.clear()
		look_delta = Vector2.ZERO
		return
	move = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	sprint = Input.is_action_pressed("sprint")
	crouch = Input.is_action_pressed("crouch")


## Call from _unhandled_input: records action presses and mouse motion while allowed.
func handle_event(event: InputEvent) -> void:
	if scripted or not gameplay_allowed():
		return
	if event is InputEventMouseMotion:
		# screen_relative ignores the UI stretch factor: same sensitivity at every resolution.
		look_delta += (event as InputEventMouseMotion).screen_relative
		return
	if event.is_echo():
		return
	for action in EDGE_ACTIONS:
		if event.is_action_pressed(action):
			_pressed[action] = true


## Returns true once per press of the action (jump, interact, throw, drop, flashlight, toggle_view).
func consume(action: String) -> bool:
	return _pressed.erase(action)


## Scripted input: simulates one press of an edge action.
func press(action: String) -> void:
	_pressed[action] = true


func consume_look() -> Vector2:
	var value := look_delta
	look_delta = Vector2.ZERO
	return value


func clear() -> void:
	move = Vector2.ZERO
	sprint = false
	crouch = false
	look_delta = Vector2.ZERO
	_pressed.clear()


## Short label of the first binding of an action ("E", "Left Mouse", "Shift"), for prompts,
## hints and signs. Reads the live Input Map, so rebinding (Batch 05) updates every label.
static func action_label(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "?"
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key := event as InputEventKey
			if key.physical_keycode != KEY_NONE:
				if DisplayServer.get_name() == "headless":  # no keyboard layout to map through
					return OS.get_keycode_string(key.physical_keycode)
				return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(key.physical_keycode))
			return OS.get_keycode_string(key.keycode)
		if event is InputEventMouseButton:
			match (event as InputEventMouseButton).button_index:
				MOUSE_BUTTON_LEFT: return "Left Mouse"
				MOUSE_BUTTON_RIGHT: return "Right Mouse"
				MOUSE_BUTTON_MIDDLE: return "Middle Mouse"
				_: return "Mouse %d" % (event as InputEventMouseButton).button_index
	return "unbound"
