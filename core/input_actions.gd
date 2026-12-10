class_name InputActions
extends RefCounted
## Player input action registry and bindings (docs/features/controls.md "Action registry").
##
## Default bindings live in project.godot [input] (Project Settings > Input Map): keyboard/mouse
## events and controller events (Xbox layout) of each action. This registry adds what the Input Map
## cannot express: a readable name, a menu group, the input context, whether players may rebind it,
## required/locked bindings and hold behaviour. Players' bindings are stored in the settings file:
##   [keybinds] <action> = ["<primary>", "<secondary>"]   keyboard/mouse codes ("" = none)
##   [controller_binds] <action> = "<code>"              one controller input per action
## Codes: "key:<physical keycode>", "mouse:<button index>", "joybutton:<button>",
## "joyaxis:<axis>:+" / "joyaxis:<axis>:-". A missing or invalid entry means the default.
## Development-only keys (DevTools F4 inspection, F5 developer menu; PBZ-153) are not actions and never appear here.
##
## Games add actions with register({...}) after adding their defaults to the Input Map; the
## Keybinds and Controller pages list them automatically.

enum Context { GAMEPLAY, VOICE, GLOBAL, MENU }

const UNBOUND_TEXT := "Not bound"
const KEYBOARD_SECTION := "keybinds"
const CONTROLLER_SECTION := "controller_binds"
## Controller buttons added to Godot's built-in menu actions (not rebindable: essential navigation).
const MENU_BUTTONS := {ui_accept = JOY_BUTTON_A, ui_cancel = JOY_BUTTON_B,
	ui_category_prev = JOY_BUTTON_LEFT_SHOULDER, ui_category_next = JOY_BUTTON_RIGHT_SHOULDER}

## id, label, group, context (default GAMEPLAY), keyboard / controller (listed on that page,
## default true), rebind (default true), required (must keep a binding), locked (keyboard code that
## always stays bound and cannot be moved: Escape opens the menu), hold (held, not pressed once:
## the mouse wheel cannot be used), stick ("move"/"look": analog actions using the stick deadzones).
static var actions: Array[Dictionary] = [
	{id = &"move_forward", label = "Move Forward", group = "Movement", hold = true, required = true, stick = "move"},
	{id = &"move_back", label = "Move Backward", group = "Movement", hold = true, required = true, stick = "move"},
	{id = &"move_left", label = "Move Left", group = "Movement", hold = true, required = true, stick = "move"},
	{id = &"move_right", label = "Move Right", group = "Movement", hold = true, required = true, stick = "move"},
	{id = &"jump", label = "Jump", group = "Movement"},
	{id = &"dodge", label = "Dodge", group = "Movement"},  # PBZ-015: Shift / LB, direction from the movement input
	{id = &"crouch", label = "Crouch", group = "Movement", hold = true},
	{id = &"look_up", label = "Look Up", group = "Camera", hold = true, keyboard = false, stick = "look"},
	{id = &"look_down", label = "Look Down", group = "Camera", hold = true, keyboard = false, stick = "look"},
	{id = &"look_left", label = "Look Left", group = "Camera", hold = true, keyboard = false, stick = "look"},
	{id = &"look_right", label = "Look Right", group = "Camera", hold = true, keyboard = false, stick = "look"},
	{id = &"fire", label = "Fire", group = "Combat", hold = true},  # PBZ-030: left mouse / right trigger, held = automatic fire
	{id = &"reload", label = "Reload", group = "Combat"},  # PBZ-033: R / Y, one reload per press
	# PBZ-127: Painting Ball Z has no interaction key (loot, refills and portals work by touch,
	# GAME.md); the action stays bound for the template test fixtures but is not listed.
	{id = &"interact", label = "Interact / Pick Up", group = "Actions", hold = true, keyboard = false, controller = false},
	{id = &"chat_open", label = "Text Chat", group = "Communication"},
	{id = &"player_management", label = "Player Stats & Management", group = "Interface"},
	{id = &"toggle_diagnostics", label = "Diagnostics", group = "Interface", context = Context.GLOBAL},
	{id = &"pause_menu", label = "Pause Menu", group = "Interface", context = Context.GLOBAL, required = true, locked = "key:%d" % KEY_ESCAPE},
]

## Joypad device the controller bindings listen to (InputDevices: the active controller; -1 = any).
static var joy_device := -1
static var _setup_done := false


## Adds a game action (its defaults must be in the Input Map, or pass defaults = [InputEvent...]).
static func register(def: Dictionary) -> void:
	for i in actions.size():
		if actions[i].id == def.id:
			actions[i] = def
			apply_action(def.id)
			return
	actions.append(def)
	if not InputMap.has_action(def.id):
		InputMap.add_action(def.id)
	apply_action(def.id)


static func find(id: StringName) -> Dictionary:
	for def in actions:
		if def.id == id:
			return def
	return {}


static func listed(controller: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for def in actions:
		if not bool(def.get("rebind", true)) or not bool(def.get("controller" if controller else "keyboard", true)):
			continue
		result.append(def)
	return result


## Startup (InputDevices): menu buttons for controllers, saved bindings, reset hooks.
static func setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	for action: StringName in MENU_BUTTONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.5)
		var button := InputEventJoypadButton.new()
		button.button_index = MENU_BUTTONS[action] as JoyButton
		button.device = -1
		if not InputMap.action_has_event(action, button):
			InputMap.action_add_event(action, button)
	apply_all()
	Settings.add_reset_hook("keybinds", reset_keyboard)
	Settings.add_reset_hook("controller", reset_controller)


# --- Codes -------------------------------------------------------------------------------------

static func event_code(event: InputEvent) -> String:
	if event is InputEventKey:
		var key := event as InputEventKey
		return "key:%d" % (key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode)
	if event is InputEventMouseButton:
		return "mouse:%d" % (event as InputEventMouseButton).button_index
	if event is InputEventJoypadButton:
		return "joybutton:%d" % (event as InputEventJoypadButton).button_index
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		return "joyaxis:%d:%s" % [motion.axis, "+" if motion.axis_value >= 0.0 else "-"]
	return ""


static func event_from_code(code: String) -> InputEvent:
	var parts := code.split(":")
	if parts.size() < 2 or not parts[1].is_valid_int():
		return null
	var value := parts[1].to_int()
	match parts[0]:
		"key":
			if value <= 0:
				return null
			var key := InputEventKey.new()
			key.physical_keycode = value as Key
			key.device = -1
			return key
		"mouse":
			if value < MOUSE_BUTTON_LEFT or value > MOUSE_BUTTON_XBUTTON2:
				return null
			var mouse := InputEventMouseButton.new()
			mouse.button_index = value as MouseButton
			mouse.device = -1
			return mouse
		"joybutton":
			if value < 0 or value >= JOY_BUTTON_SDL_MAX:
				return null
			var button := InputEventJoypadButton.new()
			button.button_index = value as JoyButton
			button.device = joy_device
			return button
		"joyaxis":
			if value < 0 or value >= JOY_AXIS_SDL_MAX or parts.size() < 3 or parts[2] not in ["+", "-"]:
				return null
			var motion := InputEventJoypadMotion.new()
			motion.axis = value as JoyAxis
			motion.axis_value = 1.0 if parts[2] == "+" else -1.0
			motion.device = joy_device
			return motion
	return null


static func is_controller_code(code: String) -> bool:
	return code.begins_with("joy")


# --- Defaults and stored bindings -------------------------------------------------------------

static func _default_events(id: StringName) -> Array:
	var def := find(id)
	if def.has("defaults"):
		return def.defaults
	var entry: Variant = ProjectSettings.get_setting("input/" + id, null)
	if entry is Dictionary and (entry as Dictionary).has("events"):
		return (entry as Dictionary).events
	return []


## Default keyboard/mouse codes [primary, secondary] from the Input Map.
static func default_keyboard(id: StringName) -> PackedStringArray:
	var codes := PackedStringArray()
	for event: InputEvent in _default_events(id):
		var code := event_code(event)
		if code != "" and not is_controller_code(code):
			codes.append(code)
	var def := find(id)
	if def.has("locked"):
		codes.erase(str(def.locked))
		codes.insert(0, str(def.locked))
	while codes.size() < 2:
		codes.append("")
	return codes.slice(0, 2)


static func default_controller(id: StringName) -> String:
	for event: InputEvent in _default_events(id):
		var code := event_code(event)
		if is_controller_code(code):
			return code
	return ""


## A stored keyboard/mouse code that maps to a real key or mouse button.
static func _valid_keyboard_code(text: String) -> bool:
	var event := event_from_code(text)
	if event == null or is_controller_code(text):
		return false
	return not (event is InputEventKey) or OS.get_keycode_string((event as InputEventKey).physical_keycode) != ""


## Current keyboard/mouse bindings [primary, secondary] ("" = none).
static func keyboard_bindings(id: StringName) -> PackedStringArray:
	var saved: Variant = Settings.get_value(KEYBOARD_SECTION, str(id), null)
	if not (saved is Array or saved is PackedStringArray) or Array(saved).size() != 2:
		return default_keyboard(id)
	var codes := PackedStringArray()
	for code: Variant in Array(saved):
		var text := str(code)
		if text != "" and not _valid_keyboard_code(text):
			return default_keyboard(id)  # B06-U10: a damaged entry restores the defaults, never "unbound"
		codes.append(text)
	var def := find(id)
	if codes[0] == "" and codes[1] == "" and bool(def.get("required", false)):
		return default_keyboard(id)
	if def.has("locked"):
		codes[0] = str(def.locked)
	return codes


static func controller_binding(id: StringName) -> String:
	var saved: Variant = Settings.get_value(CONTROLLER_SECTION, str(id), null)
	if saved == null:
		return default_controller(id)
	var text := str(saved)
	return text if text == "" or (is_controller_code(text) and event_from_code(text) != null) else default_controller(id)


static func set_keyboard_binding(id: StringName, slot: int, code: String) -> void:
	var codes := keyboard_bindings(id)
	var def := find(id)
	if def.has("locked") and slot == 0:
		return
	codes[slot] = code
	if codes[0] == "" and codes[1] != "" and not def.has("locked"):
		codes = PackedStringArray([codes[1], ""])  # keep the primary slot filled
	Settings.set_value(KEYBOARD_SECTION, str(id), Array(codes))
	apply_action(id)


static func set_controller_binding(id: StringName, code: String) -> void:
	Settings.set_value(CONTROLLER_SECTION, str(id), code)
	apply_action(id)


static func reset_keyboard() -> void:
	for def in actions:
		Settings.erase_value(KEYBOARD_SECTION, str(def.id))
	apply_all()


static func reset_controller() -> void:
	for def in actions:
		Settings.erase_value(CONTROLLER_SECTION, str(def.id))
	apply_all()


# --- Applying to the Input Map ----------------------------------------------------------------

static func apply_all() -> void:
	for def in actions:
		apply_action(def.id)
	apply_deadzones()
	if InputDevices:
		InputDevices.prompts_changed.emit()


static func apply_action(id: StringName) -> void:
	if not InputMap.has_action(id):
		InputMap.add_action(id)
	InputMap.action_erase_events(id)
	var controller_enabled := Product.controller_enabled()
	var codes := Array(keyboard_bindings(id))
	if controller_enabled:
		codes.append(controller_binding(id))
	for code: String in codes:
		var event := event_from_code(code) if code != "" else null
		if event and not InputMap.action_has_event(id, event):
			InputMap.action_add_event(id, event)


## Stick deadzones (Controller settings) on the analog actions; PlayerInput uses the same values
## for its circular deadzone (Input.get_vector).
static func apply_deadzones() -> void:
	for def in actions:
		var stick := str(def.get("stick", ""))
		if stick != "" and InputMap.has_action(def.id):
			InputMap.action_set_deadzone(def.id, stick_deadzone(stick))


static func stick_deadzone(stick: String) -> float:
	var id := "controller/left_deadzone" if stick == "move" else "controller/right_deadzone"
	return float(Settings.get_setting(id)) if Settings.has_setting(id) else 0.2


# --- Conflicts ----------------------------------------------------------------------------------

## Two contexts can be active at the same moment. Menu navigation (Godot's ui_* actions) never runs
## while gameplay reads input, so sharing an input with it is legitimate; every registered action
## can be active during a match.
static func contexts_overlap(a: int, b: int) -> bool:
	if a == Context.MENU or b == Context.MENU:
		return a == b
	return true


## Actions (other than id) that already use code on the same device type in an overlapping context.
static func conflicts(id: StringName, code: String) -> Array[StringName]:
	var result: Array[StringName] = []
	if code == "":
		return result
	var context := int(find(id).get("context", Context.GAMEPLAY))
	for def in actions:
		if def.id == id or not contexts_overlap(context, int(def.get("context", Context.GAMEPLAY))):
			continue
		var used := controller_binding(def.id) == code if is_controller_code(code) else code in keyboard_bindings(def.id)
		if used:
			result.append(def.id)
	return result


## Why code cannot be taken away from action id ("" = it can): a locked key, or the last
## binding of a required action.
static func release_refusal(id: StringName, code: String) -> String:
	var def := find(id)
	if is_controller_code(code):
		return "%s needs a controller binding." % def.label if bool(def.get("required", false)) else ""
	var codes := keyboard_bindings(id)
	if def.has("locked") and codes[0] == code:
		return "%s always uses %s." % [def.label, code_label(code)]
	var remaining := 0
	for c in codes:
		if c != "" and c != code:
			remaining += 1
	if bool(def.get("required", false)) and remaining == 0:
		return "%s needs a key." % def.label
	return ""


## Removes code from another action (Replace). Returns "" or why it is refused (nothing changed).
static func release_code(id: StringName, code: String) -> String:
	var refusal := release_refusal(id, code)
	if refusal != "":
		return refusal
	if is_controller_code(code):
		set_controller_binding(id, "")
	else:
		set_keyboard_binding(id, keyboard_bindings(id).find(code), "")
	return ""


## Why code cannot be bound to action id ("" = it can): hold actions cannot use the mouse wheel,
## which only sends single presses.
static func bind_refusal(id: StringName, code: String) -> String:
	var def := find(id)
	if code.begins_with("mouse:") and bool(def.get("hold", false)):
		var index := code.get_slice(":", 1).to_int()
		if index >= MOUSE_BUTTON_WHEEL_UP and index <= MOUSE_BUTTON_WHEEL_RIGHT:
			return "%s is held, so it cannot use the mouse wheel." % def.label
	return ""


## Whether a slot may be cleared (Delete while capturing): required actions keep one binding.
static func can_clear(id: StringName, controller: bool, slot: int) -> bool:
	var def := find(id)
	if controller:
		return not bool(def.get("required", false))
	if def.has("locked") and slot == 0:
		return false
	var codes := keyboard_bindings(id)
	var other := codes[1 - slot]
	return not bool(def.get("required", false)) or other != ""


# --- Labels -------------------------------------------------------------------------------------

const XBOX_BUTTONS := ["A", "B", "X", "Y", "View", "Xbox", "Menu", "L3", "R3", "LB", "RB",
	"D-pad Up", "D-pad Down", "D-pad Left", "D-pad Right", "Share", "Paddle 1", "Paddle 2", "Paddle 3", "Paddle 4", "Touchpad"]
const PLAYSTATION_BUTTONS := ["Cross", "Circle", "Square", "Triangle", "Create", "PS", "Options", "L3", "R3", "L1", "R1",
	"D-pad Up", "D-pad Down", "D-pad Left", "D-pad Right", "Mute", "Paddle 1", "Paddle 2", "Paddle 3", "Paddle 4", "Touchpad"]


## Short text of a binding code for menus and prompts ("E", "Left Mouse", "A", "RT").
static func code_label(code: String, style: String = "xbox") -> String:
	if code == "":
		return UNBOUND_TEXT
	var event := event_from_code(code)
	if event is InputEventKey:
		var physical := (event as InputEventKey).physical_keycode
		if DisplayServer.get_name() == "headless":  # no keyboard layout to map through
			return OS.get_keycode_string(physical)
		return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(physical))
	if event is InputEventMouseButton:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT: return "Left Mouse"
			MOUSE_BUTTON_RIGHT: return "Right Mouse"
			MOUSE_BUTTON_MIDDLE: return "Middle Mouse"
			MOUSE_BUTTON_WHEEL_UP: return "Wheel Up"
			MOUSE_BUTTON_WHEEL_DOWN: return "Wheel Down"
			MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
			var index: return "Mouse %d" % index
	if event is InputEventJoypadButton:
		var names: Array = PLAYSTATION_BUTTONS if style == "playstation" else XBOX_BUTTONS
		var b := (event as InputEventJoypadButton).button_index
		return str(names[b]) if b < names.size() else "Button %d" % b
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		var plus := motion.axis_value > 0.0
		match motion.axis:
			JOY_AXIS_LEFT_X: return "Left Stick Right" if plus else "Left Stick Left"
			JOY_AXIS_LEFT_Y: return "Left Stick Down" if plus else "Left Stick Up"
			JOY_AXIS_RIGHT_X: return "Right Stick Right" if plus else "Right Stick Left"
			JOY_AXIS_RIGHT_Y: return "Right Stick Down" if plus else "Right Stick Up"
			JOY_AXIS_TRIGGER_LEFT: return "L2" if style == "playstation" else "LT"
			JOY_AXIS_TRIGGER_RIGHT: return "R2" if style == "playstation" else "RT"
			var axis: return "Axis %d%s" % [axis, "+" if plus else "-"]
	return code


## Label of an action for prompts: the active device's binding (controller while a controller is in
## use, otherwise the keyboard/mouse primary, else secondary).
static func prompt_label(id: StringName, controller: bool, style: String = "xbox") -> String:
	if controller:
		var joy := controller_binding(id)
		if joy == "" and MENU_BUTTONS.has(id):
			# PBZ-142: Godot's built-in menu actions get their pad button at run time (MENU_BUTTONS), not
			# in the project's Input Map, so without this a controller prompt named Enter or Escape.
			var pad := InputEventJoypadButton.new()
			pad.button_index = MENU_BUTTONS[id] as JoyButton
			joy = event_code(pad)
		if joy != "":
			return code_label(joy, style)
	for code in keyboard_bindings(id):
		if code != "":
			return code_label(code)
	if not find(id).is_empty():
		return UNBOUND_TEXT
	# Actions outside the registry (e.g. built-in ui_*): first Input Map event.
	for event in InputMap.action_get_events(id) if InputMap.has_action(id) else []:
		var code := event_code(event)
		if code != "" and is_controller_code(code) == controller:
			return code_label(code, style)
	return UNBOUND_TEXT
