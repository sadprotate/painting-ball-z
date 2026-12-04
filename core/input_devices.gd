extends Node
## Autoload "InputDevices": which input device the local player is using and which controller
## drives the character (docs/features/controls.md "Controllers").
## - Active device: keyboard/mouse or controller, switched by deliberate input only (a key, a mouse
##   click or a clear mouse movement; a controller button or a stick/trigger pushed past half way),
##   never by stick drift, and at most once per SWITCH_GUARD_MSEC, so prompts do not flicker.
## - One local player: controller bindings listen to one joypad (InputActions.joy_device). The
##   first connected controller is used; another controller takes over when one of its buttons is
##   pressed. No split-screen or combined control.
## - Hot-plugging: a disconnected controller releases every action (no stuck input), another
##   connected controller takes over, otherwise prompts return to keyboard/mouse. In a match the HUD
##   shows one short notice; no device details.
## - Window focus loss releases every action (sprint/crouch toggles reset in PlayerInput).
## - Menus: a controller navigation input with nothing focused focuses the first control of the
##   top-most menu (App.focus_default), so menus can always be driven by a controller; an arrow
##   key does the same for keyboard players.

signal device_changed(using_controller: bool)
signal controllers_changed
## Bindings or the active device changed: prompts, signs and labels should refresh.
signal prompts_changed

const SWITCH_GUARD_MSEC := 250
const STICK_SWITCH := 0.5
const MOUSE_SWITCH_PX := 6.0

var using_controller := false
var active_joypad := -1
## Set by a game that uses vibrate(): shows the Vibration setting (hidden in MFT).
var vibration_used := false
var _last_switch_msec := -SWITCH_GUARD_MSEC


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputActions.setup()
	Input.joy_connection_changed.connect(_on_joy_connection)
	var pads := Input.get_connected_joypads()
	if not pads.is_empty() and _controllers_enabled():
		_set_active_joypad(pads[0])
		AppLog.info("input", "%d controller(s) detected at startup." % pads.size())


func _controllers_enabled() -> bool:
	return bool(ProjectSettings.get_setting("game/controller_enabled", true))


## Connected controllers: [{id, name, active}] for the Controller settings page.
func controllers() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in Input.get_connected_joypads():
		result.append({id = id, name = Input.get_joy_name(id), active = id == active_joypad})
	return result


## "xbox" (reference layout, also the generic default) or "playstation", from the controller name.
func controller_style() -> String:
	if active_joypad < 0:
		return "xbox"
	var name := Input.get_joy_name(active_joypad).to_lower()
	for hint in ["playstation", "dualshock", "dualsense", "ps3", "ps4", "ps5", "sony"]:
		if name.contains(hint):
			return "playstation"
	return "xbox"


## Rumble hook for games (no MFT system uses it, so the setting stays hidden until a game sets
## vibration_used = true). Respects the player's Vibration setting.
func vibrate(weak: float, strong: float, seconds: float) -> void:
	if active_joypad >= 0 and bool(Settings.get_setting("controller/vibration")):
		Input.start_joy_vibration(active_joypad, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if not _controllers_enabled():
			return
		var deliberate := (event is InputEventJoypadButton and event.is_pressed()) \
				or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) >= STICK_SWITCH)
		if not deliberate:
			return
		if event.device != active_joypad:
			if event is InputEventJoypadButton or active_joypad < 0:
				_set_active_joypad(event.device)
			else:
				return  # another controller's stick never takes over
		_use_controller(true)
		if _is_menu_navigation(event) and App.instance and get_viewport().gui_get_focus_owner() == null:
			App.instance.focus_default()
			if get_viewport().gui_get_focus_owner() != null:
				# B06-U02: this press only gives focus; it must not also activate the focused control
				# (e.g. Show Code, or Cancel on a progress screen).
				get_viewport().set_input_as_handled()
	elif (event is InputEventKey and event.is_pressed()) or (event is InputEventMouseButton and event.is_pressed()) \
			or (event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() >= MOUSE_SWITCH_PX):
		_use_controller(false)
		if event is InputEventKey and _is_arrow_navigation(event) and App.instance and get_viewport().gui_get_focus_owner() == null:
			# B06-U16: keyboard players get the same fallback (arrow keys only: Enter, Escape and Tab
			# keep their own meaning when nothing is focused).
			App.instance.focus_default()
			if get_viewport().gui_get_focus_owner() != null:
				get_viewport().set_input_as_handled()


func _is_arrow_navigation(event: InputEvent) -> bool:
	for action in [&"ui_up", &"ui_down", &"ui_left", &"ui_right"]:
		if event.is_action_pressed(action):
			return true
	return false


func _is_menu_navigation(event: InputEvent) -> bool:
	for action in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_accept", &"ui_cancel"]:
		if event.is_action_pressed(action):
			return true
	return false


func _use_controller(value: bool) -> void:
	if value == using_controller:
		return
	var now := Time.get_ticks_msec()
	if now - _last_switch_msec < SWITCH_GUARD_MSEC:
		return
	_last_switch_msec = now
	using_controller = value
	device_changed.emit(value)
	prompts_changed.emit()


func _set_active_joypad(id: int) -> void:
	if id == active_joypad:
		return
	release_all()
	active_joypad = id
	InputActions.joy_device = id
	InputActions.apply_all()
	controllers_changed.emit()


func _on_joy_connection(device: int, connected: bool) -> void:
	if not _controllers_enabled():
		return
	if connected:
		AppLog.info("input", "Controller connected.")
		if active_joypad < 0:
			_set_active_joypad(device)
		_notify("Controller connected.")
	else:
		AppLog.info("input", "Controller disconnected.")
		if device == active_joypad:
			release_all()
			var others := Input.get_connected_joypads().filter(func(id: int) -> bool: return id != device)
			active_joypad = -1
			if others.is_empty():
				InputActions.joy_device = -1
				InputActions.apply_all()
				_last_switch_msec = -SWITCH_GUARD_MSEC
				_use_controller(false)
			else:
				_set_active_joypad(others[0])
			_notify("Controller disconnected.")
	controllers_changed.emit()


## Releases every pressed action (device loss, focus loss) so nothing stays held.
func release_all() -> void:
	for action in InputMap.get_actions():
		if Input.is_action_pressed(action):
			Input.action_release(action)
	PlayerInput.reset_toggles()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		release_all()


func _notify(text: String) -> void:
	var hud: MatchHud = App.instance.hud() if App.instance else null
	if hud:
		hud.show_notice(text)
